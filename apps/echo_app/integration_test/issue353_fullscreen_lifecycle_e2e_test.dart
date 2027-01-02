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
import 'package:echo_app/src/providers.dart';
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

/// Standalone real native `libmpv` (`Mpv.framework`) iOS Simulator E2E for
/// Issue #353 (fullscreen playback lifecycle sync on both iPhone and iPad
/// Simulators).
///
/// Exact verification scope & honesty boundaries:
/// - VERIFIED REAL: ARM64 iOS Simulator (iPhone & iPad), `Mpv.framework`
///   (`libmpv`), `MediaKitEngineAdapter`, `MediaKitVideoSurfaceWidget`,
///   `FullscreenPlayerOverlay`, `EchoApp`, `LocalVfsStreamProxy` HTTP loopback
///   port rollover, local on-disk MP4 playback, real load-watchdog timeout
///   negative control, and (when `ECHO_353_OS_SYNC_DIR` is set) REAL iOS
///   SpringBoard Home -> background -> `app.activate()` lifecycle transitions
///   delivered by UIKit (zero synthetic `handleAppLifecycleStateChanged`!).
/// - FAKE / LOOPBACK / NOT_RUN (NEVER claimed as real protocol or physical):
///   * `_LoopbackOnlySmbTransport` / `_BytesSmbVfsAdapter`: in-memory bytes
///     double (NOT a real SMB2/3 server).
///   * WebDAV Ep3 URL: plain loopback HTTP Range file server (NOT a real
///     WebDAV `PROPFIND`/auth server).
///   * Physical iPhone/iPad (hardware lock screen, Jetsam, CoreAudio): NOT_RUN.
/// - Zero PhotoKit dependency: keeps Issue #334's mandatory PhotoKit check
///   completely isolated and intact in Group B (`playback_progress`).
///
/// Dart defines:
///   `--dart-define=ECHO_353_VIDEO_URL=http://127.0.0.1:<port>/issue353_25s.mp4`
///   `--dart-define=ECHO_353_WEBDAV_URL=http://127.0.0.1:<port>/webdav/issue353_ep3.mp4`
///   `--dart-define=ECHO_353_DEVICE_FAMILY=iphone|ipad` (optional)
///   `--dart-define=ECHO_353_OS_SYNC_DIR=/tmp/echo353_os_sync_<family>` (enables real OS SpringBoard XCUITest handshake)
///   `--dart-define=ECHO_353_OS_RUN_NONCE=<nonce>` (required when ECHO_353_OS_SYNC_DIR is set)
const String _videoUrl = String.fromEnvironment('ECHO_353_VIDEO_URL');
const String _webdavUrl = String.fromEnvironment('ECHO_353_WEBDAV_URL');
const String _deviceFamilyTag =
    String.fromEnvironment('ECHO_353_DEVICE_FAMILY');
const String _osSyncDirPath = String.fromEnvironment('ECHO_353_OS_SYNC_DIR');
const String _osRunNonce = String.fromEnvironment('ECHO_353_OS_RUN_NONCE');
const int _osProtocolSchemaVersion = 2;
const int _osMaxRequestToHomeMs = 8000;

final class _RealOsLifecycleObserver with WidgetsBindingObserver {
  int pausedCount = 0;
  int resumedCount = 0;
  final List<String> transitions = <String>[];

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    transitions.add(state.name);
    if (state == AppLifecycleState.paused) {
      pausedCount++;
    } else if (state == AppLifecycleState.resumed) {
      resumedCount++;
    }
    // ignore: avoid_print
    print(
      '[E2E_353_OS_LIFECYCLE] state=${state.name} '
      'paused=$pausedCount resumed=$resumedCount',
    );
  }
}

const String _srtSmbEp1 = '''
1
00:00:00,000 --> 00:00:03,000
SmbAlpha Opening Line

2
00:00:03,001 --> 00:00:07,000
SmbBravo Midstream Line

3
00:00:07,001 --> 00:01:00,000
SmbCharlie Foreground Resumed Line
''';

const String _srtLocalEp2 = '''
1
00:00:00,000 --> 00:00:03,500
LocalDelta EpisodeTwo Opening

2
00:00:03,501 --> 00:01:00,000
LocalEcho EpisodeTwo Active
''';

const String _srtWebDavEp3 = '''
1
00:00:00,000 --> 00:00:03,500
WebDavFoxtrot EpisodeThree Opening

2
00:00:03,501 --> 00:01:00,000
WebDavGolf EpisodeThree Active
''';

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
        'Refused non-loopback SMB host: ${endpoint.host}',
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

Future<Uint8List> _fetchLoopbackBytes(String url) async {
  final uri = Uri.parse(url);
  Object? lastError;
  for (var attempt = 1; attempt <= 10; attempt++) {
    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.getUrl(uri);
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${res.statusCode} fetching $url');
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in res) {
        builder.add(chunk);
      }
      return builder.takeBytes();
    } catch (e) {
      lastError = e;
      // ignore: avoid_print
      print('[E2E_353] fetch_retry attempt=$attempt err=$e');
      if (attempt < 10) {
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    } finally {
      client.close(force: true);
    }
  }
  throw StateError('Failed to fetch $url after 10 attempts: $lastError');
}

Future<void> _pumpFrame(WidgetTester tester) async {
  WidgetsBinding.instance.ensureVisualUpdate();
  await tester.pump();
}

Future<void> _pumpReal(
  WidgetTester tester, {
  int rounds = 8,
  Duration delay = const Duration(milliseconds: 50),
}) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(delay);
    await _pumpFrame(tester);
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
  throw TestFailure('Timed out waiting for ${label ?? finder.toString()}');
}

Future<void> _tapFinder(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 25),
  String? label,
}) async {
  await _waitForFinder(tester, finder, timeout: timeout, label: label);
  await tester.ensureVisible(finder);
  await _pumpFrame(tester);
  final settleDeadline = DateTime.now().add(timeout);
  final hitTestable = finder.hitTestable();
  Offset? prevCenter;
  while (DateTime.now().isBefore(settleDeadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await _pumpFrame(tester);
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
    }
  }
  throw TestFailure(
    'Timed out waiting for hit-testable ${label ?? finder.toString()}',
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

bool _matchesLocalFileUri(String? uri, File file) {
  if (uri == null || uri.isEmpty) return false;
  if (uri == file.path) return true;
  try {
    return uri == file.resolveSymbolicLinksSync();
  } catch (_) {
    return false;
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  testWidgets(
    'Issue #353 standalone real libmpv fullscreen lifecycle sync (SMB loopback, Local, WebDAV, user pause, repeated cycles, exit/re-enter, in-fullscreen switch)',
    timeout: const Timeout(Duration(minutes: 4)),
    (tester) async {
      expect(
        _videoUrl.isNotEmpty && _webdavUrl.isNotEmpty,
        isTrue,
        reason:
            'Pass --dart-define=ECHO_353_VIDEO_URL=... and '
            '--dart-define=ECHO_353_WEBDAV_URL=...',
      );

      final sep = Platform.pathSeparator;
      final evidenceDir = Directory(
        '${Directory.systemTemp.path}${sep}echo353_evidence',
      );
      if (evidenceDir.existsSync()) {
        evidenceDir.deleteSync(recursive: true);
      }
      evidenceDir.createSync(recursive: true);

      final capturedShots = <String, int>{};

      Future<void> captureShot(
        GlobalKey boundaryKey,
        String fileName,
      ) async {
        await _pumpReal(
          tester,
          rounds: 5,
          delay: const Duration(milliseconds: 40),
        );
        final ctx = boundaryKey.currentContext;
        expect(ctx, isNotNull, reason: 'Boundary context missing for $fileName');
        final ro = ctx!.findRenderObject();
        expect(
          ro,
          isA<RenderRepaintBoundary>(),
          reason: 'Expected RenderRepaintBoundary for $fileName',
        );
        final image = await (ro! as RenderRepaintBoundary).toImage(
          pixelRatio: 1.0,
        );
        try {
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          expect(data, isNotNull, reason: 'PNG encoding returned null');
          final bytes = data!.buffer.asUint8List();
          expect(
            bytes.length,
            greaterThan(4096),
            reason: 'Captured screenshot $fileName unexpectedly tiny',
          );
          final out = File('${evidenceDir.path}$sep$fileName');
          out.writeAsBytesSync(bytes, flush: true);
          capturedShots[fileName] = bytes.length;
          // ignore: avoid_print
          print('[E2E_353_SHOT] file=$fileName bytes=${bytes.length}');
        } finally {
          image.dispose();
        }
      }

      final useRealOsLifecycle = _osSyncDirPath.isNotEmpty;
      final osObserver = _RealOsLifecycleObserver();
      WidgetsBinding.instance.addObserver(osObserver);
      addTearDown(() => WidgetsBinding.instance.removeObserver(osObserver));
      var osCycleSeq = 0;
      var osReadyEpochMs = 0;
      final osCycleTraces = <Map<String, Object?>>[];

      void checkOsUitestFailedMarker(String stageLabel) {
        if (!useRealOsLifecycle) return;
        final failedFile = File('$_osSyncDirPath${sep}uitest_failed.json');
        if (failedFile.existsSync()) {
          final raw = failedFile.readAsStringSync().trim();
          fail(
            'Real SpringBoard XCUITest sidecar failed during $stageLabel '
            '(${failedFile.path}): $raw',
          );
        }
      }

      // Wait for XCUITest atomic readiness marker BEFORE opening/playing media
      // so XCUITest cold-start never consumes the 25s media duration before Home.
      Future<void> waitForOsUitestReady() async {
        if (!useRealOsLifecycle) return;
        expect(
          _osRunNonce.isNotEmpty,
          isTrue,
          reason:
              'ECHO_353_OS_RUN_NONCE must be set when ECHO_353_OS_SYNC_DIR is enabled',
        );
        final readyFile = File('$_osSyncDirPath${sep}uitest_ready.json');
        final deadline = DateTime.now().add(const Duration(seconds: 90));
        while (!readyFile.existsSync() && DateTime.now().isBefore(deadline)) {
          checkOsUitestFailedMarker('waitForOsUitestReady');
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
        checkOsUitestFailedMarker('waitForOsUitestReady');
        expect(
          readyFile.existsSync(),
          isTrue,
          reason:
              'Timed out waiting for XCUITest atomic readiness marker ${readyFile.path}',
        );
        final parsed =
            jsonDecode(readyFile.readAsStringSync()) as Map<String, Object?>;
        expect(
          parsed['schemaVersion'],
          _osProtocolSchemaVersion,
          reason: 'uitest_ready schemaVersion mismatch: $parsed',
        );
        expect(
          parsed['runNonce'],
          _osRunNonce,
          reason: 'uitest_ready runNonce mismatch: $parsed',
        );
        osReadyEpochMs = (parsed['readyEpochMs'] as num?)?.toInt() ?? 0;
        expect(osReadyEpochMs, greaterThan(0));
        // ignore: avoid_print
        print(
          '[E2E_353] stage=os_uitest_ready schema=$_osProtocolSchemaVersion '
          'nonce=$_osRunNonce readyEpochMs=$osReadyEpochMs',
        );
      }

      void sendBg() {
        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      }

      void sendFg() {
        binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }

      // Drives a background -> foreground lifecycle cycle.
      // When ECHO_353_OS_SYNC_DIR is set, requests the companion XCUITest to
      // press REAL SpringBoard Home, verify real background state (raw 2 or 3),
      // hold in real background, and call app.activate().
      // Never calls tester.pump() while paused (framesEnabled == false).
      Future<Map<String, Object?>> runBgFgCycle({
        required String label,
        required bool expectPlayingBeforeBg,
        required int minRemainingMsBeforeBg,
        required MediaKitEngineAdapter activeTransport,
        Duration holdPaused = const Duration(milliseconds: 500),
      }) async {
        final preState = activeTransport.currentState;
        final prePosMs = preState.position.inMilliseconds;
        final preDurMs = preState.duration.inMilliseconds;
        final preRemainingMs = preDurMs - prePosMs;
        expect(
          preState.isPlaying,
          expectPlayingBeforeBg,
          reason:
              'Pre-bg playing state mismatch on $label (pos=$prePosMs dur=$preDurMs)',
        );
        if (expectPlayingBeforeBg) {
          expect(
            preRemainingMs,
            greaterThanOrEqualTo(minRemainingMsBeforeBg),
            reason:
                'Insufficient remaining media duration before real OS Home on $label '
                '(pos=$prePosMs dur=$preDurMs remaining=$preRemainingMs < $minRemainingMsBeforeBg)',
          );
        }
        if (!useRealOsLifecycle) {
          sendBg();
          await Future<void>.delayed(holdPaused);
          sendFg();
          await _pumpReal(
            tester,
            rounds: 4,
            delay: const Duration(milliseconds: 50),
          );
          return <String, Object?>{
            'label': label,
            'mode': 'synthetic',
            'preBgPosMs': prePosMs,
          };
        }
        expect(
          osReadyEpochMs,
          greaterThan(0),
          reason: 'waitForOsUitestReady() must complete before runBgFgCycle()',
        );
        osCycleSeq++;
        final cycle = osCycleSeq;
        final pausedBefore = osObserver.pausedCount;
        final resumedBefore = osObserver.resumedCount;
        final requestedEpochMs =
            DateTime.now().toUtc().millisecondsSinceEpoch;
        expect(
          requestedEpochMs,
          greaterThanOrEqualTo(osReadyEpochMs),
          reason: 'Request timestamp predates uitest_ready',
        );
        final syncDir = Directory(_osSyncDirPath);
        final reqFile = File('${syncDir.path}${sep}request_bg_$cycle.json');
        final doneFile = File('${syncDir.path}${sep}done_fg_$cycle.json');
        reqFile.writeAsStringSync(
          jsonEncode(<String, Object>{
            'schemaVersion': _osProtocolSchemaVersion,
            'runNonce': _osRunNonce,
            'cycle': cycle,
            'label': label,
            'requestedEpochMs': requestedEpochMs,
            'preBgPosMs': prePosMs,
            'preBgDurMs': preDurMs,
            'preBgPlaying': preState.isPlaying,
          }),
          flush: true,
        );
        // ignore: avoid_print
        print(
          '[E2E_353] stage=os_bg_requested cycle=$cycle label=$label '
          'preBgPosMs=$prePosMs remainingMs=$preRemainingMs requestedEpochMs=$requestedEpochMs',
        );
        final doneDeadline = DateTime.now().add(const Duration(seconds: 60));
        while (!doneFile.existsSync() &&
            DateTime.now().isBefore(doneDeadline)) {
          checkOsUitestFailedMarker('cycle=$cycle($label)');
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        checkOsUitestFailedMarker('cycle=$cycle($label)');
        expect(
          doneFile.existsSync(),
          isTrue,
          reason:
              'Timed out waiting for real SpringBoard XCUITest done_fg_$cycle.json ($label)',
        );
        final doneObj =
            jsonDecode(doneFile.readAsStringSync()) as Map<String, Object?>;
        expect(doneObj['schemaVersion'], _osProtocolSchemaVersion);
        expect(doneObj['runNonce'], _osRunNonce);
        expect(doneObj['springboardForeground'], isTrue);
        expect(doneObj['appForeground'], isTrue);
        final appStateInBgRaw = (doneObj['appStateInBgRaw'] as num?)?.toInt();
        expect(
          appStateInBgRaw == 2 || appStateInBgRaw == 3,
          isTrue,
          reason:
              'Real background constraint failed on cycle $cycle ($label): '
              'expected appStateInBgRaw in {2,3}, got $appStateInBgRaw',
        );
        final requestToHomeMs =
            (doneObj['requestToHomeMs'] as num?)?.toInt() ?? -1;
        expect(
          requestToHomeMs >= 0 && requestToHomeMs <= _osMaxRequestToHomeMs,
          isTrue,
          reason:
              'request->Home lag out of budget on cycle $cycle ($label): '
              '${requestToHomeMs}ms > ${_osMaxRequestToHomeMs}ms',
        );
        final resumeDeadline = DateTime.now().add(const Duration(seconds: 15));
        while ((osObserver.pausedCount <= pausedBefore ||
                osObserver.resumedCount <= resumedBefore) &&
            DateTime.now().isBefore(resumeDeadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(
          osObserver.pausedCount,
          greaterThan(pausedBefore),
          reason:
              'Real UIKit did not deliver AppLifecycleState.paused on OS cycle $cycle ($label)',
        );
        expect(
          osObserver.resumedCount,
          greaterThan(resumedBefore),
          reason:
              'Real UIKit did not deliver AppLifecycleState.resumed on OS cycle $cycle ($label)',
        );
        await _pumpReal(
          tester,
          rounds: 6,
          delay: const Duration(milliseconds: 60),
        );
        final trace = <String, Object?>{
          'cycle': cycle,
          'label': label,
          'preBgPosMs': prePosMs,
          'preBgDurMs': preDurMs,
          'requestedEpochMs': requestedEpochMs,
          'homePressedEpochMs': doneObj['homePressedEpochMs'],
          'requestToHomeMs': requestToHomeMs,
          'appStateInBgRaw': appStateInBgRaw,
          'osPausedCount': osObserver.pausedCount,
          'osResumedCount': osObserver.resumedCount,
          'postFgUri': activeTransport.currentState.source?.uri,
          'postFgPosMs': activeTransport.currentState.position.inMilliseconds,
          'postFgPlaying': activeTransport.currentState.isPlaying,
        };
        osCycleTraces.add(trace);
        // ignore: avoid_print
        print(
          '[E2E_353] stage=os_fg_confirmed cycle=$cycle label=$label '
          'requestToHomeMs=$requestToHomeMs appStateInBgRaw=$appStateInBgRaw '
          'osPaused=${osObserver.pausedCount} osResumed=${osObserver.resumedCount} '
          'postFgPosMs=${trace['postFgPosMs']} postFgPlaying=${trace['postFgPlaying']}',
        );
        return trace;
      }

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

      Future<void> tapFsControl(
        Finder finder, {
        required String label,
        Duration timeout = const Duration(seconds: 25),
      }) async {
        final deadline = DateTime.now().add(timeout);
        final hitTestable = finder.hitTestable();
        Offset? prevCenter;
        while (DateTime.now().isBefore(deadline)) {
          await ensureFsControlsVisible();
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await _pumpFrame(tester);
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
          }
        }
        throw TestFailure(
          'Timed out waiting for hit-testable fullscreen control $label',
        );
      }

      EchoV6IconKind readFsPlayIcon() {
        final btn = find.descendant(
          of: find.byType(FullscreenPlayerOverlay),
          matching:
              find.byKey(const ValueKey<String>('player_scrubber_play_btn')),
        );
        expect(btn, findsOneWidget);
        return tester
            .widget<EchoV6Icon>(
              find.descendant(of: btn, matching: find.byType(EchoV6Icon)),
            )
            .kind;
      }

      final hostOs = detectHostOperatingSystem();
      final hostFormFactor =
          await resolveHostDeviceFormFactor(osOverride: hostOs);
      final logicalSize =
          tester.view.physicalSize / tester.view.devicePixelRatio;
      // ignore: avoid_print
      print(
        '[E2E_353] stage=start hostOs=${hostOs.name} '
        'formFactor=${hostFormFactor.name} '
        'deviceFamilyTag=$_deviceFamilyTag '
        'logicalSize=${logicalSize.width.toStringAsFixed(0)}x'
        '${logicalSize.height.toStringAsFixed(0)}',
      );
      if (_deviceFamilyTag == 'iphone') {
        expect(hostFormFactor, DeviceFormFactor.phone);
      } else if (_deviceFamilyTag == 'ipad') {
        expect(hostFormFactor, DeviceFormFactor.tablet);
      }

      final videoBytes = await _fetchLoopbackBytes(_videoUrl);
      expect(videoBytes.length, greaterThan(16 * 1024));
      // ignore: avoid_print
      print('[E2E_353] stage=video_loaded bytes=${videoBytes.length}');

      final workDir = Directory.systemTemp.createTempSync('echo_353_work_');
      final storageRoot = Directory('${workDir.path}${sep}storage')
        ..createSync(recursive: true);
      final localEp2File = File('${workDir.path}${sep}issue353_local_ep2.mp4')
        ..writeAsBytesSync(videoBytes, flush: true);

      EchoCompositionRoot? root;
      MediaKitEngineAdapter? transport;
      addTearDown(() async {
        await root?.dispose();
        await transport?.dispose();
        try {
          if (workDir.existsSync()) workDir.deleteSync(recursive: true);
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
      final smbConnRes = await seedBundle.remoteConnections.saveConnection(
        id: 'smb_conn_353',
        protocol: VfsProtocol.smb,
        name: 'Loopback SMB 353',
        endpointUrl: 'smb://127.0.0.1/share',
      );
      expect(smbConnRes.isOk, isTrue, reason: '${smbConnRes.errorOrNull}');
      final webdavConnRes = await seedBundle.remoteConnections.saveConnection(
        id: 'webdav_conn_353',
        protocol: VfsProtocol.webdav,
        name: 'Loopback WebDAV 353',
        endpointUrl: Uri.parse(_webdavUrl).resolve('/webdav/').toString(),
      );
      expect(webdavConnRes.isOk, isTrue, reason: '${webdavConnRes.errorOrNull}');

      final smbItem = (await seedBundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        const NewMediaItemRequest(
          mediaType: 'video',
          title: 'Issue353 Ep1 SMB',
          sourceScheme: MediaSourceScheme.smb,
          sourceUri: 'smb://127.0.0.1/share/issue353_ep1.mp4',
          sourceConnId: 'smb_conn_353',
          durationMs: 0,
        ),
      ))
          .valueOrNull!;
      final localItem = (await seedBundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Issue353 Ep2 Local',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: localEp2File.path,
          durationMs: 0,
        ),
      ))
          .valueOrNull!;
      final webdavItem = (await seedBundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        const NewMediaItemRequest(
          mediaType: 'video',
          title: 'Issue353 Ep3 WebDAV',
          sourceScheme: MediaSourceScheme.webdav,
          sourceUri: _webdavUrl,
          sourceConnId: 'webdav_conn_353',
          durationMs: 0,
        ),
      ))
          .valueOrNull!;
      await seedBundle.closeAll();

      final mpvPlayer = Player();
      final mpvLogs = <String>[];
      final mpvLogSub = mpvPlayer.stream.log.listen((log) {
        if (log.level == 'error' || log.level == 'warn') {
          final entry = '[${log.prefix}/${log.level}] ${log.text.trim()}';
          if (mpvLogs.length < 30) mpvLogs.add(entry);
          // ignore: avoid_print
          print('[E2E_353_MPV_LOG] $entry');
        }
      });
      transport = MediaKitEngineAdapter(
        player: mpvPlayer,
        onDiagnostic: (event) {
          // ignore: avoid_print
          print('[E2E_353_MPV_DIAG] $event');
        },
      );
      final smbTransport = _LoopbackOnlySmbTransport(videoBytes);
      final vfs = _BytesSmbVfsAdapter(videoBytes);
      addTearDown(() async {
        await mpvLogSub.cancel();
      });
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
      root.container.read(playerBackgroundPlaybackProvider.notifier).state =
          true;

      final subRepo = root.container.read(echoSubtitleRepositoryProvider);
      expect(
        (await subRepo.bindLocalSubtitle(
          mediaId: smbItem.id,
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'en',
          bytes: Uint8List.fromList(_srtSmbEp1.codeUnits),
          fileName: 'ep1_smb.srt',
        ))
            .isOk,
        isTrue,
      );
      expect(
        (await subRepo.bindLocalSubtitle(
          mediaId: localItem.id,
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'en',
          bytes: Uint8List.fromList(_srtLocalEp2.codeUnits),
          fileName: 'ep2_local.srt',
        ))
            .isOk,
        isTrue,
      );
      expect(
        (await subRepo.bindLocalSubtitle(
          mediaId: webdavItem.id,
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'en',
          bytes: Uint8List.fromList(_srtWebDavEp3.codeUnits),
          fileName: 'ep3_webdav.srt',
        ))
            .isOk,
        isTrue,
      );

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
      await _waitForCondition(
        tester,
        () => transport!.videoController.id.value != null,
        timeout: const Duration(seconds: 20),
        reason: 'Real libmpv VideoController must initialize',
        debugDetails: () => 'vcId=${transport?.videoController.id.value}',
      );

      // Wait for companion XCUITest atomic readiness BEFORE starting playback
      // so the 25s video cannot reach EOF while XCUITest boots.
      await waitForOsUitestReady();

      // =====================================================================
      // SCENARIO A: SMB loopback fullscreen active playback -> bg -> fg sync
      // =====================================================================
      await _tapFinder(
        tester,
        find.byKey(ValueKey<String>('library_card_${smbItem.id}')),
        label: 'library_card_smb',
      );
      await _tapFinder(
        tester,
        find.byKey(const ValueKey<String>('detail_play_cta')),
        label: 'detail_play_cta_smb',
      );
      await _waitForFinder(tester, find.byType(IntensivePlayerView));
      await _waitForCondition(
        tester,
        () =>
            (transport!.currentState.source?.uri
                    .startsWith('http://127.0.0.1:') ??
                false) &&
            transport.currentState.duration.inMilliseconds >= 20000,
        timeout: const Duration(seconds: 30),
        reason: 'Real libmpv must open SMB loopback 25s video',
        debugDetails: () {
          final s = transport!.currentState;
          return 'uri=${s.source?.uri} durMs=${s.duration.inMilliseconds} err=${s.errorMessage}';
        },
      );
      final smbUri1 = transport.currentState.source!.uri;
      await transport.seek(const Duration(milliseconds: 3300));
      await transport.play();
      await _waitForCondition(
        tester,
        () =>
            transport!.currentState.isPlaying &&
            transport.currentState.position.inMilliseconds >= 3700,
        timeout: const Duration(seconds: 20),
        reason: 'SMB real libmpv must play past 3700ms before fullscreen',
      );

      expect((await transport.renderSurface.toggleFullscreen()).isOk, isTrue);
      await _waitForFinder(tester, find.byType(FullscreenPlayerOverlay));
      await _pumpReal(tester, rounds: 6, delay: const Duration(milliseconds: 50));
      await ensureFsControlsVisible();
      // iPhone fullscreen entry rotates Portrait -> Landscape Right at the OS
      // level, which can take 3-5s on CI simulators while libmpv keeps playing
      // past SmbBravo's 7000ms boundary into SmbCharlie. Re-anchor inside
      // fullscreen (already rotated, without calling play so an accidental
      // pause still fails) so Scenario A always enters background while
      // genuinely displaying SmbBravo (3.5..6.2s) and must advance past 7.4s
      // to SmbCharlie after real foreground resume.
      final postFsPosMs = transport.currentState.position.inMilliseconds;
      if (postFsPosMs > 5000 || postFsPosMs < 3300) {
        // ignore: avoid_print
        print(
          '[E2E_353] stage=A_reanchor_after_fs_rotation prevPosMs=$postFsPosMs '
          'targetMs=3300',
        );
        await transport.seek(const Duration(milliseconds: 3300));
        await _waitForCondition(
          tester,
          () {
            final s = transport!.currentState;
            final p = s.position.inMilliseconds;
            return s.isPlaying && p >= 3500 && p <= 6200;
          },
          timeout: const Duration(seconds: 15),
          reason:
              'Scenario A: real libmpv must settle inside SmbBravo (3500..6200ms) after fullscreen rotation re-anchor',
          debugDetails: () {
            final s = transport!.currentState;
            return 'posMs=${s.position.inMilliseconds} playing=${s.isPlaying} err=${s.errorMessage}';
          },
        );
        await _pumpReal(
          tester,
          rounds: 4,
          delay: const Duration(milliseconds: 40),
        );
        await ensureFsControlsVisible();
      }
      expect(readFsPlayIcon(), EchoV6IconKind.pause);
      expect(
        find.textContaining('SmbBravo'),
        findsOneWidget,
        reason:
            'Scenario A before bg must display SmbBravo '
            '(posMs=${transport.currentState.position.inMilliseconds} '
            'playing=${transport.currentState.isPlaying} '
            'icon=${readFsPlayIcon()})',
      );
      final smbPosBeforeBg = transport.currentState.position.inMilliseconds;
      await captureShot(boundaryKey, '01_smb_fs_before_bg.png');
      // ignore: avoid_print
      print(
        '[E2E_353] stage=A_before_bg uri=$smbUri1 posMs=$smbPosBeforeBg '
        'playing=${transport.currentState.isPlaying} icon=${readFsPlayIcon()}',
      );

      await runBgFgCycle(
        label: 'A_smb_playing',
        expectPlayingBeforeBg: true,
        minRemainingMsBeforeBg: 14000,
        activeTransport: transport,
      );
      await _waitForCondition(
        tester,
        () {
          final s = transport!.currentState;
          return (s.source?.uri.startsWith('http://127.0.0.1:') ?? false) &&
              s.source?.uri != smbUri1 &&
              s.isPlaying &&
              s.position.inMilliseconds >= 7400;
        },
        timeout: const Duration(seconds: 35),
        reason:
            'Scenario A: foreground resume must rebind SMB port, keep playing, and advance past 7400ms',
        debugDetails: () {
          final s = transport!.currentState;
          final ps = mpvPlayer.state;
          return 'uri=${s.source?.uri} playing=${s.isPlaying} '
              'posMs=${s.position.inMilliseconds} durMs=${s.duration.inMilliseconds} '
              'err=${s.errorMessage} vfsReqs=${vfs.rangeRequests} '
              'mpvPlaying=${ps.playing} mpvBuf=${ps.buffering} '
              'mpvComp=${ps.completed} mpvPosMs=${ps.position.inMilliseconds} '
              'mpvDurMs=${ps.duration.inMilliseconds} logs=${mpvLogs.length}';
        },
      );
      await _pumpReal(tester, rounds: 6, delay: const Duration(milliseconds: 60));
      await ensureFsControlsVisible();
      final smbUri2 = transport.currentState.source!.uri;
      final smbPosAfterFg = transport.currentState.position.inMilliseconds;
      expect(readFsPlayIcon(), EchoV6IconKind.pause);
      expect(
        find.textContaining('SmbCharlie'),
        findsOneWidget,
        reason:
            'Fullscreen subtitle must advance to SmbCharlie with real libmpv position',
      );
      await captureShot(boundaryKey, '02_smb_fs_after_fg_sync.png');
      // ignore: avoid_print
      print(
        '[E2E_353] stage=A_after_fg_sync uri=$smbUri2 posMs=$smbPosAfterFg '
        'playing=${transport.currentState.isPlaying} icon=${readFsPlayIcon()} '
        'hasSmbCharlie=true',
      );

      // =====================================================================
      // SCENARIO B: User pause in fullscreen -> bg -> fg MUST stay paused
      // =====================================================================
      await tapFsControl(
        find.descendant(
          of: find.byType(FullscreenPlayerOverlay),
          matching:
              find.byKey(const ValueKey<String>('player_scrubber_play_btn')),
        ),
        label: 'fs_pause_btn_scenario_b',
      );
      await _waitForCondition(
        tester,
        () => !transport!.currentState.isPlaying,
        timeout: const Duration(seconds: 10),
        reason: 'Scenario B: tapping fullscreen pause must pause real libmpv',
      );
      expect(readFsPlayIcon(), EchoV6IconKind.play);
      final pausedPosBeforeBg = transport.currentState.position.inMilliseconds;
      final pausedUriBeforeBg = transport.currentState.source!.uri;

      await runBgFgCycle(
        label: 'B_smb_user_paused',
        expectPlayingBeforeBg: false,
        minRemainingMsBeforeBg: 0,
        activeTransport: transport,
      );
      await _waitForCondition(
        tester,
        () {
          final s = transport!.currentState;
          return (s.source?.uri.startsWith('http://127.0.0.1:') ?? false) &&
              s.source?.uri != pausedUriBeforeBg &&
              s.duration.inMilliseconds >= 20000;
        },
        timeout: const Duration(seconds: 30),
        reason: 'Scenario B: paused SMB resume must rebind port cleanly',
      );
      await _pumpReal(tester, rounds: 10, delay: const Duration(milliseconds: 80));
      await ensureFsControlsVisible();
      final pausedPosAfterFg = transport.currentState.position.inMilliseconds;
      expect(
        transport.currentState.isPlaying,
        isFalse,
        reason: 'Scenario B: user-paused video must NOT auto-resume on fg',
      );
      expect(readFsPlayIcon(), EchoV6IconKind.play);
      expect(
        (pausedPosAfterFg - pausedPosBeforeBg).abs(),
        lessThanOrEqualTo(1200),
        reason: 'Scenario B: position must stay anchored while paused',
      );
      await captureShot(boundaryKey, '03_smb_fs_user_paused_fg.png');
      // ignore: avoid_print
      print(
        '[E2E_353] stage=B_user_paused_fg posBefore=$pausedPosBeforeBg '
        'posAfter=$pausedPosAfterFg playing=${transport.currentState.isPlaying} '
        'icon=${readFsPlayIcon()}',
      );

      // =====================================================================
      // SCENARIO C: Repeated bg/fg cycles (2x) + exit & re-enter fullscreen
      // =====================================================================
      await transport.seek(const Duration(milliseconds: 1200));
      await tapFsControl(
        find.descendant(
          of: find.byType(FullscreenPlayerOverlay),
          matching:
              find.byKey(const ValueKey<String>('player_scrubber_play_btn')),
        ),
        label: 'fs_play_btn_scenario_c',
      );
      await _waitForCondition(
        tester,
        () => transport!.currentState.isPlaying,
        timeout: const Duration(seconds: 10),
        reason: 'Scenario C: manual play in fullscreen must resume libmpv',
      );
      expect(readFsPlayIcon(), EchoV6IconKind.pause);

      final repeatCount = useRealOsLifecycle ? 1 : 2;
      for (var cycle = 1; cycle <= repeatCount; cycle++) {
        final prevUri = transport.currentState.source!.uri;
        await runBgFgCycle(
          label: 'C_smb_repeat_$cycle',
          expectPlayingBeforeBg: true,
          minRemainingMsBeforeBg: 14000,
          activeTransport: transport,
          holdPaused: const Duration(milliseconds: 450),
        );
        await _waitForCondition(
          tester,
          () {
            final s = transport!.currentState;
            return (s.source?.uri.startsWith('http://127.0.0.1:') ?? false) &&
                s.source?.uri != prevUri &&
                s.isPlaying;
          },
          timeout: const Duration(seconds: 30),
          reason: 'Scenario C cycle $cycle must rebind SMB port & keep playing',
        );
        // ignore: avoid_print
        print(
          '[E2E_353] stage=C_cycle_$cycle uri=${transport.currentState.source!.uri} '
          'posMs=${transport.currentState.position.inMilliseconds} '
          'playing=${transport.currentState.isPlaying}',
        );
      }

      // Advance past 3.5s after repeated cycles & confirm subtitle + icon synced
      // with actual libmpv clock (SmbBravo for 3..7s, SmbCharlie for >=7s).
      await _waitForCondition(
        tester,
        () =>
            transport!.currentState.isPlaying &&
            transport.currentState.position.inMilliseconds >= 3500,
        timeout: const Duration(seconds: 20),
        reason: 'Scenario C: position must advance past 3500ms after 2 cycles',
      );
      await ensureFsControlsVisible();
      expect(readFsPlayIcon(), EchoV6IconKind.pause);
      final cyclePosMs = transport.currentState.position.inMilliseconds;
      final expectedCycleCue =
          cyclePosMs >= 7001 ? 'SmbCharlie' : 'SmbBravo';
      expect(
        find.textContaining(expectedCycleCue),
        findsOneWidget,
        reason:
            'Scenario C subtitle must match live clock (posMs=$cyclePosMs -> $expectedCycleCue)',
      );

      // Exit fullscreen via real UI exit button, confirm inline still playing, then re-enter.
      await tapFsControl(
        find.descendant(
          of: find.byType(FullscreenPlayerOverlay),
          matching:
              find.byKey(const ValueKey<String>('player_fullscreen_exit_btn')),
        ),
        label: 'fs_exit_btn_scenario_c',
      );
      await _waitForCondition(
        tester,
        () =>
            find.byType(FullscreenPlayerOverlay).evaluate().isEmpty &&
            !transport!.renderSurface.isFullscreen,
        timeout: const Duration(seconds: 15),
        reason: 'Scenario C: exit fullscreen button must dismiss overlay',
      );
      expect(transport.currentState.isPlaying, isTrue);

      expect((await transport.renderSurface.toggleFullscreen()).isOk, isTrue);
      await _waitForFinder(tester, find.byType(FullscreenPlayerOverlay));
      await _pumpReal(tester, rounds: 6, delay: const Duration(milliseconds: 50));
      await ensureFsControlsVisible();
      expect(transport.currentState.isPlaying, isTrue);
      expect(readFsPlayIcon(), EchoV6IconKind.pause);
      await captureShot(boundaryKey, '04_smb_fs_reenter_after_cycles.png');
      // ignore: avoid_print
      print(
        '[E2E_353] stage=C_reenter_done posMs=${transport.currentState.position.inMilliseconds} '
        'playing=${transport.currentState.isPlaying} icon=${readFsPlayIcon()}',
      );

      // =====================================================================
      // SCENARIO D1: In-fullscreen switch SMB Ep1 -> Local Ep2 + bgPlayback=false
      // =====================================================================
      root.container.read(pendingSourceJumpProvider.notifier).state = (
        mediaId: localItem.id,
        timestampMs: 0,
      );
      await _waitForCondition(
        tester,
        () =>
            _matchesLocalFileUri(
              transport!.currentState.source?.uri,
              localEp2File,
            ) &&
            transport.currentState.duration.inMilliseconds >= 20000,
        timeout: const Duration(seconds: 30),
        reason: 'Scenario D1: in-fullscreen switch must open Local Ep2 in libmpv',
        debugDetails: () {
          final s = transport!.currentState;
          return 'uri=${s.source?.uri} durMs=${s.duration.inMilliseconds} err=${s.errorMessage}';
        },
      );
      await _pumpReal(tester, rounds: 6, delay: const Duration(milliseconds: 50));
      expect(find.byType(FullscreenPlayerOverlay), findsOneWidget);
      expect(find.textContaining('LocalDelta'), findsOneWidget);
      expect(find.textContaining('SmbBravo'), findsNothing);
      expect(find.textContaining('SmbCharlie'), findsNothing);

      // Start playback on Local Ep2 from fullscreen controls & advance into LocalEcho.
      if (!transport.currentState.isPlaying) {
        await tapFsControl(
          find.descendant(
            of: find.byType(FullscreenPlayerOverlay),
            matching:
                find.byKey(const ValueKey<String>('player_scrubber_play_btn')),
          ),
          label: 'fs_play_local_ep2',
        );
      }
      await _waitForCondition(
        tester,
        () =>
            transport!.currentState.isPlaying &&
            transport.currentState.position.inMilliseconds >= 3800,
        timeout: const Duration(seconds: 25),
        reason: 'Scenario D1: Local Ep2 must advance past 3800ms',
      );
      expect(find.textContaining('LocalEcho'), findsOneWidget);

      // Verify Local with backgroundPlayback=true stays playing across bg -> fg.
      final localPosBeforeBg = transport.currentState.position.inMilliseconds;
      await runBgFgCycle(
        label: 'D1_local_switch',
        expectPlayingBeforeBg: true,
        minRemainingMsBeforeBg: 14000,
        activeTransport: transport,
      );
      await _waitForCondition(
        tester,
        () =>
            transport!.currentState.isPlaying &&
            transport.currentState.position.inMilliseconds >
                localPosBeforeBg + 400,
        timeout: const Duration(seconds: 20),
        reason:
            'Scenario D1: Local Ep2 must remain playing and advancing after fg resume',
      );
      await ensureFsControlsVisible();
      expect(readFsPlayIcon(), EchoV6IconKind.pause);
      expect(find.textContaining('LocalEcho'), findsOneWidget);
      await captureShot(boundaryKey, '05_local_switch_fs_fg_sync.png');
      // ignore: avoid_print
      print(
        '[E2E_353] stage=D1_local_switch_sync posBefore=$localPosBeforeBg '
        'posAfter=${transport.currentState.position.inMilliseconds} '
        'playing=${transport.currentState.isPlaying} icon=${readFsPlayIcon()}',
      );

      // =====================================================================
      // SCENARIO D2: In-fullscreen switch Local Ep2 -> WebDAV Loopback Ep3 + bg/fg
      // =====================================================================
      root.container.read(pendingSourceJumpProvider.notifier).state = (
        mediaId: webdavItem.id,
        timestampMs: 0,
      );
      await _waitForCondition(
        tester,
        () =>
            transport!.currentState.source?.uri == _webdavUrl &&
            transport.currentState.duration.inMilliseconds >= 20000,
        timeout: const Duration(seconds: 30),
        reason:
            'Scenario D2: in-fullscreen switch must open WebDAV loopback Ep3 in libmpv',
        debugDetails: () {
          final s = transport!.currentState;
          return 'uri=${s.source?.uri} durMs=${s.duration.inMilliseconds} err=${s.errorMessage}';
        },
      );
      await _pumpReal(tester, rounds: 6, delay: const Duration(milliseconds: 50));
      expect(find.byType(FullscreenPlayerOverlay), findsOneWidget);
      expect(find.textContaining('WebDavFoxtrot'), findsOneWidget);
      expect(find.textContaining('LocalEcho'), findsNothing);

      if (!transport.currentState.isPlaying) {
        await tapFsControl(
          find.descendant(
            of: find.byType(FullscreenPlayerOverlay),
            matching:
                find.byKey(const ValueKey<String>('player_scrubber_play_btn')),
          ),
          label: 'fs_play_webdav_ep3',
        );
      }
      await _waitForCondition(
        tester,
        () =>
            transport!.currentState.isPlaying &&
            transport.currentState.position.inMilliseconds >= 3800,
        timeout: const Duration(seconds: 25),
        reason: 'Scenario D2: WebDAV Ep3 must advance past 3800ms',
      );
      expect(find.textContaining('WebDavGolf'), findsOneWidget);

      final webdavPosBeforeBg = transport.currentState.position.inMilliseconds;
      await runBgFgCycle(
        label: 'D2_http_range_switch',
        expectPlayingBeforeBg: true,
        minRemainingMsBeforeBg: 14000,
        activeTransport: transport,
      );
      await _waitForCondition(
        tester,
        () =>
            transport!.currentState.isPlaying &&
            transport.currentState.position.inMilliseconds >
                webdavPosBeforeBg + 400,
        timeout: const Duration(seconds: 20),
        reason:
            'Scenario D2: WebDAV Ep3 must stay playing and synced after fg resume',
      );
      await ensureFsControlsVisible();
      expect(readFsPlayIcon(), EchoV6IconKind.pause);
      expect(find.textContaining('WebDavGolf'), findsOneWidget);
      await captureShot(boundaryKey, '06_webdav_switch_fs_fg_sync.png');
      // ignore: avoid_print
      print(
        '[E2E_353] stage=D2_webdav_switch_sync posBefore=$webdavPosBeforeBg '
        'posAfter=${transport.currentState.position.inMilliseconds} '
        'playing=${transport.currentState.isPlaying} icon=${readFsPlayIcon()}',
      );

      // Clean exit fullscreen & unmount EchoApp before libmpv teardown.
      expect((await transport.renderSurface.exitFullscreen()).isOk, isTrue);
      await _waitForCondition(
        tester,
        () =>
            find.byType(FullscreenPlayerOverlay).evaluate().isEmpty &&
            !transport!.renderSurface.isFullscreen,
        timeout: const Duration(seconds: 15),
        reason: 'Final exitFullscreen must dismiss overlay cleanly',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpReal(tester, rounds: 4, delay: const Duration(milliseconds: 50));

      // =====================================================================
      // NEGATIVE CONTROL: Real MediaKitEngineAdapter load watchdog MUST fire
      // on a genuinely stalled HTTP endpoint (accepts TCP, sends zero bytes)
      // even after non-fatal videotoolbox_vld/file-cache filtering.
      // =====================================================================
      final stalledServer =
          await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final acceptedSockets = <Socket>[];
      final acceptSub = stalledServer.listen(acceptedSockets.add);
      final watchdogPlayer = Player();
      final watchdogAdapter = MediaKitEngineAdapter(
        player: watchdogPlayer,
        loadWatchdogDelay: const Duration(seconds: 2),
      );
      // Let VideoController's post-frame native texture initialization run
      // before open()/dispose() awaits waitForVideoControllerInitializationIfAttached.
      await _pumpReal(tester, rounds: 3, delay: const Duration(milliseconds: 50));
      String? watchdogError;
      try {
        final stallHandle = MediaSourceHandle(
          uri:
              'http://127.0.0.1:${stalledServer.port}/stalled_negative_control.mp4',
          scheme: MediaSourceScheme.stream,
        );
        expect((await watchdogAdapter.open(stallHandle)).isOk, isTrue);
        await _waitForCondition(
          tester,
          () => (watchdogAdapter.currentState.errorMessage ?? '')
              .contains('媒体加载超时'),
          timeout: const Duration(seconds: 12),
          reason:
              'Real libmpv load watchdog negative control MUST surface timeout on stalled TCP socket',
          debugDetails: () =>
              'durMs=${watchdogAdapter.currentState.duration.inMilliseconds} '
              'err=${watchdogAdapter.currentState.errorMessage}',
        );
        watchdogError = watchdogAdapter.currentState.errorMessage;
        // ignore: avoid_print
        print('[E2E_353] stage=watchdog_negative_control PASS err=$watchdogError');
      } finally {
        await watchdogAdapter.dispose();
        await acceptSub.cancel();
        for (final sock in acceptedSockets) {
          sock.destroy();
        }
        await stalledServer.close();
      }

      final summary = <String, Object?>{
        'status': 'PASS',
        'hostOs': hostOs.name,
        'hostFormFactor': hostFormFactor.name,
        'deviceFamilyTag': _deviceFamilyTag,
        'logicalSize':
            '${logicalSize.width.toStringAsFixed(0)}x${logicalSize.height.toStringAsFixed(0)}',
        'realOsLifecycleVerified': useRealOsLifecycle &&
            osObserver.pausedCount >= osCycleSeq &&
            osObserver.resumedCount >= osCycleSeq,
        'osCyclesCompleted': osCycleSeq,
        'osReadyEpochMs': osReadyEpochMs,
        'osRunNonce': _osRunNonce,
        'osPausedCount': osObserver.pausedCount,
        'osResumedCount': osObserver.resumedCount,
        'osCycleTraces': osCycleTraces,
        'watchdogNegativeControl': 'PASS',
        'watchdogError': watchdogError,
        'coverageLayers': <String, Object>{
          'nativeLibmpv': 'REAL_ARM64_MPV_FRAMEWORK',
          'flutterPlayerAndFullscreenSurface': 'REAL_ECHO_APP_MEDIA_KIT_SURFACE',
          'localFileSource': 'REAL_LOCAL_MP4',
          'smbLayer':
              'REAL_LOCAL_VFS_STREAM_PROXY_WITH_IN_MEMORY_BYTES_FAKE_TRANSPORT_NOT_REAL_SMB_SERVER',
          'webdavLayer':
              'PLAIN_LOOPBACK_HTTP_RANGE_FILE_SERVER_NOT_REAL_WEBDAV_PROPFIND_SERVER',
          'lifecycleLayer': useRealOsLifecycle
              ? 'REAL_IOS_SIMULATOR_SPRINGBOARD_HOME_AND_ACTIVATE_XCUITEST'
              : 'SYNTHETIC_FLUTTER_BINDING_DISPATCH_NOT_REAL_IOS_SPRINGBOARD_HOME_SWITCH',
          'watchdogNegativeControl': 'REAL_LIBMPV_STALLED_TCP_WATCHDOG_TIMEOUT',
          'physicalDevice': 'NOT_RUN',
        },
        'smbRangeRequests': vfs.rangeRequests,
        'smbBeforeBgPosMs': smbPosBeforeBg,
        'smbAfterFgPosMs': smbPosAfterFg,
        'smbPausedBeforeBgPosMs': pausedPosBeforeBg,
        'smbPausedAfterFgPosMs': pausedPosAfterFg,
        'localBeforeBgPosMs': localPosBeforeBg,
        'webdavBeforeBgPosMs': webdavPosBeforeBg,
        'screenshots': capturedShots,
      };
      File('${evidenceDir.path}${sep}summary.json').writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(summary),
        flush: true,
      );

      // ignore: avoid_print
      print(
        '[E2E_353] SUMMARY status=PASS formFactor=${hostFormFactor.name} '
        'realOsLifecycle=$useRealOsLifecycle osPaused=${osObserver.pausedCount} '
        'osResumed=${osObserver.resumedCount} watchdogNegCtrl=PASS '
        'smbRangeReqs=${vfs.rangeRequests} smbAfterFgPosMs=$smbPosAfterFg '
        'pausedStayPaused=true localSwitch=PASS webdavSwitch=PASS '
        'shots=${capturedShots.length}',
      );
    },
  );
}
