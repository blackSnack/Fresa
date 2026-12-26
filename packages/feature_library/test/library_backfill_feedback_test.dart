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
  });
}
