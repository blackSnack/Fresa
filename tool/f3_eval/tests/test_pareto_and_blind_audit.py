"""TDD tests for Pareto 3k-5k prescreen pack & 200-item random blind audit sampler (#162)."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

from f3_eval.blind_audit_200 import (
    clopper_pearson_upper_95,
    sample_blind_audit_200,
    score_blind_audit_sheet,
)
from f3_eval.pareto_prescreen import assert_no_compliance_violations


class TestParetoAndBlindAudit(unittest.TestCase):
    def test_compliance_assertion_rejects_octanove_objective_level_and_rescued_add(self) -> None:
        good = {
            "coarse_sense_id": "cs-v1:sample:n:" + "a" * 32,
            "lemma": "sample",
            "pos": "n",
            "objective_level": None,
            "review_status": "UNREVIEWED_PRESCREEN_DO_NOT_SHIP",
            "source_provenance": "pwn-3.0 + cow-1.1 (quarantine_clean, pronunciations_stripped)",
            "cow_zh_glosses": ["样本"],
        }
        assert_no_compliance_violations([good])

        for bad_patch in (
            {"objective_level": "B1"},
            {"source_provenance": "octanove-vocabulary-profile-c1c2-1.0"},
            {"rescued_add_included": True},
            {"pinyin": "yang4 ben3"},
            {"review_status": "APPROVED_FOR_SHIPPING"},
        ):
            bad = {**good, **bad_patch}
            with self.assertRaises(ValueError):
                assert_no_compliance_violations([bad])

    def test_blind_audit_200_is_deterministic_opaque_and_hint_free(self) -> None:
        pack = [
            {
                "coarse_sense_id": f"cs-v1:word{i}:n:{i:032x}",
                "lemma": f"word{i}",
                "pos": "n",
                "priority_tier": 1 if i % 2 == 0 else 4,
                "prescreen_bucket": "tier1_strict_monosemy" if i % 2 == 0 else "uncovered_needs_authoring",
                "risk_flags": ["high_risk_review"] if i % 3 == 0 else [],
                "corpus_freq": 500 - i,
                "rank": i + 1,
                "pwn_en_glosses": [f"meaning {i}"],
                "cow_zh_glosses": [f"释义{i}"],
                "example_cue_text": f"Example sentence containing word{i}.",
                "objective_level": None,
                "review_status": "UNREVIEWED_PRESCREEN_DO_NOT_SHIP",
                "source_provenance": "pwn-3.0 + cow-1.1 (quarantine_clean, pronunciations_stripped)",
            }
            for i in range(3200)
        ]

        sheet_a, key_a = sample_blind_audit_200(pack, seed=20261225)
        sheet_b, key_b = sample_blind_audit_200(pack, seed=20261225)
        self.assertEqual(sheet_a, sheet_b)
        self.assertEqual(key_a["entries"], key_b["entries"])
        self.assertEqual(len(sheet_a), 200)
        self.assertEqual(len({r["audit_id"] for r in sheet_a}), 200)
        self.assertEqual(len({e["coarse_sense_id"] for e in key_a["entries"]}), 200)

        # Ensure ZERO pre-screen hint leakage into blind reviewer worksheet
        forbidden_keys = {
            "coarse_sense_id",
            "priority_tier",
            "prescreen_bucket",
            "risk_flags",
            "corpus_freq",
            "rank",
            "source_id",
            "source_url",
        }
        for row in sheet_a:
            self.assertTrue(forbidden_keys.isdisjoint(row.keys()), row.keys())
            self.assertEqual(row["human_verdict"], "")

        # Ensure statistical disclosure of n=200 binomial 95% upper bound
        self.assertEqual(key_a["max_allowed_errors"], 2)
        self.assertEqual(key_a["max_allowed_must_reject_errors"], 0)
        self.assertGreater(clopper_pearson_upper_95(2, 200), 0.03)
        self.assertLess(clopper_pearson_upper_95(0, 200), 0.016)

        # Score CLI check
        with tempfile.TemporaryDirectory() as td:
            sp = Path(td) / "sheet.jsonl"
            kp = Path(td) / "key.json"
            completed = [{**r, "human_verdict": "ok"} for r in sheet_a]
            completed[0]["human_verdict"] = "error"
            completed[0]["error_type"] = "unnatural_gloss"
            sp.write_text("\n".join(json.dumps(r) for r in completed) + "\n", encoding="utf-8")
            kp.write_text(json.dumps(key_a), encoding="utf-8")
            res_ok = score_blind_audit_sheet(sp, kp)
            self.assertTrue(res_ok["passed_point_estimate_1pct"])
            self.assertEqual(res_ok["error_count"], 1)

            completed[1]["human_verdict"] = "error"
            completed[1]["error_type"] = "must_reject_leak"
            sp.write_text("\n".join(json.dumps(r) for r in completed) + "\n", encoding="utf-8")
            res_crit = score_blind_audit_sheet(sp, kp)
            self.assertFalse(res_crit["passed_point_estimate_1pct"])
            self.assertEqual(res_crit["must_reject_error_count"], 1)


if __name__ == "__main__":
    unittest.main()
