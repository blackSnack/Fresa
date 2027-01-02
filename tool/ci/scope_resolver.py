#!/usr/bin/env python3
"""Dynamic, directory-agnostic, fail-closed CI scope resolver for Fresa.

Discovers Dart/Flutter packages (`pubspec.yaml`), Node/TS modules (`package.json`),
Python tool test suites (`tool/**/tests/test_*.py`), transitive package dependencies,
`DomainEventBus` cross-module publisher->subscriber edges, and static Dart import
graphs directly from the repository tree.

Design guarantees:
  1. Never assumes fixed module directories; newly added modules anywhere in the
     repo are discovered dynamically and never fail CI for "unknown path".
  2. Unmapped non-doc code paths fail-closed (escalate to full unit verification)
     instead of silently skipping tests or crashing.
  3. Git diff / missing base SHA / shallow clone errors fail-closed to FULL mode.
  4. PR labels / dispatch inputs may ONLY expand scope, never shrink it.
  5. Single source of truth for both CI workflows (`ci.yml`) and local Agent runs
     (`--event local --emit-local-commands`).

Stdlib-only; runs on Linux, macOS, and Windows without Flutter/Dart installed.
"""

from __future__ import annotations

import argparse
import dataclasses
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Sequence, Set, Tuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_registry as tr  # noqa: E402

SCHEMA_VERSION = 1

SKIP_WALK_DIRS = frozenset(
    {
        ".git",
        ".dart_tool",
        "build",
        "node_modules",
        ".pub-cache",
        "__pycache__",
        ".venv",
        "venv",
        "dist",
        "Pods",
        ".symlinks",
        "ephemeral",
    }
)

WINDOWS_NATIVE_MODULES: Tuple[Dict[str, str], ...] = (
    {
        "platform": "windows",
        "module": "adapter_sources",
        "path": "packages/adapter_sources",
        "runner": "dart",
        "test_file": "test/smb_connect_transport_test.dart",
        "needs_libmpv": "false",
    },
    {
        "platform": "windows",
        "module": "adapter_media",
        "path": "packages/adapter_media",
        "runner": "flutter",
        "test_file": "test/mpv_audio_filter_real_libmpv_test.dart",
        "needs_libmpv": "true",
    },
    {
        "platform": "windows",
        "module": "echo_app",
        "path": "apps/echo_app",
        "runner": "flutter",
        "test_file": "test/dictation_sfx_player_test.dart",
        "needs_libmpv": "false",
    },
)

ALL_GROUP_A_SUITES: Tuple[str, ...] = ("smb_align", "smb_modal_keyboard", "subtitle_layout")
ALL_GROUP_B_SUITES: Tuple[str, ...] = ("playback_progress", "clip_save")
ALL_IOS_SUITES: Tuple[str, ...] = ALL_GROUP_A_SUITES + ALL_GROUP_B_SUITES
# Backward-compatible aliases for legacy issue-number PR labels / dispatch inputs.
LEGACY_IOS_SUITE_ALIASES: Dict[str, str] = {
    "issue296": "smb_modal_keyboard",
}
# Longest-processing-time-first (LPT) dispatch order measured on macos-15-intel
# (Ref #313) so heavy suites start in wave 1 instead of inflating tail wall-clock.
IOS_LPT_ORDER: Tuple[str, ...] = (
    "smb_modal_keyboard",
    "clip_save",
    "smb_align",
    "playback_progress",
    "subtitle_layout",
)


def _sort_ios_suites_lpt(suites: Iterable[str]) -> List[str]:
    rank = {name: idx for idx, name in enumerate(IOS_LPT_ORDER)}
    return sorted(suites, key=lambda s: (rank.get(s, len(IOS_LPT_ORDER)), s))

# Files that are guaranteed non-executable documentation / repo metadata.
DOC_ONLY_EXACT = frozenset(
    {
        "AGENTS.md",
        "GLOSSARY.md",
        "LICENSE",
        "README.md",
        ".gitignore",
        ".gitattributes",
    }
)
DOC_ONLY_PREFIXES = ("docs/", "_analysis_report/")

# Root config / dependency lock files that affect the entire workspace.
GLOBAL_ROOT_FILES = frozenset(
    {
        "pubspec.yaml",
        "pubspec.lock",
        "analysis_options.yaml",
        "dart_test.yaml",
    }
)

# Composition-root mandatory smoke tests (always run when any package affects the app).
APP_SMOKE_TEST_BASENAMES = (
    "composition_root_cold_start_test.dart",
    "echo_shell_navigation_test.dart",
)

# Large-package intra-package static slicing threshold (number of *_test.dart files).
LARGE_PKG_SLICE_THRESHOLD = 15

# Regexes for lightweight, stdlib-only Dart & pubspec parsing.
_PUBSPEC_NAME_RE = re.compile(r"^name:\s*([A-Za-z0-9_]+)\s*$", re.MULTILINE)
_DART_PKG_IMPORT_RE = re.compile(r"""^\s*(?:import|export)\s+['"]package:([A-Za-z0-9_]+)/([^'"]+)['"]""", re.MULTILINE)
_DART_REL_DIRECTIVE_RE = re.compile(r"""^\s*(?:import|export|part)\s+['"]([^'"]+\.dart)['"]""", re.MULTILINE)
_DART_PUBLIC_TYPE_RE = re.compile(
    r"^(?:abstract\s+|base\s+|final\s+|sealed\s+|interface\s+|mixin\s+)*"
    r"(?:class|enum|mixin|typedef|extension)\s+([A-Z][A-Za-z0-9_]*)\b",
    re.MULTILINE,
)
_DART_PUBLIC_TOP_DECL_RE = re.compile(
    r"^(?:final|const)\s+(?:[A-Za-z0-9_<>,?.\s]+\s+)?([a-z][A-Za-z0-9_]*)\s*=",
    re.MULTILINE,
)
_DART_PUBLIC_FUNC_RE = re.compile(
    r"^(?:Future<[^>]+>|Stream<[^>]+>|void|bool|int|double|String|[A-Z][A-Za-z0-9_<>?]*)\s+"
    r"([a-z][A-Za-z0-9_]*)\s*(?:<[^>]+>)?\s*\(",
    re.MULTILINE,
)
_EVENT_CLASS_RE = re.compile(r"\bclass\s+([A-Z][A-Za-z0-9_]*Event)\b")
_EVENT_EMIT_TEMPLATE = r"(?:\b(?:emit|publish|add)\s*\(\s*(?:const\s+)?{ev}\b|\b{ev}\s*\()"
_EVENT_SUB_TEMPLATE = r"(?:\bon\s*<\s*{ev}\s*>|\bis\s+{ev}\b|\bcase\s+{ev}\b)"

# Suite-to-module attribution metadata (used by both CI summaries and release triage).
SUITE_MODULE_ATTRIBUTION: Dict[str, List[str]] = {
    "smb_align": ["adapter_sources", "smb_connect", "engine_subtitle", "engine_vfs"],
    "smb_modal_keyboard": ["feature_import", "feature_player", "adapter_sources", "smb_connect"],
    "subtitle_layout": ["feature_player", "core_style", "engine_subtitle"],
    "playback_progress": ["feature_player", "adapter_media", "adapter_storage", "engine_playback"],
    "clip_save": ["feature_player", "adapter_media", "adapter_storage", "echo_app (platform_audio_extractor)"],
}

# Integration test filename -> iOS suite name mapping (dynamic match by basename).
INTEGRATION_TEST_TO_SUITE: Dict[str, str] = {
    "smb_align_and_proxy_e2e_test.dart": "smb_align",
    "issue296_ios_modal_keyboard_smb_e2e_test.dart": "smb_modal_keyboard",
    "mobile_subtitle_layout_e2e_test.dart": "subtitle_layout",
    "playback_progress_e2e_test.dart": "playback_progress",
    "issue131_clip_save_e2e_test.dart": "clip_save",
}

ZERO_SHA = "0" * 40


def _norm_rel(path: str) -> str:
    s = path.replace("\\", "/").strip()
    while s.startswith("./"):
        s = s[2:]
    return s.lstrip("/")


@dataclasses.dataclass
class DartPackage:
    name: str
    path: str  # POSIX relative dir, e.g. "packages/feature_player"
    is_workspace: bool
    is_flutter: bool
    uses_sqlite3: bool
    has_test_dir: bool
    test_files: List[str]  # repo-relative POSIX paths
    ws_deps: Set[str]
    is_app_root: bool = False


@dataclasses.dataclass
class RepoGraph:
    root: Path
    workspace_paths: Set[str]
    packages: Dict[str, DartPackage]  # keyed by package name
    packages_by_path: Dict[str, DartPackage]  # keyed by POSIX rel dir
    direct_dependents: Dict[str, Set[str]]
    transitive_dependents: Dict[str, Set[str]]
    node_modules: Dict[str, str]  # dir -> name (from package.json)
    python_test_roots: List[str]  # dirs containing tests/test_*.py (e.g. "tool/ci", "tool/f3_eval")
    event_publishers: Dict[str, Set[str]]  # event_name -> set of repo-relative file paths
    event_subscribers: Dict[str, Set[str]]  # event_name -> set of package names
    app_root_pkg: Optional[str]


def _parse_root_workspace_paths(root_pubspec: Path) -> Set[str]:
    if not root_pubspec.is_file():
        return set()
    ws: Set[str] = set()
    in_ws = False
    for raw in root_pubspec.read_text(encoding="utf-8", errors="replace").splitlines():
        if re.match(r"^workspace:\s*$", raw):
            in_ws = True
            continue
        if in_ws:
            if re.match(r"^\S", raw):
                in_ws = False
                continue
            m = re.match(r"^\s*-\s*([^\s#]+)", raw)
            if m:
                ws.add(_norm_rel(m.group(1)).rstrip("/"))
    return ws


def _parse_pubspec_deps(pubspec_path: Path) -> Tuple[str, Set[str], Set[str]]:
    txt = pubspec_path.read_text(encoding="utf-8", errors="replace")
    nm = _PUBSPEC_NAME_RE.search(txt)
    name = nm.group(1) if nm else pubspec_path.parent.name
    deps: Set[str] = set()
    dev_deps: Set[str] = set()
    section: Optional[str] = None
    for line in txt.splitlines():
        if re.match(r"^dependencies:\s*$", line):
            section = "dependencies"
            continue
        if re.match(r"^dev_dependencies:\s*$", line):
            section = "dev_dependencies"
            continue
        if re.match(r"^\S", line):
            section = None
            continue
        if section:
            m = re.match(r"^  ([A-Za-z0-9_]+):", line)
            if m:
                if section == "dependencies":
                    deps.add(m.group(1))
                else:
                    dev_deps.add(m.group(1))
    return name, deps, dev_deps


def _discover_repo_graph(repo_root: Path) -> RepoGraph:
    root = repo_root.resolve()
    workspace_paths = _parse_root_workspace_paths(root / "pubspec.yaml")

    raw_pkgs: List[Tuple[str, str, Set[str], Set[str]]] = []
    node_modules: Dict[str, str] = {}
    python_test_roots_set: Set[str] = set()

    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = sorted(d for d in dirnames if d not in SKIP_WALK_DIRS)
        rel_dir = _norm_rel(os.path.relpath(dirpath, root))
        if rel_dir == ".":
            rel_dir = ""

        if "pubspec.yaml" in filenames and rel_dir != "":
            name, deps, dev_deps = _parse_pubspec_deps(Path(dirpath) / "pubspec.yaml")
            raw_pkgs.append((name, rel_dir, deps, dev_deps))

        if "package.json" in filenames and rel_dir != "":
            pkg_json = Path(dirpath) / "package.json"
            try:
                data = json.loads(pkg_json.read_text(encoding="utf-8", errors="replace"))
                mod_name = str(data.get("name") or Path(dirpath).name)
            except Exception:
                mod_name = Path(dirpath).name
            node_modules[rel_dir] = mod_name

        if rel_dir.endswith("/tests") or rel_dir == "tests":
            if any(fn.startswith("test_") and fn.endswith(".py") for fn in filenames):
                parent_rel = _norm_rel(os.path.dirname(rel_dir))
                if parent_rel:
                    python_test_roots_set.add(parent_rel)

    all_pkg_names = {name for name, _, _, _ in raw_pkgs}
    packages: Dict[str, DartPackage] = {}
    packages_by_path: Dict[str, DartPackage] = {}

    for name, rel_dir, deps, dev_deps in sorted(raw_pkgs, key=lambda x: x[1]):
        all_deps = deps | dev_deps
        ws_deps = {d for d in all_deps if d in all_pkg_names and d != name}
        is_flutter = ("flutter" in all_deps) or ("flutter_test" in all_deps)
        uses_sqlite3 = "sqlite3" in all_deps
        test_dir = root / rel_dir / "test"
        test_files: List[str] = []
        if test_dir.is_dir():
            for td, tdirs, tfiles in os.walk(test_dir):
                tdirs[:] = sorted(d for d in tdirs if d not in SKIP_WALK_DIRS)
                for fn in sorted(tfiles):
                    if fn.endswith("_test.dart"):
                        test_files.append(_norm_rel(os.path.relpath(os.path.join(td, fn), root)))
        pkg = DartPackage(
            name=name,
            path=rel_dir,
            is_workspace=(rel_dir in workspace_paths),
            is_flutter=is_flutter,
            uses_sqlite3=uses_sqlite3,
            has_test_dir=bool(test_files),
            test_files=test_files,
            ws_deps=ws_deps,
        )
        packages[name] = pkg
        packages_by_path[rel_dir] = pkg

    # Detect composition-root app package dynamically:
    # A Flutter workspace package under apps/ (or depending on >= 50% of other workspace packages).
    ws_count = sum(1 for p in packages.values() if p.is_workspace)
    app_root_pkg: Optional[str] = None
    best_dep_count = -1
    for p in packages.values():
        if p.is_workspace and p.is_flutter and len(p.ws_deps) >= max(3, ws_count // 2):
            if len(p.ws_deps) > best_dep_count:
                best_dep_count = len(p.ws_deps)
                app_root_pkg = p.name
    if app_root_pkg:
        packages[app_root_pkg].is_app_root = True

    direct_dependents: Dict[str, Set[str]] = {name: set() for name in packages}
    for p in packages.values():
        for dep in p.ws_deps:
            if dep in direct_dependents:
                direct_dependents[dep].add(p.name)

    transitive_dependents: Dict[str, Set[str]] = {}
    for name in packages:
        seen: Set[str] = set()
        stack = list(direct_dependents[name])
        while stack:
            cur = stack.pop()
            if cur not in seen:
                seen.add(cur)
                stack.extend(direct_dependents.get(cur, ()))
        transitive_dependents[name] = seen

    event_publishers, event_subscribers = _discover_domain_event_edges(root, packages)

    return RepoGraph(
        root=root,
        workspace_paths=workspace_paths,
        packages=packages,
        packages_by_path=packages_by_path,
        direct_dependents=direct_dependents,
        transitive_dependents=transitive_dependents,
        node_modules=node_modules,
        python_test_roots=sorted(python_test_roots_set),
        event_publishers=event_publishers,
        event_subscribers=event_subscribers,
        app_root_pkg=app_root_pkg,
    )


def _discover_domain_event_edges(
    root: Path,
    packages: Dict[str, DartPackage],
) -> Tuple[Dict[str, Set[str]], Dict[str, Set[str]]]:
    """Scan Dart sources to auto-discover DomainEventBus publish/subscribe edges."""
    event_names: Set[str] = set()
    lib_texts: Dict[str, Tuple[str, str]] = {}  # rel_file -> (pkg_name, text)

    for pkg in packages.values():
        lib_dir = root / pkg.path / "lib"
        if not lib_dir.is_dir():
            continue
        for dp, dnames, fnames in os.walk(lib_dir):
            dnames[:] = sorted(d for d in dnames if d not in SKIP_WALK_DIRS)
            for fn in sorted(fnames):
                if not fn.endswith(".dart"):
                    continue
                fp = Path(dp) / fn
                rel = _norm_rel(os.path.relpath(fp, root))
                txt = fp.read_text(encoding="utf-8", errors="replace")
                lib_texts[rel] = (pkg.name, txt)
                if "DomainEvent" in txt or "domain_event" in rel:
                    for m in _EVENT_CLASS_RE.finditer(txt):
                        ev = m.group(1)
                        if ev != "DomainEvent":
                            event_names.add(ev)

    publishers: Dict[str, Set[str]] = {ev: set() for ev in event_names}
    subscribers: Dict[str, Set[str]] = {ev: set() for ev in event_names}
    if not event_names:
        return publishers, subscribers

    emit_res = {ev: re.compile(_EVENT_EMIT_TEMPLATE.format(ev=re.escape(ev))) for ev in event_names}
    sub_res = {ev: re.compile(_EVENT_SUB_TEMPLATE.format(ev=re.escape(ev))) for ev in event_names}

    for rel, (pkg_name, txt) in lib_texts.items():
        if "Event" not in txt:
            continue
        for ev in event_names:
            if ev not in txt:
                continue
            if emit_res[ev].search(txt):
                publishers[ev].add(rel)
            if sub_res[ev].search(txt):
                subscribers[ev].add(pkg_name)

    return publishers, subscribers


def _find_owning_package(graph: RepoGraph, rel_path: str) -> Optional[DartPackage]:
    # Longest prefix match so nested packages work automatically.
    best: Optional[DartPackage] = None
    for pkg_path, pkg in graph.packages_by_path.items():
        if rel_path == pkg_path or rel_path.startswith(pkg_path + "/"):
            if best is None or len(pkg_path) > len(best.path):
                best = pkg
    return best


def _is_doc_only_path(rel_path: str) -> bool:
    if rel_path in DOC_ONLY_EXACT:
        return True
    if any(rel_path.startswith(pref) for pref in DOC_ONLY_PREFIXES):
        return True
    if rel_path.endswith(".md") and not rel_path.startswith(".github/"):
        return True
    return False


def _resolve_intra_package_lib_graph(
    root: Path,
    pkg: DartPackage,
) -> Tuple[Dict[str, Set[str]], Dict[str, Set[str]]]:
    """Return (reverse_lib_imports, lib_symbols) for Dart files under `<pkg>/lib/`."""
    lib_root = root / pkg.path / "lib"
    lib_files: List[str] = []
    if lib_root.is_dir():
        for dp, dnames, fnames in os.walk(lib_root):
            dnames[:] = sorted(d for d in dnames if d not in SKIP_WALK_DIRS)
            for fn in sorted(fnames):
                if fn.endswith(".dart"):
                    lib_files.append(_norm_rel(os.path.relpath(os.path.join(dp, fn), root)))

    lib_set = set(lib_files)
    rev: Dict[str, Set[str]] = {f: set() for f in lib_files}
    syms: Dict[str, Set[str]] = {}
    pkg_prefix = f"package:{pkg.name}/"

    for rel in lib_files:
        txt = (root / rel).read_text(encoding="utf-8", errors="replace")
        # Extract imports/exports/parts
        targets: Set[str] = set()
        for m in _DART_PKG_IMPORT_RE.finditer(txt):
            if m.group(1) == pkg.name:
                cand = _norm_rel(f"{pkg.path}/lib/{m.group(2)}")
                targets.add(cand)
        for m in _DART_REL_DIRECTIVE_RE.finditer(txt):
            raw_imp = m.group(1)
            if raw_imp.startswith("package:") or raw_imp.startswith("dart:"):
                continue
            cand = _norm_rel(os.path.normpath(os.path.join(os.path.dirname(rel), raw_imp)))
            targets.add(cand)
        for t in targets:
            if t in lib_set and t != rel:
                rev[t].add(rel)

        # Extract public symbols for barrel-importing tests
        s: Set[str] = set()
        s.update(_DART_PUBLIC_TYPE_RE.findall(txt))
        s.update(
            ident
            for ident in _DART_PUBLIC_TOP_DECL_RE.findall(txt)
            if not ident.startswith("_") and len(ident) >= 4
        )
        s.update(
            ident
            for ident in _DART_PUBLIC_FUNC_RE.findall(txt)
            if not ident.startswith("_") and len(ident) >= 5
        )
        syms[rel] = s

    # Also treat barrel export `lib/<pkg>.dart` explicitly by excluding it from transitive fan-out
    # when tracing leaf-file references (otherwise every file exported by the barrel appears to affect everything).
    barrel = f"{pkg.path}/lib/{pkg.name}.dart"
    if barrel in rev:
        for k in rev:
            rev[k].discard(barrel)

    return rev, syms


def _select_large_package_tests(
    root: Path,
    pkg: DartPackage,
    changed_files_in_pkg: List[str],
) -> Optional[List[str]]:
    """Return subset of repo-relative test files to run for `pkg`, or None for ALL tests.

    Fail-closed: returns None (run full package) whenever unsure.
    """
    if not pkg.test_files:
        return []

    # Case 1: Only *_test.dart files inside `<pkg>/test/` changed.
    test_prefix = f"{pkg.path}/test/"
    if all(f.startswith(test_prefix) for f in changed_files_in_pkg):
        if all(f.endswith("_test.dart") for f in changed_files_in_pkg):
            existing = sorted(f for f in changed_files_in_pkg if (root / f).is_file())
            if existing:
                return existing
        # Non-test helper under test/ changed -> run all tests in package (fail-closed).
        return None

    # Only slice lib changes for large packages (>= threshold test files).
    if len(pkg.test_files) < LARGE_PKG_SLICE_THRESHOLD:
        return None

    barrel = f"{pkg.path}/lib/{pkg.name}.dart"
    lib_prefix = f"{pkg.path}/lib/"
    changed_lib_files: List[str] = []
    for f in changed_files_in_pkg:
        if f.startswith(test_prefix):
            continue
        if not f.startswith(lib_prefix) or not f.endswith(".dart"):
            # pubspec.yaml, assets, l10n, native files, etc. -> full package tests.
            return None
        if f == barrel or not (root / f).is_file():
            return None
        changed_lib_files.append(f)

    if not changed_lib_files:
        return None

    rev_lib, lib_syms = _resolve_intra_package_lib_graph(root, pkg)
    affected_libs: Set[str] = set()
    stack = list(changed_lib_files)
    while stack:
        cur = stack.pop()
        if cur not in affected_libs:
            affected_libs.add(cur)
            stack.extend(rev_lib.get(cur, ()))

    affected_syms: Set[str] = set()
    for lf in affected_libs:
        affected_syms.update(lib_syms.get(lf, ()))

    if not affected_syms:
        return None

    sym_pattern = re.compile(r"\b(?:" + "|".join(re.escape(s) for s in sorted(affected_syms)) + r")\b")
    direct_import_targets = {
        lf[len(f"{pkg.path}/lib/") :] for lf in affected_libs if lf.startswith(f"{pkg.path}/lib/")
    }

    matched: Set[str] = set()
    # Include any directly modified test files too.
    for f in changed_files_in_pkg:
        if f.startswith(test_prefix) and f.endswith("_test.dart") and (root / f).is_file():
            matched.add(f)

    for tf in pkg.test_files:
        txt = (root / tf).read_text(encoding="utf-8", errors="replace")
        hit = False
        for m in _DART_PKG_IMPORT_RE.finditer(txt):
            if m.group(1) == pkg.name and m.group(2) in direct_import_targets:
                hit = True
                break
        if not hit and sym_pattern.search(txt):
            hit = True
        if hit:
            matched.add(tf)

    # Fail-closed guard: 0 matches or >= 80% coverage -> run whole package cleanly.
    if not matched or len(matched) >= int(len(pkg.test_files) * 0.80):
        return None
    return sorted(matched)


def _select_app_root_tests(
    graph: RepoGraph,
    app_pkg: DartPackage,
    changed_app_files: List[str],
    affected_non_app_packages: Set[str],
    force_full_app: bool,
) -> Optional[List[str]]:
    """Return subset of `apps/echo_app/test/*_test.dart` files, or None for ALL app tests."""
    if force_full_app or not app_pkg.test_files:
        return None

    root = graph.root
    test_prefix = f"{app_pkg.path}/test/"
    lib_prefix = f"{app_pkg.path}/lib/"
    int_prefix = f"{app_pkg.path}/integration_test/"
    drv_prefix = f"{app_pkg.path}/test_driver/"

    # Check if any changed file in app_root requires full app unit tests.
    changed_app_lib_files: List[str] = []
    changed_app_test_files: List[str] = []
    for f in changed_app_files:
        if f.startswith(int_prefix) or f.startswith(drv_prefix):
            # Integration tests are routed to iOS E2E; don't force all 46 unit tests unless lib also changed.
            continue
        if f.startswith(f"{app_pkg.path}/ios/") or f.startswith(f"{app_pkg.path}/windows/") or f.startswith(f"{app_pkg.path}/macos/"):
            # Platform native changes route to platform builds; keep smoke tests at minimum.
            continue
        if f.startswith(test_prefix):
            if f.endswith("_test.dart") and (root / f).is_file():
                changed_app_test_files.append(f)
            else:
                return None  # test helper changed -> full app tests
            continue
        if f.startswith(lib_prefix) and f.endswith(".dart"):
            if f.startswith(f"{app_pkg.path}/lib/l10n/") or f.endswith("/main.dart") or f.endswith("/echo_app.dart"):
                return None
            if not (root / f).is_file():
                return None
            # Auto-detect composition-root hub files: any file importing >= 4 workspace packages.
            txt = (root / f).read_text(encoding="utf-8", errors="replace")
            imported_ws = {
                m.group(1) for m in _DART_PKG_IMPORT_RE.finditer(txt) if m.group(1) in graph.packages
            }
            if len(imported_ws) >= 4:
                return None
            changed_app_lib_files.append(f)
            continue
        # pubspec.yaml, assets, l10n.yaml, etc. -> full app tests (fail-closed)
        return None

    # Test-only edits inside echo_app/test/ with no upstream package changes -> run ONLY those test files!
    if changed_app_test_files and not changed_app_lib_files and not affected_non_app_packages:
        return sorted(set(changed_app_test_files))

    selected: Set[str] = set(changed_app_test_files)

    # 1. Static import match for affected non-app packages.
    if affected_non_app_packages:
        # Escalate to full app tests when >= 3 feature packages are affected.
        affected_features = {p for p in affected_non_app_packages if p.startswith("feature_")}
        if len(affected_features) >= 3:
            return None
        for tf in app_pkg.test_files:
            txt = (root / tf).read_text(encoding="utf-8", errors="replace")
            imps = {m.group(1) for m in _DART_PKG_IMPORT_RE.finditer(txt)}
            if imps & affected_non_app_packages:
                selected.add(tf)

    # 2. Leaf lib files inside apps/echo_app/lib/src/: reverse import + symbol match.
    if changed_app_lib_files:
        rev_lib, lib_syms = _resolve_intra_package_lib_graph(root, app_pkg)
        affected_libs: Set[str] = set()
        stack = list(changed_app_lib_files)
        while stack:
            cur = stack.pop()
            if cur not in affected_libs:
                affected_libs.add(cur)
                stack.extend(rev_lib.get(cur, ()))
        # If reverse fan-out reaches a hub file, fall back to full app tests!
        for lf in affected_libs:
            txt = (root / lf).read_text(encoding="utf-8", errors="replace")
            imported_ws = {
                m.group(1) for m in _DART_PKG_IMPORT_RE.finditer(txt) if m.group(1) in graph.packages
            }
            if len(imported_ws) >= 4 or lf.endswith("/echo_app.dart") or lf.endswith("/main.dart"):
                return None

        affected_rel_libs = {lf[len(lib_prefix) :] for lf in affected_libs if lf.startswith(lib_prefix)}
        affected_syms: Set[str] = set()
        for lf in affected_libs:
            affected_syms.update(lib_syms.get(lf, ()))
        sym_pat = (
            re.compile(r"\b(?:" + "|".join(re.escape(s) for s in sorted(affected_syms)) + r")\b")
            if affected_syms
            else None
        )
        matched_for_leaf = 0
        for tf in app_pkg.test_files:
            txt = (root / tf).read_text(encoding="utf-8", errors="replace")
            hit = False
            for m in _DART_PKG_IMPORT_RE.finditer(txt):
                if m.group(1) == app_pkg.name and m.group(2) in affected_rel_libs:
                    hit = True
                    break
            if not hit and sym_pat and sym_pat.search(txt):
                hit = True
            if hit:
                selected.add(tf)
                matched_for_leaf += 1
        if matched_for_leaf == 0:
            # Fail-closed if a changed echo_app/lib/src file matched zero tests.
            return None

    # Always add mandatory composition-root smoke tests whenever any code affects echo_app.
    if selected or affected_non_app_packages or changed_app_lib_files:
        for base in APP_SMOKE_TEST_BASENAMES:
            cand = f"{app_pkg.path}/test/{base}"
            if cand in app_pkg.test_files:
                selected.add(cand)

    if not selected:
        return []
    if len(selected) >= int(len(app_pkg.test_files) * 0.85):
        return None
    return sorted(selected)


def _git_changed_files(
    repo_root: Path,
    event: str,
    base_sha: str,
    head_sha: str,
) -> Tuple[Optional[List[str]], str]:
    """Return (changed_files_list, reason_detail). None indicates git failure (must fail-closed)."""
    def _run_git(args: Sequence[str]) -> Tuple[int, str]:
        proc = subprocess.run(
            ["git", *args],
            cwd=str(repo_root),
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            errors="replace",
        )
        return proc.returncode, proc.stdout

    if event == "local":
        base = base_sha.strip() or "origin/master"
        rc1, out1 = _run_git(["diff", "--name-only", f"{base}...HEAD"])
        rc2, out2 = _run_git(["diff", "--name-only"])
        rc3, out3 = _run_git(["diff", "--name-only", "--cached"])
        rc4, out4 = _run_git(["ls-files", "--others", "--exclude-standard"])
        if rc1 != 0:
            # Fallback to working tree diff if origin/master missing
            rc1, out1 = _run_git(["diff", "--name-only", "HEAD~1..HEAD"])
            if rc1 != 0:
                return None, f"local_git_diff_failed(base={base})"
        files = {
            _norm_rel(line)
            for out in (out1, out2, out3, out4)
            for line in out.splitlines()
            if line.strip()
        }
        return sorted(files), f"local_diff_vs_{base}"

    if event == "pull_request":
        if not base_sha or base_sha == ZERO_SHA:
            return None, "missing_pr_base_sha"
        rc, out = _run_git(["diff", "--name-only", f"{base_sha}...{head_sha}"])
        if rc != 0:
            # Try two-dot diff in case merge-base is unavailable on shallow clone.
            rc2, out2 = _run_git(["diff", "--name-only", base_sha, head_sha])
            if rc2 != 0:
                return None, f"pr_git_diff_failed({base_sha[:7]}..{head_sha[:7]})"
            out = out2
        files = sorted({_norm_rel(l) for l in out.splitlines() if l.strip()})
        if not files:
            return None, "empty_pr_diff_fail_closed"
        return files, f"pr_diff_{base_sha[:7]}..{head_sha[:7]}"

    if event == "push":
        eff_base = base_sha.strip()
        if not eff_base or eff_base == ZERO_SHA:
            # First push / missing before SHA -> try HEAD~1 only if parent exists, else fail-closed.
            rc_p, parent_out = _run_git(["rev-parse", "--verify", f"{head_sha}^"])
            if rc_p != 0 or not parent_out.strip():
                return None, "push_missing_before_and_parent"
            eff_base = parent_out.strip()
        rc, out = _run_git(["diff", "--name-only", f"{eff_base}..{head_sha}"])
        if rc != 0:
            return None, f"push_git_diff_failed({eff_base[:7]}..{head_sha[:7]})"
        files = sorted({_norm_rel(l) for l in out.splitlines() if l.strip()})
        if not files:
            return None, "empty_push_diff_fail_closed"
        return files, f"push_diff_{eff_base[:7]}..{head_sha[:7]}"

    return None, f"unsupported_event_{event}"


def _make_full_plan(
    graph: RepoGraph,
    *,
    reason: str,
    changed_files: Optional[List[str]] = None,
    labels: Optional[List[str]] = None,
    event: str = "",
) -> Dict[str, Any]:
    all_ws_pkgs = sorted(p.name for p in graph.packages.values() if p.is_workspace and p.has_test_dir)
    run_smb_strict = "smb_connect" in graph.packages
    run_ci_py_tests = "tool/ci" in graph.python_test_roots
    module_matrix: List[Dict[str, Any]] = [
        {
            "platform": "dart",
            "module": p_name,
            "path": graph.packages[p_name].path,
            "kind": "package",
            "is_flutter": graph.packages[p_name].is_flutter,
        }
        for p_name in all_ws_pkgs
        if p_name in graph.packages
    ]
    if run_smb_strict:
        module_matrix.append(
            {
                "platform": "dart",
                "module": "smb_connect_strict",
                "path": "third_party/smb_connect",
                "kind": "smb_strict",
                "is_flutter": False,
            }
        )
    if run_ci_py_tests and (graph.root / "tool" / "ci" / "tests").is_dir():
        module_matrix.append(
            {
                "platform": "python",
                "module": "tool_ci_tests",
                "path": "tool/ci/tests",
                "kind": "python",
                "is_flutter": False,
            }
        )
    ios_module_matrix = [{"platform": "ios", "module": s} for s in _sort_ios_suites_lpt(ALL_IOS_SUITES)]
    windows_module_matrix = [dict(m) for m in WINDOWS_NATIVE_MODULES]
    return {
        "schema_version": SCHEMA_VERSION,
        "event": event,
        "mode": "full",
        "reason": reason,
        "changed_files": changed_files or [],
        "labels": labels or [],
        "unmapped_paths": [],
        "unmapped_error": False,
        "unregistered_integration_tests": [],
        "unregistered_tool_py_scripts": [],
        "contract_violations": [],
        "python_compile_targets": [],
        "run_registry_gate": True,
        "discovered_package_count": len(graph.packages),
        "run_arch_guard": True,
        "run_dart_analyze": True,
        "run_unit_tests": True,
        "full_unit": True,
        "affected_packages": all_ws_pkgs,
        "package_test_targets": {p: "ALL" for p in all_ws_pkgs},
        "module_matrix": module_matrix,
        "ios_module_matrix": ios_module_matrix,
        "windows_module_matrix": windows_module_matrix,
        "run_smb_strict": run_smb_strict,
        "run_ci_py_tests": run_ci_py_tests,
        "run_f3_eval_tests": False,
        "run_backend": bool(graph.node_modules),
        "run_windows": True,
        "run_ios_release": True,
        "run_ios_sim_build": True,
        "group_a_suites": list(ALL_GROUP_A_SUITES),
        "group_b_suites": list(ALL_GROUP_B_SUITES),
        "full_ios": True,
        "domain_event_triggers": [],
    }


def resolve_scope(
    repo_root: Path,
    *,
    event: str = "pull_request",
    base_sha: str = "",
    head_sha: str = "HEAD",
    changed_files: Optional[Sequence[str]] = None,
    labels: Sequence[str] = (),
    dispatch_mode: str = "auto",
    dispatch_ios_suites: str = "",
) -> Dict[str, Any]:
    """Compute the authoritative, fail-closed CI scope plan."""
    graph = _discover_repo_graph(repo_root)
    norm_labels = sorted({l.strip().lower() for l in labels if l.strip()})

    # Explicit workflow_dispatch full mode
    if event == "workflow_dispatch" and dispatch_mode == "full":
        return _make_full_plan(
            graph,
            reason="manual_dispatch_full",
            changed_files=[],
            labels=norm_labels,
            event=event,
        )

    # Obtain changed files
    if changed_files is not None:
        files = sorted({_norm_rel(f) for f in changed_files if f.strip()})
        diff_source = "explicit_changed_files"
    elif event == "workflow_dispatch":
        # workflow_dispatch in auto/fast mode inspects HEAD~1..HEAD if no explicit suites
        files, diff_source = _git_changed_files(repo_root, "push", "", head_sha)
        if files is None:
            return _make_full_plan(graph, reason=f"fallback_{diff_source}", labels=norm_labels, event=event)
    else:
        files, diff_source = _git_changed_files(repo_root, event, base_sha, head_sha)
        if files is None:
            return _make_full_plan(graph, reason=f"fallback_{diff_source}", labels=norm_labels, event=event)

    # Check label-driven hard full escalation (opt-in expansion ONLY)
    if any(lbl in {"ci:full", "full-regression", "release"} for lbl in norm_labels):
        return _make_full_plan(
            graph,
            reason="label_full_regression",
            changed_files=files,
            labels=norm_labels,
            event=event,
        )

    # Pure empty local diff
    if not files and event == "local":
        return {
            "schema_version": SCHEMA_VERSION,
            "event": event,
            "mode": "docs_only",
            "reason": "local_clean_working_tree",
            "changed_files": [],
            "labels": norm_labels,
            "unmapped_paths": [],
            "unregistered_integration_tests": [],
            "unregistered_tool_py_scripts": [],
            "contract_violations": [],
            "python_compile_targets": [],
            "run_registry_gate": False,
            "discovered_package_count": len(graph.packages),
            "run_arch_guard": False,
            "run_dart_analyze": False,
            "run_unit_tests": False,
            "full_unit": False,
            "affected_packages": [],
            "package_test_targets": {},
            "module_matrix": [],
            "ios_module_matrix": [],
            "windows_module_matrix": [],
            "unmapped_error": False,
            "run_smb_strict": False,
            "run_ci_py_tests": False,
            "run_f3_eval_tests": False,
            "run_backend": False,
            "run_windows": False,
            "run_ios_release": False,
            "run_ios_sim_build": False,
            "group_a_suites": [],
            "group_b_suites": [],
            "full_ios": False,
            "domain_event_triggers": [],
        }

    # Classify every changed file independently and union scopes.
    reasons: List[str] = []
    unmapped_paths: List[str] = []
    unregistered_integration_tests: List[str] = []
    unregistered_tool_py_scripts: List[str] = []
    contract_violations: List[str] = []
    python_compile_targets: List[str] = []
    registry_data, registry_load_errors = tr.load_registry(graph.root)
    dart_pkg_paths = sorted(graph.packages_by_path.keys())
    direct_dart_pkgs: Set[str] = set()
    changed_by_pkg: Dict[str, List[str]] = {}
    domain_event_triggers: List[str] = []

    run_arch_guard = False
    run_dart_analyze = False
    full_unit = False
    run_smb_strict = False
    run_ci_py_tests = False
    run_f3_eval_tests = False
    run_registry_gate = False
    run_backend = False
    run_windows = False
    run_ios_release = False
    group_a: Set[str] = set()
    group_b: Set[str] = set()
    non_doc_seen = False

    app_pkg_name = graph.app_root_pkg
    app_pkg_path = graph.packages[app_pkg_name].path if app_pkg_name else "apps/echo_app"

    for f in files:
        if _is_doc_only_path(f):
            continue
        non_doc_seen = True

        # 1. Global workspace config / lock files -> full cross-platform regression.
        if f in GLOBAL_ROOT_FILES:
            full_unit = True
            run_arch_guard = True
            run_dart_analyze = True
            run_smb_strict = True
            run_windows = True
            run_ios_release = True
            group_a.update(ALL_GROUP_A_SUITES)
            group_b.update(ALL_GROUP_B_SUITES)
            reasons.append(f"global_root_config:{f}")
            continue

        # 2. Workflows & CI tooling self-changes (fail-closed!).
        if f == ".github/workflows/ci.yml":
            full_unit = True
            run_arch_guard = True
            run_dart_analyze = True
            run_smb_strict = True
            run_ci_py_tests = True
            run_registry_gate = True
            run_backend = True
            run_windows = True
            run_ios_release = True
            group_a.update(ALL_GROUP_A_SUITES)
            group_b.update(ALL_GROUP_B_SUITES)
            reasons.append("workflow_self_change:ci.yml")
            continue

        if f.startswith(".github/workflows/") or f == ".github/release.yml":
            run_arch_guard = True
            run_ci_py_tests = True
            run_registry_gate = True
            reasons.append(f"workflow_change:{os.path.basename(f)}")
            continue

        if f.startswith("tool/ci/"):
            run_arch_guard = True
            run_ci_py_tests = True
            base = os.path.basename(f)
            if base in {
                "e2e_evidence.py",
                "ios_sim_drive.py",
                "ios_sim_bundle.py",
                "ios_e2e_harness.sh",
                "select_ios_sim.py",
                "extract_layout_shots.py",
                "proc_ops.py",
                "run_with_timeout.py",
                "run_with_timeout.sh",
            }:
                run_ios_release = True
                group_a.update(ALL_GROUP_A_SUITES)
                group_b.update(ALL_GROUP_B_SUITES)
                reasons.append(f"ios_ci_harness_change:{base}")
            elif base in {"scope_resolver.py", "run_scoped_tests.py"}:
                full_unit = True
                run_dart_analyze = True
                run_registry_gate = True
                reasons.append(f"scope_tooling_change:{base}")
            elif base in {"test_registry.py", "test_registry.json"}:
                run_registry_gate = True
                reasons.append(f"ci_registry_change:{base}")
            else:
                reasons.append(f"ci_tool_change:{base}")
            continue

        if f.startswith("tool/f3_eval/"):
            run_f3_eval_tests = True
            reasons.append("tool_f3_eval_change")
            continue

        if f.startswith("tool/"):
            run_arch_guard = True
            run_dart_analyze = True
            if f in {
                "tool/check_workflows.dart",
                "tool/check_test_registry.dart",
                "tool/check_workflows_test.dart",
            }:
                run_registry_gate = True
                reasons.append(f"workflow_guard_change:{os.path.basename(f)}")
            elif f.endswith(".py") and not any(
                f == py_root or f.startswith(py_root + "/")
                for py_root in graph.python_test_roots
            ):
                # Standalone tool/**/*.py MUST be explicitly registered in
                # test_registry.json (or cleanly deleted, verified via full audit).
                run_registry_gate = True
                exists_on_disk = (graph.root / f).is_file()
                if not exists_on_disk:
                    # Deleted/renamed script: skip per-file execution contract so
                    # legitimate removal is not blocked; verify's full audit catches
                    # any stale entry left in test_registry.json.
                    reasons.append(f"deleted_tool_py_audit:{os.path.basename(f)}")
                else:
                    python_compile_targets.append(f)
                    ok, tag, test_file_rel, errs = tr.classify_python_script(
                        graph.root,
                        registry_data,
                        f,
                        python_test_roots=graph.python_test_roots,
                        dart_package_paths=dart_pkg_paths,
                        run_py_compile=True,
                    )
                    if ok:
                        if f.startswith("tool/rehearsal/"):
                            run_ci_py_tests = True
                        # Schedule the actual test suite declared by invoked_by.test_file!
                        if test_file_rel:
                            suite_owner = tr.resolve_test_file_owner(
                                test_file_rel,
                                graph.python_test_roots,
                                dart_pkg_paths,
                            )
                            if suite_owner is not None:
                                kind_s, target_s = suite_owner
                                if kind_s == "python_root":
                                    if target_s == "tool/ci":
                                        run_ci_py_tests = True
                                    elif target_s == "tool/f3_eval":
                                        run_f3_eval_tests = True
                                elif kind_s == "dart_pkg_path":
                                    owner_pkg = graph.packages_by_path.get(target_s)
                                    if owner_pkg is not None:
                                        direct_dart_pkgs.add(owner_pkg.name)
                                        changed_by_pkg.setdefault(owner_pkg.name, []).append(
                                            test_file_rel
                                        )
                        reasons.append(f"tool_py_verified:{os.path.basename(f)}({tag})")
                    else:
                        unmapped_paths.append(f)
                        unregistered_tool_py_scripts.append(f)
                        contract_violations.extend(errs)
                        reasons.append(f"unregistered_tool_py_blocked:{os.path.basename(f)}")
            elif f.startswith("tool/rehearsal/"):
                run_ci_py_tests = True
                run_registry_gate = True
                reasons.append(f"tool_change:{f}")
            else:
                reasons.append(f"tool_change:{f}")
            continue

        # 3. Node / TS standalone modules (e.g. apps/echo_backend)
        matched_node = False
        for node_dir in graph.node_modules:
            if f == node_dir or f.startswith(node_dir + "/"):
                run_backend = True
                reasons.append(f"backend_module:{node_dir}")
                matched_node = True
                break
        if matched_node:
            continue

        # 4. Discovered Dart/Flutter packages (including third_party/ and any newly added module!).
        pkg = _find_owning_package(graph, f)
        if pkg is not None:
            run_arch_guard = True
            run_dart_analyze = True
            direct_dart_pkgs.add(pkg.name)
            changed_by_pkg.setdefault(pkg.name, []).append(f)

            # Package-specific native / E2E triggers
            if pkg.name == "smb_connect":
                run_smb_strict = True
                run_windows = True
                group_a.update({"smb_align", "smb_modal_keyboard"})
                reasons.append("third_party_smb_connect")
            elif pkg.name == "adapter_sources":
                run_smb_strict = True
                run_windows = True
                group_a.update({"smb_align", "smb_modal_keyboard"})
                reasons.append("adapter_sources_smb")
            elif pkg.name == "adapter_media":
                run_windows = True
                group_b.update({"playback_progress", "clip_save"})
                reasons.append("adapter_media_native")
            elif pkg.name == "engine_vfs":
                run_smb_strict = True
            elif pkg.name == app_pkg_name:
                rel_in_app = f[len(app_pkg_path) + 1 :]
                if rel_in_app.startswith("windows/"):
                    run_windows = True
                    reasons.append("windows_native_change")
                elif rel_in_app.startswith("ios/"):
                    run_ios_release = True
                    group_a.update(ALL_GROUP_A_SUITES)
                    group_b.update(ALL_GROUP_B_SUITES)
                    reasons.append("ios_native_change")
                elif rel_in_app.startswith("integration_test/") and rel_in_app.endswith(".dart"):
                    bn = os.path.basename(rel_in_app)
                    run_arch_guard = True
                    run_registry_gate = True
                    if not (graph.root / f).is_file():
                        # Clean deletion/rename: skip per-file registration check;
                        # verify's full audit catches any stale registry entry.
                        reasons.append(f"deleted_integration_test_audit:{bn}")
                    else:
                        cls, detail, errs = tr.classify_integration_test(
                            graph.root,
                            registry_data,
                            f,
                        )
                        if cls == "ci_ios_unified_runner":
                            group_a.update(ALL_GROUP_A_SUITES)
                            group_b.update(ALL_GROUP_B_SUITES)
                            reasons.append("ios_e2e_unified_runner")
                        elif cls == "ci_ios_suite" and detail:
                            if detail in ALL_GROUP_A_SUITES:
                                group_a.add(detail)
                            elif detail in ALL_GROUP_B_SUITES:
                                group_b.add(detail)
                            reasons.append(f"ios_e2e_suite:{detail}")
                        elif cls == "dedicated_workflow":
                            reasons.append(f"dedicated_workflow_registered:{bn}")
                        elif cls == "legacy_manual_qa":
                            reasons.append(f"legacy_manual_qa_baseline:{bn}")
                        else:
                            # Hard fail-closed: NEVER pretend ordinary full_unit or
                            # stock windows-build-test verified an unregistered or
                            # miswired integration_test/*.dart, and NEVER bloat
                            # unrelated macOS iOS E2E suites.
                            unmapped_paths.append(f)
                            unregistered_integration_tests.append(f)
                            contract_violations.extend(errs)
                            reasons.append(f"unregistered_integration_test_blocked:{bn}")
                elif rel_in_app.startswith("integration_test/"):
                    reasons.append(f"integration_test_asset:{os.path.basename(rel_in_app)}")
                elif rel_in_app.startswith("test_driver/"):
                    group_a.update(ALL_GROUP_A_SUITES)
                    group_b.update(ALL_GROUP_B_SUITES)
                    reasons.append("ios_e2e_driver_change")
                elif rel_in_app in {
                    "lib/src/dictation_sfx_player.dart",
                    "lib/src/adapters/media_kit_bootstrap.dart",
                    "lib/src/adapters/media_kit_cas_backend.dart",
                    "lib/src/cas_audio_player.dart",
                    "lib/src/startup_storage_root.dart",
                } or rel_in_app.startswith("lib/src/platform_"):
                    run_windows = True
                    reasons.append(f"app_platform_glue:{os.path.basename(rel_in_app)}")
                    if rel_in_app == "lib/src/platform_audio_extractor.dart":
                        group_b.add("clip_save")
                elif rel_in_app == "pubspec.yaml":
                    run_windows = True
                    run_ios_release = True
                    reasons.append("app_pubspec_change")
            continue

        # 5. Unmapped non-doc code path -> FAIL DIRECTLY (never silently fall back to full run!).
        unmapped_paths.append(f)
        reasons.append(f"unmapped_path_error:{f}")

    # Apply opt-in PR label expansions (additive only, never reduces).
    if "ci:full-unit" in norm_labels:
        full_unit = True
        run_dart_analyze = True
        run_arch_guard = True
        reasons.append("label:ci:full-unit")
    if "ci:windows" in norm_labels:
        run_windows = True
        reasons.append("label:ci:windows")
    if "ci:backend" in norm_labels:
        run_backend = True
        reasons.append("label:ci:backend")
    if "full-ios" in norm_labels or "ci:full-ios" in norm_labels:
        run_ios_release = True
        group_a.update(ALL_GROUP_A_SUITES)
        group_b.update(ALL_GROUP_B_SUITES)
        reasons.append("label:full-ios")
    if "e2e:group-a" in norm_labels:
        group_a.update(ALL_GROUP_A_SUITES)
        reasons.append("label:e2e:group-a")
    if "e2e:group-b" in norm_labels:
        group_b.update(ALL_GROUP_B_SUITES)
        reasons.append("label:e2e:group-b")
    for s in ALL_GROUP_A_SUITES:
        if f"e2e:{s}" in norm_labels:
            group_a.add(s)
            reasons.append(f"label:e2e:{s}")
    for s in ALL_GROUP_B_SUITES:
        if f"e2e:{s}" in norm_labels:
            group_b.add(s)
            reasons.append(f"label:e2e:{s}")
    for legacy, canonical in LEGACY_IOS_SUITE_ALIASES.items():
        if f"e2e:{legacy}" in norm_labels:
            if canonical in ALL_GROUP_A_SUITES:
                group_a.add(canonical)
            elif canonical in ALL_GROUP_B_SUITES:
                group_b.add(canonical)
            reasons.append(f"label:e2e:{legacy}->{canonical}")

    # Optional workflow_dispatch explicit iOS suite override (additive).
    if dispatch_ios_suites.strip():
        for tok in dispatch_ios_suites.split(","):
            raw_s = tok.strip()
            s = LEGACY_IOS_SUITE_ALIASES.get(raw_s, raw_s)
            if s == "all":
                group_a.update(ALL_GROUP_A_SUITES)
                group_b.update(ALL_GROUP_B_SUITES)
            elif s in ALL_GROUP_A_SUITES:
                group_a.add(s)
            elif s in ALL_GROUP_B_SUITES:
                group_b.add(s)

    # Pure docs-only PR/push (with no opt-in labels expanding it)
    if not non_doc_seen and not (
        full_unit or run_backend or run_windows or run_ios_release or group_a or group_b
    ):
        return {
            "schema_version": SCHEMA_VERSION,
            "event": event,
            "mode": "docs_only",
            "reason": f"docs_only({diff_source})",
            "changed_files": files,
            "labels": norm_labels,
            "unmapped_paths": [],
            "unregistered_integration_tests": [],
            "unregistered_tool_py_scripts": [],
            "contract_violations": [],
            "python_compile_targets": [],
            "run_registry_gate": False,
            "discovered_package_count": len(graph.packages),
            "run_arch_guard": False,
            "run_dart_analyze": False,
            "run_unit_tests": False,
            "full_unit": False,
            "affected_packages": [],
            "package_test_targets": {},
            "module_matrix": [],
            "ios_module_matrix": [],
            "windows_module_matrix": [],
            "unmapped_error": False,
            "run_smb_strict": False,
            "run_ci_py_tests": False,
            "run_f3_eval_tests": False,
            "run_backend": False,
            "run_windows": False,
            "run_ios_release": False,
            "run_ios_sim_build": False,
            "group_a_suites": [],
            "group_b_suites": [],
            "full_ios": False,
            "domain_event_triggers": [],
        }

    # Expand direct Dart packages to transitive dependents + DomainEventBus subscribers.
    affected_dart_pkgs: Set[str] = set()
    for pkg_name in sorted(direct_dart_pkgs):
        affected_dart_pkgs.add(pkg_name)
        # Skip transitive dependent expansion ONLY when changes inside pkg_name are strictly test-only.
        pkg_obj = graph.packages[pkg_name]
        pkg_files = changed_by_pkg.get(pkg_name, [])
        test_only = bool(pkg_files) and all(f.startswith(f"{pkg_obj.path}/test/") for f in pkg_files)
        if not test_only:
            affected_dart_pkgs.update(graph.transitive_dependents.get(pkg_name, set()))

    # Dynamic DomainEventBus cross-module propagation (file-level precision!).
    changed_file_set = set(files)
    for ev, pub_files in sorted(graph.event_publishers.items()):
        hit_pubs = sorted(pub_files & changed_file_set)
        if hit_pubs:
            subs = sorted(
                s for s in graph.event_subscribers.get(ev, set()) if s != app_pkg_name
            )
            for s in subs:
                if s not in affected_dart_pkgs:
                    affected_dart_pkgs.add(s)
                    domain_event_triggers.append(f"{ev}->{s}")

    # Shared contract root check: if a changed package is depended on by >= 80% of workspace packages
    # (e.g. core_foundation), escalate cleanly to full_unit.
    ws_pkg_count = sum(1 for p in graph.packages.values() if p.is_workspace)
    for pkg_name in direct_dart_pkgs:
        pkg_obj = graph.packages[pkg_name]
        pkg_files = changed_by_pkg.get(pkg_name, [])
        test_only = bool(pkg_files) and all(f.startswith(f"{pkg_obj.path}/test/") for f in pkg_files)
        if not test_only and len(graph.transitive_dependents.get(pkg_name, set())) >= max(
            1, int(ws_pkg_count * 0.80)
        ):
            full_unit = True
            reasons.append(f"shared_contract_root:{pkg_name}")

    # Build final package_test_targets map (workspace packages with tests).
    all_ws_test_pkgs = sorted(
        p.name for p in graph.packages.values() if p.is_workspace and p.has_test_dir
    )
    package_test_targets: Dict[str, Any] = {}

    if full_unit:
        for p in all_ws_test_pkgs:
            package_test_targets[p] = "ALL"
        affected_list = all_ws_test_pkgs
    else:
        non_app_affected = {
            p
            for p in affected_dart_pkgs
            if p != app_pkg_name and p in graph.packages and graph.packages[p].is_workspace
        }
        for p in sorted(non_app_affected):
            pkg_obj = graph.packages[p]
            if not pkg_obj.has_test_dir:
                continue
            if p in changed_by_pkg and not (non_app_affected & pkg_obj.ws_deps):
                # Directly modified leaf/isolated package: allow safe intra-package slicing.
                subset = _select_large_package_tests(graph.root, pkg_obj, changed_by_pkg[p])
                package_test_targets[p] = "ALL" if subset is None else subset
            else:
                # Downstream dependent of a changed upstream package -> run full package tests.
                package_test_targets[p] = "ALL"

        # Handle composition root (echo_app) with static-import slicing + mandatory smoke tests.
        if app_pkg_name and app_pkg_name in affected_dart_pkgs:
            app_obj = graph.packages[app_pkg_name]
            app_subset = _select_app_root_tests(
                graph,
                app_obj,
                changed_by_pkg.get(app_pkg_name, []),
                non_app_affected,
                force_full_app=False,
            )
            if app_subset is None:
                package_test_targets[app_pkg_name] = "ALL"
            elif app_subset:
                package_test_targets[app_pkg_name] = app_subset

        affected_list = sorted(package_test_targets.keys())

    # If the real repo's registry itself failed to load while the registry gate is active,
    # surface that as a hard contract violation.
    if (
        run_registry_gate
        and registry_load_errors
        and (
            (graph.root / ".github" / "workflows" / "ci.yml").is_file()
            or tr.REGISTRY_RELPATH in set(files)
        )
    ):
        for err in registry_load_errors:
            if err not in contract_violations:
                contract_violations.insert(0, err)

    # Preserve canonical suite ordering
    ordered_a = [s for s in ALL_GROUP_A_SUITES if s in group_a]
    ordered_b = [s for s in ALL_GROUP_B_SUITES if s in group_b]
    run_ios_sim_build = bool(ordered_a or ordered_b)
    full_ios = bool(run_ios_release or run_ios_sim_build)
    unique_py_compile = sorted(set(python_compile_targets))
    run_unit_tests = bool(
        package_test_targets
        or run_smb_strict
        or run_ci_py_tests
        or run_f3_eval_tests
        or run_registry_gate
        or contract_violations
        or unique_py_compile
    )

    mode = "full" if (full_unit and run_windows and run_ios_release and len(ordered_a) == len(ALL_GROUP_A_SUITES) and len(ordered_b) == len(ALL_GROUP_B_SUITES)) else "selective"
    if affected_list and not any(r.startswith("affected_pkgs:") for r in reasons):
        reasons.append("affected_pkgs:" + ",".join(affected_list[:4]) + ("..." if len(affected_list) > 4 else ""))
    if not reasons:
        reasons.append(diff_source)

    # Build explicit per-platform, per-module CI matrix (never silently runs full on unmapped paths).
    unmapped_error = bool(unmapped_paths)
    module_matrix: List[Dict[str, Any]] = []
    ios_module_matrix: List[Dict[str, Any]] = []
    windows_module_matrix: List[Dict[str, Any]] = []
    if unmapped_error:
        full_unit = False
        run_unit_tests = False
        package_test_targets = {}
        affected_list = []
        ordered_a = []
        ordered_b = []
        run_ios_sim_build = False
        full_ios = False
        mode = "unmapped_error"
    else:
        for p_name in affected_list:
            pkg_obj = graph.packages.get(p_name)
            if pkg_obj is None:
                continue
            module_matrix.append(
                {
                    "platform": "dart",
                    "module": p_name,
                    "path": pkg_obj.path,
                    "kind": "package",
                    "is_flutter": pkg_obj.is_flutter,
                }
            )
        if run_smb_strict:
            module_matrix.append(
                {
                    "platform": "dart",
                    "module": "smb_connect_strict",
                    "path": "third_party/smb_connect",
                    "kind": "smb_strict",
                    "is_flutter": False,
                }
            )
        if run_ci_py_tests and (graph.root / "tool" / "ci" / "tests").is_dir():
            module_matrix.append(
                {
                    "platform": "python",
                    "module": "tool_ci_tests",
                    "path": "tool/ci/tests",
                    "kind": "python",
                    "is_flutter": False,
                }
            )
        if run_f3_eval_tests and (graph.root / "tool" / "f3_eval" / "tests").is_dir():
            module_matrix.append(
                {
                    "platform": "python",
                    "module": "tool_f3_eval_tests",
                    "path": "tool/f3_eval/tests",
                    "kind": "python",
                    "is_flutter": False,
                }
            )
        for s in _sort_ios_suites_lpt(ordered_a + ordered_b):
            ios_module_matrix.append({"platform": "ios", "module": s})
        if run_windows:
            if mode == "full" or full_unit:
                windows_module_matrix = [dict(m) for m in WINDOWS_NATIVE_MODULES]
            else:
                affected_win = [
                    dict(m) for m in WINDOWS_NATIVE_MODULES if m["module"] in affected_dart_pkgs
                ]
                windows_module_matrix = affected_win if affected_win else [dict(m) for m in WINDOWS_NATIVE_MODULES]

    return {
        "schema_version": SCHEMA_VERSION,
        "event": event,
        "mode": mode,
        "reason": ";".join(dict.fromkeys(reasons))[:240],
        "changed_files": files,
        "labels": norm_labels,
        "unmapped_paths": unmapped_paths,
        "unmapped_error": unmapped_error,
        "unregistered_integration_tests": unregistered_integration_tests,
        "unregistered_tool_py_scripts": unregistered_tool_py_scripts,
        "contract_violations": contract_violations,
        "python_compile_targets": unique_py_compile,
        "run_registry_gate": run_registry_gate,
        "discovered_package_count": len(graph.packages),
        "run_arch_guard": run_arch_guard,
        "run_dart_analyze": run_dart_analyze,
        "run_unit_tests": run_unit_tests,
        "full_unit": full_unit,
        "affected_packages": affected_list,
        "package_test_targets": package_test_targets,
        "module_matrix": module_matrix,
        "ios_module_matrix": ios_module_matrix,
        "windows_module_matrix": windows_module_matrix,
        "run_smb_strict": run_smb_strict,
        "run_ci_py_tests": run_ci_py_tests,
        "run_f3_eval_tests": run_f3_eval_tests,
        "run_backend": run_backend,
        "run_windows": run_windows,
        "run_ios_release": run_ios_release,
        "run_ios_sim_build": run_ios_sim_build,
        "group_a_suites": ordered_a,
        "group_b_suites": ordered_b,
        "full_ios": full_ios,
        "domain_event_triggers": domain_event_triggers,
    }


def _bool_str(val: bool) -> str:
    return "true" if val else "false"


def write_github_outputs(plan: Dict[str, Any], gh_output_path: str) -> None:
    lines = [
        f"mode={plan['mode']}",
        f"reason={plan['reason']}",
        f"run_arch_guard={_bool_str(plan['run_arch_guard'])}",
        f"run_dart_analyze={_bool_str(plan['run_dart_analyze'])}",
        f"run_unit_tests={_bool_str(plan['run_unit_tests'])}",
        f"full_unit={_bool_str(plan['full_unit'])}",
        f"affected_packages={','.join(plan['affected_packages'])}",
        f"run_smb_strict={_bool_str(plan['run_smb_strict'])}",
        f"run_ci_py_tests={_bool_str(plan['run_ci_py_tests'])}",
        f"run_f3_eval_tests={_bool_str(plan['run_f3_eval_tests'])}",
        f"run_backend={_bool_str(plan['run_backend'])}",
        f"run_windows={_bool_str(plan['run_windows'])}",
        f"run_ios_release={_bool_str(plan['run_ios_release'])}",
        f"run_ios_sim_build={_bool_str(plan['run_ios_sim_build'])}",
        f"group_a_suites={','.join(plan['group_a_suites'])}",
        f"group_b_suites={','.join(plan['group_b_suites'])}",
        f"full_ios={_bool_str(plan['full_ios'])}",
        f"unmapped_error={_bool_str(bool(plan.get('unmapped_error')))}",
        f"module_matrix_json={json.dumps(plan.get('module_matrix', []), separators=(',', ':'))}",
        f"ios_module_matrix_json={json.dumps(plan.get('ios_module_matrix', []), separators=(',', ':'))}",
        f"windows_module_matrix_json={json.dumps(plan.get('windows_module_matrix', []), separators=(',', ':'))}",
    ]
    with open(gh_output_path, "a", encoding="utf-8", newline="\n") as fh:
        for ln in lines:
            fh.write(ln + "\n")


def format_local_commands(plan: Dict[str, Any], repo_root: Path) -> List[str]:
    graph = _discover_repo_graph(repo_root)
    cmds: List[str] = []
    if plan["run_arch_guard"]:
        cmds.append("dart run tool/check_architecture.dart && dart run tool/check_workflows.dart")
    if plan["run_dart_analyze"]:
        cmds.append("dart analyze --fatal-infos apps packages tool")
    for pkg_name, target in plan["package_test_targets"].items():
        pkg = graph.packages.get(pkg_name)
        if not pkg:
            continue
        runner = "flutter test --no-pub -j 4" if pkg.is_flutter else "dart test"
        if target == "ALL":
            cmds.append(f"(cd {pkg.path} && {runner})")
        elif isinstance(target, list) and target:
            rel_files = [t[len(pkg.path) + 1 :] for t in target if t.startswith(pkg.path + "/")]
            cmds.append(f"(cd {pkg.path} && {runner} {' '.join(rel_files)})")
    if plan["run_smb_strict"]:
        cmds.append("(cd third_party/smb_connect && dart test)")
    if plan.get("run_registry_gate") or plan.get("contract_violations"):
        cmds.append("python3 tool/ci/test_registry.py --repo-root .")
    if plan.get("python_compile_targets"):
        py_args = " ".join(plan["python_compile_targets"])
        cmds.append(f"python3 -m py_compile {py_args}")
    if plan["run_ci_py_tests"]:
        cmds.append("python3 -m unittest discover -s tool/ci/tests -v")
    if plan["run_f3_eval_tests"]:
        cmds.append("python3 -m unittest discover -s tool/f3_eval/tests -v")
    if plan["run_backend"]:
        cmds.append("(cd apps/echo_backend && npm run typecheck && npm test)")
    return cmds


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Fresa dynamic selective CI scope resolver")
    parser.add_argument("--repo-root", default=".", help="Repository root path")
    parser.add_argument(
        "--event",
        default="local",
        choices=("pull_request", "push", "workflow_dispatch", "local"),
    )
    parser.add_argument("--base-sha", default="", help="Base commit SHA or ref")
    parser.add_argument("--head-sha", default="HEAD", help="Head commit SHA")
    parser.add_argument("--changed-files", default="", help="Comma-separated changed file paths (testing/override)")
    parser.add_argument("--changed-files-file", default="", help="File listing changed paths, one per line")
    parser.add_argument("--labels", default="", help="Comma-separated PR labels")
    parser.add_argument("--dispatch-mode", default="auto", choices=("auto", "full", "fast"))
    parser.add_argument("--dispatch-ios-suites", default="", help="Optional CSV of iOS E2E suites")
    parser.add_argument("--out-json", default="", help="Write full scope_plan.json to this path")
    parser.add_argument("--github-output", default="", help="Append flat outputs to GITHUB_OUTPUT")
    parser.add_argument("--emit-local-commands", action="store_true", help="Print local verification commands")
    args = parser.parse_args(argv)

    repo_root = Path(args.repo_root).resolve()
    explicit_files: Optional[List[str]] = None
    if args.changed_files_file:
        explicit_files = [
            ln.strip()
            for ln in Path(args.changed_files_file).read_text(encoding="utf-8").splitlines()
            if ln.strip()
        ]
    elif args.changed_files:
        explicit_files = [tok.strip() for tok in args.changed_files.split(",") if tok.strip()]

    labels = [tok.strip() for tok in args.labels.split(",") if tok.strip()]

    plan = resolve_scope(
        repo_root,
        event=args.event,
        base_sha=args.base_sha,
        head_sha=args.head_sha,
        changed_files=explicit_files,
        labels=labels,
        dispatch_mode=args.dispatch_mode,
        dispatch_ios_suites=args.dispatch_ios_suites,
    )

    if args.out_json:
        out_p = Path(args.out_json)
        out_p.parent.mkdir(parents=True, exist_ok=True)
        out_p.write_text(json.dumps(plan, indent=2) + "\n", encoding="utf-8", newline="\n")

    if args.github_output:
        write_github_outputs(plan, args.github_output)

    if args.emit_local_commands:
        print(f"# Scope: mode={plan['mode']} reason={plan['reason']}")
        print(f"# Affected packages ({len(plan['affected_packages'])}): {', '.join(plan['affected_packages']) or '(none)'}")
        for viol in plan.get("contract_violations") or []:
            print(f"# CONTRACT_VIOLATION (CI WILL FAIL CLOSED): {viol}")
        cmds = format_local_commands(plan, repo_root)
        if not cmds:
            print("# No local code test commands required (docs-only or clean tree).")
        for c in cmds:
            print(c)
    else:
        print(json.dumps(plan, indent=2))

    if plan.get("unmapped_paths"):
        sys.stderr.write(
            "ERROR: Unmapped code path(s) detected with no explicit module attribution.\n"
            "CI will NOT silently fall back to a full-platform test run.\n"
            "Add explicit module mapping (pubspec.yaml / package.json / tool/ suite / DOC_ONLY_* / GLOBAL_ROOT_FILES) for:\n"
        )
        for up in plan["unmapped_paths"]:
            sys.stderr.write(f"  - {up}\n")
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
