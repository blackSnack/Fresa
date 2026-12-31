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
import 'package:echo_app/src/library_backfill_quarantine_store.dart';
import 'package:echo_app/src/platform_bookmarks.dart';
import 'package:echo_app/src/platform_file_pickers.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_import/feature_import.dart';
import 'package:feature_library/feature_library.dart';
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

  testWidgets(
    'Issue #334: iOS PhotoKit phasset:// multi-size/edited probe, tmp-cleanup & registry race guards, cancellation, cold-restart quarantine, Smart Delete preservation, and 4K playback',
    timeout: const Timeout(Duration(minutes: 4)),
    (tester) async {
      final sep = Platform.pathSeparator;
      final workDir =
          await Directory.systemTemp.createTemp('echo_e2e_issue334_');
      final storageDir = Directory('${workDir.path}${sep}storage')
        ..createSync(recursive: true);
      final mediaDir = Directory('${workDir.path}${sep}media')
        ..createSync(recursive: true);

      EchoCompositionRoot? root1;
      EchoCompositionRoot? root2;
      MediaKitEngineAdapter? transport2;
      addTearDown(() async {
        await root2?.dispose();
        await transport2?.dispose();
        await root1?.dispose();
        if (workDir.existsSync()) {
          try {
            workDir.deleteSync(recursive: true);
          } catch (_) {}
        }
      });

      final bookmarks = PlatformSecurityBookmarkService();
      Future<double> samplePhysMb(String tag) async {
        final stats = await bookmarks.readProcessMemoryStats();
        final mb = stats?.physFootprintMb ?? -1.0;
        final resMb = stats?.residentMb ?? -1.0;
        // ignore: avoid_print
        print(
          '[E2E_334] MEM tag=$tag physMb=${mb.toStringAsFixed(1)} '
          'residentMb=${resMb.toStringAsFixed(1)}',
        );
        return mb;
      }

      Future<Map<String, Object?>> readNativeCounters({
        bool reset = false,
      }) async {
        if (!Platform.isIOS) return const <String, Object?>{};
        final raw = await iosPhotoPickerChannel
            .invokeMapMethod<String, Object?>(
          'getNativeDebugCounters',
          <String, Object?>{'reset': reset},
        );
        return raw ?? const <String, Object?>{};
      }

      final memBaseline = await samplePhysMb('baseline');

      // 0. Deterministic native concurrency negative tests on real iOS Simulator:
      //    (a) Async cleanupOrphanedTempExports deletes prior-process session
      //        dirs & legacy flat tmp/echo_ph_* files while leaving concurrent
      //        live current-session exports 100% untouched.
      //    (b) PhotoRequestRegistry 100-round race suite (late-cancel after
      //        finish, cancel-before-register, late-register after finish,
      //        parallel cancel+finish) leaves 0 active / 0 cancellers / 0 cancelled.
      if (Platform.isIOS) {
        final cleanupRes = await iosPhotoPickerChannel
            .invokeMapMethod<String, Object?>(
          'verifyTempExportCleanupIsolation',
        );
        // ignore: avoid_print
        print('[E2E_334] TMP_CLEANUP_RACE $cleanupRes');
        expect(cleanupRes?['status'], 'ok');
        expect(cleanupRes?['priorDirDeleted'], isTrue);
        expect(cleanupRes?['legacyFlatDeleted'], isTrue);
        expect(cleanupRes?['liveSurvivedDuringSweep'], isTrue);
        expect(cleanupRes?['liveIntactAfter'], isTrue);

        final regRes = await iosPhotoPickerChannel
            .invokeMapMethod<String, Object?>(
          'verifyRequestRegistryRaces',
        );
        // ignore: avoid_print
        print('[E2E_334] REGISTRY_RACE $regRes');
        expect(regRes?['status'], 'ok');
        expect(regRes?['earlyCancelCallbackCount'], regRes?['iterations']);
        expect(regRes?['lateRegisterRejectedCount'], regRes?['iterations']);
        expect(regRes?['active'], 0);
        expect(regRes?['cancellers'], 0);
        expect(regRes?['cancelled'], 0);
      }

      // 1. Synthesize multi-size legal H.264 MP4 fixtures on real iOS Simulator
      //    and insert them into the isolated Simulator PHPhotoLibrary so we
      //    verify the REAL `phasset://` PhotoKit path (never user Photos).
      final specs = <({
        String label,
        String fileName,
        int width,
        int height,
        int durationSec,
        int bitrate,
      })>[
        (
          label: 'small_360p',
          fileName: 'synth_small_360p.mp4',
          width: 640,
          height: 360,
          durationSec: 6,
          bitrate: 1200000,
        ),
        (
          label: 'medium_1080p',
          fileName: 'synth_medium_1080p.mp4',
          width: 1920,
          height: 1080,
          durationSec: 6,
          bitrate: 8000000,
        ),
        (
          label: 'long_720p',
          fileName: 'synth_long_720p.mp4',
          width: 1280,
          height: 720,
          durationSec: 12,
          bitrate: 3000000,
        ),
        (
          label: 'large_4k',
          fileName: 'synth_large_4k.mp4',
          width: 3840,
          height: 2160,
          durationSec: 5,
          bitrate: 25000000,
        ),
      ];

      final synthFiles = <String, File>{};
      final photoAssetUris = <String, String>{};
      var photoKitAuthorized = false;
      var editedAssetVerified = false;
      String? editedAssetError;
      String photoKitGateReason = 'not_ios';

      if (Platform.isIOS) {
        for (final spec in specs) {
          final targetPath = '${mediaDir.path}$sep${spec.fileName}';
          final sw = Stopwatch()..start();
          final res = await iosPhotoPickerChannel
              .invokeMapMethod<String, Object?>(
            'synthesizeDebugTestVideo',
            <String, Object?>{
              'path': targetPath,
              'width': spec.width,
              'height': spec.height,
              'durationSec': spec.durationSec,
              'bitrate': spec.bitrate,
            },
          );
          sw.stop();
          expect(
            res?['status'],
            'ok',
            reason: 'Failed to synthesize ${spec.label}: $res',
          );
          final file = File(targetPath);
          expect(file.existsSync(), isTrue);
          final fileBytes = file.lengthSync();
          expect(fileBytes, greaterThan(10000));
          synthFiles[spec.label] = file;
        }

        // Exercise real `exportCompositionToTemp` on a trimmed AVMutableComposition
        // (exact AVFoundation type produced by edited Photos videos) concurrently
        // with async `cleanupOrphanedTempExports()` sweeps.
        final compRes = await iosPhotoPickerChannel
            .invokeMapMethod<String, Object?>(
          'verifyEditedCompositionExportLifecycle',
          <String, Object?>{'path': synthFiles['long_720p']!.path},
        );
        // ignore: avoid_print
        print('[E2E_334] EDITED_COMPOSITION_EXPORT $compRes');
        expect(compRes?['status'], 'ok', reason: 'Composition export failed: $compRes');
        expect(compRes?['inCurrentSessionDir'], isTrue);
        expect(compRes?['existsAfterSweep'], isTrue);
        expect((compRes?['exportedBytes'] as num?)?.toInt() ?? 0, greaterThan(10000));
        expect(compRes?['registryActive'], 0);
        expect(compRes?['registryCancellers'], 0);
        expect(compRes?['registryCancelled'], 0);

        // Attempt to seed into isolated Simulator PHPhotoLibrary to verify the
        // live `phasset://` PhotoKit path. On iOS 18.5 Simulator where Apple's
        // TCC keeps `PHPhotoLibrary.authorizationStatus == .notDetermined`
        // without interactive prompt, record explicit ENV_BLOCKED (never fake
        // PASS) and still execute full native AVFoundation multi-size probes.
        for (final spec in specs) {
          final makeEdited = spec.label == 'long_720p';
          final seedRes = await iosPhotoPickerChannel
              .invokeMapMethod<String, Object?>(
            'seedSimulatorPhotoAsset',
            <String, Object?>{
              'path': synthFiles[spec.label]!.path,
              'suggestedName': spec.fileName,
              if (makeEdited && synthFiles['small_360p'] != null)
                'editedPath': synthFiles['small_360p']!.path,
            },
          );
          if (seedRes?['status'] == 'permissionDenied') {
            photoKitAuthorized = false;
            photoKitGateReason =
                'ios_sim_photokit_permission_not_granted(authStatusRaw=${seedRes?['authStatusRaw']})';
            // ignore: avoid_print
            print(
              '[E2E_334] PHOTOKIT_LIVE_GATE status=ENV_BLOCKED '
              'reason=$photoKitGateReason',
            );
            // ignore: avoid_print
            print(
              '[E2E_334] PHOTOKIT_EDITED status=NOT_RUN '
              'reason=blocked_by_photokit_permission',
            );
            photoAssetUris.clear();
            break;
          }
          expect(
            seedRes?['status'],
            'ok',
            reason: 'Failed to seed PHAsset for ${spec.label}: $seedRes',
          );
          final uri = seedRes!['uri'] as String;
          expect(MediaSourceHandle.isPhotoAssetReference(uri), isTrue);
          photoAssetUris[spec.label] = uri;
          photoKitAuthorized = true;
          photoKitGateReason = 'authorized';
          if (makeEdited) {
            editedAssetVerified = seedRes['edited'] == true;
            editedAssetError = seedRes['editError'] as String?;
            // ignore: avoid_print
            print(
              '[E2E_334] PHOTOKIT_EDITED status=${editedAssetVerified ? 'PASS' : 'NOT_RUN'} '
              'uri=$uri durationMs=${seedRes['durationMs']} '
              'editError=${editedAssetError ?? 'none'}',
            );
          }
        }

        // Reset counters before exercising native probes (real `phasset://`
        // PhotoKit when authorized; real AVURLAsset+AVAssetImageGenerator on
        // local multi-size MP4s when Simulator Photos TCC is ENV_BLOCKED).
        await readNativeCounters(reset: true);

        for (final spec in specs) {
          final probeTarget = photoKitAuthorized
              ? photoAssetUris[spec.label]!
              : synthFiles[spec.label]!.path;
          final probeSw = Stopwatch()..start();
          final probeOutcome = await bookmarks.probeNativeMediaMetadata(
            probeTarget,
            maxWidth: 720,
            captureFrame: true,
          );
          probeSw.stop();
          final physAfter = await samplePhysMb(
            'after_${photoKitAuthorized ? 'phasset' : 'local'}_probe_${spec.label}',
          );
          expect(
            probeOutcome.supported,
            isTrue,
            reason: 'Native probe must support $probeTarget',
          );
          expect(
            probeOutcome.error,
            isNull,
            reason: 'Native probe failed for $probeTarget: ${probeOutcome.error}',
          );
          final meta = probeOutcome.metadata!;
          expect(meta.durationMs, greaterThan(0));
          expect(meta.firstFrameJpeg, isNotNull);
          expect(meta.firstFrameJpeg!.length, greaterThan(100));
          expect(meta.firstFrameJpeg![0], 0xFF);
          expect(meta.firstFrameJpeg![1], 0xD8);
          // ignore: avoid_print
          print(
            '[E2E_334] NATIVE_PROBE pathType=${photoKitAuthorized ? 'phasset' : 'local_avfoundation'} '
            'label=${spec.label} res=${spec.width}x${spec.height} '
            'bytes=${synthFiles[spec.label]!.lengthSync()} '
            'probeMs=${probeSw.elapsedMilliseconds} '
            'durationMs=${meta.durationMs} '
            'thumbBytes=${meta.firstFrameJpeg!.length} '
            'physMb=${physAfter.toStringAsFixed(1)}',
          );
        }

        // Verify cooperative cancellation cleanly cancels and leaves
        // PhotoRequestRegistry counts at 0/0/0.
        final cancelTarget = photoKitAuthorized
            ? photoAssetUris['large_4k']!
            : synthFiles['large_4k']!.path;
        final cancelledToken = CancelToken()..cancel('e2e_cancel_check');
        final cancelOutcome = await bookmarks.probeNativeMediaMetadata(
          cancelTarget,
          cancelToken: cancelledToken,
        );
        expect(cancelOutcome.supported, isTrue);
        expect(cancelOutcome.error?.code, EchoErrorCode.cancelled);

        final afterDirectProbeCounters = await readNativeCounters();
        // ignore: avoid_print
        print('[E2E_334] COUNTERS_AFTER_PROBES $afterDirectProbeCounters');
        if (photoKitAuthorized) {
          expect(
            (afterDirectProbeCounters['probePhotoCalls'] as num?)?.toInt() ?? 0,
            greaterThanOrEqualTo(specs.length),
            reason: 'Must have executed real PHAsset PhotoKit probes',
          );
        } else {
          expect(
            (afterDirectProbeCounters['probeLocalCalls'] as num?)?.toInt() ?? 0,
            greaterThanOrEqualTo(specs.length),
            reason: 'Must have executed real native AVFoundation local probes',
          );
        }
        expect(
          (afterDirectProbeCounters['resolveAssetFullCalls'] as num?)?.toInt(),
          0,
          reason: 'Metadata/cover probes MUST NOT call resolveAsset',
        );
        expect(
          (afterDirectProbeCounters['compositionExportCalls'] as num?)?.toInt(),
          0,
          reason: 'Metadata/cover probes MUST NOT trigger AVAssetExportSession',
        );
        final regCounts =
            afterDirectProbeCounters['registry'] as Map<Object?, Object?>?;
        expect(regCounts?['active'], 0);
        expect(regCounts?['cancellers'], 0);
        expect(regCounts?['cancelled'], 0);

        if (photoKitAuthorized &&
            editedAssetVerified &&
            photoAssetUris['long_720p'] != null) {
          final editedUri = photoAssetUris['long_720p']!;
          final editedAccess = await bookmarks.acquireAccess(editedUri);
          expect(
            editedAccess.isOk,
            isTrue,
            reason: 'Edited PHAsset acquireAccess failed: ${editedAccess.errorOrNull}',
          );
          final editedPath = editedAccess.valueOrNull!.resolvedPath;
          expect(File(editedPath).existsSync(), isTrue);
          await editedAccess.valueOrNull!.release();
          final afterEditedResolve = await readNativeCounters();
          // ignore: avoid_print
          print(
            '[E2E_334] EDITED_RESOLVE path=$editedPath '
            'counters=$afterEditedResolve',
          );
        }
      } else {
        final videoBytes = await _loadSyntheticVideoBytes();
        final fallbackFile = File('${mediaDir.path}${sep}synth_large_4k.mp4')
          ..writeAsBytesSync(videoBytes, flush: true);
        synthFiles['large_4k'] = fallbackFile;
      }

      // 2. Session 1: verify instant (<500ms) `phasset://` short-video import
      //    return AND seed an unclosed in-flight backfill sentinel (simulating
      //    abrupt crash mid-probe) alongside a real flashcard, plus the 4K
      //    video for Session 2 live cold-restart backfill + playback.
      root1 = await bootstrapEchoCompositionRoot(
        storageRoot: storageDir,
        dictionaryAdaptersByLanguage: <StudyLibraryId, DictionaryPort>{
          StudyLibraryId.en: _MinimalEnDict(),
        },
        hostOs: Platform.isIOS
            ? HostOperatingSystem.ios
            : HostOperatingSystem.windows,
        hostFormFactor: Platform.isIOS
            ? DeviceFormFactor.phone
            : DeviceFormFactor.desktop,
        animateDictationBreathing: false,
      );
      await root1.bundle.globalStorage.setSetting(
        SettingsRepository.onboardingCompletedKey,
        jsonEncode(true),
      );
      await root1.bundle.globalStorage.setSetting(
        SettingsRepository.coverAutoScrapeKey,
        jsonEncode(false),
      );

      final shortUri = photoKitAuthorized
          ? photoAssetUris['small_360p']!
          : 'phasset://E2E-SHORT%2FL0%2F001/ShortClip.mov';
      final interruptedUri = photoKitAuthorized
          ? photoAssetUris['medium_1080p']!
          : (synthFiles['medium_1080p'] ?? synthFiles['large_4k']!).path;
      final large4kUri = photoKitAuthorized
          ? photoAssetUris['large_4k']!
          : synthFiles['large_4k']!.path;

      await readNativeCounters(reset: true);
      final importPort1 = root1.bundle.importDataFor(
        StudyLibraryId.en,
        bookmarkService: bookmarks,
      );
      final shortImportSw = Stopwatch()..start();
      final shortPhRes = await importPort1.importPickedFiles(
        PickedLocalFiles(filePaths: <String>[shortUri]),
        fallbackMediaType: 'video',
        targetLanguageCode: 'en',
      );
      shortImportSw.stop();
      expect(shortPhRes.isOk, isTrue);
      expect(shortPhRes.valueOrNull!.importedMediaIds, hasLength(1));
      final shortMediaId = shortPhRes.valueOrNull!.importedMediaIds.single;
      expect(shortImportSw.elapsedMilliseconds, lessThan(500));

      final interruptedItem = (await root1.bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Interrupted Medium Video',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: interruptedUri,
          durationMs: 0,
        ),
      ))
          .valueOrNull!;
      final interruptedMediaId = interruptedItem.id;

      // Persist a real flashcard/learning record tied to the interrupted media
      // to verify startup recovery NEVER wipes DB or deletes learning records.
      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      final savedCard = await root1.bundle.learningRecords.saveFlashcard(
        StudyLibraryId.en,
        FlashcardRecord(
          id: UuidV4.generate(),
          languageCode: 'en',
          mediaId: interruptedMediaId,
          cardType: 'word',
          frontText: 'resilient',
          backMeaning: 'able to recover quickly',
          dueAt: nowMs,
          updatedAt: nowMs,
        ),
      );
      expect(savedCard.isOk, isTrue);

      // Simulate abrupt process death mid-probe: markInFlight persisted in the
      // durable quarantine store, clearInFlight never called before root1 exits.
      final quarantine1 = FileLibraryBackfillQuarantineStore(
        storageRoot: storageDir,
      );
      final marked = await quarantine1.markInFlight('en', interruptedMediaId);
      expect(marked, isTrue);

      // Also import the 4K video with durationMs=0 so Session 2 exercises live
      // cold-restart native backfill + 4K playback.
      final large4kItem = (await root1.bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Synthetic 4K Video',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: large4kUri,
          durationMs: 0,
        ),
      ))
          .valueOrNull!;

      await root1.dispose();
      root1 = null;

      // 3. Session 2 (REAL COLD RESTART): app boots cleanly, quarantines the
      //    interrupted entry without deleting DB/media/learning records,
      //    completes native backfill on the 4K video with ZERO resolveAsset /
      //    AVAssetExportSession, allows Smart Delete of the bad entry while
      //    preserving records & original source media, and plays the 4K video.
      await readNativeCounters(reset: true);
      transport2 = MediaKitEngineAdapter();
      root2 = await bootstrapEchoCompositionRoot(
        storageRoot: storageDir,
        playbackTransport: transport2,
        dictionaryAdaptersByLanguage: <StudyLibraryId, DictionaryPort>{
          StudyLibraryId.en: _MinimalEnDict(),
        },
        hostOs: Platform.isIOS
            ? HostOperatingSystem.ios
            : HostOperatingSystem.windows,
        hostFormFactor: Platform.isIOS
            ? DeviceFormFactor.phone
            : DeviceFormFactor.desktop,
        animateDictationBreathing: false,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: root2.container,
          child: const EchoApp(),
        ),
      );
      await _waitForFinder(tester, find.text('Synthetic 4K Video'));

      await _waitForCondition(
        tester,
        () {
          final st = root2!.container.read(libraryBackfillStateProvider);
          final shortDone = !photoKitAuthorized ||
              st.phaseFor(shortMediaId) == LibraryBackfillPhase.completed;
          return st.phaseFor(interruptedMediaId) ==
                  LibraryBackfillPhase.failed &&
              shortDone &&
              st.phaseFor(large4kItem.id) == LibraryBackfillPhase.completed;
        },
        timeout: const Duration(seconds: 30),
        reason:
            'Cold restart must quarantine interrupted entry and complete 4K native backfill',
      );

      if (Platform.isIOS) {
        final afterBackfillCounters = await readNativeCounters();
        // ignore: avoid_print
        print('[E2E_334] COUNTERS_AFTER_COLD_RESTART_BACKFILL $afterBackfillCounters');
        if (photoKitAuthorized) {
          expect(
            (afterBackfillCounters['probePhotoCalls'] as num?)?.toInt() ?? 0,
            greaterThanOrEqualTo(2),
          );
        } else {
          expect(
            (afterBackfillCounters['probeLocalCalls'] as num?)?.toInt() ?? 0,
            greaterThanOrEqualTo(1),
          );
        }
        expect(
          (afterBackfillCounters['resolveAssetFullCalls'] as num?)?.toInt(),
          0,
          reason: 'Cold restart backfill MUST NOT call full resolveAsset',
        );
        expect(
          (afterBackfillCounters['compositionExportCalls'] as num?)?.toInt(),
          0,
          reason: 'Cold restart backfill MUST NOT trigger AVAssetExportSession',
        );
      }

      // Verify interrupted entry stayed unprobed (durationMs == 0) while both
      // its media row and flashcard are 100% preserved in SQLite.
      final preservedMedia = (await root2.bundle.mediaLibrary.getMediaItem(
        StudyLibraryId.en,
        interruptedMediaId,
      ))
          .valueOrNull;
      expect(preservedMedia, isNotNull);
      expect(preservedMedia!.durationMs, 0);
      final preservedCards = (await root2.bundle.learningRecords.listFlashcards(
        StudyLibraryId.en,
      ))
          .valueOrNull!;
      expect(
        preservedCards.any((c) => c.frontText == 'resilient'),
        isTrue,
        reason: 'Crash-loop recovery must never delete learning records',
      );

      // Verify Smart Delete of the quarantined bad entry succeeds while keeping
      // learning records AND the original source media untouched.
      final deleteBad = await root2.bundle.smartDelete.deleteMedia(
        StudyLibraryId.en,
        interruptedMediaId,
        SmartDeleteMode.keepLearningRecords,
      );
      expect(deleteBad.isOk, isTrue, reason: '${deleteBad.errorOrNull}');
      await root2.container
          .read(libraryBackfillQuarantineStoreProvider)
          ?.remove('en', interruptedMediaId);
      if (photoKitAuthorized) {
        final origPhotoStillExists = await bookmarks.exists(interruptedUri);
        expect(
          origPhotoStillExists.valueOrNull,
          isTrue,
          reason: 'Smart Delete must NEVER delete the original PHAsset in Photos',
        );
      } else {
        expect(
          File(interruptedUri).existsSync(),
          isTrue,
          reason: 'Smart Delete must NEVER delete the original local file on disk',
        );
      }
      final postDeleteCards = (await root2.bundle.learningRecords.listFlashcards(
        StudyLibraryId.en,
      ))
          .valueOrNull!;
      expect(
        postDeleteCards.any((c) => c.frontText == 'resilient'),
        isTrue,
        reason: 'Smart Delete keepLearningRecords must preserve flashcards',
      );

      // Verify 4K video persisted real duration & cover blob hash.
      final probed4k = (await root2.bundle.mediaLibrary.getMediaItem(
        StudyLibraryId.en,
        large4kItem.id,
      ))
          .valueOrNull!;
      expect(probed4k.durationMs, greaterThan(0));
      expect(probed4k.coverBlobHash, isNotNull);

      final memAfterBackfill = await samplePhysMb('after_cold_restart_backfill');

      // Open the 4K video in real MediaKitEngineAdapter and confirm playback.
      await _tapFinder(
        tester,
        find.byKey(ValueKey<String>('library_card_${large4kItem.id}')),
        label: 'library_card_4k',
      );
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('detail_play_cta')),
        label: 'detail_play_cta_4k',
      );
      await _waitForFinder(tester, find.byType(IntensivePlayerView));
      await _waitForCondition(
        tester,
        () {
          final playingUri = transport2!.currentState.source?.uri ?? '';
          return playingUri.isNotEmpty &&
              !MediaSourceHandle.isManagedLocalReference(playingUri) &&
              transport2.currentState.duration > Duration.zero;
        },
        timeout: const Duration(seconds: 25),
        reason: 'Real libmpv must open synthetic 4K video cleanly',
      );
      await transport2.play();
      await _waitForCondition(
        tester,
        () => transport2!.currentState.position.inMilliseconds >= 500,
        timeout: const Duration(seconds: 20),
        reason: 'Real libmpv must advance playback on synthetic 4K video',
      );
      final memAfterPlay = await samplePhysMb('after_4k_playback');
      final finalCounters = await readNativeCounters();

      // ignore: avoid_print
      print(
        '[E2E_334] SUMMARY photoKitAuthorized=$photoKitAuthorized '
        'photoKitGateReason=$photoKitGateReason '
        'shortImportMs=${shortImportSw.elapsedMilliseconds} '
        '4kDurationMs=${probed4k.durationMs} '
        '4kPlayPosMs=${transport2.currentState.position.inMilliseconds} '
        'editedAssetVerified=$editedAssetVerified '
        'memBaselineMb=${memBaseline.toStringAsFixed(1)} '
        'memBackfillMb=${memAfterBackfill.toStringAsFixed(1)} '
        'memPlayMb=${memAfterPlay.toStringAsFixed(1)} '
        'finalCounters=$finalCounters',
      );
    },
  );
}
