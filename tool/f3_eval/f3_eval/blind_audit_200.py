"""Deterministic 200-item random blind-audit sampler & scorer for F3-04 (#162 / #163)."""

from __future__ import annotations

import argparse
import json
import math
import random
from collections import Counter
from pathlib import Path
from typing import Any, Sequence

from f3_eval.common import EVAL_ROOT, load_json, read_jsonl, sha256_file

DEFAULT_ARTIFACTS_DIR = EVAL_ROOT / "artifacts"
DEFAULT_SEED = 20261225
DEFAULT_SAMPLE_SIZE = 200
MAX_ALLOWED_ERRORS = 2  # <= 1.0% point estimate on n=200 (#136 / #163)
MAX_ALLOWED_MUST_REJECT_ERRORS = 0

FORBIDDEN_SHEET_KEYS = frozenset(
    {
        "coarse_sense_id",
        "priority_tier",
        "prescreen_bucket",
        "risk_flags",
        "split_reasons",
        "corpus_freq",
        "all_content_freq",
        "rank",
        "source_id",
        "source_url",
        "in_head_80pct_lemmas",
        "genres",
        "example_cue_id",
    }
)


def _binom_cdf(k: int, n: int, p: float) -> float:
    total = 0.0
    for i in range(0, k + 1):
        # Compute in log-space for numerical stability.
        log_term = (
            math.lgamma(n + 1)
            - math.lgamma(i + 1)
            - math.lgamma(n - i + 1)
            + i * math.log(p)
            + (n - i) * math.log(1.0 - p)
        )
        total += math.exp(log_term)
    return total


def clopper_pearson_upper_95(k: int, n: int, alpha: float = 0.05) -> float:
    """Exact one-sided (1-alpha) Clopper-Pearson upper confidence bound for k errors in n trials."""
    if n <= 0:
        return 1.0
    if k >= n:
        return 1.0
    lo, hi = 0.0, 1.0
    for _ in range(80):
        mid = (lo + hi) / 2.0
        if _binom_cdf(k, n, mid) > alpha:
            lo = mid
        else:
            hi = mid
    return round(hi, 6)


def sample_blind_audit_200(
    pack_records: Sequence[dict[str, Any]],
    *,
    sample_size: int = DEFAULT_SAMPLE_SIZE,
    seed: int = DEFAULT_SEED,
    pack_sha256: str = "",
    glossed_only: bool = True,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    """Draw a deterministic uniform random blind-audit sample stripping all system hints."""
    eligible = [r for r in pack_records if r.get("cow_zh_glosses")] if glossed_only else list(pack_records)
    if len(eligible) < sample_size:
        raise ValueError(f"Eligible pool has {len(eligible)} records, fewer than sample_size={sample_size}")

    rng = random.Random(seed)
    indices = rng.sample(range(len(eligible)), k=sample_size)
    # Shuffle drawn order independently to remove any rank correlation.
    rng.shuffle(indices)

    sheet: list[dict[str, Any]] = []
    key_entries: list[dict[str, Any]] = []
    bucket_counts: Counter[str] = Counter()

    for pos, idx in enumerate(indices, 1):
        rec = eligible[idx]
        audit_id = f"BA-{pos:03d}"
        cue_text = str(rec.get("example_cue_text") or "")
        # Omit cues uniformly on the blind worksheet: attaching cues only to single-POS
        # monosemous items creates a 100% bijection revealing prescreen_bucket to reviewers.
        # Verified monosemous cues remain preserved in pareto_candidates.jsonl & blind_audit_200_key.json.
        sheet_row = {
            "audit_id": audit_id,
            "lemma": rec["lemma"],
            "pos": rec["pos"],
            "pwn_en_glosses": rec.get("pwn_en_glosses", []),
            "candidate_zh_glosses": rec.get("cow_zh_glosses", []),
            "example_cue_text": "",
            "context_status": "omitted_for_blind_review_pending_human",
            "human_verdict": "",
            "error_type": "",
            "reviewer_note": "",
        }
        # Assert zero leaked system hints.
        leaked = FORBIDDEN_SHEET_KEYS.intersection(sheet_row.keys())
        if leaked:
            raise ValueError(f"Hint leakage in blind worksheet: {sorted(leaked)}")
        sheet.append(sheet_row)

        bucket = str(rec.get("prescreen_bucket", "unknown"))
        bucket_counts[bucket] += 1
        key_entries.append(
            {
                "audit_id": audit_id,
                "coarse_sense_id": rec["coarse_sense_id"],
                "lemma": rec["lemma"],
                "pos": rec["pos"],
                "prescreen_bucket": bucket,
                "priority_tier": rec.get("priority_tier"),
                "risk_flags": rec.get("risk_flags", []),
                "context_status": rec.get("context_status", "unverified_empty"),
                "example_cue_id": rec.get("example_cue_id"),
                "example_cue_text": cue_text,
                "corpus_freq": rec.get("corpus_freq"),
                "rank": rec.get("rank"),
            }
        )

    verified_ctx_count = sum(1 for e in key_entries if e["example_cue_text"])
    empty_ctx_count = len(key_entries) - verified_ctx_count

    key_doc = {
        "schema_version": "1.0",
        "phase": "F3 Phase B-1 -> F3-04 (#162 / #163)",
        "status": "SEALED_PENDING_F3_04_HUMAN_BLIND_AUDIT",
        "human_review_completed": False,
        "seed": seed,
        "sampling_pool": "glossed_entries_only" if glossed_only else "all_pack_entries",
        "sampling_method": "uniform_random_without_replacement_shuffled_opaque_ids",
        "sample_size": sample_size,
        "population_size": len(eligible),
        "total_pack_size": len(pack_records),
        "excluded_uncovered_count": len(pack_records) - len(eligible),
        "pack_sha256": pack_sha256,
        "max_allowed_errors": MAX_ALLOWED_ERRORS,
        "max_allowed_error_rate_point_estimate": round(MAX_ALLOWED_ERRORS / sample_size, 4),
        "max_allowed_must_reject_errors": MAX_ALLOWED_MUST_REJECT_ERRORS,
        "statistical_power_disclosure": {
            "note": "Point estimate <=1% (<=2/200) per #136/#163. Exact one-sided 95% Clopper-Pearson upper bounds are reported transparently.",
            "upper_95_bound_at_0_errors": clopper_pearson_upper_95(0, sample_size),
            "upper_95_bound_at_1_error": clopper_pearson_upper_95(1, sample_size),
            "upper_95_bound_at_2_errors": clopper_pearson_upper_95(2, sample_size),
        },
        "sample_bucket_distribution": dict(sorted(bucket_counts.items())),
        "verified_context_count_in_key": verified_ctx_count,
        "empty_context_count_in_key": empty_ctx_count,
        "sheet_cues_omitted_for_blindness": len(sheet),
        "entries": key_entries,
    }
    return sheet, key_doc


def score_blind_audit_sheet(sheet_path: Path, key_path: Path) -> dict[str, Any]:
    """Score a completed F3-04 blind audit worksheet against the sealed key."""
    key_doc = load_json(key_path)
    rows = read_jsonl(sheet_path)
    key_ids = {e["audit_id"] for e in key_doc["entries"]}
    seen_ids = {r.get("audit_id") for r in rows}
    if seen_ids != key_ids or len(rows) != len(key_ids):
        raise ValueError("Worksheet audit_ids do not match sealed key exactly.")

    incomplete = sum(1 for r in rows if r.get("human_verdict") not in ("ok", "error"))
    if incomplete:
        raise ValueError(f"Worksheet has {incomplete} incomplete verdicts (expected 'ok' or 'error').")

    errors = [r for r in rows if r["human_verdict"] == "error"]
    must_reject_errors = [r for r in errors if r.get("error_type") == "must_reject_leak"]
    n = len(rows)
    k = len(errors)
    upper_95 = clopper_pearson_upper_95(k, n)
    passed_point = k <= int(key_doc["max_allowed_errors"]) and len(must_reject_errors) <= int(
        key_doc["max_allowed_must_reject_errors"]
    )
    return {
        "total": n,
        "error_count": k,
        "must_reject_error_count": len(must_reject_errors),
        "error_rate_point_estimate": round(k / n, 6) if n else 0.0,
        "clopper_pearson_upper_95": upper_95,
        "passed_point_estimate_1pct": passed_point,
        "passed_strict_95_upper_bound_1pct": upper_95 <= 0.01,
    }


def generate_blind_audit_files(
    *,
    pack_path: Path = DEFAULT_ARTIFACTS_DIR / "pareto_candidates.jsonl",
    out_dir: Path = DEFAULT_ARTIFACTS_DIR,
    seed: int = DEFAULT_SEED,
    sample_size: int = DEFAULT_SAMPLE_SIZE,
    glossed_only: bool = True,
) -> dict[str, Any]:
    pack_records = read_jsonl(pack_path)
    pack_sha = sha256_file(pack_path)
    sheet, key_doc = sample_blind_audit_200(
        pack_records,
        sample_size=sample_size,
        seed=seed,
        pack_sha256=pack_sha,
        glossed_only=glossed_only,
    )

    out_dir.mkdir(parents=True, exist_ok=True)
    sheet_path = out_dir / "blind_audit_200_sheet.jsonl"
    key_path = out_dir / "blind_audit_200_key.json"
    with sheet_path.open("w", encoding="utf-8", newline="\n") as f:
        for row in sheet:
            f.write(json.dumps(row, ensure_ascii=False) + "\n")
    key_doc["sheet_sha256"] = sha256_file(sheet_path)
    key_path.write_text(json.dumps(key_doc, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    return {
        "sheet_path": sheet_path.name,
        "sheet_sha256": key_doc["sheet_sha256"],
        "key_path": key_path.name,
        "key_sha256": sha256_file(key_path),
        "sample_size": sample_size,
        "seed": seed,
        "pack_sha256": pack_sha,
        "sample_bucket_distribution": key_doc["sample_bucket_distribution"],
        "verified_context_count_in_key": key_doc["verified_context_count_in_key"],
        "empty_context_count_in_key": key_doc["empty_context_count_in_key"],
        "sheet_cues_omitted_for_blindness": key_doc["sheet_cues_omitted_for_blindness"],
        "statistical_power_disclosure": key_doc["statistical_power_disclosure"],
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate or score the 200-item random blind audit for F3-04.")
    sub = parser.add_subparsers(dest="cmd", required=True)
    g = sub.add_parser("sample")
    g.add_argument("--pack", type=Path, default=DEFAULT_ARTIFACTS_DIR / "pareto_candidates.jsonl")
    g.add_argument("--out-dir", type=Path, default=DEFAULT_ARTIFACTS_DIR)
    g.add_argument("--seed", type=int, default=DEFAULT_SEED)
    g.add_argument("--sample-size", type=int, default=DEFAULT_SAMPLE_SIZE)
    g.add_argument("--include-uncovered", action="store_true", help="Include empty uncovered rows in sampling pool.")

    s = sub.add_parser("score")
    s.add_argument("--sheet", type=Path, required=True)
    s.add_argument("--key", type=Path, default=DEFAULT_ARTIFACTS_DIR / "blind_audit_200_key.json")
    args = parser.parse_args()

    if args.cmd == "sample":
        print(
            json.dumps(
                generate_blind_audit_files(
                    pack_path=args.pack,
                    out_dir=args.out_dir,
                    seed=args.seed,
                    sample_size=args.sample_size,
                    glossed_only=not args.include_uncovered,
                ),
                indent=2,
                ensure_ascii=False,
            )
        )
        return 0
    res = score_blind_audit_sheet(args.sheet, args.key)
    print(json.dumps(res, indent=2, ensure_ascii=False))
    return 0 if res["passed_point_estimate_1pct"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
