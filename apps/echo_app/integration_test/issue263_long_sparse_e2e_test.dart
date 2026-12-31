import 'dart:convert';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/platform_audio_extractor.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Standalone long-media (1h / 2h) sparse multi-anchor E2E test for #263.
///
/// Serves the generated MKV (`tool/fixtures/build_long_sparse_fixture.py`) over
/// an in-process HTTP Range loopback server with simulated network RTT
/// (default `15ms`) without buffering the full file in memory.
///
/// Required `--dart-define` inputs for each tier:
/// - `ECHO_263_1H_MKV` & `ECHO_263_1H_MANIFEST` (budget: `<= 10000ms`)
/// - `ECHO_263_2H_MKV` & `ECHO_263_2H_MANIFEST` (budget: `<= 15000ms`)
/// Optional:
/// - `ECHO_263_RTT_MS` (default `15`)
///
/// Does NOT touch shared CI workflows or `smb_align_and_proxy_e2e_test.dart`.
const String _mkv1hPath = String.fromEnvironment('ECHO_263_1H_MKV');
const String _manifest1hPath = String.fromEnvironment('ECHO_263_1H_MANIFEST');
const String _mkv2hPath = String.fromEnvironment('ECHO_263_2H_MKV');
const String _manifest2hPath = String.fromEnvironment('ECHO_263_2H_MANIFEST');
const int _rttMs = int.fromEnvironment('ECHO_263_RTT_MS', defaultValue: 15);

Future<({HttpServer server, Uri uri})> _startRangeServer({
  required File file,
  required int rttMs,
}) async {
  final totalLen = await file.length();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((HttpRequest req) async {
    try {
      if (rttMs > 0) {
        await Future<void>.delayed(Duration(milliseconds: rttMs));
      }
      req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      req.response.headers.contentType = ContentType('video', 'x-matroska');
      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      var start = 0;
      var end = totalLen - 1;
      if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
        final spec = rangeHeader.substring('bytes='.length).split(',').first.trim();
        final parts = spec.split('-');
        if (parts.length == 2) {
          start = int.tryParse(parts[0]) ?? 0;
          end = parts[1].isEmpty ? (totalLen - 1) : (int.tryParse(parts[1]) ?? (totalLen - 1));
        }
        start = start.clamp(0, totalLen - 1);
        end = end.clamp(start, totalLen - 1);
        req.response.statusCode = HttpStatus.partialContent;
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/$totalLen',
        );
      } else {
        req.response.statusCode = HttpStatus.ok;
      }
      final length = end - start + 1;
      req.response.contentLength = length;
      if (req.method != 'HEAD') {
        await req.response.addStream(file.openRead(start, end + 1));
      }
      await req.response.close();
    } catch (_) {
      try {
        await req.response.close();
      } catch (_) {}
    }
  });
  return (
    server: server,
    uri: Uri.parse('http://127.0.0.1:${server.port}/fixture.mkv'),
  );
}

List<ParsedSubtitleCue> _parseCues(List<dynamic> raw, {int shiftMs = 0}) {
  final out = <ParsedSubtitleCue>[];
  for (final item in raw) {
    final m = item as Map<String, dynamic>;
    final startMs = (m['startMs'] as num).toInt() + shiftMs;
    final endMs = (m['endMs'] as num).toInt() + shiftMs;
    if (endMs <= startMs || startMs < 0) continue;
    out.add(
      ParsedSubtitleCue(
        index: (m['index'] as num).toInt(),
        startMs: startMs,
        endMs: endMs,
        text: m['text'] as String,
      ),
    );
  }
  return out;
}

Future<void> _runTier({
  required String tierLabel,
  required String mkvPath,
  required String manifestPath,
  required int budgetMs,
}) async {
  final mkvFile = File(mkvPath);
  final manifestFile = File(manifestPath);
  expect(mkvFile.existsSync(), isTrue, reason: 'Missing MKV fixture: $mkvPath');
  expect(
    manifestFile.existsSync(),
    isTrue,
    reason: 'Missing manifest JSON: $manifestPath',
  );

  final manifest =
      jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;
  final durationMs = (manifest['durationMs'] as num).toInt();
  final primaryTrackId = manifest['primaryTrackId'] as String;
  final musicOnlyTrackId = manifest['musicOnlyTrackId'] as String;
  final rawCues = manifest['cues'] as List<dynamic>;
  final rawWrongCues = manifest['wrongEpisodeCues'] as List<dynamic>;
  final expectedOffsetsMs =
      (manifest['expectedOffsetsMs'] as List<dynamic>).cast<num>().map((e) => e.toInt()).toList();
  final outOfRangeShiftMs = (manifest['outOfRangeShiftMs'] as num).toInt();

  final tmpDir = await Directory.systemTemp.createTemp('echo_263_${tierLabel}_');
  final srv = await _startRangeServer(file: mkvFile, rttMs: _rttMs);
  try {
    final diag = <String>[];
    final extractor = PlatformAudioEnvelopeExtractor(
      cacheDirectory: Directory('${tmpDir.path}${Platform.pathSeparator}vad'),
      onDiagnostic: diag.add,
    );
    final baseCues = _parseCues(rawCues);
    final plan = AudioSubtitleAligner.planProbeWindows(
      cues: baseCues,
      mediaDurationMs: durationMs,
    );
    expect(plan.primary, isNotEmpty, reason: 'Expected sparse plan for $tierLabel');

    // 1. Timed Pass-1 extract over simulated RTT loopback Range server.
    final sw = Stopwatch()..start();
    final envRes = await extractor.extractSpeechEnvelope(
      sourceUri: srv.uri.toString(),
      audioTrackId: primaryTrackId,
      probeWindows: plan.primary,
    );
    expect(
      envRes.isOk,
      isTrue,
      reason: '$tierLabel primary extract failed: ${envRes.errorOrNull?.message}; diag=$diag',
    );
    var envelope = envRes.valueOrNull!;
    var passUsed = 1;

    // 2. Verify all positive offset cases (adaptive Pass-2 if Pass-1 inconclusive).
    for (final shiftMs in expectedOffsetsMs) {
      final shiftedCues = _parseCues(rawCues, shiftMs: shiftMs);
      var res = AudioSubtitleAligner.alignTimeline(
        envelope: envelope,
        cues: shiftedCues,
      );
      if (!res.isReliable && passUsed == 1 && plan.fallback.isNotEmpty) {
        final fbRes = await extractor.extractSpeechEnvelope(
          sourceUri: srv.uri.toString(),
          audioTrackId: primaryTrackId,
          probeWindows: plan.fallback,
        );
        if (fbRes.isOk) {
          final fbEnv = fbRes.valueOrNull!;
          envelope = AudioSpeechEnvelope.fromProbeWindows(
            <AudioSpeechWindow>[
              ...envelope.probeWindows,
              ...fbEnv.probeWindows,
            ],
            frameMs: envelope.frameMs,
          );
          passUsed = 2;
          res = AudioSubtitleAligner.alignTimeline(
            envelope: envelope,
            cues: shiftedCues,
          );
        }
      }
      final errMs = (res.globalOffsetMs - (-shiftMs)).abs();
      // ignore: avoid_print
      print(
        '[E263_LONG_E2E] tier=$tierLabel case=pos shiftMs=$shiftMs '
        'appliedMs=${res.globalOffsetMs} errMs=$errMs reliable=${res.isReliable} '
        'z=${res.confidence.toStringAsFixed(2)} pass=$passUsed '
        'summary="${res.diagnosticSummary}"',
      );
      expect(res.isReliable, isTrue, reason: '$tierLabel shift=$shiftMs not reliable');
      expect(errMs, lessThanOrEqualTo(250), reason: '$tierLabel shift=$shiftMs err=$errMs > 250ms');
    }
    sw.stop();
    // ignore: avoid_print
    print(
      '[E263_LONG_E2E] tier=$tierLabel totalMs=${sw.elapsedMilliseconds} '
      'budgetMs=$budgetMs rttMs=$_rttMs pass=$passUsed',
    );
    expect(
      sw.elapsedMilliseconds,
      lessThanOrEqualTo(budgetMs),
      reason: '$tierLabel exceeded timing budget: ${sw.elapsedMilliseconds}ms > ${budgetMs}ms',
    );

    // 3. Negative control: wrong-episode cues MUST reject.
    final wrongRes = AudioSubtitleAligner.alignTimeline(
      envelope: envelope,
      cues: _parseCues(rawWrongCues),
    );
    expect(wrongRes.isReliable, isFalse, reason: '$tierLabel accepted wrong-episode cues');

    // 4. Negative control: out-of-range +180s shift MUST reject.
    final oorRes = AudioSubtitleAligner.alignTimeline(
      envelope: envelope,
      cues: _parseCues(rawCues, shiftMs: outOfRangeShiftMs),
    );
    expect(oorRes.isReliable, isFalse, reason: '$tierLabel accepted +${outOfRangeShiftMs}ms shift');

    // 5. Negative control: pure-noise/music track MUST fail or reject.
    final musicEnvRes = await extractor.extractSpeechEnvelope(
      sourceUri: srv.uri.toString(),
      audioTrackId: musicOnlyTrackId,
      probeWindows: plan.primary,
    );
    if (musicEnvRes.isOk) {
      final musicAlign = AudioSubtitleAligner.alignTimeline(
        envelope: musicEnvRes.valueOrNull!,
        cues: baseCues,
      );
      expect(musicAlign.isReliable, isFalse, reason: '$tierLabel aligned pure noise track');
    }

    // 6. Cancel / media-switch late-write protection check.
    final cancelToken = CancelToken()..cancel();
    final cancelSw = Stopwatch()..start();
    final cancelRes = await extractor.extractSpeechEnvelope(
      sourceUri: srv.uri.toString(),
      audioTrackId: primaryTrackId,
      probeWindows: plan.primary,
      cancelToken: cancelToken,
    );
    cancelSw.stop();
    expect(cancelRes.isErr, isTrue);
    expect(cancelSw.elapsedMilliseconds, lessThan(5000));
  } finally {
    await srv.server.close(force: true);
    if (await tmpDir.exists()) {
      await tmpDir.delete(recursive: true);
    }
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    '#263 1h multi-track sparse auto-align meets <=10s budget & rejects wrong track/episode',
    timeout: const Timeout(Duration(minutes: 2)),
    skip: _mkv1hPath.isEmpty || _manifest1hPath.isEmpty,
    (tester) async {
      await _runTier(
        tierLabel: '1h',
        mkvPath: _mkv1hPath,
        manifestPath: _manifest1hPath,
        budgetMs: 10000,
      );
    },
  );

  testWidgets(
    '#263 2h multi-track sparse auto-align meets <=15s budget & rejects wrong track/episode',
    timeout: const Timeout(Duration(minutes: 2)),
    skip: _mkv2hPath.isEmpty || _manifest2hPath.isEmpty,
    (tester) async {
      await _runTier(
        tierLabel: '2h',
        mkvPath: _mkv2hPath,
        manifestPath: _manifest2hPath,
        budgetMs: 15000,
      );
    },
  );
}
