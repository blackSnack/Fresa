#!/usr/bin/env python3
"""Scoped unit/widget test runner and failure-attribution reporter for Fresa CI.

Consumes `scope_plan.json` produced by `tool/ci/scope_resolver.py` and executes
ONLY the selected Dart/Flutter packages (or file-level slices), respecting:
  - Root `dart_test.yaml` timeout (30s) via `DART_TEST_CONFIG`.
  - Sequential execution for `sqlite3` native-asset packages (no native_assets race).
  - Adaptive Flutter test parallelism (`-j 4` when 1 package runs, 2x2 for 2-3, 4x2 for 4+).
  - Strict NDJSON zero-skip gate for `third_party/smb_connect` when affected.
  - Python `unittest` suites for `tool/ci/tests` and `tool/f3_eval/tests` when affected.
  - Structured per-package timing & module failure attribution (`scoped_test_report.json`).

Stdlib-only; portable across Linux, macOS, and Windows.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import datetime
import json
import os
import py_compile
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import scope_resolver as sr  # noqa: E402
import test_registry as tr  # noqa: E402


def _utc_now() -> str:
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _resolve_bin(name: str) -> str:
    found = shutil.which(name)
    return found if found else name


def _pkg_relative_tests(pkg_path: str, targets: Any) -> Optional[List[str]]:
    if targets == "ALL":
        return None
    if not isinstance(targets, list):
        return None
    prefix = pkg_path.rstrip("/") + "/"
    rels: List[str] = []
    for t in targets:
        nt = sr._norm_rel(str(t))
        if nt.startswith(prefix):
            rels.append(nt[len(prefix) :])
        else:
            rels.append(nt)
    return sorted(rels)


def build_package_command(
    pkg: sr.DartPackage,
    targets: Any,
    *,
    flutter_jobs: int = 2,
    dart_bin: str = "dart",
    flutter_bin: str = "flutter",
) -> List[str]:
    rel_tests = _pkg_relative_tests(pkg.path, targets)
    if pkg.is_flutter:
        cmd = [_resolve_bin(flutter_bin), "test", "--no-pub", "-j", str(flutter_jobs)]
    else:
        cmd = [_resolve_bin(dart_bin), "test"]
    if rel_tests:
        cmd.extend(rel_tests)
    return cmd


def _run_one_package(
    repo_root: Path,
    pkg: sr.DartPackage,
    targets: Any,
    *,
    flutter_jobs: int,
    dart_bin: str,
    flutter_bin: str,
) -> Dict[str, Any]:
    pkg_dir = repo_root / pkg.path
    rel_tests = _pkg_relative_tests(pkg.path, targets)
    cmd = build_package_command(
        pkg,
        targets,
        flutter_jobs=flutter_jobs,
        dart_bin=dart_bin,
        flutter_bin=flutter_bin,
    )
    env = dict(os.environ)
    dart_test_cfg = repo_root / "dart_test.yaml"
    if dart_test_cfg.is_file():
        env["DART_TEST_CONFIG"] = str(dart_test_cfg)

    t0 = time.monotonic()
    proc = subprocess.run(
        cmd,
        cwd=str(pkg_dir),
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    dur = round(time.monotonic() - t0, 2)
    return {
        "package": pkg.name,
        "path": pkg.path,
        "kind": "flutter" if pkg.is_flutter else ("dart_sqlite" if pkg.uses_sqlite3 else "dart"),
        "target_mode": "ALL" if rel_tests is None else f"sliced({len(rel_tests)}/{len(pkg.test_files)})",
        "test_file_count": len(pkg.test_files) if rel_tests is None else len(rel_tests),
        "command": " ".join(cmd),
        "exit_code": proc.returncode,
        "status": "PASS" if proc.returncode == 0 else "FAIL",
        "duration_sec": dur,
        "output": proc.stdout,
    }


def _run_smb_strict_signature_tests(repo_root: Path, out_dir: Path, dart_bin: str = "dart") -> Dict[str, Any]:
    pkg_dir = repo_root / "third_party" / "smb_connect"
    req_test = pkg_dir / "test" / "smb2_signature_padding_test.dart"
    out_dir = out_dir.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    ndjson_path = out_dir / "smb_connect_strict_signature_tests.ndjson"
    summary_path = out_dir / "smb_connect_strict_signature_tests.json"
    log_path = out_dir / "smb_connect_strict_signature_tests.log"

    t0 = time.monotonic()
    if not (pkg_dir / "pubspec.yaml").is_file() or not req_test.is_file():
        return {
            "package": "smb_connect",
            "path": "third_party/smb_connect",
            "kind": "smb_strict",
            "target_mode": "strict_ndjson",
            "test_file_count": 0,
            "exit_code": 1,
            "status": "FAIL",
            "duration_sec": round(time.monotonic() - t0, 2),
            "output": f"Missing required smb_connect package or {req_test}",
        }

    dart = _resolve_bin(dart_bin)
    pg = subprocess.run(
        [dart, "pub", "get"],
        cwd=str(pkg_dir),
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if pg.returncode != 0:
        return {
            "package": "smb_connect",
            "path": "third_party/smb_connect",
            "kind": "smb_strict",
            "target_mode": "strict_ndjson",
            "test_file_count": 0,
            "exit_code": pg.returncode,
            "status": "FAIL",
            "duration_sec": round(time.monotonic() - t0, 2),
            "output": pg.stdout,
        }

    test_files = sorted(
        sr._norm_rel(os.path.relpath(p, pkg_dir))
        for p in (pkg_dir / "test").rglob("*_test.dart")
    )
    proc = subprocess.run(
        [dart, "test", "-r", "expanded", f"--file-reporter=json:{ndjson_path}", *test_files],
        cwd=str(pkg_dir),
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    log_path.write_text(proc.stdout, encoding="utf-8", newline="\n")

    passed = failed = skipped = 0
    done_ok = False
    if ndjson_path.is_file():
        for raw in ndjson_path.read_text(encoding="utf-8", errors="replace").splitlines():
            raw = raw.strip()
            if not raw:
                continue
            ev = json.loads(raw)
            t = ev.get("type")
            if t == "testDone" and not ev.get("hidden"):
                if ev.get("skipped"):
                    skipped += 1
                elif ev.get("result") == "success":
                    passed += 1
                else:
                    failed += 1
            elif t == "done":
                done_ok = bool(ev.get("success"))

    total = passed + failed + skipped
    strict_pass = (proc.returncode == 0) and done_ok and total > 0 and passed > 0 and failed == 0 and skipped == 0
    payload = {
        "schema_version": 1,
        "status": "PASS" if strict_pass else "FAIL",
        "total_count": total,
        "passed_count": passed,
        "failed_count": failed,
        "skipped_count": skipped,
    }
    summary_path.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8", newline="\n")
    dur = round(time.monotonic() - t0, 2)
    return {
        "package": "smb_connect",
        "path": "third_party/smb_connect",
        "kind": "smb_strict",
        "target_mode": "strict_ndjson",
        "test_file_count": len(test_files),
        "exit_code": 0 if strict_pass else (proc.returncode or 1),
        "status": payload["status"],
        "duration_sec": dur,
        "strict_counts": payload,
        "output": proc.stdout,
    }


def _run_test_registry_contract_gate(
    repo_root: Path,
    plan: Dict[str, Any],
    graph: sr.RepoGraph,
) -> Dict[str, Any]:
    """Fail-closed enforcement of test_registry.json contracts & standalone tool py_compile."""
    t0 = time.monotonic()
    errors: List[str] = list(plan.get("contract_violations") or [])
    checked_py: List[str] = []

    for rel in plan.get("python_compile_targets") or []:
        checked_py.append(rel)
        full_p = repo_root / rel
        if not full_p.is_file():
            errors.append(f"{rel}: python_compile_target missing on disk")
            continue
        try:
            with tempfile.NamedTemporaryFile(suffix=".pyc", delete=True) as tmp_c:
                cfile = tmp_c.name
            try:
                py_compile.compile(str(full_p), cfile=cfile, doraise=True)
            finally:
                if os.path.exists(cfile):
                    os.unlink(cfile)
        except py_compile.PyCompileError as exc:
            errors.append(f"{rel}: py_compile failed: {exc}")

    # Live re-audit on disk: full repo audit when registry/workflows/rehearsal changed,
    # when any governed file was deleted, or in full mode; otherwise audit changed_files.
    changed = list(plan.get("changed_files") or [])
    has_deleted_governed = any(
        (
            (f.startswith("apps/echo_app/integration_test/") and f.endswith(".dart"))
            or (f.startswith("tool/") and f.endswith(".py"))
        )
        and not (repo_root / f).is_file()
        for f in changed
    )
    full_audit = (
        plan.get("mode") == "full"
        or has_deleted_governed
        or any(
            f in (tr.REGISTRY_RELPATH, "tool/ci/test_registry.py")
            or f.startswith(".github/workflows/")
            or f.startswith("tool/rehearsal/")
            for f in changed
        )
    )
    reg_file_exists = (repo_root / tr.REGISTRY_RELPATH).is_file()
    if reg_file_exists or full_audit:
        audit = tr.audit_registry_json_and_python(
            repo_root,
            changed_files=None if full_audit else changed,
            python_test_roots=graph.python_test_roots,
            dart_package_paths=sorted(graph.packages_by_path.keys()),
            run_py_compile=True,
        )
        for err in audit.get("errors") or []:
            if err not in errors:
                errors.append(err)
        checked_count = len(audit.get("checked_integration_tests") or []) + len(
            audit.get("checked_python_scripts") or []
        )
    else:
        checked_count = len(checked_py) + len(plan.get("unregistered_integration_tests") or [])

    passed = len(errors) == 0
    out_lines = [
        f"test_registry_contract: status={'PASS' if passed else 'FAIL'} checked={checked_count} violations={len(errors)}"
    ]
    for err in errors:
        out_lines.append(f"  CONTRACT_VIOLATION: {err}")
    return {
        "package": "test_registry_contract",
        "path": tr.REGISTRY_RELPATH,
        "kind": "registry_contract",
        "target_mode": "full_audit" if full_audit else "changed_files",
        "test_file_count": checked_count,
        "command": "python3 tool/ci/test_registry.py --repo-root .",
        "exit_code": 0 if passed else 1,
        "status": "PASS" if passed else "FAIL",
        "duration_sec": round(time.monotonic() - t0, 2),
        "violations": errors,
        "output": "\n".join(out_lines) + "\n",
    }


def _run_python_unittest_suite(repo_root: Path, suite_dir: str, label: str) -> Dict[str, Any]:
    t0 = time.monotonic()
    cmd = [sys.executable, "-m", "unittest", "discover", "-s", suite_dir, "-v"]
    proc = subprocess.run(
        cmd,
        cwd=str(repo_root),
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    return {
        "package": label,
        "path": suite_dir,
        "kind": "python_unittest",
        "target_mode": "ALL",
        "test_file_count": len(list((repo_root / suite_dir).glob("test_*.py"))),
        "command": " ".join(cmd),
        "exit_code": proc.returncode,
        "status": "PASS" if proc.returncode == 0 else "FAIL",
        "duration_sec": round(time.monotonic() - t0, 2),
        "output": proc.stdout,
    }


def execute_plan(
    repo_root: Path,
    plan: Dict[str, Any],
    *,
    out_dir: Path,
    dart_bin: str = "dart",
    flutter_bin: str = "flutter",
    dry_run: bool = False,
) -> Dict[str, Any]:
    out_dir = out_dir.resolve()
    graph = sr._discover_repo_graph(repo_root)
    targets_map: Dict[str, Any] = plan.get("package_test_targets") or {}

    dart_plain: List[Tuple[sr.DartPackage, Any]] = []
    dart_sqlite: List[Tuple[sr.DartPackage, Any]] = []
    flutter_pkgs: List[Tuple[sr.DartPackage, Any]] = []

    for pkg_name, target in sorted(targets_map.items()):
        pkg = graph.packages.get(pkg_name)
        if not pkg or not pkg.has_test_dir:
            continue
        if pkg.is_flutter:
            flutter_pkgs.append((pkg, target))
        elif pkg.uses_sqlite3:
            dart_sqlite.append((pkg, target))
        else:
            dart_plain.append((pkg, target))

    # Longest-Processing-Time-First scheduling so large packages (echo_app,
    # feature_player) start at t=0 and never create a serial tail.
    flutter_pkgs.sort(
        key=lambda item: (
            -(len(item[0].test_files) if item[1] == "ALL" else len(item[1])),
            item[0].name,
        )
    )

    # Adaptive Flutter parallelism on 4-core runners
    if len(flutter_pkgs) <= 1:
        fl_conc, fl_jobs = 1, 4
    elif len(flutter_pkgs) <= 3:
        fl_conc, fl_jobs = 2, 2
    else:
        fl_conc, fl_jobs = 4, 2

    if dry_run:
        planned = []
        for pkg, t in dart_plain + dart_sqlite:
            planned.append(
                {
                    "package": pkg.name,
                    "path": pkg.path,
                    "command": " ".join(build_package_command(pkg, t, dart_bin=dart_bin, flutter_bin=flutter_bin)),
                }
            )
        for pkg, t in flutter_pkgs:
            planned.append(
                {
                    "package": pkg.name,
                    "path": pkg.path,
                    "command": " ".join(
                        build_package_command(pkg, t, flutter_jobs=fl_jobs, dart_bin=dart_bin, flutter_bin=flutter_bin)
                    ),
                }
            )
        return {
            "schema_version": 1,
            "dry_run": True,
            "mode": plan.get("mode"),
            "planned_packages": planned,
            "run_registry_gate": bool(
                plan.get("run_registry_gate")
                or plan.get("contract_violations")
                or plan.get("python_compile_targets")
            ),
            "contract_violations": list(plan.get("contract_violations") or []),
            "python_compile_targets": list(plan.get("python_compile_targets") or []),
            "run_smb_strict": bool(plan.get("run_smb_strict")),
            "run_ci_py_tests": bool(plan.get("run_ci_py_tests")),
            "run_f3_eval_tests": bool(plan.get("run_f3_eval_tests")),
        }

    t_all = time.monotonic()
    results: List[Dict[str, Any]] = []

    def _emit_result(res: Dict[str, Any]) -> None:
        header = (
            f"=== [{res['status']}] {res['package']} ({res['kind']}, {res['target_mode']}) "
            f"in {res['duration_sec']}s ==="
        )
        print(header, flush=True)
        out_txt = res.pop("output", "")
        if res["status"] != "PASS":
            print(out_txt, flush=True)
        else:
            # Print compact tail on success so CI logs stay crisp and readable.
            tail = [ln for ln in out_txt.splitlines() if ln.strip()][-3:]
            for ln in tail:
                print(f"  {ln}", flush=True)
        results.append(res)

    # 0. Auditable test_registry contract & standalone tool py_compile gate (fail-closed)
    if (
        plan.get("run_registry_gate")
        or plan.get("contract_violations")
        or plan.get("python_compile_targets")
    ):
        _emit_result(_run_test_registry_contract_gate(repo_root, plan, graph))

    # 1. Pure-Dart non-sqlite3 packages (up to 4 concurrent)
    if dart_plain:
        with concurrent.futures.ThreadPoolExecutor(max_workers=min(4, len(dart_plain))) as ex:
            futs = [
                ex.submit(
                    _run_one_package,
                    repo_root,
                    pkg,
                    t,
                    flutter_jobs=1,
                    dart_bin=dart_bin,
                    flutter_bin=flutter_bin,
                )
                for pkg, t in dart_plain
            ]
            for fut in concurrent.futures.as_completed(futs):
                _emit_result(fut.result())

    # 2. Pure-Dart sqlite3 packages (strictly sequential)
    for pkg, t in dart_sqlite:
        _emit_result(
            _run_one_package(
                repo_root,
                pkg,
                t,
                flutter_jobs=1,
                dart_bin=dart_bin,
                flutter_bin=flutter_bin,
            )
        )

    # 3. Flutter packages (adaptive parallelism)
    if flutter_pkgs:
        with concurrent.futures.ThreadPoolExecutor(max_workers=fl_conc) as ex:
            futs = [
                ex.submit(
                    _run_one_package,
                    repo_root,
                    pkg,
                    t,
                    flutter_jobs=fl_jobs,
                    dart_bin=dart_bin,
                    flutter_bin=flutter_bin,
                )
                for pkg, t in flutter_pkgs
            ]
            for fut in concurrent.futures.as_completed(futs):
                _emit_result(fut.result())

    # 4. Strict third_party/smb_connect signature gate
    if plan.get("run_smb_strict"):
        _emit_result(_run_smb_strict_signature_tests(repo_root, out_dir, dart_bin=dart_bin))

    # 5. Python CI harness tests & F3 eval tests
    if plan.get("run_ci_py_tests") and (repo_root / "tool" / "ci" / "tests").is_dir():
        _emit_result(_run_python_unittest_suite(repo_root, "tool/ci/tests", "tool_ci_tests"))
    if plan.get("run_f3_eval_tests") and (repo_root / "tool" / "f3_eval" / "tests").is_dir():
        _emit_result(_run_python_unittest_suite(repo_root, "tool/f3_eval/tests", "tool_f3_eval_tests"))

    results.sort(key=lambda r: (0 if r["status"] == "FAIL" else 1, -r["duration_sec"], r["package"]))
    failed_modules = [r["package"] for r in results if r["status"] != "PASS"]
    total_wall = round(time.monotonic() - t_all, 2)

    report: Dict[str, Any] = {
        "schema_version": 1,
        "recorded_at": _utc_now(),
        "mode": plan.get("mode"),
        "reason": plan.get("reason"),
        "status": "PASS" if not failed_modules else "FAIL",
        "total_wall_sec": total_wall,
        "executed_count": len(results),
        "failed_modules": failed_modules,
        "results": results,
    }
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "scoped_test_report.json").write_text(
        json.dumps(report, indent=2) + "\n", encoding="utf-8", newline="\n"
    )

    step_summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if step_summary:
        with open(step_summary, "a", encoding="utf-8", newline="\n") as sf:
            sf.write(
                f"## Scoped Unit Verification (`mode={plan.get('mode')}`, wall=`{total_wall}s`): **{report['status']}**\n\n"
            )
            sf.write(f"- **Scope reason**: `{plan.get('reason')}`\n")
            sf.write(f"- **Packages executed**: `{len(results)}` (total discovered: `{plan.get('discovered_package_count')}`)\n\n")
            if results:
                sf.write("| Module | Kind | Target | Files | Duration | Status |\n|---|---|---|---:|---:|:---:|\n")
                for r in results:
                    sf.write(
                        f"| `{r['package']}` | `{r['kind']}` | `{r['target_mode']}` | {r['test_file_count']} | {r['duration_sec']}s | **{r['status']}** |\n"
                    )
                sf.write("\n")
            if failed_modules:
                sf.write("### Module Failure Attribution\n\n")
                for m in failed_modules:
                    sf.write(f"- Failed module: `{m}` -> file targeted module issue, fix on focused PR, re-verify affected scope before re-running full release gate.\n")
                sf.write("\n")

    return report


def _extract_job_artifact_id(needs: Dict[str, Any], job_name: str, output_key: str) -> str:
    info = needs.get(job_name)
    if not isinstance(info, dict):
        return ""
    outputs = info.get("outputs")
    if not isinstance(outputs, dict):
        return ""
    raw = outputs.get(output_key)
    return raw.strip() if isinstance(raw, str) else ""


def build_release_triage(
    *,
    tag: str,
    sha: str,
    run_id: str,
    run_url: str,
    needs_json: str,
    ios_summary_path: Optional[str] = None,
    unit_report_path: Optional[str] = None,
    unit_download_outcome: str = "",
    ios_download_outcome: str = "",
) -> Dict[str, Any]:
    """Generate structured module-attributed release failure triage payload."""
    needs = json.loads(needs_json) if needs_json.strip() else {}
    failed_jobs = [
        name
        for name, info in sorted(needs.items())
        if isinstance(info, dict) and info.get("result") not in ("success", "skipped")
    ]
    attributions: List[Dict[str, Any]] = []
    missing_reports: List[str] = []

    verify_res = (needs.get("verify") or {}).get("result") if isinstance(needs.get("verify"), dict) else None
    verify_ios_res = (
        (needs.get("verify-ios-e2e") or {}).get("result")
        if isinstance(needs.get("verify-ios-e2e"), dict)
        else None
    )
    verify_art_id = _extract_job_artifact_id(needs, "verify", "report_artifact_id")
    ios_art_id = _extract_job_artifact_id(needs, "verify-ios-e2e", "summary_artifact_id")
    unit_dl = unit_download_outcome.strip().lower()
    ios_dl = ios_download_outcome.strip().lower()

    report_sources: Dict[str, Dict[str, Any]] = {
        "verify": {
            "artifact_id": verify_art_id,
            "path": unit_report_path or "",
            "needs_result": verify_res or "missing",
            "download_outcome": unit_dl or "unspecified",
            "status": "not_requested",
        },
        "verify-ios-e2e": {
            "artifact_id": ios_art_id,
            "path": ios_summary_path or "",
            "needs_result": verify_ios_res or "missing",
            "download_outcome": ios_dl or "unspecified",
            "status": "not_requested",
        },
    }

    # Never parse partial/stale files when the exact-ID download step failed or was skipped.
    if unit_dl and unit_dl not in ("success", "skipped"):
        report_sources["verify"]["status"] = f"download_{unit_dl}"
        missing_reports.append(
            f"verify:scoped_test_report.json(download_{unit_dl},artifact_id={verify_art_id or 'none'})"
        )
    elif unit_dl == "skipped":
        report_sources["verify"]["status"] = "unavailable_no_artifact_id"
        if verify_res not in ("success", "skipped", None):
            missing_reports.append(
                f"verify:scoped_test_report.json(unavailable,artifact_id={verify_art_id or 'none'})"
            )
    elif unit_report_path:
        if os.path.isfile(unit_report_path):
            try:
                urep = json.loads(Path(unit_report_path).read_text(encoding="utf-8"))
                report_sources["verify"]["status"] = "loaded"
                if verify_res != "success":
                    for mod in urep.get("failed_modules", []):
                        attributions.append(
                            {
                                "source": "verify",
                                "failed_item": mod,
                                "owner_modules": [mod],
                                "reverify_hint": f"Focused PR touching `{mod}` (auto-selected by scope_resolver)",
                            }
                        )
            except Exception as exc:
                report_sources["verify"]["status"] = f"unreadable:{type(exc).__name__}"
                if verify_res not in ("success", "skipped", None) or unit_dl == "success":
                    suffix = f",artifact_id={verify_art_id}" if verify_art_id else ""
                    missing_reports.append(f"verify:scoped_test_report.json(unreadable{suffix})")
        else:
            report_sources["verify"]["status"] = "missing"
            if verify_res not in ("success", "skipped", None) or unit_dl == "success":
                if unit_dl == "success" and verify_art_id:
                    missing_reports.append(
                        f"verify:scoped_test_report.json(unavailable,artifact_id={verify_art_id})"
                    )
                else:
                    missing_reports.append("verify:scoped_test_report.json")

    if ios_dl and ios_dl not in ("success", "skipped"):
        report_sources["verify-ios-e2e"]["status"] = f"download_{ios_dl}"
        missing_reports.append(
            f"verify-ios-e2e:ios_gate_summary.json(download_{ios_dl},artifact_id={ios_art_id or 'none'})"
        )
    elif ios_dl == "skipped":
        report_sources["verify-ios-e2e"]["status"] = "unavailable_no_artifact_id"
        if verify_ios_res not in ("success", "skipped", None):
            missing_reports.append(
                f"verify-ios-e2e:ios_gate_summary.json(unavailable,artifact_id={ios_art_id or 'none'})"
            )
    elif ios_summary_path:
        if os.path.isfile(ios_summary_path):
            try:
                isum = json.loads(Path(ios_summary_path).read_text(encoding="utf-8"))
                sum_sha = isum.get("sha")
                sum_run = isum.get("run_id")
                if sha and sum_sha and sum_sha != sha:
                    report_sources["verify-ios-e2e"]["status"] = "mismatched_sha"
                    if verify_ios_res not in ("success", "skipped", None):
                        missing_reports.append("verify-ios-e2e:ios_gate_summary.json(mismatched_sha)")
                elif run_id and sum_run and str(sum_run) != str(run_id):
                    report_sources["verify-ios-e2e"]["status"] = "mismatched_run_id"
                    if verify_ios_res not in ("success", "skipped", None):
                        missing_reports.append("verify-ios-e2e:ios_gate_summary.json(mismatched_run_id)")
                else:
                    report_sources["verify-ios-e2e"]["status"] = "loaded"
                    if verify_ios_res != "success":
                        for gate_name, ginfo in (isum.get("gates") or {}).items():
                            if isinstance(ginfo, dict) and not ginfo.get("verified", True):
                                owners = sr.SUITE_MODULE_ATTRIBUTION.get(gate_name, ["apps/echo_app/ios"])
                                attributions.append(
                                    {
                                        "source": "verify-ios-e2e",
                                        "failed_item": gate_name,
                                        "owner_modules": owners,
                                        "reverify_hint": f"Attach PR label `e2e:{gate_name}` on targeted fix PR",
                                        "errors": ginfo.get("errors", []),
                                    }
                                )
            except Exception as exc:
                report_sources["verify-ios-e2e"]["status"] = f"unreadable:{type(exc).__name__}"
                if verify_ios_res not in ("success", "skipped", None) or ios_dl == "success":
                    suffix = f",artifact_id={ios_art_id}" if ios_art_id else ""
                    missing_reports.append(f"verify-ios-e2e:ios_gate_summary.json(unreadable{suffix})")
        else:
            report_sources["verify-ios-e2e"]["status"] = "missing"
            if verify_ios_res not in ("success", "skipped", None) or ios_dl == "success":
                if ios_dl == "success" and ios_art_id:
                    missing_reports.append(
                        f"verify-ios-e2e:ios_gate_summary.json(unavailable,artifact_id={ios_art_id})"
                    )
                else:
                    missing_reports.append("verify-ios-e2e:ios_gate_summary.json")

    job_default_owners = {
        "verify": (["tool/ci", "apps/echo_app"], "Inspect verify job logs (report missing or pre-test failure)"),
        "verify-backend": (["apps/echo_backend"], "Fix PR touching apps/echo_backend/"),
        "package-windows": (
            ["apps/echo_app/windows", "adapter_media", "adapter_sources"],
            "Attach PR label `ci:windows` on targeted fix PR",
        ),
        "package-ios": (["apps/echo_app/ios"], "Fix PR touching apps/echo_app/ios/ or label `full-ios`"),
        "ios-sim-build": (["apps/echo_app/ios", "apps/echo_app/integration_test"], "Fix PR + label `full-ios`"),
        "verify-ios-e2e": (["apps/echo_app/ios", "tool/ci"], "Inspect verify-ios-e2e logs (summary missing or invalid)"),
    }
    covered_sources = {a["source"] for a in attributions}
    for j in failed_jobs:
        if j in job_default_owners and j not in covered_sources:
            owners, hint = job_default_owners[j]
            attributions.append(
                {
                    "source": j,
                    "failed_item": j,
                    "owner_modules": owners,
                    "reverify_hint": hint,
                }
            )

    return {
        "schema_version": 1,
        "recorded_at": _utc_now(),
        "tag": tag,
        "sha": sha,
        "run_id": run_id,
        "run_url": run_url,
        "failed_jobs": failed_jobs,
        "report_sources": report_sources,
        "missing_reports": missing_reports,
        "attributions": attributions,
    }


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Run Fresa scoped tests or emit release failure triage")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_run = sub.add_parser("run")
    p_run.add_argument("--repo-root", default=".")
    p_run.add_argument("--plan-json", required=True)
    p_run.add_argument("--out-dir", default="dist/scoped-verify-evidence")
    p_run.add_argument("--dart-bin", default="dart")
    p_run.add_argument("--flutter-bin", default="flutter")
    p_run.add_argument("--dry-run", action="store_true")

    p_mod = sub.add_parser("run-module")
    p_mod.add_argument("--repo-root", default=".")
    p_mod.add_argument("--plan-json", required=True)
    p_mod.add_argument("--module", required=True)
    p_mod.add_argument("--kind", required=True, choices=("package", "smb_strict", "python"))
    p_mod.add_argument("--path", default="")
    p_mod.add_argument("--out-dir", default="dist/module-test-evidence")
    p_mod.add_argument("--dart-bin", default="dart")
    p_mod.add_argument("--flutter-bin", default="flutter")
    p_mod.add_argument("--dry-run", action="store_true")

    p_triage = sub.add_parser("triage")
    p_triage.add_argument("--tag", default="")
    p_triage.add_argument("--sha", default="")
    p_triage.add_argument("--run-id", default="")
    p_triage.add_argument("--run-url", default="")
    p_triage.add_argument("--needs-json", required=True)
    p_triage.add_argument("--ios-summary", default="")
    p_triage.add_argument("--unit-report", default="")
    p_triage.add_argument("--unit-download-outcome", default="")
    p_triage.add_argument("--ios-download-outcome", default="")
    p_triage.add_argument("--out-json", default="dist/release_failure_triage.json")

    args = parser.parse_args(argv)
    if args.cmd == "run":
        repo_root = Path(args.repo_root).resolve()
        plan = json.loads(Path(args.plan_json).read_text(encoding="utf-8"))
        report = execute_plan(
            repo_root,
            plan,
            out_dir=Path(args.out_dir),
            dart_bin=args.dart_bin,
            flutter_bin=args.flutter_bin,
            dry_run=args.dry_run,
        )
        if args.dry_run:
            print(json.dumps(report, indent=2))
            return 0
        print(
            f"SCOPED_TESTS_STATUS={report['status']} executed={report['executed_count']} "
            f"wall={report['total_wall_sec']}s failed={report['failed_modules']}"
        )
        return 0 if report["status"] == "PASS" else 1

    if args.cmd == "run-module":
        repo_root = Path(args.repo_root).resolve()
        plan = json.loads(Path(args.plan_json).read_text(encoding="utf-8"))
        out_dir = Path(args.out_dir)
        out_dir.mkdir(parents=True, exist_ok=True)
        if args.dry_run:
            print(
                json.dumps(
                    {
                        "dry_run": True,
                        "module": args.module,
                        "kind": args.kind,
                        "path": args.path,
                    },
                    indent=2,
                )
            )
            return 0
        if args.kind == "package":
            graph = sr._discover_repo_graph(repo_root)
            pkg = graph.packages.get(args.module)
            if pkg is None:
                print(f"ERROR: Unknown package module '{args.module}'", file=sys.stderr)
                return 1
            targets = plan.get("package_test_targets", {}).get(args.module, "ALL")
            fl_jobs = 4 if pkg.is_flutter else 1
            res = _run_one_package(
                repo_root,
                pkg,
                targets,
                flutter_jobs=fl_jobs,
                dart_bin=args.dart_bin,
                flutter_bin=args.flutter_bin,
            )
        elif args.kind == "smb_strict":
            res = _run_smb_strict_signature_tests(repo_root, out_dir, dart_bin=args.dart_bin)
        elif args.kind == "python":
            py_path = args.path or (
                "tool/ci/tests" if args.module == "tool_ci_tests" else "tool/f3_eval/tests"
            )
            res = _run_python_unittest_suite(repo_root, py_path, args.module)
        else:
            print(f"ERROR: Unsupported module kind '{args.kind}'", file=sys.stderr)
            return 2

        out_txt = res.pop("output", "")
        print(
            f"=== [{res['status']}] {res['package']} ({res['kind']}, {res['target_mode']}) "
            f"in {res['duration_sec']}s ===",
            flush=True,
        )
        if res["status"] != "PASS":
            print(out_txt, flush=True)
        else:
            for ln in [ln for ln in out_txt.splitlines() if ln.strip()][-3:]:
                print(f"  {ln}", flush=True)
        report_path = out_dir / f"module_{args.module}_report.json"
        report_path.write_text(json.dumps(res, indent=2) + "\n", encoding="utf-8", newline="\n")
        return 0 if res["status"] == "PASS" else 1

    if args.cmd == "triage":
        payload = build_release_triage(
            tag=args.tag,
            sha=args.sha,
            run_id=args.run_id,
            run_url=args.run_url,
            needs_json=args.needs_json,
            ios_summary_path=args.ios_summary or None,
            unit_report_path=args.unit_report or None,
            unit_download_outcome=args.unit_download_outcome,
            ios_download_outcome=args.ios_download_outcome,
        )
        out_p = Path(args.out_json)
        out_p.parent.mkdir(parents=True, exist_ok=True)
        out_p.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8", newline="\n")
        print(json.dumps(payload, indent=2))
        step_summary = os.environ.get("GITHUB_STEP_SUMMARY")
        if step_summary:
            with open(step_summary, "a", encoding="utf-8", newline="\n") as sf:
                sf.write(f"## Release Gate Failure Triage (`{args.tag}` @ `{args.sha[:7]}`)\n\n")
                sf.write("Publish was **blocked** (fail-closed). Open a targeted module issue per failing item below, fix and re-verify on a focused PR, merge to `master`, then re-run full release verification on the new SHA:\n\n")
                sf.write("| Gate / Job | Failed Item | Owner Module(s) | Targeted Fix Re-Verify Hint |\n|---|---|---|---|\n")
                for a in payload["attributions"]:
                    sf.write(
                        f"| `{a['source']}` | `{a['failed_item']}` | `{', '.join(a['owner_modules'])}` | {a['reverify_hint']} |\n"
                    )
                if not payload["attributions"]:
                    sf.write(f"| `{', '.join(payload['failed_jobs']) or 'unknown'}` | — | Inspect failed job logs | Re-run after targeted fix |\n")
                sf.write("\n### Report Evidence Sources\n\n")
                sf.write("| Producer | Needs Result | Artifact ID | Download Outcome | Status |\n|---|---|---|---|---|\n")
                for prod, src in payload["report_sources"].items():
                    art_display = src.get("artifact_id") or "none"
                    sf.write(
                        f"| `{prod}` | `{src.get('needs_result', 'missing')}` | `{art_display}` | `{src.get('download_outcome', 'unspecified')}` | `{src.get('status', 'unknown')}` |\n"
                    )
                if payload["missing_reports"]:
                    sf.write("\n### Missing / Unavailable Reports\n\n")
                    for mr in payload["missing_reports"]:
                        sf.write(f"- `{mr}`\n")
                sf.write("\n")
        return 0

    return 2


if __name__ == "__main__":
    raise SystemExit(main())
