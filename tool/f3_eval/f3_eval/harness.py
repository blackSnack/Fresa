"""One-command reproducible F3 Phase A-1 compliance, corpus, and environment harness."""

from __future__ import annotations

import argparse
import json
import platform
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from f3_eval.common import (
    CONFIG_DIR,
    CORPUS_DIR,
    DEFAULT_UPSTREAM_DIR,
    EVAL_ROOT,
    REPO_ROOT,
    load_json,
    sha256_file,
)
from f3_eval.corpus_builder import verify_corpus_metrics
from f3_eval.disjointness import check_disjointness
from f3_eval.fetch_upstream import fetch_all
from f3_eval.license_audit import audit_workspace


def _git_info(repo_root: Path) -> dict[str, Any]:
    def _run(args: list[str]) -> str | None:
        try:
            return subprocess.check_output(["git", *args], cwd=str(repo_root), text=True, stderr=subprocess.DEVNULL).strip()
        except Exception:
            return None

    head = _run(["rev-parse", "HEAD"])
    branch = _run(["rev-parse", "--abbrev-ref", "HEAD"])
    status = _run(["status", "--porcelain"])
    return {
        "head": head,
        "branch": branch,
        "working_tree_clean": status == "" if status is not None else None,
    }


def run_harness(
    *,
    repo_root: Path = REPO_ROOT,
    upstream_dir: Path = DEFAULT_UPSTREAM_DIR,
    gloss_db_dir: Path | None = None,
    fetch_upstream: bool = False,
    require_upstream_files: bool = False,
    blind_gold_git_ref: str | None = None,
    blind_gold_dir: Path | None = None,
) -> dict[str, Any]:
    eval_root = repo_root / "tool" / "f3_eval"
    upstream_manifest_path = eval_root / "config" / "upstream_sources.json"
    corpus_sources_path = eval_root / "config" / "corpus_sources.json"
    exclusions_path = eval_root / "config" / "stage295_blind_gold_exclusions.json"
    corpus_jsonl = eval_root / "corpus" / "phase_a_corpus.jsonl"
    lock_path = eval_root / "requirements.lock"

    fetched_results = None
    if fetch_upstream:
        fetched_results = fetch_all(upstream_manifest_path, upstream_dir)

    upstream_manifest = load_json(upstream_manifest_path)
    license_report = audit_workspace(
        repo_root,
        upstream_dir=upstream_dir,
        gloss_db_dir=gloss_db_dir,
        verify_upstream_files=True,
        require_upstream_files=require_upstream_files,
    )
    corpus_report = verify_corpus_metrics(corpus_jsonl, corpus_sources_path)
    disjoint_report = check_disjointness(
        corpus_jsonl,
        exclusions_path,
        blind_gold_git_ref=blind_gold_git_ref,
        blind_gold_dir=blind_gold_dir,
    )

    overall_passed = bool(license_report["passed"] and corpus_report["passed"] and disjoint_report["passed"])
    verification_mode = (
        "full_with_upstream_hashes"
        if license_report.get("upstream_bytes_verified")
        else "clean_checkout_offline_manifest_only"
    )
    return {
        "schema_version": "1.0",
        "phase": "F3 Phase A-1 (Issue #160 / Spec #140)",
        "generated_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "verification_mode": verification_mode,
        "overall_passed": overall_passed,
        "environment": {
            "python_version": platform.python_version(),
            "python_executable": sys.executable,
            "platform": platform.platform(),
            "machine": platform.machine(),
            "stdlib_only": True,
            "requirements_lock_path": lock_path.relative_to(repo_root).as_posix() if lock_path.exists() else None,
            "requirements_lock_sha256": sha256_file(lock_path) if lock_path.exists() else None,
            "git": _git_info(repo_root),
        },
        "upstream_manifest": {
            "path": upstream_manifest_path.relative_to(repo_root).as_posix(),
            "sha256": sha256_file(upstream_manifest_path),
            "source_count": len(upstream_manifest["sources"]),
            "sources": [
                {
                    "id": s["id"],
                    "release_tag": s["release_tag"],
                    "commit_sha": s.get("commit_sha"),
                    "sha256": s["sha256"],
                    "size_bytes": s["size_bytes"],
                    "license_spdx": s["license_spdx"],
                    "isolation_zone": s["isolation_zone"],
                    "allowed_in_gloss_db": s["allowed_in_gloss_db"],
                    "allowed_in_app_base_bundle": s["allowed_in_app_base_bundle"],
                    "provenance_audit_flags": s.get("provenance_audit_flags"),
                }
                for s in upstream_manifest["sources"]
            ],
            "fetched_this_run": fetched_results,
        },
        "license_audit": license_report,
        "corpus": corpus_report,
        "disjointness": disjoint_report,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Echo Speak F3 Phase A-1 reproducible evaluation harness.")
    sub = parser.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("run", help="Run compliance audit, corpus checks, disjointness check, and emit JSON report.")
    r.add_argument("--repo-root", type=Path, default=REPO_ROOT)
    r.add_argument("--upstream-dir", type=Path, default=DEFAULT_UPSTREAM_DIR)
    r.add_argument("--gloss-db-dir", type=Path, default=None)
    r.add_argument("--fetch-upstream", action="store_true")
    r.add_argument("--require-upstream-files", action="store_true")
    r.add_argument("--blind-gold-git-ref", type=str, default=None)
    r.add_argument("--blind-gold-dir", type=Path, default=None)
    r.add_argument("--output", type=Path, default=None)
    args = parser.parse_args()

    report = run_harness(
        repo_root=args.repo_root,
        upstream_dir=args.upstream_dir,
        gloss_db_dir=args.gloss_db_dir,
        fetch_upstream=args.fetch_upstream,
        require_upstream_files=args.require_upstream_files,
        blind_gold_git_ref=args.blind_gold_git_ref,
        blind_gold_dir=args.blind_gold_dir,
    )
    rendered = json.dumps(report, indent=2, ensure_ascii=False)
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(rendered + "\n", encoding="utf-8", newline="\n")
    print(rendered)
    return 0 if report["overall_passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
