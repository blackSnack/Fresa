import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

part 'echo_database.g.dart';

class RemoteConnections extends Table {
  TextColumn get id => text()();
  TextColumn get protocol => text()(); // 'smb' | 'webdav' | 'rss'
  TextColumn get name => text()();
  TextColumn get endpointUrl => text()();
  BlobColumn get authEncrypted => blob().nullable()();
  TextColumn get lastBrowseDir => text().nullable()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class MediaContainers extends Table {
  TextColumn get id => text()();
  TextColumn get kind => text()(); // 'series' | 'podcast'
  TextColumn get title => text().unique()();
  TextColumn get coverBlobHash => text().nullable()();
  TextColumn get rssConnId => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class MediaItems extends Table {
  TextColumn get id => text()();
  TextColumn get mediaType => text()(); // 'video' | 'audio'
  TextColumn get title => text()();
  TextColumn get containerId => text()
      .nullable()
      .references(MediaContainers, #id, onDelete: KeyAction.setNull)();
  IntColumn get episodeOrder => integer().withDefault(const Constant(0))();
  TextColumn get sourceScheme =>
      text()(); // 'local' | 'smb' | 'webdav' | 'rss' | 'stream'
  TextColumn get sourceUri => text()();
  TextColumn get sourceConnId => text()
      .nullable()
      .references(RemoteConnections, #id, onDelete: KeyAction.setNull)();
  TextColumn get hostDeviceId => text().nullable()();
  TextColumn get contentFingerprint => text().nullable()();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  IntColumn get lastPositionMs => integer().withDefault(const Constant(0))();
  TextColumn get coverBlobHash => text().nullable()();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class SubtitleBindings extends Table {
  TextColumn get id => text()();
  TextColumn get mediaId =>
      text().references(MediaItems, #id, onDelete: KeyAction.cascade)();
  TextColumn get slot => text()(); // 'primary_target' | 'secondary_native'
  TextColumn get originType => text()();
  TextColumn get languageCode => text()();
  TextColumn get fileBlobHash => text().nullable()();
  IntColumn get offsetMs => integer().withDefault(const Constant(0))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
        {mediaId, slot},
      ];
}

class SubtitlePatches extends Table {
  TextColumn get id => text()();
  TextColumn get bindingId =>
      text().references(SubtitleBindings, #id, onDelete: KeyAction.cascade)();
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

class AssetBlobs extends Table {
  TextColumn get sha256 => text()();
  TextColumn get mimeType => text()();
  IntColumn get byteSize => integer()();
  TextColumn get localRelPath => text()();
  IntColumn get refCount => integer().withDefault(const Constant(1))();
  BoolColumn get syncedRemote => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {sha256};
}

class Clips extends Table {
  TextColumn get id => text()();
  TextColumn get mediaId => text().nullable()();
  TextColumn get languageCode => text()();
  TextColumn get title => text()();
  IntColumn get startMs => integer()();
  IntColumn get endMs => integer()();
  TextColumn get transcriptJson => text()();
  TextColumn get audioBlobHash =>
      text().references(AssetBlobs, #sha256)();
  TextColumn get thumbBlobHash => text().nullable()();
  BoolColumn get isSourceDetached =>
      boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class Flashcards extends Table {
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

class ReviewLogs extends Table {
  TextColumn get id => text()();
  TextColumn get cardId =>
      text().references(Flashcards, #id, onDelete: KeyAction.cascade)();
  TextColumn get sourceModule => text()(); // 'flashcard' | 'dictation'
  IntColumn get rating => integer()(); // 1: Forgot | 3: Easy
  IntColumn get elapsedMs => integer().nullable()();
  IntColumn get reviewedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class LanguageProfiles extends Table {
  TextColumn get languageCode => text()();
  TextColumn get cefrLevel => text().withDefault(const Constant('B1'))();
  BoolColumn get packInstalled =>
      boolean().withDefault(const Constant(false))();
  TextColumn get packVersion => text().nullable()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {languageCode};
}

class SyncOps extends Table {
  IntColumn get localSeq => integer().autoIncrement()();
  TextColumn get opId => text().unique()();
  TextColumn get deviceId => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get opType => text()(); // 'upsert' | 'delete' | 'append_log'
  TextColumn get payloadJson => text()();
  IntColumn get pushedCursor => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
}

/// User-created custom groups (e.g. "美剧精听") decoupling group membership
/// from virtual series containers.
class CustomGroups extends Table {
  TextColumn get id => text()();
  TextColumn get title => text().unique()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Polymorphic membership linking either a [MediaItems] or [MediaContainers]
/// record to a [CustomGroups] bucket.
class CustomGroupMembers extends Table {
  TextColumn get id => text()();
  TextColumn get groupId =>
      text().references(CustomGroups, #id, onDelete: KeyAction.cascade)();
  TextColumn get memberKind => text()(); // 'media_item' | 'container'
  TextColumn get memberId => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
        {groupId, memberKind, memberId},
      ];
}

/// Stage 1 dictation sentences sourced from intensive listening or mistake pool.
class DictationItems extends Table {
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

/// Key-value application preferences and dictation deck configuration.
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get valueJson => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Persisted modular service provider instances (row-isolated by instanceId).
@DataClassName('ServiceProviderInstanceRow')
class ServiceProviderInstances extends Table {
  TextColumn get instanceId => text()();
  TextColumn get domain => text()();
  TextColumn get typeId => text()();
  TextColumn get displayName => text()();
  BoolColumn get enabled => boolean().withDefault(const Constant(false))();
  IntColumn get priority => integer().withDefault(const Constant(100))();
  TextColumn get configJson => text().withDefault(const Constant('{}'))();
  IntColumn get schemaVersion => integer().withDefault(const Constant(1))();
  TextColumn get credentialRef => text().nullable()();
  TextColumn get syncScope => text().withDefault(const Constant('synced'))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {instanceId};
}

/// Encrypted service credentials referenced by `credential_ref`.
class ServiceSecrets extends Table {
  TextColumn get secretRef => text()();
  IntColumn get cipherVersion => integer().withDefault(const Constant(1))();
  BlobColumn get ciphertextBlob => blob()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {secretRef};
}

/// Tracks PC-executed remote peer RPC jobs for reconnect status recovery.
class RemoteJobs extends Table {
  TextColumn get jobId => text()();
  TextColumn get requesterDeviceId => text()();
  TextColumn get serviceTypeId => text()();
  TextColumn get manifestId => text()();
  TextColumn get status => text()(); // 'queued' | 'running' | 'completed' | 'failed' | 'cancelled'
  RealColumn get progressFraction => real().withDefault(const Constant(0.0))();
  TextColumn get resultMediaId => text().nullable()();
  TextColumn get errorCode => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get expiresAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {jobId};
}

/// FTS5 match returned by [EchoDatabase.searchSubtitleFts].
final class SubtitleFtsMatch {
  const SubtitleFtsMatch({
    required this.mediaId,
    required this.cueIndex,
    required this.languageCode,
    required this.cueText,
    required this.cueTrans,
  });

  final String mediaId;
  final int cueIndex;
  final String languageCode;
  final String cueText;
  final String cueTrans;
}

/// Input row inserted into the `subtitle_fts` FTS5 index.
final class SubtitleFtsEntry {
  const SubtitleFtsEntry({
    required this.mediaId,
    required this.cueIndex,
    required this.languageCode,
    required this.cueText,
    this.cueTrans = '',
  });

  final String mediaId;
  final int cueIndex;
  final String languageCode;
  final String cueText;
  final String cueTrans;
}

@DriftDatabase(
  tables: [
    RemoteConnections,
    MediaContainers,
    MediaItems,
    SubtitleBindings,
    SubtitlePatches,
    AssetBlobs,
    Clips,
    Flashcards,
    ReviewLogs,
    LanguageProfiles,
    SyncOps,
    CustomGroups,
    CustomGroupMembers,
    DictationItems,
    AppSettings,
    ServiceProviderInstances,
    ServiceSecrets,
    RemoteJobs,
  ],
)
class EchoDatabase extends _$EchoDatabase {
  EchoDatabase(super.e);

  /// Creates an isolated in-memory SQLite database for tests.
  factory EchoDatabase.inMemory() => EchoDatabase(NativeDatabase.memory());

  /// Opens (or creates) a persistent on-device SQLite database at [file].
  factory EchoDatabase.openFile(File file) => EchoDatabase(NativeDatabase(file));

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON;');
        },
        onCreate: (Migrator m) async {
          await m.createAll();
          await customStatement(
            'CREATE UNIQUE INDEX idx_media_unique_source '
            'ON media_items(source_scheme, source_uri) WHERE is_deleted = 0;',
          );
          await customStatement(
            'CREATE INDEX idx_media_container '
            'ON media_items(container_id, episode_order);',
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
            'CREATE INDEX idx_service_providers_domain '
            'ON service_provider_instances(domain, priority);',
          );
          await customStatement(
            'CREATE VIRTUAL TABLE subtitle_fts USING fts5('
            'media_id UNINDEXED, cue_index UNINDEXED, language_code UNINDEXED, '
            'cue_text, cue_trans);',
          );
        },
        onUpgrade: (Migrator m, int from, int to) async {
          if (from < 2) {
            await m.createTable(serviceProviderInstances);
            await m.createTable(serviceSecrets);
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_service_providers_domain '
              'ON service_provider_instances(domain, priority);',
            );
          }
          if (from < 3) {
            await m.addColumn(mediaItems, mediaItems.hostDeviceId);
          }
          if (from < 4) {
            await m.createTable(remoteJobs);
          }
        },
      );

  /// Indexes a batch of subtitle cues into `subtitle_fts` inside a transaction.
  Future<void> insertSubtitleFtsCues(List<SubtitleFtsEntry> entries) async {
    if (entries.isEmpty) return;
    await transaction(() async {
      for (final entry in entries) {
        await customInsert(
          'INSERT INTO subtitle_fts(media_id, cue_index, language_code, cue_text, cue_trans) '
          'VALUES (?, ?, ?, ?, ?);',
          variables: [
            Variable.withString(entry.mediaId),
            Variable.withInt(entry.cueIndex),
            Variable.withString(entry.languageCode),
            Variable.withString(entry.cueText),
            Variable.withString(entry.cueTrans),
          ],
        );
      }
    });
  }

  /// Removes all indexed FTS5 rows belonging to [mediaId].
  Future<void> deleteSubtitleFtsForMedia(String mediaId) async {
    await customStatement(
      'DELETE FROM subtitle_fts WHERE media_id = ?;',
      [mediaId],
    );
  }

  /// Searches indexed subtitle cues via FTS5 `MATCH`, optionally scoped by [languageCode].
  Future<List<SubtitleFtsMatch>> searchSubtitleFts(
    String query, {
    String? languageCode,
    int limit = 100,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    final rows = languageCode == null
        ? await customSelect(
            'SELECT media_id, cue_index, language_code, cue_text, cue_trans '
            'FROM subtitle_fts WHERE subtitle_fts MATCH ? LIMIT ?;',
            variables: [
              Variable.withString(trimmed),
              Variable.withInt(limit),
            ],
          ).get()
        : await customSelect(
            'SELECT media_id, cue_index, language_code, cue_text, cue_trans '
            'FROM subtitle_fts '
            'WHERE subtitle_fts MATCH ? AND language_code = ? LIMIT ?;',
            variables: [
              Variable.withString(trimmed),
              Variable.withString(languageCode),
              Variable.withInt(limit),
            ],
          ).get();

    return rows
        .map(
          (row) => SubtitleFtsMatch(
            mediaId: row.read<String>('media_id'),
            cueIndex: row.read<int>('cue_index'),
            languageCode: row.read<String>('language_code'),
            cueText: row.read<String>('cue_text'),
            cueTrans: row.read<String>('cue_trans'),
          ),
        )
        .toList(growable: false);
  }

  /// Reads a JSON-encoded setting by [key] from `app_settings`.
  Future<String?> getSetting(String key) async {
    final row = await (select(appSettings)..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.valueJson;
  }

  /// Upserts a JSON-encoded setting by [key] in `app_settings`.
  Future<void> setSetting(
    String key,
    String valueJson, {
    int? updatedAtMs,
  }) async {
    final ts = updatedAtMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    await into(appSettings).insertOnConflictUpdate(
      AppSettingsCompanion.insert(
        key: key,
        valueJson: valueJson,
        updatedAt: ts,
      ),
    );
  }
}
