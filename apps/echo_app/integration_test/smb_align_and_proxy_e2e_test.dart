import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_sources/adapter_sources.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/platform_audio_extractor.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';

/// Real native-runtime E2E integration test for #263 & #128 shared SMB loopback
/// path. Runs identically on iOS Simulator (exercising `MediaExtractorPlugin.swift`
/// + `Mpv.framework` + `SherpaOnnxC.xcframework` + `silero_vad.onnx`) and on
/// Windows (exercising `media_extractor_core.cpp` + `libmpv-2.dll` +
/// `sherpa-onnx-c-api.dll`).
///
/// Expects either `--dart-define=ECHO_TEST_MKV=/path/to/dd51_speech.mkv` or
/// `--dart-define=ECHO_TEST_MKV_URL=http://127.0.0.1:<port>/echo_ios_dd51.mkv`
/// containing real English speech bursts at the known timeline windows below.
const String _testMkvPath = String.fromEnvironment('ECHO_TEST_MKV');
const String _testMkvUrl = String.fromEnvironment('ECHO_TEST_MKV_URL');

Future<Uint8List> _loadTestMkvBytes() async {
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

/// Known true speech start timestamps (ms) encoded into the test MKV using
/// realistic aperiodic dialogue spacing so FFT correlation has a single unique peak.
const List<({int startMs, int endMs, String text})> _groundTruthCues =
    <({int startMs, int endMs, String text})>[
  (startMs: 2000, endMs: 4500, text: 'Welcome back to the morning language practice session.'),
  (startMs: 6800, endMs: 9400, text: 'Today we are checking subtitle synchronization over the network.'),
  (startMs: 13500, endMs: 16100, text: 'Every sentence should lock cleanly onto the spoken audio track.'),
  (startMs: 17600, endMs: 20100, text: 'Even when the video uses Dolby Digital five point one audio.'),
  (startMs: 26500, endMs: 29000, text: 'Aperiodic dialogue pauses let the aligner lock onto one unique peak.'),
  (startMs: 32000, endMs: 34600, text: 'Thank you for listening carefully to this alignment test.'),
];

const int _injectedSubtitleShiftMs = 2400;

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
      Ok<Uint8List, EchoError>(Uint8List.fromList(_bytes));
}

String _formatSrtTime(int ms) {
  final clamped = ms < 0 ? 0 : ms;
  final h = clamped ~/ 3600000;
  final m = (clamped % 3600000) ~/ 60000;
  final s = (clamped % 60000) ~/ 1000;
  final milli = clamped % 1000;
  return '${h.toString().padLeft(2, '0')}:'
      '${m.toString().padLeft(2, '0')}:'
      '${s.toString().padLeft(2, '0')},'
      '${milli.toString().padLeft(3, '0')}';
}

Uint8List _buildShiftedSrtBytes(int shiftMs) {
  final sb = StringBuffer();
  for (var i = 0; i < _groundTruthCues.length; i++) {
    final c = _groundTruthCues[i];
    sb.writeln('${i + 1}');
    sb.writeln(
      '${_formatSrtTime(c.startMs + shiftMs)} --> ${_formatSrtTime(c.endMs + shiftMs)}',
    );
    sb.writeln(c.text);
    sb.writeln();
  }
  return Uint8List.fromList(utf8.encode(sb.toString()));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  testWidgets(
    '#263/#128 native SMB loopback MKV DD5.1 -> libmpv PCM -> Silero VAD -> subtitle alignment + stale-port recovery',
    timeout: const Timeout(Duration(minutes: 2)),
    (tester) async {
      expect(
        _testMkvUrl.isNotEmpty ||
            (_testMkvPath.isNotEmpty && File(_testMkvPath).existsSync()),
        isTrue,
        reason:
            'Pass --dart-define=ECHO_TEST_MKV=/path/to/dd51_speech.mkv or '
            '--dart-define=ECHO_TEST_MKV_URL=http://127.0.0.1:<port>/file.mkv',
      );

      final mkvBytes = await _loadTestMkvBytes();
      final tempDir = Directory.systemTemp.createTempSync('echo_e2e_align_');
      final storageBundle = SqliteStorageBundle.inMemory(rootDir: tempDir);
      final boundServers = <HttpServer>[];
      final diagEvents = <String>[];
      final proxy = LocalVfsStreamProxy(
        bindServer: (address, port) async {
          final server = await HttpServer.bind(address, port);
          boundServers.add(server);
          return server;
        },
        onDiagnostic: (e) => diagEvents.add(e),
      );

      addTearDown(() async {
        await proxy.dispose();
        await storageBundle.closeAll();
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });

      final vfs = _BytesVfsAdapter(mkvBytes);
      final streamUri = await proxy.register(
        vfs,
        '/Series/Shameless.US.S01E01.2011.1080p.Blu-ray.x265.10bit.mkv',
        totalSize: mkvBytes.length,
      );

      final extractor = PlatformAudioEnvelopeExtractor(
        cacheDirectory: Directory('${tempDir.path}${Platform.pathSeparator}vad'),
        onDiagnostic: (e) => diagEvents.add(e),
        loopbackUriRefresher: (rawUri, {bool forceRebind = false}) async {
          final parsed = Uri.tryParse(rawUri);
          if (parsed == null ||
              parsed.scheme != 'http' ||
              parsed.host != '127.0.0.1') {
            return rawUri;
          }
          if (!proxy.isRegisteredUri(parsed)) return null;
          final refreshed = await proxy.resolveOrRebindUri(
            parsed,
            forceRebind: forceRebind,
          );
          return refreshed?.toString();
        },
      );

      // 1. Real native libmpv PCM16 decode + real Silero VAD over loopback SMB proxy.
      final envRes = await extractor.extractSpeechEnvelope(
        sourceUri: streamUri.toString(),
        audioTrackId: '1',
      );
      expect(
        envRes.isOk,
        isTrue,
        reason: 'Native PCM + Silero VAD failed: ${envRes.errorOrNull?.message}; diag=$diagEvents',
      );
      final envelope = envRes.valueOrNull!;
      expect(envelope.isNeuralVad, isTrue);
      expect(envelope.speechSpans.length, greaterThanOrEqualTo(5));
      expect(envelope.durationMs, greaterThan(34000));
      expect(vfs.rangeRequests, greaterThan(0));

      // 2. Full repository alignment + #153 snapshot persistence.
      final importedRes = await storageBundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        const NewMediaItemRequest(
          title: 'Shameless S01E01 E2E',
          mediaType: 'video',
          sourceScheme: MediaSourceScheme.smb,
          sourceUri: 'smb://192.168.1.42/Share/ep1.mkv',
          durationMs: 40000,
        ),
      );
      expect(importedRes.isOk, isTrue);
      final mediaId = importedRes.valueOrNull!.id;
      final subtitleRepo =
          storageBundle.subtitleRepositoryFor(StudyLibraryId.en);
      final bindRes = await subtitleRepo.bindLocalSubtitle(
        mediaId: mediaId,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: _buildShiftedSrtBytes(_injectedSubtitleShiftMs),
        fileName: 'Shameless.S01E01.en.srt',
      );
      expect(bindRes.isOk, isTrue);

      final alignRes = await subtitleRepo.autoAlignTrackWithAudio(
        mediaId: mediaId,
        slot: SubtitleSlot.primaryTarget,
        envelope: envelope,
      );
      expect(
        alignRes.isOk,
        isTrue,
        reason:
            'autoAlignTrackWithAudio failed: ${alignRes.errorOrNull?.message}; '
            'spans=${envelope.speechSpans.map((s) => "${s.startMs}-${s.endMs}").join(",")}',
      );
      final outcome = alignRes.valueOrNull!;
      // ignore: avoid_print
      print(
        '[IOS-E2E-ALIGN] spans=${envelope.speechSpans.length} '
        'durMs=${envelope.durationMs} offsetMs=${outcome.appliedOffsetMs} '
        'truthMs=-$_injectedSubtitleShiftMs z=${outcome.confidence.toStringAsFixed(2)}',
      );
      expect(outcome.isReliable, isTrue);
      // Subtitles were shifted +2400 ms late, so aligner must apply ~ -2400 ms.
      final errorMs = (outcome.appliedOffsetMs - (-_injectedSubtitleShiftMs)).abs();
      expect(
        errorMs,
        lessThanOrEqualTo(450),
        reason:
            'Expected offset near -$_injectedSubtitleShiftMs ms, got ${outcome.appliedOffsetMs} ms '
            '(spans=${envelope.speechSpans.map((s) => "${s.startMs}-${s.endMs}").join(",")})',
      );

      // Verify #153 single effective snapshot reflects the aligned offset.
      final snapRes = await storageBundle.subtitleSnapshot.loadEffectiveSnapshot(
        StudyLibraryId.en,
        mediaId,
      );
      expect(snapRes.isOk, isTrue);
      expect(snapRes.valueOrNull!.cues, hasLength(_groundTruthCues.length));
      expect(
        (snapRes.valueOrNull!.cues.first.startMs - _groundTruthCues.first.startMs)
            .abs(),
        lessThanOrEqualTo(450),
      );

      // 3. Stale-port recovery (#128 x #263): kill loopback listener socket
      // while extractor still receives old dead URI -> must auto-rebind and succeed.
      final deadPort = boundServers.last.port;
      await boundServers.last.close(force: true);
      final recoveredRes = await extractor.extractSpeechEnvelope(
        sourceUri: streamUri.toString(),
        audioTrackId: '1',
      );
      expect(
        recoveredRes.isOk,
        isTrue,
        reason:
            'Stale-port auto-align recovery failed: ${recoveredRes.errorOrNull?.message}; diag=$diagEvents',
      );
      expect(boundServers.last.port, isNot(deadPort));
      expect(recoveredRes.valueOrNull!.speechSpans.length, greaterThanOrEqualTo(4));

      // 4. Dead unregistered proxy URI must fail promptly (never hang).
      proxy.unregister(streamUri);
      final deadSw = Stopwatch()..start();
      final unregRes = await extractor.extractSpeechEnvelope(
        sourceUri: streamUri.toString(),
      );
      deadSw.stop();
      expect(unregRes.isErr, isTrue);
      expect(unregRes.errorOrNull!.code, EchoErrorCode.networkError);
      expect(deadSw.elapsedMilliseconds, lessThan(5000));

      // Verify stage telemetry fired cleanly with zero secret/path leakage.
      final joinedDiag = diagEvents.join('\n');
      expect(joinedDiag, contains('align_start'));
      expect(joinedDiag, contains('align_pcm_done ok=true'));
      expect(joinedDiag, contains('align_vad_done ok=true'));
      expect(joinedDiag, contains('proxy_rebound'));
      expect(joinedDiag, isNot(contains(streamUri.pathSegments.first)));
      expect(joinedDiag, isNot(contains('Shameless')));
    },
  );
}
