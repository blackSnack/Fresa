import 'dart:io';
import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_srs/engine_srs.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:engine_vfs/engine_vfs.dart';

import 'database_connection_pool.dart';
import 'sqlite_asset_ledger_adapter.dart';
import 'sqlite_blind_gloss_adapters.dart';
import 'sqlite_container_group_adapter.dart';
import 'sqlite_global_port_adapters.dart';
import 'sqlite_global_storage_adapter.dart';
import 'sqlite_learning_record_adapter.dart';
import 'sqlite_library_and_import_adapters.dart';
import 'sqlite_media_library_adapter.dart';
import 'sqlite_smart_delete_adapter.dart';
import 'sqlite_study_and_settings_adapters.dart';
import 'sqlite_subtitle_repository_adapter.dart';
import 'sqlite_subtitle_snapshot_adapter.dart';
import 'storage_paths.dart';

/// Composition-root facade bundling all Stage 2.95 SQLite/WAL storage port
/// implementations without exposing Drift database classes or generated rows
/// outside `adapter_storage` (ADR-0007, ADR-0008).
final class SqliteStorageBundle {
  SqliteStorageBundle._({
    required StorageDatabasePool pool,
    required DomainEventBus? eventBus,
    required bool persistFiles,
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
    required this.globalSettingsStore,
    required this.globalSecretStore,
    required this.serviceProviderStore,
    required this.providerQuota,
    required this.settingsProviderCatalog,
    required this.remoteConnections,
  })  : _pool = pool,
        _eventBus = eventBus,
        _persistFiles = persistFiles;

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
    final globalStorage = SqliteGlobalStorageAdapter(
      pool: pool,
      cipher: cipher,
      deviceKeyLoader: deviceKeyLoader,
    );
    final globalSecretStore =
        SqliteGlobalSecretStoreAdapter(globalStorage: globalStorage);
    final serviceProviderStore = SqliteServiceProviderStoreAdapter(
      pool: pool,
      globalStorage: globalStorage,
      secretStore: globalSecretStore,
    );
    final providerQuota =
        SqliteProviderQuotaAdapter(globalStorage: globalStorage);
    return SqliteStorageBundle._(
      pool: pool,
      eventBus: eventBus,
      persistFiles: persistFiles,
      globalStorage: globalStorage,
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
      globalSettingsStore:
          SqliteGlobalSettingsStoreAdapter(globalStorage: globalStorage),
      globalSecretStore: globalSecretStore,
      serviceProviderStore: serviceProviderStore,
      providerQuota: providerQuota,
      settingsProviderCatalog: SqliteSettingsProviderCatalogAdapter(
        store: serviceProviderStore,
        quotaTracker: providerQuota,
      ),
      remoteConnections: SqliteRemoteConnectionStoreAdapter(
        pool: pool,
        globalStorage: globalStorage,
        deviceKeyResolver: globalStorage.resolveOrCreateDeviceKey,
        cipher: cipher,
      ),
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
    final globalStorage = SqliteGlobalStorageAdapter(
      pool: pool,
      cipher: cipher,
      deviceKeyLoader: deviceKeyLoader,
    );
    final globalSecretStore =
        SqliteGlobalSecretStoreAdapter(globalStorage: globalStorage);
    final serviceProviderStore = SqliteServiceProviderStoreAdapter(
      pool: pool,
      globalStorage: globalStorage,
      secretStore: globalSecretStore,
    );
    final providerQuota =
        SqliteProviderQuotaAdapter(globalStorage: globalStorage);
    return SqliteStorageBundle._(
      pool: pool,
      eventBus: eventBus,
      persistFiles: persistFiles,
      globalStorage: globalStorage,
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
      globalSettingsStore:
          SqliteGlobalSettingsStoreAdapter(globalStorage: globalStorage),
      globalSecretStore: globalSecretStore,
      serviceProviderStore: serviceProviderStore,
      providerQuota: providerQuota,
      settingsProviderCatalog: SqliteSettingsProviderCatalogAdapter(
        store: serviceProviderStore,
        quotaTracker: providerQuota,
      ),
      remoteConnections: SqliteRemoteConnectionStoreAdapter(
        pool: pool,
        globalStorage: globalStorage,
        deviceKeyResolver: globalStorage.resolveOrCreateDeviceKey,
        cipher: cipher,
      ),
    );
  }

  final StorageDatabasePool _pool;
  final DomainEventBus? _eventBus;
  final bool _persistFiles;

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
  final AppSettingStorePort globalSettingsStore;
  final SecretStore globalSecretStore;
  final ServiceProviderStorePort serviceProviderStore;
  final ProviderQuotaPort providerQuota;
  final SettingsProviderCatalogPort settingsProviderCatalog;
  final RemoteConnectionStore remoteConnections;

  StoragePaths get paths => _pool.paths;

  CasAssetStorePort casAssetStoreFor(StudyLibraryId libraryId) =>
      SqliteCasAssetStoreAdapter(
        libraryId: libraryId,
        assetLedger: assetLedger,
      );

  MediaMetadataWritePort mediaMetadataWriteFor(StudyLibraryId libraryId) =>
      SqliteMediaMetadataWriteAdapter(
        libraryId: libraryId,
        mediaLibrary: mediaLibrary,
        containerAndGroup: containerAndGroup,
      );

  SubtitlePayloadStore subtitlePayloadStoreFor(StudyLibraryId libraryId) =>
      SqliteSubtitlePayloadStoreAdapter(
        pool: _pool,
        libraryId: libraryId,
      );

  SubtitleRepository subtitleRepositoryFor(StudyLibraryId libraryId) =>
      SqliteSubtitleRepositoryAdapter(
        pool: _pool,
        libraryId: libraryId,
        persistFiles: _persistFiles,
      );

  LibraryDataPort libraryDataFor(
    StudyLibraryId libraryId, {
    String cefrLevel = 'B1',
  }) =>
      SqliteLibraryDataAdapter(
        libraryId: libraryId,
        mediaLibrary: mediaLibrary,
        containerAndGroup: containerAndGroup,
        snapshotPort: subtitleSnapshot,
        cefrLevel: cefrLevel,
      );

  SmartDeleteDataPort smartDeleteDataFor(StudyLibraryId libraryId) =>
      SqliteSmartDeleteDataAdapter(
        libraryId: libraryId,
        smartDelete: smartDelete,
      );

  PodcastLibraryStore podcastLibraryStoreFor(StudyLibraryId libraryId) =>
      SqlitePodcastLibraryStoreAdapter(
        pool: _pool,
        libraryId: libraryId,
      );

  ImportDataPort importDataFor(
    StudyLibraryId libraryId, {
    SecurityBookmarkService? bookmarkService,
    MediaMetadataProbe? metadataProbe,
    LanguagePackRegistry? languagePackRegistry,
  }) =>
      SqliteImportDataAdapter(
        pool: _pool,
        libraryId: libraryId,
        globalStorage: globalStorage,
        assetLedger: assetLedger,
        subtitleRepo: SqliteSubtitleRepositoryAdapter(
          pool: _pool,
          libraryId: libraryId,
          persistFiles: _persistFiles,
        ),
        eventBus: _eventBus,
        bookmarkService: bookmarkService,
        metadataProbe: metadataProbe,
        languagePackRegistry: languagePackRegistry,
      );

  LanguageProfileService languageProfileService({
    LanguagePackRegistry? languagePackRegistry,
  }) =>
      SqliteLanguageProfileServiceAdapter(
        pool: _pool,
        globalStorage: globalStorage,
        lifecycle: lifecycle,
        eventBus: _eventBus,
        languagePackRegistry: languagePackRegistry,
      );

  FlashcardRepository flashcardRepositoryFor(
    StudyLibraryId libraryId, {
    ReviewSchedulerPort? scheduler,
  }) =>
      SqliteFlashcardRepositoryAdapter(
        pool: _pool,
        libraryId: libraryId,
        globalStorage: globalStorage,
        eventBus: _eventBus,
        scheduler: scheduler,
        persistFiles: _persistFiles,
      );

  SettingsPort settingsPort({
    LanguagePackRegistry? languagePackRegistry,
  }) =>
      SqliteSettingsPortAdapter(
        pool: _pool,
        globalStorage: globalStorage,
        lifecycle: lifecycle,
        profileService: languageProfileService(
          languagePackRegistry: languagePackRegistry,
        ),
        eventBus: _eventBus,
      );

  SettingsStorageMaintenancePort storageMaintenanceFor(
    StudyLibraryId libraryId,
  ) =>
      SqliteStorageMaintenanceAdapter(
        pool: _pool,
        libraryId: libraryId,
        assetLedger: assetLedger,
        storageRoot: _persistFiles ? _pool.paths.rootDir : null,
      );

  /// Closes `global.sqlite` and all open per-library background isolates.
  Future<Result<void, EchoError>> closeAll() => _pool.closeAll();
}
