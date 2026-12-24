"""TDD tests for zero-model morphology, conservative coarse-sense merging, and Tier-1 coverage."""

from __future__ import annotations

import unittest

from f3_eval.lexicon_loader import Layer0Table, LexiconData, SynsetRecord
from f3_eval.morphology import candidate_lemmas, classify_and_expand_token, merge_coarse_senses
from f3_eval.tier1_coverage import FRENCH_MOJIBAKE_CUE_IDS, measure_tier1_coverage


class TestMorphologyAndCoarseMerge(unittest.TestCase):
    def test_contractions_and_fillers_are_classified_cleanly(self) -> None:
        self.assertEqual(classify_and_expand_token("don't"), ("contraction", ["do", "not"]))
        self.assertEqual(classify_and_expand_token("won't"), ("contraction", ["will", "not"]))
        self.assertEqual(classify_and_expand_token("can't"), ("contraction", ["can", "not"]))
        self.assertEqual(classify_and_expand_token("I'm"), ("contraction", ["i", "am"]))
        self.assertEqual(classify_and_expand_token("it's"), ("contraction", ["it", "'s"]))
        self.assertEqual(classify_and_expand_token("you've"), ("contraction", ["you", "have"]))
        self.assertEqual(classify_and_expand_token("hmm"), ("filler", []))
        self.assertEqual(classify_and_expand_token("abandon"), ("word", ["abandon"]))

    def test_deterministic_lemmatizer_recovers_common_inflections_and_irregulars(self) -> None:
        vocab = {
            "abandon",
            "city",
            "run",
            "go",
            "good",
            "study",
            "make",
            "box",
            "stop",
            "knife",
            "analyse",
            "analyze",
            "car",
        }
        known = lambda w: w in vocab
        self.assertIn("abandon", candidate_lemmas("abandoned", known))
        self.assertIn("city", candidate_lemmas("cities", known))
        self.assertIn("run", candidate_lemmas("running", known))
        self.assertIn("go", candidate_lemmas("went", known))
        self.assertIn("good", candidate_lemmas("better", known))
        self.assertIn("study", candidate_lemmas("studies", known))
        self.assertIn("make", candidate_lemmas("making", known))
        self.assertIn("box", candidate_lemmas("boxes", known))
        self.assertIn("stop", candidate_lemmas("stopped", known))
        self.assertIn("knife", candidate_lemmas("knives", known))
        self.assertIn("car", candidate_lemmas("cars", known))

    def test_coarse_merge_splits_bank_fails_closed_on_uncovered_and_blocks_stopwords_and_chaining(self) -> None:
        # 1. bank: distinct senses stay split
        bank_res = merge_coarse_senses(
            ["s1", "s2"],
            {"s1": ["银行"], "s2": ["河岸"]},
        )
        self.assertTrue(bank_res.all_synsets_covered)
        self.assertEqual(bank_res.exact_shared_cluster_count, 2)
        self.assertFalse(bank_res.full_intersection_is_one)

        # 2. uncovered synset fails closed even if covered synsets share gloss
        uncov_res = merge_coarse_senses(
            ["s1", "s2", "s3"],
            {"s1": ["放弃"], "s2": ["放弃"], "s3": []},
        )
        self.assertFalse(uncov_res.all_synsets_covered)
        self.assertFalse(uncov_res.full_intersection_is_one)
        self.assertNotEqual(uncov_res.exact_shared_cluster_count, 1)

        # 3. true same-gloss synsets merge cleanly under both rules
        same_res = merge_coarse_senses(
            ["s1", "s2"],
            {"s1": ["漂亮的", "美丽"], "s2": ["美丽", "好看"]},
        )
        self.assertTrue(same_res.all_synsets_covered)
        self.assertEqual(same_res.exact_shared_cluster_count, 1)
        self.assertTrue(same_res.full_intersection_is_one)
        self.assertEqual(same_res.shared_core_glosses, ("美丽",))

        # 4. generic single-char stopword does NOT merge unrelated synsets
        stop_res = merge_coarse_senses(
            ["s1", "s2"],
            {"s1": ["打", "殴打"], "s2": ["打", "拨打"]},
        )
        self.assertEqual(stop_res.exact_shared_cluster_count, 2)
        self.assertFalse(stop_res.full_intersection_is_one)

        # 5. transitive chain merges under exact_shared but NOT under full_intersection
        chain_res = merge_coarse_senses(
            ["s1", "s2", "s3"],
            {"s1": ["明确"], "s2": ["明确", "清楚"], "s3": ["清楚"]},
        )
        self.assertEqual(chain_res.exact_shared_cluster_count, 1)
        self.assertFalse(chain_res.full_intersection_is_one)

        # 6. adj/adv trailing 的/地 normalized for exact match
        adj_res = merge_coarse_senses(
            ["s1", "s2"],
            {"s1": ["准确的"], "s2": ["准确"]},
        )
        self.assertTrue(adj_res.full_intersection_is_one)
        self.assertEqual(adj_res.exact_shared_cluster_count, 1)


class TestTier1Coverage(unittest.TestCase):
    def test_synthetic_corpus_respects_exclusions_and_exact_coverage_math(self) -> None:
        layer0_entries = {
            ("i", "func"): "A1",
            ("do", "v"): "A1",
            ("not", "r"): "A1",
            ("the", "func"): "A1",
            ("see", "v"): "A1",
            ("solitary", "a"): "B2",   # strict monosemy (covered)
            ("precise", "a"): "B1",    # coarse mergeable (2 synsets sharing 准确)
            ("bank", "n"): "B1",       # polysemous (银行 vs 河岸)
            ("nebula", "n"): "C2",     # strict monosemy with rescued add only
            ("while", "func"): "A1",   # conjunction A1 -> known at A2 under any-POS Layer 0
            ("while", "n"): "B1",      # noun B1 -> stays in all-POS strict denominator
        }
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
        synsets = {
            "00000001-a": SynsetRecord("00000001-a", "a", "a", "single", ("solitary",)),
            "00000002-a": SynsetRecord("00000002-a", "a", "a", "exact 1", ("precise",)),
            "00000003-a": SynsetRecord("00000003-a", "a", "a", "exact 2", ("precise",)),
            "00000004-n": SynsetRecord("00000004-n", "n", "n", "money place", ("bank",)),
            "00000005-n": SynsetRecord("00000005-n", "n", "n", "river side", ("bank",)),
            "00000006-n": SynsetRecord("00000006-n", "n", "n", "cloud of gas", ("nebula",)),
            "00000007-v": SynsetRecord("00000007-v", "v", "v", "act", ("do",)),
        }
        lemma_pos_synsets = {
            ("solitary", "a"): ["00000001-a"],
            ("precise", "a"): ["00000002-a", "00000003-a"],
            ("bank", "n"): ["00000004-n", "00000005-n"],
            ("nebula", "n"): ["00000006-n"],
            ("do", "v"): ["00000007-v"],
        }
        lex = LexiconData(
            synsets=synsets,
            lemma_pos_synsets=lemma_pos_synsets,
            lemma_all_pos={
                "solitary": ("a",),
                "precise": ("a",),
                "bank": ("n",),
                "nebula": ("n",),
                "do": ("v",),
            },
            cow_lemmas_by_synset={
                "00000001-a": ("孤独的",),
                "00000002-a": ("准确的",),
                "00000003-a": ("准确",),
                "00000004-n": ("银行",),
                "00000005-n": ("河岸",),
                "00000006-n": ("星云",),
                "00000007-v": ("做",),
            },
            cow_zh_defs_by_synset={},
            rescued_add_pairs=frozenset({("00000006-n", "星云")}),
        )
        cues = [
            {
                "id": next(iter(FRENCH_MOJIBAKE_CUE_IDS)),
                "genre": "drama_dialogue",
                "text": "Vas jouer, mon chÈri.",
            },
            {
                "id": "test:0001",
                "genre": "science_talk",
                "text": "I don't see the solitary precise bank nebula while.",
            },
        ]

        report = measure_tier1_coverage(cues, layer0, lex)
        self.assertEqual(report["corpus_summary"]["excluded_french_mojibake_cues"], 1)
        a2 = report["levels"]["A2"]
        # Unknown tokens at A2 under any-POS Layer 0: solitary (B2), precise (B1), bank (B1), nebula (C2) => 4 tokens
        # ("while" is skipped because Layer 0 has while+func=A1 <= A2!)
        self.assertEqual(a2["unknown_content_tokens"], 4)
        self.assertEqual(a2["unknown_all_pos_extra_mixed_pos_tokens"], 1)
        # as_released: monosemy = 2/4 (solitary, nebula); +full_intersection = 3/4 (+precise)
        as_rel = a2["as_released"]["cross_pos_safe"]
        self.assertEqual(as_rel["strict_monosemy"]["count"], 2)
        self.assertEqual(as_rel["monosemy_plus_full_intersection"]["count"], 3)
        self.assertAlmostEqual(as_rel["strict_monosemy"]["rate"], 0.5)
        self.assertAlmostEqual(as_rel["monosemy_plus_full_intersection"]["rate"], 0.75)
        # quarantine_clean: nebula loses its only rescued COW lemma => monosemy = 1/4, +merge = 2/4
        q_clean = a2["quarantine_clean"]["cross_pos_safe"]
        self.assertEqual(q_clean["strict_monosemy"]["count"], 1)
        self.assertEqual(q_clean["monosemy_plus_full_intersection"]["count"], 2)

    def test_mid_cue_sentence_initial_capital_is_not_dropped_as_proper_noun(self) -> None:
        layer0 = Layer0Table(entries={}, source_by_entry={}, by_lemma={}, data_quality_notes=[], stats={})
        lex = LexiconData(
            synsets={"00000001-n": SynsetRecord("00000001-n", "n", "n", "study of stars", ("astrophysics",))},
            lemma_pos_synsets={("astrophysics", "n"): ["00000001-n"]},
            lemma_all_pos={"astrophysics": ("n",)},
            cow_lemmas_by_synset={"00000001-n": ("天体物理学",)},
            cow_zh_defs_by_synset={},
            rescued_add_pairs=frozenset(),
        )
        cues = [
            {
                "id": "sent:0001",
                "genre": "science_talk",
                "text": "Done. Astrophysics in Paris.",
            }
        ]
        report = measure_tier1_coverage(cues, layer0, lex)
        # "Astrophysics" starts a new sentence -> kept! "Paris" is mid-sentence capitalized -> skipped!
        self.assertEqual(report["corpus_summary"]["proper_noun_candidate_tokens_skipped"], 1)
        self.assertEqual(report["levels"]["A2"]["unknown_content_tokens"], 2)  # done + astrophysics


if __name__ == "__main__":
    unittest.main()
