import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'import_repository.dart';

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

/// Injectable SMB low-level transport seam (`TcpAndUncSmbTransport` in production,
/// `InMemorySmbTransport` in tests).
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

/// Live saved connection list used by Import Center count badges.
final remoteConnectionsProvider =
    FutureProvider.family<List<VfsConnectionConfig>, VfsProtocol>(
  (ref, protocol) async {
    final result = await ref
        .watch(remoteConnectionRepositoryProvider)
        .listConnections(protocol: protocol);
    return result.valueOrNull ?? const <VfsConnectionConfig>[];
  },
);

/// Factory producing protocol-specific [VfsAdapter] instances.
final vfsAdapterFactoryProvider = Provider<VfsAdapterFactory>((ref) {
  final client = ref.watch(vfsHttpClientProvider);
  final smbTransport = ref.watch(smbTransportProvider);
  final isWindows = ref.watch(smbEnableWindowsUncProvider);
  return (config, credentials) {
    if (config.protocol == VfsProtocol.smb) {
      return SmbVfsAdapter(
        config: config,
        credentials: credentials,
        transport: smbTransport,
        isWindows: isWindows,
      );
    }
    return WebDavVfsAdapter(
      config: config,
      credentials: credentials,
      httpClient: client,
    );
  };
});

/// Direct stream URL prober for `.m3u8` / `.mp4` / audio HTTP links.
final streamUrlValidatorProvider = Provider<StreamUrlValidator>((ref) {
  return StreamUrlValidator(
    httpClient: ref.watch(vfsHttpClientProvider),
  );
});

/// RSS 2.0 / Atom podcast parser, subscriber, and incremental refresher.
final rssPodcastServiceProvider = Provider<RssPodcastService>((ref) {
  return RssPodcastService(
    db: ref.watch(importDatabaseProvider),
    connections: ref.watch(remoteConnectionRepositoryProvider),
    httpClient: ref.watch(vfsHttpClientProvider),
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
