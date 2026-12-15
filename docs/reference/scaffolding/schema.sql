-- Echo Speak — SQLite + FTS5 Core Schema (Local-First + Sync Ready)
-- Primary Keys: UUIDv7 (time-ordered, collision-free across offline devices)

PRAGMA foreign_keys = ON;

-- 1. Remote Connections (SMB / WebDAV / RSS)
CREATE TABLE remote_connections (
  id              TEXT PRIMARY KEY,
  protocol        TEXT NOT NULL,          -- 'smb' | 'webdav' | 'rss'
  name            TEXT NOT NULL,
  endpoint_url    TEXT NOT NULL,
  auth_encrypted  BLOB,                   -- Encrypted via OS Keychain / Windows DPAPI
  last_browse_dir TEXT,                   -- Remembers last directory for '+ Add Episodes'
  updated_at      INTEGER NOT NULL
);

-- 2. Virtual Media Containers (Series / Podcasts / Custom Groups)
CREATE TABLE media_containers (
  id              TEXT PRIMARY KEY,
  kind            TEXT NOT NULL,          -- 'series' | 'podcast' | 'custom_group'
  title           TEXT NOT NULL UNIQUE,   -- Enforces unique series name (no silent merge)
  cover_blob_hash TEXT,
  rss_conn_id     TEXT,
  created_at      INTEGER NOT NULL,
  updated_at      INTEGER NOT NULL
);

-- 3. Unified Media Items (Language-agnostic storage; language detected via primary subtitle)
CREATE TABLE media_items (
  id                  TEXT PRIMARY KEY,
  media_type          TEXT NOT NULL,      -- 'video' | 'audio'
  title               TEXT NOT NULL,
  container_id        TEXT REFERENCES media_containers(id) ON DELETE SET NULL,
  episode_order       INTEGER NOT NULL DEFAULT 0,
  source_scheme       TEXT NOT NULL,      -- 'local' | 'smb' | 'webdav' | 'rss' | 'stream'
  source_uri          TEXT NOT NULL,
  source_conn_id      TEXT REFERENCES remote_connections(id) ON DELETE SET NULL,
  content_fingerprint TEXT,               -- Normalized subtitle hash / SxxExx fingerprint
  duration_ms         INTEGER NOT NULL DEFAULT 0,
  last_position_ms    INTEGER NOT NULL DEFAULT 0,
  cover_blob_hash     TEXT,
  is_deleted          INTEGER NOT NULL DEFAULT 0,
  updated_at          INTEGER NOT NULL
);
CREATE UNIQUE INDEX idx_media_unique_source ON media_items(source_scheme, source_uri) WHERE is_deleted = 0;
CREATE INDEX idx_media_container ON media_items(container_id, episode_order);

-- 4. Dual-Track Subtitle Bindings & Non-Destructive Patches
CREATE TABLE subtitle_bindings (
  id              TEXT PRIMARY KEY,
  media_id        TEXT NOT NULL REFERENCES media_items(id) ON DELETE CASCADE,
  slot            TEXT NOT NULL,          -- 'primary_target' | 'secondary_native'
  origin_type     TEXT NOT NULL,          -- 'embedded' | 'local_file' | 'online_dl' | 'ai_asr' | 'ai_translate'
  language_code   TEXT NOT NULL,          -- 'en' | 'es' | 'ja' | 'zh' | 'ko'
  file_blob_hash  TEXT,
  offset_ms       INTEGER NOT NULL DEFAULT 0,
  updated_at      INTEGER NOT NULL,
  UNIQUE(media_id, slot)
);

CREATE TABLE subtitle_patches (
  id              TEXT PRIMARY KEY,
  binding_id      TEXT NOT NULL REFERENCES subtitle_bindings(id) ON DELETE CASCADE,
  cue_index       INTEGER NOT NULL,
  start_ms        INTEGER,
  end_ms          INTEGER,
  edited_text     TEXT,
  edited_trans    TEXT,
  updated_at      INTEGER NOT NULL,
  UNIQUE(binding_id, cue_index)
);

-- 5. Content-Addressed Storage (CAS) Asset Pool (~80KB Opus/AAC clips & thumbnails)
CREATE TABLE asset_blobs (
  sha256          TEXT PRIMARY KEY,
  mime_type       TEXT NOT NULL,          -- 'audio/ogg;codecs=opus' | 'audio/mp4' | 'image/webp'
  byte_size       INTEGER NOT NULL,
  local_rel_path  TEXT NOT NULL,
  ref_count       INTEGER NOT NULL DEFAULT 1,
  synced_remote   INTEGER NOT NULL DEFAULT 0
);

-- 6. Audio/Video Clips (Survives source media removal via is_source_detached = 1)
CREATE TABLE clips (
  id                  TEXT PRIMARY KEY,
  media_id            TEXT,
  language_code       TEXT NOT NULL,
  title               TEXT NOT NULL,
  start_ms            INTEGER NOT NULL,
  end_ms              INTEGER NOT NULL,
  transcript_json     TEXT NOT NULL,
  audio_blob_hash     TEXT NOT NULL REFERENCES asset_blobs(sha256),
  thumb_blob_hash     TEXT,
  is_source_detached  INTEGER NOT NULL DEFAULT 0,
  created_at          INTEGER NOT NULL,
  updated_at          INTEGER NOT NULL
);
CREATE INDEX idx_clips_lang ON clips(language_code, created_at DESC);

-- 7. FSRS Flashcards & Append-Only Review Logs
CREATE TABLE flashcards (
  id                  TEXT PRIMARY KEY,
  language_code       TEXT NOT NULL,
  card_type           TEXT NOT NULL,      -- 'word' | 'phrase' | 'subtitle' | 'clip'
  front_text          TEXT NOT NULL,
  back_meaning        TEXT,
  context_sentence    TEXT,
  context_trans       TEXT,
  media_id            TEXT,
  clip_id             TEXT,
  timestamp_ms        INTEGER,
  audio_blob_hash     TEXT,
  thumb_blob_hash     TEXT,
  cefr_level          TEXT,
  status              TEXT NOT NULL DEFAULT 'active', -- 'active' | 'archived'
  fsrs_stability      REAL NOT NULL DEFAULT 0,
  fsrs_difficulty     REAL NOT NULL DEFAULT 0,
  due_at              INTEGER NOT NULL,
  reps                INTEGER NOT NULL DEFAULT 0,
  lapses              INTEGER NOT NULL DEFAULT 0,
  updated_at          INTEGER NOT NULL
);
CREATE INDEX idx_flashcards_due ON flashcards(language_code, status, card_type, due_at);

CREATE TABLE review_logs (
  id              TEXT PRIMARY KEY,
  card_id         TEXT NOT NULL REFERENCES flashcards(id) ON DELETE CASCADE,
  source_module   TEXT NOT NULL,          -- 'flashcard' | 'dictation'
  rating          INTEGER NOT NULL,       -- 1: Forgot | 3: Easy
  elapsed_ms      INTEGER,
  reviewed_at     INTEGER NOT NULL
);

-- 8. Per-Language Independent Profiles & Offline Resource Packs
CREATE TABLE language_profiles (
  language_code   TEXT PRIMARY KEY,       -- 'en' | 'es' | 'ja' | 'zh' | 'ko'
  cefr_level      TEXT NOT NULL DEFAULT 'B1',
  pack_installed  INTEGER NOT NULL DEFAULT 0,
  pack_version    TEXT,
  updated_at      INTEGER NOT NULL
);

-- 9. Decoupled Sync Operation Log (Consumed by Relay / Cloud backends)
CREATE TABLE sync_ops (
  local_seq       INTEGER PRIMARY KEY AUTOINCREMENT,
  op_id           TEXT NOT NULL UNIQUE,
  device_id       TEXT NOT NULL,
  entity_type     TEXT NOT NULL,
  entity_id       TEXT NOT NULL,
  op_type         TEXT NOT NULL,          -- 'upsert' | 'delete' | 'append_log'
  payload_json    TEXT NOT NULL,
  pushed_cursor   INTEGER NOT NULL DEFAULT 0,
  created_at      INTEGER NOT NULL
);

-- Full-Text Search (FTS5) for instant cross-library subtitle search
CREATE VIRTUAL TABLE subtitle_fts USING fts5(
  media_id UNINDEXED,
  cue_index UNINDEXED,
  language_code UNINDEXED,
  cue_text,
  cue_trans
);
