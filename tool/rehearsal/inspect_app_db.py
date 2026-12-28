#!/usr/bin/env python3
"""Inspect Echo Speak's real on-disk SQLite databases inside the iOS Simulator container.

Never prints credential blobs (`auth_encrypted`).
Copies the SQLite files (+ `-wal`/`-shm` siblings) to a temp directory before
opening them read-only, so a live WAL during a running app cannot corrupt the
inspection.

Reads: remote_connections (global.sqlite); media_containers, media_items,
subtitle_bindings, clips, flashcards, dictation_items, asset_blobs,
asset_blob_refs and the real on-disk CAS asset files (study_en.sqlite).

Supports `--seed-anonymous-smb` ONLY when Gate 2 (real UI typing into the SMB
connection modal) fails on a rejected tree (e.g. #296) so Gates 3/4/5 can still
be observed against the real SMB2 server in the same run. Any seed usage is
explicitly recorded in the output JSON and must NEVER be counted as Gate 1/2 pass.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sqlite3
import subprocess
import sys
import time
import uuid


def find_app_data_dir(udid: str, bundle_id: str) -> str:
    res = subprocess.run(
        ["xcrun", "simctl", "get_app_container", udid, bundle_id, "data"],
        check=True,
        capture_output=True,
        text=True,
    )
    return res.stdout.strip()


def find_sqlite(data_dir: str, filename: str) -> str | None:
    for root, _dirs, files in os.walk(data_dir):
        if filename in files:
            return os.path.join(root, filename)
    return None


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def copy_db_with_wal(src: str, filename: str, tmp_dir: str) -> str:
    dst = os.path.join(tmp_dir, filename)
    with open(src, "rb") as fh:
        data = fh.read()
    with open(dst, "wb") as fh:
        fh.write(data)
    for suffix in ["-wal", "-shm"]:
        side = src + suffix
        if os.path.exists(side):
            with open(side, "rb") as fh:
                side_data = fh.read()
            with open(dst + suffix, "wb") as fh:
                fh.write(side_data)
    return dst


def read_table(conn, sql: str, out: dict, key: str) -> None:
    try:
        cur = conn.execute(sql)
        out[key] = [dict(r) for r in cur.fetchall()]
    except sqlite3.Error as exc:
        out[key] = []
        out[f"{key}_error"] = str(exc)


def find_asset_file(data_dir: str, sha256: str) -> str | None:
    """Walks the app container for a CAS file named `<sha256>.<ext>`."""
    if not sha256:
        return None
    for root, _dirs, files in os.walk(data_dir):
        for f in files:
            if f.startswith(sha256):
                return os.path.join(root, f)
    return None


def verify_asset_files(data_dir: str, blobs: list) -> list:
    verified = []
    for b in blobs:
        sha = b.get("sha256") or ""
        rel = b.get("local_rel_path") or ""
        path = find_asset_file(data_dir, sha)
        rec: dict = {
            "sha256": sha,
            "local_rel_path": rel,
            "declared_size_bytes": b.get("byte_size"),
            "found_on_disk": False,
            "path": None,
            "size_bytes": None,
            "sha256_recomputed": None,
            "sha256_matches": False,
        }
        if path:
            rec["found_on_disk"] = True
            rec["path"] = path
            rec["size_bytes"] = os.path.getsize(path)
            rec["sha256_recomputed"] = sha256_file(path)
            rec["sha256_matches"] = rec["sha256_recomputed"] == sha
        verified.append(rec)
    return verified


def inspect_dbs(data_dir: str) -> dict:
    global_db = find_sqlite(data_dir, "global.sqlite")
    study_db = find_sqlite(data_dir, "study_en.sqlite")
    out: dict = {
        "data_dir_exists": os.path.isdir(data_dir),
        "global_sqlite_path": global_db,
        "study_en_sqlite_path": study_db,
        "remote_connections": [],
        "media_containers": [],
        "media_items": [],
        "subtitle_bindings": [],
        "clips": [],
        "flashcards": [],
        "dictation_items": [],
        "asset_blobs": [],
        "asset_files_on_disk": [],
    }

    tmp_base = os.environ.get("TMPDIR") or "/tmp"
    tmp_dir = os.path.join(tmp_base, f"rehearsal_db_inspect_{os.getpid()}")
    os.makedirs(tmp_dir, exist_ok=True)

    if global_db and os.path.exists(global_db):
        copy_path = copy_db_with_wal(global_db, "global.sqlite", tmp_dir)
        conn = sqlite3.connect(f"file:{copy_path}?mode=ro", uri=True)
        conn.row_factory = sqlite3.Row
        try:
            cur = conn.execute(
                "SELECT id, protocol, name, endpoint_url, "
                "(auth_encrypted IS NOT NULL) AS has_credentials, last_browse_dir, updated_at "
                "FROM remote_connections ORDER BY updated_at DESC"
            )
            out["remote_connections"] = [dict(r) for r in cur.fetchall()]
        except sqlite3.Error as exc:
            out["global_db_error"] = str(exc)
        finally:
            conn.close()

    if study_db and os.path.exists(study_db):
        copy_path = copy_db_with_wal(study_db, "study_en.sqlite", tmp_dir)
        conn = sqlite3.connect(f"file:{copy_path}?mode=ro", uri=True)
        conn.row_factory = sqlite3.Row
        try:
            read_table(
                conn,
                "SELECT id, kind, title, created_at, updated_at FROM media_containers "
                "ORDER BY updated_at DESC",
                out,
                "media_containers",
            )
            read_table(
                conn,
                "SELECT id, media_type, title, container_id, episode_order, source_scheme, "
                "source_uri, source_conn_id, duration_ms, last_position_ms, updated_at "
                "FROM media_items ORDER BY container_id, episode_order, created_at",
                out,
                "media_items",
            )
            read_table(
                conn,
                "SELECT id, media_id, slot, origin_type, language_code, offset_ms, updated_at "
                "FROM subtitle_bindings ORDER BY media_id, slot",
                out,
                "subtitle_bindings",
            )
            read_table(
                conn,
                "SELECT id, media_id, language_code, title, start_ms, end_ms, "
                "audio_blob_hash, thumb_blob_hash, is_source_detached, created_at, updated_at "
                "FROM clips ORDER BY created_at DESC",
                out,
                "clips",
            )
            read_table(
                conn,
                "SELECT id, language_code, card_type, front_text, back_meaning, "
                "context_sentence, context_trans, media_id, clip_id, timestamp_ms, "
                "audio_blob_hash, thumb_blob_hash, cefr_level, status, due_at, reps, lapses, "
                "updated_at FROM flashcards ORDER BY updated_at DESC",
                out,
                "flashcards",
            )
            read_table(
                conn,
                "SELECT id, language_code, source_kind, media_id, clip_id, cue_index, "
                "sentence_text, translation_text, audio_blob_hash, mistake_count, "
                "last_practiced_at, updated_at FROM dictation_items ORDER BY updated_at DESC",
                out,
                "dictation_items",
            )
            read_table(conn, "SELECT * FROM asset_blobs", out, "asset_blobs")
        except sqlite3.Error as exc:
            out["study_db_error"] = str(exc)
        finally:
            conn.close()

        out["asset_files_on_disk"] = verify_asset_files(data_dir, out.get("asset_blobs", []))
    return out


def seed_anonymous_smb_connection(data_dir: str, endpoint_url: str, name: str) -> dict:
    global_db = find_sqlite(data_dir, "global.sqlite")
    if not global_db:
        raise FileNotFoundError("global.sqlite not found in simulator container")
    conn = sqlite3.connect(global_db)
    try:
        conn.execute("PRAGMA busy_timeout = 5000")
        now_ms = int(time.time() * 1000)
        cur = conn.execute(
            "SELECT id FROM remote_connections WHERE protocol='smb' AND endpoint_url=?",
            (endpoint_url,),
        )
        row = cur.fetchone()
        if row:
            conn_id = row[0]
            action = "existing"
        else:
            conn_id = str(uuid.uuid4())
            conn.execute(
                "INSERT INTO remote_connections "
                "(id, protocol, name, endpoint_url, auth_encrypted, last_browse_dir, updated_at) "
                "VALUES (?, 'smb', ?, ?, NULL, NULL, ?)",
                (conn_id, name, endpoint_url, now_ms),
            )
            conn.commit()
            action = "inserted"
        return {
            "action": action,
            "connection_id": conn_id,
            "endpoint_url": endpoint_url,
            "name": name,
            "used_anonymous_smb_seed": True,
        }
    finally:
        conn.close()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--udid", required=True)
    parser.add_argument("--bundle-id", default="app.echospeak.echoApp")
    parser.add_argument("--out", default="")
    parser.add_argument("--seed-anonymous-smb", action="store_true")
    parser.add_argument("--endpoint-url", default="smb://127.0.0.1/echo_ro")
    parser.add_argument("--name", default="Rehearsal SMB Guest")
    args = parser.parse_args()

    data_dir = find_app_data_dir(args.udid, args.bundle_id)
    payload: dict = {}
    if args.seed_anonymous_smb:
        payload["seed"] = seed_anonymous_smb_connection(
            data_dir, args.endpoint_url, args.name
        )
    payload["snapshot"] = inspect_dbs(data_dir)
    text = json.dumps(payload, ensure_ascii=False, indent=2)
    if args.out:
        os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
        with open(args.out, "w", encoding="utf-8") as fh:
            fh.write(text)
    print(text)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
