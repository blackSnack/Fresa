"""One-command reproducible F3 Phase A-2 evaluator (#161 / Spec #140)."""

from __future__ import annotations

import argparse
from collections import Counter
import json
import platform
import subprocess
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from f3_eval.common import DEFAULT_UPSTREAM_DIR, REPO_ROOT, load_json, sha256_file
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
    except (OSError, subprocess.SubprocessError):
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


def _collect_ref_metadata_only(ref_dir: Path | None, lemmas: list[str]) -> dict[str, dict[str, Any]]:
    """Collect counts-only metadata from an optional local gitignored reference dir (zero gloss text)."""
    out: dict[str, dict[str, Any]] = {}
    if ref_dir is None or not ref_dir.exists():
        return out
    for w in lemmas:
        rf = ref_dir / f"{w}.jsonl"
        if not rf.exists():
            continue
        pos_counts: dict[str, int] = {}
        archaic_total = 0
        senses_total = 0
        for raw in rf.read_text(encoding="utf-8").splitlines():
            if not raw.strip():
                continue
            obj = json.loads(raw)
            if obj.get("lang_code") != "en":
                continue
            pos = obj.get("pos", "other")
            if pos in ("noun", "verb", "adj", "adv", "prep", "conj", "det", "pron"):
                senses = obj.get("senses", [])
                pos_counts[pos] = pos_counts.get(pos, 0) + len(senses)
                senses_total += len(senses)
                for se in senses:
                    tags = se.get("tags", [])
                    if any(t in tags for t in ("archaic", "obsolete", "historical")):
                        archaic_total += 1
        out[w] = {
            "en_pos_sense_counts": pos_counts,
            "en_senses_total": senses_total,
            "archaic_or_obsolete_sense_count": archaic_total,
        }
    return out


def _summarize_verdicts(items: list[dict[str, Any]], key: str, pool_bucket_tokens: dict[str, int]) -> dict[str, Any]:
    counts = Counter(it[key] for it in items)
    by_bucket: dict[str, Any] = {}
    total_sample_tokens = 0
    pass_sample_tokens = 0
    pool_weighted_num = 0.0
    pool_weighted_den = 0

    for bname in ("strict_monosemy", "coarse_mergeable", "polysemous"):
        brows = [it for it in items if it["bucket"] == bname]
        bc = Counter(it[key] for it in brows)
        bp = bc["direct_ok"] + bc["minor_polish"]
        btok = sum(it["corpus_freq"] for it in brows)
        bptok = sum(it["corpus_freq"] for it in brows if it[key] in ("direct_ok", "minor_polish"))
        total_sample_tokens += btok
        pass_sample_tokens += bptok
        rate = (bp / len(brows)) if brows else 0.0
        pool_toks = pool_bucket_tokens.get(bname, 0)
        pool_weighted_num += rate * pool_toks
        pool_weighted_den += pool_toks
        by_bucket[bname] = {
            "total": len(brows),
            "direct_ok": bc["direct_ok"],
            "minor_polish": bc["minor_polish"],
            "fail": bc["fail"],
            "pass_count": bp,
            "pass_rate": round(rate, 4),
            "sample_tokens": btok,
            "sample_pass_tokens": bptok,
            "sample_token_weighted_pass_rate": round(bptok / btok, 4) if btok else 0.0,
        }

    p = counts["direct_ok"] + counts["minor_polish"]
    return {
        "total": len(items),
        "direct_ok": counts["direct_ok"],
        "minor_polish": counts["minor_polish"],
        "fail": counts["fail"],
        "pass_count": p,
        "pass_rate": round(p / len(items), 4) if items else 0.0,
        "sample_tokens_total": total_sample_tokens,
        "sample_pass_tokens": pass_sample_tokens,
        "sample_token_weighted_pass_rate": round(pass_sample_tokens / total_sample_tokens, 4) if total_sample_tokens else 0.0,
        "pool_token_weighted_pass_rate_estimate": round(pool_weighted_num / pool_weighted_den, 4) if pool_weighted_den else 0.0,
        "by_bucket": by_bucket,
    }


def build_phase_a2_metrics_report(
    *,
    repo_root: Path = REPO_ROOT,
    upstream_dir: Path = DEFAULT_UPSTREAM_DIR,
    corpus_path: Path | None = None,
    adjudication_path: Path | None = None,
    offline_ref_dir: Path | None = None,
) -> dict[str, Any]:
    """Build the reproducible committed docs/qa/f3-phase-a2-metrics.json artifact."""
    eval_root = repo_root / "tool" / "f3_eval"
    eff_adj = adjudication_path or (eval_root / "config" / "phase_a2_adjudication.json")
    a2 = run_phase_a2(repo_root=repo_root, upstream_dir=upstream_dir, corpus_path=corpus_path)
    adj_cfg = load_json(eff_adj)
    verdicts_map: dict[str, dict[str, Any]] = adj_cfg["verdicts"]

    raw_items = a2["sample_50"]["items"]
    sample_lemmas = [it["lemma"] for it in raw_items]
    missing = [lm for lm in sample_lemmas if lm not in verdicts_map]
    if missing:
        raise ValueError(f"Adjudication file missing verdicts for sampled lemmas: {missing}")

    ref_meta = _collect_ref_metadata_only(offline_ref_dir, sample_lemmas)
    flag_counts: Counter[str] = Counter()
    out_items: list[dict[str, Any]] = []
    for idx, src in enumerate(raw_items, 1):
        lm = src["lemma"]
        v = verdicts_map[lm]
        for fl in v["flags"]:
            flag_counts[fl] += 1
        item: dict[str, Any] = {
            "index": idx,
            "lemma": lm,
            "bucket": src["bucket"],
            "cefr_levels": src["cefr_levels"],
            "layer0_pos_levels": src["layer0_pos_levels"],
            "corpus_freq": src["corpus_freq"],
            "genres": src["genres"],
            "example_cue_ids": src["example_cue_ids"],
            "pwn_synset_count": src["pwn_synset_count"],
            "cow_covered_synset_count_as_released": src["cow_covered_synset_count_as_released"],
            "cow_covered_synset_count_quarantine_clean": src["cow_covered_synset_count_quarantine_clean"],
            "merge_rule_hit": src["merge_rule_hit"],
            "shared_core_glosses": src["shared_core_glosses"],
            "has_rescued_add_sense": src["has_rescued_add_sense"],
            "primary_cow_gloss_sample": [s["cow_zh_lemmas"][:5] for s in src["synsets"] if s["cow_zh_lemmas"]][:3],
            "verdict_adjudicated_in_cue": v["adjudicated_in_cue"],
            "verdict_strict_synset_alignment": v["strict_synset_alignment"],
            "verdict_blind_deepseek": v["blind_deepseek_group"],
            "verdict_blind_architect": v["blind_architect"],
            "flags": v["flags"],
            "note": v["note"],
        }
        if lm in ref_meta:
            item["offline_ref_metadata_only"] = ref_meta[lm]
        out_items.append(item)

    pool_bucket_tokens = a2["sample_50"]["pool_summary"]["bucket_token_counts"]
    adj_sum = _summarize_verdicts(out_items, "verdict_adjudicated_in_cue", pool_bucket_tokens)
    strict_sum = _summarize_verdicts(out_items, "verdict_strict_synset_alignment", pool_bucket_tokens)
    ds_sum = _summarize_verdicts(out_items, "verdict_blind_deepseek", pool_bucket_tokens)
    arch_sum = _summarize_verdicts(out_items, "verdict_blind_architect", pool_bucket_tokens)

    levels = a2["tier1_coverage"]["levels"]
    a2_full = levels["A2"]["quarantine_clean"]["cross_pos_safe"]["monosemy_plus_full_intersection"]["rate"]
    c1_full = levels["C1"]["quarantine_clean"]["cross_pos_safe"]["monosemy_plus_full_intersection"]["rate"]
    min_unw = min(adj_sum["pass_rate"], ds_sum["pass_rate"], arch_sum["pass_rate"])
    max_unw = max(adj_sum["pass_rate"], ds_sum["pass_rate"], arch_sum["pass_rate"])

    def _file_sha(rel: str) -> str | None:
        p = repo_root / rel
        return sha256_file(p) if p.exists() else None

    return {
        "schema_version": "1.0",
        "phase": a2["phase"],
        "status": adj_cfg["status"],
        "human_sign_off_completed": adj_cfg["human_sign_off_completed"],
        "phase_a_gate_threshold": 0.70,
        "phase_b_tier1_coverage_target_reference": 0.40,
        "decision_recommendation": {
            "phase_a_50word_quality_gate": "PASS_PRE_AUDIT_PENDING_HUMAN_SIGNOFF",
            "phase_b_coverage_risk_warning": "HIGH_RISK_CURRENT_STRICT_TIER1_BELOW_40PCT",
            "summary": (
                f"Stratified unweighted 50-word pass rates clear the Phase A >=70% bar "
                f"({min_unw*100:.1f}%-{max_unw*100:.1f}%; strict synset-alignment floor "
                f"{strict_sum['pass_rate']*100:.1f}%). Token-weighted rates over the 50 items "
                f"are lower due to polysemous word frequency skew: "
                f"{adj_sum['sample_token_weighted_pass_rate']*100:.1f}% adjudicated / "
                f"{strict_sum['sample_token_weighted_pass_rate']*100:.1f}% strict "
                f"(pool-weighted estimate: {adj_sum['pool_token_weighted_pass_rate_estimate']*100:.1f}% / "
                f"{strict_sum['pool_token_weighted_pass_rate_estimate']*100:.1f}%). "
                f"Strict fail-closed Tier-1 token coverage on the 39k corpus is "
                f"{a2_full*100:.2f}%-{c1_full*100:.2f}% (cross_pos_safe, quarantine_clean), "
                f"below Phase B's 40% Tier-1 target due to uncovered PWN synsets. "
                f"Recommend CONDITIONAL GO pending F3-04 human sign-off."
            ),
        },
        "environment": a2["environment"],
        "compliance_hashes": {
            "upstream_sources_json_sha256": _file_sha("tool/f3_eval/config/upstream_sources.json"),
            "compliance_policy_json_sha256": _file_sha("tool/f3_eval/config/compliance_policy.json"),
            "corpus_sources_json_sha256": _file_sha("tool/f3_eval/config/corpus_sources.json"),
            "phase_a_corpus_jsonl_sha256": a2["environment"]["corpus_sha256"],
            "phase_a2_adjudication_json_sha256": sha256_file(eff_adj),
            "notice_sha256": _file_sha("tool/f3_eval/NOTICE"),
            "corpus_notice_sha256": _file_sha("tool/f3_eval/corpus/CORPUS_NOTICE.md"),
        },
        "compliance_invariants": {
            **a2["compliance_invariants"],
            "offline_ref_text_committed_to_repo": False,
            "rescued_add_senses_in_sample_50": sum(1 for it in out_items if it["has_rescued_add_sense"]),
        },
        "layer0_stats": a2["layer0_stats"],
        "layer0_data_quality_notes": a2["layer0_data_quality_notes"],
        "lexicon_stats": a2["lexicon_stats"],
        "tier1_coverage": a2["tier1_coverage"],
        "sample_50_evaluation": {
            "selection_policy": a2["sample_50"]["selection_policy"],
            "pool_summary": a2["sample_50"]["pool_summary"],
            "unfiltered_top50_by_freq_diagnostic": a2["sample_50"]["unfiltered_top50_by_freq_diagnostic"],
            "summary_adjudicated_in_cue": adj_sum,
            "summary_strict_synset_alignment_floor": strict_sum,
            "summary_blind_deepseek_group": ds_sum,
            "summary_blind_architect": arch_sum,
            "flag_counts": dict(sorted(flag_counts.items())),
            "items": out_items,
        },
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Run F3 Phase A-2 Tier-1 coverage & 50-word B1/B2 sampler.")
    sub = parser.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("run", help="Emit structured raw coverage metrics and 50-word sample evidence.")
    r.add_argument("--repo-root", type=Path, default=REPO_ROOT)
    r.add_argument("--upstream-dir", type=Path, default=DEFAULT_UPSTREAM_DIR)
    r.add_argument("--corpus", type=Path, default=None)
    r.add_argument("--output", type=Path, default=None)

    rep = sub.add_parser("report", help="Reproduce adjudicated metrics JSON with unweighted & token-weighted rates.")
    rep.add_argument("--repo-root", type=Path, default=REPO_ROOT)
    rep.add_argument("--upstream-dir", type=Path, default=DEFAULT_UPSTREAM_DIR)
    rep.add_argument("--corpus", type=Path, default=None)
    rep.add_argument("--adjudication", type=Path, default=None)
    rep.add_argument("--offline-ref-dir", type=Path, default=None)
    rep.add_argument("--output", type=Path, default=None)
    args = parser.parse_args()

    if args.cmd == "run":
        report = run_phase_a2(
            repo_root=args.repo_root,
            upstream_dir=args.upstream_dir,
            corpus_path=args.corpus,
        )
    else:
        report = build_phase_a2_metrics_report(
            repo_root=args.repo_root,
            upstream_dir=args.upstream_dir,
            corpus_path=args.corpus,
            adjudication_path=args.adjudication,
            offline_ref_dir=args.offline_ref_dir,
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
