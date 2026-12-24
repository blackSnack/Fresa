"""Phase B-1 source-isolated golden set builder, 3-way disjointness verifier, and SHA-256 seal (#162)."""

from __future__ import annotations

import argparse
import json
import re
import subprocess
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any, Sequence

from f3_eval.coarse_sense import build_coarse_senses, load_coarse_sense_rules
from f3_eval.common import (
    CONFIG_DIR,
    CORPUS_DIR,
    DEFAULT_RAW_CORPUS_DIR,
    DEFAULT_UPSTREAM_DIR,
    TOKEN_RE,
    load_json,
    normalize_match_text,
    read_jsonl,
    sha256_bytes,
    sha256_file,
    sha256_str,
    tokenize_words,
    word_ngrams,
    write_jsonl,
)
from f3_eval.corpus_builder import parse_srt_cues
from f3_eval.disjointness import _compute_exclusions_from_loader
from f3_eval.lexicon_loader import Layer0Table, LexiconData, load_layer0_table, load_pwn_and_cow
from f3_eval.morphology import _IRREGULAR_LEMMAS, candidate_lemmas, classify_and_expand_token
from f3_eval.tier1_coverage import _BASIC_FUNCTION_WORDS

REQUIRED_GOLDEN_CATEGORIES = (
    "regular",
    "inflected",
    "polysemous",
    "homograph",
    "must_reject_filler",
    "must_reject_proper_noun",
    "must_reject_abbreviation",
)

GOLDEN_QUOTAS: dict[str, int] = {
    "regular": 60,
    "inflected": 55,
    "polysemous": 75,
    "homograph": 65,
    "must_reject_filler": 35,
    "must_reject_proper_noun": 40,
    "must_reject_abbreviation": 30,
}

# Verified non-word/interjection fillers for explicit must-reject negative sampling.
_HESITATION_FILLERS = frozenset({"hmm", "hm", "uh", "um", "umm", "er", "mm", "mmm", "huh", "eh"})
_EXPLICIT_FILLERS = _HESITATION_FILLERS | frozenset(
    {"ah", "aha", "oh", "yeah", "yep", "yup", "nah", "nope", "oops", "whoa", "wow"}
)

# Strictly uppercase acronyms/initialisms (never collide with lowercase verbs/pronouns like 'am' or 'us').
_UPPER_ACRONYMS = frozenset(
    {
        "TV", "FBI", "CIA", "NASA", "USA", "US", "UK", "UN", "EU", "DC",
        "CEO", "CFO", "IBM", "NIST", "PQC", "RSA", "AES", "MIT", "NATO",
        "BBC", "CNN", "CBS", "NBC", "ABC", "NY", "LA", "ID", "OK", "AM", "PM",
    }
)
# Dotted titles/abbreviations (must appear with a trailing period in cue_text).
_DOTTED_ABBREVS = frozenset(
    {"mr", "mrs", "ms", "dr", "st", "jr", "sr", "gen", "sen", "rep", "gov", "col", "sgt", "prof", "ph"}
)

_SENT_START_RE = re.compile(r"[.!?…]|\n|(?:^|\s)[-—–]\s*$")
_ALLOWED_LICENSES = frozenset({"Public domain", "CC0", "CC BY 3.0", "CC BY 4.0"})


def _render_pool_notice(title: str, cfg: dict[str, Any], per_source: dict[str, dict[str, int]]) -> str:
    lines = [
        f"# {title}",
        "",
        "Evaluation-only corpus stored strictly outside `apps/` and `packages/`.",
        "NEVER bundled into the Echo Speak base app package or shipping Chinese gloss DB.",
        "",
        "Allowed licenses: " + ", ".join(cfg["allowed_licenses"]) + ".",
        "",
        "| Source ID | Genre | License | Tokens | Cues | Attribution | URL |",
        "| :--- | :--- | :--- | ---: | ---: | :--- | :--- |",
    ]
    for src in cfg["sources"]:
        st = per_source.get(src["id"], {"tokens": 0, "cues": 0})
        attr = str(src["attribution"]).replace("|", "\\|")
        lines.append(
            f"| `{src['id']}` | `{src['genre']}` | {src['license']} | {st['tokens']} | {st['cues']} | {attr} | {src['source_url']} |"
        )
    return "\n".join(lines) + "\n"


def _build_reference_sets(rows: Sequence[dict[str, Any]], *, text_key: str = "text") -> dict[str, set[str]]:
    exact_cue: set[str] = set()
    norm_cue: set[str] = set()
    ng5: set[str] = set()
    ng8: set[str] = set()
    src_ids: set[str] = set()
    src_urls: set[str] = set()
    by_src: dict[str, list[str]] = defaultdict(list)

    for r in rows:
        sid = str(r.get("source_id") or "")
        if sid:
            src_ids.add(sid)
        surl = str(r.get("source_url") or "")
        if surl:
            src_urls.add(surl)
        val = str(r.get(text_key) or r.get("cue_text") or r.get("text") or "").strip()
        if not val:
            continue
        by_src[sid].append(val)
        exact_cue.add(sha256_str(val))
        norm = normalize_match_text(val)
        if norm:
            norm_cue.add(sha256_str(norm))
            for g in word_ngrams(norm, 5):
                ng5.add(sha256_str(g))
            for g in word_ngrams(norm, 8):
                ng8.add(sha256_str(g))

    for texts in by_src.values():
        stream = normalize_match_text(" ".join(texts))
        for g in word_ngrams(stream, 8):
            ng8.add(sha256_str(g))

    return {
        "source_ids": src_ids,
        "source_urls": src_urls,
        "exact_cue_sha256": exact_cue,
        "normalized_cue_sha256": norm_cue,
        "normalized_ngram5_sha256": ng5,
        "normalized_ngram8_sha256": ng8,
    }


def _check_rows_against_reference(
    golden_rows: Sequence[dict[str, Any]],
    ref: dict[str, set[str]],
    *,
    check_source_identity: bool,
) -> dict[str, Any]:
    counts = {
        "source_text_sha256": 0,
        "exact_cue_sha256": 0,
        "normalized_cue_sha256": 0,
        "normalized_ngram8_sha256": 0,
        "normalized_ngram5_sha256_diagnostic": 0,
    }
    examples: list[dict[str, str]] = []
    ng5_examples: list[dict[str, str]] = []
    golden_src_ids: set[str] = set()
    golden_src_urls: set[str] = set()
    by_src: dict[str, list[str]] = defaultdict(list)

    for row in golden_rows:
        sid = str(row.get("source_id") or "")
        surl = str(row.get("source_url") or "")
        if sid:
            golden_src_ids.add(sid)
        if surl:
            golden_src_urls.add(surl)
        val = str(row.get("cue_text") or row.get("text") or "").strip()
        if not val:
            continue
        by_src[sid].append(val)

        eh = sha256_str(val)
        if eh in ref["exact_cue_sha256"]:
            counts["exact_cue_sha256"] += 1
            if len(examples) < 10:
                examples.append({"kind": "exact_cue_sha256", "id": str(row.get("id", "")), "sha256": eh})
        norm = normalize_match_text(val)
        if norm:
            nh = sha256_str(norm)
            if nh in ref["normalized_cue_sha256"]:
                counts["normalized_cue_sha256"] += 1
                if len(examples) < 10:
                    examples.append({"kind": "normalized_cue_sha256", "id": str(row.get("id", "")), "sha256": nh})
            for g in word_ngrams(norm, 8):
                gh = sha256_str(g)
                if gh in ref["normalized_ngram8_sha256"]:
                    counts["normalized_ngram8_sha256"] += 1
                    if len(examples) < 10:
                        examples.append({"kind": "normalized_ngram8_sha256", "id": str(row.get("id", "")), "sha256": gh})
            for g in word_ngrams(norm, 5):
                gh = sha256_str(g)
                if gh in ref["normalized_ngram5_sha256"]:
                    counts["normalized_ngram5_sha256_diagnostic"] += 1
                    if len(ng5_examples) < 10:
                        ng5_examples.append({"id": str(row.get("id", "")), "ngram5": g})

    # Stream 8-gram and source-text check
    for sid, texts in by_src.items():
        stream = normalize_match_text(" ".join(texts))
        for g in word_ngrams(stream, 8):
            gh = sha256_str(g)
            if gh in ref["normalized_ngram8_sha256"]:
                counts["normalized_ngram8_sha256"] += 1
                if len(examples) < 10:
                    examples.append({"kind": "normalized_ngram8_stream", "source_id": sid, "sha256": gh})
        if "source_text_sha256" in ref:
            joined = "\n".join(texts)
            for cand in (joined, normalize_match_text(joined)):
                sh = sha256_str(cand)
                if sh in ref["source_text_sha256"]:
                    counts["source_text_sha256"] += 1
                    if len(examples) < 10:
                        examples.append({"kind": "source_text_sha256", "source_id": sid, "sha256": sh})

    sid_ov = sorted(golden_src_ids & ref.get("source_ids", set())) if check_source_identity else []
    surl_ov = sorted(golden_src_urls & ref.get("source_urls", set())) if check_source_identity else []
    hard_total = (
        len(sid_ov)
        + len(surl_ov)
        + counts["source_text_sha256"]
        + counts["exact_cue_sha256"]
        + counts["normalized_cue_sha256"]
        + counts["normalized_ngram8_sha256"]
    )
    return {
        "passed": hard_total == 0,
        "hard_overlap_total": hard_total,
        "source_id_overlap": len(sid_ov),
        "source_id_overlap_list": sid_ov,
        "source_url_overlap": len(surl_ov),
        "source_url_overlap_list": surl_ov,
        "overlap_counts": counts,
        "hard_examples": examples,
        "ngram5_diagnostic_examples": ng5_examples,
    }


def verify_golden_set_and_seal(
    golden_path: Path,
    *,
    seal_path: Path,
    blind_gold_exclusions_path: Path = CONFIG_DIR / "stage295_blind_gold_exclusions.json",
    phase_a_corpus_path: Path = CORPUS_DIR / "phase_a_corpus.jsonl",
    tuning_corpus_path: Path = CORPUS_DIR / "phase_b_tuning_corpus.jsonl",
    blind_gold_git_ref: str | None = None,
    min_occurrences: int = 300,
) -> dict[str, Any]:
    """Verify SHA-256 seal, internal integrity, licenses, and 3-way zero overlap."""
    golden_rows = read_jsonl(golden_path)
    seal = load_json(seal_path)
    actual_sha = sha256_file(golden_path)
    seal_hash_matches = actual_sha == seal.get("golden_set_sha256") and len(golden_rows) == seal.get("occurrence_count")

    # 1. Internal integrity
    cat_counts: Counter[str] = Counter()
    genre_counts: Counter[str] = Counter()
    span_mismatches = 0
    bad_licenses: list[str] = []
    seen_ids: set[str] = set()
    dup_ids = 0
    high_risk_count = 0

    for r in golden_rows:
        rid = str(r.get("id", ""))
        if rid in seen_ids:
            dup_ids += 1
        seen_ids.add(rid)
        cat = str(r.get("category", ""))
        cat_counts[cat] += 1
        genre_counts[str(r.get("genre", ""))] += 1
        if r.get("high_risk_for_human_review"):
            high_risk_count += 1
        lic = str(r.get("license", ""))
        if lic not in _ALLOWED_LICENSES:
            bad_licenses.append(f"{rid}:{lic}")
        cue = str(r.get("cue_text", ""))
        s = int(r.get("token_char_start", -1))
        e = int(r.get("token_char_end", -1))
        surf = str(r.get("target_surface", ""))
        if s < 0 or e > len(cue) or cue[s:e] != surf:
            span_mismatches += 1

    missing_cats = [c for c in REQUIRED_GOLDEN_CATEGORIES if cat_counts.get(c, 0) == 0]
    integrity_ok = (
        len(golden_rows) >= min_occurrences
        and not missing_cats
        and span_mismatches == 0
        and dup_ids == 0
        and len(bad_licenses) == 0
    )

    # 2. vs F2-06 stage295_blind_gold (all 3 splits)
    excl_doc = load_json(blind_gold_exclusions_path)
    bg_ref = {
        "source_ids": set(),
        "source_urls": set(),
        "source_text_sha256": set(excl_doc["source_text_sha256"]),
        "exact_cue_sha256": set(excl_doc["exact_cue_sha256"]),
        "normalized_cue_sha256": set(excl_doc["normalized_cue_sha256"]),
        "normalized_ngram5_sha256": set(excl_doc["normalized_ngram5_sha256"]),
        "normalized_ngram8_sha256": set(excl_doc["normalized_ngram8_sha256"]),
    }
    vs_blind_gold = _check_rows_against_reference(golden_rows, bg_ref, check_source_identity=False)

    live_crosscheck = None
    if blind_gold_git_ref is not None:
        live = _compute_exclusions_from_loader(
            lambda rel: subprocess.check_output(
                ["git", "show", f"{blind_gold_git_ref}:{rel}"], text=True, encoding="utf-8"
            )
        )
        mismatches = [k for k in live if live[k] != bg_ref[k]]
        live_crosscheck = {
            "mode": "git_ref",
            "ref": blind_gold_git_ref,
            "matches_exclusion_manifest": len(mismatches) == 0,
            "mismatched_keys": mismatches,
        }
        if mismatches:
            vs_blind_gold["passed"] = False

    # 3. vs Phase A corpus (all 25 sources)
    pa_ref = _build_reference_sets(read_jsonl(phase_a_corpus_path))
    vs_phase_a = _check_rows_against_reference(golden_rows, pa_ref, check_source_identity=True)

    # 4. vs Phase B tuning corpus (all 7 sources)
    tu_ref = _build_reference_sets(read_jsonl(tuning_corpus_path))
    vs_tuning = _check_rows_against_reference(golden_rows, tu_ref, check_source_identity=True)

    overall_passed = bool(
        seal_hash_matches
        and integrity_ok
        and vs_blind_gold["passed"]
        and vs_phase_a["passed"]
        and vs_tuning["passed"]
    )
    return {
        "passed": overall_passed,
        "seal_hash_matches": seal_hash_matches,
        "golden_set_sha256": actual_sha,
        "expected_sha256": seal.get("golden_set_sha256"),
        "occurrence_count": len(golden_rows),
        "integrity": {
            "passed": integrity_ok,
            "min_occurrences": min_occurrences,
            "category_counts": dict(sorted(cat_counts.items())),
            "missing_categories": missing_cats,
            "genre_counts": dict(sorted(genre_counts.items())),
            "span_mismatch_count": span_mismatches,
            "duplicate_id_count": dup_ids,
            "disallowed_licenses": bad_licenses,
            "high_risk_for_human_review_count": high_risk_count,
        },
        "vs_stage295_blind_gold": vs_blind_gold,
        "stage295_live_crosscheck": live_crosscheck,
        "vs_phase_a": vs_phase_a,
        "vs_tuning": vs_tuning,
    }


def _tokenize_with_spans(cue_text: str) -> list[dict[str, Any]]:
    """Return word tokens with exact character spans in original cue_text plus sentence-initial flag."""
    out: list[dict[str, Any]] = []
    prev_end = 0
    occ_counter: Counter[str] = Counter()
    for idx, m in enumerate(TOKEN_RE.finditer(cue_text)):
        surf = m.group(0)
        between = cue_text[prev_end : m.start()]
        is_sent_start = idx == 0 or bool(_SENT_START_RE.search(between))
        low = surf.casefold()
        out.append(
            {
                "surface": surf,
                "low": low,
                "char_start": m.start(),
                "char_end": m.end(),
                "occ_index": occ_counter[low],
                "is_sent_start": is_sent_start,
            }
        )
        occ_counter[low] += 1
        prev_end = m.end()
    return out


def _is_inflected(surface_low: str, lemma: str) -> bool:
    return (surface_low != lemma or surface_low in _IRREGULAR_LEMMAS) and not ("'" in surface_low)


def _has_inflected_ending_to_known(surface_low: str, is_known: Any) -> bool:
    if surface_low in _IRREGULAR_LEMMAS:
        return True
    if len(surface_low) > 4 and surface_low.endswith("ed") and (is_known(surface_low[:-2]) or is_known(surface_low[:-1])):
        return True
    if len(surface_low) > 5 and surface_low.endswith("ing") and (is_known(surface_low[:-3]) or is_known(surface_low[:-3] + "e")):
        return True
    if len(surface_low) > 4 and surface_low.endswith("er") and is_known(surface_low[:-2]) and surface_low not in ("number", "commander", "order", "matter", "center", "member", "better", "mother", "father", "sister", "water", "paper", "power", "letter", "river", "winter", "summer"):
        return True
    if len(surface_low) > 4 and surface_low.endswith("s") and not surface_low.endswith(("ss", "us", "is")) and is_known(surface_low[:-1]):
        return True
    return False


def _pick_inflected_base_lemma(low: str, layer0: Layer0Table, lex: LexiconData, is_known: Any) -> str | None:
    """Prefer a genuine base stem present in Layer 0 (then PWN) over a rare standalone inflected entry."""
    alts = [c for c in candidate_lemmas(low, is_known) if c != low and c in lex.lemma_all_pos]
    for c in alts:
        if c in layer0.by_lemma:
            return c
    # Avoid bogus truncations like firing->fir or making->mak when a clean base exists.
    for c in alts:
        if low.endswith("ing") and (low[:-3] + "e") == c:
            return c
        if low.endswith("ied") and (low[:-3] + "y") == c:
            return c
        if low.endswith("ed") and (low[:-1] == c or low[:-2] == c):
            return c
    return alts[0] if alts else None


def _is_clean_english_cue(text: str) -> bool:
    if len(text) < 18 or len(text) > 150:
        return False
    toks = tokenize_words(text)
    if len(toks) < 5 or len(toks) > 28:
        return False
    # Reject lines with excessive uppercase (shouting/credits) or broken non-ASCII mojibake.
    if text.isupper():
        return False
    if any(ord(ch) > 127 and ch not in "—–…’‘“”" for ch in text):
        return False
    return True


def _build_pool_corpus(
    sources_path: Path,
    raw_dir: Path,
    out_jsonl: Path,
    out_notice: Path,
    notice_title: str,
) -> tuple[list[dict[str, Any]], dict[str, dict[str, int]]]:
    cfg = load_json(sources_path)
    records: list[dict[str, Any]] = []
    per_source: dict[str, dict[str, int]] = {}

    for src in cfg["sources"]:
        sid = src["id"]
        if src["license"] not in _ALLOWED_LICENSES:
            raise ValueError(f"Disallowed license for {sid}: {src['license']}")
        raw_path = raw_dir / f"{sid}.srt"
        raw_bytes = raw_path.read_bytes()
        actual_sha = sha256_bytes(raw_bytes)
        if actual_sha != src["raw_sha256"]:
            raise ValueError(f"SHA-256 mismatch for {sid}: {actual_sha} != {src['raw_sha256']}")
        raw_text = raw_bytes.decode("utf-8", errors="replace")
        cues = parse_srt_cues(raw_text)
        toks = 0
        for cue in cues:
            toks += cue["token_count"]
            records.append(
                {
                    "id": f"{sid}:{cue['cue_index']:04d}",
                    "source_id": sid,
                    "source_url": src["source_url"],
                    "genre": src["genre"],
                    "license": src["license"],
                    "cue_index": cue["cue_index"],
                    "start_ms": cue["start_ms"],
                    "end_ms": cue["end_ms"],
                    "text": cue["text"],
                    "token_count": cue["token_count"],
                }
            )
        per_source[sid] = {"tokens": toks, "cues": len(cues)}

    write_jsonl(out_jsonl, records)
    out_notice.write_text(_render_pool_notice(notice_title, cfg, per_source), encoding="utf-8", newline="\n")
    return records, per_source


def _build_golden_occurrences(
    golden_cues: Sequence[dict[str, Any]],
    layer0: Layer0Table,
    lex: LexiconData,
    rules: dict[str, Any],
    *,
    forbidden_ng8: set[str],
    forbidden_norm_cues: set[str],
    quotas: dict[str, int] = GOLDEN_QUOTAS,
) -> list[dict[str, Any]]:
    homograph_set = set(rules.get("homograph_high_risk_lemmas", ()))
    is_known = lambda w: (w in layer0.by_lemma) or (w in lex.lemma_all_pos)

    # Identify proper-noun candidates in the golden pool (mid-sentence capitalized >=85%, tot>=2, not in Layer 0).
    mid_cap: Counter[str] = Counter()
    mid_tot: Counter[str] = Counter()
    for cue in golden_cues:
        for tok in _tokenize_with_spans(cue["text"]):
            if tok["is_sent_start"] or "'" in tok["surface"]:
                continue
            low = tok["low"]
            if low in layer0.by_lemma or low in _EXPLICIT_FILLERS or low in _DOTTED_ABBREVS or tok["surface"] in _UPPER_ACRONYMS:
                continue
            mid_tot[low] += 1
            if tok["surface"][0].isupper():
                mid_cap[low] += 1
    proper_nouns = {w for w, tot in mid_tot.items() if tot >= 2 and (mid_cap[w] / tot) >= 0.85}

    # Build previous-cue map per source.
    prev_cue_by_id: dict[str, str] = {}
    last_by_src: dict[str, str] = {}
    for cue in golden_cues:
        sid = cue["source_id"]
        prev_cue_by_id[cue["id"]] = last_by_src.get(sid, "")
        last_by_src[sid] = cue["text"]

    # Gather eligible candidate occurrences by category (deterministic order, avoiding banned n-grams).
    cands_by_cat: dict[str, list[dict[str, Any]]] = {c: [] for c in REQUIRED_GOLDEN_CATEGORIES}
    # Cache CoarseSense IDs per lemma (unpruned across all PWN POS).
    cs_cache: dict[str, tuple[list[str], list[str]]] = {}

    def _unpruned_candidates(lemma: str) -> tuple[list[str], list[str]]:
        if lemma not in cs_cache:
            ss_ids: list[str] = []
            cs_ids: list[str] = []
            for p in lex.positions_for(lemma):
                ss_ids.extend(lex.synsets_for(lemma, p))
                cs_ids.extend(cs.coarse_sense_id for cs in build_coarse_senses(lemma, p, lex, rules))
            cs_cache[lemma] = (sorted(dict.fromkeys(ss_ids)), sorted(dict.fromkeys(cs_ids)))
        return cs_cache[lemma]

    for cue in golden_cues:
        text = cue["text"]
        if not _is_clean_english_cue(text):
            continue
        norm = normalize_match_text(text)
        if not norm or sha256_str(norm) in forbidden_norm_cues:
            continue
        if any(sha256_str(g) in forbidden_ng8 for g in word_ngrams(norm, 8)):
            continue

        for tok in _tokenize_with_spans(text):
            surf = tok["surface"]
            low = tok["low"]
            if len(low) < 2:
                continue

            cat: str | None = None
            action = "show_gloss"
            reject_reason: str | None = None
            chosen_lemma = low

            # Explicit must-reject negatives first.
            next_ch = text[tok["char_end"] : tok["char_end"] + 1]
            if low in _EXPLICIT_FILLERS and "'" not in surf:
                cat = "must_reject_filler"
                action = "must_reject"
                reject_reason = "filler_or_interjection"
            elif (surf in _UPPER_ACRONYMS and surf.isupper()) or (low in _DOTTED_ABBREVS and next_ch == "." and surf[0].isupper()):
                cat = "must_reject_abbreviation"
                action = "must_reject"
                reject_reason = "abbreviation_or_acronym"
            elif not tok["is_sent_start"] and "'" not in surf and surf[0].isupper() and low in proper_nouns and len(low) >= 4:
                cat = "must_reject_proper_noun"
                action = "must_reject"
                reject_reason = "proper_noun"
            else:
                kind, parts = classify_and_expand_token(surf)
                if kind != "word" or len(parts) != 1:
                    continue
                # Exclude ALL-CAPS speaker labels/acronyms, speaker prefixes ("POTTER:"),
                # and capitalized tokens missing from Layer 0 (e.g. Python, Earl, Bruce, Butch, Mara).
                if len(surf) >= 2 and surf.isupper():
                    continue
                if next_ch == ":" and surf[0].isupper():
                    continue
                if low in proper_nouns:
                    continue
                if surf[0].isupper() and low not in layer0.by_lemma:
                    continue
                if surf[0].isupper() and not tok["is_sent_start"]:
                    continue
                if low in _BASIC_FUNCTION_WORDS:
                    continue
                lemmas = candidate_lemmas(low, is_known)
                chosen_lemma = lemmas[0]
                if chosen_lemma not in lex.lemma_all_pos:
                    continue
                # Skip pure function lemmas from positive content targets.
                l0_map = layer0.levels_for_lemma(chosen_lemma)
                if l0_map and set(l0_map.keys()) == {"func"}:
                    continue
                is_infl = _is_inflected(low, chosen_lemma) or _has_inflected_ending_to_known(low, is_known)
                base_stem = _pick_inflected_base_lemma(low, layer0, lex, is_known) if is_infl else None
                if is_infl and base_stem is not None:
                    # Only label as inflected when we resolve a clean base stem; exclude ambiguous -er nouns if already standalone in Layer 0.
                    if low.endswith("er") and low in layer0.by_lemma:
                        is_infl = False
                    else:
                        chosen_lemma = base_stem
                ss_ids, _cs_ids = _unpruned_candidates(chosen_lemma)
                if not ss_ids:
                    continue
                if chosen_lemma in homograph_set and not is_infl:
                    cat = "homograph"
                elif is_infl and base_stem is not None and len(low) >= 4:
                    cat = "inflected"
                elif len(ss_ids) >= 4 and len(chosen_lemma) >= 4:
                    cat = "polysemous"
                elif 1 <= len(ss_ids) <= 3 and len(chosen_lemma) >= 4:
                    cat = "regular"

            if cat is None:
                continue

            cands_by_cat[cat].append(
                {
                    "source_id": cue["source_id"],
                    "source_url": cue["source_url"],
                    "genre": cue["genre"],
                    "license": cue["license"],
                    "cue_id": cue["id"],
                    "cue_index": cue["cue_index"],
                    "start_ms": cue["start_ms"],
                    "end_ms": cue["end_ms"],
                    "cue_text": text,
                    "prev_cue_text": prev_cue_by_id.get(cue["id"], ""),
                    "target_surface": surf,
                    "token_char_start": tok["char_start"],
                    "token_char_end": tok["char_end"],
                    "occurrence_index_in_cue": tok["occ_index"],
                    "lemma_hint": chosen_lemma if action == "show_gloss" else low,
                    "category": cat,
                    "expected_action": action,
                    "must_reject_reason": reject_reason,
                }
            )

    # Select balanced, diverse occurrences across genres, sources, and target lemmas (at most 1 per cue; <=2 per lemma/cat).
    selected: list[dict[str, Any]] = []
    used_cues: set[str] = set()
    used_source_lemma: Counter[tuple[str, str]] = Counter()
    used_lemma_per_cat: Counter[tuple[str, str]] = Counter()
    seq = 0

    for cat in REQUIRED_GOLDEN_CATEGORIES:
        target = quotas[cat]
        # Group by genre for round-robin diversity across drama_dialogue / podcast_interview / science_talk.
        by_genre: dict[str, list[dict[str, Any]]] = defaultdict(list)
        for item in cands_by_cat[cat]:
            by_genre[item["genre"]].append(item)
        genre_keys = sorted(by_genre.keys())
        # Prefer varied sources and unseen lemmas inside each genre.
        genre_iters: dict[str, list[dict[str, Any]]] = {}
        for g in genre_keys:
            items = by_genre[g]
            # Prioritize hesitation fillers (hmm/uh/um/er/huh) over yeah/oh/wow for realistic negative testing.
            items.sort(
                key=lambda r: (
                    0 if (cat == "must_reject_filler" and r["lemma_hint"] in _HESITATION_FILLERS) else 1,
                    sha256_str(f"gold-v1|{cat}|{r['cue_id']}|{r['token_char_start']}"),
                )
            )
            genre_iters[g] = items

        # Two passes: strict diversity (max 1 per lemma/cat), then relax to max 3 per lemma/cat for fillers/abbrevs.
        for max_per_lemma in (1, 3, 8):
            if sum(1 for s in selected if s["category"] == cat) >= target:
                break
            idx_by_genre = {g: 0 for g in genre_keys}
            made_progress = True
            while made_progress and sum(1 for s in selected if s["category"] == cat) < target:
                made_progress = False
                for g in genre_keys:
                    if sum(1 for s in selected if s["category"] == cat) >= target:
                        break
                    pool = genre_iters[g]
                    while idx_by_genre[g] < len(pool):
                        cand = pool[idx_by_genre[g]]
                        idx_by_genre[g] += 1
                        if cand["cue_id"] in used_cues:
                            continue
                        lm = cand["lemma_hint"]
                        if used_lemma_per_cat[(cat, lm)] >= max_per_lemma:
                            continue
                        if used_source_lemma[(cand["source_id"], lm)] >= max_per_lemma:
                            continue
                        used_cues.add(cand["cue_id"])
                        used_lemma_per_cat[(cat, lm)] += 1
                        used_source_lemma[(cand["source_id"], lm)] += 1
                        seq += 1
                        ss_ids, cs_ids = _unpruned_candidates(lm) if cand["expected_action"] == "show_gloss" else ([], [])
                        selected.append(
                            {
                                "id": f"f3-gold:{seq:04d}",
                                "source_id": cand["source_id"],
                                "source_url": cand["source_url"],
                                "genre": cand["genre"],
                                "license": cand["license"],
                                "cue_index": cand["cue_index"],
                                "start_ms": cand["start_ms"],
                                "end_ms": cand["end_ms"],
                                "cue_text": cand["cue_text"],
                                "prev_cue_text": cand["prev_cue_text"],
                                "target_surface": cand["target_surface"],
                                "token_char_start": cand["token_char_start"],
                                "token_char_end": cand["token_char_end"],
                                "occurrence_index_in_cue": cand["occurrence_index_in_cue"],
                                "lemma_hint": lm,
                                "category": cat,
                                "expected_action": cand["expected_action"],
                                "must_reject_reason": cand["must_reject_reason"],
                                "candidate_synset_ids": ss_ids,
                                "candidate_coarse_sense_ids": cs_ids,
                                "high_risk_for_human_review": (
                                    cat in ("polysemous", "homograph") or cand["expected_action"] == "must_reject"
                                ),
                                "gold_label_status": "PENDING_F3_04_HUMAN_REVIEW",
                                "objective_level": None,
                            }
                        )
                        made_progress = True
                        break

    # Deterministic final ordering by source_id, cue_index, char_start; re-index IDs cleanly.
    selected.sort(key=lambda r: (r["source_id"], r["cue_index"], r["token_char_start"]))
    for i, row in enumerate(selected, 1):
        row["id"] = f"f3-gold:{i:04d}"
    return selected


def build_phase_b1_corpora_and_seal(
    *,
    upstream_dir: Path = DEFAULT_UPSTREAM_DIR,
    raw_dir: Path = DEFAULT_RAW_CORPUS_DIR,
    tuning_sources_path: Path = CONFIG_DIR / "phase_b_tuning_sources.json",
    golden_sources_path: Path = CONFIG_DIR / "phase_b_golden_sources.json",
    tuning_out_jsonl: Path = CORPUS_DIR / "phase_b_tuning_corpus.jsonl",
    tuning_out_notice: Path = CORPUS_DIR / "PHASE_B_TUNING_NOTICE.md",
    golden_out_jsonl: Path = CORPUS_DIR / "phase_b_golden_set.jsonl",
    golden_out_notice: Path = CORPUS_DIR / "PHASE_B_GOLDEN_NOTICE.md",
    seal_out_path: Path = CONFIG_DIR / "phase_b_golden_seal.json",
    phase_a_corpus_path: Path = CORPUS_DIR / "phase_a_corpus.jsonl",
    exclusions_path: Path = CONFIG_DIR / "stage295_blind_gold_exclusions.json",
    blind_gold_git_ref: str | None = None,
) -> dict[str, Any]:
    tuning_rows, tuning_per_src = _build_pool_corpus(
        tuning_sources_path,
        raw_dir / "phase_b_tuning",
        tuning_out_jsonl,
        tuning_out_notice,
        "F3 Phase B-1 Source-Isolated Tuning Corpus — Attribution & License Notice",
    )
    golden_raw_cues, golden_per_src = _build_pool_corpus(
        golden_sources_path,
        raw_dir / "phase_b_golden",
        raw_dir / "phase_b_golden" / "_all_cues_scratch.jsonl",
        golden_out_notice,
        "F3 Phase B-1 Sealed Golden Set (>=300 Occurrences) — Attribution & License Notice",
    )

    excl_doc = load_json(exclusions_path)
    pa_ref = _build_reference_sets(read_jsonl(phase_a_corpus_path))
    tu_ref = _build_reference_sets(tuning_rows)
    forbidden_ng8 = (
        set(excl_doc["normalized_ngram8_sha256"])
        | pa_ref["normalized_ngram8_sha256"]
        | tu_ref["normalized_ngram8_sha256"]
    )
    forbidden_norm = (
        set(excl_doc["normalized_cue_sha256"])
        | pa_ref["normalized_cue_sha256"]
        | tu_ref["normalized_cue_sha256"]
    )

    layer0 = load_layer0_table(upstream_dir)
    lex = load_pwn_and_cow(upstream_dir)
    rules = load_coarse_sense_rules()
    golden_rows = _build_golden_occurrences(
        golden_raw_cues,
        layer0,
        lex,
        rules,
        forbidden_ng8=forbidden_ng8,
        forbidden_norm_cues=forbidden_norm,
    )
    write_jsonl(golden_out_jsonl, golden_rows)

    # Record per-source selected occurrence counts in notice as well.
    occ_per_src: dict[str, dict[str, int]] = {}
    for r in golden_rows:
        st = occ_per_src.setdefault(r["source_id"], {"tokens": 0, "cues": 0})
        st["cues"] += 1
        st["tokens"] += len(tokenize_words(r["cue_text"]))
    golden_out_notice.write_text(
        _render_pool_notice(
            "F3 Phase B-1 Sealed Golden Set (>=300 Occurrences) — Attribution & License Notice",
            load_json(golden_sources_path),
            occ_per_src,
        ),
        encoding="utf-8",
        newline="\n",
    )

    # Build immutable SHA-256 seal manifest.
    seal_doc = {
        "schema_version": "1.0",
        "phase": "F3 Phase B-1 (Issue #162 / Spec #140)",
        "status": "SEALED_PENDING_F3_04_HUMAN_REVIEW",
        "human_sign_off_completed": False,
        "occurrence_count": len(golden_rows),
        "golden_set_path": "tool/f3_eval/corpus/phase_b_golden_set.jsonl",
        "golden_set_sha256": sha256_file(golden_out_jsonl),
        "golden_set_bytes": golden_out_jsonl.stat().st_size,
        "golden_sources_sha256": sha256_file(golden_sources_path),
        "tuning_corpus_sha256": sha256_file(tuning_out_jsonl),
        "tuning_sources_sha256": sha256_file(tuning_sources_path),
        "phase_a_corpus_sha256": sha256_file(phase_a_corpus_path),
        "stage295_exclusions_sha256": sha256_file(exclusions_path),
        "coarse_sense_rules_sha256": sha256_file(CONFIG_DIR / "coarse_sense_rules.json"),
        "category_counts": dict(sorted(Counter(r["category"] for r in golden_rows).items())),
        "genre_counts": dict(sorted(Counter(r["genre"] for r in golden_rows).items())),
        "source_occurrence_counts": dict(sorted(Counter(r["source_id"] for r in golden_rows).items())),
        "high_risk_for_human_review_count": sum(1 for r in golden_rows if r["high_risk_for_human_review"]),
        "tuning_pool_summary": {
            "source_count": len(tuning_per_src),
            "cue_count": len(tuning_rows),
            "token_count": sum(v["tokens"] for v in tuning_per_src.values()),
        },
        "golden_raw_pool_summary": {
            "source_count": len(golden_per_src),
            "cue_count": len(golden_raw_cues),
            "token_count": sum(v["tokens"] for v in golden_per_src.values()),
        },
    }
    seal_out_path.parent.mkdir(parents=True, exist_ok=True)
    seal_out_path.write_text(json.dumps(seal_doc, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")

    verification = verify_golden_set_and_seal(
        golden_out_jsonl,
        seal_path=seal_out_path,
        blind_gold_exclusions_path=exclusions_path,
        phase_a_corpus_path=phase_a_corpus_path,
        tuning_corpus_path=tuning_out_jsonl,
        blind_gold_git_ref=blind_gold_git_ref,
    )
    if not verification["passed"]:
        raise RuntimeError(f"Golden set isolation verification FAILED: {json.dumps(verification, ensure_ascii=False)}")
    return {"seal": seal_doc, "verification": verification}


def main() -> int:
    parser = argparse.ArgumentParser(description="Build or verify Phase B-1 golden set, tuning corpus, and SHA-256 seal.")
    sub = parser.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("build")
    b.add_argument("--blind-gold-git-ref", type=str, default=None)
    v = sub.add_parser("verify")
    v.add_argument("--golden", type=Path, default=CORPUS_DIR / "phase_b_golden_set.jsonl")
    v.add_argument("--seal", type=Path, default=CONFIG_DIR / "phase_b_golden_seal.json")
    v.add_argument("--blind-gold-git-ref", type=str, default=None)
    args = parser.parse_args()

    if args.cmd == "build":
        res = build_phase_b1_corpora_and_seal(blind_gold_git_ref=args.blind_gold_git_ref)
        print(json.dumps(res, indent=2, ensure_ascii=False))
        return 0
    res = verify_golden_set_and_seal(
        args.golden,
        seal_path=args.seal,
        blind_gold_git_ref=args.blind_gold_git_ref,
    )
    print(json.dumps(res, indent=2, ensure_ascii=False))
    return 0 if res["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
