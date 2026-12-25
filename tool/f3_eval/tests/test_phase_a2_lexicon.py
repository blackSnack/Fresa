"""TDD tests for Layer 0 (CEFR-J + isolated Octanove) and PWN 3.0 + COW v1.1 loaders."""

from __future__ import annotations

import io
import tarfile
import tempfile
import unittest
from pathlib import Path

from f3_eval.common import DEFAULT_UPSTREAM_DIR
from f3_eval.lexicon_loader import load_layer0_table, load_pwn_and_cow


def _make_upstream_fixture(root: Path) -> None:
    (root / "cefrj15").mkdir(parents=True)
    (root / "isolated_cc_by_sa" / "octanove").mkdir(parents=True)
    (root / "pwn30").mkdir(parents=True)
    (root / "cow11").mkdir(parents=True)

    (root / "cefrj15" / "cefrj-vocabulary-profile-1.5.csv").write_text(
        "\n".join(
            [
                "headword,pos,CEFR,CoreInventory 1,CoreInventory 2,Threshold",
                "analyze/analyse,verb,B1,,,",
                "bank,noun,A1,,,",
                "cast,verb,B2,,,",
                "march,noun,B1,,,",
                "march,noun,B1,,,",
                "abandon,verb,B1,,,",
            ]
        )
        + "\n",
        encoding="utf-8",
    )
    (root / "isolated_cc_by_sa" / "octanove" / "octanove-vocabulary-profile-c1c2-1.0.csv").write_text(
        "\n".join(
            [
                "headword,pos,CEFR,notes",
                "cast,verb,C1,overlap with CEFR-J B2",
                "harbor/harbour,noun,C1,",
                "remonstrate,vern,C2,typo pos",
                "batter,,C1,empty pos",
            ]
        )
        + "\n",
        encoding="utf-8",
    )

    pwn_index_noun = (
        "  1 header\n"
        "bank n 2 1 @ 2 1 08420278 09213565\n"
        "harbor n 1 1 @ 1 0 08633957\n"
    ).encode("utf-8")
    pwn_data_noun = (
        "  1 header\n"
        "08420278 14 n 01 bank 0 000 @ 00000000 n 0000 | a financial institution\n"
        "09213565 17 n 01 bank 0 000 @ 00000000 n 0000 | sloping land beside water\n"
        "08633957 15 n 01 harbor 0 000 @ 00000000 n 0000 | a sheltered port\n"
    ).encode("utf-8")
    pwn_index_verb = (
        "  1 header\n"
        "abandon v 1 1 @ 1 1 02228031\n"
        "analyse v 1 1 @ 1 0 00644583\n"
        "analyze v 1 1 @ 1 0 00644583\n"
    ).encode("utf-8")
    pwn_data_verb = (
        "  1 header\n"
        "02228031 40 v 01 abandon 0 000 @ 00000000 v 0000 | forsake or leave behind\n"
        "00644583 31 v 02 analyze 0 analyse 0 000 @ 00000000 v 0000 | break down into components\n"
    ).encode("utf-8")
    pwn_index_adj = "  1 header\n".encode("utf-8")
    pwn_data_adj = "  1 header\n".encode("utf-8")
    pwn_index_adv = "  1 header\n".encode("utf-8")
    pwn_data_adv = "  1 header\n".encode("utf-8")

    with tarfile.open(root / "pwn30" / "WNdb-3.0.tar.gz", "w:gz") as tf:
        for name, data in [
            ("dict/index.noun", pwn_index_noun),
            ("dict/data.noun", pwn_data_noun),
            ("dict/index.verb", pwn_index_verb),
            ("dict/data.verb", pwn_data_verb),
            ("dict/index.adj", pwn_index_adj),
            ("dict/data.adj", pwn_data_adj),
            ("dict/index.adv", pwn_index_adv),
            ("dict/data.adv", pwn_data_adv),
        ]:
            ti = tarfile.TarInfo(name)
            ti.size = len(data)
            tf.addfile(ti, io.BytesIO(data))

    cow_xml = """<?xml version="1.0" encoding="UTF-8"?>
<LexicalResource>
  <Lexicon id="cow" language="cmn-Hans" version="1.1">
    <LexicalEntry id="cow-w1">
      <Lemma writtenForm="银行" partOfSpeech="n"><Pronunciation>yin2 hang2</Pronunciation></Lemma>
      <Sense id="cow-08420278-n-w1" synset="cow-08420278-n" />
    </LexicalEntry>
    <LexicalEntry id="cow-w2">
      <Lemma writtenForm="河岸" partOfSpeech="n"><Pronunciation notation="composed">he2 an4</Pronunciation></Lemma>
      <Sense id="cow-09213565-n-w2" synset="cow-09213565-n" />
    </LexicalEntry>
    <LexicalEntry id="cow-w3">
      <Lemma writtenForm="放弃" partOfSpeech="v"><Pronunciation>fang4 qi4</Pronunciation></Lemma>
      <Sense id="cow-02228031-v-w3" synset="cow-02228031-v" />
    </LexicalEntry>
    <LexicalEntry id="cow-w4">
      <Lemma writtenForm="抛弃" partOfSpeech="v"><Pronunciation>pao1 qi4</Pronunciation></Lemma>
      <Sense id="cow-02228031-v-w4" synset="cow-02228031-v" />
    </LexicalEntry>
    <LexicalEntry id="cow-w4b">
      <Lemma writtenForm="有益的" partOfSpeech="v"><Pronunciation>you3 yi4 de5</Pronunciation></Lemma>
      <Sense id="cow-02228031-v-w4b" synset="cow-02228031-v" />
    </LexicalEntry>
    <LexicalEntry id="cow-w5">
      <Lemma writtenForm="港口" partOfSpeech="n"><Pronunciation>gang3 kou3</Pronunciation></Lemma>
      <Sense id="cow-08633957-n-w5" synset="cow-08633957-n" />
    </LexicalEntry>
    <Synset id="cow-08420278-n" partOfSpeech="n" members="cow-08420278-n-w1" />
    <Synset id="cow-09213565-n" partOfSpeech="n" members="cow-09213565-n-w2" />
    <Synset id="cow-02228031-v" partOfSpeech="v" members="cow-02228031-v-w3 cow-02228031-v-w4 cow-02228031-v-w4b">
      <Definition>离开或抛弃</Definition>
    </Synset>
    <Synset id="cow-08633957-n" partOfSpeech="n" members="cow-08633957-n-w5" />
    <Synset id="cow-70100000-n" partOfSpeech="n" members="" />
  </Lexicon>
</LexicalResource>
""".encode("utf-8")
    with tarfile.open(root / "cow11" / "cow-1.1.tar.xz", "w:xz") as tf:
        ti = tarfile.TarInfo("cow/cow-1.1.xml")
        ti.size = len(cow_xml)
        tf.addfile(ti, io.BytesIO(cow_xml))

    (root / "cow11" / "corrections_senses.tsv").write_text(
        "\n".join(
            [
                "synset_id\tlemma\taction\tconfidence\treason\tsource\tdate\tnew_lemma",
                "cow-02228031-v\t抛弃\tadd\t\trescued\trescue: 2 blind opus\t2026-10-24\t",
                "cow-02228031-v\t有益+的\tadd\t\trescued\trescue: 2 blind opus\t2026-10-24\t",
                "cow-08420278-n\t旧词\tremove\t\tbad\ttriage: haiku + 2 blind opus\t2026-10-24\t",
            ]
        )
        + "\n",
        encoding="utf-8",
    )


class TestLexiconLoader(unittest.TestCase):
    def test_layer0_splits_variants_normalizes_dirty_pos_and_picks_lowest_level(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _make_upstream_fixture(root)
            layer0 = load_layer0_table(root)

            # Slash variants expanded
            self.assertEqual(layer0.level_of("analyze", "v"), "B1")
            self.assertEqual(layer0.level_of("analyse", "v"), "B1")
            self.assertEqual(layer0.level_of("harbor", "n"), "C1")
            self.assertEqual(layer0.level_of("harbour", "n"), "C1")
            # Cross-table overlap keeps lowest CEFR rank
            self.assertEqual(layer0.level_of("cast", "v"), "B2")
            self.assertEqual(layer0.stats["cross_table_overlaps"], 1)
            # Dirty Octanove POS normalized / skipped with audit note
            self.assertEqual(layer0.level_of("remonstrate", "v"), "C2")
            self.assertIsNone(layer0.level_of("batter", "n"))
            self.assertEqual(len(layer0.data_quality_notes), 2)
            # Exact duplicate logged
            self.assertEqual(layer0.stats["cefrj_duplicates"], 1)

    def test_pwn_and_cow_strip_all_pronunciations_and_flag_rescued_adds(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _make_upstream_fixture(root)
            lex = load_pwn_and_cow(root)

            # All 6 <Pronunciation> elements stripped; zero pinyin retained
            self.assertEqual(lex.stats["pronunciations_stripped"], 6)
            # PWN synsets never carry Layer 0 CEFR objective level
            abandon_ss = lex.lemma_pos_synsets[("abandon", "v")]
            self.assertEqual(abandon_ss, ["02228031-v"])
            self.assertEqual(lex.synsets["02228031-v"].objective_level, None)
            # As-released includes rescued adds (incl. '+的' normalized per build_cow.py L158); quarantine-clean excludes ALL
            self.assertEqual(lex.cow_lemmas("02228031-v", exclude_rescued=False), ["放弃", "抛弃", "有益的"])
            self.assertEqual(lex.cow_lemmas("02228031-v", exclude_rescued=True), ["放弃"])
            self.assertTrue(lex.is_rescued_sense("02228031-v", "抛弃"))
            self.assertTrue(lex.is_rescued_sense("02228031-v", "有益的"))
            self.assertEqual(lex.stats["rescued_add_plus_normalized"], 1)
            self.assertFalse(lex.is_rescued_sense("02228031-v", "放弃"))
            # Unmatched COW synset tracked
            self.assertEqual(lex.stats["cow_unmatched_pwn_synsets"], 1)

    @unittest.skipUnless(
        (DEFAULT_UPSTREAM_DIR / "cow11" / "cow-1.1.tar.xz").exists(),
        "Real upstream archives not present in clean checkout",
    )
    def test_real_upstream_archives_match_phase_a1_locked_counts(self) -> None:
        layer0 = load_layer0_table(DEFAULT_UPSTREAM_DIR)
        self.assertEqual(layer0.stats["cefrj_rows"], 7799)
        self.assertEqual(layer0.stats["octanove_rows"], 2136)
        self.assertEqual(layer0.stats["cross_table_overlaps"], 104)

        lex = load_pwn_and_cow(DEFAULT_UPSTREAM_DIR)
        self.assertEqual(lex.stats["pronunciations_stripped"], 82506)
        self.assertEqual(lex.stats["rescued_add_pairs"], 1078)
        self.assertEqual(lex.stats["rescued_add_plus_normalized"], 145)
        matched_in_xml = sum(
            1 for (sid, zh) in lex.rescued_add_pairs if zh in lex.cow_lemmas_by_synset.get(sid, ())
        )
        self.assertEqual(matched_in_xml, 1078)
        self.assertEqual(lex.stats["cow_covered_pwn_synsets_quarantine_clean"], 43751)
        self.assertEqual(lex.stats["cow_synsets_total"], 46189)
        self.assertEqual(lex.stats["cow_matched_pwn_synsets"], 44156)


if __name__ == "__main__":
    unittest.main()
