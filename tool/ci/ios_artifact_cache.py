#!/usr/bin/env python3
"""Content-addressed iOS CI artifact fingerprint, manifest, and fail-closed verifier.

Ensures that identical `(source, target_entrypoint, dart_defines, lockfiles, SDK,
platform, build_mode, arch)` artifacts are built ONCE and safely reused across
suites and same-target retries with cryptographic SHA-256 verification.

Supported artifact kinds:
  - sim-app          iOS Simulator `Runner.app` (unified runner, single E2E, or R app)
  - release-ipa      iOS device `Runner.app` or unsigned `.ipa`
  - dart-driver      Precompiled Dart kernel snapshot (`.dill`) for `test_driver/`
  - xctest-products  `xcodebuild build-for-testing` Products dir + `.xctestrun`

Fail-closed guarantees:
  - Different Dart entrypoints (`--target`) NEVER share a cache key or pass manifest
    verification against each other.
  - Different `--dart-define` values, lockfiles, source files, SDK/Xcode versions,
    or CPU architectures produce distinct cache keys and fail verification on mismatch.
  - Restored artifacts undergo full file-set, symlink, size, and SHA-256 verification
    before reuse; any missing, extra, or tampered byte fails closed (exit 1).

Stdlib-only; portable across macOS, Linux, and Windows.
"""

from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import os
import platform as py_platform
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Sequence, Set, Tuple


SCHEMA_VERSION = 1
DART_KERNEL_MAGIC = b"\x90\xab\xcd\xef"
EXECUTABLE_MAGIC_PREFIXES = (
    b"\xcf\xfa\xed\xfe",  # Mach-O 64-bit little-endian (macOS x86_64/arm64)
    b"\xfe\xed\xfa\xcf",  # Mach-O 64-bit big-endian
    b"\xca\xfe\xba\xbe",  # Mach-O universal binary
    b"\x7fELF",           # Linux ELF
    b"MZ",                # Windows PE
)
VALID_ARTIFACT_KINDS = frozenset(
    {"sim-app", "release-ipa", "dart-driver", "xctest-products"}
)

# Relative Dart imports inside an integration_test or test_driver entrypoint.
_LOCAL_DART_IMPORT_RE = re.compile(
    r"""^\s*(?:import|export|part)\s+['"]([^'"]+\.dart)['"]""",
    re.MULTILINE,
)

# Excluded ephemeral / Flutter-generated paths inside apps/echo_app/ios/.
# These files are deterministically regenerated from pubspec.lock + Flutter SDK
# (both already hashed into the cache key) and must not shift source_sha256
# between a clean checkout (warm cache hit skipping `flutter pub get`) and a
# post-`flutter pub get` / post-build workspace.
_IOS_EXCLUDED_REL_PREFIXES = (
    "Pods/",
    "Flutter/ephemeral/",
    "Flutter/App.framework/",
    "Flutter/Flutter.framework/",
    "Flutter/flutter_assets/",
    ".symlinks/",
    "DerivedData/",
    "Runner.xcworkspace/xcuserdata/",
    "Runner.xcodeproj/xcuserdata/",
    "Runner.xcodeproj/project.xcworkspace/xcuserdata/",
)
_IOS_EXCLUDED_REL_FILES = frozenset(
    {
        "Flutter/Flutter.podspec",
        "Flutter/Generated.xcconfig",
        "Flutter/flutter_export_environment.sh",
        "Runner/GeneratedPluginRegistrant.h",
        "Runner/GeneratedPluginRegistrant.m",
        "Runner/GeneratedPluginRegistrant.swift",
    }
)

_LOCKFILE_REL_PATHS = (
    "pubspec.lock",
    "pubspec.yaml",
    "apps/echo_app/pubspec.yaml",
    "apps/echo_app/ios/Podfile",
    "apps/echo_app/ios/Podfile.lock",
    "apps/echo_app/ios/Runner.xcodeproj/project.pbxproj",
)


def _utc_now() -> str:
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _norm_rel(path: str) -> str:
    cleaned = path.replace("\\", "/").strip()
    while cleaned.startswith("./"):
        cleaned = cleaned[2:]
    return cleaned.rstrip("/")


def _sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _sha256_file(path: Path) -> Tuple[str, int]:
    h = hashlib.sha256()
    total = 0
    with path.open("rb") as fh:
        while True:
            chunk = fh.read(65536)
            if not chunk:
                break
            h.update(chunk)
            total += len(chunk)
    return h.hexdigest(), total


def _atomic_write_json(path: Path, payload: Dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_path = tempfile.mkstemp(prefix=".ios_cache_", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as fh:
            json.dump(payload, fh, indent=2, sort_keys=True)
            fh.write("\n")
        os.replace(tmp_path, str(path))
    except BaseException:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise


def _resolve_exe(name: str) -> str:
    found = shutil.which(name)
    return found if found else name


def _run_cmd_stdout(cmd: Sequence[str], timeout_sec: float = 15.0) -> str:
    try:
        argv = list(cmd)
        if argv:
            argv[0] = _resolve_exe(argv[0])
        res = subprocess.run(
            argv,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=timeout_sec,
        )
        if res.returncode == 0:
            return (res.stdout or "").strip()
    except Exception:
        pass
    return ""


def detect_arch(explicit: str = "") -> str:
    if explicit.strip():
        return explicit.strip().lower()
    raw = (py_platform.machine() or "").strip().lower()
    aliases = {
        "amd64": "x86_64",
        "x64": "x86_64",
        "aarch64": "arm64",
    }
    return aliases.get(raw, raw or "unknown")


def _resolve_flutter_root(flutter_bin: str = "flutter") -> Optional[Path]:
    env_root = os.environ.get("FLUTTER_ROOT", "").strip()
    if env_root and Path(env_root).is_dir():
        return Path(env_root)
    resolved = shutil.which(flutter_bin)
    if resolved:
        bin_path = Path(resolved).resolve()
        # <flutter_root>/bin/flutter
        if bin_path.parent.name == "bin":
            return bin_path.parent.parent
    return None


def detect_sdk_fingerprint(
    *,
    artifact_kind: str,
    platform: str,
    flutter_bin: str = "flutter",
    dart_bin: str = "dart",
    xcodebuild_bin: str = "xcodebuild",
    xcrun_bin: str = "xcrun",
    overrides: Optional[Dict[str, str]] = None,
    pinned_flutter_sdk: bool = False,
) -> Dict[str, str]:
    ov = {k: str(v).strip() for k, v in (overrides or {}).items() if v is not None and str(v).strip()}
    flutter_root = None if pinned_flutter_sdk else _resolve_flutter_root(flutter_bin)

    flutter_version = ov.get("flutter_version", "")
    flutter_engine = ov.get("flutter_engine", "")
    dart_version = ov.get("dart_version", "")

    if pinned_flutter_sdk and artifact_kind in ("sim-app", "release-ipa", "dart-driver"):
        if not flutter_version:
            raise ValueError("--pinned-flutter-sdk requires --flutter-version (e.g. 3.50.3)")
        flutter_engine = flutter_engine or f"pinned-{flutter_version}"
        dart_version = dart_version or f"pinned-{flutter_version}"
    elif artifact_kind in ("sim-app", "release-ipa", "dart-driver"):
        if flutter_root is not None:
            vj = flutter_root / "bin" / "cache" / "flutter.version.json"
            if vj.is_file():
                try:
                    vdata = json.loads(vj.read_text(encoding="utf-8", errors="replace"))
                    if isinstance(vdata, dict):
                        flutter_version = flutter_version or str(
                            vdata.get("frameworkVersion") or vdata.get("flutterVersion") or ""
                        ).strip()
                        flutter_engine = flutter_engine or str(
                            vdata.get("engineRevision") or ""
                        ).strip()
                except Exception:
                    pass
        if not flutter_version and flutter_root is not None:
            vfile = flutter_root / "version"
            if vfile.is_file():
                flutter_version = vfile.read_text(encoding="utf-8", errors="replace").strip()
        if not flutter_engine and flutter_root is not None:
            efile = flutter_root / "bin" / "internal" / "engine.version"
            if efile.is_file():
                flutter_engine = efile.read_text(encoding="utf-8", errors="replace").strip()
        if not dart_version and flutter_root is not None:
            dfile = flutter_root / "bin" / "cache" / "dart-sdk" / "version"
            rfile = flutter_root / "bin" / "cache" / "dart-sdk" / "revision"
            if dfile.is_file():
                dv = dfile.read_text(encoding="utf-8", errors="replace").strip()
                rv = rfile.read_text(encoding="utf-8", errors="replace").strip() if rfile.is_file() else ""
                dart_version = f"{dv}+{rv[:12]}" if rv else dv

        if (not flutter_version or not flutter_engine) and artifact_kind in ("sim-app", "release-ipa"):
            raw = _run_cmd_stdout([flutter_bin, "--version", "--machine"], timeout_sec=30.0)
            if raw:
                try:
                    data = json.loads(raw)
                    flutter_version = flutter_version or str(data.get("frameworkVersion", "")).strip()
                    flutter_engine = flutter_engine or str(data.get("engineRevision", "")).strip()
                    dart_version = dart_version or str(data.get("dartSdkVersion", "")).strip()
                except Exception:
                    pass
        if not dart_version:
            raw_dart = _run_cmd_stdout([dart_bin, "--version"], timeout_sec=10.0)
            if raw_dart:
                dart_version = raw_dart.splitlines()[0].strip()

    xcode_version = ov.get("xcode_version", "")
    ios_sdk_version = ov.get("ios_sdk_version", "")
    if artifact_kind in ("sim-app", "release-ipa", "xctest-products"):
        if not xcode_version:
            raw_xc = _run_cmd_stdout([xcodebuild_bin, "-version"], timeout_sec=15.0)
            if raw_xc:
                xcode_version = " / ".join(ln.strip() for ln in raw_xc.splitlines() if ln.strip())
        if not ios_sdk_version:
            sdk_name = "iphoneos" if platform == "iphoneos" else "iphonesimulator"
            ios_sdk_version = _run_cmd_stdout(
                [xcrun_bin, "--sdk", sdk_name, "--show-sdk-version"],
                timeout_sec=15.0,
            )
    else:
        xcode_version = xcode_version or "none"
        ios_sdk_version = ios_sdk_version or "none"

    if artifact_kind == "xctest-products":
        flutter_version = flutter_version or "none"
        flutter_engine = flutter_engine or "none"
        dart_version = dart_version or "none"

    return {
        "flutter_version": flutter_version or "unknown",
        "flutter_engine": flutter_engine or "unknown",
        "dart_version": dart_version or "unknown",
        "xcode_version": xcode_version or "unknown",
        "ios_sdk_version": ios_sdk_version or "unknown",
    }


def _collect_local_dart_closure(repo_root: Path, entry_file: Path) -> List[Path]:
    """Return sorted list of `entry_file` plus all transitive relative `.dart` files."""
    seen: Set[Path] = set()
    stack: List[Path] = [entry_file.resolve()]
    root_resolved = repo_root.resolve()
    while stack:
        cur = stack.pop()
        if cur in seen or not cur.is_file():
            continue
        seen.add(cur)
        try:
            text = cur.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        for match in _LOCAL_DART_IMPORT_RE.finditer(text):
            ref = match.group(1).strip()
            if ref.startswith("package:") or ref.startswith("dart:"):
                continue
            cand = (cur.parent / ref).resolve()
            try:
                cand.relative_to(root_resolved)
            except ValueError:
                continue
            if cand.is_file() and cand not in seen:
                stack.append(cand)
    return sorted(seen)


def _walk_files(base_dir: Path, *, exclude_fn: Optional[Any] = None) -> List[Path]:
    if not base_dir.is_dir():
        return []
    found: List[Path] = []
    for root, dirs, files in os.walk(base_dir):
        dirs[:] = sorted(
            d for d in dirs if d not in (".git", ".dart_tool", "build", "__pycache__")
        )
        root_p = Path(root)
        for fn in sorted(files):
            fp = root_p / fn
            if exclude_fn is not None and exclude_fn(fp):
                continue
            if fp.is_file():
                found.append(fp)
    return found


def _hash_file_list(repo_root: Path, files: Iterable[Path]) -> Tuple[str, int]:
    root_resolved = repo_root.resolve()
    unique: Dict[str, Path] = {}
    for fp in files:
        if not fp.is_file():
            continue
        rel = _norm_rel(str(fp.resolve().relative_to(root_resolved)))
        unique[rel] = fp.resolve()
    h = hashlib.sha256()
    for rel in sorted(unique.keys()):
        digest, size = _sha256_file(unique[rel])
        h.update(f"F\0{rel}\0{size}\0{digest}\n".encode("utf-8"))
    return h.hexdigest(), len(unique)


def _hash_lockfiles(repo_root: Path, artifact_kind: str) -> Tuple[str, Dict[str, str]]:
    h = hashlib.sha256()
    details: Dict[str, str] = {}
    rels = (
        ("pubspec.lock", "pubspec.yaml", "apps/echo_app/pubspec.yaml")
        if artifact_kind == "dart-driver"
        else _LOCKFILE_REL_PATHS
    )
    for rel in rels:
        fp = repo_root / rel
        if fp.is_file():
            digest, size = _sha256_file(fp)
            details[rel] = digest
            h.update(f"P\0{rel}\0{size}\0{digest}\n".encode("utf-8"))
        else:
            details[rel] = "ABSENT"
            h.update(f"A\0{rel}\n".encode("utf-8"))
    return h.hexdigest(), details


def _canonical_dart_defines(raw_defines: Sequence[str]) -> Tuple[str, List[str]]:
    pairs: List[str] = []
    for item in raw_defines:
        s = item.strip()
        if not s:
            continue
        pairs.append(s)
    pairs.sort()
    h = hashlib.sha256()
    for p in pairs:
        h.update(f"D\0{p}\n".encode("utf-8"))
    return h.hexdigest(), pairs


def _resolve_target_path(repo_root: Path, artifact_kind: str, target: str) -> Path:
    norm = _norm_rel(target)
    cand_direct = repo_root / norm
    if cand_direct.exists():
        return cand_direct
    cand_app = repo_root / "apps" / "echo_app" / norm
    if cand_app.exists():
        return cand_app
    if artifact_kind == "xctest-products":
        raise FileNotFoundError(f"XCTest target path not found: {target}")
    raise FileNotFoundError(
        f"Target entrypoint not found at {cand_direct} or {cand_app}"
    )


def compute_fingerprint(
    *,
    repo_root: Path,
    artifact_kind: str,
    target: str,
    platform: str,
    build_mode: str,
    arch: str = "",
    dart_defines: Sequence[str] = (),
    sdk_overrides: Optional[Dict[str, str]] = None,
    pinned_flutter_sdk: bool = False,
    flutter_bin: str = "flutter",
    dart_bin: str = "dart",
    xcodebuild_bin: str = "xcodebuild",
    xcrun_bin: str = "xcrun",
) -> Dict[str, Any]:
    if artifact_kind not in VALID_ARTIFACT_KINDS:
        raise ValueError(f"Unsupported artifact_kind: {artifact_kind!r}")

    repo_root = repo_root.resolve()
    norm_target = _norm_rel(target)
    target_path = _resolve_target_path(repo_root, artifact_kind, norm_target)
    resolved_arch = detect_arch(arch)
    sdk = detect_sdk_fingerprint(
        artifact_kind=artifact_kind,
        platform=platform,
        flutter_bin=flutter_bin,
        dart_bin=dart_bin,
        xcodebuild_bin=xcodebuild_bin,
        xcrun_bin=xcrun_bin,
        overrides=sdk_overrides,
        pinned_flutter_sdk=pinned_flutter_sdk,
    )

    source_files: List[Path] = []
    if artifact_kind in ("sim-app", "release-ipa"):
        app_root = repo_root / "apps" / "echo_app"
        ios_root = app_root / "ios"

        def _exclude_ios(fp: Path) -> bool:
            rel = _norm_rel(str(fp.resolve().relative_to(ios_root.resolve())))
            if rel in _IOS_EXCLUDED_REL_FILES:
                return True
            return any(rel.startswith(pref) for pref in _IOS_EXCLUDED_REL_PREFIXES)

        source_files.extend(_walk_files(app_root / "lib"))
        source_files.extend(_walk_files(app_root / "assets"))
        source_files.extend(_walk_files(ios_root, exclude_fn=_exclude_ios))
        l10n_yaml = app_root / "l10n.yaml"
        if l10n_yaml.is_file():
            source_files.append(l10n_yaml)
        pkgs_root = repo_root / "packages"
        if pkgs_root.is_dir():
            for pkg in sorted(pkgs_root.iterdir()):
                if not pkg.is_dir():
                    continue
                source_files.extend(_walk_files(pkg / "lib"))
                source_files.extend(_walk_files(pkg / "assets"))
                p_pub = pkg / "pubspec.yaml"
                if p_pub.is_file():
                    source_files.append(p_pub)
        # Exact target entrypoint + transitive relative Dart imports only.
        if target_path.is_file():
            source_files.extend(_collect_local_dart_closure(repo_root, target_path))
            target_file_sha256, _ = _sha256_file(target_path)
        else:
            raise FileNotFoundError(f"Dart target must be a file: {target_path}")
    elif artifact_kind == "dart-driver":
        if not target_path.is_file():
            raise FileNotFoundError(f"Dart driver target must be a file: {target_path}")
        source_files.extend(_collect_local_dart_closure(repo_root, target_path))
        target_file_sha256, _ = _sha256_file(target_path)
    elif artifact_kind == "xctest-products":
        if target_path.is_dir():
            source_files.extend(_walk_files(target_path))
            target_file_sha256, _ = _hash_file_list(repo_root, source_files)
        else:
            source_files.append(target_path)
            target_file_sha256, _ = _sha256_file(target_path)
    else:
        raise ValueError(f"Unhandled artifact_kind: {artifact_kind}")

    source_sha256, source_file_count = _hash_file_list(repo_root, source_files)
    lockfiles_sha256, lockfiles_detail = _hash_lockfiles(repo_root, artifact_kind)
    dart_defines_sha256, sorted_defines = _canonical_dart_defines(dart_defines)

    canonical_inputs = {
        "schema_version": SCHEMA_VERSION,
        "artifact_kind": artifact_kind,
        "target": norm_target,
        "target_file_sha256": target_file_sha256,
        "platform": platform,
        "build_mode": build_mode,
        "arch": resolved_arch,
        "sdk": sdk,
        "lockfiles_sha256": lockfiles_sha256,
        "source_sha256": source_sha256,
        "dart_defines_sha256": dart_defines_sha256,
    }
    combined_sha256 = _sha256_bytes(
        json.dumps(canonical_inputs, sort_keys=True, separators=(",", ":")).encode("utf-8")
    )
    safe_arch = re.sub(r"[^a-z0-9_]+", "", resolved_arch) or "unknown"
    cache_key = f"{artifact_kind}-v{SCHEMA_VERSION}-{safe_arch}-{combined_sha256[:24]}"

    return {
        **canonical_inputs,
        "combined_sha256": combined_sha256,
        "cache_key": cache_key,
        "source_file_count": source_file_count,
        "lockfiles": lockfiles_detail,
        "dart_defines": sorted_defines,
    }


def _scan_artifact_entries(artifact_path: Path) -> Tuple[Dict[str, Dict[str, Any]], str, int]:
    """Walk file or directory artifact, recording SHA-256 of every file and symlink target."""
    if not artifact_path.exists():
        raise FileNotFoundError(f"Artifact path does not exist: {artifact_path}")

    entries: Dict[str, Dict[str, Any]] = {}
    total_bytes = 0

    if artifact_path.is_file() and not artifact_path.is_symlink():
        digest, size = _sha256_file(artifact_path)
        entries[artifact_path.name] = {"type": "file", "sha256": digest, "size": size}
        total_bytes = size
    elif artifact_path.is_dir():
        root_res = artifact_path.resolve()
        for root, dirs, files in os.walk(root_res, followlinks=False):
            dirs.sort()
            files.sort()
            root_p = Path(root)
            # Record symlinked directories without traversing them.
            keep_dirs: List[str] = []
            for d in dirs:
                dp = root_p / d
                if dp.is_symlink():
                    rel = _norm_rel(str(dp.relative_to(root_res)))
                    entries[rel] = {"type": "symlink", "target": os.readlink(dp)}
                else:
                    keep_dirs.append(d)
            dirs[:] = keep_dirs

            for fn in files:
                fp = root_p / fn
                rel = _norm_rel(str(fp.relative_to(root_res)))
                if fp.is_symlink():
                    entries[rel] = {"type": "symlink", "target": os.readlink(fp)}
                elif fp.is_file():
                    digest, size = _sha256_file(fp)
                    entries[rel] = {"type": "file", "sha256": digest, "size": size}
                    total_bytes += size
    else:
        raise ValueError(f"Unsupported artifact path type: {artifact_path}")

    merkle = hashlib.sha256()
    for rel in sorted(entries.keys()):
        item = entries[rel]
        if item["type"] == "file":
            merkle.update(
                f"F\0{rel}\0{item['size']}\0{item['sha256']}\n".encode("utf-8")
            )
        else:
            merkle.update(f"L\0{rel}\0{item['target']}\n".encode("utf-8"))
    return entries, merkle.hexdigest(), total_bytes


def _check_required_artifact_markers(
    artifact_kind: str,
    build_mode: str,
    artifact_path: Path,
    entries: Dict[str, Dict[str, Any]],
) -> List[str]:
    errors: List[str] = []
    if artifact_kind == "sim-app":
        for req in ("Info.plist", "Runner"):
            if req not in entries:
                errors.append(f"sim-app missing required file: {req}")
        if build_mode == "debug":
            kb = "Frameworks/App.framework/flutter_assets/kernel_blob.bin"
            if kb not in entries:
                errors.append(f"sim-app debug bundle missing {kb}")
    elif artifact_kind == "release-ipa":
        if artifact_path.is_dir():
            for req in ("Info.plist", "Runner"):
                if req not in entries:
                    errors.append(f"release-ipa app bundle missing required file: {req}")
        else:
            sole = next(iter(entries.values()), None)
            if not sole or sole.get("size", 0) < 1024:
                errors.append("release-ipa file is empty or too small")
    elif artifact_kind == "dart-driver":
        if not artifact_path.is_file():
            errors.append(f"dart-driver artifact must be a file: {artifact_path}")
        else:
            header = artifact_path.read_bytes()[:4]
            if build_mode == "exe":
                if not any(header.startswith(pref) for pref in EXECUTABLE_MAGIC_PREFIXES):
                    errors.append(
                        f"dart-driver exe does not start with a valid native executable header (got {header!r})"
                    )
            else:
                if header != DART_KERNEL_MAGIC:
                    errors.append(
                        f"dart-driver file does not start with Dart kernel magic bytes (got {header!r})"
                    )
    elif artifact_kind == "xctest-products":
        xctestruns = sorted(k for k in entries if k.endswith(".xctestrun"))
        if not xctestruns:
            errors.append("xctest-products directory contains no .xctestrun file")
    return errors


def write_manifest(
    *,
    fingerprint: Dict[str, Any],
    artifact_path: Path,
    manifest_out: Path,
) -> Dict[str, Any]:
    entries, bundle_sha256, total_bytes = _scan_artifact_entries(artifact_path)
    marker_errors = _check_required_artifact_markers(
        fingerprint["artifact_kind"],
        fingerprint["build_mode"],
        artifact_path,
        entries,
    )
    if marker_errors:
        raise ValueError(
            "Artifact failed structural validation before manifest write: "
            + "; ".join(marker_errors)
        )

    xctest_meta: Optional[Dict[str, Any]] = None
    if fingerprint["artifact_kind"] == "xctest-products":
        xctestruns = sorted(k for k in entries if k.endswith(".xctestrun"))
        xctest_meta = {
            "original_products_dir": str(artifact_path.resolve()),
            "xctestrun_relpaths": xctestruns,
        }

    manifest: Dict[str, Any] = {
        "schema_version": SCHEMA_VERSION,
        "recorded_at": _utc_now(),
        "artifact_kind": fingerprint["artifact_kind"],
        "cache_key": fingerprint["cache_key"],
        "combined_sha256": fingerprint["combined_sha256"],
        "target": fingerprint["target"],
        "target_file_sha256": fingerprint["target_file_sha256"],
        "platform": fingerprint["platform"],
        "build_mode": fingerprint["build_mode"],
        "arch": fingerprint["arch"],
        "sdk": fingerprint["sdk"],
        "lockfiles_sha256": fingerprint["lockfiles_sha256"],
        "source_sha256": fingerprint["source_sha256"],
        "dart_defines_sha256": fingerprint["dart_defines_sha256"],
        "dart_defines": fingerprint.get("dart_defines", []),
        "artifact_is_dir": artifact_path.is_dir(),
        "file_count": len(entries),
        "total_bytes": total_bytes,
        "bundle_sha256": bundle_sha256,
        "files": entries,
    }
    if xctest_meta is not None:
        manifest["xctest"] = xctest_meta

    _atomic_write_json(manifest_out, manifest)
    return manifest


def verify_manifest(
    *,
    manifest_path: Path,
    artifact_path: Path,
    expected_fingerprint: Optional[Dict[str, Any]] = None,
    expected_artifact_kind: str = "",
    expected_target: str = "",
    expected_cache_key: str = "",
) -> Dict[str, Any]:
    errors: List[str] = []
    manifest: Optional[Dict[str, Any]] = None

    if not manifest_path.is_file():
        errors.append(f"missing artifact manifest: {manifest_path}")
    else:
        try:
            loaded = json.loads(manifest_path.read_text(encoding="utf-8"))
            if not isinstance(loaded, dict):
                errors.append("artifact manifest JSON is not an object")
            else:
                manifest = loaded
        except Exception as exc:
            errors.append(f"unreadable artifact manifest {manifest_path}: {exc}")

    if manifest is not None:
        if manifest.get("schema_version") != SCHEMA_VERSION:
            errors.append(
                f"unsupported manifest schema_version={manifest.get('schema_version')!r}"
            )

        if expected_artifact_kind and manifest.get("artifact_kind") != expected_artifact_kind:
            errors.append(
                f"artifact_kind_mismatch: expected={expected_artifact_kind!r} "
                f"actual={manifest.get('artifact_kind')!r}"
            )

        norm_exp_target = _norm_rel(expected_target) if expected_target else ""
        if norm_exp_target and _norm_rel(str(manifest.get("target", ""))) != norm_exp_target:
            errors.append(
                f"target_mismatch: expected={norm_exp_target!r} "
                f"actual={manifest.get('target')!r}"
            )

        if expected_cache_key and manifest.get("cache_key") != expected_cache_key:
            errors.append(
                f"cache_key_mismatch: expected={expected_cache_key!r} "
                f"actual={manifest.get('cache_key')!r}"
            )

        if expected_fingerprint is not None:
            for field_name in (
                "artifact_kind",
                "target",
                "target_file_sha256",
                "platform",
                "build_mode",
                "arch",
                "sdk",
                "lockfiles_sha256",
                "source_sha256",
                "dart_defines_sha256",
                "combined_sha256",
                "cache_key",
            ):
                if manifest.get(field_name) != expected_fingerprint.get(field_name):
                    errors.append(
                        f"input_mismatch[{field_name}]: "
                        f"expected={expected_fingerprint.get(field_name)!r} "
                        f"actual={manifest.get(field_name)!r}"
                    )

        if not artifact_path.exists():
            errors.append(f"artifact path missing: {artifact_path}")
        else:
            try:
                actual_entries, actual_bundle_sha, actual_bytes = _scan_artifact_entries(
                    artifact_path
                )
            except Exception as exc:
                errors.append(f"failed scanning artifact {artifact_path}: {exc}")
                actual_entries, actual_bundle_sha, actual_bytes = {}, "", 0

            expected_files = manifest.get("files")
            if not isinstance(expected_files, dict) or not expected_files:
                errors.append("manifest has empty or invalid files map")
            else:
                marker_errs = _check_required_artifact_markers(
                    str(manifest.get("artifact_kind", "")),
                    str(manifest.get("build_mode", "")),
                    artifact_path,
                    actual_entries,
                )
                errors.extend(marker_errs)

                # For single-file artifacts restored under a renamed filename, allow
                # comparing the single entry by value if both maps have length 1.
                if (
                    not manifest.get("artifact_is_dir", True)
                    and len(expected_files) == 1
                    and len(actual_entries) == 1
                ):
                    exp_item = next(iter(expected_files.values()))
                    act_item = next(iter(actual_entries.values()))
                    if exp_item != act_item:
                        errors.append(
                            f"file_hash_mismatch: expected={exp_item!r} actual={act_item!r}"
                        )
                else:
                    exp_keys = set(expected_files.keys())
                    act_keys = set(actual_entries.keys())
                    missing = sorted(exp_keys - act_keys)
                    extra = sorted(act_keys - exp_keys)
                    if missing:
                        errors.append(
                            f"missing {len(missing)} file(s) in artifact (first: {missing[:5]})"
                        )
                    if extra:
                        errors.append(
                            f"unexpected {len(extra)} extra file(s) in artifact (first: {extra[:5]})"
                        )
                    mismatched = []
                    for k in sorted(exp_keys & act_keys):
                        if expected_files[k] != actual_entries[k]:
                            mismatched.append(k)
                            if len(mismatched) >= 10:
                                break
                    if mismatched:
                        errors.append(
                            f"content_hash_mismatch on {len(mismatched)}+ file(s): {mismatched[:5]}"
                        )
                    if actual_bundle_sha != manifest.get("bundle_sha256"):
                        errors.append(
                            f"bundle_sha256_mismatch: expected={manifest.get('bundle_sha256')!r} "
                            f"actual={actual_bundle_sha!r}"
                        )
                if actual_bytes != manifest.get("total_bytes"):
                    errors.append(
                        f"total_bytes_mismatch: expected={manifest.get('total_bytes')!r} "
                        f"actual={actual_bytes!r}"
                    )

    verified = len(errors) == 0 and manifest is not None
    return {
        "schema_version": SCHEMA_VERSION,
        "recorded_at": _utc_now(),
        "status": "verified" if verified else "failed",
        "verified": verified,
        "cache_hit": verified,
        "manifest_path": str(manifest_path),
        "artifact_path": str(artifact_path),
        "artifact_kind": manifest.get("artifact_kind") if manifest else expected_artifact_kind,
        "cache_key": manifest.get("cache_key") if manifest else expected_cache_key,
        "target": manifest.get("target") if manifest else expected_target,
        "bundle_sha256": manifest.get("bundle_sha256") if manifest else None,
        "file_count": manifest.get("file_count") if manifest else 0,
        "total_bytes": manifest.get("total_bytes") if manifest else 0,
        "errors": errors,
    }


def _rewrite_plist_paths(obj: Any, old_prefix: str, new_prefix: str) -> Any:
    if isinstance(obj, str):
        if old_prefix and old_prefix in obj:
            return obj.replace(old_prefix, new_prefix)
        return obj
    if isinstance(obj, list):
        return [_rewrite_plist_paths(x, old_prefix, new_prefix) for x in obj]
    if isinstance(obj, dict):
        return {k: _rewrite_plist_paths(v, old_prefix, new_prefix) for k, v in obj.items()}
    return obj


def prepare_xctestrun(
    *,
    manifest_path: Path,
    products_dir: Path,
    out_xctestrun: Path,
    expected_fingerprint: Optional[Dict[str, Any]] = None,
) -> Dict[str, Any]:
    """Verify cached xctest-products and emit a relocated .xctestrun for test-without-building."""
    report = verify_manifest(
        manifest_path=manifest_path,
        artifact_path=products_dir,
        expected_fingerprint=expected_fingerprint,
        expected_artifact_kind="xctest-products",
    )
    if not report["verified"]:
        raise ValueError(
            "Refusing to prepare xctestrun from unverified products: "
            + "; ".join(report["errors"])
        )

    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    xctest_meta = manifest.get("xctest") or {}
    relpaths = xctest_meta.get("xctestrun_relpaths") or []
    if not relpaths:
        raise ValueError("Manifest missing xctest.xctestrun_relpaths")

    src_xctestrun = products_dir / relpaths[0]
    if not src_xctestrun.is_file():
        raise FileNotFoundError(f"Missing .xctestrun inside products_dir: {src_xctestrun}")

    with src_xctestrun.open("rb") as fh:
        plist_data = plistlib.load(fh)

    old_products_dir = str(xctest_meta.get("original_products_dir", "")).rstrip("/")
    new_products_dir = str(products_dir.resolve()).rstrip("/")
    relocated = _rewrite_plist_paths(plist_data, old_products_dir, new_products_dir)

    out_xctestrun.parent.mkdir(parents=True, exist_ok=True)
    with out_xctestrun.open("wb") as fh:
        plistlib.dump(relocated, fh, fmt=plistlib.FMT_XML)

    return {
        "status": "ready",
        "source_xctestrun": str(src_xctestrun),
        "relocated_xctestrun": str(out_xctestrun.resolve()),
        "old_products_dir": old_products_dir,
        "new_products_dir": new_products_dir,
        "cache_key": report["cache_key"],
        "bundle_sha256": report["bundle_sha256"],
        "recommended_flags": [
            "test-without-building",
            "-xctestrun",
            str(out_xctestrun.resolve()),
            "-collect-test-diagnostics",
            "never",
        ],
    }


def _add_common_fingerprint_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--repo-root", default=".")
    p.add_argument("--artifact-kind", required=True, choices=sorted(VALID_ARTIFACT_KINDS))
    p.add_argument("--target", required=True)
    p.add_argument("--platform", default="iphonesimulator")
    p.add_argument("--build-mode", default="debug")
    p.add_argument("--arch", default="")
    p.add_argument("--dart-define", action="append", default=[])
    p.add_argument("--flutter-bin", default="flutter")
    p.add_argument("--dart-bin", default="dart")
    p.add_argument("--xcodebuild-bin", default="xcodebuild")
    p.add_argument("--xcrun-bin", default="xcrun")
    p.add_argument("--flutter-version", default="")
    p.add_argument("--flutter-engine", default="")
    p.add_argument("--dart-version", default="")
    p.add_argument("--xcode-version", default="")
    p.add_argument("--ios-sdk-version", default="")
    p.add_argument(
        "--pinned-flutter-sdk",
        action="store_true",
        help=(
            "Derive Flutter/Dart SDK identity purely from --flutter-version so "
            "SDK-less warm retry runners compute the exact same cache key as cold builders."
        ),
    )


def _sdk_overrides_from_args(args: argparse.Namespace) -> Dict[str, str]:
    return {
        "flutter_version": args.flutter_version,
        "flutter_engine": args.flutter_engine,
        "dart_version": args.dart_version,
        "xcode_version": args.xcode_version,
        "ios_sdk_version": args.ios_sdk_version,
    }


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="ios_artifact_cache.py")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_key = sub.add_parser("compute-key")
    _add_common_fingerprint_args(p_key)
    p_key.add_argument("--format", choices=("json", "key"), default="json")
    p_key.add_argument("--out-json", default="")
    p_key.add_argument("--github-output", default="")
    p_key.add_argument("--output-prefix", default="")

    p_write = sub.add_parser("write-manifest")
    _add_common_fingerprint_args(p_write)
    p_write.add_argument("--artifact-path", required=True)
    p_write.add_argument("--manifest-out", required=True)
    p_write.add_argument(
        "--fingerprint-json",
        default="",
        help=(
            "Optional pre-build fingerprint JSON produced by `compute-key --out-json` "
            "(avoids build-time in-place mutations such as CocoaPods editing project.pbxproj)."
        ),
    )

    p_verify = sub.add_parser("verify")
    _add_common_fingerprint_args(p_verify)
    p_verify.add_argument("--artifact-path", required=True)
    p_verify.add_argument("--manifest-path", required=True)
    p_verify.add_argument("--expected-cache-key", default="")
    p_verify.add_argument("--report-out", default="")

    p_driver = sub.add_parser("build-driver")
    p_driver.add_argument("--repo-root", default=".")
    p_driver.add_argument("--target", default="test_driver/integration_test.dart")
    p_driver.add_argument("--driver-format", choices=("kernel", "exe"), default="kernel")
    p_driver.add_argument("--out-dill", default="", help="Output path (kernel .dill or AOT exe).")
    p_driver.add_argument("--out-path", default="", help="Alias for --out-dill.")
    p_driver.add_argument("--manifest-out", required=True)
    p_driver.add_argument("--arch", default="")
    p_driver.add_argument("--flutter-bin", default="flutter")
    p_driver.add_argument("--dart-bin", default="dart")
    p_driver.add_argument("--flutter-version", default="")
    p_driver.add_argument("--flutter-engine", default="")
    p_driver.add_argument("--dart-version", default="")
    p_driver.add_argument("--pinned-flutter-sdk", action="store_true")

    p_xc = sub.add_parser("prepare-xctestrun")
    _add_common_fingerprint_args(p_xc)
    p_xc.add_argument("--products-dir", required=True)
    p_xc.add_argument("--manifest-path", required=True)
    p_xc.add_argument("--out-xctestrun", required=True)

    return parser


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = _build_parser()
    args = parser.parse_args(argv)

    if args.cmd == "compute-key":
        fp = compute_fingerprint(
            repo_root=Path(args.repo_root),
            artifact_kind=args.artifact_kind,
            target=args.target,
            platform=args.platform,
            build_mode=args.build_mode,
            arch=args.arch,
            dart_defines=args.dart_define,
            sdk_overrides=_sdk_overrides_from_args(args),
            pinned_flutter_sdk=args.pinned_flutter_sdk,
            flutter_bin=args.flutter_bin,
            dart_bin=args.dart_bin,
            xcodebuild_bin=args.xcodebuild_bin,
            xcrun_bin=args.xcrun_bin,
        )
        if args.out_json:
            _atomic_write_json(Path(args.out_json), fp)
        if args.github_output:
            prefix = args.output_prefix
            with open(args.github_output, "a", encoding="utf-8", newline="\n") as fh:
                fh.write(f"{prefix}cache_key={fp['cache_key']}\n")
                fh.write(f"{prefix}combined_sha256={fp['combined_sha256']}\n")
                fh.write(f"{prefix}target={fp['target']}\n")
                fh.write(f"{prefix}arch={fp['arch']}\n")
        if args.format == "key":
            print(fp["cache_key"])
        else:
            print(json.dumps(fp, indent=2, sort_keys=True))
        return 0

    if args.cmd == "write-manifest":
        if args.fingerprint_json:
            fp = json.loads(Path(args.fingerprint_json).read_text(encoding="utf-8"))
            if fp.get("artifact_kind") != args.artifact_kind:
                raise ValueError(
                    f"fingerprint-json artifact_kind={fp.get('artifact_kind')!r} "
                    f"does not match --artifact-kind={args.artifact_kind!r}"
                )
            if _norm_rel(str(fp.get("target", ""))) != _norm_rel(args.target):
                raise ValueError(
                    f"fingerprint-json target={fp.get('target')!r} "
                    f"does not match --target={args.target!r}"
                )
        else:
            fp = compute_fingerprint(
                repo_root=Path(args.repo_root),
                artifact_kind=args.artifact_kind,
                target=args.target,
                platform=args.platform,
                build_mode=args.build_mode,
                arch=args.arch,
                dart_defines=args.dart_define,
                sdk_overrides=_sdk_overrides_from_args(args),
                pinned_flutter_sdk=args.pinned_flutter_sdk,
                flutter_bin=args.flutter_bin,
                dart_bin=args.dart_bin,
                xcodebuild_bin=args.xcodebuild_bin,
                xcrun_bin=args.xcrun_bin,
            )
        manifest = write_manifest(
            fingerprint=fp,
            artifact_path=Path(args.artifact_path),
            manifest_out=Path(args.manifest_out),
        )
        summary = {k: v for k, v in manifest.items() if k != "files"}
        print(json.dumps(summary, indent=2, sort_keys=True))
        return 0

    if args.cmd == "verify":
        fp = compute_fingerprint(
            repo_root=Path(args.repo_root),
            artifact_kind=args.artifact_kind,
            target=args.target,
            platform=args.platform,
            build_mode=args.build_mode,
            arch=args.arch,
            dart_defines=args.dart_define,
            sdk_overrides=_sdk_overrides_from_args(args),
            pinned_flutter_sdk=args.pinned_flutter_sdk,
            flutter_bin=args.flutter_bin,
            dart_bin=args.dart_bin,
            xcodebuild_bin=args.xcodebuild_bin,
            xcrun_bin=args.xcrun_bin,
        )
        report = verify_manifest(
            manifest_path=Path(args.manifest_path),
            artifact_path=Path(args.artifact_path),
            expected_fingerprint=fp,
            expected_artifact_kind=args.artifact_kind,
            expected_target=args.target,
            expected_cache_key=args.expected_cache_key or fp["cache_key"],
        )
        if args.report_out:
            _atomic_write_json(Path(args.report_out), report)
        print(json.dumps(report, indent=2, sort_keys=True))
        if not report["verified"]:
            for err in report["errors"]:
                sys.stderr.write(f"[ARTIFACT_VERIFY] FAIL: {err}\n")
            return 1
        return 0

    if args.cmd == "build-driver":
        repo_root = Path(args.repo_root).resolve()
        app_dir = repo_root / "apps" / "echo_app"
        raw_out = (args.out_path or args.out_dill).strip()
        if not raw_out:
            sys.stderr.write("[DRIVER_BUILD] ERROR: pass --out-path or --out-dill\n")
            return 2
        out_path = Path(raw_out).resolve()
        out_path.parent.mkdir(parents=True, exist_ok=True)
        norm_target = _norm_rel(args.target)
        src_driver = (
            (app_dir / norm_target)
            if (app_dir / norm_target).is_file()
            else (repo_root / norm_target)
        )
        if not src_driver.is_file():
            sys.stderr.write(f"[DRIVER_BUILD] ERROR: driver source not found: {src_driver}\n")
            return 2

        driver_fmt = args.driver_format
        cmd = [_resolve_exe(args.dart_bin), "compile", driver_fmt, str(src_driver), "-o", str(out_path)]
        res = subprocess.run(cmd, cwd=str(app_dir))
        if res.returncode != 0:
            return res.returncode

        fp = compute_fingerprint(
            repo_root=repo_root,
            artifact_kind="dart-driver",
            target=norm_target,
            platform="host-dart",
            build_mode=driver_fmt,
            arch=args.arch,
            sdk_overrides={
                "flutter_version": args.flutter_version,
                "flutter_engine": args.flutter_engine,
                "dart_version": args.dart_version,
                "xcode_version": "none",
                "ios_sdk_version": "none",
            },
            pinned_flutter_sdk=args.pinned_flutter_sdk,
            flutter_bin=args.flutter_bin,
            dart_bin=args.dart_bin,
        )
        manifest = write_manifest(
            fingerprint=fp,
            artifact_path=out_path,
            manifest_out=Path(args.manifest_out),
        )
        summary = {k: v for k, v in manifest.items() if k != "files"}
        print(json.dumps(summary, indent=2, sort_keys=True))
        return 0

    if args.cmd == "prepare-xctestrun":
        fp = compute_fingerprint(
            repo_root=Path(args.repo_root),
            artifact_kind="xctest-products",
            target=args.target,
            platform=args.platform,
            build_mode=args.build_mode,
            arch=args.arch,
            sdk_overrides=_sdk_overrides_from_args(args),
            flutter_bin=args.flutter_bin,
            dart_bin=args.dart_bin,
            xcodebuild_bin=args.xcodebuild_bin,
            xcrun_bin=args.xcrun_bin,
        )
        info = prepare_xctestrun(
            manifest_path=Path(args.manifest_path),
            products_dir=Path(args.products_dir),
            out_xctestrun=Path(args.out_xctestrun),
            expected_fingerprint=fp,
        )
        print(json.dumps(info, indent=2, sort_keys=True))
        return 0

    return 2


if __name__ == "__main__":
    raise SystemExit(main())
