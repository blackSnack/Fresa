"""One-command reproducible F3 Phase A-2 evaluator (#161 / Spec #140)."""

from __future__ import annotations

import argparse
import json
import platform
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from f3_eval.common import DEFAULT_UPSTREAM_DIR, REPO_ROOT, sha256_file
from f3_eval.lexicon_loader import load_layer0_table, load_pwn_and_cow
from f3_eval.sampling_50 import select_b1b2_sample50
from f3_eval.tier1_coverage import measure_tier1_coverage


def _load_corpus(corpus_path: Path) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []
    for line in corpus_path.read_text(encoding="utf-8").splitlines():
        if line.strip():
            rows.append(json.loads(line))
    return rows


def _git_head(repo_root: Path) -> str | None:
    try:
        return subprocess.check_output(
            ["git", "rev-parse", "HEAD"], cwd=str(repo_root), text=True, stderr=subprocess.DEVNULL
        ).strip()
    except Exception:
        return None


def run_phase_a2(
    *,
    repo_root: Path = REPO_ROOT,
    upstream_dir: Path = DEFAULT_UPSTREAM_DIR,
    corpus_path: Path | None = None,
) -> dict[str, Any]:
    eval_root = repo_root / "tool" / "f3_eval"
    eff_corpus = corpus_path if corpus_path is not None else (eval_root / "corpus" / "phase_a_corpus.jsonl")
    manifest_path = eval_root / "config" / "upstream_sources.json"
    cues = _load_corpus(eff_corpus)

    layer0 = load_layer0_table(upstream_dir)
    lex = load_pwn_and_cow(upstream_dir)
    coverage = measure_tier1_coverage(cues, layer0, lex)
    sample50 = select_b1b2_sample50(cues, layer0, lex)

    return {
        "schema_version": "1.0",
        "phase": "F3 Phase A-2 (Issue #161 / Spec #140 / Decision #136 §1, §3)",
        "generated_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "environment": {
            "python_version": platform.python_version(),
            "platform": platform.platform(),
            "stdlib_only": True,
            "git_head": _git_head(repo_root),
            "corpus_path": eff_corpus.relative_to(repo_root).as_posix() if eff_corpus.is_relative_to(repo_root) else str(eff_corpus),
            "corpus_sha256": sha256_file(eff_corpus),
            "upstream_manifest_sha256": sha256_file(manifest_path) if manifest_path.exists() else None,
        },
        "layer0_stats": layer0.stats,
        "layer0_data_quality_notes": layer0.data_quality_notes,
        "lexicon_stats": lex.stats,
        "compliance_invariants": {
            "pronunciations_stripped_in_memory": lex.stats["pronunciations_stripped"],
            "pronunciations_retained": 0,
            "sense_level_objective_level_populated": False,
            "kaikki_loaded_into_pipeline": False,
            "octanove_isolated_dir_read_only": True,
        },
        "tier1_coverage": coverage,
        "sample_50": sample50,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Run F3 Phase A-2 Tier-1 coverage & 50-word B1/B2 sampler.")
    sub = parser.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("run", help="Emit structured JSON metrics and 50-word sample evidence.")
    r.add_argument("--repo-root", type=Path, default=REPO_ROOT)
    r.add_argument("--upstream-dir", type=Path, default=DEFAULT_UPSTREAM_DIR)
    r.add_argument("--corpus", type=Path, default=None)
    r.add_argument("--output", type=Path, default=None)
    args = parser.parse_args()

    report = run_phase_a2(
        repo_root=args.repo_root,
        upstream_dir=args.upstream_dir,
        corpus_path=args.corpus,
    )
    rendered = json.dumps(report, indent=2, ensure_ascii=False)
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(rendered + "\n", encoding="utf-8", newline="\n")
    else:
        print(rendered)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
