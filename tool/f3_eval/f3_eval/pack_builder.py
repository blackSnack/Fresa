"""Deterministic Layer 0 + Tier-1 offline semantic resource pack builder (#164).

Builds a non-production, rollbackable, F2-manifest-v1-compatible internal
candidate pack from a frozen candidate JSONL (e.g., v3.4) and locked upstream
sources under build/f3_eval/upstream/.

Strict invariants enforced at build time:
- Never modifies apps/, packages/, frozen candidate JSONL, or golden corpora.
- Primary key is `coarse_sense_id` (preserves all duplicate (lemma, pos) rows).
- `objective_level` is strictly NULL (`CHECK (objective_level IS NULL)`).
- `human_sign_off_completed` and `shipping_approved` are strictly 0 (NOT NULL).
- Zero pronunciation / pinyin columns anywhere in `gloss_db.sqlite`.
- CEFR-J A1-B2 CSV and Octanove C1-C2 CC BY-SA CSV stay strictly separate
  standalone files; Octanove lives exclusively under `isolated_cc_by_sa/octanove/`.
- `expandedBytes` matches Dart `SemanticResourcePackManager`:
  `bytes(NOTICE) + sum(bytes(fileSha256s))` (excluding `manifest.json`).
- Strict 25 MiB (26,214,400 B) ceiling checked for BOTH raw total
  (`expandedBytes + bytes(manifest.json)`) AND 4 KiB cluster-aligned disk size.
- `tier1_eligible` fails closed: requires standard_keep, show_in_ui=1 on coarse
  sense and EVERY child synset, >=1 PWN 3.0 synset, >=1 child synset, single
  coarse sense across ALL POS of the lemma in the pack, and zero uncovered
  PWN 3.0 synsets across ALL POS of the lemma.
"""

from __future__ import annotations

import argparse
from collections import Counter, defaultdict
from datetime import datetime, timezone
import json
import math
from pathlib import Path
import shutil
import sqlite3
import tempfile
from typing import Any

from f3_eval.common import (
    CONFIG_DIR,
    DEFAULT_UPSTREAM_DIR,
    REPO_ROOT,
    load_json,
    read_jsonl,
    sha256_file,
)
from f3_eval.golden_isolation import _DOTTED_ABBREVS, _EXPLICIT_FILLERS, _UPPER_ACRONYMS
from f3_eval.lexicon_loader import LexiconData, load_pwn_and_cow
from f3_eval.license_audit import audit_workspace
from f3_eval.morphology import _FILLERS
from f3_eval.notice_gen import render_notice, verify_notice
from f3_eval.tier1_coverage import _BASIC_FUNCTION_WORDS

MAX_PACK_BYTES_25_MIB = 25 * 1024 * 1024  # 26,214,400 bytes
DISK_CLUSTER_BYTES = 4096
DEFAULT_PACK_ID = "echo-en-zh-layer0-tier1-internal-v3.4"
DEFAULT_PACK_VERSION = "3.4.0-rc1-internal"
DEFAULT_CANDIDATE_SHA256 = "70556726addc77b2a8ceb7806de3145ee1563e6ff819f8ea3c0a0ac9b189129f"

FILTER_DATA_REL = "filter_data.json"
GLOSS_DB_REL = "gloss_db.sqlite"
LAYER0_CEFRJ_REL = "layer0/cefrj-vocabulary-profile-1.5.csv"
ISOLATED_OCTANOVE_REL = "isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv"
PACK_METADATA_REL = "pack_metadata.json"

_EXTRA_UPPER_ACRONYMS = frozenset(
    {
        "HMM",
        "CPU",
        "GPU",
        "API",
        "SQL",
        "RAM",
        "ROM",
        "PDF",
        "HTML",
        "HTTP",
        "HTTPS",
        "USB",
        "LED",
        "LCD",
        "GPS",
        "DNS",
        "TLS",
        "SSH",
        "XML",
        "JSON",
        "CSV",
        "CLI",
        "SDK",
        "IDE",
        "OS",
        "UI",
        "UX",
        "AI",
        "ML",
        "NLP",
        "FSRS",
        "CAS",
        "SRT",
        "ASS",
        "VTT",
        "SMB",
        "RSS",
        "UTF",
        "SHA",
        "URL",
        "URI",
        "UUID",
        "FAQ",
        "VIP",
        "DIY",
        "ATM",
        "PIN",
        "SIM",
        "DVD",
        "CD",
        "MP",
        "PC",
        "PHD",
        "MD",
        "BA",
        "BS",
        "MA",
        "MS",
        "HR",
        "PR",
        "QA",
        "RND",
    }
)

_FUNCTION_POS_TAGS = (
    "aux",
    "conj",
    "det",
    "func",
    "intj",
    "num",
    "part",
    "prep",
    "pron",
    "punct",
    "sym",
)


def _canonical_json_bytes(obj: Any) -> bytes:
    return (json.dumps(obj, ensure_ascii=False, indent=2, sort_keys=True) + "\n").encode("utf-8")


def _cluster_aligned_size(byte_count: int, cluster_bytes: int = DISK_CLUSTER_BYTES) -> int:
    if byte_count <= 0:
        return 0
    return math.ceil(byte_count / cluster_bytes) * cluster_bytes


def build_filter_pack_data(study_language: str = "en") -> dict[str, Any]:
    """Build deterministic LanguageFilterPackData JSON payload for English."""
    if study_language != "en":
        raise ValueError(f"Unsupported study_language for v3.4 pack builder: {study_language}")
    filter_words = sorted((_FILLERS | _EXPLICIT_FILLERS | _BASIC_FUNCTION_WORDS) - {"'s"})
    abbrevs = sorted(set(_DOTTED_ABBREVS))
    acronyms = sorted(set(_UPPER_ACRONYMS) | _EXTRA_UPPER_ACRONYMS)
    return {
        "studyLanguage": study_language,
        "filterWords": filter_words,
        "abbreviationExclusions": abbrevs,
        "uppercaseTechnicalAcronyms": acronyms,
        "functionPosTags": sorted(_FUNCTION_POS_TAGS),
    }


def _compute_tier1_eligibility(
    rows: list[dict[str, Any]],
    lex: LexiconData,
) -> tuple[dict[str, int], dict[str, str]]:
    """Compute fail-closed Tier-1 eligibility per `coarse_sense_id`.

    A CoarseSense is `tier1_eligible = 1` ONLY when:
    1. `display_policy == 'standard_keep'` and `show_in_ui` is True.
    2. It has >= 1 child `per_synset_entries` row and ALL child entries have
       `show_in_ui` True and `display_policy` in ('standard_keep', 'show_per_synset_in_context').
    3. It is the SOLE candidate row for `lemma.casefold()` across ALL POS in the pack
       (prevents cross-POS homograph leakage when POS is unavailable at runtime).
    4. `lemma.casefold()` exists in PWN 3.0 with >= 1 total synset across ALL POS
       (prevents vacuous-truth pass on missing PWN entries).
    5. Every PWN 3.0 synset of `lemma.casefold()` across ALL POS is contained inside
       this single CoarseSense's `synset_ids` (fail closed if any PWN synset is uncovered).
    """
    rows_by_lemma: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for row in rows:
        rows_by_lemma[str(row["lemma"]).casefold()].append(row)

    eligible: dict[str, int] = {}
    reasons: dict[str, str] = {}

    for row in rows:
        cid = str(row["coarse_sense_id"])
        lm = str(row["lemma"]).casefold()
        policy = str(row.get("display_policy", ""))
        show_ui = bool(row.get("show_in_ui"))
        pses = list(row.get("per_synset_entries") or [])
        sids = sorted(dict.fromkeys(str(s) for s in (row.get("synset_ids") or [])))

        if not show_ui:
            eligible[cid] = 0
            reasons[cid] = "row_hidden"
            continue
        if policy != "standard_keep":
            eligible[cid] = 0
            reasons[cid] = f"policy_{policy}"
            continue
        if not pses or not sids:
            eligible[cid] = 0
            reasons[cid] = "empty_synsets"
            continue
        if any((not bool(e.get("show_in_ui"))) for e in pses):
            eligible[cid] = 0
            reasons[cid] = "hidden_child_synset"
            continue
        if any(str(e.get("display_policy", "")) not in ("standard_keep", "show_per_synset_in_context") for e in pses):
            eligible[cid] = 0
            reasons[cid] = "gated_child_synset"
            continue
        if len(rows_by_lemma[lm]) != 1:
            eligible[cid] = 0
            reasons[cid] = "multiple_pack_rows_for_lemma"
            continue

        all_pwn_pos = lex.positions_for(lm)
        all_pwn_sids: set[str] = set()
        for p_pos in all_pwn_pos:
            all_pwn_sids.update(lex.synsets_for(lm, p_pos))
        if not all_pwn_sids:
            eligible[cid] = 0
            reasons[cid] = "absent_from_pwn30"
            continue
        if not all_pwn_sids.issubset(set(sids)):
            eligible[cid] = 0
            reasons[cid] = "uncovered_pwn30_synsets"
            continue
        primary = str(row.get("recommended_primary_zh") or "").strip()
        if not primary:
            eligible[cid] = 0
            reasons[cid] = "empty_primary_zh"
            continue

        eligible[cid] = 1
        reasons[cid] = "eligible_strict_complete_monosemy"

    return eligible, reasons


def _create_gloss_sqlite(
    db_path: Path,
    rows: list[dict[str, Any]],
    eligible_map: dict[str, int],
    reason_map: dict[str, str],
    meta_entries: list[tuple[str, str]],
) -> dict[str, Any]:
    if db_path.exists():
        db_path.unlink()

    con = sqlite3.connect(str(db_path))
    try:
        # Must set page_size / auto_vacuum / journal_mode BEFORE creating any table.
        con.execute("PRAGMA page_size = 4096;")
        con.execute("PRAGMA auto_vacuum = NONE;")
        con.execute("PRAGMA journal_mode = DELETE;")
        con.execute("PRAGMA foreign_keys = ON;")

        con.execute(
            """
            CREATE TABLE pack_meta (
              key TEXT PRIMARY KEY NOT NULL,
              value TEXT NOT NULL
            );
            """
        )
        con.execute(
            """
            CREATE TABLE coarse_senses (
              coarse_sense_id TEXT PRIMARY KEY NOT NULL,
              rank INTEGER NOT NULL UNIQUE,
              lemma TEXT NOT NULL,
              pos TEXT NOT NULL,
              display_policy TEXT NOT NULL,
              show_in_ui INTEGER NOT NULL CHECK (show_in_ui IN (0, 1)),
              requires_context INTEGER NOT NULL CHECK (requires_context IN (0, 1)),
              domain_or_register_tag TEXT NOT NULL,
              primary_zh TEXT NOT NULL,
              zh_list_json TEXT NOT NULL,
              synset_ids_json TEXT NOT NULL,
              objective_level TEXT DEFAULT NULL CHECK (objective_level IS NULL),
              origin_kind TEXT NOT NULL,
              source_provenance TEXT NOT NULL,
              tier1_eligible INTEGER NOT NULL DEFAULT 0 CHECK (tier1_eligible IN (0, 1)),
              tier1_eligibility_reason TEXT NOT NULL,
              review_status TEXT NOT NULL,
              human_sign_off_completed INTEGER NOT NULL DEFAULT 0 CHECK (human_sign_off_completed IS 0),
              shipping_approved INTEGER NOT NULL DEFAULT 0 CHECK (shipping_approved IS 0)
            );
            """
        )
        con.execute(
            """
            CREATE TABLE synset_entries (
              coarse_sense_id TEXT NOT NULL,
              synset_id TEXT NOT NULL,
              display_policy TEXT NOT NULL,
              show_in_ui INTEGER NOT NULL CHECK (show_in_ui IN (0, 1)),
              primary_zh TEXT NOT NULL,
              zh_list_json TEXT NOT NULL,
              domain_or_register_tag TEXT NOT NULL,
              contextual_label TEXT NOT NULL,
              pwn_en_gloss TEXT NOT NULL,
              fact_note TEXT NOT NULL,
              PRIMARY KEY (coarse_sense_id, synset_id),
              FOREIGN KEY (coarse_sense_id) REFERENCES coarse_senses(coarse_sense_id) ON DELETE CASCADE
            );
            """
        )
        con.execute("CREATE INDEX idx_coarse_senses_lemma_pos ON coarse_senses(lemma, pos);")
        con.execute("CREATE INDEX idx_coarse_senses_lemma ON coarse_senses(lemma);")
        con.execute("CREATE INDEX idx_synset_entries_synset ON synset_entries(synset_id);")

        con.executemany(
            "INSERT INTO pack_meta (key, value) VALUES (?, ?);",
            sorted(meta_entries, key=lambda kv: kv[0]),
        )

        # Deterministic sorted inserts; never swallow constraint errors.
        sorted_rows = sorted(rows, key=lambda r: (str(r["coarse_sense_id"]), int(r["rank"])))
        synset_count = 0
        for row in sorted_rows:
            cid = str(row["coarse_sense_id"])
            if row.get("objective_level") is not None:
                raise ValueError(f"Invariant violation: objective_level not null on {cid}")
            if row.get("human_sign_off_completed"):
                raise ValueError(f"Invariant violation: unexpected human_sign_off_completed=True on {cid}")
            if row.get("shipping_approved"):
                raise ValueError(f"Invariant violation: unexpected shipping_approved=True on {cid}")

            sids = list(row.get("synset_ids") or [])
            pses = list(row.get("per_synset_entries") or [])
            if len(sids) != len(pses):
                raise ValueError(f"synset_ids ({len(sids)}) != per_synset_entries ({len(pses)}) on {cid}")
            if sorted(str(x) for x in sids) != sorted(str(e["synset_id"]) for e in pses):
                raise ValueError(f"synset_ids mismatch with per_synset_entries on {cid}")

            pwn_glosses = list(row.get("pwn_en_glosses") or [])
            pwn_by_sid: dict[str, str] = {}
            for i, sid in enumerate(sids):
                pwn_by_sid[str(sid)] = str(pwn_glosses[i]) if i < len(pwn_glosses) else ""

            con.execute(
                """
                INSERT INTO coarse_senses (
                  coarse_sense_id, rank, lemma, pos, display_policy, show_in_ui,
                  requires_context, domain_or_register_tag, primary_zh, zh_list_json,
                  synset_ids_json, objective_level, origin_kind, source_provenance,
                  tier1_eligible, tier1_eligibility_reason, review_status,
                  human_sign_off_completed, shipping_approved
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, ?, ?, ?, ?, 0, 0);
                """,
                (
                    cid,
                    int(row["rank"]),
                    str(row["lemma"]).casefold(),
                    str(row["pos"]).casefold(),
                    str(row["display_policy"]),
                    1 if row.get("show_in_ui") else 0,
                    1 if row.get("requires_context") else 0,
                    str(row.get("domain_or_register_tag") or ""),
                    str(row.get("recommended_primary_zh") or ""),
                    json.dumps(list(row.get("recommended_zh_list") or []), ensure_ascii=False, separators=(",", ":")),
                    json.dumps(sorted(str(s) for s in sids), ensure_ascii=False, separators=(",", ":")),
                    str(row.get("origin_kind") or ""),
                    str(row.get("source_provenance") or ""),
                    int(eligible_map[cid]),
                    str(reason_map[cid]),
                    str(row.get("review_status") or ""),
                ),
            )

            for entry in sorted(pses, key=lambda e: str(e["synset_id"])):
                sid = str(entry["synset_id"])
                con.execute(
                    """
                    INSERT INTO synset_entries (
                      coarse_sense_id, synset_id, display_policy, show_in_ui,
                      primary_zh, zh_list_json, domain_or_register_tag,
                      contextual_label, pwn_en_gloss, fact_note
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
                    """,
                    (
                        cid,
                        sid,
                        str(entry.get("display_policy") or ""),
                        1 if entry.get("show_in_ui") else 0,
                        str(entry.get("primary_zh") or ""),
                        json.dumps(list(entry.get("zh_list") or []), ensure_ascii=False, separators=(",", ":")),
                        str(entry.get("domain_or_register_tag") or ""),
                        str(entry.get("contextual_label") or ""),
                        pwn_by_sid.get(sid, ""),
                        str(entry.get("fact_note") or ""),
                    ),
                )
                synset_count += 1

        con.commit()
        fk_errors = con.execute("PRAGMA foreign_key_check;").fetchall()
        if fk_errors:
            raise RuntimeError(f"SQLite foreign_key_check failed: {fk_errors[:5]}")
        # Rebuild deterministically without ANALYZE / sqlite_stat tables.
        con.execute("VACUUM;")
        integ = con.execute("PRAGMA integrity_check;").fetchall()
        if integ != [("ok",)]:
            raise RuntimeError(f"SQLite integrity_check failed: {integ}")
        page_count = int(con.execute("PRAGMA page_count;").fetchone()[0])
        page_size = int(con.execute("PRAGMA page_size;").fetchone()[0])
        cs_count = int(con.execute("SELECT COUNT(*) FROM coarse_senses;").fetchone()[0])
        se_count = int(con.execute("SELECT COUNT(*) FROM synset_entries;").fetchone()[0])
        non_null_obj = int(con.execute("SELECT COUNT(*) FROM coarse_senses WHERE objective_level IS NOT NULL;").fetchone()[0])
        signed_cnt = int(con.execute("SELECT COUNT(*) FROM coarse_senses WHERE human_sign_off_completed != 0 OR shipping_approved != 0;").fetchone()[0])
        if non_null_obj != 0 or signed_cnt != 0:
            raise RuntimeError(f"SQLite invariant failed: non_null_obj={non_null_obj}, signed_cnt={signed_cnt}")
    finally:
        con.close()

    # Verify zero leftover sidecar journal/wal/shm files.
    for suf in ("-journal", "-wal", "-shm"):
        sidecar = Path(str(db_path) + suf)
        if sidecar.exists():
            raise RuntimeError(f"Unexpected SQLite sidecar left behind: {sidecar}")

    return {
        "coarse_sense_rows": cs_count,
        "synset_entry_rows": se_count,
        "expected_synset_rows": synset_count,
        "page_count": page_count,
        "page_size": page_size,
        "sqlite_bytes": db_path.stat().st_size,
        "sqlite_version": sqlite3.sqlite_version,
        "integrity_check": "ok",
        "foreign_key_errors": 0,
        "non_null_objective_level": 0,
    }


def verify_pack_directory(
    pack_dir: Path,
    *,
    max_expanded_bytes: int = MAX_PACK_BYTES_25_MIB,
    upstream_manifest_path: Path = CONFIG_DIR / "upstream_sources.json",
) -> dict[str, Any]:
    """Verify final on-disk pack manifest, NOTICE, file set, size ceilings, and SQLite invariants."""
    manifest_path = pack_dir / "manifest.json"
    notice_path = pack_dir / "NOTICE"
    if not manifest_path.is_file():
        raise FileNotFoundError(f"Missing manifest.json in {pack_dir}")
    if not notice_path.is_file():
        raise FileNotFoundError(f"Missing NOTICE in {pack_dir}")

    manifest = load_json(manifest_path)
    required_keys = {
        "schemaVersion",
        "studyLanguage",
        "packId",
        "version",
        "glossLanguage",
        "noticeSha256",
        "fileSha256s",
        "expandedBytes",
    }
    if set(manifest.keys()) != required_keys:
        raise ValueError(f"manifest.json keys mismatch: {sorted(manifest.keys())}")
    if manifest["schemaVersion"] != 1:
        raise ValueError(f"Unsupported schemaVersion: {manifest['schemaVersion']}")
    if manifest["studyLanguage"] != "en":
        raise ValueError(f"Unexpected studyLanguage: {manifest['studyLanguage']}")
    if manifest["glossLanguage"] != "zh-Hans":
        raise ValueError(f"Unexpected glossLanguage: {manifest['glossLanguage']}")

    file_shas: dict[str, str] = manifest["fileSha256s"]
    for req_rel in (FILTER_DATA_REL, GLOSS_DB_REL, LAYER0_CEFRJ_REL, ISOLATED_OCTANOVE_REL, PACK_METADATA_REL):
        if req_rel not in file_shas:
            raise ValueError(f"manifest.json missing required payload file: {req_rel}")

    actual_files = sorted(
        p.relative_to(pack_dir).as_posix()
        for p in pack_dir.rglob("*")
        if p.is_file()
    )
    expected_files = sorted(["manifest.json", "NOTICE", *file_shas.keys()])
    if actual_files != expected_files:
        raise ValueError(f"Pack file set mismatch: actual={actual_files} expected={expected_files}")

    upstream_manifest = load_json(upstream_manifest_path)
    notice_text = notice_path.read_text(encoding="utf-8")
    notice_errors = verify_notice(upstream_manifest, notice_text)
    if notice_errors:
        raise ValueError(f"Pack NOTICE drift: {notice_errors}")
    notice_sha = sha256_file(notice_path)
    if notice_sha != manifest["noticeSha256"]:
        raise ValueError("manifest.json noticeSha256 mismatch")

    payload_bytes = notice_path.stat().st_size
    cluster_total_bytes = _cluster_aligned_size(notice_path.stat().st_size) + _cluster_aligned_size(manifest_path.stat().st_size)
    for rel_p, exp_sha in sorted(file_shas.items()):
        fp = pack_dir / rel_p
        act_sha = sha256_file(fp)
        if act_sha != exp_sha:
            raise ValueError(f"SHA-256 mismatch for {rel_p}: {act_sha} != {exp_sha}")
        sz = fp.stat().st_size
        payload_bytes += sz
        cluster_total_bytes += _cluster_aligned_size(sz)

    manifest_bytes = manifest_path.stat().st_size
    if payload_bytes != manifest["expandedBytes"]:
        raise ValueError(f"expandedBytes mismatch: actual={payload_bytes}, manifest={manifest['expandedBytes']}")
    total_raw_bytes = payload_bytes + manifest_bytes
    if total_raw_bytes > max_expanded_bytes:
        raise ValueError(f"Pack total raw bytes {total_raw_bytes} exceeds cap {max_expanded_bytes}")
    if cluster_total_bytes > max_expanded_bytes:
        raise ValueError(f"Pack 4KiB cluster-aligned bytes {cluster_total_bytes} exceeds cap {max_expanded_bytes}")

    # Verify filter_data.json exact schema
    fd = load_json(pack_dir / FILTER_DATA_REL)
    if set(fd.keys()) != {"studyLanguage", "filterWords", "abbreviationExclusions", "uppercaseTechnicalAcronyms", "functionPosTags"}:
        raise ValueError(f"filter_data.json keys mismatch: {sorted(fd.keys())}")
    if "hmm" not in fd["filterWords"] or "HMM" not in fd["uppercaseTechnicalAcronyms"]:
        raise ValueError("filter_data.json missing case-separated hmm/HMM guard")

    # Verify pack_metadata.json keeps non-production / disabled / non-replacing flags.
    meta = load_json(pack_dir / PACK_METADATA_REL)
    for flag in ("default_enabled", "human_sign_off_completed", "shipping_approved", "replaces_legacy_en_core_dict"):
        if meta.get(flag) is not False:
            raise ValueError(f"pack_metadata.json invariant violation: {flag} must be false (got {meta.get(flag)!r})")
    if meta.get("base_app_bundle_delta_bytes") != 0:
        raise ValueError(f"pack_metadata.json invariant violation: base_app_bundle_delta_bytes must be 0")

    # Audit gloss_db.sqlite read-only directly (do not trust cached metadata JSON).
    db_path = pack_dir / GLOSS_DB_REL
    uri = f"file:{db_path.resolve().as_posix()}?mode=ro"
    con = sqlite3.connect(uri, uri=True)
    try:
        integ = con.execute("PRAGMA integrity_check;").fetchall()
        if integ != [("ok",)]:
            raise ValueError(f"gloss_db.sqlite integrity_check failed: {integ}")
        fk_errs = con.execute("PRAGMA foreign_key_check;").fetchall()
        if fk_errs:
            raise ValueError(f"gloss_db.sqlite foreign_key_check failed: {fk_errs[:5]}")
        cs_cols = {r[1] for r in con.execute("PRAGMA table_info(coarse_senses);")}
        se_cols = {r[1] for r in con.execute("PRAGMA table_info(synset_entries);")}
        forbidden_cols = {"pinyin", "pronunciation", "pronunciation_ipa"}
        bad_cols = sorted((cs_cols | se_cols) & forbidden_cols)
        if bad_cols:
            raise ValueError(f"gloss_db.sqlite contains forbidden columns: {bad_cols}")
        non_null_obj = int(con.execute("SELECT COUNT(*) FROM coarse_senses WHERE objective_level IS NOT NULL;").fetchone()[0])
        signed_or_ship = int(
            con.execute(
                "SELECT COUNT(*) FROM coarse_senses WHERE human_sign_off_completed != 0 OR shipping_approved != 0;"
            ).fetchone()[0]
        )
        cs_rows = int(con.execute("SELECT COUNT(*) FROM coarse_senses;").fetchone()[0])
        se_rows = int(con.execute("SELECT COUNT(*) FROM synset_entries;").fetchone()[0])
        if non_null_obj != 0:
            raise ValueError(f"gloss_db.sqlite has {non_null_obj} non-null objective_level rows")
        if signed_or_ship != 0:
            raise ValueError(f"gloss_db.sqlite has {signed_or_ship} signed/shipping rows")
    finally:
        con.close()

    # Verify Octanove physical isolation inside pack
    octa_src = next(s for s in upstream_manifest["sources"] if s["id"] == "octanove-vocabulary-profile-c1c2-1.0")
    octa_path = pack_dir / ISOLATED_OCTANOVE_REL
    if sha256_file(octa_path) != octa_src["sha256"]:
        raise ValueError("Isolated Octanove CSV SHA-256 mismatch")

    return {
        "passed": True,
        "pack_dir": pack_dir.as_posix(),
        "manifest_sha256": sha256_file(manifest_path),
        "notice_sha256": notice_sha,
        "manifest_bytes": manifest_bytes,
        "expanded_bytes_excl_manifest": payload_bytes,
        "total_raw_bytes_incl_manifest": total_raw_bytes,
        "cluster_aligned_4k_bytes_incl_manifest": cluster_total_bytes,
        "max_allowed_bytes": max_expanded_bytes,
        "headroom_raw_bytes": max_expanded_bytes - total_raw_bytes,
        "headroom_cluster_bytes": max_expanded_bytes - cluster_total_bytes,
        "file_count_total": len(actual_files),
        "file_sha256s": file_shas,
        "sqlite_audit": {
            "integrity_check": "ok",
            "foreign_key_errors": 0,
            "coarse_sense_rows": cs_rows,
            "synset_entry_rows": se_rows,
            "non_null_objective_level": non_null_obj,
            "signed_or_shipping_rows": signed_or_ship,
            "forbidden_columns": [],
        },
    }


def _build_pack_once(
    *,
    candidate_path: Path,
    expected_candidate_sha256: str | None,
    upstream_dir: Path,
    out_dir: Path,
    pack_id: str,
    pack_version: str,
    gloss_language: str,
    upstream_manifest_path: Path,
    max_expanded_bytes: int,
    lex: LexiconData | None = None,
    built_at_utc: str = "deterministic",
) -> dict[str, Any]:
    actual_cand_sha = sha256_file(candidate_path)
    if expected_candidate_sha256 and actual_cand_sha != expected_candidate_sha256:
        raise ValueError(f"Candidate SHA-256 mismatch: got {actual_cand_sha}, expected {expected_candidate_sha256}")

    upstream_manifest = load_json(upstream_manifest_path)
    cefrj_src = next(s for s in upstream_manifest["sources"] if s["id"] == "cefrj-vocabulary-profile-1.5")
    octa_src = next(s for s in upstream_manifest["sources"] if s["id"] == "octanove-vocabulary-profile-c1c2-1.0")
    cefrj_fp = upstream_dir / cefrj_src["local_rel_path"]
    octa_fp = upstream_dir / octa_src["local_rel_path"]
    if not cefrj_fp.is_file() or sha256_file(cefrj_fp) != cefrj_src["sha256"]:
        raise ValueError(f"CEFR-J source missing or SHA mismatch: {cefrj_fp}")
    if not octa_fp.is_file() or sha256_file(octa_fp) != octa_src["sha256"]:
        raise ValueError(f"Octanove source missing or SHA mismatch: {octa_fp}")

    rows = read_jsonl(candidate_path)
    if not rows:
        raise ValueError("Candidate JSONL is empty")
    if len({str(r["coarse_sense_id"]) for r in rows}) != len(rows):
        raise ValueError("Duplicate coarse_sense_id detected in candidate JSONL")

    eff_lex = lex if lex is not None else load_pwn_and_cow(upstream_dir)
    eligible_map, reason_map = _compute_tier1_eligibility(rows, eff_lex)
    policy_counts = Counter(str(r.get("display_policy", "")) for r in rows)
    tier1_count = sum(eligible_map.values())
    tier1_reason_counts = Counter(reason_map.values())

    if out_dir.exists():
        shutil.rmtree(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "layer0").mkdir(parents=True, exist_ok=True)
    (out_dir / "isolated_cc_by_sa" / "octanove").mkdir(parents=True, exist_ok=True)

    # 1. Exact NOTICE matching locked upstream_sources.json
    notice_bytes = render_notice(upstream_manifest).encode("utf-8")
    notice_path = out_dir / "NOTICE"
    notice_path.write_bytes(notice_bytes)

    # 2. Layer 0 CEFR-J & physically isolated Octanove standalone CSVs
    shutil.copyfile(cefrj_fp, out_dir / LAYER0_CEFRJ_REL)
    shutil.copyfile(octa_fp, out_dir / ISOLATED_OCTANOVE_REL)

    # 3. Data-driven filter_data.json
    filter_data = build_filter_pack_data("en")
    (out_dir / FILTER_DATA_REL).write_bytes(_canonical_json_bytes(filter_data))

    # 4. gloss_db.sqlite (deterministic, zero CEFR/Octanove rows, zero pinyin/pronunciation cols)
    meta_entries = [
        ("schema_version", "1"),
        ("pack_id", pack_id),
        ("pack_version", pack_version),
        ("study_language", "en"),
        ("gloss_language", gloss_language),
        ("source_candidate_sha256", actual_cand_sha),
        ("pack_status", "INTERNAL_CANDIDATE_NON_PRODUCTION_NOT_DEFAULT_ENABLED"),
        ("default_enabled", "false"),
        ("human_sign_off_completed", "false"),
        ("shipping_approved", "false"),
        ("objective_level_policy", "strictly_null_layer0_separate"),
        ("tier1_fast_path_rule", "strict_complete_lemma_all_pos_pwn30_monosemy_standard_keep"),
        ("sqlite_deterministic_build", "true"),
        ("built_at_tag", built_at_utc),
    ]
    db_stats = _create_gloss_sqlite(
        out_dir / GLOSS_DB_REL,
        rows,
        eligible_map,
        reason_map,
        meta_entries,
    )

    # 5. Clean non-shipping metadata JSON (no forbidden source/copyleft literals)
    pack_metadata = {
        "schema_version": 1,
        "pack_id": pack_id,
        "version": pack_version,
        "status": "INTERNAL_CANDIDATE_NON_PRODUCTION_NOT_DEFAULT_ENABLED",
        "purpose": "internal_dev_load_testing_172_173_only",
        "candidate_source_sha256": actual_cand_sha,
        "default_enabled": False,
        "human_sign_off_completed": False,
        "shipping_approved": False,
        "base_app_bundle_delta_bytes": 0,
        "replaces_legacy_en_core_dict": False,
        "layer0_policy": "lemma_pos_files_only_never_writes_sense_objective_level",
        "rollback_action": "uninstallPack(StudyLibraryId.en) clears pack dir and derived cue_gloss_cache only; zero impact on learning DBs or CAS",
        "sqlite_stats": db_stats,
        "counts": {
            "coarse_sense_rows": len(rows),
            "unique_lemma_pos": len({(str(r["lemma"]).casefold(), str(r["pos"]).casefold()) for r in rows}),
            "unique_lemmas": len({str(r["lemma"]).casefold() for r in rows}),
            "visible_rows": sum(1 for r in rows if r.get("show_in_ui")),
            "hidden_rows": sum(1 for r in rows if not r.get("show_in_ui")),
            "display_policy_counts": dict(sorted(policy_counts.items())),
            "tier1_eligible_rows": tier1_count,
            "tier1_eligibility_reasons": dict(sorted(tier1_reason_counts.items())),
        },
        "independent_data_files": {
            "layer0_permissive": LAYER0_CEFRJ_REL,
            "layer0_isolated_standalone": ISOLATED_OCTANOVE_REL,
        },
        "built_at_tag": built_at_utc,
    }
    (out_dir / PACK_METADATA_REL).write_bytes(_canonical_json_bytes(pack_metadata))

    # 6. Build F2 LanguageResourcePackManifest v1 from final on-disk payload files
    payload_rels = sorted([FILTER_DATA_REL, GLOSS_DB_REL, LAYER0_CEFRJ_REL, ISOLATED_OCTANOVE_REL, PACK_METADATA_REL])
    file_sha256s = {rp: sha256_file(out_dir / rp) for rp in payload_rels}
    expanded_bytes = notice_path.stat().st_size + sum((out_dir / rp).stat().st_size for rp in payload_rels)
    manifest = {
        "schemaVersion": 1,
        "studyLanguage": "en",
        "packId": pack_id,
        "version": pack_version,
        "glossLanguage": gloss_language,
        "noticeSha256": sha256_file(notice_path),
        "fileSha256s": file_sha256s,
        "expandedBytes": expanded_bytes,
    }
    (out_dir / "manifest.json").write_bytes(_canonical_json_bytes(manifest))

    verify_res = verify_pack_directory(
        out_dir,
        max_expanded_bytes=max_expanded_bytes,
        upstream_manifest_path=upstream_manifest_path,
    )
    return {
        "verification": verify_res,
        "sqlite_stats": db_stats,
        "counts": pack_metadata["counts"],
        "candidate_sha256": actual_cand_sha,
    }


def build_semantic_pack(
    *,
    candidate_path: Path,
    out_dir: Path,
    expected_candidate_sha256: str | None = DEFAULT_CANDIDATE_SHA256,
    upstream_dir: Path = DEFAULT_UPSTREAM_DIR,
    repo_root: Path = REPO_ROOT,
    pack_id: str = DEFAULT_PACK_ID,
    pack_version: str = DEFAULT_PACK_VERSION,
    gloss_language: str = "zh-Hans",
    max_expanded_bytes: int = MAX_PACK_BYTES_25_MIB,
    verify_deterministic_rebuild: bool = True,
    run_license_audit: bool = True,
) -> dict[str, Any]:
    """Build pack, optionally verify byte-identical rebuild SHA-256 and run license_audit."""
    upstream_manifest_path = repo_root / "tool" / "f3_eval" / "config" / "upstream_sources.json"
    lex = load_pwn_and_cow(upstream_dir)

    build_report = _build_pack_once(
        candidate_path=candidate_path,
        expected_candidate_sha256=expected_candidate_sha256,
        upstream_dir=upstream_dir,
        out_dir=out_dir,
        pack_id=pack_id,
        pack_version=pack_version,
        gloss_language=gloss_language,
        upstream_manifest_path=upstream_manifest_path,
        max_expanded_bytes=max_expanded_bytes,
        lex=lex,
    )

    det_check = None
    if verify_deterministic_rebuild:
        with tempfile.TemporaryDirectory(prefix="fresa_pack_det_") as td:
            other_dir = Path(td) / "rebuild"
            other_report = _build_pack_once(
                candidate_path=candidate_path,
                expected_candidate_sha256=expected_candidate_sha256,
                upstream_dir=upstream_dir,
                out_dir=other_dir,
                pack_id=pack_id,
                pack_version=pack_version,
                gloss_language=gloss_language,
                upstream_manifest_path=upstream_manifest_path,
                max_expanded_bytes=max_expanded_bytes,
                lex=lex,
            )
            mismatches = []
            f1 = build_report["verification"]["file_sha256s"]
            f2 = other_report["verification"]["file_sha256s"]
            if f1 != f2:
                mismatches.append("file_sha256s")
            if build_report["verification"]["manifest_sha256"] != other_report["verification"]["manifest_sha256"]:
                mismatches.append("manifest_sha256")
            if build_report["verification"]["notice_sha256"] != other_report["verification"]["notice_sha256"]:
                mismatches.append("notice_sha256")
            if mismatches:
                raise RuntimeError(f"Non-deterministic pack rebuild detected: {mismatches}")
            det_check = {
                "passed": True,
                "manifest_sha256": build_report["verification"]["manifest_sha256"],
                "gloss_db_sha256": f1[GLOSS_DB_REL],
            }

    lic_report = None
    if run_license_audit:
        lic_report = audit_workspace(
            repo_root,
            upstream_dir=upstream_dir,
            gloss_db_dir=out_dir,
            verify_upstream_files=True,
            require_upstream_files=True,
        )
        if not lic_report["passed"]:
            raise RuntimeError(f"Pack license_audit failed: {lic_report['findings']}")

    return {
        "schema_version": "1.0",
        "built_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "pack_id": pack_id,
        "pack_version": pack_version,
        "candidate_path": candidate_path.as_posix(),
        "candidate_sha256": build_report["candidate_sha256"],
        "verification": build_report["verification"],
        "sqlite_stats": build_report["sqlite_stats"],
        "counts": build_report["counts"],
        "deterministic_rebuild": det_check,
        "license_audit": {
            "passed": lic_report["passed"],
            "finding_count": lic_report["finding_count"],
            "upstream_bytes_verified": lic_report["upstream_bytes_verified"],
        }
        if lic_report is not None
        else None,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Build F3-05 (#164) internal Layer 0 + Tier-1 candidate semantic pack.")
    parser.add_argument("--candidate", type=Path, required=True)
    parser.add_argument("--expected-candidate-sha256", type=str, default=DEFAULT_CANDIDATE_SHA256)
    parser.add_argument("--upstream-dir", type=Path, default=DEFAULT_UPSTREAM_DIR)
    parser.add_argument("--out-dir", type=Path, default=REPO_ROOT / "build" / "f3_eval" / "packs" / "en-zh-v3.4-rc1-internal")
    parser.add_argument("--pack-id", type=str, default=DEFAULT_PACK_ID)
    parser.add_argument("--pack-version", type=str, default=DEFAULT_PACK_VERSION)
    parser.add_argument("--gloss-language", type=str, default="zh-Hans")
    parser.add_argument("--max-expanded-bytes", type=int, default=MAX_PACK_BYTES_25_MIB)
    parser.add_argument("--report-out", type=Path, default=None)
    args = parser.parse_args()

    res = build_semantic_pack(
        candidate_path=args.candidate,
        out_dir=args.out_dir,
        expected_candidate_sha256=args.expected_candidate_sha256 or None,
        upstream_dir=args.upstream_dir,
        pack_id=args.pack_id,
        pack_version=args.pack_version,
        gloss_language=args.gloss_language,
        max_expanded_bytes=args.max_expanded_bytes,
    )
    rendered = json.dumps(res, ensure_ascii=False, indent=2)
    if args.report_out:
        args.report_out.parent.mkdir(parents=True, exist_ok=True)
        args.report_out.write_text(rendered + "\n", encoding="utf-8", newline="\n")
    print(rendered)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
