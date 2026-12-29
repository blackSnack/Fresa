import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:crypto/crypto.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import '../test/support/test_dictionary_port.dart';

/// Real native-runtime E2E integration test for #131 clip save end-to-end:
///   UI tap 保存切片 (iPhone Portrait 393×852 + keyboard 0 -> 336 -> 0)
///     -> real native audio extraction (Windows libmpv+MF / iOS Mpv+AVAssetWriter)
///     -> real atomic CAS .m4a + SQLite transaction
///     -> clip list + flashcard readback + real CAS audio playback verification
///     -> cold restart persistence readback
///     -> failure & cancel verification (zero orphan files/rows, real error class).
///
/// Covers local file, SMB loopback proxy (including forced proxy rebind), and
/// WebDAV Basic-Auth HTTP Range source at non-zero offsets.
const String _testMkvPath = String.fromEnvironment('ECHO_TEST_MKV');
const String _testMkvUrl = String.fromEnvironment('ECHO_TEST_MKV_URL');
const int _clipStartMs =
    int.fromEnvironment('ECHO_TEST_CLIP_START_MS', defaultValue: 1864381);
const int _clipEndMs =
    int.fromEnvironment('ECHO_TEST_CLIP_END_MS', defaultValue: 1866782);
const int _mediaDurationMs =
    int.fromEnvironment('ECHO_TEST_MEDIA_DURATION_MS', defaultValue: 1920000);

const DeviceClass _phonePortrait = DeviceClass(
  os: HostOperatingSystem.ios,
  formFactor: DeviceFormFactor.phone,
  orientation: ScreenOrientation.portrait,
);

Future<Uint8List> _loadSourceBytes() async {
  if (_testMkvUrl.isNotEmpty) {
    final client = HttpClient()..findProxy = ((_) => 'DIRECT');
    try {
      final req = await client.getUrl(Uri.parse(_testMkvUrl));
      final res = await req.close();
      if (res.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Failed to fetch ECHO_TEST_MKV_URL: HTTP ${res.statusCode}',
        );
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in res) {
        builder.add(chunk);
      }
      return builder.takeBytes();
    } finally {
      client.close(force: true);
    }
  }
  return File(_testMkvPath).readAsBytes();
}

final class _BytesVfsAdapter implements VfsAdapter {
  _BytesVfsAdapter(this._bytes);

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
      Ok<Uint8List, EchoError>(
        _bytes.length <= maxBytes
            ? _bytes
            : Uint8List.sublistView(_bytes, 0, maxBytes),
      );
}

Future<({
  HttpServer server,
  Uri validUrl,
  Uri missingUrl,
  Map<String, String> authHeaders,
  void Function(bool stall) setStall,
  void Function() releaseStalled,
})> _startMockWebDavServer(Uint8List mediaBytes) async {
  final expectedAuth =
      'Basic ${base64Encode(utf8.encode('echo_user:echo_secret_131'))}';
  var stallRequests = false;
  final stalledResponses = <HttpResponse>[];
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((HttpRequest req) async {
    final auth = req.headers.value(HttpHeaders.authorizationHeader);
    if (auth != expectedAuth) {
      req.response.statusCode = HttpStatus.unauthorized;
      req.response.headers.set('WWW-Authenticate', 'Basic realm="EchoWebDAV"');
      await req.response.close();
      return;
    }
    if (req.uri.path == '/missing.mkv') {
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }
    if (stallRequests) {
      // Hold connection open without committing a fixed Content-Length so
      // releasing the stalled response closes cleanly without HttpException.
      req.response.statusCode = HttpStatus.ok;
      req.response.headers.set(HttpHeaders.contentTypeHeader, 'video/x-matroska');
      stalledResponses.add(req.response);
      await req.response.flush();
      return;
    }
    req.response.headers.set(HttpHeaders.contentTypeHeader, 'video/x-matroska');
    req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    if (req.method == 'HEAD') {
      req.response.statusCode = HttpStatus.ok;
      req.response.headers.contentLength = mediaBytes.length;
      await req.response.close();
      return;
    }
    final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
    if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
      final spec = rangeHeader.substring('bytes='.length).split(',').first.trim();
      final parts = spec.split('-');
      final start = int.tryParse(parts[0]) ?? 0;
      final end = parts.length > 1 && parts[1].isNotEmpty
          ? (int.tryParse(parts[1]) ?? (mediaBytes.length - 1))
          : (mediaBytes.length - 1);
      final safeStart = start.clamp(0, mediaBytes.length - 1);
      final safeEnd = end.clamp(safeStart, mediaBytes.length - 1);
      final slice = Uint8List.sublistView(mediaBytes, safeStart, safeEnd + 1);
      req.response.statusCode = HttpStatus.partialContent;
      req.response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $safeStart-$safeEnd/${mediaBytes.length}',
      );
      req.response.headers.contentLength = slice.length;
      req.response.add(slice);
      await req.response.close();
      return;
    }
    req.response.statusCode = HttpStatus.ok;
    req.response.headers.contentLength = mediaBytes.length;
    req.response.add(mediaBytes);
    await req.response.close();
  });

  final base = 'http://127.0.0.1:${server.port}';
  return (
    server: server,
    validUrl: Uri.parse('$base/shameless_webdav.mkv'),
    missingUrl: Uri.parse('$base/missing.mkv'),
    authHeaders: <String, String>{'Authorization': expectedAuth},
    setStall: (bool value) => stallRequests = value,
    releaseStalled: () {
      stallRequests = false;
      for (final res in List<HttpResponse>.from(stalledResponses)) {
        try {
          res.close();
        } catch (_) {}
      }
      stalledResponses.clear();
    },
  );
}

/// Current business phase label used by the pump watchdog to fail loud with
/// precise phase localization instead of a silent multi-minute hang (#131:
/// CI run 52512604903 stalled 4m16s with zero output after Step 2 mount).
String _e131Phase = 'init';

/// Watchdog budget shared by [_guardedPump] and raw `pumpWidget` calls.
const Duration _pumpWatchdogBudget = Duration(seconds: 30);

/// Bounded fail-loud pump: on a live binding, `pump()` awaits a frame the
/// real engine must deliver; if the frame pipeline stalls the pump hangs
/// forever (`postTest` `!_expectingFrame` assertion in the CI log proves
/// exactly this). Race it against a watchdog that fails the test with the
/// current phase instead of hanging until the 5-minute test timeout.
Future<void> _guardedPump(
  WidgetTester tester,
  Duration step, {
  Duration watchdog = const Duration(seconds: 30),
}) async {
  try {
    await tester.pump(step).timeout(watchdog);
  } on TimeoutException {
    // ignore: avoid_print
    print(
      '[E131_PHASE_WATCHDOG] FAIL phase=$_e131Phase '
      'pump(${step.inMilliseconds}ms) did not complete within '
      '${watchdog.inSeconds}s — engine frame pipeline stalled',
    );
    fail(
      'pump() watchdog fired during phase "$_e131Phase": the engine never '
      'delivered the requested frame (frame pipeline stalled)',
    );
  }
}

Future<void> _pumpFrames(
  WidgetTester tester, {
  int count = 8,
  Duration step = const Duration(milliseconds: 50),
}) async {
  for (var i = 0; i < count; i++) {
    await _guardedPump(tester, step);
  }
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 45),
  Duration step = const Duration(milliseconds: 100),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await _guardedPump(tester, step);
    if (condition()) return;
  }
  await _guardedPump(tester, step);
}

List<File> _listTempM4aFiles(Directory storageRoot) {
  final tempCache = Directory(
    '${storageRoot.path}${Platform.pathSeparator}TempCache',
  );
  if (!tempCache.existsSync()) return const <File>[];
  return tempCache
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.toLowerCase().endsWith('.m4a'))
      .toList(growable: false);
}

Future<void> _verifyM4aPlayableWithRealMediaKit(File m4aFile) async {
  if (Platform.isIOS) {
    const audioChannel = MethodChannel('app.echospeak/audio_session');
    try {
      final route = await audioChannel.invokeMethod<Object?>(
        'configurePlaybackA2dp',
      );
      final devices = await audioChannel.invokeMethod<Object?>(
        'listAudioDevices',
      );
      // ignore: avoid_print
      print(
        '[E131_REAL_AUDIO_GATE] ios_audio_session '
        'route=$route devices=$devices',
      );
    } catch (e) {
      // ignore: avoid_print
      print('[E131_REAL_AUDIO_GATE] ios_audio_session_error=$e');
    }
  }
  final player = Player(
    configuration: const PlayerConfiguration(logLevel: MPVLogLevel.v),
  );
  String? playbackError;
  final aoLogs = <String>[];
  final errSub = player.stream.error.listen((err) {
    if (err.trim().isNotEmpty) {
      playbackError = err;
    }
  });
  final logSub = player.stream.log.listen((entry) {
    final p = entry.prefix;
    final l = entry.level;
    final interesting = p.startsWith('ao') ||
        p == 'cplayer' ||
        p == 'ad' ||
        l == 'error' ||
        l == 'fatal' ||
        l == 'warn';
    if (interesting && aoLogs.length < 80) {
      aoLogs.add('$p/$l:${entry.text.trim()}');
    }
  });
  try {
    await player.open(Media(m4aFile.path), play: true);
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (player.state.duration.inMilliseconds <= 0 &&
        playbackError == null &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    if (playbackError != null &&
        playbackError!.contains('Could not open/initialize audio device')) {
      // ignore: avoid_print
      print(
        '[E131_REAL_AUDIO_GATE] status=ENV_BLOCKED '
        'reason=audio_device_unavailable '
        'platform=${Platform.operatingSystem} '
        'durationMs=${player.state.duration.inMilliseconds} '
        'error=$playbackError',
      );
    }
    if (playbackError != null) {
      // ignore: avoid_print
      print('[E131_REAL_AUDIO_GATE] mpv_logs=${aoLogs.join(" | ")}');
    }
    expect(
      playbackError,
      isNull,
      reason: 'CAS M4A playback reported error: $playbackError',
    );
    expect(
      player.state.duration.inMilliseconds,
      greaterThan(500),
      reason: 'CAS M4A duration should reflect extracted clip length',
    );
    // Prove real audible output, not just demux: playback position must
    // advance while mpv has an active (non-null) audio output driver.
    final posDeadline = DateTime.now().add(const Duration(seconds: 10));
    while (player.state.position.inMilliseconds < 600 &&
        playbackError == null &&
        DateTime.now().isBefore(posDeadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    var currentAo = '';
    var audioDevice = '';
    final platform = player.platform;
    if (platform is NativePlayer) {
      currentAo = (await platform.getProperty('current-ao')).trim();
      audioDevice = (await platform.getProperty('audio-device')).trim();
    }
    // ignore: avoid_print
    print(
      '[E131_REAL_AUDIO_GATE] probe platform=${Platform.operatingSystem} '
      'currentAo=$currentAo audioDevice=$audioDevice '
      'positionMs=${player.state.position.inMilliseconds} '
      'durationMs=${player.state.duration.inMilliseconds} '
      'error=$playbackError',
    );
    if (playbackError != null ||
        currentAo.isEmpty ||
        currentAo == 'null' ||
        player.state.position.inMilliseconds < 600) {
      // ignore: avoid_print
      print('[E131_REAL_AUDIO_GATE] mpv_logs=${aoLogs.join(" | ")}');
    }
    expect(
      playbackError,
      isNull,
      reason: 'CAS M4A playback reported error: $playbackError',
    );
    expect(
      currentAo,
      allOf(isNotEmpty, isNot('null')),
      reason: 'mpv must have a real audio output driver (no ao=null)',
    );
    expect(
      player.state.position.inMilliseconds,
      greaterThanOrEqualTo(600),
      reason: 'CAS M4A playback position must advance through real audio out',
    );
    await player.stop();
  } finally {
    await logSub.cancel();
    await errSub.cancel();
    await player.dispose();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  Directory? sharedStorageRoot;
  File? persistedCasM4aFile;

  tearDownAll(() async {
    final dir = sharedStorageRoot;
    if (dir != null) {
      try {
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      } catch (_) {}
    }
  });

  testWidgets(
    '#131 real-runtime E2E: local + SMB (+proxy rebind) + WebDAV non-zero UI clip save, cold restart, failure & cancel',
    (tester) async {
      expect(
        _testMkvPath.isNotEmpty || _testMkvUrl.isNotEmpty,
        isTrue,
        reason: 'Pass --dart-define=ECHO_TEST_MKV=/path/to/file.mkv or '
            '--dart-define=ECHO_TEST_MKV_URL=http://127.0.0.1:<port>/file.mkv',
      );

      final sourceBytes = await _loadSourceBytes();
      expect(sourceBytes.length, greaterThan(4096));

      final storageRoot =
          await Directory.systemTemp.createTemp('echo_131_e2e_store_');
      sharedStorageRoot = storageRoot;
      final localMkvFile = File(
        '${storageRoot.path}${Platform.pathSeparator}local_fixture.mkv',
      );
      await localMkvFile.writeAsBytes(sourceBytes, flush: true);

      final webdav = await _startMockWebDavServer(sourceBytes);
      addTearDown(() async {
        await webdav.server.close(force: true);
      });

      final hostOs = Platform.isIOS
          ? HostOperatingSystem.ios
          : HostOperatingSystem.windows;

      final root = await bootstrapEchoCompositionRoot(
        dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        storageRoot: storageRoot,
        hostOs: hostOs,
        hostFormFactor: DeviceFormFactor.phone,
        animateDictationBreathing: false,
      );
      var rootDisposed = false;
      addTearDown(() async {
        if (!rootDisposed) {
          await root.dispose();
        }
      });

      final localMedia = (await root.bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Local NonZero Fixture',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: localMkvFile.path,
          durationMs: _mediaDurationMs,
        ),
      ))
          .valueOrNull!;

      final smbMedia = (await root.bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        const NewMediaItemRequest(
          mediaType: 'video',
          title: 'Shameless.US.S01E01.2011.1080p.Blu-Ray.x264.mkv',
          sourceScheme: MediaSourceScheme.smb,
          sourceUri: 'smb://nas.local/media/shameless.mkv',
          durationMs: _mediaDurationMs,
        ),
      ))
          .valueOrNull!;

      final webdavMedia = (await root.bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'WebDAV NonZero Fixture',
          sourceScheme: MediaSourceScheme.webdav,
          sourceUri: webdav.validUrl.toString(),
          durationMs: _mediaDurationMs,
        ),
      ))
          .valueOrNull!;

      final streamProxy = root.container.read(localVfsStreamProxyProvider);
      final smbAdapter = _BytesVfsAdapter(sourceBytes);
      final smbProxyUri = await streamProxy.register(
        smbAdapter,
        '/shameless.mkv',
        fileName: 'shameless.mkv',
      );

      final viewInsetsBottom = ValueNotifier<double>(0.0);
      addTearDown(viewInsetsBottom.dispose);
      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);

      Future<void> mountAndDriveUiClipSave({
        required PlayerLaunchRequest request,
        required String expectedTitle,
        String? overrideModalTitle,
        bool expectSuccess = true,
        bool cancelInFlight = false,
        VoidCallback? beforeTapConfirm,
      }) async {
        viewInsetsBottom.value = 0.0;
        _e131Phase = 'mount(${request.sourceScheme}:$expectedTitle)';

        const phoneViewport = Size(393, 660);
        await tester
            .pumpWidget(
          UncontrolledProviderScope(
            container: root.container,
            child: EchoDeviceClassScope(
              deviceClass: _phonePortrait,
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: phoneViewport.width,
                  height: phoneViewport.height,
                  child: ValueListenableBuilder<double>(
                    valueListenable: viewInsetsBottom,
                    builder: (context, kbHeight, _) {
                      return MediaQuery(
                        data: MediaQueryData(
                          size: phoneViewport,
                          padding: const EdgeInsets.only(top: 24, bottom: 34),
                          viewPadding:
                              const EdgeInsets.only(top: 24, bottom: 34),
                          viewInsets: EdgeInsets.only(bottom: kbHeight),
                        ),
                        child: MaterialApp(
                          theme: buildEchoTheme(tokens, Brightness.light),
                          home: Scaffold(
                            body: SafeArea(
                              bottom: false,
                              child: IntensivePlayerView(
                                key: ValueKey<String>(
                                  'player_${request.mediaId}_${expectedTitle.hashCode}',
                                ),
                                request: request,
                                onBack: () {},
                              ),
                            ),
                            bottomNavigationBar: const SizedBox(height: 52),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ).timeout(_pumpWatchdogBudget);
        await _pumpFrames(tester, count: 10);

        // Open clipper panel.
        final toggleFinder =
            find.byKey(const ValueKey<String>('player_clipper_toggle_btn'));
        await _pumpUntil(
          tester,
          () => toggleFinder.evaluate().isNotEmpty,
          timeout: const Duration(seconds: 10),
        );
        await tester.ensureVisible(toggleFinder);
        await tester.tap(toggleFinder);
        await _pumpUntil(
          tester,
          () => find
              .byKey(const ValueKey<String>('magnetic_clipper_panel'))
              .evaluate()
              .isNotEmpty,
          timeout: const Duration(seconds: 10),
        );
        await _pumpFrames(tester, count: 6);
        expect(
          find.byKey(const ValueKey<String>('magnetic_clipper_panel')),
          findsOneWidget,
        );
        // ignore: avoid_print
        print('[E131]   -> clipper_opened (${request.sourceScheme})');
        _e131Phase =
            'clipper_open(${request.sourceScheme}:$expectedTitle)';

        // Tap "保存切片" -> modal opens.
        final saveBtnFinder =
            find.byKey(const ValueKey<String>('clipper_save_btn'));
        await tester.ensureVisible(saveBtnFinder);
        await tester.tap(saveBtnFinder);
        await _pumpUntil(
          tester,
          () => find
              .byKey(const ValueKey<String>('trim_save_modal'))
              .evaluate()
              .isNotEmpty,
          timeout: const Duration(seconds: 10),
        );
        await _pumpFrames(tester, count: 6);
        expect(
          find.byKey(const ValueKey<String>('trim_save_modal')),
          findsOneWidget,
        );
        // ignore: avoid_print
        print('[E131]   -> modal_opened (${request.sourceScheme})');
        _e131Phase =
            'modal_open(${request.sourceScheme}:$expectedTitle)';

        // Simulate iPhone keyboard sliding up -> triggers _PhonePortraitLayout
        // canPinBottom flip (exact #131 trigger!).
        viewInsetsBottom.value = 336.0;
        await _pumpFrames(tester, count: 6);

        if (overrideModalTitle != null) {
          await tester.enterText(
            find.byKey(const ValueKey<String>('trim_name_input')),
            overrideModalTitle,
          );
          await _pumpFrames(tester, count: 4);
        }

        beforeTapConfirm?.call();

        // Tap "保存".
        await tester.tap(
          find.byKey(const ValueKey<String>('trim_confirm_btn')),
        );
        await _guardedPump(tester, const Duration(milliseconds: 50));
        // ignore: avoid_print
        print('[E131]   -> confirm_tapped (${request.sourceScheme})');
        _e131Phase =
            'extraction_in_flight(${request.sourceScheme}:$expectedTitle)';

        // Simulate iPhone keyboard sliding down while extraction is in flight.
        viewInsetsBottom.value = 0.0;
        await _pumpFrames(tester, count: 4);

        if (cancelInFlight) {
          expect(
            find.byKey(const ValueKey<String>('trim_save_modal')),
            findsOneWidget,
          );
          await tester.tap(
            find.byKey(const ValueKey<String>('trim_cancel_btn')),
          );
          await _pumpUntil(
            tester,
            () => find
                .byKey(const ValueKey<String>('trim_save_modal'))
                .evaluate()
                .isEmpty,
            timeout: const Duration(seconds: 5),
          );
          expect(
            find.byKey(const ValueKey<String>('trim_save_modal')),
            findsNothing,
          );
          return;
        }

        if (expectSuccess) {
          await _pumpUntil(
            tester,
            () => find
                .byKey(const ValueKey<String>('trim_save_modal'))
                .evaluate()
                .isEmpty,
            timeout: const Duration(seconds: 45),
          );
          expect(
            find.byKey(const ValueKey<String>('clipper_status_text')),
            findsNothing,
            reason: 'Expected clip save to succeed without modal error text',
          );
          expect(
            find.byKey(const ValueKey<String>('trim_save_modal')),
            findsNothing,
          );
          // ignore: avoid_print
          print('[E131]   -> save_done (${request.sourceScheme})');
          _e131Phase = 'post_save';
        } else {
          await _pumpUntil(
            tester,
            () => find
                .byKey(const ValueKey<String>('clipper_status_text'))
                .evaluate()
                .isNotEmpty,
            timeout: const Duration(seconds: 30),
          );
          final errText = tester
              .widget<Text>(
                find.byKey(const ValueKey<String>('clipper_status_text')),
              )
              .data!;
          expect(errText, isNot('保存切片失败，请重试'));
          expect(errText, isNotEmpty);
          // Dismiss error modal cleanly.
          await tester.tap(
            find.byKey(const ValueKey<String>('trim_cancel_btn')),
          );
          await _pumpUntil(
            tester,
            () => find
                .byKey(const ValueKey<String>('trim_save_modal'))
                .evaluate()
                .isEmpty,
            timeout: const Duration(seconds: 5),
          );
        }
      }

      // 1. LOCAL FILE non-zero clip save via real UI.
      // ignore: avoid_print
      print('[E131] Step 1: Local non-zero UI clip save');
      await mountAndDriveUiClipSave(
        request: PlayerLaunchRequest(
          mediaId: localMedia.id,
          title: localMedia.title,
          sourceScheme: 'local',
          sourceUri: localMkvFile.path,
          initialPositionMs: _clipStartMs,
          cues: const <PlayerCueItem>[
            PlayerCueItem(
              index: 0,
              startMs: _clipStartMs,
              endMs: _clipEndMs,
              text: "Local: You're your own worst enemy, you two.",
              translation: '本地：人说坏事连三件',
            ),
          ],
        ),
        expectedTitle: "Local: You're your own worst enemy, you two.",
      );

      // 2. SMB LOOPBACK PROXY non-zero clip save via real UI.
      // ignore: avoid_print
      print('[E131] Step 2: SMB loopback non-zero UI clip save');
      await mountAndDriveUiClipSave(
        request: PlayerLaunchRequest(
          mediaId: smbMedia.id,
          title: smbMedia.title,
          sourceScheme: 'smb',
          sourceUri: smbProxyUri.toString(),
          initialPositionMs: _clipStartMs,
          cues: const <PlayerCueItem>[
            PlayerCueItem(
              index: 0,
              startMs: _clipStartMs,
              endMs: _clipEndMs,
              text: "SMB: You're your own worst enemy, you two.",
              translation: 'SMB：人说坏事连三件',
            ),
          ],
        ),
        expectedTitle: "SMB: You're your own worst enemy, you two.",
      );
      expect(smbAdapter.rangeRequests, greaterThan(0));

      // 2b. SMB LOOPBACK PROXY FORCED REBIND -> stale URI must auto-refresh!
      // ignore: avoid_print
      print('[E131] Step 2b: SMB forced proxy rebind recovery');
      final rebound = await streamProxy.rebind(force: true);
      expect(rebound, isTrue);
      await mountAndDriveUiClipSave(
        request: PlayerLaunchRequest(
          mediaId: smbMedia.id,
          title: smbMedia.title,
          sourceScheme: 'smb',
          sourceUri: smbProxyUri.toString(), // intentionally pre-rebind stale URI!
          initialPositionMs: _clipStartMs,
          cues: const <PlayerCueItem>[
            PlayerCueItem(
              index: 0,
              startMs: _clipStartMs,
              endMs: _clipEndMs,
              text: 'SMB Rebound Recovery Clip',
              translation: 'SMB 代理重建后保存成功',
            ),
          ],
        ),
        expectedTitle: 'SMB Rebound Recovery Clip',
        overrideModalTitle: 'SMB Rebound Recovery Clip',
      );

      // 3. WEBDAV HTTP WITH BASIC AUTH non-zero clip save via real UI.
      // ignore: avoid_print
      print('[E131] Step 3: WebDAV Basic-Auth non-zero UI clip save');
      await mountAndDriveUiClipSave(
        request: PlayerLaunchRequest(
          mediaId: webdavMedia.id,
          title: webdavMedia.title,
          sourceScheme: 'webdav',
          sourceUri: webdav.validUrl.toString(),
          httpHeaders: webdav.authHeaders,
          initialPositionMs: _clipStartMs,
          cues: const <PlayerCueItem>[
            PlayerCueItem(
              index: 0,
              startMs: _clipStartMs,
              endMs: _clipEndMs,
              text: 'WebDAV Auth NonZero Clip',
              translation: 'WebDAV 鉴权切片',
            ),
          ],
        ),
        expectedTitle: 'WebDAV Auth NonZero Clip',
      );

      // Verify 4 clips persisted, CAS files valid, clip list & flashcards populated.
      // ignore: avoid_print
      print('[E131] Step 3b: Verify DB, CAS file, clip list, flashcard & playback');
      final clipsBefore =
          (await root.bundle.learningRecords.listClips(StudyLibraryId.en))
              .valueOrNull!;
      final cardsBefore =
          (await root.bundle.learningRecords.listFlashcards(StudyLibraryId.en))
              .valueOrNull!;
      expect(clipsBefore, hasLength(4));
      expect(cardsBefore, hasLength(4));

      final smbDetail = (await root.bundle
              .libraryDataFor(StudyLibraryId.en)
              .loadMediaDetail(smbMedia.id))
          .valueOrNull!;
      expect(smbDetail.clips, hasLength(2));
      expect(
        (await root.bundle.learningRecords
                .listClips(StudyLibraryId.en, mediaId: smbMedia.id))
            .valueOrNull,
        hasLength(2),
      );

      final firstClip = clipsBefore.first;
      final blobRow = (await root.bundle.assetLedger.getAssetBlob(
        StudyLibraryId.en,
        firstClip.audioBlobHash,
      ))
          .valueOrNull!;
      final casFile = root.bundle.paths.resolveRelativeFile(blobRow.localRelPath);
      expect(casFile.existsSync(), isTrue);
      final casBytes = casFile.readAsBytesSync();
      expect(Mp4ContainerHeader.isValidFtypHeader(casBytes), isTrue);
      final actualSha = sha256.convert(casBytes).toString();
      expect(actualSha, blobRow.sha256);
      expect(casBytes.length, blobRow.byteSize);

      // 4. FAILURE CASE (WebDAV 404): real error classified, zero orphan assets/rows.
      // ignore: avoid_print
      print('[E131] Step 4: Failure case (WebDAV 404)');
      await mountAndDriveUiClipSave(
        request: PlayerLaunchRequest(
          mediaId: webdavMedia.id,
          title: webdavMedia.title,
          sourceScheme: 'webdav',
          sourceUri: webdav.missingUrl.toString(),
          httpHeaders: webdav.authHeaders,
          initialPositionMs: _clipStartMs,
          cues: const <PlayerCueItem>[
            PlayerCueItem(
              index: 0,
              startMs: _clipStartMs,
              endMs: _clipEndMs,
              text: 'Should Fail 404',
            ),
          ],
        ),
        expectedTitle: 'Should Fail 404',
        expectSuccess: false,
      );

      expect(
        (await root.bundle.learningRecords.listClips(StudyLibraryId.en))
            .valueOrNull,
        hasLength(4),
      );
      expect(
        (await root.bundle.learningRecords.listFlashcards(StudyLibraryId.en))
            .valueOrNull,
        hasLength(4),
      );
      expect(_listTempM4aFiles(storageRoot), isEmpty);

      // 5. CANCEL CASE (stalled WebDAV stream): cancel mid-flight -> zero orphan files/rows.
      // ignore: avoid_print
      print('[E131] Step 5: Cancel in-flight case');
      await mountAndDriveUiClipSave(
        request: PlayerLaunchRequest(
          mediaId: webdavMedia.id,
          title: webdavMedia.title,
          sourceScheme: 'webdav',
          sourceUri: webdav.validUrl.toString(),
          httpHeaders: webdav.authHeaders,
          initialPositionMs: _clipStartMs,
          cues: const <PlayerCueItem>[
            PlayerCueItem(
              index: 0,
              startMs: _clipStartMs,
              endMs: _clipEndMs,
              text: 'Should Cancel Cleanly',
            ),
          ],
        ),
        expectedTitle: 'Should Cancel Cleanly',
        cancelInFlight: true,
        beforeTapConfirm: () => webdav.setStall(true),
      );
      webdav.releaseStalled();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(
        (await root.bundle.learningRecords.listClips(StudyLibraryId.en))
            .valueOrNull,
        hasLength(4),
      );
      expect(
        (await root.bundle.learningRecords.listFlashcards(StudyLibraryId.en))
            .valueOrNull,
        hasLength(4),
      );
      expect(_listTempM4aFiles(storageRoot), isEmpty);

      // 6. COLD RESTART PERSISTENCE READBACK.
      // ignore: avoid_print
      print('[E131] Step 6: Cold restart readback');
      _e131Phase = 'cold_restart_unmount';
      await tester
          .pumpWidget(const SizedBox.shrink())
          .timeout(_pumpWatchdogBudget);
      await _pumpFrames(tester, count: 6);
      await root.dispose();
      rootDisposed = true;

      final restarted = await bootstrapEchoCompositionRoot(
        dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        storageRoot: storageRoot,
        hostOs: hostOs,
        hostFormFactor: DeviceFormFactor.phone,
        animateDictationBreathing: false,
      );
      addTearDown(restarted.dispose);

      final clipsAfter =
          (await restarted.bundle.learningRecords.listClips(StudyLibraryId.en))
              .valueOrNull!;
      final cardsAfter = (await restarted.bundle.learningRecords
              .listFlashcards(StudyLibraryId.en))
          .valueOrNull!;
      expect(clipsAfter, hasLength(4));
      expect(cardsAfter, hasLength(4));
      expect(
        clipsAfter.map((c) => c.title).toSet(),
        containsAll(<String>[
          "Local: You're your own worst enemy, you two.",
          "SMB: You're your own worst enemy, you two.",
          'SMB Rebound Recovery Clip',
          'WebDAV Auth NonZero Clip',
        ]),
      );

      final restartedDetail = (await restarted.bundle
              .libraryDataFor(StudyLibraryId.en)
              .loadMediaDetail(smbMedia.id))
          .valueOrNull!;
      expect(restartedDetail.clips, hasLength(2));

      final persistedFile =
          restarted.bundle.paths.resolveRelativeFile(blobRow.localRelPath);
      expect(persistedFile.existsSync(), isTrue);
      expect(
        sha256.convert(persistedFile.readAsBytesSync()).toString(),
        actualSha,
      );
      persistedCasM4aFile = persistedFile;

      // Emit real structured evidence line to test stdout.
      // ignore: avoid_print
      print(
        'E131_E2E_EVIDENCE platform=${Platform.operatingSystem} '
        'clips=${clipsAfter.length} cards=${cardsAfter.length} '
        'range=$_clipStartMs..${_clipEndMs}ms '
        'casPath=${persistedFile.path} bytes=${casBytes.length} sha256=$actualSha',
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  testWidgets(
    '#131 real-audio playback gate (default real audio output, fail-loud, no ao=null)',
    (tester) async {
      final persistedFile = persistedCasM4aFile;
      expect(
        persistedFile,
        isNotNull,
        reason: 'Persisted CAS M4A file from Steps 1-6 must exist for real-audio playback gate',
      );
      expect(persistedFile!.existsSync(), isTrue);
      await _verifyM4aPlayableWithRealMediaKit(persistedFile);
      // ignore: avoid_print
      print(
        '[E131_REAL_AUDIO_GATE] status=PASS '
        'platform=${Platform.operatingSystem} '
        'casPath=${persistedFile.path}',
      );
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );

  testWidgets(
    '#131 [DIAG-ONLY, NOT media_kit PASS] iOS native AVAudioPlayer real-time playback & PCM sample readback on persisted CAS M4A',
    (tester) async {
      if (!Platform.isIOS) return;
      final persistedFile = persistedCasM4aFile;
      expect(
        persistedFile,
        isNotNull,
        reason: 'Persisted CAS M4A file from Steps 1-6 must exist for DIAG-ONLY AVAudioPlayer probe',
      );
      expect(persistedFile!.existsSync(), isTrue);

      const diagChannel = MethodChannel('app.echospeak/e131_diag_avplayer');
      final raw = await diagChannel.invokeMapMethod<String, Object?>(
        'probeCasM4a',
        <String, Object?>{'path': persistedFile.path},
      );
      expect(raw, isNotNull, reason: 'AVAudioPlayer diag channel returned null');
      final res = raw!;

      final started = res['started'] as bool? ?? false;
      final wasPlaying = res['wasPlaying'] as bool? ?? false;
      final durationMs = (res['durationMs'] as num?)?.toInt() ?? 0;
      final startTimeMs = (res['startTimeMs'] as num?)?.toInt() ?? 0;
      final endTimeMs = (res['endTimeMs'] as num?)?.toInt() ?? 0;
      final maxAvgDb = (res['maxAvgDb'] as num?)?.toDouble() ?? -160.0;
      final maxPeakDb = (res['maxPeakDb'] as num?)?.toDouble() ?? -160.0;
      final timelineMs = res['timelineMs'];
      final routeOutputs = res['routeOutputs'];
      final sampleRate = (res['sampleRate'] as num?)?.toDouble() ?? 0.0;
      final channels = (res['channels'] as num?)?.toInt() ?? 0;
      final frameCount = (res['frameCount'] as num?)?.toInt() ?? 0;
      final decodedDurationMs = (res['decodedDurationMs'] as num?)?.toInt() ?? 0;
      final rms = (res['rms'] as num?)?.toDouble() ?? 0.0;
      final peakAbs = (res['peakAbs'] as num?)?.toDouble() ?? 0.0;
      final nonZeroSamples = (res['nonZeroSamples'] as num?)?.toInt() ?? 0;
      final estFreqHz = (res['estFreqHz'] as num?)?.toDouble() ?? 0.0;
      final sampleReadback = res['sampleReadback'];

      // ignore: avoid_print
      print(
        '[E131_AVPLAYER_DIAG_ONLY] NOT_MEDIA_KIT_PASS=true '
        'casPath=${persistedFile.path} '
        'started=$started wasPlaying=$wasPlaying '
        'durationMs=$durationMs startTimeMs=$startTimeMs endTimeMs=$endTimeMs '
        'maxAvgDb=$maxAvgDb maxPeakDb=$maxPeakDb '
        'timelineMs=$timelineMs routeOutputs=$routeOutputs '
        'sampleRate=$sampleRate channels=$channels frameCount=$frameCount '
        'decodedDurationMs=$decodedDurationMs rms=$rms peakAbs=$peakAbs '
        'nonZeroSamples=$nonZeroSamples estFreqHz=$estFreqHz '
        'sampleReadback=$sampleReadback',
      );

      expect(started, isTrue, reason: 'AVAudioPlayer.play() must return true');
      expect(wasPlaying, isTrue, reason: 'AVAudioPlayer must report isPlaying');
      expect(durationMs, greaterThan(500));
      expect(
        endTimeMs - startTimeMs,
        greaterThanOrEqualTo(600),
        reason: 'AVAudioPlayer currentTime must advance >= 600ms in real time',
      );
      expect(
        maxPeakDb,
        greaterThan(-60.0),
        reason: 'AVAudioPlayer live metering must confirm non-silent playback',
      );
      expect(frameCount, greaterThan(20000));
      expect(rms, greaterThan(0.005), reason: 'Decoded PCM RMS must be non-silent');
      expect(peakAbs, greaterThan(0.01), reason: 'Decoded PCM peak must be non-silent');
      expect(nonZeroSamples, greaterThan(10000));
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );
}
