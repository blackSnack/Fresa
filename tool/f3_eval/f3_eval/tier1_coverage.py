"""A2/B1/B2/C1 Tier-1 (strict monosemy + coarse-sense same-gloss) real corpus coverage evaluator."""

from __future__ import annotations

from collections import Counter
import re
from typing import Any, Sequence

from f3_eval.common import TOKEN_RE, normalize_for_tokens, tokenize_words
from f3_eval.lexicon_loader import CEFR_RANK, Layer0Table, LexiconData
from f3_eval.morphology import candidate_lemmas, classify_and_expand_token, merge_coarse_senses

_SENTENCE_BREAK_RE = re.compile(r"[.!?…]|\n|(?:^|\s)[-—–]\s*$")
_TIER1_METRIC_KEYS = (
    "strict_monosemy",
    "monosemy_plus_full_intersection",
    "monosemy_plus_exact_shared",
    "cow_covered_only_diag",
)

EVAL_LEVELS = ("A2", "B1", "B2", "C1")

# Exact upstream MacRoman-mojibake French cues documented in docs/qa/f3-phase-a1-compliance-and-corpus.md.
FRENCH_MOJIBAKE_CUE_IDS = frozenset(
    {
        "charade_1963:0005",
        "charade_1963:0110",
        "charade_1963:0336",
        "charade_1963:0337",
        "charade_1963:0339",
        "charade_1963:0341",
    }
)

# Non-dialogue attribution tail line observed in hubblecast_109 (disclosed in report notes).
NON_DIALOGUE_CREDIT_CUE_IDS = frozenset(
    {
        "hubblecast_109:0020",
    }
)

_BASIC_FUNCTION_WORDS = frozenset(
    {
        "a",
        "an",
        "the",
        "i",
        "me",
        "my",
        "mine",
        "myself",
        "you",
        "your",
        "yours",
        "yourself",
        "he",
        "him",
        "his",
        "himself",
        "she",
        "her",
        "hers",
        "herself",
        "it",
        "its",
        "itself",
        "we",
        "us",
        "our",
        "ours",
        "ourselves",
        "they",
        "them",
        "their",
        "theirs",
        "themselves",
        "be",
        "am",
        "is",
        "are",
        "was",
        "were",
        "been",
        "being",
        "do",
        "does",
        "did",
        "have",
        "has",
        "had",
        "will",
        "would",
        "can",
        "could",
        "shall",
        "should",
        "may",
        "might",
        "must",
        "not",
        "no",
        "yes",
        "to",
        "of",
        "in",
        "on",
        "at",
        "for",
        "with",
        "by",
        "from",
        "up",
        "about",
        "into",
        "over",
        "after",
        "and",
        "or",
        "but",
        "if",
        "as",
        "so",
        "that",
        "this",
        "these",
        "those",
        "who",
        "whom",
        "whose",
        "which",
        "what",
        "where",
        "when",
        "why",
        "how",
        "than",
        "then",
        "there",
        "here",
        "'s",
    }
)


def _ratio(num: int, den: int) -> dict[str, Any]:
    return {
        "count": num,
        "denominator": den,
        "rate": round(num / den, 6) if den > 0 else 0.0,
    }


def _resolve_lemma(token_low: str, layer0: Layer0Table, lex: LexiconData) -> tuple[str, bool, bool]:
    """Return (chosen_lemma, in_layer0, in_pwn)."""
    def _is_known_any(w: str) -> bool:
        return (w in layer0.by_lemma) or (w in lex.lemma_all_pos)

    cands = candidate_lemmas(token_low, _is_known_any)
    # Prefer a candidate present in Layer 0 first (matches CEFR-J/Octanove headword directly),
    # then a candidate present in PWN 3.0.
    for c in cands:
        if c in layer0.by_lemma:
            return c, True, c in lex.lemma_all_pos
    for c in cands:
        if c in lex.lemma_all_pos:
            return c, False, True
    return cands[0], False, False


def _evaluate_synsets_tier1(
    synset_ids: list[str],
    lex: LexiconData,
    *,
    exclude_rescued: bool,
) -> dict[str, Any]:
    if not synset_ids:
        return {
            "strict_monosemy": False,
            "monosemy_plus_full_intersection": False,
            "monosemy_plus_exact_shared": False,
            "cow_covered_only_diag": False,
            "merge_result": None,
        }
    gloss_map = {sid: lex.cow_lemmas(sid, exclude_rescued=exclude_rescued) for sid in synset_ids}
    res = merge_coarse_senses(synset_ids, gloss_map)
    strict_mono = res.is_strict_monosemy()
    plus_full = strict_mono or res.is_tier1_merged(require_full_intersection=True)
    plus_exact = strict_mono or res.is_tier1_merged(require_full_intersection=False)

    # Diagnostic only: what naive evaluation would report if ignoring uncovered PWN synsets.
    covered_only_gloss = {sid: g for sid, g in gloss_map.items() if g}
    if covered_only_gloss:
        diag_res = merge_coarse_senses(list(covered_only_gloss.keys()), covered_only_gloss)
        diag_hit = (
            diag_res.synset_count == 1
            or diag_res.full_intersection_is_one
            or diag_res.exact_shared_cluster_count == 1
        )
    else:
        diag_hit = False

    return {
        "strict_monosemy": strict_mono,
        "monosemy_plus_full_intersection": plus_full,
        "monosemy_plus_exact_shared": plus_exact,
        "cow_covered_only_diag": diag_hit,
        "merge_result": res,
    }


def _tokenize_with_sentence_starts(text: str) -> list[tuple[str, bool]]:
    """Return (token, is_sentence_initial) pairs so mid-cue sentence starts aren't flagged as proper nouns."""
    norm = normalize_for_tokens(text)
    out: list[tuple[str, bool]] = []
    prev_end = 0
    for idx, m in enumerate(TOKEN_RE.finditer(norm)):
        between = norm[prev_end : m.start()]
        is_sent_start = idx == 0 or bool(_SENTENCE_BREAK_RE.search(between))
        out.append((m.group(0), is_sent_start))
        prev_end = m.end()
    return out


def _inc_tier1_flags(bucket: dict[str, int], ev: dict[str, Any]) -> None:
    for k in _TIER1_METRIC_KEYS:
        if ev[k]:
            bucket[k] += 1


def collect_corpus_tokens(
    cues: Sequence[dict[str, Any]],
    layer0: Layer0Table,
    lex: LexiconData,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    excluded_french = 0
    excluded_credit = 0
    raw_tokens = 0
    filler_tokens = 0
    function_or_clitic_tokens = 0
    contraction_expanded_tokens = 0
    proper_noun_candidate_tokens = 0
    content_tokens: list[dict[str, Any]] = []

    # Track mid-sentence capitalization ratio per lowercase token (excluding Layer 0 words
    # and sentence-initial tokens inside multi-sentence cues).
    mid_cap_counts: Counter[str] = Counter()
    mid_total_counts: Counter[str] = Counter()
    for cue in cues:
        cid = cue.get("id", "")
        if cid in FRENCH_MOJIBAKE_CUE_IDS or cid in NON_DIALOGUE_CREDIT_CUE_IDS:
            continue
        for tok, is_sent_start in _tokenize_with_sentence_starts(cue.get("text", "")):
            if is_sent_start:
                continue
            low = tok.casefold()
            if low in layer0.by_lemma or low in _BASIC_FUNCTION_WORDS:
                continue
            mid_total_counts[low] += 1
            if tok[0].isupper():
                mid_cap_counts[low] += 1

    proper_noun_words = {
        w
        for w, tot in mid_total_counts.items()
        if (mid_cap_counts[w] / tot) >= 0.8
    }

    for cue in cues:
        cid = cue.get("id", "")
        if cid in FRENCH_MOJIBAKE_CUE_IDS:
            excluded_french += 1
            continue
        if cid in NON_DIALOGUE_CREDIT_CUE_IDS:
            excluded_credit += 1
            continue
        genre = cue.get("genre", "unknown")
        toks = tokenize_words(cue.get("text", ""))
        for tok in toks:
            raw_tokens += 1
            kind, parts = classify_and_expand_token(tok)
            if kind == "filler":
                filler_tokens += 1
                continue
            if kind == "contraction":
                contraction_expanded_tokens += 1
            for part in parts:
                if part in _BASIC_FUNCTION_WORDS or len(part) == 1:
                    function_or_clitic_tokens += 1
                    continue
                if part in proper_noun_words:
                    proper_noun_candidate_tokens += 1
                    continue
                # Check if Layer 0 lists it exclusively as a function class (e.g. prep/pron/det/interj).
                lemma, in_l0, in_pwn = _resolve_lemma(part, layer0, lex)
                l0_pos_map = layer0.levels_for_lemma(lemma)
                if l0_pos_map and set(l0_pos_map.keys()) == {"func"}:
                    function_or_clitic_tokens += 1
                    continue
                content_tokens.append(
                    {
                        "cue_id": cid,
                        "genre": genre,
                        "surface": tok,
                        "part": part,
                        "lemma": lemma,
                        "in_layer0": in_l0,
                        "in_pwn": in_pwn,
                    }
                )

    summary = {
        "total_input_cues": len(cues),
        "excluded_french_mojibake_cues": excluded_french,
        "excluded_french_mojibake_cue_ids": sorted(FRENCH_MOJIBAKE_CUE_IDS),
        "excluded_non_dialogue_credit_cues": excluded_credit,
        "excluded_non_dialogue_credit_cue_ids": sorted(NON_DIALOGUE_CREDIT_CUE_IDS),
        "english_raw_word_tokens": raw_tokens,
        "contraction_tokens_expanded": contraction_expanded_tokens,
        "filler_tokens_skipped": filler_tokens,
        "function_or_clitic_tokens_skipped": function_or_clitic_tokens,
        "proper_noun_candidate_tokens_skipped": proper_noun_candidate_tokens,
        "content_tokens_evaluated": len(content_tokens),
    }
    return content_tokens, summary


def _empty_bucket() -> dict[str, int]:
    return {
        "total": 0,
        "strict_monosemy": 0,
        "monosemy_plus_full_intersection": 0,
        "monosemy_plus_exact_shared": 0,
        "cow_covered_only_diag": 0,
    }


def _finalize_bucket(b: dict[str, int]) -> dict[str, Any]:
    den = b["total"]
    return {
        "total": den,
        "strict_monosemy": _ratio(b["strict_monosemy"], den),
        "monosemy_plus_full_intersection": _ratio(b["monosemy_plus_full_intersection"], den),
        "monosemy_plus_exact_shared": _ratio(b["monosemy_plus_exact_shared"], den),
        "cow_covered_only_diag_do_not_use_as_headline": _ratio(b["cow_covered_only_diag"], den),
    }


def measure_tier1_coverage(
    cues: Sequence[dict[str, Any]],
    layer0: Layer0Table,
    lex: LexiconData,
) -> dict[str, Any]:
    """Measure A2/B1/B2/C1 Tier-1 coverage on real subtitle tokens across strict & sensitivity views."""
    content_tokens, corpus_summary = collect_corpus_tokens(cues, layer0, lex)

    # Precompute Tier-1 evaluations per lemma (cross-POS) and per (lemma, pos) for speed & determinism.
    cross_pos_cache: dict[tuple[str, bool], dict[str, Any]] = {}
    per_pos_cache: dict[tuple[str, str, bool], dict[str, Any]] = {}
    oracle_cache: dict[tuple[str, tuple[str, ...], bool], dict[str, Any]] = {}

    def _eval_cross_pos(lemma: str, exclude_rescued: bool) -> dict[str, Any]:
        key = (lemma, exclude_rescued)
        if key not in cross_pos_cache:
            all_ss: list[str] = []
            for p in lex.positions_for(lemma):
                all_ss.extend(lex.synsets_for(lemma, p))
            cross_pos_cache[key] = _evaluate_synsets_tier1(all_ss, lex, exclude_rescued=exclude_rescued)
        return cross_pos_cache[key]

    def _eval_pos_subset(lemma: str, pos_list: tuple[str, ...], exclude_rescued: bool) -> dict[str, Any]:
        key = (lemma, pos_list, exclude_rescued)
        if key not in oracle_cache:
            ss: list[str] = []
            for p in pos_list:
                ss.extend(lex.synsets_for(lemma, p))
            oracle_cache[key] = _evaluate_synsets_tier1(ss, lex, exclude_rescued=exclude_rescued)
        return oracle_cache[key]

    def _eval_single_pos(lemma: str, pos: str, exclude_rescued: bool) -> dict[str, Any]:
        key = (lemma, pos, exclude_rescued)
        if key not in per_pos_cache:
            per_pos_cache[key] = _evaluate_synsets_tier1(
                lex.synsets_for(lemma, pos), lex, exclude_rescued=exclude_rescued
            )
        return per_pos_cache[key]

    levels_report: dict[str, Any] = {}
    for lvl in EVAL_LEVELS:
        lvl_rank = CEFR_RANK[lvl]
        known_any_pos = 0
        known_all_pos = 0
        unknown_l0_tokens = 0
        unknown_oov_tokens = 0
        unknown_all_pos_extra_tokens = 0
        genre_buckets: dict[str, dict[str, dict[str, int]]] = {}

        # Two modes: as_released (exclude_rescued=False) & quarantine_clean (exclude_rescued=True)
        # Under each mode:
        #   - cross_pos_safe (headline zero-POS-tagger safe over all unknown content tokens)
        #   - cross_pos_safe_layer0_only (only Layer 0 > level lemmas, excluding unmapped OOV)
        #   - unknown_layer0_pos_oracle (oracle POS upper bound over Layer 0 > level lemmas)
        #   - layer0_all_pos_strict_denominator (strictest Layer 0 unknown rule: not all POS <= level)
        mode_stats: dict[str, dict[str, dict[str, int]]] = {}
        for mode_name in ("as_released", "quarantine_clean"):
            mode_stats[mode_name] = {
                "cross_pos_safe": _empty_bucket(),
                "cross_pos_safe_layer0_only": _empty_bucket(),
                "unknown_layer0_pos_oracle": _empty_bucket(),
                "layer0_all_pos_strict_denominator": _empty_bucket(),
            }

        # Sample coarse-merge wins for transparency/human audit (top frequency merges at A2 quarantine_clean)
        coarse_merge_examples: Counter[tuple[str, tuple[str, ...]]] = Counter()
        merged_example_glosses: dict[str, dict[str, Any]] = {}

        for item in content_tokens:
            lemma = item["lemma"]
            genre = item["genre"]
            l0_all_pos_map = layer0.levels_for_lemma(lemma)
            l0_content_pos_map = {p: lv for p, lv in l0_all_pos_map.items() if p != "func"}

            if l0_all_pos_map:
                min_rank = min(CEFR_RANK[lv] for lv in l0_all_pos_map.values())
                max_rank = max(CEFR_RANK[lv] for lv in l0_all_pos_map.values())
                is_known_any = min_rank <= lvl_rank
                is_known_all = max_rank <= lvl_rank
                unknown_pos_tuple = tuple(sorted(p for p, lv in l0_content_pos_map.items() if CEFR_RANK[lv] > lvl_rank))
            else:
                is_known_any = False
                is_known_all = False
                unknown_pos_tuple = ()

            if is_known_any:
                known_any_pos += 1
            if is_known_all:
                known_all_pos += 1

            # Strictest Layer 0 denominator (any POS > level or OOV)
            if not is_known_all:
                if is_known_any:
                    unknown_all_pos_extra_tokens += 1
                for mode_name, excl in (("as_released", False), ("quarantine_clean", True)):
                    ev = _eval_cross_pos(lemma, excl)
                    b = mode_stats[mode_name]["layer0_all_pos_strict_denominator"]
                    b["total"] += 1
                    _inc_tier1_flags(b, ev)

            if is_known_any:
                continue

            # Unknown under Layer 0 any-POS <= level rule (#136 §2 skip rule)
            if l0_all_pos_map:
                unknown_l0_tokens += 1
            else:
                unknown_oov_tokens += 1

            gb = genre_buckets.setdefault(
                genre,
                {"as_released": _empty_bucket(), "quarantine_clean": _empty_bucket()},
            )

            for mode_name, excl in (("as_released", False), ("quarantine_clean", True)):
                ev_cp = _eval_cross_pos(lemma, excl)
                b_cp = mode_stats[mode_name]["cross_pos_safe"]
                b_cp["total"] += 1
                b_g = gb[mode_name]
                b_g["total"] += 1
                _inc_tier1_flags(b_cp, ev_cp)
                _inc_tier1_flags(b_g, ev_cp)

                if l0_all_pos_map:
                    b_l0 = mode_stats[mode_name]["cross_pos_safe_layer0_only"]
                    b_l0["total"] += 1
                    _inc_tier1_flags(b_l0, ev_cp)

                    if len(unknown_pos_tuple) == 1:
                        ev_or = _eval_single_pos(lemma, unknown_pos_tuple[0], excl)
                    elif len(unknown_pos_tuple) > 1:
                        ev_or = _eval_pos_subset(lemma, unknown_pos_tuple, excl)
                    else:
                        ev_or = ev_cp
                    b_or = mode_stats[mode_name]["unknown_layer0_pos_oracle"]
                    b_or["total"] += 1
                    _inc_tier1_flags(b_or, ev_or)

                if (
                    mode_name == "quarantine_clean"
                    and not ev_cp["strict_monosemy"]
                    and ev_cp["monosemy_plus_full_intersection"]
                    and ev_cp["merge_result"] is not None
                ):
                    mr = ev_cp["merge_result"]
                    coarse_merge_examples[(lemma, mr.shared_core_glosses)] += 1
                    if lemma not in merged_example_glosses:
                        merged_example_glosses[lemma] = {
                            "lemma": lemma,
                            "synset_count": mr.synset_count,
                            "shared_core_glosses": list(mr.shared_core_glosses),
                        }

        top_merges = [
            {**merged_example_glosses[lm], "token_count": cnt}
            for (lm, _glosses), cnt in coarse_merge_examples.most_common(12)
        ]

        levels_report[lvl] = {
            "known_any_pos_tokens": known_any_pos,
            "known_all_pos_tokens": known_all_pos,
            "unknown_content_tokens": unknown_l0_tokens + unknown_oov_tokens,
            "unknown_layer0_tracked_tokens": unknown_l0_tokens,
            "unknown_oov_tokens": unknown_oov_tokens,
            "unknown_all_pos_extra_mixed_pos_tokens": unknown_all_pos_extra_tokens,
            "as_released": {k: _finalize_bucket(v) for k, v in mode_stats["as_released"].items()},
            "quarantine_clean": {k: _finalize_bucket(v) for k, v in mode_stats["quarantine_clean"].items()},
            "by_genre_cross_pos_safe": {
                g: {m: _finalize_bucket(vals) for m, vals in mdict.items()}
                for g, mdict in sorted(genre_buckets.items())
            },
            "sample_coarse_merge_hits_quarantine_clean": top_merges,
        }

    return {
        "corpus_summary": corpus_summary,
        "levels": levels_report,
    }
