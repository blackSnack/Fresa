import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:adapter_sources/adapter_sources.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/platform_audio_extractor.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:flutter/services.dart';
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
const String _testLongMkvPath = String.fromEnvironment('ECHO_TEST_LONG_MKV');
const String _testLongMkvUrl = String.fromEnvironment('ECHO_TEST_LONG_MKV_URL');

Future<Uint8List> _fetchHttpBytesWithRetry(String url) async {
  Object? lastErr;
  for (var attempt = 1; attempt <= 6; attempt++) {
    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode != HttpStatus.ok) {
        throw HttpException('Failed to fetch $url: HTTP ${res.statusCode}');
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in res) {
        builder.add(chunk);
      }
      return builder.takeBytes();
    } on SocketException catch (e) {
      lastErr = e;
    } on TimeoutException catch (e) {
      lastErr = e;
    } finally {
      client.close(force: true);
    }
    if (attempt < 6) {
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }
  throw StateError('Failed to fetch $url after retries: $lastErr');
}

Future<Uint8List> _loadTestMkvBytes() async {
  if (_testMkvUrl.isNotEmpty) {
    return _fetchHttpBytesWithRetry(_testMkvUrl);
  }
  return File(_testMkvPath).readAsBytes();
}

Future<Uint8List?> _tryLoadExternalLongSparseMkvBytes() async {
  if (_testLongMkvUrl.isNotEmpty) {
    return _fetchHttpBytesWithRetry(_testLongMkvUrl);
  }
  if (_testLongMkvPath.isNotEmpty && File(_testLongMkvPath).existsSync()) {
    return File(_testLongMkvPath).readAsBytes();
  }
  return null;
}

/// Wraps mono 16 kHz s16le PCM samples in a valid RIFF WAVE container.
Uint8List _encodeMono16kWav(Int16List pcm) {
  final dataLen = pcm.length * 2;
  final out = Uint8List(44 + dataLen);
  final bd = ByteData.sublistView(out);
  out.setRange(0, 4, 'RIFF'.codeUnits);
  bd.setUint32(4, 36 + dataLen, Endian.little);
  out.setRange(8, 12, 'WAVE'.codeUnits);
  out.setRange(12, 16, 'fmt '.codeUnits);
  bd.setUint32(16, 16, Endian.little);
  bd.setUint16(20, 1, Endian.little); // PCM
  bd.setUint16(22, 1, Endian.little); // mono
  bd.setUint32(24, 16000, Endian.little);
  bd.setUint32(28, 32000, Endian.little);
  bd.setUint16(32, 2, Endian.little);
  bd.setUint16(34, 16, Endian.little);
  out.setRange(36, 40, 'data'.codeUnits);
  bd.setUint32(40, dataLen, Endian.little);
  out.setRange(44, 44 + dataLen, pcm.buffer.asUint8List(pcm.offsetInBytes, dataLen));
  return out;
}

/// Builds deterministic 300-second (5-minute) real-speech + BGM and music-only
/// WAV buffers by decoding the real TTS speech segments from [shortMkvPath]
/// through the platform's own native `extractPcm16ToFile` channel (`Mpv.framework`
/// on iOS, `libmpv-2.dll` on Windows) so CI needs zero extra workflow fixtures.
Future<({Uint8List speechBgmWav, Uint8List musicOnlyWav})>
    _buildLongRealSpeechWavsFromShortMkv({
  required String shortMkvPath,
  required Directory tempDir,
  required List<int> speechStartsMs,
  required int durationMs,
}) async {
  const channel = MethodChannel('app.echospeak/media_extractor');
  final pcmFile = File('${tempDir.path}/short_src_16k.pcm');
  final res = await channel.invokeMapMethod<String, Object?>(
    'extractPcm16ToFile',
    <String, Object?>{
      'extractionId': 'e2e_build_long_${DateTime.now().microsecondsSinceEpoch}',
      'sourcePath': shortMkvPath,
      'outputPath': pcmFile.path,
      'sampleRate': 16000,
      'startMs': 0,
      'maxDurationMs': 0,
      'coarseSeek': false,
      'audioTrackId': '1',
      'delayMs': 0,
      'gainDb': 0,
      'preventClipping': true,
    },
  );
  final byteLen = (res?['byteLength'] as num?)?.toInt() ?? 0;
  expect(byteLen, greaterThan(16000 * 2 * 30));
  final rawBytes = pcmFile.readAsBytesSync();
  final srcSamples = Int16List(rawBytes.length ~/ 2);
  final bd = ByteData.sublistView(rawBytes);
  for (var i = 0; i < srcSamples.length; i++) {
    srcSamples[i] = bd.getInt16(i * 2, Endian.little);
  }
  try {
    pcmFile.deleteSync();
  } catch (_) {}

  // Slice the 6 real spoken utterances from _groundTruthCues.
  final clips = <List<double>>[];
  for (final c in _groundTruthCues) {
    final sIdx = ((c.startMs * 16) ).clamp(0, srcSamples.length);
    final eIdx = ((c.endMs * 16)).clamp(sIdx, srcSamples.length);
    var first = sIdx;
    while (first < eIdx && srcSamples[first].abs() < 450) {
      first++;
    }
    first = math.max<int>(sIdx, first - 320);
    final slice = <double>[
      for (var i = first; i < eIdx; i++) srcSamples[i] / 32768.0,
    ];
    var peak = 0.0;
    for (final v in slice) {
      if (v.abs() > peak) peak = v.abs();
    }
    final gain = peak > 1e-4 ? (0.78 / peak) : 1.0;
    clips.add(<double>[for (final v in slice) v * gain]);
  }

  // 10-second multi-harmonic musical bed loop.
  const loopLen = 16000 * 10;
  final bgm = Float64List(loopLen);
  const chords = <List<double>>[
    <double>[130.81, 196.00, 261.63, 329.63],
    <double>[146.83, 220.00, 293.66, 349.23],
    <double>[110.00, 164.81, 220.00, 261.63],
    <double>[174.61, 220.00, 261.63, 349.23],
  ];
  for (var i = 0; i < loopLen; i++) {
    final t = i / 16000.0;
    final chord = chords[(t / 2.5).floor() % chords.length];
    final beat = 0.70 + 0.30 * math.sin(2.0 * math.pi * 1.85 * t);
    var v = 0.0;
    for (final f in chord) {
      v += math.sin(2.0 * math.pi * f * t);
    }
    bgm[i] = v * 0.22 * beat;
  }

  final totalSamples = (durationMs * 16);
  final speechPcm = Int16List(totalSamples);
  final musicPcm = Int16List(totalSamples);
  final mix = Float64List(totalSamples);
  for (var i = 0; i < totalSamples; i++) {
    final b = bgm[i % loopLen];
    mix[i] = b * 0.14;
    musicPcm[i] = (b * 0.22 * 32767.0).round().clamp(-32768, 32767);
  }
  for (var k = 0; k < speechStartsMs.length; k++) {
    final clip = clips[k % clips.length];
    final off = speechStartsMs[k] * 16;
    final end = math.min<int>(totalSamples, off + clip.length);
    for (var i = off; i < end; i++) {
      mix[i] += clip[i - off];
    }
  }
  for (var i = 0; i < totalSamples; i++) {
    speechPcm[i] = (mix[i].clamp(-0.98, 0.98) * 32767.0).round();
  }
  return (
    speechBgmWav: _encodeMono16kWav(speechPcm),
    musicOnlyWav: _encodeMono16kWav(musicPcm),
  );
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

  testWidgets(
    '#263 real long-audio (5min) multi-track sparse multi-anchor alignment: positive/negative/zero offsets, local vs SMB parity, wrong-track & wrong-episode rejection',
    timeout: const Timeout(Duration(minutes: 3)),
    (tester) async {
      // Exact speech start timestamps matching tool/ci/build_long_sparse_fixture.py.
      const speechStartsMs = <int>[
        9000, 13200, 18900, 23100, 29800, 36200, 41000, 46800, 51200, 58400,
        63000, 69600, 74500, 81900, 86400, 108500, 113100, 119800, 124200,
        130900, 135400, 142600, 147100, 154300, 158900, 166200, 170700, 177800,
        182400, 189500, 212400, 217000, 223900, 228500, 235600, 240200, 247400,
        252000, 259300, 264000, 271200, 276100, 283400, 288200,
      ];
      const longDurationMs = 300000;

      List<ParsedSubtitleCue> buildLongCues({required int shiftMs}) {
        final out = <ParsedSubtitleCue>[];
        var idx = 1;
        for (var i = 0; i < speechStartsMs.length; i++) {
          final rawStart = speechStartsMs[i] + shiftMs;
          // Realistic +350ms reading hold past ~2.4s spoken sentence.
          final rawEnd = rawStart + 2750;
          if (rawEnd <= 0) continue;
          out.add(
            ParsedSubtitleCue(
              index: idx++,
              startMs: rawStart < 0 ? 0 : rawStart,
              endMs: rawEnd,
              text: 'Dialogue line $idx with natural pacing and clear spoken words.',
            ),
          );
          if (i % 10 == 4) {
            final sdhS = rawEnd + 300;
            out.add(
              ParsedSubtitleCue(
                index: idx++,
                startMs: sdhS,
                endMs: sdhS + 1600,
                text: '[dramatic music playing]',
              ),
            );
          }
        }
        return out;
      }

      Uint8List cuesToSrtBytes(List<ParsedSubtitleCue> cues) {
        final sb = StringBuffer();
        for (var i = 0; i < cues.length; i++) {
          final c = cues[i];
          sb.writeln('${i + 1}');
          sb.writeln(
            '${_formatSrtTime(c.startMs)} --> ${_formatSrtTime(c.endMs)}',
          );
          sb.writeln(c.text);
          sb.writeln();
        }
        return Uint8List.fromList(utf8.encode(sb.toString()));
      }

      final externalLongBytes = await _tryLoadExternalLongSparseMkvBytes();
      final tempDir = Directory.systemTemp.createTempSync('echo_e2e_long263_');
      final storageBundle = SqliteStorageBundle.inMemory(rootDir: tempDir);
      final diagEvents = <String>[];
      final proxy = LocalVfsStreamProxy(
        onDiagnostic: (e) => diagEvents.add(e),
      );

      addTearDown(() async {
        await proxy.dispose();
        await storageBundle.closeAll();
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });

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

      // 0. Direct non-zero windowed MKV seek check (Matroska Cues + AC-3 5.1 +
      //    startMs=10000, endMs=32000, demuxer-max-bytes=4MiB) on the real
      //    short DD5.1 MKV to verify native seek accuracy across Windows & iOS.
      final shortMkvBytes = await _loadTestMkvBytes();
      final shortMkvFile = File('${tempDir.path}/short_dd51.mkv')
        ..writeAsBytesSync(shortMkvBytes, flush: true);
      final shortVfs = _BytesVfsAdapter(shortMkvBytes);
      final shortProxyUri = await proxy.register(
        shortVfs,
        '/Series/ShortSeekCheck.mkv',
        totalSize: shortMkvBytes.length,
      );
      final mkvWinRes = await extractor.extractSpeechEnvelope(
        sourceUri: shortProxyUri.toString(),
        audioTrackId: '1',
        probeWindows: const <AudioProbeWindow>[
          AudioProbeWindow(targetStartMs: 10000, durationMs: 22000),
        ],
      );
      expect(
        mkvWinRes.isOk,
        isTrue,
        reason: 'Windowed MKV seek failed: ${mkvWinRes.errorOrNull?.message}; diag=$diagEvents',
      );
      final mkvWin = mkvWinRes.valueOrNull!.probeWindows.single;
      // Speech cues inside [10000, 32000]: 13500..16100, 17600..20100, 26500..29000.
      expect(mkvWin.speechSpans.length, greaterThanOrEqualTo(3));
      expect(
        (mkvWin.speechSpans.first.startMs - 13500).abs(),
        lessThanOrEqualTo(600),
        reason:
            'MKV non-zero seek landed off-timeline: spans=${mkvWin.speechSpans.map((s) => "${s.startMs}-${s.endMs}").join(",")}; diag=$diagEvents',
      );
      for (final line in diagEvents.where((e) => e.startsWith('align_sparse_'))) {
        // ignore: avoid_print
        print('[E263_LAYER_TRACE] os=${Platform.operatingSystem} case=mkv_seek $line');
      }
      diagEvents.clear();
      proxy.unregister(shortProxyUri);

      final Uint8List longBytes;
      final Uint8List? musicOnlyBytes;
      final String longExt;
      final String speechTrackId;
      if (externalLongBytes != null) {
        longBytes = externalLongBytes;
        musicOnlyBytes = null;
        longExt = 'mkv';
        speechTrackId = '2';
      } else {
        final built = await _buildLongRealSpeechWavsFromShortMkv(
          shortMkvPath: shortMkvFile.path,
          tempDir: tempDir,
          speechStartsMs: speechStartsMs,
          durationMs: longDurationMs,
        );
        longBytes = built.speechBgmWav;
        musicOnlyBytes = built.musicOnlyWav;
        longExt = 'wav';
        speechTrackId = '1';
      }
      final localFile = File('${tempDir.path}/long_sparse_episode.$longExt')
        ..writeAsBytesSync(longBytes, flush: true);

      final vfs = _BytesVfsAdapter(longBytes);
      final streamUri = await proxy.register(
        vfs,
        '/Series/LongSparse.S01E01.$longExt',
        totalSize: longBytes.length,
      );

      final subtitleRepo =
          storageBundle.subtitleRepositoryFor(StudyLibraryId.en);

      Future<String> createEpisode(String title) async {
        final res = await storageBundle.mediaLibrary.importMediaItem(
          StudyLibraryId.en,
          NewMediaItemRequest(
            title: title,
            mediaType: 'video',
            sourceScheme: MediaSourceScheme.smb,
            sourceUri: 'smb://192.168.1.42/Share/$title.$longExt',
            durationMs: longDurationMs,
          ),
        );
        expect(res.isOk, isTrue);
        return res.valueOrNull!.id;
      }

      // Case 1: SMB speech+BGM with +14200ms late cues -> expect -14200ms.
      const negShiftInjected = 14200;
      final negCues = buildLongCues(shiftMs: negShiftInjected);
      final negPlan = AudioSubtitleAligner.planProbeWindows(
        cues: negCues,
        mediaDurationMs: longDurationMs,
      );
      expect(negPlan.primary, hasLength(3));
      expect(negPlan.fallback, hasLength(2));

      final swNeg = Stopwatch()..start();
      final negEnvRes = await extractor.extractSpeechEnvelope(
        sourceUri: streamUri.toString(),
        audioTrackId: speechTrackId,
        probeWindows: negPlan.primary,
        fallbackProbeWindows: negPlan.fallback,
      );
      expect(
        negEnvRes.isOk,
        isTrue,
        reason:
            'Long sparse SMB extraction failed: ${negEnvRes.errorOrNull?.message}; diag=$diagEvents',
      );
      final negEnv = negEnvRes.valueOrNull!;
      expect(negEnv.isSparse, isTrue);
      expect(negEnv.isNeuralVad, isTrue);
      expect(negEnv.probeWindows.length, greaterThanOrEqualTo(3));

      // Print every native/VAD window layer trace for cross-platform diffing.
      for (final line in diagEvents.where((e) => e.startsWith('align_sparse_'))) {
        // ignore: avoid_print
        print('[E263_LAYER_TRACE] os=${Platform.operatingSystem} $line');
      }

      final negMediaId = await createEpisode('LongSparse_Neg');
      final bindNeg = await subtitleRepo.bindLocalSubtitle(
        mediaId: negMediaId,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: cuesToSrtBytes(negCues),
        fileName: 'long_neg.srt',
      );
      expect(bindNeg.isOk, isTrue);

      final directNeg = AudioSubtitleAligner.alignTimeline(
        envelope: negEnv,
        cues: negCues,
      );
      // ignore: avoid_print
      print(
        '[E263_LAYER_TRACE] os=${Platform.operatingSystem} case=smb_neg '
        'elapsedMs=${swNeg.elapsedMilliseconds} ${directNeg.diagnosticSummary}',
      );

      final negAlignRes = await subtitleRepo.autoAlignTrackWithAudio(
        mediaId: negMediaId,
        slot: SubtitleSlot.primaryTarget,
        envelope: negEnv,
      );
      swNeg.stop();
      expect(
        negAlignRes.isOk,
        isTrue,
        reason:
            'Long sparse SMB negative-offset align failed: ${negAlignRes.errorOrNull?.message}; '
            'diag=${directNeg.diagnosticSummary}',
      );
      final negApplied = negAlignRes.valueOrNull!.appliedOffsetMs;
      expect(
        (negApplied - (-negShiftInjected)).abs(),
        lessThanOrEqualTo(450),
        reason:
            'Expected near -$negShiftInjected ms, got $negApplied ms (${directNeg.diagnosticSummary})',
      );

      // Verify #153 single effective snapshot reflects the aligned long-audio offset.
      final negSnap = await storageBundle.subtitleSnapshot.loadEffectiveSnapshot(
        StudyLibraryId.en,
        negMediaId,
      );
      expect(negSnap.isOk, isTrue);
      expect(
        (negSnap.valueOrNull!.cues.first.startMs - speechStartsMs.first).abs(),
        lessThanOrEqualTo(450),
      );

      // Case 2: SMB speech+BGM with -8600ms early cues -> expect +8600ms.
      const posShiftInjected = -8600;
      final posCues = buildLongCues(shiftMs: posShiftInjected);
      final posPlan = AudioSubtitleAligner.planProbeWindows(
        cues: posCues,
        mediaDurationMs: longDurationMs,
      );
      final posEnvRes = await extractor.extractSpeechEnvelope(
        sourceUri: streamUri.toString(),
        audioTrackId: speechTrackId,
        probeWindows: posPlan.primary,
        fallbackProbeWindows: posPlan.fallback,
      );
      expect(posEnvRes.isOk, isTrue);
      final posAlign = AudioSubtitleAligner.alignTimeline(
        envelope: posEnvRes.valueOrNull!,
        cues: posCues,
      );
      // ignore: avoid_print
      print(
        '[E263_LAYER_TRACE] os=${Platform.operatingSystem} case=smb_pos '
        '${posAlign.diagnosticSummary}',
      );
      expect(posAlign.isReliable, isTrue, reason: posAlign.diagnosticSummary);
      expect(
        (posAlign.globalOffsetMs - (-posShiftInjected)).abs(),
        lessThanOrEqualTo(450),
      );

      // Case 3: SMB speech+BGM with 0ms (already aligned) cues -> must not mis-shift.
      final zeroCues = buildLongCues(shiftMs: 0);
      final zeroPlan = AudioSubtitleAligner.planProbeWindows(
        cues: zeroCues,
        mediaDurationMs: longDurationMs,
      );
      final zeroEnvRes = await extractor.extractSpeechEnvelope(
        sourceUri: streamUri.toString(),
        audioTrackId: speechTrackId,
        probeWindows: zeroPlan.primary,
        fallbackProbeWindows: zeroPlan.fallback,
      );
      expect(zeroEnvRes.isOk, isTrue);
      final zeroAlign = AudioSubtitleAligner.alignTimeline(
        envelope: zeroEnvRes.valueOrNull!,
        cues: zeroCues,
      );
      // ignore: avoid_print
      print(
        '[E263_LAYER_TRACE] os=${Platform.operatingSystem} case=smb_zero '
        '${zeroAlign.diagnosticSummary}',
      );
      expect(zeroAlign.isReliable, isTrue, reason: zeroAlign.diagnosticSummary);
      expect(zeroAlign.globalOffsetMs.abs(), lessThanOrEqualTo(350));

      // Case 4: Wrong-episode subtitle -> MUST reject cleanly.
      final wrongCues = <ParsedSubtitleCue>[
        for (var i = 0; i < 42; i++)
          ParsedSubtitleCue(
            index: i + 1,
            startMs: 5000 + i * 6700 + ((i * 977) % 1900),
            endMs: 5000 + i * 6700 + ((i * 977) % 1900) + 1900,
            text: 'Unrelated episode line $i with different timing rhythm.',
          ),
      ];
      final wrongAlign = AudioSubtitleAligner.alignTimeline(
        envelope: zeroEnvRes.valueOrNull!,
        cues: wrongCues,
      );
      // ignore: avoid_print
      print(
        '[E263_LAYER_TRACE] os=${Platform.operatingSystem} case=wrong_episode '
        '${wrongAlign.diagnosticSummary}',
      );
      expect(wrongAlign.isReliable, isFalse, reason: wrongAlign.diagnosticSummary);

      // Case 5: Pure music track / music-only source -> MUST NOT fake alignment success.
      final String musicSourceUri;
      final String musicTrackId;
      Uri? musicProxyUri;
      if (musicOnlyBytes != null) {
        musicProxyUri = await proxy.register(
          _BytesVfsAdapter(musicOnlyBytes),
          '/Series/LongSparse.MusicOnly.wav',
          totalSize: musicOnlyBytes.length,
        );
        musicSourceUri = musicProxyUri.toString();
        musicTrackId = '1';
      } else {
        musicSourceUri = streamUri.toString();
        musicTrackId = '1';
      }
      final musicEnvRes = await extractor.extractSpeechEnvelope(
        sourceUri: musicSourceUri,
        audioTrackId: musicTrackId,
        probeWindows: zeroPlan.primary,
        fallbackProbeWindows: zeroPlan.fallback,
      );
      if (musicProxyUri != null) proxy.unregister(musicProxyUri);
      if (musicEnvRes.isOk) {
        final musicAlign = AudioSubtitleAligner.alignTimeline(
          envelope: musicEnvRes.valueOrNull!,
          cues: zeroCues,
        );
        expect(musicAlign.isReliable, isFalse, reason: musicAlign.diagnosticSummary);
      }

      // Case 6: Local file parity on the exact same 5-minute media.
      final localEnvRes = await extractor.extractSpeechEnvelope(
        sourceUri: localFile.path,
        audioTrackId: speechTrackId,
        probeWindows: negPlan.primary,
        fallbackProbeWindows: negPlan.fallback,
      );
      expect(localEnvRes.isOk, isTrue);
      final localAlign = AudioSubtitleAligner.alignTimeline(
        envelope: localEnvRes.valueOrNull!,
        cues: negCues,
      );
      // ignore: avoid_print
      print(
        '[E263_LAYER_TRACE] os=${Platform.operatingSystem} case=local_neg '
        '${localAlign.diagnosticSummary}',
      );
      expect(localAlign.isReliable, isTrue, reason: localAlign.diagnosticSummary);
      expect((localAlign.globalOffsetMs - negApplied).abs(), lessThanOrEqualTo(250));
      expect(
        (localAlign.globalOffsetMs - (-negShiftInjected)).abs(),
        lessThanOrEqualTo(450),
      );
    },
  );
}
