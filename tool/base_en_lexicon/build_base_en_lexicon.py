#!/usr/bin/env python3
"""Deterministic builder for the Echo Speak standalone Base English Lexicon pack.

Strictly permissive SQLite payload (NO CC BY-SA data merged into SQLite):
  - Princeton WordNet 3.0 (WordNet License): headwords, POS, definitions, multi-senses, examples
  - Chinese Open Wordnet (COW) v1.1 (WordNet-style permissive): Chinese glosses ONLY
      * ALL <Pronunciation> (CC-CEDICT pinyin) elements stripped
      * ALL 1,078 rescued senses from corrections/senses.tsv (action=='add') excluded
  - CEFR-J Vocabulary Profile v1.5 (free for commercial w/ attribution): A1-B2 lemma reference
  - CMUdict (BSD-2-Clause): US pronunciation converted from ARPAbet to IPA
  - Britfone v3.0.1 (MIT): UK (RP) IPA pronunciation
  - Minimal closed-class English function words table (public grammar facts)

Octanove C1/C2 v1.0 (CC BY-SA 4.0) is NEVER merged into en_base_lexicon.sqlite.
It is copied verbatim strictly to:
  <pack_dir>/isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import re
import shutil
import sqlite3
import tarfile
import xml.etree.ElementTree as ET
from collections import defaultdict
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[2]
UPSTREAM_F3 = REPO_ROOT / "build" / "f3_eval" / "upstream"
UPSTREAM_BASE = REPO_ROOT / "build" / "f3_eval" / "upstream_base_en"

DEFAULT_APP_DICT_DIR = REPO_ROOT / "apps" / "echo_app" / "assets" / "dict"
DEFAULT_PACK_DIR = REPO_ROOT / "build" / "packs" / "en-base-lexicon-v1.0.0"

PACK_ID = "echo-en-base-lexicon-v1"
PACK_VERSION = "1.0.0"

LEVEL_RANK = {"A1": 0, "A2": 1, "B1": 2, "B2": 3, "C1": 4, "C2": 5}
POS_LABELS = {"n": "n.", "v": "v.", "a": "adj.", "s": "adj.", "r": "adv."}

# Standard CMUdict ARPAbet -> General American IPA mapping.
ARPABET_TO_IPA = {
    "AA": "ɑ",
    "AE": "æ",
    "AH": "ʌ",
    "AO": "ɔ",
    "AW": "aʊ",
    "AY": "aɪ",
    "B": "b",
    "CH": "tʃ",
    "D": "d",
    "DH": "ð",
    "EH": "ɛ",
    "ER": "ɝ",
    "EY": "eɪ",
    "F": "f",
    "G": "ɡ",
    "HH": "h",
    "IH": "ɪ",
    "IY": "i",
    "JH": "dʒ",
    "K": "k",
    "L": "l",
    "M": "m",
    "N": "n",
    "NG": "ŋ",
    "OW": "oʊ",
    "OY": "ɔɪ",
    "P": "p",
    "R": "r",
    "S": "s",
    "SH": "ʃ",
    "T": "t",
    "TH": "θ",
    "UH": "ʊ",
    "UW": "u",
    "V": "v",
    "W": "w",
    "Y": "j",
    "Z": "z",
    "ZH": "ʒ",
}

VOWEL_ARPA = {
    "AA", "AE", "AH", "AO", "AW", "AY",
    "EH", "ER", "EY", "IH", "IY", "OW", "OY", "UH", "UW",
}

# Permissible English syllable onset clusters (in ARPAbet) for Maximal Onset
# stress placement so primary/secondary stress marks precede the syllable onset
# (e.g. hello -> /həˈloʊ/, computer -> /kəmˈpjutɚ/).
VALID_ONSETS_2 = {
    ("P", "R"), ("T", "R"), ("K", "R"), ("B", "R"), ("D", "R"), ("G", "R"),
    ("F", "R"), ("TH", "R"), ("SH", "R"),
    ("P", "L"), ("K", "L"), ("B", "L"), ("G", "L"), ("F", "L"), ("S", "L"),
    ("T", "W"), ("K", "W"), ("D", "W"), ("S", "W"),
    ("S", "P"), ("S", "T"), ("S", "K"), ("S", "M"), ("S", "N"),
    ("P", "Y"), ("K", "Y"), ("B", "Y"), ("G", "Y"), ("F", "Y"), ("V", "Y"),
    ("HH", "Y"), ("M", "Y"), ("N", "Y"),
}
VALID_ONSETS_3 = {
    ("S", "P", "R"), ("S", "T", "R"), ("S", "K", "R"),
    ("S", "P", "L"), ("S", "K", "W"),
    ("S", "P", "Y"), ("S", "T", "Y"), ("S", "K", "Y"),
}

# Closed-class function words / articles / pronouns / common grammar items
# absent from Princeton WordNet 3.0.
FUNCTION_WORDS: list[tuple[str, str, str, str, str]] = [
    # (lemma, cefr, pos, meaning_zh, meaning_en)
    ("a", "A1", "art.", "一；一个", "indefinite article used before consonant sounds"),
    ("an", "A1", "art.", "一（元音音素前）", "indefinite article used before vowel sounds"),
    ("the", "A1", "art.", "这；那（定冠词）", "definite article referring to a specific noun"),
    ("and", "A1", "conj.", "和；与；而且", "used to connect words or clauses"),
    ("or", "A1", "conj.", "或者；还是", "used to link alternatives"),
    ("but", "A1", "conj.", "但是；然而", "used to introduce a contrast"),
    ("if", "A1", "conj.", "如果；是否", "introducing a conditional clause"),
    ("because", "A1", "conj.", "因为", "for the reason that"),
    ("than", "A1", "conj.", "比", "used in comparisons"),
    ("that", "A1", "pron./conj.", "那个；那", "referring to something specific or distant"),
    ("this", "A1", "pron./det.", "这个；这", "referring to something close"),
    ("these", "A1", "pron./det.", "这些", "plural of this"),
    ("those", "A1", "pron./det.", "那些", "plural of that"),
    ("i", "A1", "pron.", "我（主格）", "first-person singular subject pronoun"),
    ("me", "A1", "pron.", "我（宾格）", "first-person singular object pronoun"),
    ("my", "A1", "det.", "我的", "belonging to me"),
    ("you", "A1", "pron.", "你；你们", "second-person pronoun"),
    ("your", "A1", "det.", "你的；你们的", "belonging to you"),
    ("yours", "A1", "pron.", "你的；你们的（名词性）", "that which belongs to you"),
    ("he", "A1", "pron.", "他（主格）", "third-person masculine singular pronoun"),
    ("him", "A1", "pron.", "他（宾格）", "object form of he"),
    ("his", "A1", "det./pron.", "他的", "belonging to him"),
    ("she", "A1", "pron.", "她（主格）", "third-person feminine singular pronoun"),
    ("her", "A1", "det./pron.", "她；她的", "object or possessive form of she"),
    ("hers", "A1", "pron.", "她的（名词性）", "that which belongs to her"),
    ("it", "A1", "pron.", "它", "third-person neuter singular pronoun"),
    ("its", "A1", "det.", "它的", "belonging to it"),
    ("we", "A1", "pron.", "我们（主格）", "first-person plural subject pronoun"),
    ("us", "A1", "pron.", "我们（宾格）", "object form of we"),
    ("our", "A1", "det.", "我们的", "belonging to us"),
    ("ours", "A1", "pron.", "我们的（名词性）", "that which belongs to us"),
    ("they", "A1", "pron.", "他们；她们；它们", "third-person plural subject pronoun"),
    ("them", "A1", "pron.", "他们（宾格）", "object form of they"),
    ("their", "A1", "det.", "他们的", "belonging to them"),
    ("theirs", "A1", "pron.", "他们的（名词性）", "that which belongs to them"),
    ("of", "A1", "prep.", "……的；属于", "expressing belonging or relation"),
    ("to", "A1", "prep.", "向；去；到", "expressing direction or infinitive marker"),
    ("in", "A1", "prep.", "在……里面", "inside an area, container, or period"),
    ("on", "A1", "prep.", "在……上面", "supported by or attached to a surface"),
    ("at", "A1", "prep.", "在（某处/某时）", "expressing location or exact time"),
    ("with", "A1", "prep.", "和；带着；用", "accompanied by or using"),
    ("from", "A1", "prep.", "从；来自", "indicating origin or starting point"),
    ("for", "A1", "prep.", "为了；给；持续", "indicating purpose, recipient, or duration"),
    ("by", "A1", "prep.", "被；通过；在……旁", "indicating agent, method, or proximity"),
    ("about", "A1", "prep./adv.", "关于；大约", "on the subject of; approximately"),
    ("into", "A1", "prep.", "进入……内部", "moving to the inside of"),
    ("onto", "A2", "prep.", "到……之上", "moving to a position on a surface"),
    ("during", "A1", "prep.", "在……期间", "throughout the course of"),
    ("between", "A1", "prep.", "在……之间", "in the space or time separating two things"),
    ("among", "A2", "prep.", "在……之中（三者及以上）", "surrounded by or in the company of"),
    ("without", "A1", "prep.", "没有；不带", "in the absence of"),
    ("can", "A1", "modal", "能够；可以", "modal verb expressing ability or permission"),
    ("could", "A1", "modal", "能；可以（过去或委婉）", "past or polite form of can"),
    ("will", "A1", "modal", "将；会", "modal verb expressing future or willingness"),
    ("would", "A1", "modal", "会；愿意", "past or conditional form of will"),
    ("shall", "A2", "modal", "将要；应该", "modal verb expressing future or suggestion"),
    ("should", "A1", "modal", "应该；应当", "modal verb expressing duty or advice"),
    ("may", "A1", "modal", "可能；可以", "modal verb expressing possibility or permission"),
    ("might", "A2", "modal", "可能；也许", "modal verb expressing weak possibility"),
    ("must", "A1", "modal", "必须；一定", "modal verb expressing obligation or certainty"),
    ("ought", "B1", "modal", "应该", "used to express duty or advisability"),
    ("not", "A1", "adv.", "不；没有", "used to form negative statements"),
    ("every", "A1", "det.", "每一个", "used to refer to all individual members"),
    ("each", "A1", "det./pron.", "每个；各自", "every one considered separately"),
    ("some", "A1", "det./pron.", "一些；某个", "an unspecified amount or number"),
    ("any", "A1", "det./pron.", "任何；一些", "one or some regardless of which"),
    ("all", "A1", "det./pron.", "全部；所有", "the whole quantity or extent"),
    ("both", "A1", "det./pron.", "两者都", "two people or things considered together"),
    ("few", "A1", "det./pron.", "很少；几个", "a small number of"),
    ("many", "A1", "det./pron.", "许多", "a large number of"),
    ("much", "A1", "det./pron.", "许多（不可数）", "a large amount of"),
    ("other", "A1", "det./pron.", "其他的；另一个", "different from the one already mentioned"),
    ("another", "A1", "det./pron.", "另一个；再一个", "one more or a different one"),
    ("such", "A2", "det./pron.", "如此的；这样的", "of the type already mentioned"),
    ("whose", "A2", "det./pron.", "谁的", "belonging to or associated with which person"),
    ("whom", "B1", "pron.", "谁（宾格）", "object form of who"),
    ("which", "A1", "det./pron.", "哪一个", "asking for information specifying one or more"),
    ("what", "A1", "det./pron.", "什么", "asking for information about something"),
    ("who", "A1", "pron.", "谁", "what or which person or people"),
    ("where", "A1", "adv./conj.", "在哪里", "in or to what place or position"),
    ("when", "A1", "adv./conj.", "什么时候；当……时", "at what time"),
    ("why", "A1", "adv.", "为什么", "for what reason or purpose"),
    ("how", "A1", "adv.", "怎样；如何", "in what way or manner"),
    ("while", "A2", "conj.", "当……时候；而", "during the time that; whereas"),
    ("although", "A2", "conj.", "虽然；尽管", "in spite of the fact that"),
    ("though", "A2", "conj.", "虽然；不过", "despite the fact that"),
    ("unless", "B1", "conj.", "除非", "except if"),
    ("until", "A1", "prep./conj.", "直到", "up to the point in time"),
    ("since", "A2", "prep./conj.", "自从；因为", "from a time in the past; because"),
    ("whether", "A2", "conj.", "是否", "expressing a doubt or choice between alternatives"),
    ("either", "A2", "det./conj.", "任一；也（否定）", "one or the other of two"),
    ("neither", "A2", "det./pron.", "两者都不", "not either of two"),
    ("nor", "B1", "conj.", "也不", "used to introduce a further negative statement"),
    ("myself", "A1", "pron.", "我自己", "reflexive form of I"),
    ("yourself", "A1", "pron.", "你自己", "reflexive form of you"),
    ("himself", "A2", "pron.", "他自己", "reflexive form of he"),
    ("herself", "A2", "pron.", "她自己", "reflexive form of she"),
    ("itself", "A2", "pron.", "它自己", "reflexive form of it"),
    ("ourselves", "A2", "pron.", "我们自己", "reflexive form of we"),
    ("yourselves", "A2", "pron.", "你们自己", "reflexive form of you (plural)"),
    ("themselves", "A2", "pron.", "他们自己", "reflexive form of they"),
    ("someone", "A1", "pron.", "某人；有人", "an unknown or unspecified person"),
    ("somebody", "A1", "pron.", "某人；有人", "some person"),
    ("anyone", "A1", "pron.", "任何人", "any person"),
    ("anybody", "A1", "pron.", "任何人", "any person at all"),
    ("everyone", "A1", "pron.", "每个人；大家", "every person"),
    ("everybody", "A1", "pron.", "每个人；大家", "every person"),
    ("nobody", "A1", "pron.", "没有人", "no person"),
    ("everything", "A1", "pron.", "一切；所有事物", "all things"),
    ("anything", "A1", "pron.", "任何事物", "any thing at all"),
    ("something", "A1", "pron.", "某事；某物", "a thing that is unspecified"),
    ("don't", "A1", "contr.", "不（do not 的缩写）", "contraction of do not"),
    ("doesn't", "A1", "contr.", "不（does not 的缩写）", "contraction of does not"),
    ("didn't", "A1", "contr.", "没有（did not 的缩写）", "contraction of did not"),
    ("can't", "A1", "contr.", "不能（cannot 的缩写）", "contraction of cannot"),
    ("couldn't", "A1", "contr.", "不能（could not 的缩写）", "contraction of could not"),
    ("won't", "A1", "contr.", "不会（will not 的缩写）", "contraction of will not"),
    ("wouldn't", "A1", "contr.", "不会（would not 的缩写）", "contraction of would not"),
    ("shouldn't", "A1", "contr.", "不应该（should not 的缩写）", "contraction of should not"),
    ("isn't", "A1", "contr.", "不是（is not 的缩写）", "contraction of is not"),
    ("aren't", "A1", "contr.", "不是（are not 的缩写）", "contraction of are not"),
    ("wasn't", "A1", "contr.", "不是（was not 的缩写）", "contraction of was not"),
    ("weren't", "A1", "contr.", "不是（were not 的缩写）", "contraction of were not"),
    ("haven't", "A1", "contr.", "没有（have not 的缩写）", "contraction of have not"),
    ("hasn't", "A1", "contr.", "没有（has not 的缩写）", "contraction of has not"),
    ("hadn't", "A2", "contr.", "没有（had not 的缩写）", "contraction of had not"),
    ("i'm", "A1", "contr.", "我是（I am 的缩写）", "contraction of I am"),
    ("you're", "A1", "contr.", "你是（you are 的缩写）", "contraction of you are"),
    ("we're", "A1", "contr.", "我们是（we are 的缩写）", "contraction of we are"),
    ("they're", "A1", "contr.", "他们是（they are 的缩写）", "contraction of they are"),
    ("he's", "A1", "contr.", "他是/他有（he is/has 的缩写）", "contraction of he is or he has"),
    ("she's", "A1", "contr.", "她是/她有（she is/has 的缩写）", "contraction of she is or she has"),
    ("it's", "A1", "contr.", "它是/它有（it is/has 的缩写）", "contraction of it is or it has"),
    ("that's", "A1", "contr.", "那是（that is 的缩写）", "contraction of that is"),
    ("there's", "A1", "contr.", "有（there is 的缩写）", "contraction of there is"),
    ("let's", "A1", "contr.", "让我们（let us 的缩写）", "contraction of let us"),
    ("i've", "A1", "contr.", "我已经（I have 的缩写）", "contraction of I have"),
    ("i'll", "A1", "contr.", "我将（I will 的缩写）", "contraction of I will"),
    ("i'd", "A1", "contr.", "我会/我愿意（I would/had 的缩写）", "contraction of I would or I had"),
    ("mr", "A1", "n.", "先生", "title used before a man's surname"),
    ("mrs", "A1", "n.", "夫人；太太", "title used before a married woman's surname"),
    ("ms", "A1", "n.", "女士", "title used before a woman's surname"),
    ("hello", "A1", "int./n.", "你好；问候", "used as a greeting or to begin a conversation"),
    ("hi", "A1", "int.", "嗨；你好", "used as an informal greeting"),
    ("hey", "A1", "int.", "嘿；喂", "used to attract attention or as an informal greeting"),
    ("bye", "A1", "int.", "再见", "used to say goodbye informally"),
    ("goodbye", "A1", "int./n.", "再见；告别", "used when parting from someone"),
    ("please", "A1", "int./v.", "请；使高兴", "used in polite requests or to give pleasure"),
    ("thanks", "A1", "int./n.", "谢谢；感谢", "an expression of gratitude"),
    ("sorry", "A1", "adj./int.", "对不起；抱歉", "feeling regret or used to apologize"),
    ("yes", "A1", "adv./int.", "是；好的", "used to give an affirmative response"),
    ("no", "A1", "adv./det.", "不；没有", "used to give a negative response"),
    ("ok", "A1", "int./adj.", "好的；可以", "used to express agreement or acceptance"),
    ("okay", "A1", "int./adj.", "好的；可以", "used to express agreement or acceptance"),
    # Inflected copula & auxiliary verbs (prevent unrelated PWN noun hits like am='调幅', are='公亩')
    ("am", "A1", "v.", "是（be 的第一人称单数现在式）", "first-person singular present of be"),
    ("is", "A1", "v.", "是（be 的第三人称单数现在式）", "third-person singular present of be"),
    ("are", "A1", "v.", "是（be 的复数/第二人称现在式）", "second-person and plural present of be"),
    ("was", "A1", "v.", "是（be 的第一/第三人称单数过去式）", "first- and third-person singular past of be"),
    ("were", "A1", "v.", "是（be 的复数/第二人称过去式）", "second-person and plural past of be"),
    ("been", "A1", "v.", "是；去过（be 的过去分词）", "past participle of be"),
    ("being", "A1", "v./n.", "存在；是（be 的现在分词）", "present participle of be; a living creature"),
    ("has", "A1", "v.", "有；已经（have 的第三人称单数现在式）", "third-person singular present of have"),
    ("had", "A1", "v.", "有；已经（have 的过去式/过去分词）", "past tense and past participle of have"),
    ("does", "A1", "v.", "做；助动词（do 的第三人称单数现在式）", "third-person singular present of do"),
    ("did", "A1", "v.", "做；助动词（do 的过去式）", "past tense of do"),
    ("done", "A1", "v./adj.", "完成；做完（do 的过去分词）", "past participle of do; finished"),
    ("doing", "A1", "v.", "正在做（do 的现在分词）", "present participle of do"),
]


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def arpabet_to_ipa(phones: list[str]) -> str:
    parsed: list[tuple[str, str]] = []
    for p in phones:
        m = re.fullmatch(r"([A-Z]+)([012]?)", p)
        if not m:
            continue
        base, stress = m.group(1), m.group(2)
        if base in ARPABET_TO_IPA:
            parsed.append((base, stress))
    if not parsed:
        return ""

    # Determine vowel indices and place stress marks before the syllable onset
    # (Maximal Onset Principle) instead of directly before the vowel nucleus.
    vowel_indices = [i for i, (b, _) in enumerate(parsed) if b in VOWEL_ARPA]
    stress_at: dict[int, str] = {}
    for v_pos, vi in enumerate(vowel_indices):
        _, stress = parsed[vi]
        if stress not in ("1", "2"):
            continue
        mark = "ˈ" if stress == "1" else "ˌ"
        if v_pos == 0:
            onset_start = 0
        else:
            prev_vi = vowel_indices[v_pos - 1]
            c_bases = [b for b, _ in parsed[prev_vi + 1 : vi]]
            if len(c_bases) == 0:
                onset_start = vi
            elif len(c_bases) >= 3 and tuple(c_bases[-3:]) in VALID_ONSETS_3:
                onset_start = vi - 3
            elif len(c_bases) >= 2 and tuple(c_bases[-2:]) in VALID_ONSETS_2:
                onset_start = vi - 2
            else:
                onset_start = vi - 1
        stress_at[onset_start] = mark

    out: list[str] = []
    for idx, (base, stress) in enumerate(parsed):
        if idx in stress_at:
            out.append(stress_at[idx])
        sym = ARPABET_TO_IPA[base]
        if base == "AH" and stress == "0":
            sym = "ə"
        elif base == "ER" and stress == "0":
            sym = "ɚ"
        out.append(sym)
    return f"/{''.join(out)}/" if out else ""


def load_cmudict(path: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    with path.open(encoding="utf-8", errors="replace") as f:
        for raw in f:
            line = raw.strip()
            if not line or line.startswith(";;;"):
                continue
            parts = line.split()
            if len(parts) < 2:
                continue
            word = parts[0].lower()
            # Keep primary pronunciation only (skip word(2), word(3)).
            if "(" in word:
                continue
            if word not in out:
                ipa = arpabet_to_ipa(parts[1:])
                if ipa:
                    out[word] = ipa
    return out


def load_britfone(path: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    with path.open(encoding="utf-8", errors="replace") as f:
        for raw in f:
            line = raw.strip()
            if not line or "," not in line:
                continue
            word_raw, pron = line.split(",", 1)
            word = word_raw.strip().lower()
            if "(" in word:
                continue
            word = word.replace("_", " ")
            phones = pron.strip().replace(" ", "")
            if word not in out and phones:
                out[word] = f"/{phones}/"
    return out


def load_cefrj(path: Path) -> dict[str, str]:
    cefr_by_lemma: dict[str, str] = {}
    with path.open(encoding="utf-8-sig") as f:
        for r in csv.DictReader(f):
            hw = r["headword"].strip().lower()
            lvl = r["CEFR"].strip().upper()
            if lvl not in ("A1", "A2", "B1", "B2"):
                continue
            for part in hw.split("/"):
                p = part.strip()
                if p and (p not in cefr_by_lemma or LEVEL_RANK[lvl] < LEVEL_RANK[cefr_by_lemma[p]]):
                    cefr_by_lemma[p] = lvl
    return cefr_by_lemma


def load_cow_zh_by_synset(cow_tar: Path, corrections_tsv: Path) -> tuple[dict[str, list[str]], dict[str, int]]:
    excluded_adds: set[tuple[str, str]] = set()
    add_rows = 0
    with corrections_tsv.open(encoding="utf-8") as f:
        for r in csv.DictReader(f, delimiter="\t"):
            if r.get("action") == "add":
                add_rows += 1
                sid = (r.get("synset_id") or "").strip()
                lem = (r.get("lemma") or "").strip()
                excluded_adds.add((sid, lem))

    cow_by_synset: dict[str, list[str]] = defaultdict(list)
    seen_per_synset: dict[str, set[str]] = defaultdict(set)
    stats = {
        "total_senses": 0,
        "stripped_pronunciation_elems": 0,
        "quarantined_add_rows": add_rows,
        "skipped_rescued_senses": 0,
    }
    with tarfile.open(cow_tar, "r:xz") as tf:
        xml_member = next(m for m in tf.getmembers() if m.name.endswith(".xml"))
        with tf.extractfile(xml_member) as xf:
            assert xf is not None
            tree = ET.parse(xf)
            root = tree.getroot()
            for elem in root.iter():
                if "}" in elem.tag:
                    elem.tag = elem.tag.split("}", 1)[1]
            for le in root.findall(".//LexicalEntry"):
                lemma_el = le.find("Lemma")
                if lemma_el is None:
                    continue
                written = (lemma_el.attrib.get("writtenForm") or "").strip()
                prons = lemma_el.findall("Pronunciation")
                if prons:
                    stats["stripped_pronunciation_elems"] += len(prons)
                for s in le.findall("Sense"):
                    stats["total_senses"] += 1
                    syn = s.attrib.get("synset") or ""
                    norm_syn = syn[4:] if syn.startswith("cow-") else (syn[7:] if syn.startswith("omw-en-") else syn)
                    if (syn, written) in excluded_adds or (norm_syn, written) in excluded_adds:
                        stats["skipped_rescued_senses"] += 1
                        continue
                    if written and written not in seen_per_synset[norm_syn]:
                        seen_per_synset[norm_syn].add(written)
                        cow_by_synset[norm_syn].append(written)
    stats["synsets_with_zh"] = len(cow_by_synset)
    return cow_by_synset, stats


def parse_pwn(pwn_tar: Path) -> dict[str, list[dict[str, Any]]]:
    # Load official WordNet sense frequency tag counts from dict/index.sense
    # so multi-sense words (e.g. run, lead) preserve their most common senses
    # across parts of speech instead of truncating in file order.
    freq_by_lemma_synset: dict[tuple[str, str], int] = {}
    lemmas: dict[str, list[dict[str, Any]]] = defaultdict(list)
    with tarfile.open(pwn_tar, "r:gz") as tf:
        sense_idx = tf.extractfile("dict/index.sense")
        if sense_idx is not None:
            for raw in sense_idx:
                line = raw.decode("ascii", errors="replace").strip()
                if not line:
                    continue
                parts = line.split()
                if len(parts) < 4:
                    continue
                sense_key, offset, _sense_num, tag_cnt_s = parts[0], parts[1], parts[2], parts[3]
                if "%" not in sense_key:
                    continue
                lemma_raw, _, rest = sense_key.partition("%")
                ss_type = rest.split(":", 1)[0]
                pos_ch = {"1": "n", "2": "v", "3": "a", "4": "r", "5": "a"}.get(ss_type)
                if not pos_ch:
                    continue
                lemma_norm = lemma_raw.replace("_", " ").lower()
                if " " in lemma_norm:
                    continue
                sid = f"{offset}-{pos_ch}"
                try:
                    tag_cnt = int(tag_cnt_s)
                except ValueError:
                    tag_cnt = 0
                key = (lemma_norm, sid)
                if tag_cnt > freq_by_lemma_synset.get(key, -1):
                    freq_by_lemma_synset[key] = tag_cnt

        for pname in ("noun", "verb", "adj", "adv"):
            member = tf.extractfile(f"dict/data.{pname}")
            assert member is not None
            for raw in member:
                raw_line = raw.decode("ascii", errors="replace")
                if not raw_line.strip() or raw_line.startswith("  "):
                    continue
                line = raw_line.strip()
                left, _, gloss = line.partition(" | ")
                parts = left.split()
                offset = parts[0]
                syn_type = parts[2]
                omw_pos = "a" if syn_type == "s" else syn_type
                sid = f"{offset}-{omw_pos}"
                w_cnt = int(parts[3], 16)
                words = [parts[4 + 2 * i].replace("_", " ").lower() for i in range(w_cnt)]
                gloss_segments = [g.strip() for g in gloss.split(";") if g.strip()]
                defs: list[str] = []
                examples: list[str] = []
                for seg in gloss_segments:
                    if seg.startswith('"') and seg.endswith('"') and len(seg) >= 2:
                        examples.append(seg[1:-1].strip())
                    else:
                        defs.append(seg)
                meaning_en = "; ".join(defs)
                pos_label = POS_LABELS.get(syn_type, pname)
                for w in words:
                    # Single words (plus hyphenated words); skip multi-word phrases with spaces
                    if " " in w:
                        continue
                    lemmas[w].append({
                        "synset_id": sid,
                        "pos": pos_label,
                        "meaning_en": meaning_en,
                        "example": examples[0] if examples else "",
                        "tag_count": freq_by_lemma_synset.get((w, sid), 0),
                    })
    return lemmas


def build_notice(upstream_manifest: dict[str, Any], cmudict_license: str, britfone_license: str) -> str:
    lines: list[str] = [
        "Echo Speak Base English Lexicon Pack (v1.0.0) — Third-Party Attribution & NOTICE",
        "================================================================================",
        "",
        "Permissive Payload (en_base_lexicon.sqlite):",
        "  Contains data derived from Princeton WordNet 3.0, Chinese Open Wordnet (COW) v1.1",
        "  (with ALL CC-CEDICT <Pronunciation> pinyin elements stripped and ALL 1,078 rescued",
        "  senses quarantined/excluded), CEFR-J Vocabulary Profile v1.5 (A1-B2 reference only),",
        "  CMU Pronouncing Dictionary (US IPA), and Britfone v3.0.1 (UK RP IPA).",
        "",
        "Isolated CC BY-SA 4.0 Sidecar (NOT merged into en_base_lexicon.sqlite):",
        "  Octanove Vocabulary Profile C1/C2 (ver 1.0) is distributed separately ONLY under",
        "  isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv and is NOT",
        "  merged into en_base_lexicon.sqlite or App source code.",
        "",
    ]
    for src in upstream_manifest.get("sources", []):
        lines.append(f"--- {src['name']} ({src['id']}) ---")
        lines.append(f"License: {src['license_name']} ({src['license_spdx']})")
        lines.append(f"Source: {src['upstream_repo_or_site']}")
        lines.append(f"SHA-256: {src['sha256']}")
        lines.append(f"Attribution: {src['attribution_text']}")
        if src.get("warranty_disclaimer_excerpt"):
            lines.append("")
            lines.append(src["warranty_disclaimer_excerpt"])
        lines.append("")

    lines.extend([
        "--- CMU Pronouncing Dictionary (cmusphinx/cmudict) ---",
        "License: BSD-2-Clause",
        "Commit: 74790861f652b15e4ac49015a90074ad62a27690",
        "Source: https://github.com/cmusphinx/cmudict",
        "",
        cmudict_license.strip(),
        "",
        "--- Britfone v3.0.1 (JoseLlarena/Britfone) ---",
        "License: MIT License",
        "Commit: 1062be14adc96c358f2087ac5449d72130c7a6f4",
        "Source: https://github.com/JoseLlarena/Britfone",
        "",
        britfone_license.strip(),
        "",
    ])
    return "\n".join(lines)


def build_sqlite(
    db_path: Path,
    pwn_lemmas: dict[str, list[dict[str, Any]]],
    cow_by_synset: dict[str, list[str]],
    cefrj: dict[str, str],
    cmu: dict[str, str],
    brit: dict[str, str],
) -> dict[str, Any]:
    if db_path.exists():
        db_path.unlink()
    db_path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(str(db_path))
    cur = conn.cursor()
    cur.execute("PRAGMA page_size = 4096;")
    cur.execute("PRAGMA journal_mode = OFF;")
    cur.execute("""
        CREATE TABLE pack_meta (
            key TEXT PRIMARY KEY NOT NULL,
            value TEXT NOT NULL
        );
    """)
    cur.execute("""
        CREATE TABLE headwords (
            lemma TEXT PRIMARY KEY NOT NULL,
            cefr TEXT,
            pos TEXT NOT NULL,
            ipa_uk TEXT NOT NULL,
            ipa_us TEXT NOT NULL,
            meaning_zh TEXT NOT NULL,
            meaning_en TEXT NOT NULL,
            example TEXT NOT NULL,
            sense_count INTEGER NOT NULL,
            source_id TEXT NOT NULL
        );
    """)
    cur.execute("""
        CREATE TABLE senses (
            lemma TEXT NOT NULL,
            sense_order INTEGER NOT NULL,
            synset_id TEXT NOT NULL,
            pos TEXT NOT NULL,
            meaning_zh TEXT NOT NULL,
            meaning_en TEXT NOT NULL,
            example TEXT NOT NULL,
            source_id TEXT NOT NULL,
            PRIMARY KEY (lemma, sense_order)
        );
    """)
    cur.execute("CREATE INDEX idx_senses_lemma ON senses(lemma);")

    # Decide which lemmas enter the permissive base lexicon:
    # 1. All single-word PWN 3.0 lemmas that have a COW v1.1 Chinese gloss,
    #    OR appear in CEFR-J A1-B2, OR have a CMUdict / Britfone pronunciation.
    #    (Zero dependency on isolated CC BY-SA Octanove!)
    # 2. All closed-class grammar function words / contractions / basic greetings.
    selected_lemmas: set[str] = set()
    for w, synsets in pwn_lemmas.items():
        if (
            w in cefrj
            or w in cmu
            or w in brit
            or any(s["synset_id"] in cow_by_synset for s in synsets)
        ):
            selected_lemmas.add(w)

    func_map = {fw[0]: fw for fw in FUNCTION_WORDS}
    for w in func_map:
        selected_lemmas.add(w)

    headword_rows: list[tuple[Any, ...]] = []
    sense_rows: list[tuple[Any, ...]] = []

    for lemma in sorted(selected_lemmas):
        ipa_uk = brit.get(lemma, "")
        ipa_us = cmu.get(lemma, "")
        cefr = cefrj.get(lemma)  # Strictly A1-B2 from CEFR-J, or None

        if lemma in func_map and lemma not in pwn_lemmas:
            _, fw_cefr, fw_pos, fw_zh, fw_en = func_map[lemma]
            final_cefr = cefr or fw_cefr
            headword_rows.append((
                lemma, final_cefr, fw_pos, ipa_uk, ipa_us, fw_zh, fw_en, "", 1, "base-en-closed-class"
            ))
            sense_rows.append((
                lemma, 0, f"closed-{lemma}", fw_pos, fw_zh, fw_en, "", "base-en-closed-class"
            ))
            continue

        raw_senses = pwn_lemmas.get(lemma, [])
        # Annotate with COW Chinese glosses, sort by descending WordNet SemCor
        # tag_count (then preferring Chinese gloss & deterministic synset_id),
        # and reserve the top sense of each distinct POS so multi-POS words
        # (like `run` n./v. and `lead` n./v.) never lose core grammatical roles.
        annotated: list[tuple[dict[str, Any], str, str]] = []
        for s in raw_senses:
            zh_terms = cow_by_synset.get(s["synset_id"], [])
            if zh_terms:
                annotated.append((s, "；".join(zh_terms[:4]), "pwn-3.0+cow-1.1"))
            else:
                annotated.append((s, "", "pwn-3.0"))

        annotated.sort(
            key=lambda item: (
                -int(item[0].get("tag_count", 0)),
                0 if item[1] else 1,
                item[0]["synset_id"],
            )
        )

        # Reserve top sense per distinct POS first, then fill up to 6 senses.
        reserved: list[tuple[dict[str, Any], str, str]] = []
        remainder: list[tuple[dict[str, Any], str, str]] = []
        seen_pos_for_reserve: set[str] = set()
        for item in annotated:
            pos_val = item[0]["pos"]
            if pos_val not in seen_pos_for_reserve:
                seen_pos_for_reserve.add(pos_val)
                reserved.append(item)
            else:
                remainder.append(item)
        ordered = (reserved + remainder)[:6]
        ordered.sort(
            key=lambda item: (
                -int(item[0].get("tag_count", 0)),
                0 if item[1] else 1,
                item[0]["synset_id"],
            )
        )
        if not ordered:
            continue

        pos_seen: list[str] = []
        for s, _, _ in ordered:
            if s["pos"] not in pos_seen:
                pos_seen.append(s["pos"])
        primary_pos = "/".join(pos_seen[:3])

        # Use closed-class entry as primary gloss ONLY for core function words like 'a', 'in', 'on'
        if lemma in func_map:
            _, fw_cefr, fw_pos, fw_zh, fw_en = func_map[lemma]
            primary_zh = fw_zh
            primary_en = fw_en
            primary_pos = fw_pos
            if cefr is None:
                cefr = fw_cefr
            primary_src = "base-en-closed-class+pwn-3.0"
        else:
            primary_zh = next((z for _, z, _ in ordered if z), "")
            primary_en = ordered[0][0]["meaning_en"]
            primary_src = ordered[0][2]

        primary_example = next((s["example"] for s, _, _ in ordered if s["example"]), "")
        headword_rows.append((
            lemma, cefr, primary_pos, ipa_uk, ipa_us, primary_zh, primary_en, primary_example, len(ordered), primary_src
        ))
        for idx, (s, zh, src_id) in enumerate(ordered):
            sense_rows.append((
                lemma, idx, s["synset_id"], s["pos"], zh, s["meaning_en"], s["example"], src_id
            ))

    cur.executemany(
        "INSERT INTO headwords VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);",
        headword_rows,
    )
    cur.executemany(
        "INSERT INTO senses VALUES (?, ?, ?, ?, ?, ?, ?, ?);",
        sense_rows,
    )
    cur.executemany(
        "INSERT INTO pack_meta VALUES (?, ?);",
        [
            ("pack_id", PACK_ID),
            ("version", PACK_VERSION),
            ("schema_version", "1"),
            ("license_zone", "permissive_only"),
            ("contains_share_alike", "false"),
            ("pinyin_elements_stripped", "true"),
            ("headword_count", str(len(headword_rows))),
            ("sense_count", str(len(sense_rows))),
        ],
    )
    conn.commit()
    cur.execute("VACUUM;")
    conn.close()

    # Compute exact field stats on built SQLite
    c = sqlite3.connect(str(db_path))
    tot = c.execute("SELECT count(*) FROM headwords").fetchone()[0]
    stats = {
        "headwords": tot,
        "senses": c.execute("SELECT count(*) FROM senses").fetchone()[0],
        "multi_sense_headwords": c.execute("SELECT count(*) FROM headwords WHERE sense_count > 1").fetchone()[0],
        "has_pos": c.execute("SELECT count(*) FROM headwords WHERE trim(pos)!=''").fetchone()[0],
        "has_ipa_uk": c.execute("SELECT count(*) FROM headwords WHERE trim(ipa_uk)!=''").fetchone()[0],
        "has_ipa_us": c.execute("SELECT count(*) FROM headwords WHERE trim(ipa_us)!=''").fetchone()[0],
        "has_meaning_zh": c.execute("SELECT count(*) FROM headwords WHERE trim(meaning_zh)!=''").fetchone()[0],
        "has_meaning_en": c.execute("SELECT count(*) FROM headwords WHERE trim(meaning_en)!=''").fetchone()[0],
        "has_example": c.execute("SELECT count(*) FROM headwords WHERE trim(example)!=''").fetchone()[0],
        "by_cefr_in_db": dict(c.execute("SELECT coalesce(cefr,'UNRATED'), count(*) FROM headwords GROUP BY coalesce(cefr,'UNRATED') ORDER BY 1").fetchall()),
    }
    c.close()
    return stats


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--app-dict-dir", type=Path, default=DEFAULT_APP_DICT_DIR)
    parser.add_argument("--pack-dir", type=Path, default=DEFAULT_PACK_DIR)
    parser.add_argument("--no-copy-to-app", action="store_true")
    args = parser.parse_args()

    print("Loading upstream sources...")
    upstream_manifest = json.loads((REPO_ROOT / "tool/f3_eval/config/upstream_sources.json").read_text(encoding="utf-8"))
    cefrj = load_cefrj(UPSTREAM_F3 / "cefrj15/cefrj-vocabulary-profile-1.5.csv")
    cmu = load_cmudict(UPSTREAM_BASE / "cmudict/cmudict.dict")
    brit = load_britfone(UPSTREAM_BASE / "britfone/britfone.main.3.0.1.csv")
    cmu_lic = (UPSTREAM_BASE / "cmudict/LICENSE").read_text(encoding="utf-8")
    brit_lic = (UPSTREAM_BASE / "britfone/LICENSE.txt").read_text(encoding="utf-8")
    print(f"Loaded: CEFR-J={len(cefrj)}, CMUdict={len(cmu)}, Britfone={len(brit)}")

    cow_by_synset, cow_stats = load_cow_zh_by_synset(
        UPSTREAM_F3 / "cow11/cow-1.1.tar.xz",
        UPSTREAM_F3 / "cow11/corrections_senses.tsv",
    )
    print("COW stats:", cow_stats)

    pwn_lemmas = parse_pwn(UPSTREAM_F3 / "pwn30/WNdb-3.0.tar.gz")
    print(f"PWN single-word lemmas: {len(pwn_lemmas)}")

    pack_dir: Path = args.pack_dir
    pack_dir.mkdir(parents=True, exist_ok=True)
    db_path = pack_dir / "en_base_lexicon.sqlite"
    stats = build_sqlite(db_path, pwn_lemmas, cow_by_synset, cefrj, cmu, brit)
    db_sha = sha256_file(db_path)
    db_size = db_path.stat().st_size

    # Copy isolated CC BY-SA 4.0 Octanove sidecar strictly into isolated_cc_by_sa/octanove/
    oct_src = UPSTREAM_F3 / "isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv"
    oct_dest = pack_dir / "isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv"
    oct_dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(oct_src, oct_dest)
    oct_sha = sha256_file(oct_dest)

    notice_text = build_notice(upstream_manifest, cmu_lic, brit_lic)
    notice_path = pack_dir / "NOTICE"
    notice_path.write_text(notice_text, encoding="utf-8", newline="\n")
    notice_sha = sha256_file(notice_path)

    manifest = {
        "schema_version": "1.0",
        "pack_id": PACK_ID,
        "version": PACK_VERSION,
        "language_code": "en",
        "gloss_language": "zh-Hans",
        "channel": "manual_dictionary_only",
        "contains_share_alike_in_sqlite": False,
        "pinyin_elements_stripped": True,
        "cow_audit": cow_stats,
        "files": {
            "en_base_lexicon.sqlite": {"size_bytes": db_size, "sha256": db_sha},
            "NOTICE": {"size_bytes": notice_path.stat().st_size, "sha256": notice_sha},
            "isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv": {
                "size_bytes": oct_dest.stat().st_size,
                "sha256": oct_sha,
                "license_spdx": "CC-BY-SA-4.0",
                "physically_isolated": True,
            },
        },
        "stats": stats,
    }
    manifest_path = pack_dir / "manifest.json"
    manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n")

    if not args.no_copy_to_app:
        app_dir: Path = args.app_dict_dir
        app_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(db_path, app_dir / "en_base_lexicon.sqlite")
        shutil.copy2(notice_path, app_dir / "NOTICE")
        shutil.copy2(manifest_path, app_dir / "en_base_lexicon_manifest.json")

    print("\n=== BUILD COMPLETE ===")
    print(f"SQLite size: {db_size / (1024*1024):.2f} MiB ({db_size} bytes)")
    print(f"SQLite SHA-256: {db_sha}")
    print(f"Stats: {json.dumps(stats, ensure_ascii=False, indent=2)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
