"""Pareto 3,000-5,000 CoarseSense prescreen pack generator (#162).

Anti-leakage invariant:
- Reads ONLY dev corpora (phase_a_corpus + phase_b_tuning_corpus).
- NEVER opens, imports, or accepts phase_b_golden_set.jsonl during candidate selection.
Compliance invariants:
- quarantine_clean=True (all 1,078 rescued `action == 'add'` rows excluded).
- Zero CC-CEDICT <Pronunciation> / pinyin fields.
- Zero Octanove provenance rows.
- objective_level strictly None on every emitted CoarseSense.
- Every record marked UNREVIEWED_PRESCREEN_DO_NOT_SHIP.
"""

from __future__ import annotations

import argparse
import json
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any, Sequence

from f3_eval.coarse_sense import build_coarse_senses, load_coarse_sense_rules
from f3_eval.common import CONFIG_DIR, CORPUS_DIR, DEFAULT_UPSTREAM_DIR, EVAL_ROOT, read_jsonl, sha256_file
from f3_eval.lexicon_loader import CEFR_RANK, load_layer0_table, load_pwn_and_cow
from f3_eval.tier1_coverage import collect_corpus_tokens

DEFAULT_ARTIFACTS_DIR = EVAL_ROOT / "artifacts"
_FORBIDDEN_KEYS = frozenset({"pinyin", "pronunciation", "pronunciation_ipa"})
_FORBIDDEN_SUBSTRINGS = ("octanove", "cc-by-sa", "cc by-sa", "kaikki", "wiktionary", "cc-cedict", "cedict", "ecdict", "oxford", "lexicala", "collins")


def assert_no_compliance_violations(records: Sequence[dict[str, Any]]) -> None:
    """Hard pipeline assertion blocking Octanove, Layer-0 leakage, rescued add, pinyin, or ship tags."""
    for idx, rec in enumerate(records):
        if rec.get("objective_level") is not None:
            raise ValueError(f"Record {idx} violates frozen invariant: objective_level must be None")
        if rec.get("rescued_add_included"):
            raise ValueError(f"Record {idx} violates quarantine invariant: rescued_add_included is True")
        if rec.get("review_status") != "UNREVIEWED_PRESCREEN_DO_NOT_SHIP":
            raise ValueError(f"Record {idx} must carry UNREVIEWED_PRESCREEN_DO_NOT_SHIP review_status")
        for key in rec:
            if key.casefold() in _FORBIDDEN_KEYS:
                raise ValueError(f"Record {idx} contains forbidden key '{key}'")
        blob = json.dumps(rec, ensure_ascii=False).casefold()
        for bad in _FORBIDDEN_SUBSTRINGS:
            if bad in blob:
                raise ValueError(f"Record {idx} contains forbidden provenance/license term '{bad}'")


def build_pareto_prescreen_pack(
    *,
    upstream_dir: Path = DEFAULT_UPSTREAM_DIR,
    phase_a_corpus_path: Path = CORPUS_DIR / "phase_a_corpus.jsonl",
    tuning_corpus_path: Path = CORPUS_DIR / "phase_b_tuning_corpus.jsonl",
    rules_path: Path = CONFIG_DIR / "coarse_sense_rules.json",
    out_dir: Path = DEFAULT_ARTIFACTS_DIR,
    target_min: int = 3000,
    target_max: int = 5000,
    target_count: int = 4000,
) -> dict[str, Any]:
    """Generate a reproducible Pareto 3,000-5,000 unreviewed CoarseSense candidate pack."""
    if not (target_min <= target_count <= target_max):
        raise ValueError(f"target_count {target_count} outside [{target_min}, {target_max}]")

    # Anti-leakage path guard: refuse if someone ever passes a golden-set filename.
    for p in (phase_a_corpus_path, tuning_corpus_path):
        if "golden" in p.name.casefold():
            raise ValueError(f"Anti-leakage guard: refusing to read golden-set file '{p}' for Pareto prescreen!")

    dev_cues = read_jsonl(phase_a_corpus_path) + read_jsonl(tuning_corpus_path)
    layer0 = load_layer0_table(upstream_dir)
    lex = load_pwn_and_cow(upstream_dir)
    rules = load_coarse_sense_rules(rules_path)
    homograph_set = set(rules.get("homograph_high_risk_lemmas", ()))

    content_tokens, corpus_summary = collect_corpus_tokens(dev_cues, layer0, lex)
    cue_text_by_id = {c["id"]: c.get("text", "") for c in dev_cues}

    # Count unknown content tokens at A2 threshold (plus all content tokens as secondary frequency key).
    freq_a2_unknown_all: Counter[str] = Counter()
    freq_all_content: Counter[str] = Counter()
    example_cue_by_lemma: dict[str, str] = {}
    genres_by_lemma: dict[str, Counter[str]] = defaultdict(Counter)

    for tok in content_tokens:
        lm = tok["lemma"]
        freq_all_content[lm] += 1
        genres_by_lemma[lm][tok["genre"]] += 1
        if lm not in example_cue_by_lemma:
            example_cue_by_lemma[lm] = cue_text_by_id.get(tok["cue_id"], "")
        l0_map = layer0.levels_for_lemma(lm)
        if l0_map and min(CEFR_RANK[lv] for lv in l0_map.values()) <= CEFR_RANK["A2"]:
            continue
        freq_a2_unknown_all[lm] += 1

    # Rank PWN-indexed unknown lemmas strictly by (A2 unknown freq desc, overall dev freq desc, lemma asc).
    freq_a2_unknown = {lm: cnt for lm, cnt in freq_a2_unknown_all.items() if lm in lex.lemma_all_pos}
    ranked_lemmas = sorted(
        freq_a2_unknown,
        key=lambda lm: (-freq_a2_unknown[lm], -freq_all_content[lm], lm),
    )

    total_a2_unknown_all_toks = sum(freq_a2_unknown_all.values())
    total_a2_unknown_toks = sum(freq_a2_unknown.values())
    cum_toks = 0
    lemmas_for_80pct: list[str] = []
    for lm in ranked_lemmas:
        cum_toks += freq_a2_unknown[lm]
        lemmas_for_80pct.append(lm)
        if total_a2_unknown_toks > 0 and (cum_toks / total_a2_unknown_toks) >= 0.80:
            break
    head_80_set = set(lemmas_for_80pct)

    # Expand CoarseSense entries for the head lemmas covering >=80% of A2 unknown content tokens,
    # keeping track of split-reason counts for Phase B visibility.
    all_entries: list[dict[str, Any]] = []
    split_reason_counts: Counter[str] = Counter()
    seen_cs_ids: set[str] = set()

    for lm in ranked_lemmas:
        positions = lex.positions_for(lm)
        is_cross_pos = len(positions) > 1
        lemma_freq = freq_a2_unknown[lm]
        in_head_80 = lm in head_80_set

        # Build CoarseSenses for every POS of this lemma.
        cs_for_lemma: list[Any] = []
        for pos in positions:
            cs_for_lemma.extend(build_coarse_senses(lm, pos, lex, rules))

        # Check cross-POS Tier-1 safety (zero-POS-tagger honesty).
        all_covered = all(len(c.cow_zh_glosses) > 0 for c in cs_for_lemma)
        is_strict_mono_lemma = len(cs_for_lemma) == 1 and cs_for_lemma[0].merge_status == "strict_monosemy"
        is_single_merged_lemma = len(cs_for_lemma) == 1 and cs_for_lemma[0].merge_status == "coarse_merged"

        for cs in cs_for_lemma:
            if cs.coarse_sense_id in seen_cs_ids:
                raise ValueError(f"Global CoarseSense ID collision: {cs.coarse_sense_id}")
            seen_cs_ids.add(cs.coarse_sense_id)
            for sr in cs.split_reasons:
                split_reason_counts[sr] += 1

            risk_flags: list[str] = []
            if cs.merge_status == "strict_monosemy" and is_strict_mono_lemma:
                bucket = "tier1_strict_monosemy"
                priority_tier = 1
            elif cs.merge_status == "coarse_merged" and is_single_merged_lemma:
                bucket = "tier1_coarse_merged"
                priority_tier = 2
            elif cs.merge_status in ("strict_monosemy", "coarse_merged", "singleton_covered") and cs.cow_zh_glosses:
                bucket = "polysemous_cow_covered"
                priority_tier = 3
                risk_flags.append("high_risk_review")
            else:
                bucket = "uncovered_needs_authoring"
                priority_tier = 4
                risk_flags.append("needs_first_party_authoring")

            if is_cross_pos:
                risk_flags.append("cross_pos_homograph")
            if lm in homograph_set:
                risk_flags.append("known_homograph_high_risk")
                if "high_risk_review" not in risk_flags:
                    risk_flags.append("high_risk_review")
            if len(cs.cow_zh_glosses) > 3:
                risk_flags.append("secondary_gloss_check")
            if cs.excluded_rescued_add_count > 0:
                risk_flags.append("rescued_add_excluded")
            if all_covered is False and bucket == "polysemous_cow_covered":
                risk_flags.append("sibling_uncovered_gap")

            all_entries.append(
                {
                    "coarse_sense_id": cs.coarse_sense_id,
                    "rule_version": cs.rule_version,
                    "lemma": lm,
                    "pos": cs.pos,
                    "synset_ids": list(cs.synset_ids),
                    "lex_filenums": list(cs.lex_filenums),
                    "pwn_en_glosses": list(cs.pwn_en_glosses),
                    "cow_zh_glosses": list(cs.cow_zh_glosses),
                    "shared_core_glosses": list(cs.shared_core_glosses),
                    "merge_status": cs.merge_status,
                    "prescreen_bucket": bucket,
                    "priority_tier": priority_tier,
                    "risk_flags": sorted(set(risk_flags)),
                    "split_reasons": list(cs.split_reasons),
                    "in_head_80pct_lemmas": in_head_80,
                    "corpus_freq": lemma_freq,
                    "all_content_freq": freq_all_content[lm],
                    "genres": dict(sorted(genres_by_lemma[lm].items())),
                    "example_cue_text": example_cue_by_lemma[lm],
                    "excluded_rescued_add_count": cs.excluded_rescued_add_count,
                    "rescued_add_included": False,
                    "source_provenance": cs.source_provenance,
                    "objective_level": None,
                    "review_status": "UNREVIEWED_PRESCREEN_DO_NOT_SHIP",
                }
            )

    # Prioritized Pareto selection (3,000-5,000 items):
    # 1) Head 80%+ lemmas ALWAYS come before non-head freq=1 tail lemmas.
    # 2) Within each band, Tier-1 strict monosemy & coarse-merged come FIRST.
    def _sort_key(e: dict[str, Any]) -> tuple[Any, ...]:
        is_t1 = 0 if e["priority_tier"] in (1, 2) else 1
        return (
            0 if e["in_head_80pct_lemmas"] else 1,
            is_t1,
            e["priority_tier"] if is_t1 == 0 else 0,
            -e["corpus_freq"],
            e["priority_tier"],
            -e["all_content_freq"],
            e["lemma"],
            e["pos"],
            e["coarse_sense_id"],
        )

    ordered = sorted(all_entries, key=_sort_key)
    if len(ordered) < target_min:
        raise RuntimeError(f"Insufficient dev CoarseSense entries ({len(ordered)}) for min {target_min}")
    selected = ordered[: min(target_count, len(ordered))]
    for rank, rec in enumerate(selected, 1):
        rec["rank"] = rank

    # Compute exact token coverage across BOTH PWN-indexed and all (incl. OOV) denominators,
    # and separately report the subset whose lemmas actually carry >=1 COW Chinese gloss.
    selected_lemmas = {r["lemma"] for r in selected}
    glossed_lemmas = {r["lemma"] for r in selected if r["cow_zh_glosses"]}
    covered_a2_toks = sum(freq_a2_unknown[lm] for lm in selected_lemmas)
    covered_a2_toks_glossed = sum(freq_a2_unknown[lm] for lm in glossed_lemmas)
    a2_tok_cov_pwn = (covered_a2_toks / total_a2_unknown_toks) if total_a2_unknown_toks else 0.0
    a2_tok_cov_all = (covered_a2_toks / total_a2_unknown_all_toks) if total_a2_unknown_all_toks else 0.0
    a2_tok_cov_glossed_pwn = (covered_a2_toks_glossed / total_a2_unknown_toks) if total_a2_unknown_toks else 0.0
    a2_tok_cov_glossed_all = (covered_a2_toks_glossed / total_a2_unknown_all_toks) if total_a2_unknown_all_toks else 0.0

    # Hard compliance assertion before writing ANY byte to disk.
    assert_no_compliance_violations(selected)

    out_dir.mkdir(parents=True, exist_ok=True)
    pack_path = out_dir / "pareto_candidates.jsonl"
    with pack_path.open("w", encoding="utf-8", newline="\n") as f:
        for rec in selected:
            f.write(json.dumps(rec, ensure_ascii=False) + "\n")

    bucket_counts = Counter(r["prescreen_bucket"] for r in selected)
    risk_counts = Counter(fl for r in selected for fl in r["risk_flags"])
    manifest = {
        "schema_version": "1.0",
        "phase": "F3 Phase B-1 (Issue #162 / Spec #140)",
        "status": "UNREVIEWED_PRESCREEN_DO_NOT_SHIP",
        "shipping_approved": False,
        "human_sign_off_completed": False,
        "rule_version": rules["rule_version"],
        "coarse_sense_rules_sha256": sha256_file(rules_path),
        "dev_corpora_used_only": [
            {"path": phase_a_corpus_path.name, "sha256": sha256_file(phase_a_corpus_path)},
            {"path": tuning_corpus_path.name, "sha256": sha256_file(tuning_corpus_path)},
        ],
        "golden_set_touched": False,
        "dev_corpus_summary": corpus_summary,
        "pack_path": pack_path.name,
        "pack_sha256": sha256_file(pack_path),
        "pack_bytes": pack_path.stat().st_size,
        "total_candidate_pool_coarse_senses": len(all_entries),
        "selected_count": len(selected),
        "target_range": {"min": target_min, "max": target_max},
        "selected_unique_lemmas": len(selected_lemmas),
        "a2_unknown_tokens_total_all_incl_oov": total_a2_unknown_all_toks,
        "a2_unknown_tokens_oov_not_in_pwn": total_a2_unknown_all_toks - total_a2_unknown_toks,
        "a2_unknown_tokens_total_pwn_indexed": total_a2_unknown_toks,
        "a2_unknown_tokens_covered_by_selected_lemmas": covered_a2_toks,
        "a2_unknown_token_coverage_rate_pwn_indexed": round(a2_tok_cov_pwn, 6),
        "a2_unknown_token_coverage_rate_all_incl_oov": round(a2_tok_cov_all, 6),
        "a2_unknown_tokens_covered_with_cow_gloss": covered_a2_toks_glossed,
        "a2_unknown_token_coverage_rate_with_cow_gloss_pwn_indexed": round(a2_tok_cov_glossed_pwn, 6),
        "a2_unknown_token_coverage_rate_with_cow_gloss_all_incl_oov": round(a2_tok_cov_glossed_all, 6),
        "non_head_tier1_count": sum(1 for r in selected if r["priority_tier"] in (1, 2) and not r["in_head_80pct_lemmas"]),
        "lemmas_needed_for_80pct_a2_unknown_pwn_indexed": len(lemmas_for_80pct),
        "bucket_counts": dict(sorted(bucket_counts.items())),
        "risk_flag_counts": dict(sorted(risk_counts.items())),
        "pool_split_reason_counts": dict(sorted(split_reason_counts.items())),
        "compliance_invariants": {
            "pronunciations_stripped": lex.stats["pronunciations_stripped"],
            "pronunciations_retained": 0,
            "rescued_add_rows_excluded": lex.stats["rescued_add_pairs"],
            "rescued_add_included_count": 0,
            "sense_level_objective_level_populated": False,
            "non_permissive_sources_included": False,
        },
    }
    manifest_path = out_dir / "pareto_manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    return manifest


def main() -> int:
    parser = argparse.ArgumentParser(description="Build Pareto 3k-5k unreviewed CoarseSense prescreen pack.")
    parser.add_argument("--target-count", type=int, default=4000)
    parser.add_argument("--out-dir", type=Path, default=DEFAULT_ARTIFACTS_DIR)
    args = parser.parse_args()
    manifest = build_pareto_prescreen_pack(out_dir=args.out_dir, target_count=args.target_count)
    print(json.dumps(manifest, indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
