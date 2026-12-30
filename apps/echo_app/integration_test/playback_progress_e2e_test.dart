import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:adapter_media/adapter_media.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/device_identity_source.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_import/feature_import.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

/// Real native-runtime E2E regression for Issue #297 (playback progress
/// persistence & continue-learning resume).
///
/// Exercises the REAL stack end-to-end:
///   real `MediaKitEngineAdapter` (`libmpv` / `Mpv.framework`)
///   + real `MediaKitVideoSurfaceWidget` inside `EchoApp`
///   + real on-disk `SqliteStorageBundle`
///   + real `LocalVfsStreamProxy` (SMB loopback HTTP)
///   + true cold restart (dispose SQLite + libmpv, reboot fresh composition root
///     against the same on-disk directory).
///
/// Pass either:
///   `--dart-define=ECHO_TEST_VIDEO=/path/to/video.mp4` (or `.mkv`)
/// or:
///   `--dart-define=ECHO_TEST_VIDEO_URL=http://127.0.0.1:<port>/video.mkv`
/// Optional screenshot directory:
///   `--dart-define=ECHO_SCREENSHOT_DIR=/path/to/screenshots`
const String _testVideoPath = String.fromEnvironment('ECHO_TEST_VIDEO');
const String _testVideoUrl = String.fromEnvironment('ECHO_TEST_VIDEO_URL');
const String _screenshotDirPath = String.fromEnvironment('ECHO_SCREENSHOT_DIR');

Future<Uint8List> _loadSyntheticVideoBytes() async {
  if (_testVideoUrl.isNotEmpty) {
    final uri = Uri.parse(_testVideoUrl);
    Object? lastError;
    for (var attempt = 1; attempt <= 10; attempt++) {
      final client = HttpClient()
        ..findProxy = ((_) => 'DIRECT')
        ..connectionTimeout = const Duration(seconds: 6);
      try {
        final req = await client.getUrl(uri);
        final res = await req.close().timeout(const Duration(seconds: 30));
        if (res.statusCode != HttpStatus.ok) {
          throw HttpException(
            'Failed to fetch ECHO_TEST_VIDEO_URL: HTTP ${res.statusCode}',
          );
        }
        final builder = BytesBuilder(copy: false);
        await for (final chunk in res) {
          builder.add(chunk);
        }
        return builder.takeBytes();
      } on SocketException catch (e) {
        lastError = e;
        // ignore: avoid_print
        print('[E2E_297] _loadSyntheticVideoBytes attempt=$attempt retry: $e');
      } on TimeoutException catch (e) {
        lastError = e;
        // ignore: avoid_print
        print('[E2E_297] _loadSyntheticVideoBytes attempt=$attempt retry: $e');
      } finally {
        client.close(force: true);
      }
      if (attempt < 10) {
        await Future<void>.delayed(const Duration(seconds: 3));
      }
    }
    throw StateError(
      'Failed to fetch ECHO_TEST_VIDEO_URL after 10 attempts ($uri): $lastError',
    );
  }
  return File(_testVideoPath).readAsBytes();
}

final class _MinimalEnDict implements DictionaryPort {
  @override
  Result<String, EchoError> normalizeLemma({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
  }) =>
      Ok<String, EchoError>(surfaceWord.trim().toLowerCase());

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) async =>
      const Ok<DictionaryEntryDetail?, EchoError>(null);
}

final class _LoopbackOnlySmbTransport implements SmbTransport {
  _LoopbackOnlySmbTransport(this._bytes);

  final Uint8List _bytes;

  void _assertLoopbackHost(SmbEndpoint endpoint) {
    if (endpoint.host != '127.0.0.1' && endpoint.host != 'localhost') {
      throw StateError(
        'Synthetic E2E SMB transport refused non-loopback host: '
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

final class _BytesSmbVfsAdapter implements VfsAdapter {
  _BytesSmbVfsAdapter(this._bytes);

  final Uint8List _bytes;
  int rangeRequests = 0;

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
    rangeRequests++;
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

Future<void> _pumpFrame(WidgetTester tester) async {
  WidgetsBinding.instance.ensureVisualUpdate();
  await tester.pump();
}

Future<void> _pumpReal(
  WidgetTester tester, {
  int rounds = 15,
  Duration delay = const Duration(milliseconds: 50),
}) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(delay);
    await _pumpFrame(tester);
  }
}

bool _matchesLocalFileUri(String? uri, File file) {
  if (uri == null || uri.isEmpty) return false;
  if (uri == file.path) return true;
  try {
    return uri == file.resolveSymbolicLinksSync();
  } catch (_) {
    return false;
  }
}

Future<void> _waitForFinder(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 25),
  String? label,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await _pumpFrame(tester);
    if (finder.evaluate().isNotEmpty) return;
  }
  throw TestFailure(
    'Timed out waiting for ${label ?? finder.toString()}',
  );
}

void _stage(String name) {
  // ignore: avoid_print
  print('[E2E_297_STAGE] $name');
}

Future<void> _tapFinder(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 25),
  String? label,
}) async {
  final waitSw = Stopwatch()..start();
  await _waitForFinder(tester, finder, timeout: timeout, label: label);
  waitSw.stop();
  await tester.ensureVisible(finder);
  await _pumpFrame(tester);
  // Wait for any iOS CupertinoPage slide transition to finish moving the target
  // into a settled hit-testable rect so taps never land mid-transition behind
  // RenderIgnorePointer. Use an independent post-appearance settle budget so a
  // slow route load on a throttled Intel Simulator never starves hit-test
  // settling down to 0ms.
  final settleSw = Stopwatch()..start();
  final settleDeadline = DateTime.now().add(timeout);
  final hitTestable = finder.hitTestable();
  Offset? prevCenter;
  var frames = 0;
  var reEnsuredVisible = false;
  while (DateTime.now().isBefore(settleDeadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await _pumpFrame(tester);
    frames++;
    if (hitTestable.evaluate().isNotEmpty) {
      final center = tester.getCenter(finder);
      if (prevCenter != null && (center - prevCenter).distance < 0.5) {
        await tester.tap(finder);
        await _pumpFrame(tester);
        return;
      }
      prevCenter = center;
    } else {
      prevCenter = null;
      if (!reEnsuredVisible &&
          frames >= 10 &&
          finder.evaluate().isNotEmpty) {
        reEnsuredVisible = true;
        await tester.ensureVisible(finder);
        await _pumpFrame(tester);
      }
    }
  }
  final foundCount = finder.evaluate().length;
  final hitCount = hitTestable.evaluate().length;
  final lastCenter = foundCount > 0 ? tester.getCenter(finder) : null;
  throw TestFailure(
    'Timed out waiting for hit-testable ${label ?? finder.toString()} '
    '(waitMs=${waitSw.elapsedMilliseconds}, '
    'settleMs=${settleSw.elapsedMilliseconds}, frames=$frames, '
    'found=$foundCount, hit=$hitCount, center=$lastCenter)',
  );
}

Future<void> _waitForCondition(
  WidgetTester tester,
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 30),
  required String reason,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await _pumpFrame(tester);
    if (predicate()) return;
  }
  throw TestFailure('Timed out waiting for condition: $reason');
}

Future<void> _maybeCaptureScreenshot(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String fileName,
) async {
  if (_screenshotDirPath.isEmpty) return;
  await _pumpReal(tester, rounds: 5, delay: const Duration(milliseconds: 40));
  final ctx = boundaryKey.currentContext;
  if (ctx == null) return;
  final ro = ctx.findRenderObject();
  if (ro is! RenderRepaintBoundary) return;
  final image = await ro.toImage(pixelRatio: 1.0);
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return;
    final dir = Directory(_screenshotDirPath);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final sep = Platform.pathSeparator;
    File('${dir.path}$sep$fileName')
        .writeAsBytesSync(data.buffer.asUint8List(), flush: true);
  } finally {
    image.dispose();
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  testWidgets(
    'Issue #297 real libmpv + on-disk SQLite series, SMB loopback, library isolation, and cold-restart continue-learning resume',
    timeout: const Timeout(Duration(minutes: 4)),
    (tester) async {
      _stage('body_start');
      expect(
        _testVideoUrl.isNotEmpty ||
            (_testVideoPath.isNotEmpty && File(_testVideoPath).existsSync()),
        isTrue,
        reason:
            'Pass --dart-define=ECHO_TEST_VIDEO=/path/to/video or '
            '--dart-define=ECHO_TEST_VIDEO_URL=http://127.0.0.1:<port>/video',
      );

      final videoBytes = await _loadSyntheticVideoBytes();
      expect(videoBytes.length, greaterThan(1024));
      _stage('video_loaded bytes=${videoBytes.length}');

      final ext = (_testVideoUrl.isNotEmpty ? _testVideoUrl : _testVideoPath)
              .toLowerCase()
              .endsWith('.mkv')
          ? 'mkv'
          : 'mp4';
      final tempDir =
          Directory.systemTemp.createTempSync('echo_297_real_e2e_');
      final sep = Platform.pathSeparator;
      final ep1File = File('${tempDir.path}${sep}Show_Ep1.$ext')
        ..writeAsBytesSync(videoBytes, flush: true);
      final ep2File = File('${tempDir.path}${sep}Show_Ep2.$ext')
        ..writeAsBytesSync(videoBytes, flush: true);
      final jaFile = File('${tempDir.path}${sep}JA_Ep1.$ext')
        ..writeAsBytesSync(videoBytes, flush: true);

      final storageRoot = Directory('${tempDir.path}${sep}storage')
        ..createSync(recursive: true);

      EchoCompositionRoot? activeRoot;
      MediaKitEngineAdapter? activeTransport;
      addTearDown(() async {
        await activeRoot?.dispose();
        await activeTransport?.dispose();
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });

      // Seed on-disk SQLite with:
      // - JA library item with existing progress (14000ms) -> isolation check
      // - EN SMB connection & SMB media item (durationMs=0) -> SMB + backfill
      final seedBundle = SqliteStorageBundle.open(rootDir: storageRoot);
      await seedBundle.globalStorage.setActiveLibraryId(StudyLibraryId.en);
      await seedBundle.globalStorage.setSetting(
        SettingsRepository.onboardingCompletedKey,
        jsonEncode(true),
      );
      // Keep this local/SMB playback-progress E2E deterministic offline so
      // background cover backfill does not dial live api.tvmaze.com:443 or
      // emit post-teardown SocketException cancellation noise while local/SMB
      // metadata duration backfill stays active.
      await seedBundle.globalStorage.setSetting(
        SettingsRepository.coverAutoScrapeKey,
        jsonEncode(false),
      );
      final jaImport = await seedBundle.mediaLibrary.importMediaItem(
        StudyLibraryId.ja,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'JA Isolated Video',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: jaFile.path,
          durationMs: 40000,
          lastPositionMs: 14000,
        ),
      );
      expect(jaImport.isOk, isTrue, reason: '${jaImport.errorOrNull}');
      final jaMediaId = jaImport.valueOrNull!.id;

      final smbConn = await seedBundle.remoteConnections.saveConnection(
        id: 'e2e-smb-conn',
        protocol: VfsProtocol.smb,
        name: 'E2E SMB',
        endpointUrl: 'smb://127.0.0.1/Media',
      );
      expect(smbConn.isOk, isTrue, reason: '${smbConn.errorOrNull}');
      final smbImport = await seedBundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'SMB Drama Ep3',
          sourceScheme: MediaSourceScheme.smb,
          sourceUri: 'smb://127.0.0.1/Media/Show/Ep3.$ext',
          sourceConnId: 'e2e-smb-conn',
          durationMs: 0,
        ),
      );
      expect(smbImport.isOk, isTrue, reason: '${smbImport.errorOrNull}');
      final smbMediaId = smbImport.valueOrNull!.id;
      await seedBundle.closeAll();

      // =====================================================================
      // SESSION 1: Boot real EchoApp + real MediaKitEngineAdapter (#1)
      // Resolve host OS & form factor via real production startup path.
      // =====================================================================
      final hostOs1 = detectHostOperatingSystem();
      final hostFormFactor1 =
          await resolveHostDeviceFormFactor(osOverride: hostOs1);
      final vfs1 = _BytesSmbVfsAdapter(videoBytes);
      final smbTransport1 = _LoopbackOnlySmbTransport(videoBytes);
      final transport1 = MediaKitEngineAdapter();
      activeTransport = transport1;
      final root1 = await bootstrapEchoCompositionRoot(
        dictionaryAdaptersByLanguage: <StudyLibraryId, DictionaryPort>{
          StudyLibraryId.en: _MinimalEnDict(),
        },
        storageRoot: storageRoot,
        playbackTransport: transport1,
        smbTransport: smbTransport1,
        hostOs: hostOs1,
        hostFormFactor: hostFormFactor1,
        animateDictationBreathing: false,
      );
      activeRoot = root1;

      final createdSeries = await root1.container
          .read(importRepositoryProvider)
          .createVirtualSeries(
            title: 'E2E Drama Series',
            episodes: <SeriesEpisodeDraft>[
              SeriesEpisodeDraft(
                filePath: ep1File.path,
                title: 'Drama Ep1',
                mediaType: 'video',
                durationMs: 40000,
              ),
              SeriesEpisodeDraft(
                filePath: ep2File.path,
                title: 'Drama Ep2',
                mediaType: 'video',
                durationMs: 40000,
              ),
            ],
            lastBrowseDir: tempDir.path,
            deferMetadataProbe: true,
          );
      expect(createdSeries.isOk, isTrue, reason: '${createdSeries.errorOrNull}');
      final seriesId = createdSeries.valueOrNull!;
      final seriesDetail1 = await root1.bundle.containerAndGroup
          .loadSeriesDetail(StudyLibraryId.en, seriesId);
      final ep1Id = seriesDetail1.valueOrNull!.episodes[0].item.id;
      final ep2Id = seriesDetail1.valueOrNull!.episodes[1].item.id;

      // Seed a flashcard learning record on Ep1 to verify zero data loss.
      const seededCardId = 'e2e-card-ep1';
      final saveCard = await root1.bundle.learningRecords.saveFlashcard(
        StudyLibraryId.en,
        const FlashcardRecord(
          id: seededCardId,
          languageCode: 'en',
          cardType: 'word',
          frontText: 'continuity',
          backMeaning: '连续性',
          mediaId: null,
          dueAt: 1000,
          updatedAt: 1000,
        ),
      );
      expect(saveCard.isOk, isTrue, reason: '${saveCard.errorOrNull}');

      final boundaryKey1 = GlobalKey();
      _stage(
        'pump_widget_1_start hostOs=${hostOs1.name} '
        'formFactor=${hostFormFactor1.name} '
        'lifecycle=${binding.lifecycleState} '
        'framesEnabled=${binding.framesEnabled}',
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey1,
          child: UncontrolledProviderScope(
            container: root1.container,
            child: ProviderScope(
              overrides: <Override>[
                smbEnableWindowsUncProvider.overrideWithValue(false),
                vfsAdapterFactoryProvider.overrideWithValue((_, __) => vfs1),
              ],
              child: const EchoApp(),
            ),
          ),
        ),
      );
      _stage('pump_widget_1_done');
      await _waitForFinder(
        tester,
        find.byKey(ValueKey<String>('library_card_$seriesId')),
      );
      _stage('library_ready_1');

      // 1A. Open Series -> Ep1 -> play to ~4s -> Back.
      await _tapFinder(
        tester,
        find.byKey(ValueKey<String>('library_card_$seriesId')),
        label: 'library_card_$seriesId (session 1)',
      );
      await _tapFinder(
        tester,
        find.byKey(ValueKey<String>('series_episode_$ep1Id')),
        label: 'series_episode_$ep1Id',
      );
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('detail_play_cta')),
        label: 'detail_play_cta (Ep1)',
      );
      await _waitForFinder(tester, find.byType(IntensivePlayerView));
      await _waitForCondition(
        tester,
        () =>
            _matchesLocalFileUri(transport1.currentState.source?.uri, ep1File) &&
            transport1.currentState.duration > Duration.zero,
        reason: 'Ep1 real libmpv duration > 0',
      );
      await transport1.seek(const Duration(seconds: 4));
      await transport1.play();
      await _waitForCondition(
        tester,
        () => transport1.currentState.position.inMilliseconds >= 5000,
        reason: 'Ep1 real libmpv advances past 5s',
      );
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('player_back_btn')),
        label: 'player_back_btn (Ep1)',
      );
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('detail_back_btn')),
        label: 'detail_back_btn (Ep1)',
      );

      // 1B. Switch to Ep2 -> seek to 12s & play past 13.5s -> Back to Series.
      await _tapFinder(
        tester,
        find.byKey(ValueKey<String>('series_episode_$ep2Id')),
        label: 'series_episode_$ep2Id',
      );
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('detail_play_cta')),
        label: 'detail_play_cta (Ep2)',
      );
      await _waitForFinder(tester, find.byType(IntensivePlayerView));
      await _waitForCondition(
        tester,
        () =>
            _matchesLocalFileUri(transport1.currentState.source?.uri, ep2File) &&
            transport1.currentState.duration > Duration.zero,
        reason: 'Ep2 real libmpv loaded with duration > 0',
      );
      await transport1.seek(const Duration(seconds: 12));
      await transport1.play();
      await _waitForCondition(
        tester,
        () => transport1.currentState.position.inMilliseconds >= 13500,
        reason: 'Ep2 real libmpv advances past 13.5s',
      );
      await _maybeCaptureScreenshot(tester, boundaryKey1, '01_ep2_playing.png');
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('player_back_btn')),
        label: 'player_back_btn (Ep2)',
      );
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('detail_back_btn')),
        label: 'detail_back_btn (Ep2)',
      );
      await _waitForFinder(
        tester,
        find.byKey(const ValueKey<String>('series_detail_back_btn')),
      );
      await _maybeCaptureScreenshot(
        tester,
        boundaryKey1,
        '02_series_after_ep2_back.png',
      );
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('series_detail_back_btn')),
        label: 'series_detail_back_btn (session 1)',
      );

      // 1C. Open SMB loopback proxy video -> seek to 9s & play past 10.5s -> Back.
      await _tapFinder(
        tester,
        find.byKey(ValueKey<String>('library_card_$smbMediaId')),
        label: 'library_card_$smbMediaId (session 1)',
      );
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('detail_play_cta')),
        label: 'detail_play_cta (SMB session 1)',
      );
      await _waitForFinder(tester, find.byType(IntensivePlayerView));
      await _waitForCondition(
        tester,
        () =>
            (transport1.currentState.source?.uri
                    .startsWith('http://127.0.0.1:') ??
                false) &&
            transport1.currentState.duration > Duration.zero,
        reason: 'SMB loopback real libmpv loaded with duration > 0',
      );
      await transport1.seek(const Duration(seconds: 9));
      await transport1.play();
      await _waitForCondition(
        tester,
        () => transport1.currentState.position.inMilliseconds >= 10500,
        reason: 'SMB real libmpv advances past 10.5s',
      );
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('player_back_btn')),
        label: 'player_back_btn (SMB session 1)',
      );
      await _waitForFinder(
        tester,
        find.byKey(const ValueKey<String>('detail_play_cta')),
      );
      await _pumpReal(tester, rounds: 10);

      // Verify DB writes before cold restart.
      final preRestartEp1 =
          (await root1.bundle.mediaLibrary.loadMediaDetail(StudyLibraryId.en, ep1Id))
              .valueOrNull!
              .item;
      final preRestartEp2 =
          (await root1.bundle.mediaLibrary.loadMediaDetail(StudyLibraryId.en, ep2Id))
              .valueOrNull!
              .item;
      final preRestartSmb = (await root1.bundle.mediaLibrary
              .loadMediaDetail(StudyLibraryId.en, smbMediaId))
          .valueOrNull!
          .item;
      // ignore: avoid_print
      print(
        '[E2E_297] PRE_RESTART_DB hostOs=${hostOs1.name} '
        'formFactor=${hostFormFactor1.name} '
        'ep1Pos=${preRestartEp1.lastPositionMs} '
        'ep2Pos=${preRestartEp2.lastPositionMs} '
        'smbPos=${preRestartSmb.lastPositionMs} smbDur=${preRestartSmb.durationMs} '
        'smbRangeReqs=${vfs1.rangeRequests}',
      );
      expect(preRestartEp1.lastPositionMs, greaterThanOrEqualTo(4500));
      expect(preRestartEp2.lastPositionMs, greaterThanOrEqualTo(13000));
      expect(preRestartSmb.lastPositionMs, greaterThanOrEqualTo(10000));
      expect(preRestartSmb.durationMs, greaterThan(20000));
      expect(vfs1.rangeRequests, greaterThan(0));

      // =====================================================================
      // COLD RESTART: unmount widget tree, close SQLite, dispose libmpv #1,
      // and bootstrap brand-new root #2 + libmpv #2 against same storageRoot.
      // =====================================================================
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpReal(tester, rounds: 6);
      await root1.dispose();
      activeRoot = null;
      await transport1.dispose();
      activeTransport = null;

      final hostOs2 = detectHostOperatingSystem();
      final hostFormFactor2 =
          await resolveHostDeviceFormFactor(osOverride: hostOs2);
      final vfs2 = _BytesSmbVfsAdapter(videoBytes);
      final smbTransport2 = _LoopbackOnlySmbTransport(videoBytes);
      final transport2 = MediaKitEngineAdapter();
      activeTransport = transport2;
      final root2 = await bootstrapEchoCompositionRoot(
        dictionaryAdaptersByLanguage: <StudyLibraryId, DictionaryPort>{
          StudyLibraryId.en: _MinimalEnDict(),
        },
        storageRoot: storageRoot,
        playbackTransport: transport2,
        smbTransport: smbTransport2,
        hostOs: hostOs2,
        hostFormFactor: hostFormFactor2,
        animateDictationBreathing: false,
      );
      activeRoot = root2;

      // Verify DB integrity + isolation + preserved learning records after cold restart.
      final postRestartEp1 =
          (await root2.bundle.mediaLibrary.loadMediaDetail(StudyLibraryId.en, ep1Id))
              .valueOrNull!
              .item;
      final postRestartEp2 =
          (await root2.bundle.mediaLibrary.loadMediaDetail(StudyLibraryId.en, ep2Id))
              .valueOrNull!
              .item;
      final postRestartSmb = (await root2.bundle.mediaLibrary
              .loadMediaDetail(StudyLibraryId.en, smbMediaId))
          .valueOrNull!
          .item;
      final postRestartJa = (await root2.bundle.mediaLibrary
              .loadMediaDetail(StudyLibraryId.ja, jaMediaId))
          .valueOrNull!
          .item;
      final postRestartCards = (await root2.bundle.learningRecords
              .listFlashcards(StudyLibraryId.en))
          .valueOrNull!;
      final postRestartSeries = (await root2.bundle.containerAndGroup
              .loadSeriesDetail(StudyLibraryId.en, seriesId))
          .valueOrNull!;
      // ignore: avoid_print
      print(
        '[E2E_297] POST_RESTART_DB hostOs=${hostOs2.name} '
        'formFactor=${hostFormFactor2.name} '
        'resumeEpisodeIndex=${postRestartSeries.resumeEpisodeIndex} '
        'ep1Pos=${postRestartEp1.lastPositionMs} '
        'ep2Pos=${postRestartEp2.lastPositionMs} '
        'smbPos=${postRestartSmb.lastPositionMs} '
        'jaPos=${postRestartJa.lastPositionMs} '
        'cards=${postRestartCards.length}',
      );
      expect(postRestartEp1.lastPositionMs, preRestartEp1.lastPositionMs);
      expect(postRestartEp2.lastPositionMs, preRestartEp2.lastPositionMs);
      expect(postRestartSmb.lastPositionMs, preRestartSmb.lastPositionMs);
      expect(postRestartJa.lastPositionMs, 14000);
      expect(postRestartCards.any((c) => c.id == seededCardId), isTrue);
      expect(postRestartSeries.resumeEpisodeIndex, 1);

      final boundaryKey2 = GlobalKey();
      _stage(
        'pump_widget_2_start lifecycle=${binding.lifecycleState} '
        'framesEnabled=${binding.framesEnabled}',
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey2,
          child: UncontrolledProviderScope(
            container: root2.container,
            child: ProviderScope(
              overrides: <Override>[
                smbEnableWindowsUncProvider.overrideWithValue(false),
                vfsAdapterFactoryProvider.overrideWithValue((_, __) => vfs2),
              ],
              child: const EchoApp(),
            ),
          ),
        ),
      );
      _stage('pump_widget_2_done');

      // 2A. Open Series -> tap 继续学习 -> must open Ep2 and resume at saved ~13.5s!
      await _tapFinder(
        tester,
        find.byKey(ValueKey<String>('library_card_$seriesId')),
        label: 'library_card_$seriesId (session 2)',
      );
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('series_play_cta')),
        label: 'series_play_cta (session 2)',
      );
      await _waitForFinder(
        tester,
        find.byKey(const ValueKey<String>('detail_play_cta')),
      );
      expect(find.text('Drama Ep2'), findsWidgets);
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('detail_play_cta')),
        label: 'detail_play_cta (Ep2 resume)',
      );
      await _waitForFinder(tester, find.byType(IntensivePlayerView));
      await _waitForCondition(
        tester,
        () =>
            _matchesLocalFileUri(transport2.currentState.source?.uri, ep2File) &&
            transport2.currentState.duration > Duration.zero &&
            transport2.currentState.position.inMilliseconds >=
                preRestartEp2.lastPositionMs - 1500,
        reason:
            'Real libmpv #2 must resume Ep2 near ${preRestartEp2.lastPositionMs}ms',
      );
      final resumedEp2Ms = transport2.currentState.position.inMilliseconds;
      await transport2.play();
      await _waitForCondition(
        tester,
        () => transport2.currentState.position.inMilliseconds >=
            resumedEp2Ms + 1000,
        reason: 'Real libmpv #2 must play forward from resumed Ep2 position',
      );
      await _maybeCaptureScreenshot(
        tester,
        boundaryKey2,
        '03_ep2_resumed_after_cold_restart.png',
      );
      // ignore: avoid_print
      print(
        '[E2E_297] POST_RESTART_SERIES_RESUME ep2Saved=${preRestartEp2.lastPositionMs} '
        'ep2Resumed=$resumedEp2Ms '
        'ep2AfterPlay=${transport2.currentState.position.inMilliseconds}',
      );
      expect(resumedEp2Ms, greaterThanOrEqualTo(preRestartEp2.lastPositionMs - 1500));

      // Navigate back to Library and verify SMB Continue Learning resume too.
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('player_back_btn')),
        label: 'player_back_btn (Ep2 resume)',
      );
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('detail_back_btn')),
        label: 'detail_back_btn (Ep2 resume)',
      );
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('series_detail_back_btn')),
        label: 'series_detail_back_btn (session 2)',
      );
      await _tapFinder(
        tester,
        find.byKey(ValueKey<String>('library_card_$smbMediaId')),
        label: 'library_card_$smbMediaId (session 2)',
      );
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('detail_play_cta')),
        label: 'detail_play_cta (SMB resume)',
      );
      await _waitForFinder(tester, find.byType(IntensivePlayerView));
      await _waitForCondition(
        tester,
        () =>
            (transport2.currentState.source?.uri
                    .startsWith('http://127.0.0.1:') ??
                false) &&
            transport2.currentState.duration > Duration.zero &&
            transport2.currentState.position.inMilliseconds >=
                preRestartSmb.lastPositionMs - 1500,
        reason:
            'Real libmpv #2 over SMB loopback must resume near ${preRestartSmb.lastPositionMs}ms',
      );
      final resumedSmbMs = transport2.currentState.position.inMilliseconds;
      await _maybeCaptureScreenshot(
        tester,
        boundaryKey2,
        '04_smb_resumed_after_cold_restart.png',
      );
      // ignore: avoid_print
      print(
        '[E2E_297] POST_RESTART_SMB_RESUME smbSaved=${preRestartSmb.lastPositionMs} '
        'smbResumed=$resumedSmbMs jaPos=${postRestartJa.lastPositionMs}',
      );
      expect(resumedSmbMs, greaterThanOrEqualTo(preRestartSmb.lastPositionMs - 1500));
    },
  );
}
