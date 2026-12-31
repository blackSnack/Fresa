import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:riverpod/riverpod.dart';

import 'library_backfill_controller.dart';
import 'library_view_models.dart';
import 'library_vm_mappers.dart';

/// Callback fired when a background backfill task persists a real partial
/// update (for example, a series cover or an individual episode duration) so
/// the library UI can reflect it immediately without waiting for the entire
/// batch to finish (#228).
typedef LibraryBackfillProgressCallback = void Function();

/// Optional hook that lazily probes duration/cover metadata for older local
/// imports whose media row still has a zero duration or missing thumbnail.
typedef LibraryMetadataBackfiller = Future<bool> Function(
  LibraryEntry entry, {
  CancelToken? cancelToken,
  LibraryBackfillProgressCallback? onPartialUpdate,
});

/// UI-safe action facade isolating presentation widgets from `engine_library`
/// ports and DTOs.
final class LibraryUiActions {
  const LibraryUiActions({
    required LibraryDataPort libraryPort,
    CasAssetStorePort? casStore,
    LibraryMetadataBackfiller? backfiller,
  })  : _libraryPort = libraryPort,
        _casStore = casStore,
        _backfiller = backfiller;

  final LibraryDataPort _libraryPort;
  final CasAssetStorePort? _casStore;
  final LibraryMetadataBackfiller? _backfiller;

  bool get hasBackfiller => _backfiller != null;

  Future<Result<void, EchoError>> renameEntry({
    required String entryId,
    required bool isContainer,
    required String title,
  }) =>
      _libraryPort.renameLibraryEntry(
        entryId: entryId,
        isContainer: isContainer,
        title: title,
      );

  Future<Result<LibraryCustomGroupVm, EchoError>> createCustomGroup(
    String title,
  ) async {
    final res = await _libraryPort.createCustomGroup(title);
    return res.map(libraryCustomGroupToVm);
  }

  Future<bool> hasCoverBytes(String hash) async {
    final store = _casStore;
    if (store == null || hash.trim().isEmpty) return false;
    return (await store.readBytes(hash)).valueOrNull != null;
  }

  Future<bool> backfillEntry(
    LibraryEntryVm entry, {
    CancelToken? cancelToken,
    LibraryBackfillProgressCallback? onPartialUpdate,
  }) async {
    final backfiller = _backfiller;
    if (backfiller == null) return false;
    return backfiller(
      libraryEntryFromVm(entry),
      cancelToken: cancelToken,
      onPartialUpdate: onPartialUpdate,
    );
  }
}

/// Fail-fast composition-root placeholder for the shared domain event bus.
final libraryEventBusProvider = Provider<DomainEventBus>(
  (ref) => requirePortOverride(
    'libraryEventBusProvider',
    moduleName: 'feature_library',
  ),
);

/// Fail-fast composition-root placeholder for CAS subtitle payload storage.
final subtitlePayloadStoreProvider = Provider<SubtitlePayloadStore>(
  (ref) => requirePortOverride(
    'subtitlePayloadStoreProvider',
    moduleName: 'feature_library',
  ),
);

/// Optional source-reachability check hook injected by the composition root.
final sourceExistsCheckProvider = Provider<SourceExistsCheck?>((ref) => null);

/// Fail-fast composition-root placeholder for CAS asset reads/releases.
final libraryCasAssetStoreProvider = Provider<CasAssetStorePort>(
  (ref) => requirePortOverride(
    'libraryCasAssetStoreProvider',
    moduleName: 'feature_library',
  ),
);

/// Fail-fast composition-root placeholder for Smart Delete operations.
final smartDeleteServiceProvider = Provider<SmartDeleteDataPort>(
  (ref) => requirePortOverride(
    'smartDeleteServiceProvider',
    moduleName: 'feature_library',
  ),
);

/// Alias port provider for Smart Delete confirmation workflows and tests.
final smartDeletePortProviderInLibrary = Provider<SmartDeleteDataPort>(
  (ref) => ref.watch(smartDeleteServiceProvider),
);

/// Fail-fast composition-root placeholder for authoritative subtitle snapshots.
final librarySubtitleSnapshotPortProvider = Provider<SubtitleSnapshotPort>(
  (ref) => requirePortOverride(
    'librarySubtitleSnapshotPortProvider',
    moduleName: 'feature_library',
  ),
);

/// Fail-fast composition-root placeholder for Library queries & mutations.
final libraryRepositoryProvider = Provider<LibraryDataPort>(
  (ref) => requirePortOverride(
    'libraryRepositoryProvider',
    moduleName: 'feature_library',
  ),
);

/// Pure-Dart Library port isolating views and tests from concrete storage.
final libraryDataPortProvider = Provider<LibraryDataPort>(
  (ref) => ref.watch(libraryRepositoryProvider),
);

/// Fail-fast composition-root placeholder for loading bundled asset text.
final assetStringLoaderProvider = Provider<AssetStringLoader>(
  (ref) => requirePortOverride(
    'assetStringLoaderProvider',
    moduleName: 'feature_library',
  ),
);

/// Fail-fast composition-root placeholder for first-run demo seeding.
final demoSeederProvider = Provider<DemoSeederPort>(
  (ref) => requirePortOverride(
    'demoSeederProvider',
    moduleName: 'feature_library',
  ),
);

/// Active study language code shown in the Library header pill (`资料库`).
final libraryActiveLanguageCodeProvider = StateProvider<String>((ref) => 'en');

/// Active study language display name derived dynamically from
/// [languagePackRegistryProvider] (supports synthetic packs such as `fr`).
final libraryActiveLanguageNameProvider = StateProvider<String>((ref) {
  final code = ref.watch(libraryActiveLanguageCodeProvider);
  final registry = ref.watch(languagePackRegistryProvider);
  return registry.displayNameOrNull(code) ?? code;
});

/// Active study language proficiency label shown in the Library header pill.
final libraryActiveLevelLabelProvider = StateProvider<String>((ref) => 'A1');

/// Loads a persisted CAS image for a Library card. Missing or unreadable blobs
/// resolve to null so the card can render its normal V6 cover fallback.
final libraryCoverBytesProvider =
    FutureProvider.family<Uint8List?, String>((ref, hash) async {
  if (hash.trim().isEmpty) return null;
  try {
    return (await ref.watch(libraryCasAssetStoreProvider).readBytes(hash))
        .valueOrNull;
  } catch (_) {
    return null;
  }
});

/// Controls whether the legacy bundled demo video is automatically seeded on
/// an empty library. Defaults to `false` in production composition root.
final seedBundledDemoProvider = Provider<bool>((ref) => true);

final libraryFilterProvider =
    StateProvider<MediaFilter>((ref) => MediaFilter.all);
final librarySortProvider =
    StateProvider<LibrarySort>((ref) => LibrarySort.recent);
final librarySelectedGroupIdProvider = StateProvider<String?>((ref) => null);
final librarySearchQueryProvider = StateProvider<String>((ref) => '');
final libraryIsGridViewProvider = StateProvider<bool>((ref) => true);

final libraryMetadataBackfillerProvider =
    Provider<LibraryMetadataBackfiller?>((ref) => null);

/// Optional durable quarantine store preventing startup backfill crash loops
/// when a previous process was killed mid-probe (#334).
final libraryBackfillQuarantineStoreProvider =
    Provider<LibraryBackfillQuarantineStore?>((ref) => null);

/// Presentation-layer action facade over `engine_library` ports.
final libraryUiActionsProvider = Provider<LibraryUiActions>((ref) {
  final backfiller = ref.watch(libraryMetadataBackfillerProvider);
  return LibraryUiActions(
    libraryPort: ref.watch(libraryDataPortProvider),
    casStore:
        backfiller == null ? null : ref.watch(libraryCasAssetStoreProvider),
    backfiller: backfiller,
  );
});

/// Incrementing counter to trigger reload after mutations or domain events.
final libraryRefreshTickProvider = StateProvider<int>((ref) => 0);

/// Application-layer coordinator tracking real background metadata/cover
/// backfill status per study library (#228).
final libraryBackfillStateProvider =
    StateNotifierProvider<LibraryBackfillController, LibraryBackfillState>(
  (ref) {
    final controller = LibraryBackfillController(
      initialLibraryCode: ref.read(libraryActiveLanguageCodeProvider),
      readActions: () => ref.read(libraryUiActionsProvider),
      onInvalidateCover: (hash) => ref.invalidate(libraryCoverBytesProvider(hash)),
      onRefreshLibrary: () =>
          ref.read(libraryRefreshTickProvider.notifier).state++,
      quarantineStore: ref.read(libraryBackfillQuarantineStoreProvider),
    );
    ref.listen<String>(
      libraryActiveLanguageCodeProvider,
      (_, next) => controller.syncActiveLibrary(next),
    );
    return controller;
  },
);

final libraryCustomGroupsProvider =
    FutureProvider<List<LibraryCustomGroupVm>>((ref) async {
  ref.watch(libraryRefreshTickProvider);
  final port = ref.watch(libraryDataPortProvider);
  final res = await port.loadCustomGroups();
  return res.fold(
    onOk: (groups) =>
        groups.map(libraryCustomGroupToVm).toList(growable: false),
    onErr: (_) => const <LibraryCustomGroupVm>[],
  );
});

final libraryEntriesProvider =
    FutureProvider<List<LibraryEntryVm>>((ref) async {
  ref.watch(libraryActiveLanguageCodeProvider);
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
  return res.fold(
    onOk: (entries) => entries.map(libraryEntryToVm).toList(growable: false),
    onErr: (_) => const <LibraryEntryVm>[],
  );
});

final mediaDetailProvider =
    FutureProvider.family<Result<MediaDetailVm, EchoError>, String>(
        (ref, mediaId) async {
  ref.watch(libraryRefreshTickProvider);
  final port = ref.watch(libraryDataPortProvider);
  final res = await port.loadMediaDetail(mediaId);
  return res.map(mediaDetailToVm);
});

final seriesDetailProvider =
    FutureProvider.family<Result<SeriesDetailVm, EchoError>, String>(
        (ref, containerId) async {
  ref.watch(libraryRefreshTickProvider);
  final port = ref.watch(libraryDataPortProvider);
  final res = await port.loadSeriesDetail(containerId);
  return res.map(seriesDetailToVm);
});
