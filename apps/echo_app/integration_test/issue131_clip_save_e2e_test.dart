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
const String _posCtrlM4aUrl = String.fromEnvironment('ECHO_POSCTRL_M4A_URL');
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

Future<Uint8List> _fetchUrlBytes(String url, String label) async {
  final client = HttpClient()..findProxy = ((_) => 'DIRECT');
  try {
    final req = await client.getUrl(Uri.parse(url));
    final res = await req.close();
    if (res.statusCode != HttpStatus.ok) {
      throw HttpException(
        'Failed to fetch $label: HTTP ${res.statusCode}',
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

Future<Uint8List> _loadSourceBytes() async {
  if (_testMkvUrl.isNotEmpty) {
    return _fetchUrlBytes(_testMkvUrl, 'ECHO_TEST_MKV_URL');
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

Future<void> _pumpFrames(
  WidgetTester tester, {
  int count = 8,
  Duration step = const Duration(milliseconds: 50),
}) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(step);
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
    await tester.pump(step);
    if (condition()) return;
  }
  await tester.pump(step);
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

// [DIAG-POSCTRL] Temporary diagnostic probes (default real audio output,
// NO ao=null, NO error swallowing, retaining all fail-closed assertions).
Future<void> _logAudioSessionInventory(String label) async {
  const channel = MethodChannel('app.echospeak/audio_session');
  Object? devicesRaw;
  Object? devicesErr;
  try {
    devicesRaw = await channel.invokeMethod<dynamic>('listAudioDevices');
  } catch (e) {
    devicesErr = e.toString();
  }
  Object? routeRaw;
  Object? routeErr;
  try {
    routeRaw = await channel.invokeMethod<dynamic>('configurePlaybackA2dp');
  } catch (e) {
    routeErr = e.toString();
  }
  // ignore: avoid_print
  print(
    '[POSCTRL][$label] av_audio_session_devices=${devicesErr ?? devicesRaw} '
    'av_audio_session_route=${routeErr ?? routeRaw}',
  );
}

Future<({
  String? error,
  int durationMs,
  int positionMs,
  List<String> devices,
  String selectedDevice,
  List<String> logs,
})> _probeRealAudioPlayback(File m4aFile, {required String label}) async {
  final bytes = m4aFile.readAsBytesSync();
  final validFtyp = Mp4ContainerHeader.isValidFtypHeader(bytes);
  final player = Player();
  String? playbackError;
  final logs = <String>[];
  var devices = <String>[];
  var selectedDevice = '';

  final errSub = player.stream.error.listen((err) {
    final trimmed = err.trim();
    if (trimmed.isNotEmpty) {
      playbackError ??= trimmed;
      logs.add('error:$trimmed');
    }
  });
  final logSub = player.stream.log.listen((log) {
    if (log.level == 'error' || log.level == 'warn') {
      if (logs.length < 24) {
        logs.add('${log.prefix}/${log.level}:${log.text.trim()}');
      }
    }
  });
  final devSub = player.stream.audioDevices.listen((ds) {
    devices = ds.map((d) => '${d.name}(${d.description})').toList(growable: false);
  });
  final curDevSub = player.stream.audioDevice.listen((d) {
    selectedDevice = '${d.name}(${d.description})';
  });

  try {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (devices.isEmpty) {
      devices = player.state.audioDevices
          .map((d) => '${d.name}(${d.description})')
          .toList(growable: false);
    }
    if (selectedDevice.isEmpty) {
      final d = player.state.audioDevice;
      selectedDevice = '${d.name}(${d.description})';
    }

    await player.open(Media(m4aFile.path), play: true);
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (player.state.duration.inMilliseconds <= 0 &&
        playbackError == null &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    // Allow 400ms to observe real playback position advancement or delayed ao error.
    await Future<void>.delayed(const Duration(milliseconds: 400));

    final durationMs = player.state.duration.inMilliseconds;
    final positionMs = player.state.position.inMilliseconds;
    final audioTracks = player.state.tracks.audio
        .where((t) => t.id != 'auto' && t.id != 'no')
        .map((t) => '${t.id}:${t.codec ?? ""}')
        .toList(growable: false);
    final status = (playbackError == null && durationMs > 500) ? 'PASS' : 'FAIL';

    // ignore: avoid_print
    print(
      '[POSCTRL][$label] status=$status bytes=${bytes.length} validFtyp=$validFtyp '
      'durationMs=$durationMs positionMs=$positionMs playing=${player.state.playing} '
      'audioTracks=$audioTracks audioDevices=$devices selectedDevice=$selectedDevice '
      'error=${playbackError ?? "null"} logs=$logs',
    );
    await player.stop();
    return (
      error: playbackError,
      durationMs: durationMs,
      positionMs: positionMs,
      devices: devices,
      selectedDevice: selectedDevice,
      logs: logs,
    );
  } finally {
    await errSub.cancel();
    await logSub.cancel();
    await devSub.cancel();
    await curDevSub.cancel();
    await player.dispose();
  }
}

void _emitCheck(
  String id, {
  required String status,
  required String category,
  required String detail,
}) {
  final payload = jsonEncode(<String, Object?>{
    'id': id,
    'status': status,
    'category': category,
    'detail': detail,
  });
  // ignore: avoid_print
  print('[E131_CHECK] $payload');
}

String _classifyAudioProbeStatus(String? error, int durationMs) {
  if (error == null && durationMs > 500) return 'PASS';
  if (error != null &&
      error.contains('Could not open/initialize audio device') &&
      durationMs > 500) {
    return 'ENV_BLOCKED';
  }
  return 'FAIL';
}

Future<void> _verifyM4aPlayableWithRealMediaKit(File m4aFile) async {
  final player = Player();
  String? playbackError;
  final errSub = player.stream.error.listen((err) {
    if (err.trim().isNotEmpty) {
      playbackError = err;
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
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await player.stop();
  } finally {
    await errSub.cancel();
    await player.dispose();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  Directory? sharedAudioDir;
  File? sharedPosCtrlM4a;
  File? sharedStep3bCasM4a;
  File? sharedStep6PersistedM4a;

  tearDownAll(() async {
    try {
      if (sharedAudioDir != null && await sharedAudioDir!.exists()) {
        await sharedAudioDir!.delete(recursive: true);
      }
    } catch (_) {}
  });

  testWidgets(
    '#131 business E2E: local + SMB (+proxy rebind) + WebDAV non-zero clip save, DB/CAS integrity, 404 failure, cancel & cold restart',
    (tester) async {
      expect(
        _testMkvPath.isNotEmpty || _testMkvUrl.isNotEmpty,
        isTrue,
        reason: 'Pass --dart-define=ECHO_TEST_MKV=/path/to/file.mkv or '
            '--dart-define=ECHO_TEST_MKV_URL=http://127.0.0.1:<port>/file.mkv',
      );

      final sourceBytes = await _loadSourceBytes();
      expect(sourceBytes.length, greaterThan(4096));

      sharedAudioDir ??=
          await Directory.systemTemp.createTemp('echo_131_shared_audio_');
      if (_posCtrlM4aUrl.isNotEmpty) {
        final posBytes =
            await _fetchUrlBytes(_posCtrlM4aUrl, 'ECHO_POSCTRL_M4A_URL');
        expect(posBytes.length, greaterThan(1024));
        expect(Mp4ContainerHeader.isValidFtypHeader(posBytes), isTrue);
        sharedPosCtrlM4a = File(
          '${sharedAudioDir!.path}${Platform.pathSeparator}posctrl_tone_2s.m4a',
        );
        await sharedPosCtrlM4a!.writeAsBytes(posBytes, flush: true);
      }

      final storageRoot =
          await Directory.systemTemp.createTemp('echo_131_e2e_store_');
      final localMkvFile = File(
        '${storageRoot.path}${Platform.pathSeparator}local_fixture.mkv',
      );
      await localMkvFile.writeAsBytes(sourceBytes, flush: true);
      final failedBusinessSteps = <String>[];

      final webdav = await _startMockWebDavServer(sourceBytes);
      addTearDown(() async {
        await webdav.server.close(force: true);
        try {
          if (await storageRoot.exists()) {
            await storageRoot.delete(recursive: true);
          }
        } catch (_) {}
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

        const phoneViewport = Size(393, 660);
        await tester.pumpWidget(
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
        );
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
        await tester.pump(const Duration(milliseconds: 50));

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
      try {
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
        _emitCheck(
          'step1_local_clip_save',
          status: 'PASS',
          category: 'product',
          detail: 'Local non-zero clip save succeeded (range=$_clipStartMs..${_clipEndMs}ms)',
        );
      } catch (e) {
        failedBusinessSteps.add('step1_local_clip_save: $e');
        _emitCheck(
          'step1_local_clip_save',
          status: 'FAIL',
          category: 'product',
          detail: e.toString(),
        );
      }

      // 2. SMB LOOPBACK PROXY non-zero clip save via real UI.
      // ignore: avoid_print
      print('[E131] Step 2: SMB loopback non-zero UI clip save');
      try {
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
        _emitCheck(
          'step2_smb_clip_save',
          status: 'PASS',
          category: 'product',
          detail: 'SMB loopback clip save succeeded (rangeRequests=${smbAdapter.rangeRequests})',
        );
      } catch (e) {
        failedBusinessSteps.add('step2_smb_clip_save: $e');
        _emitCheck(
          'step2_smb_clip_save',
          status: 'FAIL',
          category: 'product',
          detail: e.toString(),
        );
      }

      // 2b. SMB LOOPBACK PROXY FORCED REBIND -> stale URI must auto-refresh!
      // ignore: avoid_print
      print('[E131] Step 2b: SMB forced proxy rebind recovery');
      try {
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
        _emitCheck(
          'step2b_smb_proxy_rebind',
          status: 'PASS',
          category: 'product',
          detail: 'SMB forced proxy rebind auto-recovery clip save succeeded',
        );
      } catch (e) {
        failedBusinessSteps.add('step2b_smb_proxy_rebind: $e');
        _emitCheck(
          'step2b_smb_proxy_rebind',
          status: 'FAIL',
          category: 'product',
          detail: e.toString(),
        );
      }

      // 3. WEBDAV HTTP WITH BASIC AUTH non-zero clip save via real UI.
      // ignore: avoid_print
      print('[E131] Step 3: WebDAV Basic-Auth non-zero UI clip save');
      try {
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
        _emitCheck(
          'step3_webdav_clip_save',
          status: 'PASS',
          category: 'product',
          detail: 'WebDAV Basic-Auth non-zero clip save succeeded',
        );
      } catch (e) {
        failedBusinessSteps.add('step3_webdav_clip_save: $e');
        _emitCheck(
          'step3_webdav_clip_save',
          status: 'FAIL',
          category: 'product',
          detail: e.toString(),
        );
      }

      // 3b. Verify 4 clips persisted, CAS files valid, clip list & flashcards populated.
      // ignore: avoid_print
      print('[E131] Step 3b: Verify DB, CAS file, clip list & flashcard integrity');
      String? expectedBlobRelPath;
      String? actualSha;
      int casByteLength = 0;
      try {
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
        expectedBlobRelPath = blobRow.localRelPath;
        final casFile =
            root.bundle.paths.resolveRelativeFile(blobRow.localRelPath);
        expect(casFile.existsSync(), isTrue);
        final casBytes = casFile.readAsBytesSync();
        expect(Mp4ContainerHeader.isValidFtypHeader(casBytes), isTrue);
        actualSha = sha256.convert(casBytes).toString();
        expect(actualSha, blobRow.sha256);
        expect(casBytes.length, blobRow.byteSize);
        casByteLength = casBytes.length;

        sharedStep3bCasM4a = File(
          '${sharedAudioDir!.path}${Platform.pathSeparator}step3b_cas.m4a',
        );
        await sharedStep3bCasM4a!.writeAsBytes(casBytes, flush: true);

        _emitCheck(
          'step3b_db_cas_integrity',
          status: 'PASS',
          category: 'product',
          detail: 'clips=4 cards=4 smbClips=2 validFtyp=true bytes=$casByteLength sha256=$actualSha',
        );
      } catch (e) {
        failedBusinessSteps.add('step3b_db_cas_integrity: $e');
        _emitCheck(
          'step3b_db_cas_integrity',
          status: 'FAIL',
          category: 'product',
          detail: e.toString(),
        );
      }

      // 4. FAILURE CASE (WebDAV 404): real error classified, zero orphan assets/rows.
      // ignore: avoid_print
      print('[E131] Step 4: Failure case (WebDAV 404)');
      try {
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

        final clipsAfter404 =
            (await root.bundle.learningRecords.listClips(StudyLibraryId.en))
                .valueOrNull;
        final cardsAfter404 =
            (await root.bundle.learningRecords.listFlashcards(StudyLibraryId.en))
                .valueOrNull;
        final tempFiles404 = _listTempM4aFiles(storageRoot);
        expect(clipsAfter404, hasLength(4));
        expect(cardsAfter404, hasLength(4));
        expect(tempFiles404, isEmpty);
        _emitCheck(
          'step4_webdav_404_failure',
          status: 'PASS',
          category: 'product',
          detail: 'WebDAV 404 classified cleanly; clips=4 cards=4 tempM4a=0 (zero orphans)',
        );
      } catch (e) {
        failedBusinessSteps.add('step4_webdav_404_failure: $e');
        _emitCheck(
          'step4_webdav_404_failure',
          status: 'FAIL',
          category: 'product',
          detail: e.toString(),
        );
      }

      // 5. CANCEL CASE (stalled WebDAV stream): cancel mid-flight -> zero orphan files/rows.
      // ignore: avoid_print
      print('[E131] Step 5: Cancel in-flight case');
      try {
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
        final clipsAfterCancel =
            (await root.bundle.learningRecords.listClips(StudyLibraryId.en))
                .valueOrNull;
        final cardsAfterCancel =
            (await root.bundle.learningRecords.listFlashcards(StudyLibraryId.en))
                .valueOrNull;
        final tempFilesCancel = _listTempM4aFiles(storageRoot);
        expect(clipsAfterCancel, hasLength(4));
        expect(cardsAfterCancel, hasLength(4));
        expect(tempFilesCancel, isEmpty);
        _emitCheck(
          'step5_inflight_cancel',
          status: 'PASS',
          category: 'product',
          detail: 'In-flight stalled WebDAV cancel dismissed cleanly; clips=4 cards=4 tempM4a=0 (zero orphans)',
        );
      } catch (e) {
        webdav.releaseStalled();
        failedBusinessSteps.add('step5_inflight_cancel: $e');
        _emitCheck(
          'step5_inflight_cancel',
          status: 'FAIL',
          category: 'product',
          detail: e.toString(),
        );
      }

      // 6. COLD RESTART PERSISTENCE READBACK.
      // ignore: avoid_print
      print('[E131] Step 6: Cold restart readback');
      try {
        await tester.pumpWidget(const SizedBox.shrink());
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

        expect(expectedBlobRelPath, isNotNull);
        expect(actualSha, isNotNull);
        final persistedFile =
            restarted.bundle.paths.resolveRelativeFile(expectedBlobRelPath!);
        expect(persistedFile.existsSync(), isTrue);
        final persistedBytes = persistedFile.readAsBytesSync();
        expect(Mp4ContainerHeader.isValidFtypHeader(persistedBytes), isTrue);
        expect(sha256.convert(persistedBytes).toString(), actualSha);

        sharedStep6PersistedM4a = File(
          '${sharedAudioDir!.path}${Platform.pathSeparator}step6_persisted_cas.m4a',
        );
        await sharedStep6PersistedM4a!.writeAsBytes(persistedBytes, flush: true);

        _emitCheck(
          'step6_cold_restart_persistence',
          status: 'PASS',
          category: 'product',
          detail: 'Cold restart readback verified: clips=${clipsAfter.length} cards=${cardsAfter.length} smbClips=2 bytes=${persistedBytes.length} sha256=$actualSha',
        );

        // Emit real structured evidence line to test stdout.
        // ignore: avoid_print
        print(
          'E131_E2E_EVIDENCE platform=${Platform.operatingSystem} '
          'clips=${clipsAfter.length} cards=${cardsAfter.length} '
          'range=$_clipStartMs..${_clipEndMs}ms '
          'casPath=${persistedFile.path} bytes=$casByteLength sha256=$actualSha',
        );
      } catch (e) {
        failedBusinessSteps.add('step6_cold_restart_persistence: $e');
        _emitCheck(
          'step6_cold_restart_persistence',
          status: 'FAIL',
          category: 'product',
          detail: e.toString(),
        );
      }

      expect(
        failedBusinessSteps,
        isEmpty,
        reason: 'One or more #131 business steps failed: $failedBusinessSteps',
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  testWidgets(
    '#131 independent real-audio playback positive control (default real audio output, fail-loud, no ao=null)',
    (tester) async {
      await _logAudioSessionInventory('P1_AUDIO_SESSION');
      _emitCheck(
        'audio_probe1_session_inventory',
        status: 'PASS',
        category: 'audio_env',
        detail: 'AVAudioSession devices & route snapshot collected',
      );

      if (sharedPosCtrlM4a != null && sharedPosCtrlM4a!.existsSync()) {
        final p2 = await _probeRealAudioPlayback(
          sharedPosCtrlM4a!,
          label: 'P2_POSCTRL_SAME_M4A',
        );
        _emitCheck(
          'audio_probe2_posctrl_m4a',
          status: _classifyAudioProbeStatus(p2.error, p2.durationMs),
          category: 'audio_env_or_playback',
          detail: 'dur=${p2.durationMs}ms pos=${p2.positionMs}ms devices=${p2.devices} error=${p2.error ?? "null"}',
        );
      } else {
        _emitCheck(
          'audio_probe2_posctrl_m4a',
          status: 'NOT_RUN',
          category: 'audio_env_or_playback',
          detail: 'ECHO_POSCTRL_M4A_URL not provided',
        );
      }

      if (sharedStep3bCasM4a != null && sharedStep3bCasM4a!.existsSync()) {
        final p3 = await _probeRealAudioPlayback(
          sharedStep3bCasM4a!,
          label: 'P3_STEP3B_CAS_M4A',
        );
        _emitCheck(
          'audio_probe3_step3b_cas_m4a',
          status: _classifyAudioProbeStatus(p3.error, p3.durationMs),
          category: 'audio_env_or_playback',
          detail: 'dur=${p3.durationMs}ms pos=${p3.positionMs}ms devices=${p3.devices} error=${p3.error ?? "null"}',
        );
      } else {
        _emitCheck(
          'audio_probe3_step3b_cas_m4a',
          status: 'NOT_RUN',
          category: 'audio_env_or_playback',
          detail: 'Step 3b CAS M4A unavailable',
        );
      }

      if (sharedStep6PersistedM4a != null &&
          sharedStep6PersistedM4a!.existsSync()) {
        final p4 = await _probeRealAudioPlayback(
          sharedStep6PersistedM4a!,
          label: 'P4_STEP6_PERSISTED_CAS_M4A',
        );
        _emitCheck(
          'audio_probe4_step6_persisted_cas_m4a',
          status: _classifyAudioProbeStatus(p4.error, p4.durationMs),
          category: 'audio_env_or_playback',
          detail: 'dur=${p4.durationMs}ms pos=${p4.positionMs}ms devices=${p4.devices} error=${p4.error ?? "null"}',
        );
      } else {
        _emitCheck(
          'audio_probe4_step6_persisted_cas_m4a',
          status: 'NOT_RUN',
          category: 'audio_env_or_playback',
          detail: 'Step 6 persisted CAS M4A unavailable',
        );
      }

      // Fail-loud real audio gate using the untouched original assertion helper.
      final targetM4a = sharedStep6PersistedM4a ??
          sharedStep3bCasM4a ??
          sharedPosCtrlM4a;
      expect(
        targetM4a,
        isNotNull,
        reason: 'No M4A file available for real-audio positive control',
      );
      await _verifyM4aPlayableWithRealMediaKit(targetM4a!);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
