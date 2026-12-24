"""Deterministic zero-model English tokenization, lemmatization, and coarse-sense merging."""

from __future__ import annotations

from dataclasses import dataclass
from typing import Callable, Mapping, Sequence

# Standard English contractions -> normalized components.
_EXPLICIT_CONTRACTIONS: dict[str, list[str]] = {
    "won't": ["will", "not"],
    "can't": ["can", "not"],
    "cannot": ["can", "not"],
    "shan't": ["shall", "not"],
    "ain't": ["be", "not"],
    "don't": ["do", "not"],
    "doesn't": ["do", "not"],
    "didn't": ["do", "not"],
    "isn't": ["be", "not"],
    "aren't": ["be", "not"],
    "wasn't": ["be", "not"],
    "weren't": ["be", "not"],
    "haven't": ["have", "not"],
    "hasn't": ["have", "not"],
    "hadn't": ["have", "not"],
    "wouldn't": ["would", "not"],
    "couldn't": ["could", "not"],
    "shouldn't": ["should", "not"],
    "mustn't": ["must", "not"],
    "mightn't": ["might", "not"],
    "needn't": ["need", "not"],
    "let's": ["let", "us"],
    "gonna": ["go", "to"],
    "wanna": ["want", "to"],
    "gotta": ["get", "to"],
    "y'all": ["you", "all"],
    "ma'am": ["madam"],
    "o'clock": ["o'clock"],
    "where'd": ["where", "did"],
    "what'd": ["what", "did"],
    "who'd": ["who", "did"],
    "how'd": ["how", "did"],
}

_FILLERS = frozenset(
    {
        "ah",
        "aha",
        "aw",
        "aww",
        "eh",
        "er",
        "ha",
        "haha",
        "hey",
        "hi",
        "hm",
        "hmm",
        "hmmm",
        "huh",
        "la",
        "mm",
        "mmm",
        "nah",
        "nope",
        "oh",
        "ok",
        "okay",
        "ooh",
        "oops",
        "ouch",
        "psst",
        "shh",
        "uh",
        "um",
        "umm",
        "whoa",
        "wow",
        "ya",
        "yeah",
        "yep",
        "yup",
    }
)

_ENCLITIC_SUFFIXES: tuple[tuple[str, str], ...] = (
    ("n't", "not"),
    ("'re", "are"),
    ("'ve", "have"),
    ("'ll", "will"),
    ("'m", "am"),
    ("'d", "would"),
    ("'s", "'s"),
)

# High-frequency irregular English inflections (zero-model stdlib fallback; WNdb 3.0 omits *.exc).
_IRREGULAR_LEMMAS: dict[str, tuple[str, ...]] = {
    "am": ("be",),
    "is": ("be",),
    "are": ("be",),
    "was": ("be",),
    "were": ("be",),
    "been": ("be",),
    "being": ("be",),
    "has": ("have",),
    "had": ("have",),
    "having": ("have",),
    "does": ("do",),
    "did": ("do",),
    "done": ("do",),
    "went": ("go",),
    "gone": ("go",),
    "goes": ("go",),
    "saw": ("see",),
    "seen": ("see",),
    "came": ("come",),
    "took": ("take",),
    "taken": ("take",),
    "made": ("make",),
    "got": ("get",),
    "gotten": ("get",),
    "gave": ("give",),
    "given": ("give",),
    "knew": ("know",),
    "known": ("know",),
    "thought": ("think",),
    "found": ("find",),
    "told": ("tell",),
    "became": ("become",),
    "left": ("leave",),
    "felt": ("feel",),
    "brought": ("bring",),
    "began": ("begin",),
    "begun": ("begin",),
    "kept": ("keep",),
    "held": ("hold",),
    "wrote": ("write",),
    "written": ("write",),
    "stood": ("stand",),
    "heard": ("hear",),
    "meant": ("mean",),
    "met": ("meet",),
    "ran": ("run",),
    "paid": ("pay",),
    "sat": ("sit",),
    "spoke": ("speak",),
    "spoken": ("speak",),
    "led": ("lead",),
    "grew": ("grow",),
    "grown": ("grow",),
    "lost": ("lose",),
    "fell": ("fall",),
    "fallen": ("fall",),
    "sent": ("send",),
    "built": ("build",),
    "understood": ("understand",),
    "drew": ("draw",),
    "drawn": ("draw",),
    "broke": ("break",),
    "broken": ("break",),
    "spent": ("spend",),
    "rose": ("rise",),
    "risen": ("rise",),
    "drove": ("drive",),
    "driven": ("drive",),
    "bought": ("buy",),
    "wore": ("wear",),
    "worn": ("wear",),
    "chose": ("choose",),
    "chosen": ("choose",),
    "caught": ("catch",),
    "taught": ("teach",),
    "sold": ("sell",),
    "fought": ("fight",),
    "ate": ("eat",),
    "eaten": ("eat",),
    "drank": ("drink",),
    "drunk": ("drink",),
    "sang": ("sing",),
    "sung": ("sing",),
    "slept": ("sleep",),
    "won": ("win",),
    "threw": ("throw",),
    "thrown": ("throw",),
    "flew": ("fly",),
    "flown": ("fly",),
    "forgot": ("forget",),
    "forgotten": ("forget",),
    "hid": ("hide",),
    "hidden": ("hide",),
    "shook": ("shake",),
    "shaken": ("shake",),
    "stole": ("steal",),
    "stolen": ("steal",),
    "said": ("say",),
    "laid": ("lay",),
    "hung": ("hang",),
    "struck": ("strike",),
    "stuck": ("stick",),
    "swore": ("swear",),
    "sworn": ("swear",),
    "tore": ("tear",),
    "torn": ("tear",),
    "woke": ("wake",),
    "woken": ("wake",),
    "froze": ("freeze",),
    "frozen": ("freeze",),
    "bit": ("bite",),
    "bitten": ("bite",),
    "blew": ("blow",),
    "blown": ("blow",),
    "burnt": ("burn",),
    "dealt": ("deal",),
    "dug": ("dig",),
    "fed": ("feed",),
    "fled": ("flee",),
    "forgave": ("forgive",),
    "forgiven": ("forgive",),
    "lit": ("light",),
    "proven": ("prove",),
    "rode": ("ride",),
    "ridden": ("ride",),
    "rang": ("ring",),
    "rung": ("ring",),
    "sought": ("seek",),
    "shot": ("shoot",),
    "shone": ("shine",),
    "shown": ("show",),
    "sank": ("sink",),
    "sunk": ("sink",),
    "slid": ("slide",),
    "swept": ("sweep",),
    "swam": ("swim",),
    "swum": ("swim",),
    "swung": ("swing",),
    "withdrew": ("withdraw",),
    "withdrawn": ("withdraw",),
    "men": ("man",),
    "women": ("woman",),
    "children": ("child",),
    "people": ("person",),
    "feet": ("foot",),
    "teeth": ("tooth",),
    "mice": ("mouse",),
    "geese": ("goose",),
    "data": ("datum", "data"),
    "criteria": ("criterion",),
    "phenomena": ("phenomenon",),
    "analyses": ("analysis",),
    "hypotheses": ("hypothesis",),
    "theses": ("thesis",),
    "crises": ("crisis",),
    "better": ("good", "well"),
    "best": ("good", "well"),
    "worse": ("bad",),
    "worst": ("bad",),
    "further": ("far", "further"),
    "farther": ("far",),
    "less": ("little", "less"),
    "least": ("little",),
    "more": ("much", "many", "more"),
    "most": ("much", "many", "most"),
    "elder": ("old",),
    "eldest": ("old",),
}

# Single-character generic Chinese words that must NOT collapse distinct senses into one CoarseSense.
GENERIC_SINGLE_CHAR_STOPWORDS = frozenset(
    {
        "打",
        "搞",
        "弄",
        "做",
        "干",
        "走",
        "来",
        "去",
        "给",
        "放",
        "拿",
        "带",
        "开",
        "关",
        "出",
        "进",
        "上",
        "下",
        "过",
        "起",
        "落",
        "变",
        "成",
        "为",
        "有",
        "无",
        "是",
        "好",
        "坏",
        "大",
        "小",
        "多",
        "少",
        "长",
        "短",
        "高",
        "低",
        "看",
        "听",
        "说",
        "想",
        "要",
        "能",
        "会",
        "得",
        "到",
        "让",
        "使",
        "把",
        "被",
        "对",
        "向",
        "用",
        "以",
        "和",
        "跟",
        "与",
        "及",
        "或",
        "但",
        "而",
        "中",
        "内",
        "外",
        "前",
        "后",
        "左",
        "右",
        "老",
        "新",
        "快",
        "慢",
        "头",
        "手",
        "口",
        "心",
        "面",
        "点",
        "线",
        "道",
        "件",
        "个",
        "次",
        "种",
        "样",
        "边",
        "处",
        "法",
        "气",
        "力",
        "物",
        "事",
        "人",
        "的",
        "地",
        "了",
    }
)


def classify_and_expand_token(raw_token: str) -> tuple[str, list[str]]:
    """Classify a raw word token into contraction / filler / word and expand enclitics."""
    low = raw_token.casefold()
    if low in _FILLERS:
        return ("filler", [])
    if low in _EXPLICIT_CONTRACTIONS:
        return ("contraction", list(_EXPLICIT_CONTRACTIONS[low]))
    if "'" in low:
        for suf, repl in _ENCLITIC_SUFFIXES:
            if low.endswith(suf) and len(low) > len(suf):
                stem = low[: -len(suf)]
                if stem in _FILLERS:
                    return ("filler", [])
                return ("contraction", [stem, repl])
        # Strip stray leading/trailing apostrophe
        stripped = low.strip("'")
        if not stripped:
            return ("filler", [])
        return ("word", [stripped])
    return ("word", [low])


def _raw_inflection_candidates(w: str) -> list[str]:
    out: list[str] = [w]
    if w in _IRREGULAR_LEMMAS:
        out.extend(_IRREGULAR_LEMMAS[w])

    n = len(w)
    if n > 3 and w.endswith("ies"):
        out.append(w[:-3] + "y")
    if n > 3 and w.endswith("ves"):
        out.append(w[:-3] + "fe")
        out.append(w[:-3] + "f")
    if n > 3 and w.endswith(("ches", "shes", "sses", "xes", "zes", "oes")):
        out.append(w[:-2])
    if n > 2 and w.endswith("s") and not w.endswith(("ss", "us", "is")):
        out.append(w[:-1])

    if n > 4 and w.endswith("ied"):
        out.append(w[:-3] + "y")
    if n > 3 and w.endswith("ed"):
        base = w[:-2]
        out.append(base)
        out.append(w[:-1])  # loved -> love
        if len(base) >= 2 and base[-1] == base[-2]:
            out.append(base[:-1])  # stopped -> stop

    if n > 4 and w.endswith("ing"):
        base = w[:-3]
        out.append(base)
        out.append(base + "e")  # making -> make
        if len(base) >= 2 and base[-1] == base[-2]:
            out.append(base[:-1])  # running -> run
        if base.endswith("y"):
            out.append(base[:-1] + "ie")  # dying -> die

    if n > 4 and w.endswith("ier"):
        out.append(w[:-3] + "y")
    elif n > 3 and w.endswith("er"):
        base = w[:-2]
        out.append(base)
        out.append(w[:-1])
        if len(base) >= 2 and base[-1] == base[-2]:
            out.append(base[:-1])

    if n > 5 and w.endswith("iest"):
        out.append(w[:-4] + "y")
    elif n > 4 and w.endswith("est"):
        base = w[:-3]
        out.append(base)
        out.append(w[:-2])
        if len(base) >= 2 and base[-1] == base[-2]:
            out.append(base[:-1])

    # British / American spelling variants fallback
    uk_us: list[str] = []
    for cand in list(out):
        if len(cand) > 4 and cand.endswith("ise"):
            uk_us.append(cand[:-3] + "ize")
        elif len(cand) > 4 and cand.endswith("ize"):
            uk_us.append(cand[:-3] + "ise")
        elif len(cand) > 5 and cand.endswith("isation"):
            uk_us.append(cand[:-7] + "ization")
        elif len(cand) > 5 and cand.endswith("ization"):
            uk_us.append(cand[:-7] + "isation")
        elif len(cand) > 4 and cand.endswith("our"):
            uk_us.append(cand[:-3] + "or")
        elif len(cand) > 3 and cand.endswith("or"):
            uk_us.append(cand[:-2] + "our")
        elif len(cand) > 4 and cand.endswith("ised"):
            uk_us.append(cand[:-4] + "ize")
        elif len(cand) > 4 and cand.endswith("izing"):
            uk_us.append(cand[:-5] + "ise")
        elif len(cand) > 4 and cand.endswith("ising"):
            uk_us.append(cand[:-5] + "ize")
    out.extend(uk_us)

    # Deduplicate preserving priority order
    seen: set[str] = set()
    uniq: list[str] = []
    for cand in out:
        if cand and cand not in seen:
            seen.add(cand)
            uniq.append(cand)
    return uniq


def candidate_lemmas(word: str, is_known: Callable[[str], bool]) -> list[str]:
    """Return ordered candidate lemmas known in the target lexicon/Layer-0 vocabulary."""
    w = word.casefold()
    raw = _raw_inflection_candidates(w)
    matched = [c for c in raw if is_known(c)]
    return matched if matched else [w]


def normalize_zh_gloss(gloss: str) -> str:
    """Normalize a Chinese COW lemma for conservative exact coarse-sense matching."""
    g = "".join(gloss.split())
    if len(g) >= 2 and g.endswith(("的", "地", "了")):
        g = g[:-1]
    return g


def _eligible_core_glosses(raw_lemmas: Sequence[str]) -> set[str]:
    out: set[str] = set()
    for lm in raw_lemmas:
        norm = normalize_zh_gloss(lm)
        if not norm:
            continue
        if len(norm) == 1 and norm in GENERIC_SINGLE_CHAR_STOPWORDS:
            continue
        out.add(norm)
    return out


@dataclass(frozen=True)
class CoarseMergeResult:
    """Conservative coarse-sense grouping outcome for a set of synsets."""

    synset_count: int
    covered_synset_count: int
    all_synsets_covered: bool
    full_intersection_is_one: bool
    exact_shared_cluster_count: int
    shared_core_glosses: tuple[str, ...]
    clusters: tuple[tuple[str, ...], ...]

    def is_strict_monosemy(self) -> bool:
        return self.synset_count == 1 and self.all_synsets_covered

    def is_tier1_merged(self, *, require_full_intersection: bool = False) -> bool:
        if self.synset_count <= 1 or not self.all_synsets_covered:
            return False
        if require_full_intersection:
            return self.full_intersection_is_one
        return self.full_intersection_is_one or self.exact_shared_cluster_count == 1


def merge_coarse_senses(
    synset_ids: Sequence[str],
    gloss_map: Mapping[str, Sequence[str]],
) -> CoarseMergeResult:
    """Merge synsets conservatively by shared normalized COW core Chinese glosses.

    Rules:
    - Fail closed if ANY synset lacks COW coverage (cannot claim same-gloss when an
      uncovered synset may represent a distinct major sense).
    - Block generic single-character stopwords (e.g. 打/搞/做/有) from linking senses.
    - Emit both:
      * full_intersection_is_one: EVERY synset shares at least 1 identical core gloss
        (zero transitive chaining drift).
      * exact_shared_cluster_count: connected components sharing an exact core gloss.
    """
    unique_ids = list(dict.fromkeys(synset_ids))
    if not unique_ids:
        return CoarseMergeResult(0, 0, False, False, 0, (), ())

    covered_ids = [sid for sid in unique_ids if gloss_map.get(sid)]
    all_covered = len(covered_ids) == len(unique_ids)

    core_sets = {sid: _eligible_core_glosses(gloss_map.get(sid, ())) for sid in unique_ids}

    # Intersection across all synsets (strictest possible same-gloss check)
    if all_covered and all(core_sets[sid] for sid in unique_ids):
        inter = set(core_sets[unique_ids[0]])
        for sid in unique_ids[1:]:
            inter &= core_sets[sid]
        shared_sorted = tuple(sorted(inter))
        full_inter_one = len(shared_sorted) > 0
    else:
        shared_sorted = ()
        full_inter_one = False

    if not all_covered:
        # Fail closed: keep every synset unmerged so callers never treat partial coverage as 1 coarse sense.
        return CoarseMergeResult(
            synset_count=len(unique_ids),
            covered_synset_count=len(covered_ids),
            all_synsets_covered=False,
            full_intersection_is_one=False,
            exact_shared_cluster_count=len(unique_ids),
            shared_core_glosses=(),
            clusters=tuple((sid,) for sid in unique_ids),
        )

    # Connected components by exact shared eligible core gloss
    parent = {sid: sid for sid in unique_ids}

    def _find(x: str) -> str:
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    def _union(a: str, b: str) -> None:
        ra, rb = _find(a), _find(b)
        if ra != rb:
            parent[rb] = ra

    gloss_to_first: dict[str, str] = {}
    for sid in unique_ids:
        for g in core_sets[sid]:
            if g in gloss_to_first:
                _union(sid, gloss_to_first[g])
            else:
                gloss_to_first[g] = sid

    groups: dict[str, list[str]] = {}
    for sid in unique_ids:
        groups.setdefault(_find(sid), []).append(sid)

    clusters = tuple(tuple(g) for g in groups.values())
    return CoarseMergeResult(
        synset_count=len(unique_ids),
        covered_synset_count=len(covered_ids),
        all_synsets_covered=True,
        full_intersection_is_one=full_inter_one,
        exact_shared_cluster_count=len(clusters),
        shared_core_glosses=shared_sorted,
        clusters=clusters,
    )
