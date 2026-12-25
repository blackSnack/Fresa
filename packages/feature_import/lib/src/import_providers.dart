import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'import_repository.dart';
import 'remote_connection_repository.dart';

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

/// Shared database provider overridden at app root or in feature tests.
final importDatabaseProvider = Provider<EchoDatabase>((ref) {
  throw UnimplementedError('importDatabaseProvider must be overridden');
});

/// Shared domain event bus provider overridden at app root or in feature tests.
final importEventBusProvider = Provider<DomainEventBus>((ref) {
  throw UnimplementedError('importEventBusProvider must be overridden');
});

/// Zero-copy local file & iOS Security-Scoped Bookmark seam.
final securityBookmarkServiceProvider =
    Provider<SecurityBookmarkService>((ref) {
  return const LocalPathBookmarkService();
});

/// Shared CAS seam used to persist first-frame JPEGs for local video imports.
final importCasAssetStoreProvider = Provider<CasAssetStore>((ref) {
  return CasAssetStore(db: ref.watch(importDatabaseProvider));
});

/// Platform metadata seam. The app overrides this with [EngineMediaMetadataProbe].
final importMediaMetadataProbeProvider = Provider<MediaMetadataProbe>((ref) {
  return const UnavailableMediaMetadataProbe();
});

final importRepositoryProvider = Provider<ImportRepository>((ref) {
  return ImportRepository(
    db: ref.watch(importDatabaseProvider),
    eventBus: ref.watch(importEventBusProvider),
    bookmarkService: ref.watch(securityBookmarkServiceProvider),
    metadataProbe: ref.watch(importMediaMetadataProbeProvider),
    casStore: ref.watch(importCasAssetStoreProvider),
  );
});

/// Pure-Dart import port isolating Import Center & series wizard views and
/// Drift-free widget tests from `EchoDatabase`.
final importDataPortProvider = Provider<ImportDataPort>(
  (ref) => ref.watch(importRepositoryProvider),
);

/// Active target study language shown in Import Center header (`导入到：...`).
final importActiveLanguageCodeProvider = StateProvider<String>((ref) => 'en');
final importActiveLanguageNameProvider = StateProvider<String>((ref) => '英语');

/// Injectable SMB low-level transport seam overridden by the composition root.
final smbTransportProvider = Provider<SmbTransport?>((ref) => null);

/// Whether the composition root runs on Windows and permits UNC SMB fallback.
/// Overridden in `apps/echo_app` from the single `DeviceClass` signal source.
final smbEnableWindowsUncProvider = Provider<bool>((_) => false);

/// Injectable HTTP client seam shared across VFS, RSS, and Stream validation.
final vfsHttpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// Encrypted remote connection repository persisted in `remote_connections`.
final remoteConnectionRepositoryProvider =
    Provider<RemoteConnectionRepository>((ref) {
  return RemoteConnectionRepository(
    db: ref.watch(importDatabaseProvider),
  );
});

/// Live saved connection list used by Import Center count badges and RSS list.
final remoteConnectionsProvider =
    FutureProvider.family<List<VfsConnectionConfig>, VfsProtocol>(
  (ref, protocol) async {
    final result = await ref
        .watch(remoteConnectionRepositoryProvider)
        .listConnections(protocol: protocol);
    return result.valueOrNull ?? const <VfsConnectionConfig>[];
  },
);

/// Port placeholder producing protocol-specific [VfsAdapter] instances.
/// MUST be overridden by the composition root (`apps/echo_app`) using
/// concrete adapters from `adapter_sources`.
final vfsAdapterFactoryProvider = Provider<VfsAdapterFactory>((ref) {
  throw UnimplementedError(
    'vfsAdapterFactoryProvider must be overridden by the composition root',
  );
});

/// Port placeholder for direct stream URL probing.
/// MUST be overridden by the composition root (`apps/echo_app`) using
/// `HttpStreamUrlValidator` from `adapter_sources`.
final streamUrlValidatorProvider = Provider<StreamUrlValidator>((ref) {
  throw UnimplementedError(
    'streamUrlValidatorProvider must be overridden by the composition root',
  );
});

/// Port placeholder for RSS 2.0 / Atom feed fetching & parsing.
/// MUST be overridden by the composition root (`apps/echo_app`) using
/// `HttpRssFeedClient` from `adapter_sources`.
final rssFeedClientProvider = Provider<RssFeedClient>((ref) {
  throw UnimplementedError(
    'rssFeedClientProvider must be overridden by the composition root',
  );
});

/// RSS 2.0 / Atom podcast subscriber, standalone episode importer, and refresher.
final rssPodcastServiceProvider = Provider<RssPodcastService>((ref) {
  return RssPodcastService(
    feedClient: ref.watch(rssFeedClientProvider),
    connections: ref.watch(remoteConnectionRepositoryProvider),
    libraryStore: DriftPodcastLibraryStore(
      db: ref.watch(importDatabaseProvider),
    ),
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

/// Mobile gallery video picker seam (defaults to delegating to [localMediaPickerProvider]).
final localGalleryPickerProvider = Provider<LocalGalleryPicker>((ref) {
  final filePicker = ref.watch(localMediaPickerProvider);
  return () => filePicker(mediaType: 'video', allowMultiple: true);
});
