#!/usr/bin/env python3
"""Minimal stdlib-only JSON registry & Python compile/wiring helper for Fresa CI.

Design split (zero custom YAML parser):
  - All `.github/workflows/*.yml|*.yaml` structural & trigger/step contract
    verification lives in `tool/check_workflows.dart` + `tool/check_test_registry.dart`,
    reusing `package:yaml` (`loadYaml`) inside the `verify` job.
  - This Python module contains ZERO YAML parsing. It handles ONLY:
      1. Pure JSON lookup against `tool/ci/test_registry.json` for fast
         fail-closed routing in `scope_resolver.py` (bare `ubuntu-latest`).
      2. Canonical `ci_suite_runner_test.dart` import + `case '<suite>':`
         invocation verification.
      3. Standalone `tool/**/*.py` `owner_module`, `invoked_by.test_file`
         suite resolution (so `scope_resolver.py` actually schedules the
         owning test suite), and real `py_compile` verification.

Explicit scope boundary:
  - Static registration and workflow-contract checks verify static wiring only;
    actual native execution evidence must still come from each dedicated
    workflow's runtime logs, artifacts, and assertions.
"""

from __future__ import annotations

import argparse
import json
import os
import py_compile
import re
import tempfile
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Set, Tuple

REGISTRY_RELPATH = "tool/ci/test_registry.json"
CANONICAL_UNIFIED_RUNNER_RELPATH = (
    "apps/echo_app/integration_test/ci_suite_runner_test.dart"
)

# Immutable pre-registry legacy baselines on master. New files MUST NOT use them.
FROZEN_LEGACY_INTEGRATION_TESTS: frozenset[str] = frozenset(
    {
        "apps/echo_app/integration_test/stage257_followup_qa_test.dart",
        "apps/echo_app/integration_test/stage257_windows_live_qa_test.dart",
    }
)
FROZEN_LEGACY_OFFLINE_TOOLS: frozenset[str] = frozenset(
    {
        "tool/base_en_lexicon/build_base_en_lexicon.py",
    }
)


def _norm_rel(path: str) -> str:
    s = path.replace("\\", "/").strip()
    while s.startswith("./"):
        s = s[2:]
    return s.lstrip("/")


def _strip_line_comment(line: str, marker: str) -> str:
    in_single = False
    in_double = False
    mlen = len(marker)
    for idx, ch in enumerate(line):
        if ch == "'" and not in_double:
            in_single = not in_single
        elif ch == '"' and not in_single:
            in_double = not in_double
        elif not in_single and not in_double and line[idx : idx + mlen] == marker:
            if idx == 0 or line[idx - 1].isspace() or marker == "//":
                return line[:idx].rstrip()
    return line.rstrip()


def load_registry(repo_root: Path) -> Tuple[Optional[Dict[str, Any]], List[str]]:
    reg_path = repo_root / REGISTRY_RELPATH
    if not reg_path.is_file():
        return None, [f"missing required registry file: {REGISTRY_RELPATH}"]
    try:
        data = json.loads(reg_path.read_text(encoding="utf-8"))
    except Exception as exc:
        return None, [f"unreadable {REGISTRY_RELPATH}: {exc}"]
    if not isinstance(data, dict) or data.get("schema_version") != 1:
        return None, [f"{REGISTRY_RELPATH}: invalid or unsupported schema_version"]
    return data, []


def compile_python_file(repo_root: Path, script_relpath: str) -> Optional[str]:
    target = _norm_rel(script_relpath)
    full_p = repo_root / target
    if not full_p.is_file():
        return f"{target}: Python script missing on disk"
    try:
        with tempfile.NamedTemporaryFile(suffix=".pyc", delete=True) as tmp_c:
            cfile = tmp_c.name
        try:
            py_compile.compile(str(full_p), cfile=cfile, doraise=True)
        finally:
            if os.path.exists(cfile):
                os.unlink(cfile)
    except py_compile.PyCompileError as exc:
        return f"{target}: py_compile failed: {exc}"
    return None


def verify_ci_suite_runner_wiring(
    repo_root: Path,
    target_relpath: str,
    suite: str,
) -> List[str]:
    """Verify `ci_suite_runner_test.dart` imports `target_relpath`'s basename
    as `<alias>` and invokes `<alias>.main()` inside `case '<suite>':`."""
    target = _norm_rel(target_relpath)
    runner_file = repo_root / CANONICAL_UNIFIED_RUNNER_RELPATH
    if not runner_file.is_file():
        return [f"{target}: missing canonical runner {CANONICAL_UNIFIED_RUNNER_RELPATH}"]

    lines = runner_file.read_text(encoding="utf-8", errors="replace").splitlines()
    basename = os.path.basename(target)
    import_re = re.compile(
        rf"""^\s*import\s+['"]{re.escape(basename)}['"]\s+as\s+([A-Za-z_][A-Za-z0-9_]*)\s*;"""
    )
    alias: Optional[str] = None
    for raw in lines:
        cleaned = _strip_line_comment(raw, "//")
        m = import_re.match(cleaned)
        if m:
            alias = m.group(1)
            break
    if not alias:
        return [
            f"{target}: ci_ios_suite '{suite}' is not imported by "
            f"{CANONICAL_UNIFIED_RUNNER_RELPATH} (expected import '{basename}' as <alias>;)"
        ]

    case_re = re.compile(rf"""^\s*case\s+['"]{re.escape(suite)}['"]\s*:""")
    next_branch_re = re.compile(r"^\s*(?:case\s+|default\s*:|\})")
    call_re = re.compile(rf"\b{re.escape(alias)}\.main\s*\(")
    in_case = False
    saw_case = False
    for raw in lines:
        cleaned = _strip_line_comment(raw, "//")
        if case_re.match(cleaned):
            in_case = True
            saw_case = True
            if call_re.search(cleaned):
                return []
            continue
        if in_case:
            if call_re.search(cleaned):
                return []
            if next_branch_re.match(cleaned):
                in_case = False

    if not saw_case:
        return [
            f"{target}: ci_ios_suite '{suite}' has no case '{suite}': in "
            f"{CANONICAL_UNIFIED_RUNNER_RELPATH}"
        ]
    return [
        f"{target}: case '{suite}': in {CANONICAL_UNIFIED_RUNNER_RELPATH} "
        f"does not call {alias}.main()"
    ]


def classify_integration_test(
    repo_root: Path,
    registry: Optional[Dict[str, Any]],
    target_relpath: str,
) -> Tuple[str, Optional[str], List[str]]:
    """Classify an existing `integration_test/*.dart` strictly from
    `tool/ci/test_registry.json` (zero auto-discovery bypass, zero YAML parsing).

    Note: for `dedicated_workflow`, this validates explicit registry metadata
    only; full `package:yaml` workflow trigger/step enforcement runs in
    `verify` via `dart run tool/check_workflows.dart` (`run_arch_guard=True`).
    """
    target = _norm_rel(target_relpath)
    int_reg = (registry or {}).get("integration_tests") or {}
    entry = int_reg.get(target)
    if not isinstance(entry, dict):
        return (
            "invalid",
            None,
            [
                f"{target}: unregistered integration_test (must be explicitly "
                f"registered in {REGISTRY_RELPATH}; auto-discovery bypass is forbidden)"
            ],
        )

    kind = str(entry.get("kind") or "").strip()
    if kind == "ci_ios_unified_runner":
        if target != CANONICAL_UNIFIED_RUNNER_RELPATH:
            return (
                "invalid",
                None,
                [
                    f"{target}: ci_ios_unified_runner is restricted to canonical "
                    f"{CANONICAL_UNIFIED_RUNNER_RELPATH}"
                ],
            )
        return "ci_ios_unified_runner", "all", []

    if kind == "ci_ios_suite":
        suite = str(entry.get("suite") or "").strip()
        if not suite:
            return "invalid", None, [f"{target}: ci_ios_suite entry missing 'suite'"]
        errs = verify_ci_suite_runner_wiring(repo_root, target, suite)
        if errs:
            return "invalid", None, errs
        return "ci_ios_suite", suite, []

    if kind == "legacy_manual_qa":
        if target not in FROZEN_LEGACY_INTEGRATION_TESTS:
            return (
                "invalid",
                None,
                [
                    f"{target}: legacy_manual_qa is frozen to pre-registry baseline; "
                    f"new integration tests cannot use it"
                ],
            )
        return "legacy_manual_qa", None, []

    if kind == "dedicated_workflow":
        wf_rel = _norm_rel(str(entry.get("workflow") or ""))
        if not wf_rel:
            return "invalid", None, [f"{target}: dedicated_workflow entry missing 'workflow'"]
        if not (repo_root / wf_rel).is_file():
            return "invalid", None, [f"{target}: declared workflow not found: {wf_rel}"]
        return "dedicated_workflow", wf_rel, []

    return "invalid", None, [f"{target}: unknown registry kind={kind!r}"]


def resolve_test_file_owner(
    test_file_rel: str,
    python_test_roots: Sequence[str],
    dart_package_paths: Sequence[str],
) -> Optional[Tuple[str, str]]:
    """Map an `invoked_by.test_file` path to `('python_root', root)` or
    `('dart_pkg_path', pkg_path)`, or None if outside executable test suites."""
    tf = _norm_rel(test_file_rel)
    for root in python_test_roots:
        r = _norm_rel(root)
        if tf.startswith(f"{r}/tests/") and tf.endswith(".py"):
            return ("python_root", r)
    # Longest Dart package prefix match
    best_pkg: Optional[str] = None
    for pkg_p in dart_package_paths:
        np = _norm_rel(pkg_p)
        if tf.startswith(f"{np}/test/") and tf.endswith("_test.dart"):
            if best_pkg is None or len(np) > len(best_pkg):
                best_pkg = np
    if best_pkg is not None:
        return ("dart_pkg_path", best_pkg)
    return None


def classify_python_script(
    repo_root: Path,
    registry: Optional[Dict[str, Any]],
    script_relpath: str,
    *,
    python_test_roots: Sequence[str] = (),
    dart_package_paths: Sequence[str] = (),
    run_py_compile: bool = False,
) -> Tuple[bool, str, Optional[str], List[str]]:
    """Validate an existing standalone `tool/**/*.py` strictly from
    `tool/ci/test_registry.json` (zero YAML parsing, zero auto-discovery bypass).

    Returns `(ok, tag, verified_test_file_rel, errors)`.
    Workflow invocation details in `invoked_by.workflow` are enforced via real
    `package:yaml` by `tool/check_workflows.dart` in `verify`.
    """
    target = _norm_rel(script_relpath)
    errors: List[str] = []

    if run_py_compile:
        comp_err = compile_python_file(repo_root, target)
        if comp_err:
            errors.append(comp_err)

    scripts_reg = (registry or {}).get("tool_python_scripts") or {}
    entry = scripts_reg.get(target)
    if not isinstance(entry, dict):
        errors.append(
            f"{target}: unregistered standalone tool/**/*.py (must be explicitly "
            f"registered in {REGISTRY_RELPATH} with owner_module + compile_check + "
            f"verified invoked_by)"
        )
        return False, "unregistered_tool_py", None, errors

    kind = str(entry.get("kind") or "").strip()
    owner = str(entry.get("owner_module") or "").strip()
    if not owner:
        errors.append(f"{target}: registry entry missing non-empty owner_module")

    if kind == "legacy_offline_tool":
        if target not in FROZEN_LEGACY_OFFLINE_TOOLS:
            errors.append(
                f"{target}: legacy_offline_tool is frozen to pre-registry baseline; "
                f"new scripts cannot use it"
            )
        return (len(errors) == 0), "legacy_offline_tool_baseline", None, errors

    inv = entry.get("invoked_by")
    if not isinstance(inv, dict) or not (inv.get("workflow") or inv.get("test_file")):
        errors.append(
            f"{target}: registry entry must declare invoked_by.workflow or invoked_by.test_file"
        )
        return False, "invalid_registry_entry", None, errors

    if inv.get("workflow"):
        wf_rel = _norm_rel(str(inv["workflow"]))
        if not (repo_root / wf_rel).is_file():
            errors.append(f"{target}: invoked_by.workflow not found: {wf_rel}")
        if inv.get("script"):
            sc_rel = _norm_rel(str(inv["script"]))
            if not (repo_root / sc_rel).is_file():
                errors.append(f"{target}: invoked_by.script not found: {sc_rel}")

    verified_test_file: Optional[str] = None
    if inv.get("test_file"):
        tf_rel = _norm_rel(str(inv["test_file"]))
        tf_path = repo_root / tf_rel
        if not tf_path.is_file():
            errors.append(f"{target}: invoked_by.test_file not found: {tf_rel}")
        else:
            owner_suite = resolve_test_file_owner(tf_rel, python_test_roots, dart_package_paths)
            if owner_suite is None:
                errors.append(
                    f"{target}: invoked_by.test_file {tf_rel} does not belong to an "
                    f"executable Python or Dart test suite"
                )
            else:
                base = os.path.basename(target)
                stem = Path(target).stem
                marker = "#" if tf_rel.endswith(".py") else "//"
                code_body = "\n".join(
                    _strip_line_comment(ln, marker)
                    for ln in tf_path.read_text(encoding="utf-8", errors="replace").splitlines()
                )
                if base in code_body or stem in code_body:
                    verified_test_file = tf_rel
                else:
                    errors.append(
                        f"{target}: invoked_by.test_file {tf_rel} does not reference "
                        f"{base}/{stem} in non-comment code"
                    )

    return (len(errors) == 0), f"registered_tool_py:{owner}", verified_test_file, errors


def _discover_python_test_roots(repo_root: Path) -> List[str]:
    roots: Set[str] = set()
    tool_dir = repo_root / "tool"
    if tool_dir.is_dir():
        for dp, _, fnames in os.walk(tool_dir):
            rel = _norm_rel(os.path.relpath(dp, repo_root))
            if rel.endswith("/tests") and any(
                fn.startswith("test_") and fn.endswith(".py") for fn in fnames
            ):
                roots.add(_norm_rel(os.path.dirname(rel)))
    return sorted(roots)


def _discover_dart_package_paths(repo_root: Path) -> List[str]:
    out: List[str] = []
    for top in ("apps", "packages", "third_party"):
        d = repo_root / top
        if not d.is_dir():
            continue
        for dp, _, fnames in os.walk(d):
            if "pubspec.yaml" in fnames:
                out.append(_norm_rel(os.path.relpath(dp, repo_root)))
    return sorted(out)


def audit_registry_json_and_python(
    repo_root: Path,
    *,
    changed_files: Optional[Sequence[str]] = None,
    python_test_roots: Optional[Sequence[str]] = None,
    dart_package_paths: Optional[Sequence[str]] = None,
    run_py_compile: bool = True,
) -> Dict[str, Any]:
    """Audit `test_registry.json` consistency, runner wiring, and `py_compile`.

    Full workflow YAML verification runs via `dart run tool/check_workflows.dart`
    using `package:yaml`.
    """
    registry, reg_errs = load_registry(repo_root)
    py_roots = (
        list(python_test_roots)
        if python_test_roots is not None
        else _discover_python_test_roots(repo_root)
    )
    dart_pkgs = (
        list(dart_package_paths)
        if dart_package_paths is not None
        else _discover_dart_package_paths(repo_root)
    )
    errors: List[str] = list(reg_errs)
    checked_int: List[str] = []
    checked_py: List[str] = []

    if changed_files is not None:
        int_targets = sorted(
            _norm_rel(f)
            for f in changed_files
            if _norm_rel(f).startswith("apps/echo_app/integration_test/")
            and _norm_rel(f).endswith(".dart")
            and (repo_root / _norm_rel(f)).is_file()
        )
        py_targets = sorted(
            _norm_rel(f)
            for f in changed_files
            if _norm_rel(f).startswith("tool/")
            and _norm_rel(f).endswith(".py")
            and not any(
                _norm_rel(f) == r or _norm_rel(f).startswith(r + "/") for r in py_roots
            )
            and (repo_root / _norm_rel(f)).is_file()
        )
    else:
        int_dir = repo_root / "apps" / "echo_app" / "integration_test"
        disk_int = (
            {
                _norm_rel(os.path.relpath(p, repo_root))
                for p in int_dir.rglob("*.dart")
                if p.is_file()
            }
            if int_dir.is_dir()
            else set()
        )
        reg_int = {
            _norm_rel(k)
            for k in ((registry or {}).get("integration_tests") or {}).keys()
        }
        for stale in sorted(reg_int - disk_int):
            errors.append(f"{stale}: registered in {REGISTRY_RELPATH} but file missing on disk")
        int_targets = sorted(disk_int)

        tool_dir = repo_root / "tool"
        disk_py = (
            {
                _norm_rel(os.path.relpath(p, repo_root))
                for p in tool_dir.rglob("*.py")
                if p.is_file()
                and "/__pycache__/" not in _norm_rel(os.path.relpath(p, repo_root))
                and not any(
                    _norm_rel(os.path.relpath(p, repo_root)) == r
                    or _norm_rel(os.path.relpath(p, repo_root)).startswith(r + "/")
                    for r in py_roots
                )
            }
            if tool_dir.is_dir()
            else set()
        )
        reg_py = {
            _norm_rel(k)
            for k in ((registry or {}).get("tool_python_scripts") or {}).keys()
        }
        for stale in sorted(reg_py - disk_py):
            errors.append(f"{stale}: registered in {REGISTRY_RELPATH} but file missing on disk")
        py_targets = sorted(disk_py)

    for rel in int_targets:
        checked_int.append(rel)
        cls, _, errs = classify_integration_test(repo_root, registry, rel)
        if cls == "invalid":
            errors.extend(errs)

    for rel in py_targets:
        checked_py.append(rel)
        ok, _, _, errs = classify_python_script(
            repo_root,
            registry,
            rel,
            python_test_roots=py_roots,
            dart_package_paths=dart_pkgs,
            run_py_compile=run_py_compile,
        )
        if not ok:
            errors.extend(errs)

    return {
        "status": "PASS" if not errors else "FAIL",
        "checked_integration_tests": checked_int,
        "checked_python_scripts": checked_py,
        "errors": errors,
    }


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="Audit Fresa test_registry.json consistency, runner wiring, and standalone Python py_compile"
    )
    parser.add_argument("--repo-root", default=".", help="Repository root path")
    parser.add_argument("--no-py-compile", action="store_true", help="Skip py_compile check")
    args = parser.parse_args(argv)
    repo_root = Path(args.repo_root).resolve()
    res = audit_registry_json_and_python(
        repo_root,
        run_py_compile=not args.no_py_compile,
    )
    print(json.dumps(res, indent=2))
    return 0 if res["status"] == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
