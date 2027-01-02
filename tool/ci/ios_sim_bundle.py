#!/usr/bin/env python3
"""Fail-closed bundle pack/unpack verifier for shared iOS Simulator E2E builds
and Windows gate aggregation (stdlib-only, pure LF).
"""

from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import os
import posixpath
import re
import shutil
import stat
import subprocess
import sys
import tarfile
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence

ARTIFACT_ID_RE = re.compile(r"^[1-9][0-9]*$")


def is_valid_artifact_id(val: Any) -> bool:
    return isinstance(val, str) and bool(ARTIFACT_ID_RE.fullmatch(val.strip()))


def _utc_now() -> str:
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        while True:
            chunk = fh.read(1024 * 1024)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def validate_tar_archive_members(
    tar_path: Path,
    *,
    expected_top_dir: str,
    required_relpaths: Sequence[str] = (),
    exact_xctestrun_count: Optional[int] = None,
) -> List[str]:
    """Fail-closed tar archive inspector executed BEFORE extraction.

    - Rejects absolute paths, Windows drive prefixes, `..` traversal,
      unexpected top-level entries outside `expected_top_dir`, and special
      device/FIFO members.
    - Preserves legitimate Xcode relative symlinks (e.g. `.framework/Versions/Current -> A`)
      whose normalized target stays strictly inside `expected_top_dir`, while
      rejecting any absolute or escaping symlink/hardlink target.
    - Optionally enforces required relative entries and exact `.xctestrun` count.
    """
    errors: List[str] = []
    seen_files: set[str] = set()
    xctestrun_members: List[str] = []

    try:
        tf = tarfile.open(tar_path, "r")
    except Exception as exc:
        return [f"unreadable tar archive {tar_path.name}: {exc}"]

    with tf:
        members = tf.getmembers()
        if not members:
            return [f"empty tar archive: {tar_path.name}"]
        for member in members:
            raw_name = member.name.replace("\\", "/")
            if not raw_name or raw_name.startswith("/") or (
                len(raw_name) >= 2 and raw_name[1] == ":"
            ):
                errors.append(f"{tar_path.name}: unsafe absolute/drive member path {member.name!r}")
                continue
            parts = [p for p in raw_name.split("/") if p not in ("", ".")]
            if not parts or any(p == ".." for p in parts):
                errors.append(f"{tar_path.name}: path traversal member {member.name!r}")
                continue
            if parts[0] != expected_top_dir:
                errors.append(
                    f"{tar_path.name}: unexpected top-level entry {member.name!r} "
                    f"(expected under '{expected_top_dir}/')"
                )
                continue
            norm_path = "/".join(parts)
            if not (member.isfile() or member.isdir() or member.issym() or member.islnk()):
                errors.append(f"{tar_path.name}: unsupported special member type for {norm_path!r}")
                continue

            if member.issym():
                raw_link = (member.linkname or "").replace("\\", "/")
                if not raw_link or raw_link.startswith("/") or (
                    len(raw_link) >= 2 and raw_link[1] == ":"
                ):
                    errors.append(
                        f"{tar_path.name}: unsafe absolute/drive symlink {norm_path!r} -> {member.linkname!r}"
                    )
                    continue
                parent_rel = posixpath.dirname(norm_path)
                resolved_rel = posixpath.normpath(posixpath.join(parent_rel, raw_link))
                if (
                    resolved_rel != expected_top_dir
                    and not resolved_rel.startswith(expected_top_dir + "/")
                ):
                    errors.append(
                        f"{tar_path.name}: symlink escapes '{expected_top_dir}/': "
                        f"{norm_path!r} -> {member.linkname!r} (resolved={resolved_rel!r})"
                    )
                    continue
            elif member.islnk():
                raw_link = (member.linkname or "").replace("\\", "/")
                if not raw_link or raw_link.startswith("/") or (
                    len(raw_link) >= 2 and raw_link[1] == ":"
                ):
                    errors.append(
                        f"{tar_path.name}: unsafe absolute/drive hardlink {norm_path!r} -> {member.linkname!r}"
                    )
                    continue
                link_parts = [p for p in raw_link.split("/") if p not in ("", ".")]
                if not link_parts or any(p == ".." for p in link_parts) or link_parts[0] != expected_top_dir:
                    errors.append(
                        f"{tar_path.name}: hardlink escapes '{expected_top_dir}/': "
                        f"{norm_path!r} -> {member.linkname!r}"
                    )
                    continue

            if member.isfile():
                seen_files.add(norm_path)
                if norm_path.endswith(".xctestrun"):
                    xctestrun_members.append(norm_path)

    for req in required_relpaths:
        if req not in seen_files:
            errors.append(f"{tar_path.name}: missing required entry {req!r}")
    if exact_xctestrun_count is not None and len(xctestrun_members) != exact_xctestrun_count:
        errors.append(
            f"{tar_path.name}: expected exactly {exact_xctestrun_count} .xctestrun entry, "
            f"found {len(xctestrun_members)} ({xctestrun_members})"
        )
    return errors


def pack_sim_bundle(
    *,
    app_dir: Path,
    driver_exe: Path,
    build_timeout_summary: Path,
    out_dir: Path,
    sha: str,
    tree_sha: str,
    run_id: str,
    build_sec: int,
    photos_auth_uitest_dir: Optional[Path] = None,
) -> Dict[str, Any]:
    if not (app_dir / "Info.plist").is_file():
        raise FileNotFoundError(f"Runner.app missing Info.plist: {app_dir}")
    if not driver_exe.is_file() or driver_exe.stat().st_size < 1024:
        raise FileNotFoundError(f"driver_exe missing or too small: {driver_exe}")
    if not build_timeout_summary.is_file():
        raise FileNotFoundError(f"build_timeout_summary.json missing: {build_timeout_summary}")

    out_dir.mkdir(parents=True, exist_ok=True)
    tar_path = out_dir / "runner_app.tar"
    with tarfile.open(tar_path, "w") as tf:
        tf.add(app_dir, arcname="Runner.app")

    dst_driver = out_dir / "driver_exe"
    shutil.copy2(driver_exe, dst_driver)
    dst_driver.chmod(dst_driver.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)

    dst_summary = out_dir / "build_timeout_summary.json"
    shutil.copy2(build_timeout_summary, dst_summary)

    manifest: Dict[str, Any] = {
        "schema_version": 1,
        "recorded_at": _utc_now(),
        "sha": sha,
        "short_sha": sha[:7],
        "tree_sha": tree_sha,
        "run_id": str(run_id),
        "build_sec": int(build_sec),
        "runner_app_tar_bytes": tar_path.stat().st_size,
        "runner_app_tar_sha256": _sha256_file(tar_path),
        "driver_exe_bytes": dst_driver.stat().st_size,
        "driver_exe_sha256": _sha256_file(dst_driver),
    }
    if photos_auth_uitest_dir is not None:
        if not photos_auth_uitest_dir.is_dir():
            raise FileNotFoundError(
                f"photos_auth_uitest_dir not found: {photos_auth_uitest_dir}"
            )
        xctestruns = sorted(photos_auth_uitest_dir.rglob("*.xctestrun"))
        runners = sorted(
            photos_auth_uitest_dir.rglob("PhotosAuthUITests-Runner.app/Info.plist")
        )
        xctest_infos = sorted(
            photos_auth_uitest_dir.rglob(
                "PhotosAuthUITests-Runner.app/PlugIns/PhotosAuthUITests.xctest/Info.plist"
            )
        )
        manifest_file = photos_auth_uitest_dir / "photos_auth_uitest_manifest.json"
        if (
            len(xctestruns) != 1
            or len(runners) != 1
            or len(xctest_infos) != 1
            or not manifest_file.is_file()
        ):
            raise FileNotFoundError(
                f"photos_auth_uitest_dir must contain manifest + exactly 1 .xctestrun + "
                f"1 PhotosAuthUITests-Runner.app + 1 PlugIns/PhotosAuthUITests.xctest: "
                f"{photos_auth_uitest_dir}"
            )
        auth_tar = out_dir / "photos_auth_uitest.tar"
        with tarfile.open(auth_tar, "w") as tf:
            tf.add(photos_auth_uitest_dir, arcname="photos_auth_uitest")
        manifest["photos_auth_uitest_tar_bytes"] = auth_tar.stat().st_size
        manifest["photos_auth_uitest_tar_sha256"] = _sha256_file(auth_tar)

    (out_dir / "sim_bundle_manifest.json").write_text(
        json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n"
    )
    return manifest


def unpack_and_verify_sim_bundle(
    *,
    bundle_dir: Path,
    unpack_dir: Path,
    expected_sha: str,
    expected_tree: str,
    expected_run_id: str,
    copy_summary_to: Sequence[Path] = (),
    artifact_id: str = "",
    require_artifact_id: bool = False,
    require_photos_auth_uitest: bool = False,
) -> Dict[str, Any]:
    errors: List[str] = []
    cleaned_artifact_id = artifact_id.strip() if isinstance(artifact_id, str) else ""
    if require_artifact_id and not is_valid_artifact_id(cleaned_artifact_id):
        errors.append(
            f"invalid or missing ios-sim-build bundle_artifact_id={artifact_id!r} "
            "(expected positive integer artifact ID)"
        )
    manifest_path = bundle_dir / "sim_bundle_manifest.json"
    tar_path = bundle_dir / "runner_app.tar"
    driver_path = bundle_dir / "driver_exe"
    summary_path = bundle_dir / "build_timeout_summary.json"

    manifest: Optional[Dict[str, Any]] = None
    if not manifest_path.is_file():
        errors.append(f"missing manifest: {manifest_path}")
    else:
        try:
            manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        except Exception as exc:
            errors.append(f"unreadable manifest: {exc}")

    if not tar_path.is_file():
        errors.append(f"missing runner_app.tar: {tar_path}")
    if not driver_path.is_file():
        errors.append(f"missing driver_exe: {driver_path}")
    if not summary_path.is_file():
        errors.append(f"missing build_timeout_summary.json: {summary_path}")

    if isinstance(manifest, dict) and not errors:
        if manifest.get("sha") != expected_sha:
            errors.append(f"sha mismatch: {manifest.get('sha')!r} != {expected_sha!r}")
        if not expected_tree or manifest.get("tree_sha") != expected_tree:
            errors.append(f"tree_sha mismatch: {manifest.get('tree_sha')!r} != {expected_tree!r}")
        if str(manifest.get("run_id")) != str(expected_run_id):
            errors.append(f"run_id mismatch: {manifest.get('run_id')!r} != {expected_run_id!r}")
        actual_tar_sha = _sha256_file(tar_path)
        if actual_tar_sha != manifest.get("runner_app_tar_sha256"):
            errors.append("runner_app.tar sha256 mismatch")
        else:
            errors.extend(
                validate_tar_archive_members(
                    tar_path,
                    expected_top_dir="Runner.app",
                    required_relpaths=("Runner.app/Info.plist",),
                )
            )
        actual_drv_sha = _sha256_file(driver_path)
        if actual_drv_sha != manifest.get("driver_exe_sha256"):
            errors.append("driver_exe sha256 mismatch")

        auth_expected_sha = manifest.get("photos_auth_uitest_tar_sha256")
        auth_tar_path = bundle_dir / "photos_auth_uitest.tar"
        if require_photos_auth_uitest or auth_expected_sha:
            if not auth_expected_sha:
                errors.append("manifest missing photos_auth_uitest_tar_sha256")
            elif not auth_tar_path.is_file():
                errors.append(f"missing photos_auth_uitest.tar: {auth_tar_path}")
            elif _sha256_file(auth_tar_path) != auth_expected_sha:
                errors.append("photos_auth_uitest.tar sha256 mismatch")
            else:
                errors.extend(
                    validate_tar_archive_members(
                        auth_tar_path,
                        expected_top_dir="photos_auth_uitest",
                        required_relpaths=(
                            "photos_auth_uitest/photos_auth_uitest_manifest.json",
                        ),
                        exact_xctestrun_count=1,
                    )
                )

    if errors:
        return {"verified": False, "errors": errors, "manifest": manifest}

    unpack_dir.mkdir(parents=True, exist_ok=True)
    app_dst = unpack_dir / "Runner.app"
    if app_dst.exists():
        shutil.rmtree(app_dst)
    # Use system tar on POSIX to preserve exact Mach-O permissions/symlinks, fallback to tarfile.
    if os.name == "posix" and shutil.which("tar"):
        proc = subprocess.run(
            ["tar", "-xf", str(tar_path), "-C", str(unpack_dir)],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )
        if proc.returncode != 0:
            return {"verified": False, "errors": [f"tar extract failed: {proc.stdout}"], "manifest": manifest}
    else:
        with tarfile.open(tar_path, "r") as tf:
            tf.extractall(path=unpack_dir)

    if not (app_dst / "Info.plist").is_file():
        return {"verified": False, "errors": ["extracted Runner.app missing Info.plist"], "manifest": manifest}

    photos_auth_uitest_dst: Optional[Path] = None
    auth_tar_path = bundle_dir / "photos_auth_uitest.tar"
    if isinstance(manifest, dict) and manifest.get("photos_auth_uitest_tar_sha256"):
        photos_auth_uitest_dst = unpack_dir / "photos_auth_uitest"
        if photos_auth_uitest_dst.exists():
            shutil.rmtree(photos_auth_uitest_dst)
        if os.name == "posix" and shutil.which("tar"):
            proc = subprocess.run(
                ["tar", "-xf", str(auth_tar_path), "-C", str(unpack_dir)],
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
            )
            if proc.returncode != 0:
                return {
                    "verified": False,
                    "errors": [f"photos_auth_uitest.tar extract failed: {proc.stdout}"],
                    "manifest": manifest,
                }
        else:
            with tarfile.open(auth_tar_path, "r") as tf:
                tf.extractall(path=unpack_dir)
        if (
            len(list(photos_auth_uitest_dst.rglob("*.xctestrun"))) != 1
            or not (photos_auth_uitest_dst / "photos_auth_uitest_manifest.json").is_file()
        ):
            return {
                "verified": False,
                "errors": ["extracted photos_auth_uitest missing exact .xctestrun or manifest"],
                "manifest": manifest,
            }

    drv_dst = unpack_dir / "driver_exe"
    shutil.copy2(driver_path, drv_dst)
    drv_dst.chmod(drv_dst.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)

    for dest_dir in copy_summary_to:
        dest_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(summary_path, dest_dir / "build_timeout_summary.json")

    return {
        "verified": True,
        "errors": [],
        "app_path": str(app_dst),
        "driver_exe": str(drv_dst),
        "photos_auth_uitest_dir": str(photos_auth_uitest_dst) if photos_auth_uitest_dst else "",
        "build_sec": int(manifest.get("build_sec", 0)) if manifest else 0,
        "manifest": manifest,
    }


def aggregate_windows_gate(
    *,
    needs_json: str,
    run_windows: bool,
    expected_sha: str,
    expected_tree: str,
    expected_run_id: str,
    evidence_path: Path,
    repo_root: Path,
    scope_reason: str = "",
    require_artifact_id: bool = False,
    windows_module_job: str = "",
    has_windows_modules: bool = False,
) -> Dict[str, Any]:
    """Fail-closed aggregator for required status check `build-windows`."""
    needs = json.loads(needs_json) if needs_json.strip() else {}
    errors: List[str] = []
    producer_artifact_ids: Dict[str, str] = {}

    for req in ("scope", "verify"):
        res = (needs.get(req) or {}).get("result")
        if res != "success":
            errors.append(f"needs.{req}.result={res!r} (expected 'success')")

    if run_windows:
        win_info = needs.get("windows-build-test") or {}
        win_res = win_info.get("result") if isinstance(win_info, dict) else None
        if win_res != "success":
            errors.append(f"needs.windows-build-test.result={win_res!r} (expected 'success')")
        if require_artifact_id:
            outputs = win_info.get("outputs") if isinstance(win_info, dict) else None
            raw_id = outputs.get("evidence_artifact_id") if isinstance(outputs, dict) else None
            cleaned_id = raw_id.strip() if isinstance(raw_id, str) else ""
            if not is_valid_artifact_id(cleaned_id):
                errors.append(
                    f"windows-build-test: invalid or missing needs.windows-build-test.outputs.evidence_artifact_id={raw_id!r}"
                )
            else:
                producer_artifact_ids["windows-build-test"] = cleaned_id
        if not evidence_path.is_file():
            errors.append(f"missing Windows build evidence: {evidence_path}")
        else:
            try:
                ev = json.loads(evidence_path.read_text(encoding="utf-8"))
            except Exception as exc:
                errors.append(f"unreadable Windows build evidence: {exc}")
                ev = None
            if isinstance(ev, dict):
                if ev.get("status") != "PASS":
                    errors.append(f"windows evidence status={ev.get('status')!r} (expected 'PASS')")
                if ev.get("sha") != expected_sha:
                    errors.append(f"windows evidence sha mismatch: {ev.get('sha')!r} != {expected_sha!r}")
                if not expected_tree or ev.get("tree_sha") != expected_tree:
                    errors.append(f"windows evidence tree_sha mismatch")
                if str(ev.get("run_id")) != str(expected_run_id):
                    errors.append(f"windows evidence run_id mismatch")
        if windows_module_job.strip():
            mod_job = windows_module_job.strip()
            mod_info = needs.get(mod_job) or {}
            mod_res = mod_info.get("result") if isinstance(mod_info, dict) else None
            if has_windows_modules and mod_res != "success":
                errors.append(f"needs.{mod_job}.result={mod_res!r} (expected 'success')")
            elif not has_windows_modules and mod_res not in ("skipped", "success", None, ""):
                errors.append(f"unexpected needs.{mod_job}.result={mod_res!r} for empty windows module matrix")
    else:
        for rel in (
            "apps/echo_app/windows/CMakeLists.txt",
            "apps/echo_app/windows/runner/main.cpp",
            "apps/echo_app/windows/runner/media_extractor_plugin.cpp",
        ):
            if not (repo_root / rel).is_file():
                errors.append(f"missing required Windows project file: {rel}")

    return {
        "schema_version": 1,
        "job": "build-windows",
        "mode": "full_windows_build" if run_windows else "selective_windows_contract",
        "reason": scope_reason,
        "sha": expected_sha,
        "tree_sha": expected_tree,
        "run_id": str(expected_run_id),
        "producer_artifact_ids": producer_artifact_ids,
        "recorded_at": _utc_now(),
        "status": "PASS" if not errors else "FAIL",
        "errors": errors,
    }


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Shared iOS Simulator bundle & Windows gate helper")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_pack = sub.add_parser("pack")
    p_pack.add_argument("--app-dir", required=True)
    p_pack.add_argument("--driver-exe", required=True)
    p_pack.add_argument("--build-timeout-summary", required=True)
    p_pack.add_argument("--out-dir", required=True)
    p_pack.add_argument("--sha", required=True)
    p_pack.add_argument("--tree-sha", required=True)
    p_pack.add_argument("--run-id", required=True)
    p_pack.add_argument("--build-sec", type=int, default=0)
    p_pack.add_argument("--photos-auth-uitest-dir", default="")

    p_unp = sub.add_parser("unpack-verify")
    p_unp.add_argument("--bundle-dir", required=True)
    p_unp.add_argument("--unpack-dir", required=True)
    p_unp.add_argument("--expected-sha", required=True)
    p_unp.add_argument("--expected-tree", required=True)
    p_unp.add_argument("--expected-run-id", required=True)
    p_unp.add_argument("--copy-summary-to", action="append", default=[])
    p_unp.add_argument("--github-env", default="")
    p_unp.add_argument("--env-prefix", default="SIM_BUNDLE_")
    p_unp.add_argument("--artifact-id", default="")
    p_unp.add_argument("--require-artifact-id", action="store_true")
    p_unp.add_argument("--require-photos-auth-uitest", action="store_true")

    p_win = sub.add_parser("aggregate-windows")
    p_win.add_argument("--needs-json", required=True)
    p_win.add_argument("--run-windows", required=True)
    p_win.add_argument("--expected-sha", required=True)
    p_win.add_argument("--expected-tree", required=True)
    p_win.add_argument("--expected-run-id", required=True)
    p_win.add_argument("--evidence-path", default="dist/windows-build-evidence/windows_build_evidence.json")
    p_win.add_argument("--repo-root", default=".")
    p_win.add_argument("--scope-reason", default="")
    p_win.add_argument("--require-artifact-id", action="store_true")
    p_win.add_argument("--windows-module-job", default="")
    p_win.add_argument("--has-windows-modules", action="store_true")
    p_win.add_argument("--summary-out", default="dist/windows-gate/windows_gate_summary.json")

    args = parser.parse_args(argv)
    if args.cmd == "pack":
        manifest = pack_sim_bundle(
            app_dir=Path(args.app_dir),
            driver_exe=Path(args.driver_exe),
            build_timeout_summary=Path(args.build_timeout_summary),
            out_dir=Path(args.out_dir),
            sha=args.sha,
            tree_sha=args.tree_sha,
            run_id=args.run_id,
            build_sec=args.build_sec,
            photos_auth_uitest_dir=(
                Path(args.photos_auth_uitest_dir)
                if args.photos_auth_uitest_dir
                else None
            ),
        )
        print(json.dumps(manifest, indent=2))
        return 0

    if args.cmd == "unpack-verify":
        res = unpack_and_verify_sim_bundle(
            bundle_dir=Path(args.bundle_dir),
            unpack_dir=Path(args.unpack_dir),
            expected_sha=args.expected_sha,
            expected_tree=args.expected_tree,
            expected_run_id=args.expected_run_id,
            copy_summary_to=[Path(p) for p in args.copy_summary_to],
            artifact_id=args.artifact_id,
            require_artifact_id=args.require_artifact_id,
            require_photos_auth_uitest=args.require_photos_auth_uitest,
        )
        print(json.dumps(res, indent=2))
        if not res["verified"]:
            for err in res["errors"]:
                print(f"::error::sim bundle verify failed: {err}", file=sys.stderr)
            return 1
        if args.github_env:
            with open(args.github_env, "a", encoding="utf-8", newline="\n") as fh:
                fh.write(f"{args.env_prefix}APP_PATH={res['app_path']}\n")
                fh.write(f"{args.env_prefix}DRIVER_EXE={res['driver_exe']}\n")
                fh.write(f"{args.env_prefix}BUILD_SEC={res['build_sec']}\n")
                if res.get("photos_auth_uitest_dir"):
                    fh.write(
                        f"{args.env_prefix}PHOTOS_AUTH_UITEST_DIR="
                        f"{res['photos_auth_uitest_dir']}\n"
                    )
        return 0

    if args.cmd == "aggregate-windows":
        run_win = args.run_windows.strip().lower() in ("true", "1", "yes")
        summary = aggregate_windows_gate(
            needs_json=args.needs_json,
            run_windows=run_win,
            expected_sha=args.expected_sha,
            expected_tree=args.expected_tree,
            expected_run_id=args.expected_run_id,
            evidence_path=Path(args.evidence_path),
            repo_root=Path(args.repo_root),
            scope_reason=args.scope_reason,
            require_artifact_id=args.require_artifact_id,
            windows_module_job=args.windows_module_job,
            has_windows_modules=args.has_windows_modules,
        )
        out_p = Path(args.summary_out)
        out_p.parent.mkdir(parents=True, exist_ok=True)
        out_p.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8", newline="\n")
        print(json.dumps(summary, indent=2))
        if summary["status"] != "PASS":
            for err in summary["errors"]:
                print(f"::error::build-windows gate failed: {err}", file=sys.stderr)
            return 1
        return 0

    return 2


if __name__ == "__main__":
    raise SystemExit(main())
