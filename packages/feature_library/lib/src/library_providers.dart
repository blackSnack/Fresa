import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'application/library_port.dart';
import 'demo_seeder.dart';
import 'library_models.dart';
import 'library_repository.dart';
import 'smart_delete_service.dart';

/// Shared database provider expected to be overridden at app root `ProviderScope`.
final libraryDatabaseProvider = Provider<EchoDatabase>((ref) {
  throw UnimplementedError('libraryDatabaseProvider must be overridden');
});

/// Shared domain event bus expected to be overridden at app root `ProviderScope`.
final libraryEventBusProvider = Provider<DomainEventBus>((ref) {
  throw UnimplementedError('libraryEventBusProvider must be overridden');
});

final subtitlePayloadStoreProvider = Provider<SubtitlePayloadStore>((ref) {
  return InMemorySubtitlePayloadStore();
});

final sourceExistsCheckProvider = Provider<SourceExistsCheck?>((ref) => null);

final libraryCasAssetStoreProvider = Provider<CasAssetStore>((ref) {
  return CasAssetStore(db: ref.watch(libraryDatabaseProvider));
});

final smartDeleteServiceProvider = Provider<SmartDeleteService>((ref) {
  return SmartDeleteService(
    db: ref.watch(libraryDatabaseProvider),
    casStore: ref.watch(libraryCasAssetStoreProvider),
    eventBus: ref.watch(libraryEventBusProvider),
  );
});

/// Pure-Dart Smart Delete port used by confirmation workflows and tests.
final smartDeletePortProviderInLibrary = Provider<SmartDeleteDataPort>(
  (ref) => ref.watch(smartDeleteServiceProvider),
);

/// Authoritative subtitle snapshot port shared with player & dictation.
final librarySubtitleSnapshotPortProvider = Provider<SubtitleSnapshotPort>(
  (ref) => SubtitleRepository(db: ref.watch(libraryDatabaseProvider)),
);

final libraryRepositoryProvider = Provider<LibraryRepository>((ref) {
  return LibraryRepository(
    db: ref.watch(libraryDatabaseProvider),
    snapshotPort: ref.watch(librarySubtitleSnapshotPortProvider),
    activeLanguageCode: ref.watch(libraryActiveLanguageCodeProvider),
    cefrLevel: ref.watch(libraryActiveLevelLabelProvider),
    sourceExistsCheck: ref.watch(sourceExistsCheckProvider),
    eventBus: ref.watch(libraryEventBusProvider),
  );
});

/// Pure-Dart Library port isolating `LibraryHomeView`, `MediaDetailView`,
/// `SeriesDetailView`, and Drift-free widget tests from `EchoDatabase`.
final libraryDataPortProvider = Provider<LibraryDataPort>(
  (ref) => ref.watch(libraryRepositoryProvider),
);

/// Active study language label shown in the Library header pill (`资料库`).
final libraryActiveLanguageCodeProvider = StateProvider<String>((ref) => 'en');
final libraryActiveLanguageNameProvider = StateProvider<String>((ref) => '英语');
final libraryActiveLevelLabelProvider = StateProvider<String>((ref) => 'A1');

/// Loads a persisted CAS image for a Library card. Missing or unreadable blobs
/// resolve to null so the card can render its normal V6 cover fallback.
final libraryCoverBytesProvider =
    FutureProvider.family<Uint8List?, String>((ref, hash) async {
  if (hash.trim().isEmpty) return null;
  try {
    return await ref.watch(libraryCasAssetStoreProvider).readBytes(hash);
  } catch (_) {
    return null;
  }
});

final assetStringLoaderProvider = Provider<AssetStringLoader>((ref) {
  return (path) => rootBundle.loadString(path);
});

final demoSeederProvider = Provider<DemoSeeder>((ref) {
  return DemoSeeder(
    db: ref.watch(libraryDatabaseProvider),
    loadAssetString: ref.watch(assetStringLoaderProvider),
    payloadStore: ref.watch(subtitlePayloadStoreProvider),
  );
});

/// Controls whether the legacy bundled demo video is automatically seeded on
/// an empty library. Defaults to `true` for isolated tests; production app
/// overrides this to `false` so only real user media is shown.
final seedBundledDemoProvider = Provider<bool>((ref) => true);

final libraryFilterProvider =
    StateProvider<MediaFilter>((ref) => MediaFilter.all);
final librarySortProvider =
    StateProvider<LibrarySort>((ref) => LibrarySort.recent);
final librarySelectedGroupIdProvider = StateProvider<String?>((ref) => null);
final librarySearchQueryProvider = StateProvider<String>((ref) => '');
final libraryIsGridViewProvider = StateProvider<bool>((ref) => true);

/// Optional hook that lazily probes duration/cover metadata for older local
/// imports whose media row still has a zero duration or missing thumbnail.
/// Wired at the app root where the native metadata probe is available.
typedef LibraryMetadataBackfiller = Future<bool> Function(LibraryEntry entry);

final libraryMetadataBackfillerProvider =
    Provider<LibraryMetadataBackfiller?>((ref) => null);

/// Incrementing counter to trigger reload after mutations or domain events.
final libraryRefreshTickProvider = StateProvider<int>((ref) => 0);

final libraryCustomGroupsProvider =
    FutureProvider<List<LibraryCustomGroup>>((ref) async {
  ref.watch(libraryRefreshTickProvider);
  final port = ref.watch(libraryDataPortProvider);
  final res = await port.loadCustomGroups();
  return res.fold(
    onOk: (v) => v,
    onErr: (_) => const <LibraryCustomGroup>[],
  );
});

final libraryEntriesProvider = FutureProvider<List<LibraryEntry>>((ref) async {
  ref.watch(libraryRefreshTickProvider);
  if (ref.watch(seedBundledDemoProvider)) {
    final seeder = ref.watch(demoSeederProvider);
    await seeder.seedIfNeeded();
  }

  final port = ref.watch(libraryDataPortProvider);
  final res = await port.loadLibraryEntries(
    filter: ref.watch(libraryFilterProvider),
    customGroupId: ref.watch(librarySelectedGroupIdProvider),
    sort: ref.watch(librarySortProvider),
    searchQuery: ref.watch(librarySearchQueryProvider),
  );
  return res.fold(onOk: (v) => v, onErr: (_) => const <LibraryEntry>[]);
});

final mediaDetailProvider =
    FutureProvider.family<Result<MediaDetailSnapshot, EchoError>, String>(
        (ref, mediaId) async {
  ref.watch(libraryRefreshTickProvider);
  final port = ref.watch(libraryDataPortProvider);
  return port.loadMediaDetail(mediaId);
});

final seriesDetailProvider =
    FutureProvider.family<Result<SeriesDetailSnapshot, EchoError>, String>(
        (ref, containerId) async {
  ref.watch(libraryRefreshTickProvider);
  final port = ref.watch(libraryDataPortProvider);
  return port.loadSeriesDetail(containerId);
});
