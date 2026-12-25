"""Read-only loaders for locked F3 Phase A upstream sources (stdlib-only).

Strict compliance invariants:
- Layer 0 (CEFR-J v1.5 A1-B2 + isolated Octanove C1-C2 CSV) is strictly separated
  from PWN/COW synsets; lemma+POS CEFR is NEVER written to sense-level objective_level.
- All COW v1.1 <Pronunciation> elements (CC-CEDICT pinyin) are stripped during parse
  and never stored in memory.
- All 1,078 rescued `action == "add"` rows from corrections_senses.tsv are tracked
  per (synset_id, zh_lemma) so evaluation reports both as_released and quarantine_clean.
"""

from __future__ import annotations

import csv
import re
import tarfile
import xml.etree.ElementTree as ET
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

CEFR_ORDER = ("A1", "A2", "B1", "B2", "C1", "C2")
CEFR_RANK = {lvl: idx for idx, lvl in enumerate(CEFR_ORDER)}

_POS_MAP = {
    "noun": "n",
    "verb": "v",
    "be-verb": "v",
    "do-verb": "v",
    "have-verb": "v",
    "adjective": "a",
    "adverb": "r",
    "determiner": "func",
    "pronoun": "func",
    "preposition": "func",
    "conjunction": "func",
    "modal auxiliary": "func",
    "infinitive-to": "func",
    "interjection": "func",
    "number": "func",
}

_OCTANOVE_POS_FIXES = {
    "vern": "verb",
}

_PWN_FILES = (
    ("n", "dict/index.noun", "dict/data.noun"),
    ("v", "dict/index.verb", "dict/data.verb"),
    ("a", "dict/index.adj", "dict/data.adj"),
    ("r", "dict/index.adv", "dict/data.adv"),
)

_COW_ID_RE = re.compile(r"^cow-(\d{8})-([a-z])$")


@dataclass(frozen=True)
class Layer0Table:
    """Lemma+POS CEFR lookup table built from CEFR-J v1.5 and isolated Octanove v1.0."""

    entries: dict[tuple[str, str], str]
    source_by_entry: dict[tuple[str, str], str]
    by_lemma: dict[str, dict[str, str]]
    data_quality_notes: list[dict[str, str]]
    stats: dict[str, Any]

    def level_of(self, lemma: str, pos: str) -> str | None:
        return self.entries.get((lemma.casefold(), pos))

    def levels_for_lemma(self, lemma: str) -> dict[str, str]:
        return dict(self.by_lemma.get(lemma.casefold(), {}))


@dataclass(frozen=True)
class SynsetRecord:
    """PWN 3.0 synset record with optional COW v1.1 Chinese lemmas/definitions."""

    synset_id: str
    pos: str
    raw_ss_type: str
    en_gloss: str
    en_lemmas: tuple[str, ...]
    objective_level: None = None  # Frozen invariant: Layer 0 CEFR is never sense-level.
    lex_filenum: int | None = None


@dataclass(frozen=True)
class LexiconData:
    """Joined PWN 3.0 + COW v1.1 (pronunciation-stripped) read-only evaluation view."""

    synsets: dict[str, SynsetRecord]
    lemma_pos_synsets: dict[tuple[str, str], list[str]]
    lemma_all_pos: dict[str, tuple[str, ...]]
    cow_lemmas_by_synset: dict[str, tuple[str, ...]]
    cow_zh_defs_by_synset: dict[str, tuple[str, ...]]
    rescued_add_pairs: frozenset[tuple[str, str]]
    stats: dict[str, Any] = field(default_factory=dict)

    def cow_lemmas(self, synset_id: str, *, exclude_rescued: bool = False) -> list[str]:
        lemmas = self.cow_lemmas_by_synset.get(synset_id, ())
        if not exclude_rescued:
            return list(lemmas)
        return [lm for lm in lemmas if (synset_id, lm) not in self.rescued_add_pairs]

    def is_rescued_sense(self, synset_id: str, zh_lemma: str) -> bool:
        return (synset_id, zh_lemma) in self.rescued_add_pairs

    def synsets_for(self, lemma: str, pos: str) -> list[str]:
        return list(self.lemma_pos_synsets.get((lemma.casefold(), pos), ()))

    def positions_for(self, lemma: str) -> tuple[str, ...]:
        return self.lemma_all_pos.get(lemma.casefold(), ())


def _canonical_synset_key(offset: str, pos: str) -> str:
    norm_pos = "a" if pos == "s" else pos
    return f"{offset}-{norm_pos}"


def _contains_cjk(text: str) -> bool:
    return any("\u4e00" <= ch <= "\u9fff" for ch in text)


def load_layer0_table(upstream_dir: Path) -> Layer0Table:
    cefrj_path = upstream_dir / "cefrj15" / "cefrj-vocabulary-profile-1.5.csv"
    octa_path = upstream_dir / "isolated_cc_by_sa" / "octanove" / "octanove-vocabulary-profile-c1c2-1.0.csv"

    entries: dict[tuple[str, str], str] = {}
    source_by_entry: dict[tuple[str, str], str] = {}
    data_quality_notes: list[dict[str, str]] = []
    cefrj_rows = 0
    octa_rows = 0
    cefrj_dups = 0
    octa_dups = 0
    cross_overlaps = 0
    cefrj_keys: set[tuple[str, str]] = set()
    level_counts = {lvl: 0 for lvl in CEFR_ORDER}
    slash_expanded_variants = 0

    def _insert(hw_raw: str, pos_raw: str, level: str, source: str, is_octa: bool) -> None:
        nonlocal cefrj_dups, octa_dups, cross_overlaps, slash_expanded_variants
        pos_clean = pos_raw.strip().lower()
        if not pos_clean:
            data_quality_notes.append(
                {"source": source, "headword": hw_raw, "issue": "empty_pos_skipped", "raw_pos": pos_raw}
            )
            return
        if pos_clean in _OCTANOVE_POS_FIXES:
            fixed = _OCTANOVE_POS_FIXES[pos_clean]
            data_quality_notes.append(
                {
                    "source": source,
                    "headword": hw_raw,
                    "issue": "typo_pos_normalized",
                    "raw_pos": pos_raw,
                    "normalized_pos": fixed,
                }
            )
            pos_clean = fixed
        mapped_pos = _POS_MAP.get(pos_clean)
        if mapped_pos is None:
            data_quality_notes.append(
                {"source": source, "headword": hw_raw, "issue": "unknown_pos_skipped", "raw_pos": pos_raw}
            )
            return
        if level not in CEFR_RANK:
            data_quality_notes.append(
                {"source": source, "headword": hw_raw, "issue": "unknown_cefr_skipped", "raw_level": level}
            )
            return

        parts = [p.strip() for p in hw_raw.split("/") if p.strip()]
        if len(parts) > 1:
            slash_expanded_variants += len(parts) - 1

        for part in parts:
            key = (part.casefold(), mapped_pos)
            if not is_octa:
                if key in entries:
                    cefrj_dups += 1
                    if CEFR_RANK[level] < CEFR_RANK[entries[key]]:
                        entries[key] = level
                else:
                    entries[key] = level
                    source_by_entry[key] = source
                cefrj_keys.add(key)
            else:
                if key in cefrj_keys:
                    cross_overlaps += 1
                elif key in entries:
                    octa_dups += 1
                if key not in entries or CEFR_RANK[level] < CEFR_RANK[entries[key]]:
                    entries[key] = level
                    source_by_entry[key] = source

    with cefrj_path.open("r", encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f):
            cefrj_rows += 1
            lvl = row["CEFR"].strip().upper()
            if lvl in level_counts:
                level_counts[lvl] += 1
            _insert(row["headword"], row["pos"], lvl, "cefrj-1.5", is_octa=False)

    with octa_path.open("r", encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f):
            octa_rows += 1
            lvl = row["CEFR"].strip().upper()
            if lvl in level_counts:
                level_counts[lvl] += 1
            _insert(row["headword"], row["pos"], lvl, "octanove-1.0-cc-by-sa", is_octa=True)

    by_lemma: dict[str, dict[str, str]] = {}
    for (lemma, pos), lvl in entries.items():
        by_lemma.setdefault(lemma, {})[pos] = lvl

    final_level_counts = {lvl: 0 for lvl in CEFR_ORDER}
    for lvl in entries.values():
        final_level_counts[lvl] += 1

    return Layer0Table(
        entries=entries,
        source_by_entry=source_by_entry,
        by_lemma=by_lemma,
        data_quality_notes=data_quality_notes,
        stats={
            "cefrj_rows": cefrj_rows,
            "octanove_rows": octa_rows,
            "raw_row_levels": level_counts,
            "normalized_entries": len(entries),
            "normalized_entry_levels": final_level_counts,
            "unique_lemmas": len(by_lemma),
            "slash_expanded_variants": slash_expanded_variants,
            "cefrj_duplicates": cefrj_dups,
            "octanove_duplicates": octa_dups,
            "cross_table_overlaps": cross_overlaps,
            "data_quality_note_count": len(data_quality_notes),
            "overlap_policy": "lowest_cefr_rank_wins",
        },
    )


def normalize_cow_add_lemma(raw_lemma: str) -> str:
    """Normalize a corrections/senses.tsv `add` lemma matching bond-lab/cow scripts/build_cow.py L156-158.

    Upstream commit 75d76e52c80895052e181ee22859c405474015ff strips '+' markers (e.g.
    `有益+的` -> `有益的`, `稀少+地` -> `稀少地`) when inserting rescued entries into cow-1.1.xml.
    """
    return raw_lemma.strip().replace("+", "")


def _load_rescued_add_pairs(corrections_tsv: Path) -> tuple[frozenset[tuple[str, str]], int, int]:
    rescued: set[tuple[str, str]] = set()
    add_rows = 0
    plus_normalized_rows = 0
    with corrections_tsv.open("r", encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f, delimiter="\t"):
            if row.get("action") != "add":
                continue
            add_rows += 1
            raw_sid = row.get("synset_id", "").strip()
            raw_lemma = (row.get("lemma") or "").strip()
            if "+" in raw_lemma:
                plus_normalized_rows += 1
            lemma = normalize_cow_add_lemma(raw_lemma)
            m = _COW_ID_RE.match(raw_sid)
            if m and lemma:
                rescued.add((_canonical_synset_key(m.group(1), m.group(2)), lemma))
    return frozenset(rescued), add_rows, plus_normalized_rows


def _parse_pwn_archive(pwn_tar: Path) -> tuple[dict[str, SynsetRecord], dict[tuple[str, str], list[str]]]:
    synsets: dict[str, SynsetRecord] = {}
    lemma_pos_synsets: dict[tuple[str, str], list[str]] = {}

    with tarfile.open(pwn_tar, "r:gz") as tf:
        for pos, index_name, data_name in _PWN_FILES:
            data_member = tf.extractfile(data_name)
            if data_member is None:
                raise FileNotFoundError(f"Missing PWN archive member: {data_name}")
            for raw_line in data_member.read().decode("utf-8", errors="replace").splitlines():
                if not raw_line or raw_line.startswith(" "):
                    continue
                head, _, gloss = raw_line.partition(" | ")
                parts = head.split()
                if len(parts) < 5:
                    continue
                offset = parts[0]
                lex_filenum = int(parts[1])
                ss_type = parts[2]
                w_cnt = int(parts[3], 16)
                words: list[str] = []
                idx = 4
                for _ in range(w_cnt):
                    if idx >= len(parts):
                        break
                    words.append(parts[idx].replace("_", " "))
                    idx += 2
                skey = _canonical_synset_key(offset, pos)
                synsets[skey] = SynsetRecord(
                    synset_id=skey,
                    pos=pos,
                    raw_ss_type=ss_type,
                    en_gloss=gloss.strip(),
                    en_lemmas=tuple(words),
                    lex_filenum=lex_filenum,
                )

            idx_member = tf.extractfile(index_name)
            if idx_member is None:
                raise FileNotFoundError(f"Missing PWN archive member: {index_name}")
            for raw_line in idx_member.read().decode("utf-8", errors="replace").splitlines():
                if not raw_line or raw_line.startswith(" "):
                    continue
                parts = raw_line.split()
                if len(parts) < 6:
                    continue
                lemma = parts[0].replace("_", " ").casefold()
                synset_cnt = int(parts[2])
                p_cnt = int(parts[3])
                offsets_start = 4 + p_cnt + 2
                offsets = parts[offsets_start : offsets_start + synset_cnt]
                skeys = [_canonical_synset_key(off, pos) for off in offsets if _canonical_synset_key(off, pos) in synsets]
                if skeys:
                    lemma_pos_synsets[(lemma, pos)] = skeys

    return synsets, lemma_pos_synsets


def _parse_cow_archive(
    cow_tar: Path,
    pwn_synsets: dict[str, SynsetRecord],
) -> tuple[dict[str, tuple[str, ...]], dict[str, tuple[str, ...]], dict[str, int]]:
    pronunciations_stripped = 0
    cow_synsets_total = 0
    cow_matched_pwn = 0
    cow_unmatched_pwn = 0
    sense_count = 0
    defs_zh = 0
    defs_en = 0

    lemmas_by_synset: dict[str, list[str]] = {}
    defs_by_synset: dict[str, list[str]] = {}
    seen_lemma_per_synset: dict[str, set[str]] = {}

    with tarfile.open(cow_tar, "r:xz") as tf:
        xml_stream = tf.extractfile("cow/cow-1.1.xml")
        if xml_stream is None:
            raise FileNotFoundError("Missing COW archive member: cow/cow-1.1.xml")
        for _event, elem in ET.iterparse(xml_stream, events=("end",)):
            tag = elem.tag
            if tag == "Pronunciation":
                # Drop CC-CEDICT pinyin immediately; never copy into any structure.
                pronunciations_stripped += 1
                elem.clear()
            elif tag == "LexicalEntry":
                lemma_el = elem.find("Lemma")
                written = lemma_el.attrib.get("writtenForm", "").strip() if lemma_el is not None else ""
                if written:
                    for sense_el in elem.findall("Sense"):
                        sense_count += 1
                        raw_sid = sense_el.attrib.get("synset", "").strip()
                        m = _COW_ID_RE.match(raw_sid)
                        if not m:
                            continue
                        skey = _canonical_synset_key(m.group(1), m.group(2))
                        seen = seen_lemma_per_synset.setdefault(skey, set())
                        if written not in seen:
                            seen.add(written)
                            lemmas_by_synset.setdefault(skey, []).append(written)
                elem.clear()
            elif tag == "Synset":
                cow_synsets_total += 1
                raw_sid = elem.attrib.get("id", "").strip()
                m = _COW_ID_RE.match(raw_sid)
                skey = _canonical_synset_key(m.group(1), m.group(2)) if m else None
                if skey is not None and skey in pwn_synsets:
                    cow_matched_pwn += 1
                else:
                    cow_unmatched_pwn += 1
                for def_el in elem.findall("Definition"):
                    dtext = (def_el.text or "").strip()
                    if not dtext:
                        continue
                    if _contains_cjk(dtext):
                        defs_zh += 1
                        if skey is not None:
                            defs_by_synset.setdefault(skey, []).append(dtext)
                    else:
                        defs_en += 1
                elem.clear()

    return (
        {k: tuple(v) for k, v in lemmas_by_synset.items()},
        {k: tuple(v) for k, v in defs_by_synset.items()},
        {
            "cow_synsets_total": cow_synsets_total,
            "cow_matched_pwn_synsets": cow_matched_pwn,
            "cow_unmatched_pwn_synsets": cow_unmatched_pwn,
            "cow_senses_total": sense_count,
            "cow_defs_zh": defs_zh,
            "cow_defs_en": defs_en,
            "pronunciations_stripped": pronunciations_stripped,
        },
    )


def load_pwn_and_cow(upstream_dir: Path) -> LexiconData:
    pwn_tar = upstream_dir / "pwn30" / "WNdb-3.0.tar.gz"
    cow_tar = upstream_dir / "cow11" / "cow-1.1.tar.xz"
    corrections_tsv = upstream_dir / "cow11" / "corrections_senses.tsv"

    synsets, lemma_pos_synsets = _parse_pwn_archive(pwn_tar)
    cow_lemmas_map, cow_defs_map, cow_stats = _parse_cow_archive(cow_tar, synsets)
    rescued_pairs, add_rows, plus_normalized_rows = _load_rescued_add_pairs(corrections_tsv)

    lemma_all_pos_mut: dict[str, set[str]] = {}
    for (lemma, pos) in lemma_pos_synsets:
        lemma_all_pos_mut.setdefault(lemma, set()).add(pos)
    lemma_all_pos = {lm: tuple(sorted(poss)) for lm, poss in lemma_all_pos_mut.items()}

    cow_covered_pwn_synsets = sum(1 for sk in synsets if cow_lemmas_map.get(sk))
    cow_covered_pwn_quarantine_clean = sum(
        1 for sk in synsets if any((sk, lm) not in rescued_pairs for lm in cow_lemmas_map.get(sk, ()))
    )

    stats = {
        "pwn_synsets_total": len(synsets),
        "pwn_lemma_pos_entries": len(lemma_pos_synsets),
        "pwn_unique_lemmas": len(lemma_all_pos),
        "cow_covered_pwn_synsets_as_released": cow_covered_pwn_synsets,
        "cow_covered_pwn_synsets_quarantine_clean": cow_covered_pwn_quarantine_clean,
        "rescued_add_rows": add_rows,
        "rescued_add_pairs": len(rescued_pairs),
        "rescued_add_plus_normalized": plus_normalized_rows,
        **cow_stats,
    }

    return LexiconData(
        synsets=synsets,
        lemma_pos_synsets=lemma_pos_synsets,
        lemma_all_pos=lemma_all_pos,
        cow_lemmas_by_synset=cow_lemmas_map,
        cow_zh_defs_by_synset=cow_defs_map,
        rescued_add_pairs=rescued_pairs,
        stats=stats,
    )
