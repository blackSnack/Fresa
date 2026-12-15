import 'package:drift/drift.dart';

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
  Set<Column> get primaryKey => {id};
}

class MediaContainers extends Table {
  TextColumn get id => text()();
  TextColumn get kind => text()(); // 'series' | 'podcast' | 'custom_group'
  TextColumn get title => text().unique()();
  TextColumn get coverBlobHash => text().nullable()();
  TextColumn get rssConnId => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class MediaItems extends Table {
  TextColumn get id => text()();
  TextColumn get mediaType => text()(); // 'video' | 'audio'
  TextColumn get title => text()();
  TextColumn get containerId => text().nullable().references(MediaContainers, #id)();
  IntColumn get episodeOrder => integer().withDefault(const Constant(0))();
  TextColumn get sourceScheme => text()(); // 'local' | 'smb' | 'webdav' | 'rss' | 'stream'
  TextColumn get sourceUri => text()();
  TextColumn get sourceConnId => text().nullable().references(RemoteConnections, #id)();
  TextColumn get contentFingerprint => text().nullable()();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  IntColumn get lastPositionMs => integer().withDefault(const Constant(0))();
  TextColumn get coverBlobHash => text().nullable()();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class SubtitleBindings extends Table {
  TextColumn get id => text()();
  TextColumn get mediaId => text().references(MediaItems, #id, onDelete: KeyAction.cascade)();
  TextColumn get slot => text()(); // 'primary_target' | 'secondary_native'
  TextColumn get originType => text()();
  TextColumn get languageCode => text()();
  TextColumn get fileBlobHash => text().nullable()();
  IntColumn get offsetMs => integer().withDefault(const Constant(0))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [{mediaId, slot}];
}

class SubtitlePatches extends Table {
  TextColumn get id => text()();
  TextColumn get bindingId => text().references(SubtitleBindings, #id, onDelete: KeyAction.cascade)();
  IntColumn get cueIndex => integer()();
  IntColumn get startMs => integer().nullable()();
  IntColumn get endMs => integer().nullable()();
  TextColumn get editedText => text().nullable()();
  TextColumn get editedTrans => text().nullable()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [{bindingId, cueIndex}];
}

class AssetBlobs extends Table {
  TextColumn get sha256 => text()();
  TextColumn get mimeType => text()();
  IntColumn get byteSize => integer()();
  TextColumn get localRelPath => text()();
  IntColumn get refCount => integer().withDefault(const Constant(1))();
  BoolColumn get syncedRemote => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {sha256};
}

class Clips extends Table {
  TextColumn get id => text()();
  TextColumn get mediaId => text().nullable()();
  TextColumn get languageCode => text()();
  TextColumn get title => text()();
  IntColumn get startMs => integer()();
  IntColumn get endMs => integer()();
  TextColumn get transcriptJson => text()();
  TextColumn get audioBlobHash => text().references(AssetBlobs, #sha256)();
  TextColumn get thumbBlobHash => text().nullable()();
  BoolColumn get isSourceDetached => boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class Flashcards extends Table {
  TextColumn get id => text()();
  TextColumn get languageCode => text()();
  TextColumn get cardType => text()(); // 'word' | 'phrase' | 'subtitle' | 'clip'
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
  Set<Column> get primaryKey => {id};
}

class ReviewLogs extends Table {
  TextColumn get id => text()();
  TextColumn get cardId => text().references(Flashcards, #id, onDelete: KeyAction.cascade)();
  TextColumn get sourceModule => text()(); // 'flashcard' | 'dictation'
  IntColumn get rating => integer()(); // 1: Forgot | 3: Easy
  IntColumn get elapsedMs => integer().nullable()();
  IntColumn get reviewedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class LanguageProfiles extends Table {
  TextColumn get languageCode => text()();
  TextColumn get cefrLevel => text().withDefault(const Constant('B1'))();
  BoolColumn get packInstalled => boolean().withDefault(const Constant(false))();
  TextColumn get packVersion => text().nullable()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {languageCode};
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
  ],
)
class EchoDatabase extends _$EchoDatabase {
  EchoDatabase(super.e);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createAll();
          await customStatement(
            'CREATE UNIQUE INDEX idx_media_unique_source '
            'ON media_items(source_scheme, source_uri) WHERE is_deleted = 0;',
          );
          await customStatement(
            'CREATE VIRTUAL TABLE subtitle_fts USING fts5('
            'media_id UNINDEXED, cue_index UNINDEXED, language_code UNINDEXED, '
            'cue_text, cue_trans);',
          );
        },
      );
}
