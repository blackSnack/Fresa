"""TDD tests for frozen CoarseSense grouping rules (#162)."""

from __future__ import annotations

import unittest

from f3_eval.coarse_sense import (
    build_coarse_senses,
    load_coarse_sense_rules,
    normalize_core_gloss,
)
from f3_eval.common import DEFAULT_UPSTREAM_DIR
from f3_eval.lexicon_loader import LexiconData, SynsetRecord, load_pwn_and_cow


class TestCoarseSenseRules(unittest.TestCase):
    def setUp(self) -> None:
        self.rules = load_coarse_sense_rules()

    def test_pos_aware_gloss_normalization_protects_lexicalized_words(self) -> None:
        # Lexicalized words ending in 的/地/了 MUST NOT be corrupted.
        self.assertEqual(normalize_core_gloss("目的", "n", self.rules), "目的")
        self.assertEqual(normalize_core_gloss("目的", "a", self.rules), "目的")
        self.assertEqual(normalize_core_gloss("打的", "v", self.rules), "打的")
        self.assertEqual(normalize_core_gloss("天地", "n", self.rules), "天地")
        self.assertEqual(normalize_core_gloss("了不起", "a", self.rules), "了不起")
        self.assertEqual(normalize_core_gloss("明了", "a", self.rules), "明了")
        self.assertEqual(normalize_core_gloss("准确的", "n", self.rules), "准确的")
        # Adjectives/adverbs strip trailing particle 的/地 when not lexicalized.
        self.assertEqual(normalize_core_gloss("准确的", "a", self.rules), "准确")
        self.assertEqual(normalize_core_gloss("轻便地", "r", self.rules), "轻便")
        # NFKC & whitespace stripped.
        self.assertEqual(normalize_core_gloss("  可信赖 的 ", "a", self.rules), "可信赖")

    def test_bank_and_run_and_cross_pos_stay_strictly_split(self) -> None:
        synsets = {
            "08420278-n": SynsetRecord("08420278-n", "n", "n", "financial institution", ("bank",), lex_filenum=14),
            "09213565-n": SynsetRecord("09213565-n", "n", "n", "sloping land beside water", ("bank",), lex_filenum=17),
            "01926311-v": SynsetRecord("01926311-v", "v", "v", "move fast on foot", ("run",), lex_filenum=38),
            "02075049-v": SynsetRecord("02075049-v", "v", "v", "flee", ("run",), lex_filenum=38),
            "02443849-v": SynsetRecord("02443849-v", "v", "v", "manage business", ("run",), lex_filenum=41),
            "00791078-n": SynsetRecord("00791078-n", "n", "n", "testing act", ("run",), lex_filenum=4),
        }
        lex = LexiconData(
            synsets=synsets,
            lemma_pos_synsets={
                ("bank", "n"): ["08420278-n", "09213565-n"],
                ("run", "v"): ["01926311-v", "02075049-v", "02443849-v"],
                ("run", "n"): ["00791078-n"],
            },
            lemma_all_pos={"bank": ("n",), "run": ("n", "v")},
            cow_lemmas_by_synset={
                "08420278-n": ("银行",),
                "09213565-n": ("河岸",),
                "01926311-v": ("跑", "跑步", "奔跑"),
                "02075049-v": ("跑", "逃脱", "逃走"),
                "02443849-v": ("管理", "营业", "营"),
                "00791078-n": ("测试", "试验"),
            },
            cow_zh_defs_by_synset={},
            rescued_add_pairs=frozenset(),
        )

        bank_cs = build_coarse_senses("bank", "n", lex, self.rules)
        self.assertEqual(len(bank_cs), 2)
        self.assertNotEqual(bank_cs[0].coarse_sense_id, bank_cs[1].coarse_sense_id)
        self.assertTrue(all(cs.objective_level is None for cs in bank_cs))
        self.assertTrue(all(cs.review_status == "PENDING_F3_04_HUMAN_REVIEW" for cs in bank_cs))

        # run/v: 跑 is blocked by generic single-char stopword, so 跑步 vs 逃走 stay split; 经营 stays split.
        run_v = build_coarse_senses("run", "v", lex, self.rules)
        self.assertEqual(len(run_v), 3)
        self.assertTrue(any("stopword_only_overlap" in cs.split_reasons for cs in run_v))
        self.assertTrue(any("lex_filenum_mismatch" in cs.split_reasons for cs in run_v))

        # run/n stays isolated from run/v
        run_n = build_coarse_senses("run", "n", lex, self.rules)
        self.assertEqual(len(run_n), 1)
        self.assertEqual(run_n[0].pos, "n")
        self.assertTrue(run_n[0].coarse_sense_id.startswith("cs-v1:run:n:"))
        self.assertGreaterEqual(len(run_n[0].coarse_sense_id.split(":")[-1]), 32)

    def test_same_domain_shared_anchor_merges_but_chaining_and_lex_filenum_mismatch_split(self) -> None:
        synsets = {
            "10000001-a": SynsetRecord("10000001-a", "a", "a", "accurate 1", ("precise",), lex_filenum=0),
            "10000002-a": SynsetRecord("10000002-a", "a", "a", "accurate 2", ("precise",), lex_filenum=0),
            "20000001-n": SynsetRecord("20000001-n", "n", "n", "sense 1", ("chain",), lex_filenum=9),
            "20000002-n": SynsetRecord("20000002-n", "n", "n", "sense 2", ("chain",), lex_filenum=9),
            "20000003-n": SynsetRecord("20000003-n", "n", "n", "sense 3", ("chain",), lex_filenum=9),
            "30000001-n": SynsetRecord("30000001-n", "n", "n", "place", ("dom",), lex_filenum=15),
            "30000002-n": SynsetRecord("30000002-n", "n", "n", "act", ("dom",), lex_filenum=4),
            "40000001-n": SynsetRecord("40000001-n", "n", "n", "cov", ("gap",), lex_filenum=10),
            "40000002-n": SynsetRecord("40000002-n", "n", "n", "uncov", ("gap",), lex_filenum=10),
        }
        lex = LexiconData(
            synsets=synsets,
            lemma_pos_synsets={
                ("precise", "a"): ["10000001-a", "10000002-a"],
                ("chain", "n"): ["20000001-n", "20000002-n", "20000003-n"],
                ("dom", "n"): ["30000001-n", "30000002-n"],
                ("gap", "n"): ["40000001-n", "40000002-n"],
            },
            lemma_all_pos={"precise": ("a",), "chain": ("n",), "dom": ("n",), "gap": ("n",)},
            cow_lemmas_by_synset={
                "10000001-a": ("准确的", "精确"),
                "10000002-a": ("准确", "精准"),
                "20000001-n": ("明确",),
                "20000002-n": ("明确", "清楚"),
                "20000003-n": ("清楚",),
                "30000001-n": ("学院",),
                "30000002-n": ("学院",),
                "40000001-n": ("样本",),
                "40000002-n": (),
            },
            cow_zh_defs_by_synset={},
            rescued_add_pairs=frozenset(),
        )

        # True merge within same lex_filenum and shared anchor "准确"
        merged = build_coarse_senses("precise", "a", lex, self.rules)
        self.assertEqual(len(merged), 1)
        self.assertEqual(merged[0].synset_ids, ("10000001-a", "10000002-a"))
        self.assertEqual(merged[0].shared_core_glosses, ("准确",))
        self.assertEqual(merged[0].merge_status, "coarse_merged")

        # Transitive chain A={明确}, B={明确,清楚}, C={清楚} must NOT collapse all 3 into 1
        chained = build_coarse_senses("chain", "n", lex, self.rules)
        self.assertGreaterEqual(len(chained), 2)
        self.assertTrue(any("transitive_chain_blocked" in cs.split_reasons for cs in chained))

        # lex_filenum mismatch blocks merge even with identical Chinese gloss
        dom_cs = build_coarse_senses("dom", "n", lex, self.rules)
        self.assertEqual(len(dom_cs), 2)
        self.assertTrue(any("lex_filenum_mismatch" in cs.split_reasons for cs in dom_cs))

        # Uncovered synset stays singleton and logs uncovered_synset
        gap_cs = build_coarse_senses("gap", "n", lex, self.rules)
        self.assertEqual(len(gap_cs), 2)
        statuses = sorted(cs.merge_status for cs in gap_cs)
        self.assertEqual(statuses, ["singleton_covered", "uncovered_needs_authoring"])
        self.assertTrue(any("uncovered_synset" in cs.split_reasons for cs in gap_cs))

    def test_rescued_add_senses_are_quarantined_out_of_coarse_senses(self) -> None:
        synsets = {
            "50000001-n": SynsetRecord("50000001-n", "n", "n", "cloud", ("nebula",), lex_filenum=17),
        }
        lex = LexiconData(
            synsets=synsets,
            lemma_pos_synsets={("nebula", "n"): ["50000001-n"]},
            lemma_all_pos={"nebula": ("n",)},
            cow_lemmas_by_synset={"50000001-n": ("星云",)},
            cow_zh_defs_by_synset={},
            rescued_add_pairs=frozenset({("50000001-n", "星云")}),
        )
        cs_list = build_coarse_senses("nebula", "n", lex, self.rules)
        self.assertEqual(len(cs_list), 1)
        self.assertEqual(cs_list[0].cow_zh_glosses, ())
        self.assertEqual(cs_list[0].merge_status, "uncovered_needs_authoring")
        self.assertEqual(cs_list[0].excluded_rescued_add_count, 1)

    @unittest.skipUnless(
        (DEFAULT_UPSTREAM_DIR / "cow11" / "cow-1.1.tar.xz").exists(),
        "Real upstream archives not present in clean checkout",
    )
    def test_real_lexicon_forbidden_merge_pairs_stay_separate(self) -> None:
        lex = load_pwn_and_cow(DEFAULT_UPSTREAM_DIR)
        for pair in self.rules["forbidden_merge_pairs"]:
            lm = pair["lemma"]
            pos = pair["pos"]
            sa = pair["synset_a"]
            sb = pair["synset_b"]
            self.assertTrue(sa in lex.synsets, f"Typo or missing PWN synset {sa} for {lm}/{pos}")
            self.assertTrue(sb in lex.synsets, f"Typo or missing PWN synset {sb} for {lm}/{pos}")
            cs_list = build_coarse_senses(lm, pos, lex, self.rules)
            sid_to_cs = {sid: cs.coarse_sense_id for cs in cs_list for sid in cs.synset_ids}
            self.assertIn(sa, sid_to_cs, f"{lm}/{pos} missing {sa}")
            self.assertIn(sb, sid_to_cs, f"{lm}/{pos} missing {sb}")
            self.assertNotEqual(
                sid_to_cs[sa],
                sid_to_cs[sb],
                f"Forbidden merge violated for {lm}/{pos}: {sa} vs {sb} ({pair['reason']})",
            )


if __name__ == "__main__":
    unittest.main()
