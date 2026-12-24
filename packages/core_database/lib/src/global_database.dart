import 'dart:io';

import 'package:drift/drift.dart';

import 'sqlite_open_helper.dart';

part 'global_database.g.dart';

/// Global key-value application preferences and active study library pointer.
@DataClassName('GlobalAppSettingRow')
class GlobalAppSettings extends Table {
  @override
  String get tableName => 'app_settings';

  TextColumn get key => text()();
  TextColumn get valueJson => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Display mirror of each study language's level badge (ADR-0005).
///
/// Authoritative profiles live inside each `study_<lang>.sqlite`.
@DataClassName('LanguageLevelMirrorRow')
class LanguageLevelMirrors extends Table {
  @override
  String get tableName => 'language_level_mirrors';

  TextColumn get languageCode => text()();
  TextColumn get levelLabel => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {languageCode};
}

/// Global reusable remote source configurations (`smb`, `webdav`, `rss`).
@DataClassName('GlobalRemoteConnectionRow')
class GlobalRemoteConnections extends Table {
  @override
  String get tableName => 'remote_connections';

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

/// Global modular service provider instances.
@DataClassName('GlobalServiceProviderInstanceRow')
class GlobalServiceProviderInstances extends Table {
  @override
  String get tableName => 'service_provider_instances';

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

/// Global encrypted credentials referenced by `credential_ref`.
@DataClassName('GlobalServiceSecretRow')
class GlobalServiceSecrets extends Table {
  @override
  String get tableName => 'service_secrets';

  TextColumn get secretRef => text()();
  IntColumn get cipherVersion => integer().withDefault(const Constant(1))();
  BlobColumn get ciphertextBlob => blob()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {secretRef};
}

/// Full remote downloads shared across study libraries (ADR-0005, D20/D21).
@DataClassName('SharedDownloadRow')
class SharedDownloads extends Table {
  @override
  String get tableName => 'shared_downloads';

  TextColumn get id => text()();
  TextColumn get downloadKey => text().unique()();
  TextColumn get localRelPath => text()();
  IntColumn get byteSize => integer()();
  TextColumn get mimeType => text()();
  TextColumn get sourceConnId => text().nullable()();
  TextColumn get sourceUri => text()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Explicit per-library reference ledger for [SharedDownloads].
///
/// Removing a connection never clears download refs; physical files are only
/// deleted asynchronously after the last reference is released.
@DataClassName('SharedDownloadRefRow')
class SharedDownloadRefs extends Table {
  @override
  String get tableName => 'shared_download_refs';

  TextColumn get downloadId => text()
      .references(SharedDownloads, #id, onDelete: KeyAction.restrict)();
  TextColumn get libraryId => text()();
  TextColumn get ownerId => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {downloadId, libraryId, ownerId};
}

/// Physical `global.sqlite` schema for Stage 2.95 (ADR-0005, ADR-0008, D25).
///
/// Intentionally starts fresh at `schemaVersion = 1` with zero legacy v4
/// migration logic.
@DriftDatabase(
  tables: [
    GlobalAppSettings,
    LanguageLevelMirrors,
    GlobalRemoteConnections,
    GlobalServiceProviderInstances,
    GlobalServiceSecrets,
    SharedDownloads,
    SharedDownloadRefs,
  ],
)
class GlobalDatabase extends _$GlobalDatabase {
  GlobalDatabase(super.e);

  /// Creates an isolated in-memory global database for tests.
  factory GlobalDatabase.inMemory() => GlobalDatabase(openSqliteInMemory());

  /// Opens `global.sqlite` on a dedicated background isolate with WAL enabled.
  static Future<GlobalDatabase> openFile(File file) async =>
      GlobalDatabase(await openSqliteInBackground(file));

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
            'CREATE INDEX idx_global_providers_domain '
            'ON service_provider_instances(domain, priority);',
          );
          await customStatement(
            'CREATE INDEX idx_shared_download_refs_library '
            'ON shared_download_refs(library_id, owner_id);',
          );
        },
      );
}
