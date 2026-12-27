import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:riverpod/riverpod.dart';

typedef LocalMediaPicker = Future<PickedLocalFiles?> Function({
  required String mediaType,
  required bool allowMultiple,
});

typedef LocalFolderPicker = Future<String?> Function();
typedef LocalGalleryPicker = Future<PickedLocalFiles?> Function();
typedef VfsAdapterFactory = VfsAdapter Function(
  VfsConnectionConfig config,
  VfsCredentials? credentials,
);

/// Fail-fast composition-root placeholder for the shared domain event bus.
final importEventBusProvider = Provider<DomainEventBus>(
  (ref) => requirePortOverride(
    'importEventBusProvider',
    moduleName: 'feature_import',
  ),
);

/// Fail-fast composition-root placeholder for iOS Security-Scoped Bookmarks
/// and local zero-copy path resolution.
final securityBookmarkServiceProvider = Provider<SecurityBookmarkService>(
  (ref) => requirePortOverride(
    'securityBookmarkServiceProvider',
    moduleName: 'feature_import',
  ),
);

/// Fail-fast composition-root placeholder for CAS asset persistence.
final importCasAssetStoreProvider = Provider<CasAssetStorePort>(
  (ref) => requirePortOverride(
    'importCasAssetStoreProvider',
    moduleName: 'feature_import',
  ),
);

/// Fail-fast composition-root placeholder for media duration/thumbnail probing.
final importMediaMetadataProbeProvider = Provider<MediaMetadataProbe>(
  (ref) => requirePortOverride(
    'importMediaMetadataProbeProvider',
    moduleName: 'feature_import',
  ),
);

/// Fail-fast composition-root placeholder for Import persistence & ingestion.
final importRepositoryProvider = Provider<ImportDataPort>(
  (ref) => requirePortOverride(
    'importRepositoryProvider',
    moduleName: 'feature_import',
  ),
);

/// Pure-Dart import port isolating views and tests from concrete storage.
final importDataPortProvider = Provider<ImportDataPort>(
  (ref) => ref.watch(importRepositoryProvider),
);

/// Fail-fast composition-root placeholder for global remote connection storage.
final remoteConnectionStoreProvider = Provider<RemoteConnectionStore>(
  (ref) => requirePortOverride(
    'remoteConnectionStoreProvider',
    moduleName: 'feature_import',
  ),
);

/// Alias for [remoteConnectionStoreProvider] preserving existing wiring names.
final remoteConnectionRepositoryProvider = Provider<RemoteConnectionStore>(
  (ref) => ref.watch(remoteConnectionStoreProvider),
);

/// Fail-fast composition-root placeholder for podcast library persistence.
final podcastLibraryStoreProvider = Provider<PodcastLibraryStore>(
  (ref) => requirePortOverride(
    'podcastLibraryStoreProvider',
    moduleName: 'feature_import',
  ),
);

/// Active target study language code shown in Import Center (`导入到：...`).
final importActiveLanguageCodeProvider = StateProvider<String>((ref) => 'en');

/// Active target study language display name derived dynamically from
/// [languagePackRegistryProvider] (supports synthetic packs such as `fr`).
final importActiveLanguageNameProvider = StateProvider<String>((ref) {
  final code = ref.watch(importActiveLanguageCodeProvider);
  final registry = ref.watch(languagePackRegistryProvider);
  return registry.displayNameOrNull(code) ?? code;
});

/// Injectable SMB low-level transport seam overridden by the composition root.
final smbTransportProvider = Provider<SmbTransport?>((ref) => null);

/// Whether the composition root runs on Windows and permits UNC SMB fallback.
/// Overridden in `apps/echo_app` from the single `DeviceClass` signal source.
final smbEnableWindowsUncProvider = Provider<bool>((_) => false);

/// Live saved connection list used by Import Center count badges and RSS list.
final remoteConnectionsProvider =
    FutureProvider.family<List<VfsConnectionConfig>, VfsProtocol>(
  (ref, protocol) async {
    final result = await ref
        .watch(remoteConnectionStoreProvider)
        .listConnections(protocol: protocol);
    return result.valueOrNull ?? const <VfsConnectionConfig>[];
  },
);

/// Fail-fast port placeholder producing protocol-specific [VfsAdapter]s.
final vfsAdapterFactoryProvider = Provider<VfsAdapterFactory>(
  (ref) => requirePortOverride(
    'vfsAdapterFactoryProvider',
    moduleName: 'feature_import',
  ),
);

/// Fail-fast port placeholder for direct stream URL probing.
final streamUrlValidatorProvider = Provider<StreamUrlValidator>(
  (ref) => requirePortOverride(
    'streamUrlValidatorProvider',
    moduleName: 'feature_import',
  ),
);

/// Fail-fast port placeholder for RSS 2.0 / Atom feed fetching & parsing.
final rssFeedClientProvider = Provider<RssFeedClient>(
  (ref) => requirePortOverride(
    'rssFeedClientProvider',
    moduleName: 'feature_import',
  ),
);

/// RSS 2.0 / Atom podcast subscriber, standalone episode importer, and refresher.
final rssPodcastServiceProvider = Provider<RssPodcastService>((ref) {
  return RssPodcastService(
    feedClient: ref.watch(rssFeedClientProvider),
    connections: ref.watch(remoteConnectionStoreProvider),
    libraryStore: ref.watch(podcastLibraryStoreProvider),
    eventBus: ref.watch(importEventBusProvider),
  );
});

/// Platform file picker seam for videos, audios, and paired subtitles.
final localMediaPickerProvider = Provider<LocalMediaPicker>((ref) {
  return ({required mediaType, required allowMultiple}) async => null;
});

/// Platform directory picker seam for non-recursive virtual series folders.
final localFolderPickerProvider = Provider<LocalFolderPicker>((ref) {
  return () async => null;
});

/// Mobile gallery video picker seam (iOS/iPadOS Photos library picker).
/// Composition root overrides with the platform Photos picker; never delegates
/// to [localMediaPickerProvider] (Files picker).
final localGalleryPickerProvider = Provider<LocalGalleryPicker>((ref) {
  return () async => null;
});
