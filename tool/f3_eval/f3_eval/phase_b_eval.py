"""Phase B-3 (#164) reproducible offline pack evaluator & Go/No-Go report builder.

Evaluates a built, SHA-locked Layer 0 + Tier-1 semantic resource pack strictly
through the pack's own artifacts (`gloss_db.sqlite`, `filter_data.json`,
`layer0/cefrj-vocabulary-profile-1.5.csv`, and physically isolated
`isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv`), with
ZERO fallback to legacy dictionaries or raw PWN/COW glosses.

Honesty invariants (never fake Go/No-Go):
- `phase_b_golden_set.jsonl` carries `gold_label_status == PENDING_F3_04_HUMAN_REVIEW`
  with NO human-signed target Chinese sense labels. Therefore:
  * `must_reject` negative-leak checks (filler / proper noun / abbreviation) are
    reported verbatim (NOT presented as semantic precision proof!).
  * `semantic_precision_gate` (>=95%) is marked `UNVERIFIED_PENDING_HUMAN_GOLDEN_LABELS`.
  * `severe_misleading_gate` (<=1%) is marked `PARTIAL_NEGATIVE_LEAK_ONLY_UNVERIFIED_CROSS_SENSE`.
- Dev corpora (`phase_b_tuning_corpus.jsonl`, `phase_a_corpus.jsonl`) are ALWAYS
  isolated visually and labeled `DEV_CORPUS_DIAGNOSTIC_NOT_UNSEEN_BLIND_CORPUS`.
- Pack-only unsafe coverage lives ONLY in a separate diagnostic helper and is
  never used by the actual `Tier1PackPredictor`.
"""

from __future__ import annotations

import argparse
from collections import Counter
import csv
from datetime import datetime, timezone
import json
from pathlib import Path
import re
import sqlite3
from typing import Any, Sequence

from f3_eval.common import (
    CONFIG_DIR,
    CORPUS_DIR,
    DEFAULT_UPSTREAM_DIR,
    REPO_ROOT,
    TOKEN_RE,
    load_json,
    normalize_for_tokens,
    read_jsonl,
    sha256_file,
)
from f3_eval.golden_isolation import verify_golden_set_and_seal
from f3_eval.lexicon_loader import CEFR_RANK, _OCTANOVE_POS_FIXES, _POS_MAP
from f3_eval.license_audit import audit_workspace
from f3_eval.morphology import candidate_lemmas, classify_and_expand_token
from f3_eval.pack_builder import (
    FILTER_DATA_REL,
    GLOSS_DB_REL,
    ISOLATED_OCTANOVE_REL,
    LAYER0_CEFRJ_REL,
    MAX_PACK_BYTES_25_MIB,
    PACK_METADATA_REL,
    verify_pack_directory,
)
from f3_eval.tier1_coverage import FRENCH_MOJIBAKE_CUE_IDS, NON_DIALOGUE_CREDIT_CUE_IDS

_SENT_BREAK_RE = re.compile(r"[.!?…]|\n|(?:^|\s)[-—–]\s*$")
_EVAL_LEVELS = ("A2", "B1", "B2", "C1")


class PackLayer0Loader:
    """Loads Layer 0 strictly from the pack's two separate CSV files (never merged into SQLite)."""

    def __init__(self, pack_dir: Path) -> None:
        self.entries: dict[tuple[str, str], str] = {}
        self.by_lemma: dict[str, dict[str, str]] = {}
        self.sources: dict[str, int] = {"cefrj-1.5": 0, "octanove-1.0-cc-by-sa": 0}
        self._load_csv(pack_dir / LAYER0_CEFRJ_REL, "cefrj-1.5")
        self._load_csv(pack_dir / ISOLATED_OCTANOVE_REL, "octanove-1.0-cc-by-sa")
        for (lm, pos), lvl in self.entries.items():
            self.by_lemma.setdefault(lm, {})[pos] = lvl

    def _load_csv(self, path: Path, source: str) -> None:
        with path.open("r", encoding="utf-8", newline="") as f:
            for row in csv.DictReader(f):
                pos_raw = (row.get("pos") or "").strip().lower()
                pos_raw = _OCTANOVE_POS_FIXES.get(pos_raw, pos_raw)
                pos = _POS_MAP.get(pos_raw)
                lvl = (row.get("CEFR") or "").strip().upper()
                if not pos or lvl not in CEFR_RANK:
                    continue
                self.sources[source] += 1
                for part in (p.strip() for p in (row.get("headword") or "").split("/") if p.strip()):
                    key = (part.casefold(), pos)
                    if key not in self.entries or CEFR_RANK[lvl] < CEFR_RANK[self.entries[key]]:
                        self.entries[key] = lvl

    def min_level(self, lemma: str) -> str | None:
        lvls = self.by_lemma.get(lemma.casefold())
        if not lvls:
            return None
        return min(lvls.values(), key=lambda lv: CEFR_RANK[lv])

    def is_pure_function(self, lemma: str) -> bool:
        lvls = self.by_lemma.get(lemma.casefold())
        return bool(lvls) and set(lvls.keys()) == {"func"}


class Tier1PackPredictor:
    """Strict fail-closed zero-model Tier-1 runtime predictor backed ONLY by the pack."""

    def __init__(self, pack_dir: Path) -> None:
        self.pack_dir = pack_dir
        self.filter_data = load_json(pack_dir / FILTER_DATA_REL)
        self.filter_words = frozenset(w.casefold() for w in self.filter_data["filterWords"])
        self.abbrev_exclusions = frozenset(w.casefold().rstrip(".") for w in self.filter_data["abbreviationExclusions"])
        self.upper_acronyms = frozenset(self.filter_data["uppercaseTechnicalAcronyms"])
        self.layer0 = PackLayer0Loader(pack_dir)

        uri = f"file:{(pack_dir / GLOSS_DB_REL).resolve().as_posix()}?mode=ro"
        self._con = sqlite3.connect(uri, uri=True)
        self._con.row_factory = sqlite3.Row

        # Preload read-only lemma -> rows index from SQLite (zero fallback to external dicts).
        self._rows_by_lemma: dict[str, list[dict[str, Any]]] = {}
        for row in self._con.execute("SELECT * FROM coarse_senses ORDER BY coarse_sense_id"):
            d = dict(row)
            d["synset_ids"] = json.loads(d["synset_ids_json"])
            d["zh_list"] = json.loads(d["zh_list_json"])
            self._rows_by_lemma.setdefault(d["lemma"], []).append(d)

        # Diagnostic count only (never used to emit).
        self._unsafe_pack_only_single_standard_keep = {
            lm for lm, rows in self._rows_by_lemma.items()
            if len(rows) == 1 and rows[0]["display_policy"] == "standard_keep" and rows[0]["show_in_ui"] == 1
        }

    def close(self) -> None:
        self._con.close()

    def __enter__(self) -> "Tier1PackPredictor":
        return self

    def __exit__(self, *args: object) -> None:
        self.close()

    def _is_known_any(self, w: str) -> bool:
        return (w in self.layer0.by_lemma) or (w in self._rows_by_lemma)

    def predict_token(
        self,
        *,
        surface: str,
        next_char: str,
        is_sentence_start: bool,
        proper_noun_lemmas: frozenset[str] = frozenset(),
    ) -> dict[str, Any]:
        """Return deterministic strict Tier-1 decision (emit gloss or abstain with reason)."""
        low = surface.casefold()

        # 1. Data-driven filter / acronym / abbreviation / contraction guards
        if surface in self.upper_acronyms or (len(surface) >= 2 and surface.isupper()):
            return {"action": "abstain", "reason": "filtered_uppercase_acronym", "lemma": low}
        if low in self.abbrev_exclusions and next_char == ".":
            return {"action": "abstain", "reason": "filtered_dotted_abbreviation", "lemma": low}
        if next_char == ":" and surface[:1].isupper():
            return {"action": "abstain", "reason": "filtered_speaker_prefix", "lemma": low}
        kind, parts = classify_and_expand_token(surface)
        if kind == "filler":
            return {"action": "abstain", "reason": "filtered_filler", "lemma": low}
        if kind != "word" or len(parts) != 1:
            return {"action": "abstain", "reason": "filtered_contraction_or_nonword", "lemma": low}
        if low in self.filter_words:
            return {"action": "abstain", "reason": "filtered_pack_filterword", "lemma": low}
        if not is_sentence_start and surface[:1].isupper() and low not in self.layer0.by_lemma:
            return {"action": "abstain", "reason": "filtered_mid_sentence_capitalized", "lemma": low}
        if low in proper_noun_lemmas:
            return {"action": "abstain", "reason": "filtered_corpus_proper_noun", "lemma": low}

        # 2. Lemma resolution (strictly fail-closed on multi-lemma ambiguity)
        cands = candidate_lemmas(low, self._is_known_any)
        chosen_candidates = [c for c in cands if c in self._rows_by_lemma]
        # Prefer exact surface if known as base in Layer 0 or pack when no cleaner ambiguity exists;
        # if inflected form resolves to a distinct base stem AND self is also in pack, abstain on ambiguity.
        if low in self._rows_by_lemma and any(c != low and c in self._rows_by_lemma for c in cands):
            return {"action": "abstain", "reason": "ambiguous_lemma_candidates", "lemma": low}
        if len(chosen_candidates) > 1:
            return {"action": "abstain", "reason": "ambiguous_multiple_lemmas", "lemma": low}
        if len(chosen_candidates) == 0:
            # Check Layer 0 lemma to report whether word is simply outside pack gloss table.
            l0_cands = [c for c in cands if c in self.layer0.by_lemma]
            lm = l0_cands[0] if l0_cands else cands[0]
            if self.layer0.is_pure_function(lm):
                return {"action": "abstain", "reason": "filtered_layer0_function_pos", "lemma": lm}
            return {"action": "abstain", "reason": "absent_from_pack_gloss_db", "lemma": lm}

        lm = chosen_candidates[0]
        if self.layer0.is_pure_function(lm):
            return {"action": "abstain", "reason": "filtered_layer0_function_pos", "lemma": lm}

        rows = self._rows_by_lemma[lm]
        if len(rows) != 1:
            return {"action": "abstain", "reason": "multiple_coarse_senses_for_lemma", "lemma": lm}
        rec = rows[0]
        if rec["show_in_ui"] != 1:
            return {"action": "abstain", "reason": f"hidden_row_{rec['display_policy']}", "lemma": lm}
        if rec["tier1_eligible"] != 1:
            return {"action": "abstain", "reason": f"tier1_ineligible_{rec['tier1_eligibility_reason']}", "lemma": lm}
        if rec["objective_level"] is not None:
            raise RuntimeError(f"Invariant violation: non-null objective_level in pack for {rec['coarse_sense_id']}")

        return {
            "action": "show_gloss",
            "reason": "tier1_strict_complete_monosemy",
            "lemma": lm,
            "pos": rec["pos"],
            "coarse_sense_id": rec["coarse_sense_id"],
            "synset_ids": rec["synset_ids"],
            "short_gloss": rec["primary_zh"],
            "objective_level": None,
            "layer0_level": self.layer0.min_level(lm),
        }

    def _is_in_pack_only_unsafe_diagnostic_only(self, lemma: str) -> bool:
        """Diagnostic ONLY: never called from predict_token() or production code."""
        return lemma.casefold() in self._unsafe_pack_only_single_standard_keep


def _tokenize_cue(cue_text: str) -> list[dict[str, Any]]:
    norm = normalize_for_tokens(cue_text)
    out: list[dict[str, Any]] = []
    prev_end = 0
    for idx, m in enumerate(TOKEN_RE.finditer(norm)):
        between = norm[prev_end : m.start()]
        is_sent_start = idx == 0 or bool(_SENT_BREAK_RE.search(between))
        out.append(
            {
                "surface": m.group(0),
                "low": m.group(0).casefold(),
                "next_char": norm[m.end() : m.end() + 1],
                "is_sentence_start": is_sent_start,
            }
        )
        prev_end = m.end()
    return out


def _detect_corpus_proper_nouns(cues: Sequence[dict[str, Any]], predictor: Tier1PackPredictor) -> frozenset[str]:
    mid_cap: Counter[str] = Counter()
    mid_tot: Counter[str] = Counter()
    for cue in cues:
        cid = str(cue.get("id", ""))
        if cid in FRENCH_MOJIBAKE_CUE_IDS or cid in NON_DIALOGUE_CREDIT_CUE_IDS:
            continue
        for tok in _tokenize_cue(str(cue.get("text", ""))):
            if tok["is_sentence_start"] or "'" in tok["surface"]:
                continue
            low = tok["low"]
            if low in predictor.layer0.by_lemma or low in predictor.filter_words:
                continue
            mid_tot[low] += 1
            if tok["surface"][0].isupper():
                mid_cap[low] += 1
    return frozenset(w for w, tot in mid_tot.items() if tot >= 2 and (mid_cap[w] / tot) >= 0.85)


def evaluate_dev_corpus(
    predictor: Tier1PackPredictor,
    corpus_path: Path,
    *,
    corpus_label: str,
) -> dict[str, Any]:
    cues = read_jsonl(corpus_path)
    proper_nouns = _detect_corpus_proper_nouns(cues, predictor)

    total_raw = 0
    filtered_count = 0
    content_preds: list[dict[str, Any]] = []
    reason_counts: Counter[str] = Counter()
    for cue in cues:
        cid = str(cue.get("id", ""))
        if cid in FRENCH_MOJIBAKE_CUE_IDS or cid in NON_DIALOGUE_CREDIT_CUE_IDS:
            continue
        for tok in _tokenize_cue(str(cue.get("text", ""))):
            total_raw += 1
            pred = predictor.predict_token(
                surface=tok["surface"],
                next_char=tok["next_char"],
                is_sentence_start=tok["is_sentence_start"],
                proper_noun_lemmas=proper_nouns,
            )
            reason_counts[pred["reason"]] += 1
            if pred["reason"].startswith("filtered_"):
                filtered_count += 1
                continue
            lm = pred["lemma"]
            l0_lvl = predictor.layer0.min_level(lm)
            content_preds.append(
                {
                    "lemma": lm,
                    "layer0_level": l0_lvl,
                    "action": pred["action"],
                    "reason": pred["reason"],
                    "unsafe_pack_only_diag": predictor._is_in_pack_only_unsafe_diagnostic_only(lm),
                }
            )

    by_level: dict[str, Any] = {}
    for lvl in _EVAL_LEVELS:
        # Unknown tokens relative to user level (mirrors F2 Step-4 reveal eligibility):
        # revealed if NOT in Layer 0 OR Layer 0 min_level > user_level.
        unk = [
            p for p in content_preds
            if p["layer0_level"] is None or CEFR_RANK[p["layer0_level"]] > CEFR_RANK[lvl]
        ]
        emitted = sum(1 for p in unk if p["action"] == "show_gloss")
        unsafe_diag = sum(1 for p in unk if p["unsafe_pack_only_diag"])
        den = len(unk)
        by_level[lvl] = {
            "unknown_content_occurrences": den,
            "tier1_emitted_occurrences": emitted,
            "tier1_effective_coverage_rate": round(emitted / den, 6) if den > 0 else 0.0,
            "unsafe_pack_only_diag_occurrences_not_used": unsafe_diag,
            "unsafe_pack_only_diag_rate_not_used": round(unsafe_diag / den, 6) if den > 0 else 0.0,
        }

    try:
        rel_corpus_path = corpus_path.resolve().relative_to(REPO_ROOT.resolve()).as_posix()
    except ValueError:
        rel_corpus_path = corpus_path.name

    return {
        "corpus_label": corpus_label,
        "status": "DEV_CORPUS_DIAGNOSTIC_NOT_UNSEEN_BLIND_CORPUS",
        "corpus_path": rel_corpus_path,
        "corpus_sha256": sha256_file(corpus_path),
        "cue_count": len(cues),
        "raw_tokens_scanned": total_raw,
        "filtered_tokens": filtered_count,
        "content_tokens_evaluated": len(content_preds),
        "proper_noun_lemmas_detected": len(proper_nouns),
        "by_user_cefr_threshold": by_level,
        "top_reasons": dict(reason_counts.most_common(12)),
    }


def evaluate_sealed_golden_set(
    predictor: Tier1PackPredictor,
    golden_path: Path,
    seal_path: Path,
    *,
    blind_gold_git_ref: str | None = None,
) -> dict[str, Any]:
    """Single-pass read-only evaluation on sealed phase_b_golden_set.jsonl (NO raw answer dump)."""
    seal_check = verify_golden_set_and_seal(
        golden_path,
        seal_path=seal_path,
        blind_gold_git_ref=blind_gold_git_ref,
    )
    if not seal_check["passed"]:
        raise RuntimeError(f"Golden set seal verification failed: {seal_check}")

    rows = read_jsonl(golden_path)
    # Build corpus-level proper noun detector using only golden cues (mirrors runtime episode scan).
    cue_map: dict[str, dict[str, Any]] = {}
    for r in rows:
        cid = f"{r['source_id']}:{r['cue_index']}"
        if cid not in cue_map:
            cue_map[cid] = {"id": cid, "text": r["cue_text"]}
    proper_nouns = _detect_corpus_proper_nouns(list(cue_map.values()), predictor)

    cat_stats: dict[str, Counter[str]] = {}
    must_reject_total = 0
    must_reject_leaks = 0
    must_reject_leak_ids: list[str] = []
    must_reject_by_cat: dict[str, dict[str, int]] = {}
    show_gloss_total = 0
    show_gloss_emitted = 0
    show_gloss_synset_hit = 0
    show_gloss_synset_mismatch = 0
    all_caps_leaks = 0
    non_null_obj_leaks = 0
    reason_counts: Counter[str] = Counter()

    for r in rows:
        cue = str(r["cue_text"])
        s = int(r["token_char_start"])
        e = int(r["token_char_end"])
        surf = str(r["target_surface"])
        next_ch = cue[e : e + 1]
        prefix = cue[:s]
        is_sent_start = (s == 0) or bool(_SENT_BREAK_RE.search(prefix[-6:]))

        pred = predictor.predict_token(
            surface=surf,
            next_char=next_ch,
            is_sentence_start=is_sent_start,
            proper_noun_lemmas=proper_nouns,
        )
        cat = str(r["category"])
        cat_stats.setdefault(cat, Counter())[pred["action"]] += 1
        reason_counts[pred["reason"]] += 1

        if pred["action"] == "show_gloss":
            if len(surf) >= 2 and surf.isupper():
                all_caps_leaks += 1
            if pred.get("objective_level") is not None:
                non_null_obj_leaks += 1

        if r["expected_action"] == "must_reject":
            must_reject_total += 1
            mc = must_reject_by_cat.setdefault(cat, {"total": 0, "leaked": 0})
            mc["total"] += 1
            if pred["action"] == "show_gloss":
                must_reject_leaks += 1
                mc["leaked"] += 1
                must_reject_leak_ids.append(str(r["id"]))
        else:
            show_gloss_total += 1
            if pred["action"] == "show_gloss":
                show_gloss_emitted += 1
                cand_sids = set(r.get("candidate_synset_ids") or [])
                pred_sids = set(pred.get("synset_ids") or [])
                if cand_sids & pred_sids:
                    show_gloss_synset_hit += 1
                else:
                    show_gloss_synset_mismatch += 1

    return {
        "golden_set_sha256": seal_check["golden_set_sha256"],
        "seal_verified": True,
        "occurrence_count": len(rows),
        "gold_label_status": "PENDING_F3_04_HUMAN_REVIEW",
        "human_signed_target_sense_labels_present": False,
        "must_reject_checks": {
            "total": must_reject_total,
            "leaked_count": must_reject_leaks,
            "leak_rate": round(must_reject_leaks / must_reject_total, 6) if must_reject_total > 0 else None,
            "leaked_ids": must_reject_leak_ids,
            "by_category": dict(sorted(must_reject_by_cat.items())),
            "note": "Hard negative leak check only (filler/proper_noun/abbreviation); does NOT substitute for human-signed semantic precision.",
        },
        "show_gloss_targets": {
            "total": show_gloss_total,
            "emitted_count": show_gloss_emitted,
            "abstained_count": show_gloss_total - show_gloss_emitted,
            "emission_rate": round(show_gloss_emitted / show_gloss_total, 6) if show_gloss_total > 0 else None,
            "emitted_matching_candidate_synset_ids": show_gloss_synset_hit,
            "emitted_mismatched_candidate_synset_ids": show_gloss_synset_mismatch,
            "note": "Candidate synset overlap catches wrong-lemma/lemmatization drift ONLY; cannot confirm within-lemma sense accuracy without human-signed target sense labels.",
        },
        "invariants": {
            "all_caps_show_gloss_leaks": all_caps_leaks,
            "non_null_objective_level_leaks": non_null_obj_leaks,
        },
        "by_category": {k: dict(v) for k, v in sorted(cat_stats.items())},
        "top_reasons": dict(reason_counts.most_common(12)),
    }


def evaluate_pack(
    *,
    pack_dir: Path,
    repo_root: Path = REPO_ROOT,
    upstream_dir: Path = DEFAULT_UPSTREAM_DIR,
    golden_path: Path = CORPUS_DIR / "phase_b_golden_set.jsonl",
    seal_path: Path = CONFIG_DIR / "phase_b_golden_seal.json",
    tuning_corpus_path: Path = CORPUS_DIR / "phase_b_tuning_corpus.jsonl",
    phase_a_corpus_path: Path = CORPUS_DIR / "phase_a_corpus.jsonl",
    blind_gold_git_ref: str | None = "69582ea",
    max_expanded_bytes: int = MAX_PACK_BYTES_25_MIB,
) -> dict[str, Any]:
    pack_verify = verify_pack_directory(
        pack_dir,
        max_expanded_bytes=max_expanded_bytes,
        upstream_manifest_path=repo_root / "tool" / "f3_eval" / "config" / "upstream_sources.json",
    )
    lic_audit = audit_workspace(
        repo_root,
        upstream_dir=upstream_dir,
        gloss_db_dir=pack_dir,
        verify_upstream_files=True,
        require_upstream_files=True,
    )
    pack_meta = load_json(pack_dir / PACK_METADATA_REL)

    with Tier1PackPredictor(pack_dir) as predictor:
        golden_eval = evaluate_sealed_golden_set(
            predictor,
            golden_path,
            seal_path,
            blind_gold_git_ref=blind_gold_git_ref,
        )
        tuning_eval = evaluate_dev_corpus(predictor, tuning_corpus_path, corpus_label="phase_b_tuning_corpus")
        phase_a_eval = evaluate_dev_corpus(predictor, phase_a_corpus_path, corpus_label="phase_a_corpus")
        layer0_sources = dict(predictor.layer0.sources)
        layer0_unique_lemmas = len(predictor.layer0.by_lemma)

    # Honest gate table (never fake PASS when labels/raw pool are absent).
    tuning_a2_rate = tuning_eval["by_user_cefr_threshold"]["A2"]["tier1_effective_coverage_rate"]
    tuning_b1_rate = tuning_eval["by_user_cefr_threshold"]["B1"]["tier1_effective_coverage_rate"]
    pack_size_ok = bool(
        pack_verify["total_raw_bytes_incl_manifest"] <= max_expanded_bytes
        and pack_verify["cluster_aligned_4k_bytes_incl_manifest"] <= max_expanded_bytes
    )
    gates = {
        "pack_manifest_sha_notice_isolation": {
            "threshold": "manifest v1 + SHA + NOTICE + isolated Octanove + 0 license findings",
            "actual": f"findings={lic_audit['finding_count']}, upstream_verified={lic_audit['upstream_bytes_verified']}",
            "status": "PASS" if (pack_verify["passed"] and lic_audit["passed"]) else "FAIL",
        },
        "expanded_size_le_25mib": {
            "threshold": f"<= {max_expanded_bytes} B (raw total AND 4KiB cluster-aligned)",
            "actual_raw_bytes_incl_manifest": pack_verify["total_raw_bytes_incl_manifest"],
            "actual_cluster_4k_bytes_incl_manifest": pack_verify["cluster_aligned_4k_bytes_incl_manifest"],
            "status": "PASS" if pack_size_ok else "FAIL",
        },
        "layer0_no_sense_objective_level_writeback": {
            "threshold": "0 non-null objective_level rows (live SQLite audit)",
            "actual": f"db_non_null={pack_verify['sqlite_audit']['non_null_objective_level']}, runtime_non_null={golden_eval['invariants']['non_null_objective_level_leaks']}",
            "status": "PASS" if (pack_verify["sqlite_audit"]["non_null_objective_level"] == 0 and golden_eval["invariants"]["non_null_objective_level_leaks"] == 0) else "FAIL",
        },
        "golden_must_reject_negative_leaks": {
            "threshold": f"0 / {golden_eval['must_reject_checks']['total']} (diagnostic negative check only; NOT precision proof)",
            "actual": f"{golden_eval['must_reject_checks']['leaked_count']} / {golden_eval['must_reject_checks']['total']}",
            "status": "PASS_NEGATIVE_ONLY" if golden_eval["must_reject_checks"]["leaked_count"] == 0 else "FAIL",
        },
        "tier1_semantic_precision_ge_95pct": {
            "threshold": ">= 95% on human-signed sealed golden set",
            "actual": None,
            "status": "NOT_PASSED_ISSUE_232_FAILED_AND_HUMAN_GOLDEN_LABELS_PENDING",
        },
        "tier1_severe_cross_sense_misleading_le_1pct": {
            "threshold": "<= 1% on human-signed sealed golden set",
            "actual": None,
            "status": "NOT_PASSED_ISSUE_232_FAILED_AND_HUMAN_GOLDEN_LABELS_PENDING",
        },
        "tier1_unseen_blind_oov_coverage_ge_40pct": {
            "threshold": ">= 40% unseen blind-listening unknown content occurrences",
            "actual_unseen_blind_pool": None,
            "dev_corpus_proxy_tuning_a2": tuning_a2_rate,
            "dev_corpus_proxy_tuning_b1": tuning_b1_rate,
            "status": "UNVERIFIED_RAW_POOL_ABSENT_AND_DEV_PROXY_BELOW_40PCT",
        },
    }

    internal_ok = (
        gates["pack_manifest_sha_notice_isolation"]["status"] == "PASS"
        and gates["expanded_size_le_25mib"]["status"] == "PASS"
        and gates["layer0_no_sense_objective_level_writeback"]["status"] == "PASS"
        and golden_eval["invariants"]["all_caps_show_gloss_leaks"] == 0
        and golden_eval["must_reject_checks"]["leaked_count"] == 0
    )
    phase_c_recommended = tuning_a2_rate < 0.40

    return {
        "schema_version": "1.0",
        "phase": "F3 Phase B-3 (Issue #164 / Spec #140 / 2026-12-26 20:31 ruling)",
        "generated_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "pack_id": pack_meta["pack_id"],
        "pack_version": pack_meta["version"],
        "source_candidate_sha256": pack_meta["candidate_source_sha256"],
        "pack_verification": pack_verify,
        "pack_counts": pack_meta["counts"],
        "sqlite_stats": pack_meta["sqlite_stats"],
        "layer0_runtime_summary": {
            "loaded_from_separate_files": [LAYER0_CEFRJ_REL, ISOLATED_OCTANOVE_REL],
            "raw_rows_by_source": layer0_sources,
            "unique_lemmas": layer0_unique_lemmas,
            "never_written_to_gloss_db": True,
        },
        "license_audit": {
            "passed": lic_audit["passed"],
            "finding_count": lic_audit["finding_count"],
            "upstream_bytes_verified": lic_audit["upstream_bytes_verified"],
            "preexisting_legacy_assets_untouched": lic_audit["preexisting_legacy_assets_untouched"],
        },
        "sealed_golden_evaluation": golden_eval,
        "dev_corpus_diagnostics_do_not_conflate_with_golden": {
            "tuning_corpus": tuning_eval,
            "phase_a_corpus": phase_a_eval,
        },
        "missing_local_artifact_disclosure": {
            "golden_raw_pool_7929_cues": "Not present locally under build/f3_eval/raw_corpus/ (pinned URLs/revids remain in tool/f3_eval/config/phase_b_golden_sources.json). Dev corpora are reported separately as diagnostic proxies only.",
            "issue_232_independent_blind_audit": "FAILED fixed 200-item independent quality acceptance (reported externally by user at 2026-12-26 21:00). Private sample mappings untouched and unread by this harness; production release remains blocked.",
        },
        "gates": gates,
        "decision": {
            "production_release_and_f2_05_default_enable": "NO-GO",
            "internal_candidate_load_test_172_173": "GO" if internal_ok else "NO-GO",
            "default_enabled": False,
            "public_distribution_allowed": False,
            "legacy_en_core_dict_removed": False,
            "base_app_bundle_delta_bytes": 0,
            "optional_phase_c_issue_165_recommendation": (
                "EVALUATE_SEPARATELY_AFTER_232_AND_HUMAN_GOLDEN_LABELS: strict fail-closed Tier-1 dev-corpus proxy is far below 40% (see dev_corpus_diagnostics), so Phase C (Tier-2 on-device disambiguator) is technically warranted to evaluate once #232/human gates clear; do NOT auto-start #165 without explicit authorization."
                if phase_c_recommended
                else "MONITOR_AFTER_HUMAN_SIGNOFF"
            ),
        },
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Evaluate a built F3-05 (#164) Layer 0 + Tier-1 candidate pack.")
    parser.add_argument("--pack-dir", type=Path, required=True)
    parser.add_argument("--blind-gold-git-ref", type=str, default="69582ea")
    parser.add_argument("--output", type=Path, default=None)
    args = parser.parse_args()

    report = evaluate_pack(
        pack_dir=args.pack_dir,
        blind_gold_git_ref=args.blind_gold_git_ref or None,
    )
    rendered = json.dumps(report, ensure_ascii=False, indent=2)
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(rendered + "\n", encoding="utf-8", newline="\n")
    print(rendered)
    return 0 if report["decision"]["internal_candidate_load_test_172_173"] == "GO" else 1


if __name__ == "__main__":
    raise SystemExit(main())
