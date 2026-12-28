import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_import/feature_import.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'support/test_dictionary_port.dart';

/// Pumps real-event-loop yields plus widget frames until split-DB isolate
/// queries settle. Fire-and-forget Drift isolate queries only complete when
/// the real event loop is allowed to run between frames.
Future<void> _settleDbWork(
  WidgetTester tester, {
  EchoCompositionRoot? root,
  int rounds = 30,
}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<MediaItemRecord> _readDbItem(
  EchoCompositionRoot root,
  StudyLibraryId libraryId,
  String mediaId,
) async {
  final res = await root.bundle.mediaLibrary.loadMediaDetail(libraryId, mediaId);
  expect(res.isOk, isTrue, reason: '${res.errorOrNull}');
  return res.valueOrNull!.item;
}

Future<int> _readDbPosition(
  EchoCompositionRoot root,
  StudyLibraryId libraryId,
  String mediaId,
) async =>
    (await _readDbItem(root, libraryId, mediaId)).lastPositionMs;

final class _CountingResumeEngine implements IMediaEngine {
  _CountingResumeEngine(this.inner);

  final FakeMediaEngine inner;
  int pauseCalls = 0;
  int clearAbLoopCalls = 0;
  Completer<void>? pauseGate;

  @override
  MediaPlaybackState get currentState => inner.currentState;

  @override
  Stream<MediaPlaybackState> get stateStream => inner.stateStream;

  @override
  Stream<Duration> get positionStream => inner.positionStream;

  @override
  Future<Result<void, EchoError>> open(
    String uri, {
    Duration initialPosition = Duration.zero,
    Map<String, String>? httpHeaders,
  }) =>
      inner.open(
        uri,
        initialPosition: initialPosition,
        httpHeaders: httpHeaders,
      );

  @override
  Future<Result<void, EchoError>> play() => inner.play();

  @override
  Future<Result<void, EchoError>> pause() async {
    pauseCalls++;
    final gate = pauseGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    return inner.pause();
  }

  @override
  Future<Result<void, EchoError>> seek(Duration position) =>
      inner.seek(position);

  @override
  Future<Result<void, EchoError>> setRate(double rate) => inner.setRate(rate);

  @override
  Future<Result<void, EchoError>> selectAudioTrack(String trackId) =>
      inner.selectAudioTrack(trackId);

  @override
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end) =>
      inner.setAbLoop(start, end);

  @override
  Future<Result<void, EchoError>> clearAbLoop() {
    clearAbLoopCalls++;
    return inner.clearAbLoop();
  }

  @override
  Future<Result<CapturedFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) =>
      inner.captureCurrentFrame(maxWidth: maxWidth);

  @override
  Future<void> dispose() => inner.dispose();
}

final class _LoopbackOnlySmbTransport implements SmbTransport {
  _LoopbackOnlySmbTransport(this._bytes);

  final Uint8List _bytes;

  void _assertLoopbackHost(SmbEndpoint endpoint) {
    if (endpoint.host != '127.0.0.1' && endpoint.host != 'localhost') {
      throw StateError(
        'Synthetic SMB test transport refused non-loopback host: '
        '${endpoint.host}',
      );
    }
  }

  @override
  Future<Result<void, EchoError>> probe(
    SmbEndpoint endpoint, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    _assertLoopbackHost(endpoint);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<List<VfsEntry>, EchoError>> list(
    SmbEndpoint endpoint,
    String dirPath, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    _assertLoopbackHost(endpoint);
    return const Ok<List<VfsEntry>, EchoError>(<VfsEntry>[]);
  }

  @override
  Future<Result<VfsByteSlice, EchoError>> readRange(
    SmbEndpoint endpoint,
    String remotePath, {
    required int offset,
    required int length,
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    _assertLoopbackHost(endpoint);
    if (offset >= _bytes.length) {
      return Ok<VfsByteSlice, EchoError>(
        VfsByteSlice(
          offset: offset,
          bytes: Uint8List(0),
          totalSize: _bytes.length,
        ),
      );
    }
    final end =
        (offset + length) > _bytes.length ? _bytes.length : offset + length;
    return Ok<VfsByteSlice, EchoError>(
      VfsByteSlice(
        offset: offset,
        bytes: Uint8List.sublistView(_bytes, offset, end),
        totalSize: _bytes.length,
      ),
    );
  }

  @override
  Future<Result<Uint8List, EchoError>> readFile(
    SmbEndpoint endpoint,
    String remotePath, {
    required int maxBytes,
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    _assertLoopbackHost(endpoint);
    return Ok<Uint8List, EchoError>(Uint8List.fromList(_bytes));
  }
}

final class _FakeSmbVfsAdapter implements VfsAdapter {
  _FakeSmbVfsAdapter(this._bytes);

  final Uint8List _bytes;

  @override
  VfsProtocol get protocol => VfsProtocol.smb;

  @override
  Map<String, String> buildPlaybackHeaders() => const <String, String>{};

  @override
  Future<Result<void, EchoError>> testConnection({
    CancelToken? cancelToken,
  }) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<List<VfsEntry>, EchoError>> listDirectory(
    String dirPath, {
    CancelToken? cancelToken,
  }) async =>
      const Ok<List<VfsEntry>, EchoError>(<VfsEntry>[]);

  @override
  Future<Result<VfsByteSlice, EchoError>> readRange(
    String remotePath, {
    required int offset,
    required int length,
    CancelToken? cancelToken,
  }) async {
    if (offset >= _bytes.length) {
      return Ok<VfsByteSlice, EchoError>(
        VfsByteSlice(
          offset: offset,
          bytes: Uint8List(0),
          totalSize: _bytes.length,
        ),
      );
    }
    final end =
        (offset + length) > _bytes.length ? _bytes.length : offset + length;
    return Ok<VfsByteSlice, EchoError>(
      VfsByteSlice(
        offset: offset,
        bytes: Uint8List.sublistView(_bytes, offset, end),
        totalSize: _bytes.length,
      ),
    );
  }

  @override
  Future<Result<Uint8List, EchoError>> readFileBytes(
    String remotePath, {
    int maxBytes = 5 * 1024 * 1024,
    CancelToken? cancelToken,
  }) async =>
      Ok<Uint8List, EchoError>(Uint8List.fromList(_bytes));
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('echo_playback_resume_test_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Issue #297 playback progress persistence & continue-learning resume', () {
    testWidgets(
      'debounced save persists, back refreshes detail, and continue-learning resumes at saved position',
      timeout: const Timeout(Duration(seconds: 60)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final engine = FakeMediaEngine(duration: const Duration(seconds: 120));
        addTearDown(engine.dispose);
        late String mediaId;
        late EchoCompositionRoot root;
        final videoFile = File('${tempDir.path}/ep1.mp4')
          ..writeAsBytesSync(<int>[0, 1, 2, 3, 4, 5]);

        await tester.runAsync(() async {
          final seedBundle = SqliteStorageBundle.open(rootDir: tempDir);
          await seedBundle.globalStorage.setActiveLibraryId(StudyLibraryId.en);
          await seedBundle.globalStorage.setSetting(
            SettingsRepository.onboardingCompletedKey,
            jsonEncode(true),
          );
          final imported = await seedBundle.mediaLibrary.importMediaItem(
            StudyLibraryId.en,
            NewMediaItemRequest(
              mediaType: 'video',
              title: 'Episode One',
              sourceScheme: MediaSourceScheme.local,
              sourceUri: videoFile.path,
              durationMs: 120000,
            ),
          );
          expect(imported.isOk, isTrue, reason: '${imported.errorOrNull}');
          mediaId = imported.valueOrNull!.id;
          await seedBundle.closeAll();

          root = await bootstrapEchoCompositionRoot(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            storageRoot: tempDir,
            mediaEngine: engine,
            playbackTransport: InMemoryPlaybackTransportPort(),
            hostOs: HostOperatingSystem.windows,
            hostFormFactor: DeviceFormFactor.desktop,
            animateDictationBreathing: false,
          );
        });

        addTearDown(() => tester.runAsync(root.dispose));

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: root.container,
            child: ProviderScope(
              overrides: <Override>[
                playerVideoRenderSurfaceProvider.overrideWithValue(null),
              ],
              child: const EchoApp(),
            ),
          ),
        );
        await tester.pump();
        await _settleDbWork(tester, root: root);
        await _settleDbWork(tester, root: root);
        expect(find.text('Episode One'), findsOneWidget);

        // 1. Open detail, then player via 继续学习 from a fresh 0 position.
        await tester.tap(find.text('Episode One'));
        await _settleDbWork(tester, root: root);
        expect(
          find.byKey(const ValueKey<String>('detail_play_cta')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settleDbWork(tester, root: root);
        expect(find.byType(IntensivePlayerView), findsOneWidget);
        expect(engine.currentState.position.inMilliseconds, 0);

        // 2. Play and advance to 6s. Debounce (750ms) must flush while playing.
        await engine.play();
        await tester.pump();
        engine.advance(const Duration(seconds: 6));
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();
        expect(
          await tester.runAsync(
            () => _readDbPosition(root, StudyLibraryId.en, mediaId),
          ),
          6000,
          reason: 'debounced play position must be written to studyMediaItems',
        );

        // 3. Exit player to detail. MediaDetailView must re-read the persisted
        // position instead of keeping its stale pre-play cache.
        await tester.tap(
          find.byKey(const ValueKey<String>('player_back_btn')),
        );
        await _settleDbWork(tester, root: root);
        expect(find.byType(IntensivePlayerView), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('detail_play_cta')),
          findsOneWidget,
        );

        // 4. 继续学习 must resume at 6000ms and must not overwrite the saved
        // position with 0.
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settleDbWork(tester, root: root);
        expect(find.byType(IntensivePlayerView), findsOneWidget);
        expect(
          engine.currentState.position.inMilliseconds,
          6000,
          reason: 'continue-learning must open the engine at the saved 6s',
        );
        expect(
          await tester.runAsync(
            () => _readDbPosition(root, StudyLibraryId.en, mediaId),
          ),
          6000,
          reason: 'reopen must not overwrite saved progress with stale 0',
        );
      },
    );

    testWidgets(
      'series short+long episode switch persists across cold restart and isolates other libraries and learning records',
      timeout: const Timeout(Duration(seconds: 60)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final engine1 = FakeMediaEngine(duration: const Duration(seconds: 600));
        addTearDown(engine1.dispose);
        late String seriesId;
        late String ep1Id;
        late String ep2Id;
        late String jaMediaId;
        late String seededCardId;
        late EchoCompositionRoot root1;
        final ep1File = File('${tempDir.path}/Show_Ep1_short.mp4')
          ..writeAsBytesSync(<int>[1, 2, 3]);
        final ep2File = File('${tempDir.path}/Show_Ep2_long.mp4')
          ..writeAsBytesSync(<int>[4, 5, 6]);
        final jaFile = File('${tempDir.path}/Anime_Ep1.mp4')
          ..writeAsBytesSync(<int>[7, 8, 9]);

        await tester.runAsync(() async {
          final seedBundle = SqliteStorageBundle.open(rootDir: tempDir);
          await seedBundle.globalStorage.setActiveLibraryId(StudyLibraryId.en);
          await seedBundle.globalStorage.setSetting(
            SettingsRepository.onboardingCompletedKey,
            jsonEncode(true),
          );
          // Seed another study library (JA) with existing progress and verify
          // EN playback never leaks into or clears JA data.
          final jaRes = await seedBundle.mediaLibrary.importMediaItem(
            StudyLibraryId.ja,
            NewMediaItemRequest(
              mediaType: 'video',
              title: 'JA Episode',
              sourceScheme: MediaSourceScheme.local,
              sourceUri: jaFile.path,
              durationMs: 300000,
              lastPositionMs: 42000,
            ),
          );
          expect(jaRes.isOk, isTrue, reason: '${jaRes.errorOrNull}');
          jaMediaId = jaRes.valueOrNull!.id;
          await seedBundle.closeAll();

          root1 = await bootstrapEchoCompositionRoot(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            storageRoot: tempDir,
            mediaEngine: engine1,
            playbackTransport: InMemoryPlaybackTransportPort(),
            hostOs: HostOperatingSystem.windows,
            hostFormFactor: DeviceFormFactor.desktop,
            animateDictationBreathing: false,
          );
          final created = await root1.container
              .read(importRepositoryProvider)
              .createVirtualSeries(
                title: 'Test Show',
                episodes: <SeriesEpisodeDraft>[
                  SeriesEpisodeDraft(
                    filePath: ep1File.path,
                    title: 'Show Ep1 Short',
                    mediaType: 'video',
                    durationMs: 25000,
                  ),
                  SeriesEpisodeDraft(
                    filePath: ep2File.path,
                    title: 'Show Ep2 Long',
                    mediaType: 'video',
                    durationMs: 600000,
                  ),
                ],
                lastBrowseDir: tempDir.path,
                deferMetadataProbe: true,
              );
          expect(created.isOk, isTrue, reason: '${created.errorOrNull}');
          seriesId = created.valueOrNull!;
          final detail = await root1.bundle.containerAndGroup
              .loadSeriesDetail(StudyLibraryId.en, seriesId);
          expect(detail.isOk, isTrue, reason: '${detail.errorOrNull}');
          final eps = detail.valueOrNull!.episodes;
          expect(eps.length, 2);
          ep1Id = eps[0].item.id;
          ep2Id = eps[1].item.id;

          // Seed an existing learning record (flashcard) on Ep1 to verify
          // playback persistence never clears or alters learning records.
          seededCardId = 'card-ep1-resilient';
          final cardRes = await root1.bundle.learningRecords.saveFlashcard(
            StudyLibraryId.en,
            FlashcardRecord(
              id: seededCardId,
              languageCode: 'en',
              mediaId: ep1Id,
              cardType: 'word',
              frontText: 'resilient',
              backMeaning: '有韧性的',
              contextSentence: 'Stay resilient across restarts.',
              dueAt: 1000,
              updatedAt: 1000,
            ),
          );
          expect(cardRes.isOk, isTrue, reason: '${cardRes.errorOrNull}');
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: root1.container,
            child: ProviderScope(
              overrides: <Override>[
                playerVideoRenderSurfaceProvider.overrideWithValue(null),
              ],
              child: const EchoApp(),
            ),
          ),
        );
        await tester.pump();
        await _settleDbWork(tester, root: root1);
        await _settleDbWork(tester, root: root1);

        // 1. Open series -> play short Ep1 to 12s -> back to series.
        expect(find.text('Test Show'), findsOneWidget);
        await tester.tap(find.text('Test Show'));
        await _settleDbWork(tester, root: root1);
        await tester.tap(
          find.byKey(ValueKey<String>('series_episode_$ep1Id')),
        );
        await _settleDbWork(tester, root: root1);
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settleDbWork(tester, root: root1);
        await engine1.play();
        await tester.pump();
        engine1.advance(const Duration(seconds: 12));
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.tap(find.byKey(const ValueKey<String>('player_back_btn')));
        await _settleDbWork(tester, root: root1);
        await tester.tap(find.byKey(const ValueKey<String>('detail_back_btn')));
        await _settleDbWork(tester, root: root1);

        // 2. Switch to long Ep2 -> play to 185s -> back to series.
        await tester.tap(
          find.byKey(ValueKey<String>('series_episode_$ep2Id')),
        );
        await _settleDbWork(tester, root: root1);
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settleDbWork(tester, root: root1);
        expect(engine1.currentState.sourceUri, ep2File.path);
        await engine1.play();
        await tester.pump();
        engine1.advance(const Duration(seconds: 185));
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.tap(find.byKey(const ValueKey<String>('player_back_btn')));
        await _settleDbWork(tester, root: root1);
        await tester.tap(find.byKey(const ValueKey<String>('detail_back_btn')));
        await _settleDbWork(tester, root: root1);

        // 3. Simulate full process kill / cold restart: unmount app, dispose
        // root1 (closing all SQLite connections), and open a brand new root2.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.runAsync(root1.dispose);

        final engine2 = FakeMediaEngine(duration: const Duration(seconds: 600));
        addTearDown(engine2.dispose);
        late EchoCompositionRoot root2;
        await tester.runAsync(() async {
          root2 = await bootstrapEchoCompositionRoot(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            storageRoot: tempDir,
            mediaEngine: engine2,
            playbackTransport: InMemoryPlaybackTransportPort(),
            hostOs: HostOperatingSystem.windows,
            hostFormFactor: DeviceFormFactor.desktop,
            animateDictationBreathing: false,
          );
        });
        addTearDown(() => tester.runAsync(root2.dispose));

        // Verify persisted DB state directly after cold restart.
        await tester.runAsync(() async {
          expect(
            await _readDbPosition(root2, StudyLibraryId.en, ep1Id),
            12000,
          );
          expect(
            await _readDbPosition(root2, StudyLibraryId.en, ep2Id),
            185000,
          );
          expect(
            await _readDbPosition(root2, StudyLibraryId.ja, jaMediaId),
            42000,
            reason: 'JA library progress must remain untouched and isolated',
          );
          final cardsRes = await root2.bundle.learningRecords
              .listFlashcards(StudyLibraryId.en, mediaId: ep1Id);
          expect(cardsRes.isOk, isTrue);
          expect(
            cardsRes.valueOrNull!.any((c) => c.id == seededCardId),
            isTrue,
            reason: 'existing learning records must survive playback updates',
          );
          final seriesAfter = await root2.bundle.containerAndGroup
              .loadSeriesDetail(StudyLibraryId.en, seriesId);
          expect(seriesAfter.valueOrNull!.resumeEpisodeIndex, 1);
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: root2.container,
            child: ProviderScope(
              overrides: <Override>[
                playerVideoRenderSurfaceProvider.overrideWithValue(null),
              ],
              child: const EchoApp(),
            ),
          ),
        );
        await tester.pump();
        await _settleDbWork(tester, root: root2);
        await _settleDbWork(tester, root: root2);

        // 4. Open series -> tap 继续学习 -> must open Ep2 and resume at 185s.
        await tester.tap(find.text('Test Show'));
        await _settleDbWork(tester, root: root2);
        await tester.tap(
          find.byKey(const ValueKey<String>('series_play_cta')),
        );
        await _settleDbWork(tester, root: root2);
        expect(find.text('Show Ep2 Long'), findsWidgets);
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settleDbWork(tester, root: root2);
        expect(find.byType(IntensivePlayerView), findsOneWidget);
        expect(engine2.currentState.sourceUri, ep2File.path);
        expect(engine2.currentState.position.inMilliseconds, 185000);
      },
    );

    testWidgets(
      'SMB loopback proxy source persists position + duration and resumes after cold restart; app pause flushes immediately',
      timeout: const Timeout(Duration(seconds: 60)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeBytes = Uint8List.fromList(List<int>.filled(4096, 42));
        final engine1 = FakeMediaEngine(duration: const Duration(seconds: 240));
        addTearDown(engine1.dispose);
        late String smbMediaId;
        late EchoCompositionRoot root1;

        await tester.runAsync(() async {
          final seedBundle = SqliteStorageBundle.open(rootDir: tempDir);
          await seedBundle.globalStorage.setActiveLibraryId(StudyLibraryId.en);
          await seedBundle.globalStorage.setSetting(
            SettingsRepository.onboardingCompletedKey,
            jsonEncode(true),
          );
          final connRes = await seedBundle.remoteConnections.saveConnection(
            id: 'smb-conn-1',
            protocol: VfsProtocol.smb,
            name: 'Test SMB',
            endpointUrl: 'smb://127.0.0.1/Media',
          );
          expect(connRes.isOk, isTrue, reason: '${connRes.errorOrNull}');
          final imported = await seedBundle.mediaLibrary.importMediaItem(
            StudyLibraryId.en,
            const NewMediaItemRequest(
              mediaType: 'video',
              title: 'SMB Drama Ep3',
              sourceScheme: MediaSourceScheme.smb,
              sourceUri: 'smb://127.0.0.1/Media/Show/Ep3.mkv',
              sourceConnId: 'smb-conn-1',
              durationMs: 0, // SMB import often starts with unknown duration.
            ),
          );
          expect(imported.isOk, isTrue, reason: '${imported.errorOrNull}');
          smbMediaId = imported.valueOrNull!.id;
          await seedBundle.closeAll();

          root1 = await bootstrapEchoCompositionRoot(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            storageRoot: tempDir,
            mediaEngine: engine1,
            playbackTransport: InMemoryPlaybackTransportPort(),
            smbTransport: _LoopbackOnlySmbTransport(fakeBytes),
            hostOs: HostOperatingSystem.ios,
            hostFormFactor: DeviceFormFactor.phone,
            animateDictationBreathing: false,
          );
          root1.container
              .read(playerBackgroundPlaybackProvider.notifier)
              .state = true;
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: root1.container,
            child: ProviderScope(
              overrides: <Override>[
                playerVideoRenderSurfaceProvider.overrideWithValue(null),
                smbEnableWindowsUncProvider.overrideWithValue(false),
                vfsAdapterFactoryProvider.overrideWithValue(
                  (_, __) => _FakeSmbVfsAdapter(fakeBytes),
                ),
              ],
              child: const EchoApp(),
            ),
          ),
        );
        await tester.pump();
        await _settleDbWork(tester, root: root1);
        await _settleDbWork(tester, root: root1);

        // Open SMB media and advance while playing.
        await tester.tap(
          find.byKey(ValueKey<String>('library_card_$smbMediaId')),
        );
        await _settleDbWork(tester, root: root1);
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settleDbWork(tester, root: root1);
        expect(find.byType(IntensivePlayerView), findsOneWidget);
        expect(
          engine1.currentState.sourceUri,
          startsWith('http://127.0.0.1:'),
          reason: 'iOS SMB playback must route through loopback stream proxy',
        );

        await engine1.play();
        await tester.pump();
        engine1.advance(const Duration(seconds: 73));
        // Trigger iOS app backgrounding immediately (before the 750ms debounce
        // timer fires) while backgroundPlayback is enabled (engine stays playing).
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump(const Duration(milliseconds: 50));
        await _settleDbWork(tester, root: root1, rounds: 15);

        await tester.runAsync(() async {
          final item = await _readDbItem(root1, StudyLibraryId.en, smbMediaId);
          expect(
            item.lastPositionMs,
            73000,
            reason: 'backgrounding must flush SMB playback position immediately',
          );
          expect(
            item.durationMs,
            240000,
            reason: 'playback must backfill missing SMB durationMs for progress %',
          );
        });

        // Cold restart without even tapping Back (simulates iOS process kill
        // while backgrounded, then relaunching in foreground).
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.runAsync(root1.dispose);

        final engine2 = FakeMediaEngine(duration: const Duration(seconds: 240));
        addTearDown(engine2.dispose);
        late EchoCompositionRoot root2;
        await tester.runAsync(() async {
          root2 = await bootstrapEchoCompositionRoot(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            storageRoot: tempDir,
            mediaEngine: engine2,
            playbackTransport: InMemoryPlaybackTransportPort(),
            smbTransport: _LoopbackOnlySmbTransport(fakeBytes),
            hostOs: HostOperatingSystem.ios,
            hostFormFactor: DeviceFormFactor.phone,
            animateDictationBreathing: false,
          );
        });
        addTearDown(() => tester.runAsync(root2.dispose));

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: root2.container,
            child: ProviderScope(
              overrides: <Override>[
                playerVideoRenderSurfaceProvider.overrideWithValue(null),
                smbEnableWindowsUncProvider.overrideWithValue(false),
                vfsAdapterFactoryProvider.overrideWithValue(
                  (_, __) => _FakeSmbVfsAdapter(fakeBytes),
                ),
              ],
              child: const EchoApp(),
            ),
          ),
        );
        await tester.pump();
        await _settleDbWork(tester, root: root2);
        await _settleDbWork(tester, root: root2);

        await tester.tap(
          find.byKey(ValueKey<String>('library_card_$smbMediaId')),
        );
        await _settleDbWork(tester, root: root2);
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settleDbWork(tester, root: root2);
        expect(find.byType(IntensivePlayerView), findsOneWidget);
        expect(engine2.currentState.position.inMilliseconds, 73000);

        // Close root2's loopback HttpServer before postTest fakeAsync timer check.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.runAsync(root2.dispose);
      },
    );

    testWidgets(
      'mini floating player saves progress on background advance, reopens at live position, and refreshes on close',
      timeout: const Timeout(Duration(seconds: 60)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final engine = FakeMediaEngine(duration: const Duration(seconds: 120));
        addTearDown(engine.dispose);
        late String mediaId;
        late EchoCompositionRoot root;
        final videoFile = File('${tempDir.path}/mini_ep.mp4')
          ..writeAsBytesSync(<int>[1, 2, 3, 4]);

        await tester.runAsync(() async {
          final seedBundle = SqliteStorageBundle.open(rootDir: tempDir);
          await seedBundle.globalStorage.setActiveLibraryId(StudyLibraryId.en);
          await seedBundle.globalStorage.setSetting(
            SettingsRepository.onboardingCompletedKey,
            jsonEncode(true),
          );
          final imported = await seedBundle.mediaLibrary.importMediaItem(
            StudyLibraryId.en,
            NewMediaItemRequest(
              mediaType: 'video',
              title: 'Mini Player Episode',
              sourceScheme: MediaSourceScheme.local,
              sourceUri: videoFile.path,
              durationMs: 120000,
            ),
          );
          expect(imported.isOk, isTrue, reason: '${imported.errorOrNull}');
          mediaId = imported.valueOrNull!.id;
          await seedBundle.closeAll();

          root = await bootstrapEchoCompositionRoot(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            storageRoot: tempDir,
            mediaEngine: engine,
            playbackTransport: InMemoryPlaybackTransportPort(),
            hostOs: HostOperatingSystem.windows,
            hostFormFactor: DeviceFormFactor.desktop,
            animateDictationBreathing: false,
          );
          root.container.read(playerExitBehaviorProvider.notifier).state =
              PlayerExitBehavior.miniFloatingPlayer;
        });
        addTearDown(() => tester.runAsync(root.dispose));

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: root.container,
            child: ProviderScope(
              overrides: <Override>[
                playerVideoRenderSurfaceProvider.overrideWithValue(null),
              ],
              child: const EchoApp(),
            ),
          ),
        );
        await tester.pump();
        await _settleDbWork(tester, root: root);
        await _settleDbWork(tester, root: root);

        await tester.tap(find.text('Mini Player Episode'));
        await _settleDbWork(tester, root: root);
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settleDbWork(tester, root: root);
        await engine.play();
        await tester.pump();
        engine.advance(const Duration(seconds: 15));
        await tester.pump();

        // Exit to mini player while playing.
        await tester.tap(find.byKey(const ValueKey<String>('player_back_btn')));
        await _settleDbWork(tester, root: root);
        expect(find.byType(IntensivePlayerView), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('echo_mini_player_bar')),
          findsOneWidget,
        );

        // Continue playing in mini player to 28s.
        engine.advance(const Duration(seconds: 13));
        await tester.pump(const Duration(seconds: 1));
        await _settleDbWork(tester, root: root, rounds: 15);
        expect(
          await tester.runAsync(
            () => _readDbPosition(root, StudyLibraryId.en, mediaId),
          ),
          28000,
          reason: 'mini player must keep persisting playback progress',
        );

        // Tap mini player reopen button -> must resume at 28s, NOT 0!
        await tester.tap(
          find.byKey(const ValueKey<String>('echo_mini_player_reopen_btn')),
        );
        await _settleDbWork(tester, root: root);
        expect(find.byType(IntensivePlayerView), findsOneWidget);
        expect(engine.currentState.position.inMilliseconds, 28000);

        // Collapse to mini player again, advance 9s (to 37s) inside the 750ms
        // debounce window, then close via mini close button -> must pause,
        // flush 37s immediately, hide mini bar, and refresh detail.
        await engine.play();
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey<String>('player_back_btn')));
        await _settleDbWork(tester, root: root);
        expect(
          find.byKey(const ValueKey<String>('echo_mini_player_bar')),
          findsOneWidget,
        );
        engine.advance(const Duration(seconds: 9));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(
          find.byKey(const ValueKey<String>('echo_mini_player_close_btn')),
        );
        await _settleDbWork(tester, root: root);
        expect(
          find.byKey(const ValueKey<String>('echo_mini_player_bar')),
          findsNothing,
        );
        expect(engine.currentState.isPlaying, isFalse);
        expect(
          await tester.runAsync(
            () => _readDbPosition(root, StudyLibraryId.en, mediaId),
          ),
          37000,
          reason: 'closing mini player must immediately flush pending progress',
        );
      },
    );

    testWidgets(
      're-entering an identical PlayerLaunchRequest after exit rebuilds a fresh lifecycle and persists on the second exit',
      timeout: const Timeout(Duration(seconds: 60)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final innerEngine =
            FakeMediaEngine(duration: const Duration(seconds: 120));
        final engine = _CountingResumeEngine(innerEngine);
        addTearDown(innerEngine.dispose);

        late String mediaId;
        late String otherId;
        late EchoCompositionRoot root;
        final fileA = File('${tempDir.path}/reenter_a.mp4')
          ..writeAsBytesSync(<int>[1, 2, 3, 4]);
        final fileB = File('${tempDir.path}/reenter_b.mp4')
          ..writeAsBytesSync(<int>[5, 6, 7, 8]);

        await tester.runAsync(() async {
          final seedBundle = SqliteStorageBundle.open(rootDir: tempDir);
          await seedBundle.globalStorage.setActiveLibraryId(StudyLibraryId.en);
          await seedBundle.globalStorage.setSetting(
            SettingsRepository.onboardingCompletedKey,
            jsonEncode(true),
          );
          mediaId = (await seedBundle.mediaLibrary.importMediaItem(
            StudyLibraryId.en,
            NewMediaItemRequest(
              mediaType: 'video',
              title: 'Reenter Video A',
              sourceScheme: MediaSourceScheme.local,
              sourceUri: fileA.path,
              durationMs: 120000,
            ),
          ))
              .valueOrNull!
              .id;
          otherId = (await seedBundle.mediaLibrary.importMediaItem(
            StudyLibraryId.en,
            NewMediaItemRequest(
              mediaType: 'video',
              title: 'Other Video B',
              sourceScheme: MediaSourceScheme.local,
              sourceUri: fileB.path,
              durationMs: 120000,
            ),
          ))
              .valueOrNull!
              .id;
          await seedBundle.closeAll();

          root = await bootstrapEchoCompositionRoot(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            storageRoot: tempDir,
            mediaEngine: engine,
            playbackTransport: InMemoryPlaybackTransportPort(),
            hostOs: HostOperatingSystem.windows,
            hostFormFactor: DeviceFormFactor.desktop,
            animateDictationBreathing: false,
          );
        });
        addTearDown(() => tester.runAsync(root.dispose));

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: root.container,
            child: ProviderScope(
              overrides: <Override>[
                playerVideoRenderSurfaceProvider.overrideWithValue(null),
              ],
              child: const EchoApp(),
            ),
          ),
        );
        await tester.pump();
        await _settleDbWork(tester, root: root);
        await _settleDbWork(tester, root: root);

        // 1. Open Video A (initialPositionMs=0), exit immediately at 0s.
        await tester.tap(find.byKey(ValueKey<String>('library_card_$mediaId')));
        await _settleDbWork(tester, root: root);
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settleDbWork(tester, root: root);
        engine.pauseCalls = 0;
        engine.clearAbLoopCalls = 0;
        await tester.tap(find.byKey(const ValueKey<String>('player_back_btn')));
        await _settleDbWork(tester, root: root);
        expect(find.byType(IntensivePlayerView), findsNothing);
        expect(engine.pauseCalls, 1);

        // 2. Re-enter identical PlayerLaunchRequest (still initialPositionMs=0),
        // play via transport to 19s, and exit again -> must pause & persist 19s!
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settleDbWork(tester, root: root);
        expect(find.byType(IntensivePlayerView), findsOneWidget);
        await innerEngine.play();
        await tester.pump();
        innerEngine.advance(const Duration(seconds: 19));
        await tester.pump();

        engine.pauseCalls = 0;
        engine.clearAbLoopCalls = 0;
        await tester.tap(find.byKey(const ValueKey<String>('player_back_btn')));
        await _settleDbWork(tester, root: root);
        expect(find.byType(IntensivePlayerView), findsNothing);
        expect(engine.pauseCalls, 1);
        expect(engine.clearAbLoopCalls, 1);
        expect(
          await tester.runAsync(
            () => _readDbPosition(root, StudyLibraryId.en, mediaId),
          ),
          19000,
        );

        // 3. Mini player replacement: enter mini player on Video A, advance 5s
        // (24s) inside debounce window, then directly open Video B -> Video A's
        // 24s progress must be flushed before switching!
        root.container.read(playerExitBehaviorProvider.notifier).state =
            PlayerExitBehavior.miniFloatingPlayer;
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settleDbWork(tester, root: root);
        await innerEngine.play();
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey<String>('player_back_btn')));
        await _settleDbWork(tester, root: root);
        expect(
          find.byKey(const ValueKey<String>('echo_mini_player_bar')),
          findsOneWidget,
        );
        innerEngine.advance(const Duration(seconds: 5));
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.byKey(const ValueKey<String>('detail_back_btn')));
        await _settleDbWork(tester, root: root);
        await tester.tap(find.byKey(ValueKey<String>('library_card_$otherId')));
        await _settleDbWork(tester, root: root);
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settleDbWork(tester, root: root);
        expect(
          find.byKey(const ValueKey<String>('echo_mini_player_bar')),
          findsNothing,
        );
        expect(
          await tester.runAsync(
            () => _readDbPosition(root, StudyLibraryId.en, mediaId),
          ),
          24000,
          reason:
              'replacing an active mini player with another media must flush pending mini progress',
        );
      },
    );

    testWidgets(
      'single-owner exit chain runs one pause/clear/flush on rapid double-tap and preserves rapid jump to another episode',
      timeout: const Timeout(Duration(seconds: 60)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final innerEngine =
            FakeMediaEngine(duration: const Duration(seconds: 120));
        final engine = _CountingResumeEngine(innerEngine);
        addTearDown(innerEngine.dispose);

        late String ep1Id;
        late String ep2Id;
        late EchoCompositionRoot root;
        final ep1File = File('${tempDir.path}/fast_ep1.mp4')
          ..writeAsBytesSync(<int>[1, 2, 3, 4]);
        final ep2File = File('${tempDir.path}/fast_ep2.mp4')
          ..writeAsBytesSync(<int>[5, 6, 7, 8]);

        await tester.runAsync(() async {
          final seedBundle = SqliteStorageBundle.open(rootDir: tempDir);
          await seedBundle.globalStorage.setActiveLibraryId(StudyLibraryId.en);
          await seedBundle.globalStorage.setSetting(
            SettingsRepository.onboardingCompletedKey,
            jsonEncode(true),
          );
          ep1Id = (await seedBundle.mediaLibrary.importMediaItem(
            StudyLibraryId.en,
            NewMediaItemRequest(
              mediaType: 'video',
              title: 'Fast Exit Ep1',
              sourceScheme: MediaSourceScheme.local,
              sourceUri: ep1File.path,
              durationMs: 120000,
            ),
          ))
              .valueOrNull!
              .id;
          ep2Id = (await seedBundle.mediaLibrary.importMediaItem(
            StudyLibraryId.en,
            NewMediaItemRequest(
              mediaType: 'video',
              title: 'Fast Jump Ep2',
              sourceScheme: MediaSourceScheme.local,
              sourceUri: ep2File.path,
              durationMs: 120000,
            ),
          ))
              .valueOrNull!
              .id;
          await seedBundle.closeAll();

          root = await bootstrapEchoCompositionRoot(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            storageRoot: tempDir,
            mediaEngine: engine,
            playbackTransport: InMemoryPlaybackTransportPort(),
            hostOs: HostOperatingSystem.windows,
            hostFormFactor: DeviceFormFactor.desktop,
            animateDictationBreathing: false,
          );
        });
        addTearDown(() => tester.runAsync(root.dispose));

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: root.container,
            child: ProviderScope(
              overrides: <Override>[
                playerVideoRenderSurfaceProvider.overrideWithValue(null),
              ],
              child: const EchoApp(),
            ),
          ),
        );
        await tester.pump();
        await _settleDbWork(tester, root: root);
        await _settleDbWork(tester, root: root);

        // Open Ep1 and advance to 18s.
        await tester.tap(find.byKey(ValueKey<String>('library_card_$ep1Id')));
        await _settleDbWork(tester, root: root);
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settleDbWork(tester, root: root);
        await innerEngine.play();
        await tester.pump();
        innerEngine.advance(const Duration(seconds: 18));
        await tester.pump();

        // Hold pause in-flight and double-tap player_back_btn rapidly.
        final pauseGate1 = Completer<void>();
        engine.pauseGate = pauseGate1;
        engine.pauseCalls = 0;
        engine.clearAbLoopCalls = 0;

        await tester.tap(find.byKey(const ValueKey<String>('player_back_btn')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey<String>('player_back_btn')));
        await tester.pump();

        expect(engine.pauseCalls, 1);
        expect(engine.clearAbLoopCalls, 1);

        pauseGate1.complete();
        engine.pauseGate = null;
        await _settleDbWork(tester, root: root);

        expect(find.byType(IntensivePlayerView), findsNothing);
        expect(find.byKey(const ValueKey<String>('detail_play_cta')),
            findsOneWidget);
        expect(engine.pauseCalls, 1);
        expect(engine.clearAbLoopCalls, 1);
        expect(
          await tester.runAsync(
            () => _readDbPosition(root, StudyLibraryId.en, ep1Id),
          ),
          18000,
        );

        // Reopen Ep1, advance to 24s, initiate exit (pause held in-flight),
        // then immediately trigger a rapid source jump to Ep2 at 31s.
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settleDbWork(tester, root: root);
        expect(innerEngine.currentState.position.inMilliseconds, 18000);
        await innerEngine.play();
        await tester.pump();
        innerEngine.advance(const Duration(seconds: 6));
        await tester.pump();

        final pauseGate2 = Completer<void>();
        engine.pauseGate = pauseGate2;
        engine.pauseCalls = 0;
        engine.clearAbLoopCalls = 0;

        await tester.tap(find.byKey(const ValueKey<String>('player_back_btn')));
        await tester.pump();

        // Trigger rapid source jump to Ep2 while Ep1's exit is still awaiting pause.
        root.container.read(pendingSourceJumpProvider.notifier).state = (
          mediaId: ep2Id,
          timestampMs: 31000,
        );
        await _settleDbWork(tester, root: root, rounds: 12);

        // Now complete Ep1's exit pause: it must NOT close Ep2 or wipe Ep1's progress.
        pauseGate2.complete();
        engine.pauseGate = null;
        await _settleDbWork(tester, root: root);

        expect(find.byType(IntensivePlayerView), findsOneWidget);
        expect(find.text('Fast Jump Ep2'), findsWidgets);
        expect(innerEngine.currentState.sourceUri, ep2File.path);
        expect(innerEngine.currentState.position.inMilliseconds, 31000);
        expect(
          await tester.runAsync(
            () => _readDbPosition(root, StudyLibraryId.en, ep1Id),
          ),
          24000,
        );
      },
    );
  });
}
