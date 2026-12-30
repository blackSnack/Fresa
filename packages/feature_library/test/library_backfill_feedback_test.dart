import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_library/feature_library.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_library_ports.dart';

final Uint8List _kValidPngBytes = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

Widget _wrapWithContainer(ProviderContainer container, Widget child) {
  final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
  return UncontrolledProviderScope(
    container: container,
    child: EchoDeviceClassScope(
      deviceClass: const DeviceClass(
        os: HostOperatingSystem.windows,
        formFactor: DeviceFormFactor.desktop,
        orientation: ScreenOrientation.landscape,
      ),
      child: MaterialApp(
        theme: buildEchoTheme(tokens, Brightness.light),
        home: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  group('LibraryHomeView backfill scan/parse feedback (#228)', () {
    testWidgets(
      'series shows scanning state, keeps partial cover update live, and settles to real duration without layout jump',
      (tester) async {
        const coverHash = 'series_s01_cover_sha';
        final casStore = FakeCasAssetStore();
        final port = FakeLibraryDataPort(
          entries: <LibraryEntry>[
            const LibraryEntry(
              id: 'series_s01',
              isContainer: true,
              mediaType: 'series',
              title: 'S01',
              sourceScheme: 'local',
              sourceLabel: '本地',
              durationMs: 0,
              lastPositionMs: 0,
              episodeCount: 5,
              updatedAt: 100,
              sourceStatus: MediaSourceStatus.available,
              sourceUri: '/videos/S01/Ep01.mp4',
            ),
          ],
        );

        final probeCompleter = Completer<bool>();
        LibraryBackfillProgressCallback? capturedPartial;
        var probeCalls = 0;

        final container = ProviderContainer(
          overrides: <Override>[
            libraryDataPortProvider.overrideWithValue(port),
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults(),
            ),
            seedBundledDemoProvider.overrideWithValue(false),
            libraryCasAssetStoreProvider.overrideWithValue(casStore),
            libraryMetadataBackfillerProvider.overrideWithValue(
              (
                LibraryEntry entry, {
                CancelToken? cancelToken,
                LibraryBackfillProgressCallback? onPartialUpdate,
              }) {
                probeCalls++;
                capturedPartial = onPartialUpdate;
                return probeCompleter.future;
              },
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrapWithContainer(
            container,
            LibraryHomeView(onOpenMedia: (_) {}),
          ),
        );
        await tester.pump();
        await tester.pump();

        // 1. Initial scanning indicator visible in cover area and metadata line.
        expect(probeCalls, 1);
        expect(
          find.byKey(const ValueKey<String>('library_card_scanning_series_s01')),
          findsOneWidget,
        );
        expect(find.text('本地 · 解析中...'), findsOneWidget);
        final cardRectInitial = tester.getRect(
          find.byKey(const ValueKey<String>('library_card_series_s01')),
        );

        // 2. Partial update: first episode cover extracted while remaining
        //    episodes are still probing.
        casStore.seed(coverHash, _kValidPngBytes);
        port.entries[0] = const LibraryEntry(
          id: 'series_s01',
          isContainer: true,
          mediaType: 'series',
          title: 'S01',
          sourceScheme: 'local',
          sourceLabel: '本地',
          durationMs: 0,
          lastPositionMs: 0,
          episodeCount: 5,
          updatedAt: 150,
          sourceStatus: MediaSourceStatus.available,
          sourceUri: '/videos/S01/Ep01.mp4',
          coverBlobHash: coverHash,
        );
        capturedPartial!.call();
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));

        expect(find.byType(Image), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('library_card_scanning_series_s01')),
          findsOneWidget,
        );
        expect(
          tester.getRect(
            find.byKey(const ValueKey<String>('library_card_series_s01')),
          ),
          equals(cardRectInitial),
        );

        // 3. Probe completes -> scanning indicator disappears and real duration renders.
        port.entries[0] = const LibraryEntry(
          id: 'series_s01',
          isContainer: true,
          mediaType: 'series',
          title: 'S01',
          sourceScheme: 'local',
          sourceLabel: '本地',
          durationMs: (12 * 60 + 34) * 1000,
          lastPositionMs: 0,
          episodeCount: 5,
          updatedAt: 200,
          sourceStatus: MediaSourceStatus.available,
          sourceUri: '/videos/S01/Ep01.mp4',
          coverBlobHash: coverHash,
        );
        probeCompleter.complete(true);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('library_card_scanning_series_s01')),
          findsNothing,
        );
        expect(find.text('本地 · 12:34'), findsOneWidget);
        expect(
          tester.getRect(
            find.byKey(const ValueKey<String>('library_card_series_s01')),
          ),
          equals(cardRectInitial),
        );
      },
    );

    testWidgets(
      'distinguishes probe failure and valid zero-duration completion from processing (no infinite loading)',
      (tester) async {
        final casStore = FakeCasAssetStore();
        final port = FakeLibraryDataPort(
          entries: <LibraryEntry>[
            const LibraryEntry(
              id: 'series_fail',
              isContainer: true,
              mediaType: 'series',
              title: 'Broken Series',
              sourceScheme: 'local',
              sourceLabel: '本地',
              durationMs: 0,
              lastPositionMs: 0,
              episodeCount: 2,
              updatedAt: 200,
              sourceStatus: MediaSourceStatus.available,
              sourceUri: '/videos/broken/Ep01.mp4',
            ),
            const LibraryEntry(
              id: 'media_no_duration',
              isContainer: false,
              mediaType: 'audio',
              title: 'No Duration Audio',
              sourceScheme: 'local',
              sourceLabel: '本地',
              durationMs: 0,
              lastPositionMs: 0,
              updatedAt: 100,
              sourceStatus: MediaSourceStatus.available,
              sourceUri: '/audio/raw.wav',
            ),
          ],
        );

        final container = ProviderContainer(
          overrides: <Override>[
            libraryDataPortProvider.overrideWithValue(port),
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults(),
            ),
            seedBundledDemoProvider.overrideWithValue(false),
            libraryCasAssetStoreProvider.overrideWithValue(casStore),
            libraryMetadataBackfillerProvider.overrideWithValue(
              (
                LibraryEntry entry, {
                CancelToken? cancelToken,
                LibraryBackfillProgressCallback? onPartialUpdate,
              }) async {
                if (entry.id == 'series_fail') {
                  throw const EchoError(
                    code: EchoErrorCode.storageError,
                    message: 'corrupt header',
                  );
                }
                // Probe succeeded but file carries no duration metadata.
                return false;
              },
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrapWithContainer(
            container,
            LibraryHomeView(onOpenMedia: (_) {}),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('library_card_scanning_series_fail')),
          findsNothing,
        );
        expect(
          find.byKey(
            const ValueKey<String>('library_card_scanning_media_no_duration'),
          ),
          findsNothing,
        );
        expect(find.text('本地 · 解析失败'), findsOneWidget);
        expect(find.text('本地 · --:--'), findsOneWidget);
      },
    );

    testWidgets(
      'preserves in-flight scanning state across leaving and returning to LibraryHomeView without duplicate probes',
      (tester) async {
        final casStore = FakeCasAssetStore();
        final port = FakeLibraryDataPort(
          entries: <LibraryEntry>[
            const LibraryEntry(
              id: 'series_revisit',
              isContainer: true,
              mediaType: 'series',
              title: 'Revisit S01',
              sourceScheme: 'local',
              sourceLabel: '本地',
              durationMs: 0,
              lastPositionMs: 0,
              episodeCount: 3,
              updatedAt: 100,
              sourceStatus: MediaSourceStatus.available,
              sourceUri: '/videos/revisit/Ep01.mp4',
            ),
          ],
        );

        final completer = Completer<bool>();
        var probeCalls = 0;

        final container = ProviderContainer(
          overrides: <Override>[
            libraryDataPortProvider.overrideWithValue(port),
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults(),
            ),
            seedBundledDemoProvider.overrideWithValue(false),
            libraryCasAssetStoreProvider.overrideWithValue(casStore),
            libraryMetadataBackfillerProvider.overrideWithValue(
              (
                LibraryEntry entry, {
                CancelToken? cancelToken,
                LibraryBackfillProgressCallback? onPartialUpdate,
              }) {
                probeCalls++;
                return completer.future;
              },
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrapWithContainer(
            container,
            LibraryHomeView(onOpenMedia: (_) {}),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(probeCalls, 1);
        expect(
          find.byKey(
            const ValueKey<String>('library_card_scanning_series_revisit'),
          ),
          findsOneWidget,
        );

        // Leave LibraryHomeView (e.g. switch tab or open another route).
        await tester.pumpWidget(
          _wrapWithContainer(container, const SizedBox.shrink()),
        );
        await tester.pump();

        // Return to LibraryHomeView while backfill is still running.
        await tester.pumpWidget(
          _wrapWithContainer(
            container,
            LibraryHomeView(onOpenMedia: (_) {}),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(probeCalls, 1);
        expect(
          find.byKey(
            const ValueKey<String>('library_card_scanning_series_revisit'),
          ),
          findsOneWidget,
        );

        // Complete while visible -> settles cleanly.
        port.entries[0] = const LibraryEntry(
          id: 'series_revisit',
          isContainer: true,
          mediaType: 'series',
          title: 'Revisit S01',
          sourceScheme: 'local',
          sourceLabel: '本地',
          durationMs: 90000,
          lastPositionMs: 0,
          episodeCount: 3,
          updatedAt: 150,
          sourceStatus: MediaSourceStatus.available,
          sourceUri: '/videos/revisit/Ep01.mp4',
        );
        completer.complete(true);
        await tester.pumpAndSettle();

        expect(
          find.byKey(
            const ValueKey<String>('library_card_scanning_series_revisit'),
          ),
          findsNothing,
        );
        expect(find.text('本地 · 1:30'), findsOneWidget);
      },
    );

    testWidgets(
      'switching study library cancels previous backfill and drops stale callbacks without cross-library leakage',
      (tester) async {
        final casStore = FakeCasAssetStore();
        final enPort = FakeLibraryDataPort(
          entries: <LibraryEntry>[
            const LibraryEntry(
              id: 'en_series_1',
              isContainer: true,
              mediaType: 'series',
              title: 'EN S01',
              sourceScheme: 'local',
              sourceLabel: '本地',
              durationMs: 0,
              lastPositionMs: 0,
              episodeCount: 3,
              updatedAt: 100,
              sourceStatus: MediaSourceStatus.available,
              sourceUri: '/videos/en/Ep01.mp4',
            ),
          ],
        );

        final enCompleter = Completer<bool>();
        CancelToken? enCancelToken;
        LibraryBackfillProgressCallback? enPartialCallback;

        final container = ProviderContainer(
          overrides: <Override>[
            libraryDataPortProvider.overrideWithValue(enPort),
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults(),
            ),
            seedBundledDemoProvider.overrideWithValue(false),
            libraryCasAssetStoreProvider.overrideWithValue(casStore),
            libraryMetadataBackfillerProvider.overrideWithValue(
              (
                LibraryEntry entry, {
                CancelToken? cancelToken,
                LibraryBackfillProgressCallback? onPartialUpdate,
              }) {
                enCancelToken = cancelToken;
                enPartialCallback = onPartialUpdate;
                return enCompleter.future;
              },
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrapWithContainer(
            container,
            LibraryHomeView(onOpenMedia: (_) {}),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(enCancelToken, isNotNull);
        expect(enCancelToken!.isCancelled, isFalse);
        expect(
          container.read(libraryBackfillStateProvider).phaseFor('en_series_1'),
          LibraryBackfillPhase.processing,
        );

        // Switch active study library from en -> es (es library has no en_series_1).
        final refreshBeforeSwitch = container.read(libraryRefreshTickProvider);
        enPort.entries.clear();
        container.read(libraryActiveLanguageCodeProvider.notifier).state = 'es';
        await tester.pump();

        expect(enCancelToken!.isCancelled, isTrue);
        expect(container.read(libraryBackfillStateProvider).libraryCode, 'es');
        expect(
          container.read(libraryBackfillStateProvider).phaseFor('en_series_1'),
          LibraryBackfillPhase.idle,
        );

        // Late partial callback and late completion from cancelled EN task must
        // be completely ignored and never touch ES library state or refresh tick.
        enPartialCallback?.call();
        enCompleter.complete(true);
        await tester.pump();

        expect(
          container.read(libraryRefreshTickProvider),
          refreshBeforeSwitch,
        );
        expect(
          container.read(libraryBackfillStateProvider).phaseFor('en_series_1'),
          LibraryBackfillPhase.idle,
        );
      },
    );

    testWidgets(
      '10-episode progressive backfill updates duration in-place without unmounting card, flashing spinner, or reloading valid cover (#228)',
      (tester) async {
        const coverHash = 'series_10ep_cover_sha';
        final casStore = _CountingCasAssetStore()
          ..seed(coverHash, _kValidPngBytes);
        final port = _GatedLibraryDataPort(
          entries: <LibraryEntry>[
            const LibraryEntry(
              id: 'series_10ep',
              isContainer: true,
              mediaType: 'series',
              title: 'Shameless S01',
              sourceScheme: 'smb',
              sourceLabel: 'SMB',
              durationMs: 0,
              lastPositionMs: 0,
              episodeCount: 10,
              updatedAt: 100,
              sourceStatus: MediaSourceStatus.available,
              sourceUri: 'smb://nas/share/S01/Ep01.mkv',
              coverBlobHash: coverHash,
            ),
          ],
        );

        final probeCompleter = Completer<bool>();
        LibraryBackfillProgressCallback? capturedPartial;

        final container = ProviderContainer(
          overrides: <Override>[
            libraryDataPortProvider.overrideWithValue(port),
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults(),
            ),
            seedBundledDemoProvider.overrideWithValue(false),
            libraryCasAssetStoreProvider.overrideWithValue(casStore),
            libraryMetadataBackfillerProvider.overrideWithValue(
              (
                LibraryEntry entry, {
                CancelToken? cancelToken,
                LibraryBackfillProgressCallback? onPartialUpdate,
              }) {
                capturedPartial = onPartialUpdate;
                return probeCompleter.future;
              },
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrapWithContainer(
            container,
            LibraryHomeView(onOpenMedia: (_) {}),
          ),
        );
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));

        final cardFinder = find.byKey(
          const ValueKey<String>('library_card_series_10ep'),
        );
        final imageFinder = find.descendant(
          of: cardFinder,
          matching: find.byType(Image),
        );
        expect(cardFinder, findsOneWidget);
        expect(imageFinder, findsOneWidget);
        expect(find.text('SMB · 解析中...'), findsOneWidget);

        final initialCardElement = tester.element(cardFinder);
        final initialImageElement = tester.element(imageFinder);
        final initialCardRect = tester.getRect(cardFinder);
        final coverReadsBeforePartial = casStore.readCountFor(coverHash);

        // Simulate 10 consecutive episodes completing metadata probe one by one,
        // holding each reload in-flight for a frame to prove the card and cover
        // NEVER flash into a loading spinner or remount.
        for (var ep = 1; ep <= 10; ep++) {
          final loadGate = Completer<void>();
          port.nextLoadGate = loadGate;
          port.entries[0] = LibraryEntry(
            id: 'series_10ep',
            isContainer: true,
            mediaType: 'series',
            title: 'Shameless S01',
            sourceScheme: 'smb',
            sourceLabel: 'SMB',
            durationMs: ep * 10 * 60 * 1000,
            lastPositionMs: 0,
            episodeCount: 10,
            updatedAt: 100 + ep,
            sourceStatus: MediaSourceStatus.available,
            sourceUri: 'smb://nas/share/S01/Ep01.mkv',
            coverBlobHash: coverHash,
          );
          capturedPartial!.call();

          // Mid-reload frame (libraryEntriesProvider is in AsyncLoading with
          // isReloading=true): GridView, card, and cover MUST stay mounted.
          await tester.pump();
          expect(find.byType(GridView), findsOneWidget);
          expect(cardFinder, findsOneWidget);
          expect(imageFinder, findsOneWidget);
          expect(
            identical(tester.element(cardFinder), initialCardElement),
            isTrue,
            reason: 'Card remounted mid-reload on episode $ep',
          );
          expect(
            identical(tester.element(imageFinder), initialImageElement),
            isTrue,
            reason: 'Cover Image remounted mid-reload on episode $ep',
          );

          // Finish async reload and settle frame.
          loadGate.complete();
          await tester.pump();
          await tester.pump();

          expect(
            identical(tester.element(cardFinder), initialCardElement),
            isTrue,
            reason: 'Card remounted after reload on episode $ep',
          );
          expect(
            identical(tester.element(imageFinder), initialImageElement),
            isTrue,
            reason: 'Cover Image remounted after reload on episode $ep',
          );
          expect(tester.getRect(cardFinder), equals(initialCardRect));
          final expectedDur = ep < 6 ? '${ep * 10}:00' : '1:${((ep * 10) - 60).toString().padLeft(2, '0')}:00';
          expect(find.text('SMB · $expectedDur'), findsOneWidget);
        }

        // Complete the series backfill and verify scanning badge clears cleanly
        // without remounting the card or invalidating the valid cover.
        probeCompleter.complete(true);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('library_card_scanning_series_10ep')),
          findsNothing,
        );
        expect(find.text('SMB · 1:40:00'), findsOneWidget);
        expect(identical(tester.element(cardFinder), initialCardElement), isTrue);
        expect(identical(tester.element(imageFinder), initialImageElement), isTrue);
        expect(
          casStore.readCountFor(coverHash),
          coverReadsBeforePartial,
          reason: 'Valid cover must not be invalidated/reloaded on partial updates',
        );
      },
    );
  });
}

final class _CountingCasAssetStore implements CasAssetStorePort {
  final FakeCasAssetStore _inner = FakeCasAssetStore();
  final Map<String, int> _readCounts = <String, int>{};

  void seed(String hash, Uint8List bytes, {int refCount = 1}) =>
      _inner.seed(hash, bytes, refCount: refCount);

  int readCountFor(String sha256) => _readCounts[sha256] ?? 0;

  @override
  Future<Result<AssetBlobRecord, EchoError>> putBytes({
    required Uint8List bytes,
    required String mimeType,
    required String extension,
  }) =>
      _inner.putBytes(bytes: bytes, mimeType: mimeType, extension: extension);

  @override
  Future<Result<int, EchoError>> releaseRef(String sha256Hash) =>
      _inner.releaseRef(sha256Hash);

  @override
  Future<Result<Uint8List?, EchoError>> readBytes(String sha256Hash) {
    _readCounts[sha256Hash] = (_readCounts[sha256Hash] ?? 0) + 1;
    return _inner.readBytes(sha256Hash);
  }
}

final class _GatedLibraryDataPort implements LibraryDataPort {
  _GatedLibraryDataPort({required List<LibraryEntry> entries})
      : _inner = FakeLibraryDataPort(entries: entries);

  final FakeLibraryDataPort _inner;
  Completer<void>? nextLoadGate;

  List<LibraryEntry> get entries => _inner.entries;

  @override
  Future<Result<List<LibraryEntry>, EchoError>> loadLibraryEntries({
    MediaFilter filter = MediaFilter.all,
    String? customGroupId,
    LibrarySort sort = LibrarySort.recent,
    String searchQuery = '',
  }) async {
    final gate = nextLoadGate;
    nextLoadGate = null;
    if (gate != null) {
      await gate.future;
    }
    return _inner.loadLibraryEntries(
      filter: filter,
      customGroupId: customGroupId,
      sort: sort,
      searchQuery: searchQuery,
    );
  }

  @override
  Future<Result<void, EchoError>> renameLibraryEntry({
    required String entryId,
    required bool isContainer,
    required String title,
  }) =>
      _inner.renameLibraryEntry(
        entryId: entryId,
        isContainer: isContainer,
        title: title,
      );

  @override
  Future<Result<List<LibraryCustomGroup>, EchoError>> loadCustomGroups() =>
      _inner.loadCustomGroups();

  @override
  Future<Result<LibraryCustomGroup, EchoError>> createCustomGroup(
    String title,
  ) =>
      _inner.createCustomGroup(title);

  @override
  Future<Result<void, EchoError>> deleteCustomGroup(String groupId) =>
      _inner.deleteCustomGroup(groupId);

  @override
  Future<Result<void, EchoError>> assignToCustomGroup({
    required String groupId,
    required CustomGroupMemberKind memberKind,
    required String memberId,
  }) =>
      _inner.assignToCustomGroup(
        groupId: groupId,
        memberKind: memberKind,
        memberId: memberId,
      );

  @override
  Future<Result<MediaDetailSnapshot, EchoError>> loadMediaDetail(
    String mediaId,
  ) =>
      _inner.loadMediaDetail(mediaId);

  @override
  Future<Result<SeriesDetailSnapshot, EchoError>> loadSeriesDetail(
    String containerId,
  ) =>
      _inner.loadSeriesDetail(containerId);
}
