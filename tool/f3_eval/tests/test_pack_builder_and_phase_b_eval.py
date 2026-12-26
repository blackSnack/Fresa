"""Synthetic and contract unit tests for pack_builder.py and phase_b_eval.py (#164)."""

from __future__ import annotations

import json
from pathlib import Path
import sqlite3
import tempfile
import unittest

from f3_eval.common import CONFIG_DIR, DEFAULT_UPSTREAM_DIR, REPO_ROOT, load_json, sha256_file
from f3_eval.lexicon_loader import LexiconData, SynsetRecord
from f3_eval.pack_builder import (
    FILTER_DATA_REL,
    GLOSS_DB_REL,
    ISOLATED_OCTANOVE_REL,
    LAYER0_CEFRJ_REL,
    MAX_PACK_BYTES_25_MIB,
    _compute_tier1_eligibility,
    build_filter_pack_data,
    build_semantic_pack,
    verify_pack_directory,
)
from f3_eval.phase_b_eval import Tier1PackPredictor


def _synthetic_lex() -> LexiconData:
    synsets = {
        "00000001-n": SynsetRecord("00000001-n", "n", "n", "a fictional fruit", ("zorb",), None, 20),
        "00000002-n": SynsetRecord("00000002-n", "n", "n", "first bank sense", ("bank",), None, 14),
        "00000003-n": SynsetRecord("00000003-n", "n", "n", "second bank sense", ("bank",), None, 17),
        "00000004-v": SynsetRecord("00000004-v", "v", "v", "only covered one", ("glim",), None, 30),
        "00000005-v": SynsetRecord("00000005-v", "v", "v", "uncovered sibling", ("glim",), None, 31),
        "00000006-n": SynsetRecord("00000006-n", "n", "n", "withheld term", ("quox",), None, 10),
        "00000007-n": SynsetRecord("00000007-n", "n", "n", "context term", ("vexa",), None, 10),
        "00000008-n": SynsetRecord("00000008-n", "n", "n", "split term", ("plim",), None, 10),
        "00000009-n": SynsetRecord("00000009-n", "n", "n", "split term 2", ("plim",), None, 11),
    }
    lp = {
        ("zorb", "n"): ["00000001-n"],
        ("bank", "n"): ["00000002-n", "00000003-n"],
        ("glim", "v"): ["00000004-v", "00000005-v"],
        ("quox", "n"): ["00000006-n"],
        ("vexa", "n"): ["00000007-n"],
        ("plim", "n"): ["00000008-n", "00000009-n"],
    }
    all_pos = {lm: (p,) for (lm, p) in lp}
    return LexiconData(
        synsets=synsets,
        lemma_pos_synsets=lp,
        lemma_all_pos=all_pos,
        cow_lemmas_by_synset={},
        cow_zh_defs_by_synset={},
        rescued_add_pairs=frozenset(),
    )


def _row(
    cid: str,
    rank: int,
    lemma: str,
    pos: str,
    sids: list[str],
    policy: str,
    show: bool,
    primary: str,
    pses: list[dict] | None = None,
) -> dict:
    if pses is None:
        pses = [
            {
                "synset_id": sid,
                "display_policy": "standard_keep" if show else policy,
                "show_in_ui": show,
                "primary_zh": primary if show else "",
                "zh_list": [primary] if show else [],
                "domain_or_register_tag": "",
                "contextual_label": primary if show else "",
                "fact_note": "",
            }
            for sid in sids
        ]
    return {
        "coarse_sense_id": cid,
        "rank": rank,
        "lemma": lemma,
        "pos": pos,
        "display_policy": policy,
        "show_in_ui": show,
        "requires_context": policy != "standard_keep",
        "domain_or_register_tag": "",
        "recommended_primary_zh": primary,
        "recommended_zh_list": [primary] if primary else [],
        "synset_ids": sids,
        "pwn_en_glosses": [f"gloss {sid}" for sid in sids],
        "per_synset_entries": pses,
        "objective_level": None,
        "origin_kind": "authoring_original",
        "source_provenance": "pwn-3.0 + first_party_synthetic_test",
        "review_status": "UNREVIEWED_SYNTHETIC_TEST",
        "human_sign_off_completed": False,
        "shipping_approved": False,
    }


class TestPackBuilderAndPhaseBEval(unittest.TestCase):
    def test_filter_data_separates_hmm_case_and_matches_dart_schema(self) -> None:
        fd = build_filter_pack_data("en")
        self.assertEqual(
            set(fd.keys()),
            {"studyLanguage", "filterWords", "abbreviationExclusions", "uppercaseTechnicalAcronyms", "functionPosTags"},
        )
        self.assertEqual(fd["studyLanguage"], "en")
        self.assertIn("hmm", fd["filterWords"])
        self.assertIn("HMM", fd["uppercaseTechnicalAcronyms"])
        self.assertIn("mr", fd["abbreviationExclusions"])
        self.assertNotIn("mr.", fd["abbreviationExclusions"])

    def test_tier1_eligibility_fails_closed_including_vacuous_absent_pwn(self) -> None:
        lex = _synthetic_lex()
        rows = [
            _row("cs:zorb:1", 1, "zorb", "n", ["00000001-n"], "standard_keep", True, "佐布果"),
            _row("cs:bank:1", 2, "bank", "n", ["00000002-n"], "standard_keep", True, "银行"),
            _row("cs:bank:2", 3, "bank", "n", ["00000003-n"], "standard_keep", True, "河岸"),
            _row("cs:glim:1", 4, "glim", "v", ["00000004-v"], "standard_keep", True, "微闪"),
            _row("cs:quox:1", 5, "quox", "n", ["00000006-n"], "WITHHOLD", False, ""),
            _row("cs:vexa:1", 6, "vexa", "n", ["00000007-n"], "context_required_only", True, "维克萨"),
            _row("cs:plim:1", 7, "plim", "n", ["00000008-n", "00000009-n"], "split_required_per_synset", True, "普利姆"),
            _row("cs:nope:1", 8, "ghostword", "n", ["99999999-n"], "standard_keep", True, "幽灵词"),
        ]
        elig, reasons = _compute_tier1_eligibility(rows, lex)
        self.assertEqual(elig["cs:zorb:1"], 1)
        self.assertEqual(reasons["cs:zorb:1"], "eligible_strict_complete_monosemy")
        self.assertEqual(elig["cs:bank:1"], 0)
        self.assertEqual(reasons["cs:bank:1"], "multiple_pack_rows_for_lemma")
        self.assertEqual(elig["cs:glim:1"], 0)
        self.assertEqual(reasons["cs:glim:1"], "uncovered_pwn30_synsets")
        self.assertEqual(elig["cs:quox:1"], 0)
        self.assertEqual(reasons["cs:quox:1"], "row_hidden")
        self.assertEqual(elig["cs:vexa:1"], 0)
        self.assertEqual(reasons["cs:vexa:1"], "policy_context_required_only")
        self.assertEqual(elig["cs:plim:1"], 0)
        self.assertEqual(reasons["cs:plim:1"], "policy_split_required_per_synset")
        # Vacuous-truth guard: lemma absent from PWN 3.0 must NEVER be eligible!
        self.assertEqual(elig["cs:nope:1"], 0)
        self.assertEqual(reasons["cs:nope:1"], "absent_from_pwn30")

    def test_synthetic_pack_preserves_duplicates_checks_constraints_determinism_and_cap(self) -> None:
        if not (DEFAULT_UPSTREAM_DIR / "pwn30" / "WNdb-3.0.tar.gz").exists():
            self.skipTest("Local upstream archives not fetched")

        with tempfile.TemporaryDirectory(prefix="fresa_syn_pack_") as td:
            td_path = Path(td)
            cand = td_path / "synthetic_cand.jsonl"
            # Note: duplicate (lemma, pos) for ('bank', 'n') must BOTH be stored cleanly.
            rows = [
                _row("cs:zorb:1", 1, "zorb", "n", ["00000001-n"], "standard_keep", True, "佐布果"),
                _row("cs:bank:1", 2, "bank", "n", ["00000002-n"], "standard_keep", True, "银行"),
                _row("cs:bank:2", 3, "bank", "n", ["00000003-n"], "standard_keep", True, "河岸"),
                _row("cs:quox:1", 4, "quox", "n", ["00000006-n"], "WITHHOLD", False, ""),
            ]
            cand.write_text("\n".join(json.dumps(r, ensure_ascii=False) for r in rows) + "\n", encoding="utf-8")

            out_dir = td_path / "pack_out"
            res = build_semantic_pack(
                candidate_path=cand,
                out_dir=out_dir,
                expected_candidate_sha256=None,
                upstream_dir=DEFAULT_UPSTREAM_DIR,
                repo_root=REPO_ROOT,
                pack_id="synthetic-test-pack",
                pack_version="0.0.1-test",
                verify_deterministic_rebuild=True,
                run_license_audit=True,
            )
            self.assertTrue(res["verification"]["passed"])
            self.assertTrue(res["deterministic_rebuild"]["passed"])
            self.assertTrue(res["license_audit"]["passed"])
            self.assertEqual(res["sqlite_stats"]["coarse_sense_rows"], 4)
            self.assertEqual(res["counts"]["unique_lemma_pos"], 3)

            # Verify SQLite CHECK constraints actively reject non-null objective_level & sign-off=1.
            db = out_dir / GLOSS_DB_REL
            con = sqlite3.connect(str(db))
            try:
                cols = {r[1] for r in con.execute("PRAGMA table_info(coarse_senses);")}
                self.assertNotIn("pinyin", cols)
                self.assertNotIn("pronunciation", cols)
                with self.assertRaises(sqlite3.IntegrityError):
                    con.execute("UPDATE coarse_senses SET objective_level='B1' WHERE coarse_sense_id='cs:zorb:1';")
                with self.assertRaises(sqlite3.IntegrityError):
                    con.execute("UPDATE coarse_senses SET human_sign_off_completed=1 WHERE coarse_sense_id='cs:zorb:1';")
                with self.assertRaises(sqlite3.IntegrityError):
                    con.execute("UPDATE coarse_senses SET shipping_approved=1 WHERE coarse_sense_id='cs:zorb:1';")
            finally:
                con.close()

            # Verify manifest byte cap fails closed when tighter than actual pack footprint.
            with self.assertRaises(ValueError):
                verify_pack_directory(out_dir, max_expanded_bytes=1024)

            # Verify metadata invariant rejects default_enabled=true.
            meta_p = out_dir / "pack_metadata.json"
            orig_meta = meta_p.read_text(encoding="utf-8")
            bad_meta = json.loads(orig_meta)
            bad_meta["default_enabled"] = True
            meta_p.write_text(json.dumps(bad_meta), encoding="utf-8")
            try:
                with self.assertRaises(ValueError):
                    verify_pack_directory(out_dir, max_expanded_bytes=MAX_PACK_BYTES_25_MIB)
            finally:
                meta_p.write_text(orig_meta, encoding="utf-8")

            # Verify isolated Octanove file matches locked upstream SHA-256.
            up = load_json(CONFIG_DIR / "upstream_sources.json")
            octa_sha = next(s["sha256"] for s in up["sources"] if s["id"] == "octanove-vocabulary-profile-c1c2-1.0")
            self.assertEqual(sha256_file(out_dir / ISOLATED_OCTANOVE_REL), octa_sha)
            self.assertTrue((out_dir / LAYER0_CEFRJ_REL).is_file())
            self.assertTrue((out_dir / FILTER_DATA_REL).is_file())

    def test_predictor_blocks_fillers_acronyms_abbrevs_and_withheld_rows(self) -> None:
        pack_dir = REPO_ROOT / "build" / "f3_eval" / "packs" / "en-zh-v3.4-rc1-internal"
        if not (pack_dir / "manifest.json").is_file():
            self.skipTest("v3.4 local pack not yet built")

        with Tier1PackPredictor(pack_dir) as pred:
            # Fillers & ALL-CAPS technical acronyms must never emit.
            for surf, nxt, start in [("Hmm", ",", True), ("hmm", " ", False), ("HMM", " ", False), ("FBI", " ", False), ("Mr", ".", False), ("the", " ", False)]:
                out = pred.predict_token(surface=surf, next_char=nxt, is_sentence_start=start)
                self.assertEqual(out["action"], "abstain", (surf, out))
            # Check total pack footprint strictly <= 25 MiB (raw and 4KiB cluster).
            v = verify_pack_directory(pack_dir, max_expanded_bytes=MAX_PACK_BYTES_25_MIB)
            self.assertLessEqual(v["total_raw_bytes_incl_manifest"], MAX_PACK_BYTES_25_MIB)
            self.assertLessEqual(v["cluster_aligned_4k_bytes_incl_manifest"], MAX_PACK_BYTES_25_MIB)
            # Confirm tier1_eligible rows emit cleanly with objective_level=None
            # (or fail closed with ambiguous_lemma_candidates when a distinct stem
            # like 'asset' for 'assets' also exists in the pack), and WITHHOLD rows
            # always abstain cleanly.
            con = sqlite3.connect(f"file:{(pack_dir / GLOSS_DB_REL).resolve().as_posix()}?mode=ro", uri=True)
            try:
                sample = con.execute(
                    "SELECT lemma, primary_zh, coarse_sense_id FROM coarse_senses WHERE tier1_eligible=1 ORDER BY rank LIMIT 20"
                ).fetchall()
                withheld_lemmas = [
                    r[0] for r in con.execute(
                        "SELECT DISTINCT lemma FROM coarse_senses WHERE show_in_ui=0 AND lemma NOT IN (SELECT lemma FROM coarse_senses WHERE show_in_ui=1) LIMIT 5"
                    ).fetchall()
                ]
            finally:
                con.close()
            self.assertGreater(len(withheld_lemmas), 0)
            for wl in withheld_lemmas:
                out = pred.predict_token(surface=wl, next_char=" ", is_sentence_start=False)
                self.assertEqual(out["action"], "abstain", (wl, out))
                self.assertTrue(
                    out["reason"].startswith(("hidden_row_", "filtered_", "ambiguous_")),
                    (wl, out),
                )
            self.assertEqual(len(sample), 20)
            emitted_count = 0
            for lemma, primary_zh, cid in sample:
                out = pred.predict_token(surface=lemma, next_char=" ", is_sentence_start=False)
                if out["action"] == "show_gloss":
                    emitted_count += 1
                    self.assertEqual(out["coarse_sense_id"], cid)
                    self.assertEqual(out["short_gloss"], primary_zh)
                    self.assertIsNone(out["objective_level"])
                else:
                    self.assertEqual(out["reason"], "ambiguous_lemma_candidates", (lemma, out))
            self.assertGreaterEqual(emitted_count, 10)


if __name__ == "__main__":
    unittest.main()
