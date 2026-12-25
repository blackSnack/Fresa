import 'dart:io';
import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';

import 'database_connection_pool.dart';
import 'sqlite_asset_ledger_adapter.dart';
import 'sqlite_blind_gloss_adapters.dart';
import 'sqlite_container_group_adapter.dart';
import 'sqlite_global_storage_adapter.dart';
import 'sqlite_learning_record_adapter.dart';
import 'sqlite_media_library_adapter.dart';
import 'sqlite_smart_delete_adapter.dart';
import 'sqlite_subtitle_snapshot_adapter.dart';
import 'storage_paths.dart';

/// Composition-root facade bundling all Stage 2.95 SQLite/WAL storage port
/// implementations without exposing Drift database classes or generated rows
/// outside `adapter_storage` (ADR-0007, ADR-0008).
final class SqliteStorageBundle {
  SqliteStorageBundle._({
    required StorageDatabasePool pool,
    required this.globalStorage,
    required this.lifecycle,
    required this.mediaLibrary,
    required this.containerAndGroup,
    required this.learningRecords,
    required this.assetLedger,
    required this.smartDelete,
    required this.personalFamiliarity,
    required this.cueGlossCache,
    required this.subtitleSnapshot,
  }) : _pool = pool;

  /// Creates a storage bundle rooted at [rootDir] hosting `global.sqlite`,
  /// `study_<lang>.sqlite`, `PersistentAssets/<lang>/`, and `SharedDownloads/`.
  factory SqliteStorageBundle.open({
    required Directory rootDir,
    CredentialCipher? cipher,
    Future<Uint8List> Function()? deviceKeyLoader,
    SourceAvailabilityCheck? sourceExistsCheck,
    DomainEventBus? eventBus,
    bool persistFiles = true,
  }) {
    final pool = StorageDatabasePool(rootDir: rootDir);
    return SqliteStorageBundle._(
      pool: pool,
      globalStorage: SqliteGlobalStorageAdapter(
        pool: pool,
        cipher: cipher,
        deviceKeyLoader: deviceKeyLoader,
      ),
      lifecycle: SqliteStudyLibraryLifecycleAdapter(pool: pool),
      mediaLibrary: SqliteMediaLibraryAdapter(
        pool: pool,
        sourceExistsCheck: sourceExistsCheck,
        eventBus: eventBus,
        persistFiles: persistFiles,
      ),
      containerAndGroup: SqliteContainerGroupAdapter(
        pool: pool,
        sourceExistsCheck: sourceExistsCheck,
        eventBus: eventBus,
        persistFiles: persistFiles,
      ),
      learningRecords: SqliteLearningRecordAdapter(
        pool: pool,
        persistFiles: persistFiles,
      ),
      assetLedger: SqliteAssetLedgerAdapter(
        pool: pool,
        persistFiles: persistFiles,
      ),
      smartDelete: SqliteSmartDeleteAdapter(
        pool: pool,
        eventBus: eventBus,
        persistFiles: persistFiles,
      ),
      personalFamiliarity: SqlitePersonalFamiliarityAdapter(pool: pool),
      cueGlossCache: SqliteCueGlossCacheAdapter(pool: pool),
      subtitleSnapshot: SqliteSubtitleSnapshotAdapter(pool: pool),
    );
  }

  /// Creates an isolated in-memory storage bundle without background isolates
  /// so widget tests running under `FakeAsync` execute synchronously against
  /// real SQLite schemas.
  factory SqliteStorageBundle.inMemory({
    required Directory rootDir,
    CredentialCipher? cipher,
    Future<Uint8List> Function()? deviceKeyLoader,
    SourceAvailabilityCheck? sourceExistsCheck,
    DomainEventBus? eventBus,
    bool persistFiles = false,
  }) {
    final pool = StorageDatabasePool.inMemory(
      rootDir: rootDir,
      globalDbFactory: (_) async => GlobalDatabase.inMemory(),
      studyDbFactory: (_, __) async => StudyLibraryDatabase.inMemory(),
    );
    return SqliteStorageBundle._(
      pool: pool,
      globalStorage: SqliteGlobalStorageAdapter(
        pool: pool,
        cipher: cipher,
        deviceKeyLoader: deviceKeyLoader,
      ),
      lifecycle: SqliteStudyLibraryLifecycleAdapter(pool: pool),
      mediaLibrary: SqliteMediaLibraryAdapter(
        pool: pool,
        sourceExistsCheck: sourceExistsCheck,
        eventBus: eventBus,
        persistFiles: persistFiles,
      ),
      containerAndGroup: SqliteContainerGroupAdapter(
        pool: pool,
        sourceExistsCheck: sourceExistsCheck,
        eventBus: eventBus,
        persistFiles: persistFiles,
      ),
      learningRecords: SqliteLearningRecordAdapter(
        pool: pool,
        persistFiles: persistFiles,
      ),
      assetLedger: SqliteAssetLedgerAdapter(
        pool: pool,
        persistFiles: persistFiles,
      ),
      smartDelete: SqliteSmartDeleteAdapter(
        pool: pool,
        eventBus: eventBus,
        persistFiles: persistFiles,
      ),
      personalFamiliarity: SqlitePersonalFamiliarityAdapter(pool: pool),
      cueGlossCache: SqliteCueGlossCacheAdapter(pool: pool),
      subtitleSnapshot: SqliteSubtitleSnapshotAdapter(pool: pool),
    );
  }

  final StorageDatabasePool _pool;

  final GlobalStoragePort globalStorage;
  final StudyLibraryLifecyclePort lifecycle;
  final MediaLibraryPort mediaLibrary;
  final ContainerAndGroupPort containerAndGroup;
  final LearningRecordPort learningRecords;
  final AssetLedgerPort assetLedger;
  final SmartDeletePort smartDelete;
  final PersonalFamiliarityStorePort personalFamiliarity;
  final CueGlossCachePort cueGlossCache;
  final SubtitleSnapshotPort subtitleSnapshot;

  StoragePaths get paths => _pool.paths;

  /// Closes `global.sqlite` and all open per-library background isolates.
  Future<Result<void, EchoError>> closeAll() => _pool.closeAll();
}
