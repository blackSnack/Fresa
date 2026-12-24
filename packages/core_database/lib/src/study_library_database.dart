import 'dart:io';

import 'package:drift/drift.dart';

import 'sqlite_open_helper.dart';

part 'study_library_database.g.dart';

/// Virtual series or podcast container inside a single `study_<lang>.sqlite`.
///
/// Per D26/D27, uniqueness is scoped to `(kind, title)` within the library.
@DataClassName('StudyMediaContainerRow')
class StudyMediaContainers extends Table {
  @override
  String get tableName => 'media_containers';

  TextColumn get id => text()();
  TextColumn get kind => text()(); // 'series' | 'podcast'
  TextColumn get title => text()();
  TextColumn get coverBlobHash => text().nullable()();
  TextColumn get rssConnId => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
        {kind, title},
      ];
}

/// Imported video or audio resource inside a single `study_<lang>.sqlite`.
///
/// Hard-deleted on Smart Delete (no `is_deleted` flag). `source_conn_id` has no
/// cross-database foreign key because `remote_connections` lives in
/// `global.sqlite` (ADR-0008). Every import assigns a non-reusable UUIDv4 [id].
@DataClassName('StudyMediaItemRow')
class StudyMediaItems extends Table {
  @override
  String get tableName => 'media_items';

  TextColumn get id => text()();
  TextColumn get mediaType => text()(); // 'video' | 'audio'
  TextColumn get title => text()();
  TextColumn get containerId => text()
      .nullable()
      .references(StudyMediaContainers, #id, onDelete: KeyAction.setNull)();
  IntColumn get episodeOrder => integer().withDefault(const Constant(0))();
  TextColumn get sourceScheme =>
      text()(); // 'local' | 'asset' | 'smb' | 'webdav' | 'rss' | 'stream'
  TextColumn get sourceUri => text()();
  TextColumn get sourceConnId => text().nullable()();
  TextColumn get bookmarkRef => text().nullable()();
  TextColumn get hostDeviceId => text().nullable()();
  TextColumn get contentFingerprint => text().nullable()();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  IntColumn get lastPositionMs => integer().withDefault(const Constant(0))();
  TextColumn get coverBlobHash => text().nullable()();
  TextColumn get selectedAudioTrackId => text().nullable()();
  IntColumn get skipIntroMs => integer().withDefault(const Constant(0))();
  IntColumn get skipOutroMs => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (skip_intro_ms >= 0)',
        'CHECK (skip_outro_ms >= 0)',
      ];
}

/// Per-media per-audio-track delay (`±10000ms`) and gain (`±20dB`) settings.
@DataClassName('StudyMediaAudioTrackSettingRow')
class StudyMediaAudioTrackSettings extends Table {
  @override
  String get tableName => 'media_audio_track_settings';

  TextColumn get mediaId => text()
      .references(StudyMediaItems, #id, onDelete: KeyAction.cascade)();
  TextColumn get trackId => text()();
  IntColumn get delayMs => integer().withDefault(const Constant(0))();
  IntColumn get gainDb => integer().withDefault(const Constant(0))();
  TextColumn get languageCode => text().nullable()();
  TextColumn get title => text().nullable()();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {mediaId, trackId};

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (delay_ms BETWEEN -10000 AND 10000)',
        'CHECK (gain_db BETWEEN -20 AND 20)',
      ];
}

/// Custom collection bucket inside a single study library.
@DataClassName('StudyCustomGroupRow')
class StudyCustomGroups extends Table {
  @override
  String get tableName => 'custom_groups';

  TextColumn get id => text()();
  TextColumn get title => text().unique()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Polymorphic membership linking media items or containers to custom groups.
@DataClassName('StudyCustomGroupMemberRow')
class StudyCustomGroupMembers extends Table {
  @override
  String get tableName => 'custom_group_members';

  TextColumn get id => text()();
  TextColumn get groupId => text()
      .references(StudyCustomGroups, #id, onDelete: KeyAction.cascade)();
  TextColumn get memberKind => text()(); // 'media_item' | 'container'
  TextColumn get memberId => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
        {groupId, memberKind, memberId},
      ];
}

/// Dual-track subtitle bindings with timeline map moved out of `app_settings`.
@DataClassName('StudySubtitleBindingRow')
class StudySubtitleBindings extends Table {
  @override
  String get tableName => 'subtitle_bindings';

  TextColumn get id => text()();
  TextColumn get mediaId => text()
      .references(StudyMediaItems, #id, onDelete: KeyAction.cascade)();
  TextColumn get slot => text()(); // 'primary_target' | 'secondary_native'
  TextColumn get originType => text()();
  TextColumn get languageCode => text()();
  TextColumn get fileBlobHash => text().nullable()();
  IntColumn get offsetMs => integer().withDefault(const Constant(0))();
  TextColumn get timelineMapJson => text().nullable()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
        {mediaId, slot},
      ];
}

/// Normalized subtitle cue payloads moved out of `app_settings` (ADR-0008).
@DataClassName('StudySubtitlePayloadRow')
class StudySubtitlePayloads extends Table {
  @override
  String get tableName => 'subtitle_payloads';

  TextColumn get sha256 => text()();
  TextColumn get format => text().withDefault(const Constant('json'))();
  TextColumn get payloadJson => text()();
  IntColumn get byteSize => integer()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {sha256};
}

/// Non-destructive per-cue subtitle edits bound to raw cue indices.
@DataClassName('StudySubtitlePatchRow')
class StudySubtitlePatches extends Table {
  @override
  String get tableName => 'subtitle_patches';

  TextColumn get id => text()();
  TextColumn get bindingId => text()
      .references(StudySubtitleBindings, #id, onDelete: KeyAction.cascade)();
  IntColumn get cueIndex => integer()();
  IntColumn get startMs => integer().nullable()();
  IntColumn get endMs => integer().nullable()();
  TextColumn get editedText => text().nullable()();
  TextColumn get editedTrans => text().nullable()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
        {bindingId, cueIndex},
      ];
}

/// Per-library CAS asset metadata without integer `ref_count` (ADR-0008).
@DataClassName('StudyAssetBlobRow')
class StudyAssetBlobs extends Table {
  @override
  String get tableName => 'asset_blobs';

  TextColumn get sha256 => text()();
  TextColumn get mimeType => text()();
  IntColumn get byteSize => integer()();
  TextColumn get localRelPath => text()();
  BoolColumn get syncedRemote => boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {sha256};
}

/// Explicit per-library asset reference ledger replacing `asset_blobs.ref_count`.
@DataClassName('StudyAssetBlobRefRow')
class StudyAssetBlobRefs extends Table {
  @override
  String get tableName => 'asset_blob_refs';

  TextColumn get blobSha256 => text()
      .references(StudyAssetBlobs, #sha256, onDelete: KeyAction.restrict)();
  TextColumn get ownerKind => text()();
  TextColumn get ownerId => text()();

  @override
  Set<Column<Object>> get primaryKey => {blobSha256, ownerKind, ownerId};
}

/// Magnetic audio/subtitle clips (keep playable offline after source detach).
@DataClassName('StudyClipRow')
class StudyClips extends Table {
  @override
  String get tableName => 'clips';

  TextColumn get id => text()();
  TextColumn get mediaId => text().nullable()();
  TextColumn get languageCode => text()();
  TextColumn get title => text()();
  IntColumn get startMs => integer()();
  IntColumn get endMs => integer()();
  TextColumn get transcriptJson => text()();
  TextColumn get audioBlobHash => text()
      .references(StudyAssetBlobs, #sha256, onDelete: KeyAction.restrict)();
  TextColumn get thumbBlobHash => text().nullable()();
  BoolColumn get isSourceDetached =>
      boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// FSRS flashcards isolated inside each study library.
@DataClassName('StudyFlashcardRow')
class StudyFlashcards extends Table {
  @override
  String get tableName => 'flashcards';

  TextColumn get id => text()();
  TextColumn get languageCode => text()();
  TextColumn get cardType =>
      text()(); // 'word' | 'phrase' | 'subtitle' | 'clip'
  TextColumn get frontText => text()();
  TextColumn get backMeaning => text().nullable()();
  TextColumn get contextSentence => text().nullable()();
  TextColumn get contextTrans => text().nullable()();
  TextColumn get mediaId => text().nullable()();
  TextColumn get clipId => text().nullable()();
  IntColumn get timestampMs => integer().nullable()();
  TextColumn get audioBlobHash => text().nullable()();
  TextColumn get thumbBlobHash => text().nullable()();
  TextColumn get cefrLevel => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('active'))();
  RealColumn get fsrsStability => real().withDefault(const Constant(0.0))();
  RealColumn get fsrsDifficulty => real().withDefault(const Constant(0.0))();
  IntColumn get dueAt => integer()();
  IntColumn get reps => integer().withDefault(const Constant(0))();
  IntColumn get lapses => integer().withDefault(const Constant(0))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Dictation sentences isolated inside each study library.
@DataClassName('StudyDictationItemRow')
class StudyDictationItems extends Table {
  @override
  String get tableName => 'dictation_items';

  TextColumn get id => text()();
  TextColumn get languageCode => text()();
  TextColumn get sourceKind => text()(); // 'intensive' | 'mistake'
  TextColumn get mediaId => text().nullable()();
  TextColumn get clipId => text().nullable()();
  IntColumn get cueIndex => integer().nullable()();
  TextColumn get sentenceText => text()();
  TextColumn get translationText => text().nullable()();
  TextColumn get audioBlobHash => text().nullable()();
  IntColumn get mistakeCount => integer().withDefault(const Constant(0))();
  IntColumn get lastPracticedAt => integer().nullable()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Decoupled review logs supporting both flashcards and dictation items.
///
/// Eliminates the legacy fake `dictation-anchor-<lang>` flashcard row.
@DataClassName('StudyReviewLogRow')
class StudyReviewLogs extends Table {
  @override
  String get tableName => 'review_logs';

  TextColumn get id => text()();
  TextColumn get targetKind => text()(); // 'flashcard' | 'dictation'
  TextColumn get cardId => text()
      .nullable()
      .references(StudyFlashcards, #id, onDelete: KeyAction.cascade)();
  TextColumn get dictationItemId => text()
      .nullable()
      .references(StudyDictationItems, #id, onDelete: KeyAction.cascade)();
  TextColumn get sourceModule => text()(); // 'flashcard' | 'dictation'
  IntColumn get rating => integer()();
  IntColumn get elapsedMs => integer().nullable()();
  IntColumn get reviewedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => const <String>[
        "CHECK ((target_kind = 'flashcard' AND card_id IS NOT NULL AND dictation_item_id IS NULL) OR "
            "(target_kind = 'dictation' AND dictation_item_id IS NOT NULL AND card_id IS NULL))",
        'CHECK (elapsed_ms IS NULL OR elapsed_ms >= 0)',
      ];
}

/// Authoritative language profile inside `study_<lang>.sqlite`.
@DataClassName('StudyLanguageProfileRow')
class StudyLanguageProfiles extends Table {
  @override
  String get tableName => 'language_profiles';

  TextColumn get languageCode => text()();
  TextColumn get levelLabel => text()();
  BoolColumn get packInstalled =>
      boolean().withDefault(const Constant(false))();
  TextColumn get packVersion => text().nullable()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {languageCode};
}

/// Library-scoped key-value preferences (excludes subtitle payloads/maps).
@DataClassName('StudyLibrarySettingRow')
class StudyLibrarySettings extends Table {
  @override
  String get tableName => 'library_settings';

  TextColumn get key => text()();
  TextColumn get valueJson => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Per-library personal familiarity table driven strictly by learning behaviors.
///
/// Layer 0 lemma+POS CEFR filters must NEVER write `mastered` here (ADR-0009).
@DataClassName('StudyPersonalFamiliarityRow')
class StudyPersonalFamiliarities extends Table {
  @override
  String get tableName => 'personal_familiarity';

  TextColumn get languageCode => text()();
  TextColumn get lemma => text()();
  TextColumn get state => text()(); // 'unknown' | 'learning' | 'mastered'
  TextColumn get source =>
      text()(); // 'user_explicit' | 'card_created' | 'fsrs_review' | 'dictation'
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {languageCode, lemma};

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (length(trim(language_code)) > 0)',
        'CHECK (length(trim(lemma)) > 0)',
        'CHECK (lemma = lower(lemma))',
        "CHECK (state IN ('unknown', 'learning', 'mastered'))",
        "CHECK (source IN ('user_explicit', 'card_created', 'fsrs_review', 'dictation'))",
      ];
}

/// Per-library derived cache of immutable [CueGlossSnapshot] payloads keyed by
/// the canonical length-prefixed 6-tuple `revision_key` and `cue_id` (ADR-0009).
@DataClassName('StudyCueGlossCacheRow')
class StudyCueGlossCache extends Table {
  @override
  String get tableName => 'cue_gloss_cache';

  TextColumn get revisionKey => text()();
  TextColumn get cueId => text()();
  TextColumn get studyLanguage => text()();
  TextColumn get mediaId => text()();
  TextColumn get primaryTrackBindingId => text()();
  TextColumn get effectiveSubtitleDigest => text()();
  TextColumn get glossLanguage => text()();
  TextColumn get activeResourcePackVersion => text().nullable()();
  TextColumn get snapshotJson => text()();
  IntColumn get computedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {revisionKey, cueId};

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (length(trim(revision_key)) > 0)',
        'CHECK (length(trim(cue_id)) > 0)',
        'CHECK (length(trim(study_language)) > 0)',
        'CHECK (length(trim(media_id)) > 0)',
      ];
}

/// Reserved Stage 3 sync operation log scoped to a single study library.
@DataClassName('StudySyncOpRow')
class StudySyncOps extends Table {
  @override
  String get tableName => 'sync_ops';

  IntColumn get localSeq => integer().autoIncrement()();
  TextColumn get opId => text().unique()();
  TextColumn get deviceId => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get opType => text()();
  TextColumn get payloadJson => text()();
  IntColumn get pushedCursor => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
}

/// Physical per-language `study_<lang>.sqlite` schema for Stage 2.95
/// (ADR-0005, ADR-0008, D25).
///
/// Intentionally starts fresh at `schemaVersion = 1` with zero legacy v4
/// migration logic.
@DriftDatabase(
  tables: [
    StudyMediaContainers,
    StudyMediaItems,
    StudyMediaAudioTrackSettings,
    StudyCustomGroups,
    StudyCustomGroupMembers,
    StudySubtitleBindings,
    StudySubtitlePayloads,
    StudySubtitlePatches,
    StudyAssetBlobs,
    StudyAssetBlobRefs,
    StudyClips,
    StudyFlashcards,
    StudyDictationItems,
    StudyReviewLogs,
    StudyLanguageProfiles,
    StudyLibrarySettings,
    StudyPersonalFamiliarities,
    StudyCueGlossCache,
    StudySyncOps,
  ],
)
class StudyLibraryDatabase extends _$StudyLibraryDatabase {
  StudyLibraryDatabase(super.e);

  /// Creates an isolated in-memory study library database for tests.
  factory StudyLibraryDatabase.inMemory() =>
      StudyLibraryDatabase(openSqliteInMemory());

  /// Opens `study_<lang>.sqlite` on a dedicated background isolate with WAL.
  static Future<StudyLibraryDatabase> openFile(File file) async =>
      StudyLibraryDatabase(await openSqliteInBackground(file));

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        beforeOpen: (details) async {
          await customStatement('PRAGMA busy_timeout = 5000;');
          await customStatement('PRAGMA foreign_keys = ON;');
        },
        onCreate: (Migrator m) async {
          await m.createAll();
          await customStatement(
            'CREATE UNIQUE INDEX idx_media_unique_source '
            'ON media_items(source_scheme, source_uri);',
          );
          await customStatement(
            'CREATE INDEX idx_media_container '
            'ON media_items(container_id, episode_order);',
          );
          await customStatement(
            'CREATE INDEX idx_asset_blob_refs_owner '
            'ON asset_blob_refs(owner_kind, owner_id);',
          );
          await customStatement(
            'CREATE INDEX idx_clips_lang '
            'ON clips(language_code, created_at DESC);',
          );
          await customStatement(
            'CREATE INDEX idx_flashcards_due '
            'ON flashcards(language_code, status, card_type, due_at);',
          );
          await customStatement(
            'CREATE INDEX idx_dictation_lang '
            'ON dictation_items(language_code, source_kind, updated_at DESC);',
          );
          await customStatement(
            'CREATE INDEX idx_review_logs_target '
            'ON review_logs(target_kind, reviewed_at DESC);',
          );
          await customStatement(
            'CREATE INDEX idx_personal_familiarity_state '
            'ON personal_familiarity(language_code, state);',
          );
          await customStatement(
            'CREATE INDEX idx_cue_gloss_cache_media '
            'ON cue_gloss_cache(study_language, media_id);',
          );
          await customStatement(
            'CREATE INDEX idx_cue_gloss_cache_pack '
            'ON cue_gloss_cache(study_language, active_resource_pack_version);',
          );
          await customStatement(
            'CREATE VIRTUAL TABLE subtitle_fts USING fts5('
            'media_id UNINDEXED, cue_index UNINDEXED, language_code UNINDEXED, '
            'cue_text, cue_trans);',
          );
        },
      );
}
