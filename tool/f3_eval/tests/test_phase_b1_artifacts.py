"""End-to-end checks on committed Phase B-1 artifacts (#162)."""

from __future__ import annotations

import unittest
from pathlib import Path

from f3_eval.blind_audit_200 import FORBIDDEN_SHEET_KEYS
from f3_eval.common import CONFIG_DIR, CORPUS_DIR, DEFAULT_UPSTREAM_DIR, EVAL_ROOT, load_json, read_jsonl, sha256_file
from f3_eval.golden_isolation import verify_golden_set_and_seal
from f3_eval.lexicon_loader import load_pwn_and_cow
from f3_eval.license_audit import audit_workspace
from f3_eval.pareto_prescreen import assert_no_compliance_violations, assert_no_rescued_add_leakage


class TestCommittedPhaseB1Artifacts(unittest.TestCase):
    def test_committed_golden_set_seal_and_three_way_zero_overlap(self) -> None:
        golden = CORPUS_DIR / "phase_b_golden_set.jsonl"
        seal = CONFIG_DIR / "phase_b_golden_seal.json"
        self.assertTrue(golden.exists())
        self.assertTrue(seal.exists())
        res = verify_golden_set_and_seal(golden, seal_path=seal)
        self.assertTrue(res["passed"], res)
        self.assertTrue(res["seal_hash_matches"])
        self.assertGreaterEqual(res["occurrence_count"], 300)
        self.assertTrue(res["vs_stage295_blind_gold"]["passed"])
        self.assertTrue(res["vs_phase_a"]["passed"])
        self.assertTrue(res["vs_tuning"]["passed"])

        for row in read_jsonl(golden):
            self.assertEqual(row["gold_label_status"], "PENDING_F3_04_HUMAN_REVIEW")
            self.assertIsNone(row["objective_level"])
            if row["expected_action"] == "show_gloss":
                surf = row["target_surface"]
                self.assertFalse(len(surf) >= 2 and surf.isupper(), f"ALL-CAPS show_gloss leak: {row['id']} {surf}")

    def test_committed_pareto_pack_and_blind_audit_200_are_compliant_and_consistent(self) -> None:
        art = EVAL_ROOT / "artifacts"
        pack = art / "pareto_candidates.jsonl"
        manifest = load_json(art / "pareto_manifest.json")
        sheet_path = art / "blind_audit_200_sheet.jsonl"
        key_doc = load_json(art / "blind_audit_200_key.json")

        self.assertEqual(manifest["status"], "UNREVIEWED_PRESCREEN_DO_NOT_SHIP")
        self.assertFalse(manifest["shipping_approved"])
        self.assertFalse(manifest["human_sign_off_completed"])
        self.assertFalse(manifest["golden_set_touched"])
        self.assertEqual(manifest["pack_sha256"], sha256_file(pack))
        self.assertGreaterEqual(manifest["selected_count"], 3000)
        self.assertLessEqual(manifest["selected_count"], 5000)
        self.assertGreaterEqual(manifest["a2_unknown_token_coverage_rate_pwn_indexed"], 0.80)

        rows = read_jsonl(pack)
        self.assertEqual(len(rows), manifest["selected_count"])
        assert_no_compliance_violations(rows)

        sheet_rows = read_jsonl(sheet_path)
        self.assertEqual(len(sheet_rows), 200)
        self.assertEqual(key_doc["pack_sha256"], manifest["pack_sha256"])
        self.assertEqual(key_doc["sheet_sha256"], sha256_file(sheet_path))
        self.assertEqual(len(key_doc["entries"]), 200)
        self.assertFalse(key_doc["human_review_completed"])
        self.assertEqual(key_doc["sampling_pool"], "glossed_entries_only")
        for row in sheet_rows:
            self.assertTrue(FORBIDDEN_SHEET_KEYS.isdisjoint(row.keys()))
            self.assertGreater(len(row["candidate_zh_glosses"]), 0, f"Empty gloss in blind worksheet: {row['audit_id']}")
            self.assertEqual(row["example_cue_text"], "")
            self.assertEqual(row["context_status"], "omitted_for_blind_review_pending_human")

        # Verify pareto_manifest.json input hashes match LF-normalized committed files and golden seal.
        seal = load_json(CONFIG_DIR / "phase_b_golden_seal.json")
        self.assertEqual(
            manifest["coarse_sense_rules_sha256"],
            sha256_file(CONFIG_DIR / "coarse_sense_rules.json"),
        )
        self.assertEqual(manifest["coarse_sense_rules_sha256"], seal["coarse_sense_rules_sha256"])
        dev_hashes = {d["path"]: d["sha256"] for d in manifest["dev_corpora_used_only"]}
        self.assertEqual(dev_hashes["phase_a_corpus.jsonl"], sha256_file(CORPUS_DIR / "phase_a_corpus.jsonl"))
        self.assertEqual(dev_hashes["phase_b_tuning_corpus.jsonl"], sha256_file(CORPUS_DIR / "phase_b_tuning_corpus.jsonl"))
        self.assertEqual(dev_hashes["phase_b_tuning_corpus.jsonl"], seal["tuning_corpus_sha256"])

        # Independent cross-assertion against raw corrections_senses.tsv (+ stripped per build_cow.py L158)
        tsv = DEFAULT_UPSTREAM_DIR / "cow11" / "corrections_senses.tsv"
        if tsv.exists():
            lex = load_pwn_and_cow(DEFAULT_UPSTREAM_DIR)
            assert_no_rescued_add_leakage(rows, tsv, lex)
            # Confirm previously leaked beneficial/00064787-a is now uncovered_needs_authoring
            ben = [r for r in rows if r["lemma"] == "beneficial" and r["pos"] == "a"]
            self.assertEqual(len(ben), 1)
            self.assertEqual(ben[0]["cow_zh_glosses"], [])
            self.assertEqual(ben[0]["prescreen_bucket"], "uncovered_needs_authoring")

        # Confirm cross-POS / polysemous candidates never carry unverified cue text
        for rec in rows:
            if rec["context_status"] != "verified_monosemous_single_pos":
                self.assertEqual(rec["example_cue_text"], "", f"Unverified context leaked on {rec['lemma']}/{rec['pos']}")
                self.assertIsNone(rec["example_cue_id"])

        # Ensure license audit passes cleanly on artifacts directory (zero CC BY-SA / pinyin / forbidden sources).
        audit = audit_workspace(
            EVAL_ROOT.parents[1],
            gloss_db_dir=art,
            verify_upstream_files=False,
        )
        self.assertTrue(audit["passed"], audit["findings"])


if __name__ == "__main__":
    unittest.main()
