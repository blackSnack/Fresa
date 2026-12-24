"""TDD tests for deterministic 50-word B1/B2 high-frequency sampling and Phase A-2 CLI."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from f3_eval.common import DEFAULT_UPSTREAM_DIR, REPO_ROOT
from f3_eval.lexicon_loader import Layer0Table, LexiconData, SynsetRecord
from f3_eval.sampling_50 import select_b1b2_sample50


def _make_sample_env() -> tuple[list[dict], Layer0Table, LexiconData]:
    layer0_entries: dict[tuple[str, str], str] = {}
    synsets: dict[str, SynsetRecord] = {}
    lemma_pos_synsets: dict[tuple[str, str], list[str]] = {}
    lemma_all_pos: dict[str, tuple[str, ...]] = {}
    cow_lemmas: dict[str, tuple[str, ...]] = {}
    cue_words: list[str] = []

    # Build 20 monosemy, 20 coarse-mergeable, 20 polysemous alphabetic B1/B2 words with descending freq.
    for i in range(20):
        suf = f"{chr(ord('a') + i)}"
        m = f"mono{suf}"
        c = f"coarse{suf}"
        p = f"poly{suf}"
        lvl = "B1" if i % 2 == 0 else "B2"
        layer0_entries[(m, "n")] = lvl
        layer0_entries[(c, "a")] = lvl
        layer0_entries[(p, "n")] = lvl

        s_m = f"1000{i:04d}-n"
        synsets[s_m] = SynsetRecord(s_m, "n", "n", f"single meaning {i}", (m,))
        lemma_pos_synsets[(m, "n")] = [s_m]
        lemma_all_pos[m] = ("n",)
        cow_lemmas[s_m] = (f"单义{i}",)

        s_c1, s_c2 = f"2000{i:04d}-a", f"2100{i:04d}-a"
        synsets[s_c1] = SynsetRecord(s_c1, "a", "a", f"same A {i}", (c,))
        synsets[s_c2] = SynsetRecord(s_c2, "a", "a", f"same B {i}", (c,))
        lemma_pos_synsets[(c, "a")] = [s_c1, s_c2]
        lemma_all_pos[c] = ("a",)
        cow_lemmas[s_c1] = (f"同释{i}", f"近义甲{i}")
        cow_lemmas[s_c2] = (f"同释{i}", f"近义乙{i}")

        s_p1, s_p2 = f"3000{i:04d}-n", f"3100{i:04d}-n"
        synsets[s_p1] = SynsetRecord(s_p1, "n", "n", f"sense X {i}", (p,))
        synsets[s_p2] = SynsetRecord(s_p2, "n", "n", f"sense Y {i}", (p,))
        lemma_pos_synsets[(p, "n")] = [s_p1, s_p2]
        lemma_all_pos[p] = ("n",)
        cow_lemmas[s_p1] = (f"义项甲{i}",)
        cow_lemmas[s_p2] = (f"义项乙{i}",)

        freq = 25 - i
        cue_words.extend([m] * freq)
        cue_words.extend([c] * freq)
        cue_words.extend([p] * freq)

    by_lemma: dict[str, dict[str, str]] = {}
    for (lm, pos), lv in layer0_entries.items():
        by_lemma.setdefault(lm, {})[pos] = lv
    layer0 = Layer0Table(
        entries=layer0_entries,
        source_by_entry={k: "cefrj-1.5" for k in layer0_entries},
        by_lemma=by_lemma,
        data_quality_notes=[],
        stats={},
    )
    lex = LexiconData(
        synsets=synsets,
        lemma_pos_synsets=lemma_pos_synsets,
        lemma_all_pos=lemma_all_pos,
        cow_lemmas_by_synset=cow_lemmas,
        cow_zh_defs_by_synset={},
        rescued_add_pairs=frozenset({("10000000-n", "单义0")}),
    )
    cues = [{"id": "s:0001", "genre": "podcast_interview", "text": " ".join(cue_words)}]
    return cues, layer0, lex


class TestSampling50(unittest.TestCase):
    def test_selects_50_deterministic_stratified_b1b2_words_with_evidence(self) -> None:
        cues, layer0, lex = _make_sample_env()
        result = select_b1b2_sample50(cues, layer0, lex)
        items = result["items"]
        self.assertEqual(len(items), 50)
        self.assertEqual(len({it["lemma"] for it in items}), 50)
        buckets = {it["bucket"] for it in items}
        self.assertEqual(buckets, {"strict_monosemy", "coarse_mergeable", "polysemous"})
        # Highest-frequency item monoa has rescued_add flagged
        mono0 = next(it for it in items if it["lemma"] == "monoa")
        self.assertTrue(mono0["has_rescued_add_sense"])
        self.assertEqual(mono0["cefr_levels"], ["B1"])
        self.assertGreater(mono0["corpus_freq"], 0)
        self.assertTrue(mono0["example_cue_ids"])
        # Repeat run produces byte-identical selection
        result2 = select_b1b2_sample50(cues, layer0, lex)
        self.assertEqual([it["lemma"] for it in items], [it["lemma"] for it in result2["items"]])

    @unittest.skipUnless(
        (DEFAULT_UPSTREAM_DIR / "cow11" / "cow-1.1.tar.xz").exists(),
        "Real upstream archives not present in clean checkout",
    )
    def test_real_phase_a2_cli_emits_valid_json_report(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            out_path = Path(td) / "phase_a2_report.json"
            env = os.environ.copy()
            env["PYTHONPATH"] = str(REPO_ROOT / "tool" / "f3_eval")
            proc = subprocess.run(
                [sys.executable, "-m", "f3_eval.phase_a2", "run", "--output", str(out_path)],
                cwd=str(REPO_ROOT),
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(proc.returncode, 0, msg=proc.stderr)
            report = json.loads(out_path.read_text(encoding="utf-8"))
            self.assertEqual(report["lexicon_stats"]["pronunciations_stripped"], 82506)
            self.assertEqual(len(report["sample_50"]["items"]), 50)
            for lvl in ("A2", "B1", "B2", "C1"):
                lvl_data = report["tier1_coverage"]["levels"][lvl]
                q = lvl_data["quarantine_clean"]["cross_pos_safe"]
                a = lvl_data["as_released"]["cross_pos_safe"]
                self.assertLessEqual(q["strict_monosemy"]["rate"], q["monosemy_plus_full_intersection"]["rate"])
                self.assertLessEqual(q["monosemy_plus_full_intersection"]["rate"], q["monosemy_plus_exact_shared"]["rate"])
                self.assertLessEqual(q["strict_monosemy"]["rate"], a["strict_monosemy"]["rate"])
                self.assertEqual(
                    lvl_data["unknown_layer0_tracked_tokens"] + lvl_data["unknown_oov_tokens"],
                    lvl_data["unknown_content_tokens"],
                )

            rep_out = Path(td) / "metrics.json"
            proc_rep = subprocess.run(
                [sys.executable, "-m", "f3_eval.phase_a2", "report", "--output", str(rep_out)],
                cwd=str(REPO_ROOT),
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(proc_rep.returncode, 0, msg=proc_rep.stderr)
            rep_json = json.loads(rep_out.read_text(encoding="utf-8"))
            adj = rep_json["sample_50_evaluation"]["summary_adjudicated_in_cue"]
            self.assertEqual(adj["total"], 50)
            self.assertIn("sample_token_weighted_pass_rate", adj)
            self.assertIn("pool_token_weighted_pass_rate_estimate", adj)
            self.assertIn(f"{adj['pass_rate']*100:.1f}%", rep_json["decision_recommendation"]["summary"])


if __name__ == "__main__":
    unittest.main()
