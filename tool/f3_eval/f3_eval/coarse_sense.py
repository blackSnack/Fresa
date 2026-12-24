"""Deterministic CoarseSense grouping engine implementing docs/qa/f3-coarse-sense-rules.md (#162)."""

from __future__ import annotations

import json
import unicodedata
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Mapping, Sequence

from f3_eval.common import CONFIG_DIR, load_json, sha256_str
from f3_eval.lexicon_loader import LexiconData

DEFAULT_RULES_PATH = CONFIG_DIR / "coarse_sense_rules.json"


@dataclass(frozen=True)
class CoarseSenseRecord:
    """Learner-facing CoarseSense scoped strictly to (lemma, pos) with zero Layer-0 leakage."""

    coarse_sense_id: str
    rule_version: str
    lemma: str
    pos: str
    synset_ids: tuple[str, ...]
    lex_filenums: tuple[int | None, ...]
    pwn_en_glosses: tuple[str, ...]
    cow_zh_glosses: tuple[str, ...]
    shared_core_glosses: tuple[str, ...]
    merge_status: str  # strict_monosemy | coarse_merged | singleton_covered | uncovered_needs_authoring
    split_reasons: tuple[str, ...]
    excluded_rescued_add_count: int
    source_provenance: str
    objective_level: None = None  # Frozen invariant: Layer 0 CEFR is never copied to sense level.
    review_status: str = "PENDING_F3_04_HUMAN_REVIEW"

    def to_dict(self) -> dict[str, Any]:
        return {
            "coarse_sense_id": self.coarse_sense_id,
            "rule_version": self.rule_version,
            "lemma": self.lemma,
            "pos": self.pos,
            "synset_ids": list(self.synset_ids),
            "lex_filenums": list(self.lex_filenums),
            "pwn_en_glosses": list(self.pwn_en_glosses),
            "cow_zh_glosses": list(self.cow_zh_glosses),
            "shared_core_glosses": list(self.shared_core_glosses),
            "merge_status": self.merge_status,
            "split_reasons": list(self.split_reasons),
            "excluded_rescued_add_count": self.excluded_rescued_add_count,
            "source_provenance": self.source_provenance,
            "objective_level": None,
            "review_status": self.review_status,
        }


def load_coarse_sense_rules(path: Path = DEFAULT_RULES_PATH) -> dict[str, Any]:
    return load_json(path)


def _escape_id_part(text: str) -> str:
    return text.replace("%", "%25").replace(":", "%3A").replace(" ", "_")


def canonical_coarse_sense_id(
    rule_version: str,
    lemma: str,
    pos: str,
    synset_ids: Sequence[str],
) -> str:
    """Build a versioned 128-bit digest ID for a (lemma, pos, sorted synset_ids) CoarseSense."""
    sorted_ids = sorted(dict.fromkeys(synset_ids))
    payload = json.dumps(
        [rule_version, lemma.casefold(), pos, sorted_ids],
        ensure_ascii=False,
        separators=(",", ":"),
    )
    digest = sha256_str(payload)[:32]
    return f"cs-v1:{_escape_id_part(lemma.casefold())}:{_escape_id_part(pos)}:{digest}" if rule_version == "cs-v1" else f"{rule_version}:{_escape_id_part(lemma.casefold())}:{_escape_id_part(pos)}:{digest}"


def normalize_core_gloss(raw_gloss: str, pos: str, rules: Mapping[str, Any]) -> str:
    """Normalize a Chinese COW lemma with POS-aware particle stripping and exception protection."""
    norm_cfg = rules["normalization"]
    form = norm_cfg.get("unicode_form", "NFKC")
    s = unicodedata.normalize(form, raw_gloss)
    if norm_cfg.get("strip_whitespace", True):
        s = "".join(s.split())
    if not s:
        return ""
    exceptions = set(norm_cfg.get("lexicalized_exceptions", ()))
    if s in exceptions:
        return s
    # Never strip trailing 了 (almost always lexicalized in COW lemmas, e.g. 明了/算了/罢了).
    strip_pos = set(norm_cfg.get("strip_trailing_de_for_pos", ("a", "r")))
    if pos in strip_pos and len(s) >= 2 and s.endswith(("的", "地")):
        candidate = s[:-1]
        if candidate and s not in exceptions:
            return candidate
    return s


def _eligible_gloss_set(raw_lemmas: Sequence[str], pos: str, rules: Mapping[str, Any]) -> tuple[set[str], set[str]]:
    """Return (eligible_normalized_glosses, filtered_generic_glosses)."""
    single_stop = set(rules.get("generic_single_char_stopwords", ()))
    multi_stop = set(rules.get("generic_multi_char_blocklist", ()))
    eligible: set[str] = set()
    filtered: set[str] = set()
    for raw in raw_lemmas:
        norm = normalize_core_gloss(raw, pos, rules)
        if not norm:
            continue
        if (len(norm) == 1 and norm in single_stop) or norm in multi_stop:
            filtered.add(norm)
            continue
        eligible.add(norm)
    return eligible, filtered


def _split_gloss_list(raw_lemmas: Sequence[str], pos: str, rules: Mapping[str, Any]) -> tuple[str, ...]:
    seen: set[str] = set()
    out: list[str] = []
    for raw in raw_lemmas:
        val = "".join(unicodedata.normalize("NFKC", raw).split())
        if val and val not in seen:
            seen.add(val)
            out.append(val)
    return tuple(out)


def build_coarse_senses(
    lemma: str,
    pos: str,
    lex: LexiconData,
    rules: Mapping[str, Any] | None = None,
) -> list[CoarseSenseRecord]:
    """Deterministically group PWN synsets of (lemma, pos) into CoarseSense records.

    Guarantees:
    - Quarantine first: excludes all rescued `action == 'add'` rows from corrections/senses.tsv.
    - Fail closed on uncovered synsets: never merges an uncovered synset with a covered one.
    - Domain guard: synsets with differing PWN `lex_filenum` never merge.
    - Zero transitive chaining: every member in a merged cluster shares at least one common
      non-stopword anchor core gloss (deterministic greedy clique anchor over sorted synset IDs).
    - Full observability: logs `split_reasons` explaining why sibling synsets stayed split.
    """
    eff_rules = dict(load_coarse_sense_rules() if rules is None else rules)
    rule_ver = str(eff_rules["rule_version"])
    lm = lemma.casefold()
    synset_ids = sorted(dict.fromkeys(lex.synsets_for(lm, pos)))
    if not synset_ids:
        return []

    raw_by_sid: dict[str, list[str]] = {}
    clean_by_sid: dict[str, list[str]] = {}
    excluded_add_by_sid: dict[str, int] = {}
    elig_by_sid: dict[str, set[str]] = {}
    filtered_by_sid: dict[str, set[str]] = {}
    lex_fn_by_sid: dict[str, int | None] = {}

    for sid in synset_ids:
        all_lemmas = lex.cow_lemmas(sid, exclude_rescued=False)
        clean_lemmas = lex.cow_lemmas(sid, exclude_rescued=True)
        raw_by_sid[sid] = all_lemmas
        clean_by_sid[sid] = clean_lemmas
        excluded_add_by_sid[sid] = len(all_lemmas) - len(clean_lemmas)
        elig, filt = _eligible_gloss_set(clean_lemmas, pos, eff_rules)
        elig_by_sid[sid] = elig
        filtered_by_sid[sid] = filt
        rec = lex.synsets.get(sid)
        lex_fn_by_sid[sid] = rec.lex_filenum if rec is not None else None

    covered_ids = [sid for sid in synset_ids if clean_by_sid[sid]]
    uncovered_ids = [sid for sid in synset_ids if not clean_by_sid[sid]]

    # Build deterministic anchor-clique clusters ONLY among covered synsets sharing same lex_filenum.
    # For each covered group by lex_filenum, greedily group synsets sharing a common eligible anchor gloss.
    assigned: set[str] = set()
    clusters: list[tuple[list[str], tuple[str, ...]]] = []
    reasons_by_sid: dict[str, set[str]] = {sid: set() for sid in synset_ids}

    if len(synset_ids) > 1:
        for sid in uncovered_ids:
            reasons_by_sid[sid].add("uncovered_synset")
        if uncovered_ids:
            for sid in covered_ids:
                reasons_by_sid[sid].add("sibling_uncovered_synset")

    # Pre-check pairwise rejection diagnostics across all covered synsets.
    for i, sa in enumerate(covered_ids):
        for sb in covered_ids[i + 1 :]:
            fa, fb = lex_fn_by_sid[sa], lex_fn_by_sid[sb]
            if fa is not None and fb is not None and fa != fb:
                reasons_by_sid[sa].add("lex_filenum_mismatch")
                reasons_by_sid[sb].add("lex_filenum_mismatch")
                continue
            shared_elig = elig_by_sid[sa] & elig_by_sid[sb]
            if not shared_elig:
                if filtered_by_sid[sa] & filtered_by_sid[sb]:
                    reasons_by_sid[sa].add("stopword_only_overlap")
                    reasons_by_sid[sb].add("stopword_only_overlap")
                else:
                    reasons_by_sid[sa].add("no_shared_core_gloss")
                    reasons_by_sid[sb].add("no_shared_core_gloss")

    # Greedy deterministic anchor selection (largest shared-anchor clique, lex-ordered tiebreak).
    remaining = list(covered_ids)
    while remaining:
        # Find the anchor (lex_filenum, gloss) covering the largest subset of remaining synsets.
        best_members: list[str] = []
        best_key: tuple[int, str, str] | None = None
        by_domain_gloss: dict[tuple[int | None, str], list[str]] = {}
        for sid in remaining:
            dom = lex_fn_by_sid[sid]
            for g in sorted(elig_by_sid[sid]):
                by_domain_gloss.setdefault((dom, g), []).append(sid)

        for (dom, g), members in by_domain_gloss.items():
            if len(members) < 2:
                continue
            key = (len(members), f"{dom if dom is not None else -1:02d}", g)
            if best_key is None or key[0] > best_key[0] or (key[0] == best_key[0] and (key[1], key[2]) < (best_key[1], best_key[2])):
                best_key = key
                best_members = sorted(members)

        if not best_members:
            # Remaining synsets become singletons.
            for sid in remaining:
                clusters.append(([sid], ()))
                assigned.add(sid)
            break

        # Compute full intersection of eligible core glosses across the selected clique.
        common = set(elig_by_sid[best_members[0]])
        for sid in best_members[1:]:
            common &= elig_by_sid[sid]
        clusters.append((best_members, tuple(sorted(common))))
        for sid in best_members:
            assigned.add(sid)
        remaining = [sid for sid in remaining if sid not in assigned]

    # Detect transitive chaining prevented by anchor-clique requirement.
    if len(clusters) > 1:
        for idx_a in range(len(clusters)):
            mem_a = clusters[idx_a][0]
            for idx_b in range(idx_a + 1, len(clusters)):
                mem_b = clusters[idx_b][0]
                linked = False
                for sa in mem_a:
                    for sb in mem_b:
                        fa, fb = lex_fn_by_sid[sa], lex_fn_by_sid[sb]
                        if fa is not None and fb is not None and fa != fb:
                            continue
                        if elig_by_sid[sa] & elig_by_sid[sb]:
                            linked = True
                            break
                    if linked:
                        break
                if linked:
                    for sid in mem_a + mem_b:
                        reasons_by_sid[sid].add("transitive_chain_blocked")

    # Add uncovered synsets strictly as singletons (never merged).
    for sid in uncovered_ids:
        clusters.append(([sid], ()))

    # Emit sorted deterministic CoarseSenseRecord objects.
    clusters.sort(key=lambda item: item[0][0])
    out: list[CoarseSenseRecord] = []
    for member_sids, shared_core in clusters:
        sorted_sids = tuple(sorted(member_sids))
        cs_id = canonical_coarse_sense_id(rule_ver, lm, pos, sorted_sids)
        en_glosses = tuple(lex.synsets[s].en_gloss for s in sorted_sids if s in lex.synsets)
        lex_fns = tuple(lex_fn_by_sid[s] for s in sorted_sids)
        zh_combined: list[str] = []
        excl_add = 0
        split_reasons: set[str] = set()
        for s in sorted_sids:
            zh_combined.extend(clean_by_sid[s])
            excl_add += excluded_add_by_sid[s]
            split_reasons |= reasons_by_sid[s]
        zh_tuple = _split_gloss_list(zh_combined, pos, eff_rules)

        if not zh_tuple:
            status = "uncovered_needs_authoring"
            provenance = "pwn-3.0_only (needs_first_party_authoring)"
        elif len(synset_ids) == 1:
            status = "strict_monosemy"
            provenance = "pwn-3.0 + cow-1.1 (quarantine_clean, pronunciations_stripped)"
        elif len(sorted_sids) > 1:
            status = "coarse_merged"
            provenance = "pwn-3.0 + cow-1.1 (quarantine_clean, pronunciations_stripped)"
        else:
            status = "singleton_covered"
            provenance = "pwn-3.0 + cow-1.1 (quarantine_clean, pronunciations_stripped)"

        # Ensure if multiple clusters exist, non-merged reason is non-empty for observability.
        if len(synset_ids) > 1 and not split_reasons and len(clusters) > 1:
            split_reasons.add("no_shared_core_gloss")

        out.append(
            CoarseSenseRecord(
                coarse_sense_id=cs_id,
                rule_version=rule_ver,
                lemma=lm,
                pos=pos,
                synset_ids=sorted_sids,
                lex_filenums=lex_fns,
                pwn_en_glosses=en_glosses,
                cow_zh_glosses=zh_tuple,
                shared_core_glosses=shared_core,
                merge_status=status,
                split_reasons=tuple(sorted(split_reasons)),
                excluded_rescued_add_count=excl_add,
                source_provenance=provenance,
                objective_level=None,
                review_status="PENDING_F3_04_HUMAN_REVIEW",
            )
        )

    # Assert zero ID collisions within (lemma, pos).
    seen_ids = [r.coarse_sense_id for r in out]
    if len(seen_ids) != len(set(seen_ids)):
        raise ValueError(f"CoarseSense ID collision detected for ({lm}, {pos})")
    return out
