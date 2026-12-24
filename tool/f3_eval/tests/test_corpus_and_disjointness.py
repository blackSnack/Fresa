import json
import tempfile
import unittest
from pathlib import Path

from f3_eval.common import normalize_match_text, sha256_str, word_ngrams
from f3_eval.corpus_builder import parse_nasa_transcript_cues, parse_srt_cues, verify_corpus_metrics
from f3_eval.disjointness import check_disjointness


EVAL_ROOT = Path(__file__).resolve().parents[1]
CORPUS_PATH = EVAL_ROOT / "corpus" / "phase_a_corpus.jsonl"
CORPUS_SOURCES_PATH = EVAL_ROOT / "config" / "corpus_sources.json"
EXCLUSIONS_PATH = EVAL_ROOT / "config" / "stage295_blind_gold_exclusions.json"


class TestCorpusAndDisjointness(unittest.TestCase):
    def test_parse_srt_strips_tags_sdh_and_normalizes_curly_apostrophes(self) -> None:
        raw_srt = (
            "1\r\n"
            "00:00:01,000 --> 00:00:03,000\r\n"
            "<i>[laughter]</i> I\u2019m sure we don\u2019t know!\r\n"
            "\r\n"
            "2\r\n"
            "00:00:03,500 --> 00:00:05,000\r\n"
            "(sighs) \u266a\r\n"
            "\r\n"
            "3\r\n"
            "00:00:05,500 --> 00:00:07,000\r\n"
            "Wait \u2014 listen to me. \u266bMUSIC\u266b\r\n"
        )
        cues = parse_srt_cues(raw_srt)
        self.assertEqual(len(cues), 2)
        self.assertEqual(cues[0]["start_ms"], 1000)
        self.assertEqual(cues[0]["end_ms"], 3000)
        self.assertEqual(cues[0]["text"], "I'm sure we don't know!")
        self.assertEqual(cues[0]["token_count"], 5)
        self.assertEqual(cues[1]["text"], "Wait — listen to me.")
        self.assertEqual(cues[1]["token_count"], 4)

    def test_parse_nasa_transcript_cues_splits_sentences_and_skips_speaker_labels(self) -> None:
        raw_html = (
            "<article><p><strong>Transcript</strong></p>"
            "<p><strong>Host</strong></p>"
            "<p>Welcome aboard. We\u2019re testing deep space radio today.</p>"
            "<p>This episode was recorded in Houston.</p></article>"
        )
        cues = parse_nasa_transcript_cues(raw_html)
        self.assertEqual([c["text"] for c in cues], ["Welcome aboard.", "We're testing deep space radio today."])
        self.assertIsNone(cues[0]["start_ms"])
        self.assertEqual([c["token_count"] for c in cues], [2, 6])

    def test_disjointness_catches_exact_normalized_and_8gram_overlap(self) -> None:
        secret_cue = "Please verify the harbor beacon before midnight tonight"
        norm_secret = normalize_match_text(secret_cue)
        exclusions = {
            "schema_version": "1.0",
            "derived_from": {"fixture_name": "synthetic_test"},
            "counts": {},
            "frozen_file_sha256": [],
            "source_text_sha256": [sha256_str("src-secret-block")],
            "exact_cue_sha256": [sha256_str(secret_cue)],
            "normalized_cue_sha256": [sha256_str(norm_secret)],
            "normalized_ngram5_sha256": [sha256_str(g) for g in word_ngrams(norm_secret, 5)],
            "normalized_ngram8_sha256": [sha256_str(g) for g in word_ngrams(norm_secret, 8)],
        }
        with tempfile.TemporaryDirectory() as td:
            excl_p = Path(td) / "excl.json"
            excl_p.write_text(json.dumps(exclusions), encoding="utf-8")

            # Clean corpus passes
            clean_p = Path(td) / "clean.jsonl"
            clean_p.write_text(
                json.dumps({"source_id": "s1", "genre": "drama_dialogue", "text": "We walked down the sunny street toward the bakery."}) + "\n",
                encoding="utf-8",
            )
            res_clean = check_disjointness(clean_p, excl_p)
            self.assertTrue(res_clean["passed"], res_clean)

            # Punctuation/case-altered exact cue must fail
            dup_p = Path(td) / "dup.jsonl"
            dup_p.write_text(
                json.dumps({"source_id": "s1", "genre": "drama_dialogue", "text": "please verify the harbor beacon before midnight tonight!"}) + "\n",
                encoding="utf-8",
            )
            res_dup = check_disjointness(dup_p, excl_p)
            self.assertFalse(res_dup["passed"])
            self.assertGreater(res_dup["overlap_counts"]["normalized_cue_sha256"], 0)

            # Embedded 8-gram inside a longer sentence must fail
            ng_p = Path(td) / "ng.jsonl"
            ng_p.write_text(
                json.dumps({"source_id": "s1", "genre": "science_talk", "text": "Captain said please verify the harbor beacon before midnight tonight then smiled."}) + "\n",
                encoding="utf-8",
            )
            res_ng = check_disjointness(ng_p, excl_p)
            self.assertFalse(res_ng["passed"])
            self.assertGreater(res_ng["overlap_counts"]["normalized_ngram8_sha256"], 0)

            # 8-gram split across three short cues in the same source must fail
            split_p = Path(td) / "split.jsonl"
            split_p.write_text(
                json.dumps({"source_id": "s1", "genre": "drama_dialogue", "text": "Please verify"}) + "\n"
                + json.dumps({"source_id": "s1", "genre": "drama_dialogue", "text": "the harbor beacon"}) + "\n"
                + json.dumps({"source_id": "s1", "genre": "drama_dialogue", "text": "before midnight tonight"}) + "\n",
                encoding="utf-8",
            )
            res_split = check_disjointness(split_p, excl_p)
            self.assertFalse(res_split["passed"])
            self.assertGreater(res_split["overlap_counts"]["normalized_ngram8_sha256"], 0)

    def test_committed_phase_a_corpus_meets_budget_genres_and_zero_overlap(self) -> None:
        self.assertTrue(CORPUS_PATH.exists(), f"Missing {CORPUS_PATH}")
        metrics = verify_corpus_metrics(CORPUS_PATH, CORPUS_SOURCES_PATH)
        self.assertTrue(metrics["passed"], metrics)
        self.assertGreaterEqual(metrics["total_tokens"], 30000)
        self.assertLessEqual(metrics["total_tokens"], 50000)
        self.assertEqual(
            set(metrics["by_genre"].keys()),
            {"drama_dialogue", "podcast_interview", "science_talk"},
        )
        for genre, stats in metrics["by_genre"].items():
            self.assertGreaterEqual(stats["tokens"], 5000, genre)

        disjoint = check_disjointness(CORPUS_PATH, EXCLUSIONS_PATH)
        self.assertTrue(disjoint["passed"], disjoint)
        self.assertEqual(disjoint["overlap_counts"]["exact_cue_sha256"], 0)
        self.assertEqual(disjoint["overlap_counts"]["normalized_cue_sha256"], 0)
        self.assertEqual(disjoint["overlap_counts"]["source_text_sha256"], 0)
        self.assertEqual(disjoint["overlap_counts"]["normalized_ngram8_sha256"], 0)


if __name__ == "__main__":
    unittest.main()
