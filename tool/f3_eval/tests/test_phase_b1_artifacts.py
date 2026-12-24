"""End-to-end checks on committed Phase B-1 artifacts (#162)."""

from __future__ import annotations

import json
import unittest
from pathlib import Path

from f3_eval.blind_audit_200 import _FORBIDDEN_SHEET_KEYS
from f3_eval.common import CONFIG_DIR, CORPUS_DIR, EVAL_ROOT, load_json, sha256_file
from f3_eval.golden_isolation import verify_golden_set_and_seal
from f3_eval.license_audit import audit_workspace
from f3_eval.pareto_prescreen import assert_no_compliance_violations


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

        for line in golden.read_text(encoding="utf-8").splitlines():
            if not line.strip():
                continue
            row = json.loads(line)
            self.assertEqual(row["gold_label_status"], "PENDING_F3_04_HUMAN_REVIEW")
            self.assertIsNone(row["objective_level"])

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
        self.assertGreaterEqual(manifest["a2_unknown_token_coverage_rate"], 0.80)

        rows = [json.loads(l) for l in pack.read_text(encoding="utf-8").splitlines() if l.strip()]
        self.assertEqual(len(rows), manifest["selected_count"])
        assert_no_compliance_violations(rows)

        sheet_rows = [json.loads(l) for l in sheet_path.read_text(encoding="utf-8").splitlines() if l.strip()]
        self.assertEqual(len(sheet_rows), 200)
        self.assertEqual(key_doc["pack_sha256"], manifest["pack_sha256"])
        self.assertEqual(key_doc["sheet_sha256"], sha256_file(sheet_path))
        self.assertEqual(len(key_doc["entries"]), 200)
        self.assertFalse(key_doc["human_review_completed"])
        for row in sheet_rows:
            self.assertTrue(_FORBIDDEN_SHEET_KEYS.isdisjoint(row.keys()))

        # Ensure license audit passes cleanly on artifacts directory (zero CC BY-SA / pinyin / forbidden sources).
        audit = audit_workspace(
            EVAL_ROOT.parents[1],
            gloss_db_dir=art,
            verify_upstream_files=False,
        )
        self.assertTrue(audit["passed"], audit["findings"])


if __name__ == "__main__":
    unittest.main()
