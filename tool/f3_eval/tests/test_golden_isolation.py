"""TDD tests for Phase B-1 golden set multi-corpus isolation and SHA-256 sealing (#162)."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

from f3_eval.common import normalize_match_text, sha256_file, sha256_str, word_ngrams
from f3_eval.golden_isolation import verify_golden_set_and_seal


class TestGoldenIsolation(unittest.TestCase):
    def _write_jsonl(self, path: Path, rows: list[dict]) -> None:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("\n".join(json.dumps(r) for r in rows) + "\n", encoding="utf-8")

    def _minimal_exclusions(self, path: Path, secret: str) -> None:
        norm = normalize_match_text(secret)
        path.write_text(
            json.dumps(
                {
                    "schema_version": "1.0",
                    "derived_from": {"fixture": "test"},
                    "source_text_sha256": [sha256_str("secret-block")],
                    "exact_cue_sha256": [sha256_str(secret)],
                    "normalized_cue_sha256": [sha256_str(norm)],
                    "normalized_ngram5_sha256": [sha256_str(g) for g in word_ngrams(norm, 5)],
                    "normalized_ngram8_sha256": [sha256_str(g) for g in word_ngrams(norm, 8)],
                }
            ),
            encoding="utf-8",
        )

    def _make_golden_rows(self, count: int = 300, *, text_override: str | None = None, sid: str = "gold_src") -> list[dict]:
        cats = [
            "regular",
            "inflected",
            "polysemous",
            "homograph",
            "must_reject_filler",
            "must_reject_proper_noun",
            "must_reject_abbreviation",
        ]
        rows = []
        for i in range(count):
            cat = cats[i % len(cats)]
            if cat == "must_reject_filler":
                surf = "Hmm"
                cue = f"Hmm let us inspect distinct sample number {i} quietly tonight."
                action = "must_reject"
            elif cat == "must_reject_proper_noun":
                surf = "Margaret"
                cue = f"Margaret arrived with unique parcel code {i} yesterday evening."
                action = "must_reject"
            elif cat == "must_reject_abbreviation":
                surf = "NASA"
                cue = f"NASA confirmed separate launch window entry {i} this morning."
                action = "must_reject"
            else:
                surf = "lantern"
                cue = text_override or f"The bright lantern lit unique harbor cabin {i} before dawn."
                action = "show_gloss"
            start = cue.index(surf)
            rows.append(
                {
                    "id": f"g:{i:04d}",
                    "source_id": sid,
                    "source_url": f"https://commons.wikimedia.org/wiki/TimedText:{sid}.en.srt",
                    "genre": "drama_dialogue",
                    "license": "Public domain",
                    "cue_index": i + 1,
                    "start_ms": i * 1000,
                    "end_ms": i * 1000 + 800,
                    "cue_text": cue,
                    "prev_cue_text": "",
                    "target_surface": surf,
                    "token_char_start": start,
                    "token_char_end": start + len(surf),
                    "occurrence_index_in_cue": 0,
                    "category": cat,
                    "expected_action": action,
                    "must_reject_reason": cat if action == "must_reject" else None,
                    "candidate_synset_ids": [],
                    "candidate_coarse_sense_ids": [],
                    "high_risk_for_human_review": cat in ("polysemous", "homograph") or action == "must_reject",
                    "gold_label_status": "PENDING_F3_04_HUMAN_REVIEW",
                }
            )
        return rows

    def test_catches_overlap_with_tuning_phase_a_and_blind_gold_and_seal_tamper(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            excl = root / "excl.json"
            self._minimal_exclusions(excl, "Please verify the hidden lantern beacon before midnight")
            phase_a = root / "phase_a.jsonl"
            tuning = root / "tuning.jsonl"
            self._write_jsonl(
                phase_a,
                [{"id": "a:1", "source_id": "src_a", "source_url": "https://example.org/a", "text": "Quantum particles cross the quiet laboratory hallway slowly today."}],
            )
            self._write_jsonl(
                tuning,
                [{"id": "t:1", "source_id": "src_t", "source_url": "https://example.org/t", "text": "The old captain opened the wooden map chest carefully."}],
            )
            golden = root / "golden.jsonl"
            rows = self._make_golden_rows(300)
            self._write_jsonl(golden, rows)
            seal = root / "seal.json"
            seal.write_text(
                json.dumps({"golden_set_sha256": sha256_file(golden), "occurrence_count": 300}),
                encoding="utf-8",
            )

            ok = verify_golden_set_and_seal(
                golden,
                seal_path=seal,
                blind_gold_exclusions_path=excl,
                phase_a_corpus_path=phase_a,
                tuning_corpus_path=tuning,
            )
            self.assertTrue(ok["passed"], ok)

            # Tamper with seal SHA-256 -> fails
            seal.write_text(json.dumps({"golden_set_sha256": "0" * 64, "occurrence_count": 300}), encoding="utf-8")
            bad_seal = verify_golden_set_and_seal(
                golden,
                seal_path=seal,
                blind_gold_exclusions_path=excl,
                phase_a_corpus_path=phase_a,
                tuning_corpus_path=tuning,
            )
            self.assertFalse(bad_seal["passed"])
            self.assertFalse(bad_seal["seal_hash_matches"])

            # Inject tuning source_id collision -> fails
            bad_src = self._make_golden_rows(300, sid="src_t")
            self._write_jsonl(golden, bad_src)
            seal.write_text(json.dumps({"golden_set_sha256": sha256_file(golden), "occurrence_count": 300}), encoding="utf-8")
            bad_ov = verify_golden_set_and_seal(
                golden,
                seal_path=seal,
                blind_gold_exclusions_path=excl,
                phase_a_corpus_path=phase_a,
                tuning_corpus_path=tuning,
            )
            self.assertFalse(bad_ov["passed"])
            self.assertGreater(bad_ov["vs_tuning"]["source_id_overlap"], 0)

            # Inject 8-gram overlap with Phase A -> fails
            leak_rows = self._make_golden_rows(300)
            leak_cue = "Quantum particles cross the quiet laboratory hallway slowly lantern."
            leak_rows[0]["cue_text"] = leak_cue
            leak_rows[0]["token_char_start"] = leak_cue.index("lantern")
            leak_rows[0]["token_char_end"] = leak_cue.index("lantern") + len("lantern")
            self._write_jsonl(golden, leak_rows)
            seal.write_text(json.dumps({"golden_set_sha256": sha256_file(golden), "occurrence_count": 300}), encoding="utf-8")
            bad_pa = verify_golden_set_and_seal(
                golden,
                seal_path=seal,
                blind_gold_exclusions_path=excl,
                phase_a_corpus_path=phase_a,
                tuning_corpus_path=tuning,
            )
            self.assertFalse(bad_pa["passed"])
            self.assertGreater(bad_pa["vs_phase_a"]["overlap_counts"]["normalized_ngram8_sha256"], 0)

            # Corrupt span mismatch -> fails
            span_rows = self._make_golden_rows(300)
            span_rows[1]["token_char_start"] = 0
            span_rows[1]["token_char_end"] = 3
            self._write_jsonl(golden, span_rows)
            seal.write_text(json.dumps({"golden_set_sha256": sha256_file(golden), "occurrence_count": 300}), encoding="utf-8")
            bad_span = verify_golden_set_and_seal(
                golden,
                seal_path=seal,
                blind_gold_exclusions_path=excl,
                phase_a_corpus_path=phase_a,
                tuning_corpus_path=tuning,
            )
            self.assertFalse(bad_span["passed"])
            self.assertGreater(bad_span["integrity"]["span_mismatch_count"], 0)


if __name__ == "__main__":
    unittest.main()
