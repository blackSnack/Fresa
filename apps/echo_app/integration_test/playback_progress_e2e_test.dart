import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:adapter_media/adapter_media.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/device_identity_source.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/library_backfill_quarantine_store.dart';
import 'package:echo_app/src/platform_bookmarks.dart';
import 'package:echo_app/src/platform_file_pickers.dart';
import 'package:echo_app/src/providers.dart';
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
  String Function()? debugDetails,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await _pumpFrame(tester);
    if (predicate()) return;
  }
  final extra = debugDetails?.call();
  throw TestFailure(
    extra == null || extra.isEmpty
        ? 'Timed out waiting for condition: $reason'
        : 'Timed out waiting for condition: $reason ($extra)',
  );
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
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpReal(tester, rounds: 4, delay: const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'Issue #353 real libmpv + MediaKitVideoSurfaceWidget fullscreen SMB background/foreground sync (playing resume, subtitle advance, bottom bar icon, and user-paused stay-paused)',
    timeout: const Timeout(Duration(minutes: 3)),
    (tester) async {
      // ignore: avoid_print
      print('[E2E_353] stage=start');
      final videoBytes = await _loadSyntheticVideoBytes();
      expect(videoBytes.length, greaterThan(1024));
      // ignore: avoid_print
      print('[E2E_353] stage=video_loaded bytes=${videoBytes.length}');

      final tempDir =
          Directory.systemTemp.createTempSync('echo_353_real_e2e_');
      final sep = Platform.pathSeparator;
      final storageRoot = Directory('${tempDir.path}${sep}storage')
        ..createSync(recursive: true);

      EchoCompositionRoot? root;
      MediaKitEngineAdapter? transport;
      addTearDown(() async {
        await root?.dispose();
        await transport?.dispose();
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });

      final seedBundle = SqliteStorageBundle.open(rootDir: storageRoot);
      await seedBundle.globalStorage.setActiveLibraryId(StudyLibraryId.en);
      await seedBundle.globalStorage.setSetting(
        SettingsRepository.onboardingCompletedKey,
        jsonEncode(true),
      );
      await seedBundle.globalStorage.setSetting(
        SettingsRepository.coverAutoScrapeKey,
        jsonEncode(false),
      );
      final connRes = await seedBundle.remoteConnections.saveConnection(
        id: 'smb_conn_353_e2e',
        protocol: VfsProtocol.smb,
        name: 'Sim SMB 353',
        endpointUrl: 'smb://127.0.0.1/share',
      );
      expect(connRes.isOk, isTrue, reason: '${connRes.errorOrNull}');
      final smbRes = await seedBundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        const NewMediaItemRequest(
          mediaType: 'video',
          title: 'Issue353 SMB Fullscreen',
          sourceScheme: MediaSourceScheme.smb,
          sourceUri: 'smb://127.0.0.1/share/issue353.mkv',
          sourceConnId: 'smb_conn_353_e2e',
          durationMs: 0,
        ),
      );
      expect(smbRes.isOk, isTrue, reason: '${smbRes.errorOrNull}');
      final smbMediaId = smbRes.valueOrNull!.id;
      await seedBundle.closeAll();

      final hostOs = detectHostOperatingSystem();
      final hostFormFactor =
          await resolveHostDeviceFormFactor(osOverride: hostOs);
      transport = MediaKitEngineAdapter();
      final smbTransport = _LoopbackOnlySmbTransport(videoBytes);
      final vfs = _BytesSmbVfsAdapter(videoBytes);
      root = await bootstrapEchoCompositionRoot(
        dictionaryAdaptersByLanguage: <StudyLibraryId, DictionaryPort>{
          StudyLibraryId.en: _MinimalEnDict(),
        },
        storageRoot: storageRoot,
        playbackTransport: transport,
        smbTransport: smbTransport,
        hostOs: hostOs,
        hostFormFactor: hostFormFactor,
        animateDictationBreathing: false,
      );
      root.container.read(playerBackgroundPlaybackProvider.notifier).state = true;

      const srt353 = '''
1
00:00:00,000 --> 00:00:03,000
CueZero Opening Subtitle

2
00:00:03,001 --> 00:00:07,000
CueOne Midstream Subtitle

3
00:00:07,001 --> 00:01:00,000
CueTwo Resumed Foreground Subtitle
''';
      final subRes = await root.container
          .read(echoSubtitleRepositoryProvider)
          .bindLocalSubtitle(
            mediaId: smbMediaId,
            slot: SubtitleSlot.primaryTarget,
            languageCode: 'en',
            bytes: Uint8List.fromList(srt353.codeUnits),
            fileName: 'issue353.srt',
          );
      expect(subRes.isOk, isTrue, reason: '${subRes.errorOrNull}');

      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: UncontrolledProviderScope(
            container: root.container,
            child: ProviderScope(
              overrides: <Override>[
                smbEnableWindowsUncProvider.overrideWithValue(false),
                vfsAdapterFactoryProvider.overrideWithValue((_, __) => vfs),
              ],
              child: const EchoApp(),
            ),
          ),
        ),
      );

      await _tapFinder(
        tester,
        find.byKey(ValueKey<String>('library_card_$smbMediaId')),
        label: 'library_card_353',
      );
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('detail_play_cta')),
        label: 'detail_play_cta_353',
      );
      await _waitForFinder(tester, find.byType(IntensivePlayerView));
      await _waitForCondition(
        tester,
        () =>
            (transport!.currentState.source?.uri
                    .startsWith('http://127.0.0.1:') ??
                false) &&
            transport.currentState.duration > Duration.zero,
        timeout: const Duration(seconds: 30),
        reason: 'Real libmpv must open SMB loopback video for #353',
      );
      final beforeUri = transport.currentState.source!.uri;
      await transport.seek(const Duration(milliseconds: 3500));
      await transport.play();
      await _waitForCondition(
        tester,
        () =>
            transport!.currentState.isPlaying &&
            transport.currentState.position.inMilliseconds >= 4000,
        timeout: const Duration(seconds: 20),
        reason: 'Real libmpv must play past 4000ms before fullscreen',
      );

      // Enter real fullscreen route via MediaKitVideoRenderSurface.
      expect((await transport.renderSurface.toggleFullscreen()).isOk, isTrue);
      await _waitForFinder(tester, find.byType(FullscreenPlayerOverlay));
      await _pumpReal(tester, rounds: 6, delay: const Duration(milliseconds: 50));

      Future<void> ensureFsControlsVisible() async {
        final bottomBar =
            find.byKey(const ValueKey<String>('fullscreen_bottom_controls'));
        if (bottomBar.evaluate().isEmpty) return;
        final gate = find
            .ancestor(of: bottomBar, matching: find.byType(IgnorePointer))
            .first;
        if (tester.widget<IgnorePointer>(gate).ignoring) {
          final size = tester.view.physicalSize / tester.view.devicePixelRatio;
          await tester.tapAt(Offset(size.width * 0.5, size.height * 0.25));
          await _pumpReal(
            tester,
            rounds: 6,
            delay: const Duration(milliseconds: 60),
          );
        }
      }

      EchoV6IconKind readFsPlayIcon() {
        final btn = find.descendant(
          of: find.byType(FullscreenPlayerOverlay),
          matching: find.byKey(const ValueKey<String>('player_scrubber_play_btn')),
        );
        expect(btn, findsOneWidget);
        return tester
            .widget<EchoV6Icon>(
              find.descendant(of: btn, matching: find.byType(EchoV6Icon)),
            )
            .kind;
      }

      await ensureFsControlsVisible();
      expect(readFsPlayIcon(), EchoV6IconKind.pause);
      final beforeBgPosMs = transport.currentState.position.inMilliseconds;
      await _maybeCaptureScreenshot(
        tester,
        boundaryKey,
        '05_issue353_fullscreen_before_bg.png',
      );
      // ignore: avoid_print
      print(
        '[E2E_353] stage=before_bg uri=$beforeUri posMs=$beforeBgPosMs '
        'playing=${transport.currentState.isPlaying} icon=${readFsPlayIcon()}',
      );

      // Trigger real background -> foreground lifecycle transition (rebinds SMB loopback port!).
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _pumpReal(tester, rounds: 6, delay: const Duration(milliseconds: 60));

      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _pumpReal(tester, rounds: 10, delay: const Duration(milliseconds: 80));

      // Wait for real libmpv to open rebound port AND advance past 7.5s into CueTwo!
      await _waitForCondition(
        tester,
        () {
          final s = transport!.currentState;
          return (s.source?.uri.startsWith('http://127.0.0.1:') ?? false) &&
              s.source?.uri != beforeUri &&
              s.isPlaying &&
              s.position.inMilliseconds >= 7500;
        },
        timeout: const Duration(seconds: 35),
        reason:
            'After foreground resume, real libmpv must rebind SMB port, auto-play, and advance past 7500ms',
        debugDetails: () {
          final s = transport!.currentState;
          return 'uri=${s.source?.uri} playing=${s.isPlaying} '
              'posMs=${s.position.inMilliseconds} err=${s.errorMessage}';
        },
      );
      await _pumpReal(tester, rounds: 6, delay: const Duration(milliseconds: 60));
      await ensureFsControlsVisible();

      final afterResumeUri = transport.currentState.source!.uri;
      final afterResumePosMs = transport.currentState.position.inMilliseconds;
      final afterResumeIcon = readFsPlayIcon();
      final hasCueTwo = find.textContaining('CueTwo').evaluate().isNotEmpty;
      // ignore: avoid_print
      print(
        '[E2E_353] stage=after_bg_resume uri=$afterResumeUri posMs=$afterResumePosMs '
        'playing=${transport.currentState.isPlaying} icon=$afterResumeIcon '
        'hasCueTwo=$hasCueTwo',
      );
      expect(afterResumeIcon, EchoV6IconKind.pause);
      expect(
        hasCueTwo,
        isTrue,
        reason: 'Fullscreen subtitle must advance to CueTwo in lockstep with real libmpv position',
      );
      await _maybeCaptureScreenshot(
        tester,
        boundaryKey,
        '06_issue353_fullscreen_after_bg_resume.png',
      );

      // Pause from fullscreen bottom bar -> verify real libmpv pauses -> bg/fg MUST stay paused!
      await ensureFsControlsVisible();
      await _tapFinder(
        tester,
        find.descendant(
          of: find.byType(FullscreenPlayerOverlay),
          matching: find.byKey(const ValueKey<String>('player_scrubber_play_btn')),
        ),
        label: 'fullscreen_pause_btn_353',
      );
      await _waitForCondition(
        tester,
        () => !transport!.currentState.isPlaying,
        timeout: const Duration(seconds: 10),
        reason: 'Tapping fullscreen bottom bar must pause real libmpv',
      );
      expect(readFsPlayIcon(), EchoV6IconKind.play);

      final pausedUriBeforeBg2 = transport.currentState.source!.uri;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _pumpReal(tester, rounds: 5, delay: const Duration(milliseconds: 60));
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _waitForCondition(
        tester,
        () {
          final s = transport!.currentState;
          return (s.source?.uri.startsWith('http://127.0.0.1:') ?? false) &&
              s.source?.uri != pausedUriBeforeBg2 &&
              s.duration > Duration.zero;
        },
        timeout: const Duration(seconds: 30),
        reason: 'Paused SMB foreground resume must rebind port without error',
      );
      await _pumpReal(tester, rounds: 8, delay: const Duration(milliseconds: 80));
      await ensureFsControlsVisible();
      expect(
        transport.currentState.isPlaying,
        isFalse,
        reason: 'User-paused fullscreen playback must stay paused across background/foreground',
      );
      expect(readFsPlayIcon(), EchoV6IconKind.play);
      await _maybeCaptureScreenshot(
        tester,
        boundaryKey,
        '07_issue353_fullscreen_paused_after_bg.png',
      );

      // Exit fullscreen cleanly.
      expect((await transport.renderSurface.exitFullscreen()).isOk, isTrue);
      await _pumpReal(tester, rounds: 6, delay: const Duration(milliseconds: 60));
      expect(find.byType(FullscreenPlayerOverlay), findsNothing);
      expect(transport.renderSurface.isFullscreen, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpReal(tester, rounds: 4, delay: const Duration(milliseconds: 50));
      // ignore: avoid_print
      print(
        '[E2E_353] SUMMARY realLibmpvFullscreenSync=PASS '
        'beforePosMs=$beforeBgPosMs afterResumePosMs=$afterResumePosMs '
        'hasCueTwo=$hasCueTwo pausedStayPaused=true',
      );
    },
  );

  testWidgets(
    'Issue #334: iOS PhotoKit phasset:// multi-size/edited probe, tmp-cleanup & stage-guarded registry race controls, cancellation, in-process root-reopen quarantine recovery, Smart Delete preservation, and 4K playback',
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
      MediaKitEngineAdapter? transport1;
      EchoCompositionRoot? root2;
      MediaKitEngineAdapter? transport2;
      addTearDown(() async {
        await root2?.dispose();
        await transport2?.dispose();
        await root1?.dispose();
        await transport1?.dispose();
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

      // 0. Preserve deterministic native concurrency & race guards on iOS Simulator:
      //    (a) Async cleanupOrphanedTempExports deletes prior-process session
      //        dirs & legacy flat tmp/echo_ph_* files while leaving concurrent
      //        live current-session exports 100% untouched.
      //    (b) PhotoRequestRegistry 100-round race suite leaves 0/0/0.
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
        expect(regRes?['stage2ExportCancelCount'], regRes?['iterations']);
        expect(regRes?['stage1StaleOverwriteCount'], 0);
        expect(regRes?['stage2CancelBeforeLateStage1Count'], regRes?['iterations']);
        expect(regRes?['stage1PostCancelFireCount'], 0);
        expect(regRes?['active'], 0);
        expect(regRes?['cancellers'], 0);
        expect(regRes?['cancelled'], 0);
        expect(regRes?['stages'], 0);
      }

      // 1. Discover our 4 substantial legal synthesized MP4 videos inserted
      //    into the isolated Simulator PHPhotoLibrary via `simctl addmedia`
      //    and authorized via real PHPhotoLibrary.requestAuthorization(.readWrite)
      //    + official XCUITest system consent dialog (never user Photos, never
      //    editing TCC.db).
      final photoAssetsByLabel = <String, Map<String, Object?>>{};
      var editedAssetVerified = false;
      String? editedAssetError;
      var fallbackLocal4kPath = '';

      if (Platform.isIOS) {
        final listRes = await iosPhotoPickerChannel
            .invokeMapMethod<String, Object?>(
          'listSimulatorPhotoVideoAssets',
        );
        // ignore: avoid_print
        print(
          '[E2E_334] PHOTOKIT_LIST status=${listRes?['status']} '
          'authStatusRaw=${listRes?['authStatusRaw']} '
          'assetCount=${(listRes?['assets'] as List<Object?>?)?.length ?? 0}',
        );
        if (listRes?['status'] != 'ok') {
          // ignore: avoid_print
          print(
            '[E2E_334] PHOTOKIT_LIVE_GATE status=ENV_BLOCKED '
            'reason=photokit_not_authorized(status=${listRes?['status']},'
            'authStatusRaw=${listRes?['authStatusRaw']})',
          );
          fail(
            'Simulator PHPhotoLibrary not authorized after XCUITest consent '
            'flow: $listRes',
          );
        }

        final appTmpDir = (listRes?['tmpDir'] as String?) ?? '';
        final editSourceFile =
            File('$appTmpDir${sep}echo334_edit_source.mp4');
        expect(
          editSourceFile.existsSync(),
          isTrue,
          reason: 'Expected seeded edit source MP4 at ${editSourceFile.path}',
        );

        // Preserve real AVMutableComposition export under concurrent orphan sweeps.
        final compRes = await iosPhotoPickerChannel
            .invokeMapMethod<String, Object?>(
          'verifyEditedCompositionExportLifecycle',
          <String, Object?>{'path': editSourceFile.path},
        );
        // ignore: avoid_print
        print('[E2E_334] EDITED_COMPOSITION_EXPORT $compRes');
        expect(compRes?['status'], 'ok', reason: 'Composition export failed: $compRes');
        expect(compRes?['inCurrentSessionDir'], isTrue);
        expect(compRes?['existsAfterSweep'], isTrue);
        expect((compRes?['exportedBytes'] as num?)?.toInt() ?? 0, greaterThan(10000));
        expect(compRes?['staleStage1Fired'], isFalse);
        expect(compRes?['leakedTempFiles'], 0);
        expect(compRes?['registryActive'], 0);
        expect(compRes?['registryCancellers'], 0);
        expect(compRes?['registryCancelled'], 0);
        expect(compRes?['registryStages'], 0);

        final rawAssets = (listRes!['assets'] as List<Object?>?) ?? const <Object?>[];
        for (final entry in rawAssets) {
          final m = (entry as Map<Object?, Object?>).map(
            (k, v) => MapEntry(k.toString(), v),
          );
          final w = (m['pixelWidth'] as num?)?.toInt() ?? 0;
          final h = (m['pixelHeight'] as num?)?.toInt() ?? 0;
          final durMs = (m['durationMs'] as num?)?.toInt() ?? 0;
          final bytes = (m['fileSizeBytes'] as num?)?.toInt() ?? 0;
          String? label;
          if (w == 640 && h == 360) {
            label = 'short_360p_6s';
          } else if (w == 1280 && h == 720) {
            label = 'edited_720p_15s';
          } else if (w == 1920 && h == 1080 && durMs >= 150000) {
            label = 'long_1080p_180s';
          } else if (w == 3840 && h == 2160) {
            label = 'large_4k_45s';
          }
          // ignore: avoid_print
          print(
            '[E2E_334] PHOTOKIT_ASSET matchedLabel=${label ?? 'other'} '
            'res=${w}x$h durMs=$durMs bytes=$bytes '
            '(${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB) '
            'orig=${m['originalFilename']} uri=${m['uri']}',
          );
          if (label != null) {
            photoAssetsByLabel[label] = m;
          }
        }

        for (final reqLabel in const <String>[
          'short_360p_6s',
          'edited_720p_15s',
          'long_1080p_180s',
          'large_4k_45s',
        ]) {
          expect(
            photoAssetsByLabel.containsKey(reqLabel),
            isTrue,
            reason:
                'Missing expected seeded PHAsset "$reqLabel" in Simulator Photos; '
                'found=${photoAssetsByLabel.keys.toList()}',
          );
        }

        // Verify real substantial byte sizes & durations (no 202KB toy files!).
        final longMeta = photoAssetsByLabel['long_1080p_180s']!;
        final large4kMeta = photoAssetsByLabel['large_4k_45s']!;
        expect(
          (longMeta['durationMs'] as num).toInt(),
          greaterThanOrEqualTo(175000),
          reason: 'Long Photos video must be >=175s (3 min)',
        );
        expect(
          (longMeta['fileSizeBytes'] as num).toInt(),
          greaterThanOrEqualTo(18 * 1024 * 1024),
          reason: 'Long Photos video must be >=18 MB',
        );
        expect(
          (large4kMeta['durationMs'] as num).toInt(),
          greaterThanOrEqualTo(40000),
          reason: 'Large 4K Photos video must be >=40s',
        );
        expect(
          (large4kMeta['fileSizeBytes'] as num).toInt(),
          greaterThanOrEqualTo(30 * 1024 * 1024),
          reason: 'Large 4K Photos video must be >=30 MB',
        );

        // Apply a real PHContentEditingOutput edit onto `edited_720p_15s`.
        final editedPhUri = photoAssetsByLabel['edited_720p_15s']!['uri']! as String;
        final editRes = await iosPhotoPickerChannel
            .invokeMapMethod<String, Object?>(
          'applySimulatorPhotoEdit',
          <String, Object?>{
            'ref': editedPhUri,
            'editedPath': editSourceFile.path,
          },
        );
        editedAssetVerified = editRes?['edited'] == true;
        editedAssetError = editRes?['editError'] as String?;
        // ignore: avoid_print
        print(
          '[E2E_334] PHOTOKIT_EDITED status=${editedAssetVerified ? 'PASS' : 'NOT_RUN'} '
          'uri=$editedPhUri durationMs=${editRes?['durationMs']} '
          'editError=${editedAssetError ?? 'none'}',
        );

        // Reset native counters before probing ALL 4 real `phasset://` assets.
        await readNativeCounters(reset: true);

        for (final label in const <String>[
          'short_360p_6s',
          'edited_720p_15s',
          'long_1080p_180s',
          'large_4k_45s',
        ]) {
          final assetInfo = photoAssetsByLabel[label]!;
          final phUri = assetInfo['uri']! as String;
          final probeSw = Stopwatch()..start();
          final probeOutcome = await bookmarks.probeNativeMediaMetadata(
            phUri,
            maxWidth: 720,
            captureFrame: true,
          );
          probeSw.stop();
          final physAfter = await samplePhysMb('after_phasset_probe_$label');
          expect(
            probeOutcome.supported,
            isTrue,
            reason: 'Native PhotoKit probe must support $phUri',
          );
          expect(
            probeOutcome.error,
            isNull,
            reason: 'Native PhotoKit probe failed for $phUri: ${probeOutcome.error}',
          );
          final meta = probeOutcome.metadata!;
          expect(meta.durationMs, greaterThan(0));
          expect(meta.firstFrameJpeg, isNotNull);
          expect(meta.firstFrameJpeg!.length, greaterThan(100));
          expect(meta.firstFrameJpeg![0], 0xFF);
          expect(meta.firstFrameJpeg![1], 0xD8);
          // ignore: avoid_print
          print(
            '[E2E_334] PHOTOKIT_PROBE label=$label '
            'res=${assetInfo['pixelWidth']}x${assetInfo['pixelHeight']} '
            'bytes=${assetInfo['fileSizeBytes']} '
            'probeMs=${probeSw.elapsedMilliseconds} '
            'durationMs=${meta.durationMs} '
            'thumbBytes=${meta.firstFrameJpeg!.length} '
            'physMb=${physAfter.toStringAsFixed(1)}',
          );
        }

        // Cooperative cancellation on real 4K `phasset://` leaves registry 0/0/0.
        final large4kUriForCancel =
            photoAssetsByLabel['large_4k_45s']!['uri']! as String;
        final cancelledToken = CancelToken()..cancel('e2e_cancel_check');
        final cancelOutcome = await bookmarks.probeNativeMediaMetadata(
          large4kUriForCancel,
          cancelToken: cancelledToken,
        );
        expect(cancelOutcome.supported, isTrue);
        expect(cancelOutcome.error?.code, EchoErrorCode.cancelled);

        final afterDirectProbeCounters = await readNativeCounters();
        // ignore: avoid_print
        print('[E2E_334] COUNTERS_AFTER_PHOTOKIT_PROBES $afterDirectProbeCounters');
        expect(
          (afterDirectProbeCounters['probePhotoCalls'] as num?)?.toInt() ?? 0,
          greaterThanOrEqualTo(4),
          reason: 'Must have executed >=4 real PHAsset PhotoKit probes',
        );
        expect(
          (afterDirectProbeCounters['resolveAssetFullCalls'] as num?)?.toInt(),
          0,
          reason: 'PhotoKit metadata/cover probes MUST NOT call full resolveAsset',
        );
        expect(
          (afterDirectProbeCounters['compositionExportCalls'] as num?)?.toInt(),
          0,
          reason: 'PhotoKit metadata/cover probes MUST NOT trigger AVAssetExportSession',
        );
        final regCounts =
            afterDirectProbeCounters['registry'] as Map<Object?, Object?>?;
        expect(regCounts?['active'], 0);
        expect(regCounts?['cancellers'], 0);
        expect(regCounts?['cancelled'], 0);
        expect(regCounts?['stages'], 0);

        // If PHContentEditingOutput succeeded, also verify playback-time
        // acquireAccess + deterministic release on the edited PHAsset.
        if (editedAssetVerified) {
          final editedAccess = await bookmarks.acquireAccess(editedPhUri);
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
        fallbackLocal4kPath = fallbackFile.path;
      }

      // 2. Session 1: verify instant (<500ms) REAL `phasset://` short-video
      //    import return, seed an unclosed in-flight backfill sentinel on the
      //    REAL 3-minute (~30MB) `long_1080p_180s` `phasset://` (simulating
      //    abrupt crash mid-probe) + real flashcard, plus REAL 4K 45s (~55MB)
      //    & edited `phasset://` entries for Session 2 root-reopen.
      transport1 = MediaKitEngineAdapter();
      // Under LiveTestWidgetsFlutterBinding (onlyPumps), VideoController defers
      // native texture creation to addPostFrameCallback; pump frames so
      // transport1 initializes cleanly before root1.dispose() instead of timing
      // out in waitForVideoControllerInitializationIfAttached and racing root2.
      await _waitForCondition(
        tester,
        () => transport1!.videoController.id.value != null,
        timeout: const Duration(seconds: 15),
        reason: 'Session 1 MediaKitEngineAdapter VideoController must initialize before dispose',
        debugDetails: () => 'vcId=${transport1?.videoController.id.value}',
      );
      root1 = await bootstrapEchoCompositionRoot(
        storageRoot: storageDir,
        playbackTransport: transport1,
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

      final shortUri = Platform.isIOS
          ? photoAssetsByLabel['short_360p_6s']!['uri']! as String
          : 'phasset://E2E-SHORT%2FL0%2F001/ShortClip.mov';
      final editedUri = Platform.isIOS
          ? photoAssetsByLabel['edited_720p_15s']!['uri']! as String
          : fallbackLocal4kPath;
      final longUri = Platform.isIOS
          ? photoAssetsByLabel['long_1080p_180s']!['uri']! as String
          : fallbackLocal4kPath;
      final large4kUri = Platform.isIOS
          ? photoAssetsByLabel['large_4k_45s']!['uri']! as String
          : fallbackLocal4kPath;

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
          title: 'Interrupted Long 3m Photo',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: longUri,
          durationMs: 0,
        ),
      ))
          .valueOrNull!;
      final interruptedMediaId = interruptedItem.id;

      // Persist a real flashcard tied to the interrupted 3-minute Photos entry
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

      // Simulate abrupt process death mid-probe: markInFlight persisted,
      // clearInFlight never called before root1 exits.
      final quarantine1 = FileLibraryBackfillQuarantineStore(
        storageRoot: storageDir,
      );
      final marked = await quarantine1.markInFlight('en', interruptedMediaId);
      expect(marked, isTrue);

      final editedItem = (await root1.bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Synthetic Edited Photo',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: editedUri,
          durationMs: 0,
        ),
      ))
          .valueOrNull!;

      final large4kItem = (await root1.bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Synthetic 4K 45s Photo',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: large4kUri,
          durationMs: 0,
        ),
      ))
          .valueOrNull!;

      await root1.dispose();
      root1 = null;
      await transport1.dispose();
      transport1 = null;

      // 3. Session 2 (IN-PROCESS COMPOSITION-ROOT / SQLITE / QUARANTINE REOPEN;
      //    note: disposes root1 & re-opens fresh EchoCompositionRoot + SQLite +
      //    FileLibraryBackfillQuarantineStore against storageDir inside the same
      //    test process — does NOT substitute for OS-level SIGKILL/Jetsam crash
      //    + physical device process relaunch): app boots cleanly, quarantines
      //    the interrupted 3-minute `phasset://` entry without deleting DB/media/
      //    learning records, completes native PhotoKit backfill on short +
      //    edited + large 4K `phasset://` entries with ZERO resolveAsset /
      //    AVAssetExportSession, allows Smart Delete of the bad entry while
      //    preserving records & original PHAsset in Photos, and plays the real
      //    4K 45s (~55MB) `phasset://` video!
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
      await _waitForCondition(
        tester,
        () => transport2!.videoController.id.value != null,
        timeout: const Duration(seconds: 15),
        reason: 'Session 2 MediaKitEngineAdapter VideoController must initialize after pumpWidget',
        debugDetails: () => 'vcId=${transport2?.videoController.id.value}',
      );
      // ignore: avoid_print
      print('[E2E_334] SESSION2_TRANSPORT vcId=${transport2.videoController.id.value}');
      await _waitForFinder(tester, find.text('Synthetic 4K 45s Photo'));

      await _waitForCondition(
        tester,
        () {
          final st = root2!.container.read(libraryBackfillStateProvider);
          return st.phaseFor(interruptedMediaId) ==
                  LibraryBackfillPhase.failed &&
              st.phaseFor(shortMediaId) == LibraryBackfillPhase.completed &&
              st.phaseFor(editedItem.id) == LibraryBackfillPhase.completed &&
              st.phaseFor(large4kItem.id) == LibraryBackfillPhase.completed;
        },
        timeout: const Duration(seconds: 35),
        reason:
            'Cold restart must quarantine interrupted 3m phasset:// entry and '
            'complete native PhotoKit backfill on short + edited + 4K phasset://',
      );

      if (Platform.isIOS) {
        final afterBackfillCounters = await readNativeCounters();
        // ignore: avoid_print
        print('[E2E_334] COUNTERS_AFTER_ROOT_REOPEN_BACKFILL $afterBackfillCounters');
        expect(
          (afterBackfillCounters['probePhotoCalls'] as num?)?.toInt() ?? 0,
          greaterThanOrEqualTo(3),
          reason: 'Root-reopen backfill must run >=3 real PHAsset PhotoKit probes',
        );
        expect(
          (afterBackfillCounters['resolveAssetFullCalls'] as num?)?.toInt(),
          0,
          reason: 'Root-reopen backfill MUST NOT call full resolveAsset',
        );
        expect(
          (afterBackfillCounters['compositionExportCalls'] as num?)?.toInt(),
          0,
          reason: 'Root-reopen backfill MUST NOT trigger AVAssetExportSession',
        );
        final regAfterBackfill =
            afterBackfillCounters['registry'] as Map<Object?, Object?>?;
        expect(regAfterBackfill?['active'], 0);
        expect(regAfterBackfill?['cancellers'], 0);
        expect(regAfterBackfill?['cancelled'], 0);
        expect(regAfterBackfill?['stages'], 0);
      }

      // Verify interrupted 3-minute entry stayed unprobed (durationMs == 0)
      // while both its DB row and flashcard are 100% preserved in SQLite.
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

      // Verify Smart Delete of the quarantined bad `phasset://` entry succeeds
      // while keeping learning records AND the original 3-minute PHAsset intact.
      final deleteBad = await root2.bundle.smartDelete.deleteMedia(
        StudyLibraryId.en,
        interruptedMediaId,
        SmartDeleteMode.keepLearningRecords,
      );
      expect(deleteBad.isOk, isTrue, reason: '${deleteBad.errorOrNull}');
      await root2.container
          .read(libraryBackfillQuarantineStoreProvider)
          ?.remove('en', interruptedMediaId);
      if (Platform.isIOS) {
        final origPhotoStillExists = await bookmarks.exists(longUri);
        expect(
          origPhotoStillExists.valueOrNull,
          isTrue,
          reason: 'Smart Delete must NEVER delete the original PHAsset in Photos',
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

      // Verify real 4K 45s `phasset://` video persisted real duration & cover hash.
      final probed4k = (await root2.bundle.mediaLibrary.getMediaItem(
        StudyLibraryId.en,
        large4kItem.id,
      ))
          .valueOrNull!;
      expect(probed4k.durationMs, greaterThanOrEqualTo(40000));
      expect(probed4k.coverBlobHash, isNotNull);

      final memAfterBackfill = await samplePhysMb('after_root_reopen_backfill');

      // Open the REAL 4K 45s (~55MB) `phasset://` video in real
      // MediaKitEngineAdapter and confirm PhotoKit resolution + playback.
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
              transport2.currentState.duration.inMilliseconds >= 40000;
        },
        timeout: const Duration(seconds: 30),
        reason: 'Real libmpv must resolve and open 45s 4K phasset:// video',
        debugDetails: () {
          final s = transport2!.currentState;
          return 'vcId=${transport2.videoController.id.value} '
              'uri=${s.source?.uri} durMs=${s.duration.inMilliseconds} '
              'posMs=${s.position.inMilliseconds} err=${s.errorMessage}';
        },
      );
      await transport2.play();
      await _waitForCondition(
        tester,
        () => transport2!.currentState.position.inMilliseconds >= 500,
        timeout: const Duration(seconds: 25),
        reason: 'Real libmpv must advance playback on 45s 4K phasset:// video',
        debugDetails: () {
          final s = transport2!.currentState;
          return 'vcId=${transport2.videoController.id.value} '
              'uri=${s.source?.uri} durMs=${s.duration.inMilliseconds} '
              'posMs=${s.position.inMilliseconds} playing=${s.isPlaying} '
              'err=${s.errorMessage}';
        },
      );
      final memAfterPlay = await samplePhysMb('after_4k_phasset_playback');
      final finalCounters = await readNativeCounters();
      if (Platform.isIOS) {
        expect(
          (finalCounters['resolveAssetFullCalls'] as num?)?.toInt() ?? 0,
          greaterThanOrEqualTo(1),
          reason: 'Playing real 4K phasset:// must resolve through PhotoKit on demand',
        );
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpReal(tester, rounds: 4, delay: const Duration(milliseconds: 50));
      // ignore: avoid_print
      print(
        '[E2E_334] SUMMARY photoKitLive=PASS '
        'shortImportMs=${shortImportSw.elapsedMilliseconds} '
        'longBytes=${photoAssetsByLabel['long_1080p_180s']?['fileSizeBytes']} '
        'longDurMs=${photoAssetsByLabel['long_1080p_180s']?['durationMs']} '
        '4kBytes=${photoAssetsByLabel['large_4k_45s']?['fileSizeBytes']} '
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
