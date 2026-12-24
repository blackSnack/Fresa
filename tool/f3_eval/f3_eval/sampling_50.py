"""Deterministic stratified frequency sampler for the 50-word B1/B2 blind-listening audit."""

from __future__ import annotations

from collections import Counter, defaultdict
from typing import Any, Sequence

from f3_eval.lexicon_loader import CEFR_RANK, Layer0Table, LexiconData
from f3_eval.morphology import merge_coarse_senses
from f3_eval.tier1_coverage import _collect_corpus_tokens

DEFAULT_QUOTAS: dict[str, int] = {
    "strict_monosemy": 15,
    "coarse_mergeable": 15,
    "polysemous": 20,
}


def select_b1b2_sample50(
    cues: Sequence[dict[str, Any]],
    layer0: Layer0Table,
    lex: LexiconData,
    *,
    quotas: dict[str, int] | None = None,
) -> dict[str, Any]:
    """Select 50 deterministic high-frequency B1/B2 unknown lemmas across 3 structural buckets.

    Pool rule:
    - Evaluated content tokens from Phase A English corpus (6 French mojibake cues +
      1 credit line excluded; contractions expanded; fillers/function/proper-noun candidates skipped).
    - Minimum non-function Layer 0 CEFR level for the lemma is strictly B1 or B2
      (so no A1/A2 known words leak into the blind-listening sample).
    - Classified across all PWN POS of the lemma (zero-POS-tagger honesty).
    """
    eff_quotas = dict(DEFAULT_QUOTAS if quotas is None else quotas)
    target_total = sum(eff_quotas.values())

    content_tokens, _summary = _collect_corpus_tokens(cues, layer0, lex)
    cue_text_by_id = {c["id"]: c.get("text", "") for c in cues}

    freq: Counter[str] = Counter()
    genres_by_lemma: dict[str, Counter[str]] = defaultdict(Counter)
    cue_ids_by_lemma: dict[str, list[str]] = defaultdict(list)
    seen_cue_per_lemma: dict[str, set[str]] = defaultdict(set)

    for item in content_tokens:
        lm = item["lemma"]
        l0_all_pos = layer0.levels_for_lemma(lm)
        if not l0_all_pos:
            continue
        # Exclude words already known at A1/A2 in ANY Layer-0 POS (including function POS like more/through/while/last).
        min_rank = min(CEFR_RANK[lv] for lv in l0_all_pos.values())
        if min_rank not in (CEFR_RANK["B1"], CEFR_RANK["B2"]):
            continue
        freq[lm] += 1
        genres_by_lemma[lm][item["genre"]] += 1
        cid = item["cue_id"]
        if cid not in seen_cue_per_lemma[lm] and len(cue_ids_by_lemma[lm]) < 3:
            seen_cue_per_lemma[lm].add(cid)
            cue_ids_by_lemma[lm].append(cid)

    records_by_bucket: dict[str, list[dict[str, Any]]] = {
        "strict_monosemy": [],
        "coarse_mergeable": [],
        "polysemous": [],
    }
    all_records: list[dict[str, Any]] = []

    for lm, cnt in sorted(freq.items(), key=lambda kv: (-kv[1], kv[0])):
        l0_pos_map = layer0.levels_for_lemma(lm)
        cefr_levels = sorted(set(l0_pos_map.values()), key=lambda lv: CEFR_RANK[lv])
        pwn_pos = list(lex.positions_for(lm))
        all_ss: list[str] = []
        for p in pwn_pos:
            all_ss.extend(lex.synsets_for(lm, p))

        gloss_map_rel = {sid: lex.cow_lemmas(sid, exclude_rescued=False) for sid in all_ss}
        gloss_map_clean = {sid: lex.cow_lemmas(sid, exclude_rescued=True) for sid in all_ss}
        merge_rel = merge_coarse_senses(all_ss, gloss_map_rel)
        merge_clean = merge_coarse_senses(all_ss, gloss_map_clean)

        if merge_rel.synset_count == 1 and merge_rel.all_synsets_covered:
            bucket = "strict_monosemy"
            merge_rule = "strict_monosemy"
        elif merge_rel.synset_count > 1 and merge_rel.all_synsets_covered and merge_rel.full_intersection_is_one:
            bucket = "coarse_mergeable"
            merge_rule = "full_intersection"
        elif merge_rel.synset_count > 1 and merge_rel.all_synsets_covered and merge_rel.exact_shared_cluster_count == 1:
            bucket = "coarse_mergeable"
            merge_rule = "exact_shared_component"
        else:
            bucket = "polysemous"
            merge_rule = "none"

        synset_details: list[dict[str, Any]] = []
        has_rescued = False
        rescued_senses: list[dict[str, str]] = []
        for sid in all_ss:
            rec = lex.synsets[sid]
            zh_all = gloss_map_rel[sid]
            rescued_here = [z for z in zh_all if lex.is_rescued_sense(sid, z)]
            if rescued_here:
                has_rescued = True
                for z in rescued_here:
                    rescued_senses.append({"synset_id": sid, "zh_lemma": z})
            synset_details.append(
                {
                    "synset_id": sid,
                    "pos": rec.pos,
                    "en_gloss": rec.en_gloss,
                    "cow_zh_lemmas": zh_all,
                    "cow_zh_defs": list(lex.cow_zh_defs_by_synset.get(sid, ())),
                    "rescued_add_lemmas": rescued_here,
                }
            )

        cids = cue_ids_by_lemma[lm]
        entry = {
            "lemma": lm,
            "bucket": bucket,
            "cefr_levels": cefr_levels,
            "layer0_pos_levels": dict(sorted(l0_pos_map.items())),
            "pwn_all_pos": pwn_pos,
            "corpus_freq": cnt,
            "genres": dict(sorted(genres_by_lemma[lm].items())),
            "example_cue_ids": cids,
            "example_cues": [cue_text_by_id.get(cid, "") for cid in cids[:2]],
            "pwn_synset_count": merge_rel.synset_count,
            "cow_covered_synset_count_as_released": merge_rel.covered_synset_count,
            "cow_covered_synset_count_quarantine_clean": merge_clean.covered_synset_count,
            "merge_rule_hit": merge_rule,
            "shared_core_glosses": list(merge_rel.shared_core_glosses),
            "exact_shared_cluster_count": merge_rel.exact_shared_cluster_count,
            "quarantine_clean_still_tier1": bool(
                (merge_clean.synset_count == 1 and merge_clean.all_synsets_covered)
                or (
                    merge_clean.synset_count > 1
                    and merge_clean.all_synsets_covered
                    and (merge_clean.full_intersection_is_one or merge_clean.exact_shared_cluster_count == 1)
                )
            ),
            "has_rescued_add_sense": has_rescued,
            "rescued_add_senses": rescued_senses,
            "synsets": synset_details,
        }
        records_by_bucket[bucket].append(entry)
        all_records.append(entry)

    selected: list[dict[str, Any]] = []
    picked_lemmas: set[str] = set()
    for bname in ("strict_monosemy", "coarse_mergeable", "polysemous"):
        quota = eff_quotas.get(bname, 0)
        for rec in records_by_bucket[bname][:quota]:
            selected.append(rec)
            picked_lemmas.add(rec["lemma"])

    # Deterministic backfill by frequency if any bucket had fewer entries than its quota.
    if len(selected) < target_total:
        for rec in all_records:
            if rec["lemma"] in picked_lemmas:
                continue
            selected.append(rec)
            picked_lemmas.add(rec["lemma"])
            if len(selected) >= target_total:
                break

    selected_counts = Counter(it["bucket"] for it in selected)
    return {
        "selection_policy": {
            "pool": "phase_a_corpus B1/B2 min Layer-0 (incl. func) lemmas (all PWN POS checked)",
            "ordering": "corpus_freq desc, lemma asc",
            "requested_quotas": eff_quotas,
            "actual_bucket_counts": dict(sorted(selected_counts.items())),
        },
        "pool_summary": {
            "total_b1b2_unique_lemmas": len(all_records),
            "total_b1b2_token_occurrences": sum(r["corpus_freq"] for r in all_records),
            "bucket_lemma_counts": {k: len(v) for k, v in records_by_bucket.items()},
            "bucket_token_counts": {k: sum(r["corpus_freq"] for r in v) for k, v in records_by_bucket.items()},
        },
        "unfiltered_top50_by_freq_diagnostic": [
            {
                "lemma": r["lemma"],
                "bucket": r["bucket"],
                "cefr_levels": r["cefr_levels"],
                "corpus_freq": r["corpus_freq"],
                "pwn_synset_count": r["pwn_synset_count"],
                "cow_covered_synset_count_as_released": r["cow_covered_synset_count_as_released"],
            }
            for r in all_records[:50]
        ],
        "items": selected,
    }
