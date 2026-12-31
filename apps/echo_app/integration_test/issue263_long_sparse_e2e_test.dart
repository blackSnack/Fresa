import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/platform_audio_extractor.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

/// Standalone long-media (1h / 2h) sparse multi-anchor E2E test for #263.
///
/// Serves the generated MKV (`tool/fixtures/build_long_sparse_fixture.py`) over
/// an in-process HTTP Range loopback server with simulated network RTT
/// (default `15ms`) without buffering the full file in memory.
///
/// Key contract guarantees:
/// 1. Every measured cold E2E shift case plans probe windows solely from the
///    user's **shifted** subtitle track (never ground-truth unshifted cues).
/// 2. Every measured cold E2E shift case uses its own fresh empty VAD cache and
///    is timed independently from entry call through `#153` snapshot write-back
///    (`1h <= 10000ms`, `2h <= 15000ms`).
/// 3. Additional shifts are explicitly labeled `case=algo_only` (not E2E).
/// 4. Negative controls (wrong-episode, `+180s` out-of-range, wrong pure-noise
///    track) verify errors never overwrite the existing `#153` snapshot.
/// 5. Exercises the real `SubtitleTrackManagerSheet` UI widget to verify
///    in-flight cancellation (after extraction starts, never pre-cancel) and
///    media-switch late-write isolation (Media A completing after switch to
///    Media B never overwrites Media B).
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

String _fmtSrtTime(int ms) {
  final clamped = ms < 0 ? 0 : ms;
  final h = clamped ~/ 3600000;
  final m = (clamped % 3600000) ~/ 60000;
  final s = (clamped % 60000) ~/ 1000;
  final rem = clamped % 1000;
  return '${h.toString().padLeft(2, '0')}:'
      '${m.toString().padLeft(2, '0')}:'
      '${s.toString().padLeft(2, '0')},'
      '${rem.toString().padLeft(3, '0')}';
}

Uint8List _buildSrtBytes(List<dynamic> raw, {int shiftMs = 0}) {
  final buf = StringBuffer();
  var idx = 1;
  for (final item in raw) {
    final m = item as Map<String, dynamic>;
    final startMs = (m['startMs'] as num).toInt() + shiftMs;
    final endMs = (m['endMs'] as num).toInt() + shiftMs;
    if (endMs <= startMs || startMs < 0) continue;
    buf.writeln(idx++);
    buf.writeln('${_fmtSrtTime(startMs)} --> ${_fmtSrtTime(endMs)}');
    buf.writeln(m['text'] as String);
    buf.writeln();
  }
  return Uint8List.fromList(utf8.encode(buf.toString()));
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

Future<String> _importAndBind({
  required SqliteStorageBundle bundle,
  required String title,
  required String sourceUri,
  required int durationMs,
  required Uint8List srtBytes,
}) async {
  final imp = await bundle.mediaLibrary.importMediaItem(
    StudyLibraryId.en,
    NewMediaItemRequest(
      title: title,
      mediaType: 'video',
      sourceScheme: MediaSourceScheme.smb,
      sourceUri: sourceUri,
      durationMs: durationMs,
    ),
  );
  expect(imp.isOk, isTrue, reason: 'importMediaItem failed: ${imp.errorOrNull?.message}');
  final mediaId = imp.valueOrNull!.id;
  final repo = bundle.subtitleRepositoryFor(StudyLibraryId.en);
  final bind = await repo.bindLocalSubtitle(
    mediaId: mediaId,
    slot: SubtitleSlot.primaryTarget,
    languageCode: 'en',
    bytes: srtBytes,
    fileName: '$title.en.srt',
  );
  expect(bind.isOk, isTrue, reason: 'bindLocalSubtitle failed: ${bind.errorOrNull?.message}');
  return mediaId;
}

Future<({
  int elapsedMs,
  int appliedOffsetMs,
  bool isReliable,
  int passUsed,
  AudioSpeechEnvelope envelope,
  List<String> diag,
})> _runColdControllerAlign({
  required SqliteStorageBundle bundle,
  required String mediaId,
  required String streamUri,
  required String audioTrackId,
  required int durationMs,
  required Directory caseCacheDir,
}) async {
  final diag = <String>[];
  final extractor = PlatformAudioEnvelopeExtractor(
    cacheDirectory: caseCacheDir,
    onDiagnostic: diag.add,
  );
  final rawRepo = bundle.subtitleRepositoryFor(StudyLibraryId.en);
  final facade = PlayerSubtitleTrackFacade(rawRepo);

  final trackRes = await facade.loadAlignedTrack(mediaId);
  expect(trackRes.isOk, isTrue);
  final track = trackRes.valueOrNull!;

  final sw = Stopwatch()..start();
  // Plan probe windows strictly from the user's SHIFTED subtitle track.
  final plan = facade.planAudioProbeWindows(
    track: track,
    slot: SubtitleSlot.primaryTarget,
    mediaDurationMs: durationMs,
  );
  expect(plan.primary, isNotEmpty, reason: 'Expected sparse plan for $mediaId');

  final envRes = await extractor.extractSpeechEnvelope(
    sourceUri: streamUri,
    audioTrackId: audioTrackId,
    probeWindows: plan.primary,
    fallbackProbeWindows: plan.fallback,
  );
  expect(
    envRes.isOk,
    isTrue,
    reason: 'extractSpeechEnvelope failed: ${envRes.errorOrNull?.message}; diag=$diag',
  );
  var envelope = envRes.valueOrNull!;
  var passUsed = 1;

  var alignRes = await facade.autoAlignTrackWithAudio(
    mediaId: mediaId,
    slot: SubtitleSlot.primaryTarget,
    envelope: envelope,
  );
  if (alignRes.isErr &&
      alignRes.errorOrNull!.code == EchoErrorCode.invalidInput &&
      envelope.isSparse &&
      plan.fallback.isNotEmpty &&
      envelope.probeWindows.length <= plan.primary.length) {
    final extraRes = await extractor.extractSpeechEnvelope(
      sourceUri: streamUri,
      audioTrackId: audioTrackId,
      probeWindows: plan.fallback,
    );
    if (extraRes.isOk) {
      envelope = facade.mergeSparseEnvelopes(envelope, extraRes.valueOrNull!);
      passUsed = 2;
      alignRes = await facade.autoAlignTrackWithAudio(
        mediaId: mediaId,
        slot: SubtitleSlot.primaryTarget,
        envelope: envelope,
      );
    }
  }
  sw.stop();

  if (alignRes.isOk) {
    final out = alignRes.valueOrNull!;
    return (
      elapsedMs: sw.elapsedMilliseconds,
      appliedOffsetMs: out.appliedOffsetMs,
      isReliable: out.isReliable,
      passUsed: passUsed,
      envelope: envelope,
      diag: diag,
    );
  }
  return (
    elapsedMs: sw.elapsedMilliseconds,
    appliedOffsetMs: 0,
    isReliable: false,
    passUsed: passUsed,
    envelope: envelope,
    diag: diag,
  );
}

Future<void> _runTier({
  required String tierLabel,
  required String mkvPath,
  required String manifestPath,
  required int budgetMs,
  required List<int> coldE2eShiftsMs,
}) async {
  final mkvFile = File(mkvPath);
  final manifestFile = File(manifestPath);
  expect(mkvFile.existsSync(), isTrue, reason: 'Missing MKV fixture: $mkvPath');
  expect(manifestFile.existsSync(), isTrue, reason: 'Missing manifest JSON: $manifestPath');

  final manifest =
      jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;
  final durationMs = (manifest['durationMs'] as num).toInt();
  final primaryTrackId = manifest['primaryTrackId'] as String;
  final musicOnlyTrackId = manifest['musicOnlyTrackId'] as String;
  final rawCues = manifest['cues'] as List<dynamic>;
  final rawWrongCues = manifest['wrongEpisodeCues'] as List<dynamic>;
  final allExpectedOffsetsMs = (manifest['expectedOffsetsMs'] as List<dynamic>)
      .cast<num>()
      .map((e) => e.toInt())
      .toList();
  final outOfRangeShiftMs = (manifest['outOfRangeShiftMs'] as num).toInt();

  final tmpDir = await Directory.systemTemp.createTemp('echo_263_${tierLabel}_');
  final bundle = SqliteStorageBundle.open(
    rootDir: tmpDir,
    eventBus: DomainEventBus(),
  );
  await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.en);
  final srv = await _startRangeServer(file: mkvFile, rttMs: _rttMs);
  try {
    AudioSpeechEnvelope? lastGoodEnvelope;
    final firstGroundCueStartMs = (rawCues.first as Map<String, dynamic>)['startMs'] as int;

    // 1. Independent COLD E2E runs for representative positive & negative shifts.
    //    Each case uses its own fresh VAD cache dir and plans strictly from the
    //    user's SHIFTED cues.
    for (var i = 0; i < coldE2eShiftsMs.length; i++) {
      final shiftMs = coldE2eShiftsMs[i];
      final caseCache = Directory('${tmpDir.path}${Platform.pathSeparator}vad_cold_$i');
      final mediaId = await _importAndBind(
        bundle: bundle,
        title: '${tierLabel}_cold_$shiftMs',
        sourceUri: srv.uri.toString(),
        durationMs: durationMs,
        srtBytes: _buildSrtBytes(rawCues, shiftMs: shiftMs),
      );

      final outcome = await _runColdControllerAlign(
        bundle: bundle,
        mediaId: mediaId,
        streamUri: srv.uri.toString(),
        audioTrackId: primaryTrackId,
        durationMs: durationMs,
        caseCacheDir: caseCache,
      );
      lastGoodEnvelope = outcome.envelope;
      final errMs = (outcome.appliedOffsetMs - (-shiftMs)).abs();
      // ignore: avoid_print
      print(
        '[E263_LONG_E2E] tier=$tierLabel case=cold_e2e shiftMs=$shiftMs '
        'appliedMs=${outcome.appliedOffsetMs} errMs=$errMs reliable=${outcome.isReliable} '
        'elapsedMs=${outcome.elapsedMs} budgetMs=$budgetMs pass=${outcome.passUsed} rttMs=$_rttMs',
      );
      expect(outcome.isReliable, isTrue, reason: '$tierLabel cold shift=$shiftMs not reliable');
      expect(errMs, lessThanOrEqualTo(250), reason: '$tierLabel cold shift=$shiftMs err=$errMs > 250ms');
      expect(
        outcome.elapsedMs,
        lessThanOrEqualTo(budgetMs),
        reason: '$tierLabel cold shift=$shiftMs exceeded budget: ${outcome.elapsedMs}ms > ${budgetMs}ms',
      );

      // Verify #153 single effective snapshot persisted the aligned offset.
      final snap = await bundle.subtitleSnapshot.loadEffectiveSnapshot(StudyLibraryId.en, mediaId);
      expect(snap.isOk, isTrue);
      expect(
        (snap.valueOrNull!.cues.first.startMs - firstGroundCueStartMs).abs(),
        lessThanOrEqualTo(250),
      );
    }

    // 2. Remaining offsets explicitly labeled `algo_only` (not masquerading as cold E2E).
    final algoOnlyShifts =
        allExpectedOffsetsMs.where((s) => !coldE2eShiftsMs.contains(s)).toList();
    if (lastGoodEnvelope != null) {
      for (final shiftMs in algoOnlyShifts) {
        final res = AudioSubtitleAligner.alignTimeline(
          envelope: lastGoodEnvelope,
          cues: _parseCues(rawCues, shiftMs: shiftMs),
        );
        final errMs = (res.globalOffsetMs - (-shiftMs)).abs();
        // ignore: avoid_print
        print(
          '[E263_LONG_E2E] tier=$tierLabel case=algo_only shiftMs=$shiftMs '
          'appliedMs=${res.globalOffsetMs} errMs=$errMs reliable=${res.isReliable}',
        );
        expect(res.isReliable, isTrue);
        expect(errMs, lessThanOrEqualTo(250));
      }
    }

    // 3. Negative controls: wrong-episode, +180s out-of-range, and pure-noise track
    //    MUST reject and leave existing #153 snapshot offset UNCHANGED.
    final guardMediaId = await _importAndBind(
      bundle: bundle,
      title: '${tierLabel}_neg_guard',
      sourceUri: srv.uri.toString(),
      durationMs: durationMs,
      srtBytes: _buildSrtBytes(rawWrongCues),
    );
    final beforeSnap =
        await bundle.subtitleSnapshot.loadEffectiveSnapshot(StudyLibraryId.en, guardMediaId);
    expect(beforeSnap.isOk, isTrue);
    final beforeFirstStart = beforeSnap.valueOrNull!.cues.first.startMs;

    final wrongOutcome = await _runColdControllerAlign(
      bundle: bundle,
      mediaId: guardMediaId,
      streamUri: srv.uri.toString(),
      audioTrackId: primaryTrackId,
      durationMs: durationMs,
      caseCacheDir: Directory('${tmpDir.path}${Platform.pathSeparator}vad_wrong_ep'),
    );
    expect(wrongOutcome.isReliable, isFalse, reason: '$tierLabel accepted wrong-episode cues');
    final afterWrongSnap =
        await bundle.subtitleSnapshot.loadEffectiveSnapshot(StudyLibraryId.en, guardMediaId);
    expect(afterWrongSnap.valueOrNull!.cues.first.startMs, equals(beforeFirstStart));

    final musicMediaId = await _importAndBind(
      bundle: bundle,
      title: '${tierLabel}_neg_music_track',
      sourceUri: srv.uri.toString(),
      durationMs: durationMs,
      srtBytes: _buildSrtBytes(rawCues, shiftMs: 3600),
    );
    final musicBefore =
        await bundle.subtitleSnapshot.loadEffectiveSnapshot(StudyLibraryId.en, musicMediaId);
    final musicOutcome = await _runColdControllerAlign(
      bundle: bundle,
      mediaId: musicMediaId,
      streamUri: srv.uri.toString(),
      audioTrackId: musicOnlyTrackId,
      durationMs: durationMs,
      caseCacheDir: Directory('${tmpDir.path}${Platform.pathSeparator}vad_music'),
    );
    expect(musicOutcome.isReliable, isFalse, reason: '$tierLabel accepted pure-noise track');
    final musicAfter =
        await bundle.subtitleSnapshot.loadEffectiveSnapshot(StudyLibraryId.en, musicMediaId);
    expect(
      musicAfter.valueOrNull!.cues.first.startMs,
      equals(musicBefore.valueOrNull!.cues.first.startMs),
    );

    if (lastGoodEnvelope != null) {
      final oorRes = AudioSubtitleAligner.alignTimeline(
        envelope: lastGoodEnvelope,
        cues: _parseCues(rawCues, shiftMs: outOfRangeShiftMs),
      );
      expect(oorRes.isReliable, isFalse, reason: '$tierLabel accepted +${outOfRangeShiftMs}ms shift');
    }
  } finally {
    await srv.server.close(force: true);
    await bundle.closeAll();
    if (await tmpDir.exists()) {
      await tmpDir.delete(recursive: true);
    }
  }
}

final class _GatedEnvelopeExtractor implements MediaAudioEnvelopeExtractor {
  final Completer<void> started = Completer<void>();
  final Completer<Result<AudioSpeechEnvelope, EchoError>> release =
      Completer<Result<AudioSpeechEnvelope, EchoError>>();
  CancelToken? lastCancelToken;

  @override
  Future<Result<AudioSpeechEnvelope, EchoError>> extractSpeechEnvelope({
    required String sourceUri,
    int frameMs = 100,
    int maxDurationMs = 0,
    Map<String, String>? httpHeaders,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    List<AudioProbeWindow> probeWindows = const <AudioProbeWindow>[],
    List<AudioProbeWindow> fallbackProbeWindows = const <AudioProbeWindow>[],
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    lastCancelToken = cancelToken;
    if (!started.isCompleted) started.complete();
    final res = await release.future;
    if (cancelToken?.isCancelled ?? false) {
      return const Err<AudioSpeechEnvelope, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: 'cancelled'),
      );
    }
    return res;
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    '#263 1h multi-track sparse auto-align cold E2E (shifted-cue plan, <=10s per case, non-overwrite)',
    timeout: const Timeout(Duration(minutes: 3)),
    skip: _mkv1hPath.isEmpty || _manifest1hPath.isEmpty,
    (tester) async {
      await _runTier(
        tierLabel: '1h',
        mkvPath: _mkv1hPath,
        manifestPath: _manifest1hPath,
        budgetMs: 10000,
        coldE2eShiftsMs: const <int>[3600, -14200],
      );
    },
  );

  testWidgets(
    '#263 2h multi-track sparse auto-align cold E2E (shifted-cue plan, <=15s per case, non-overwrite)',
    timeout: const Timeout(Duration(minutes: 3)),
    skip: _mkv2hPath.isEmpty || _manifest2hPath.isEmpty,
    (tester) async {
      await _runTier(
        tierLabel: '2h',
        mkvPath: _mkv2hPath,
        manifestPath: _manifest2hPath,
        budgetMs: 15000,
        coldE2eShiftsMs: const <int>[12500, -18000],
      );
    },
  );

  testWidgets(
    '#263 SubtitleTrackManagerSheet UI guards in-flight cancel and media-switch late-write isolation',
    timeout: const Timeout(Duration(seconds: 45)),
    (tester) async {
      final tmpDir = await Directory.systemTemp.createTemp('echo_263_ui_guard_');
      final bundle = SqliteStorageBundle.open(
        rootDir: tmpDir,
        eventBus: DomainEventBus(),
      );
      await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.en);
      try {
        final rawCues = <Map<String, dynamic>>[
          {'index': 1, 'startMs': 5000, 'endMs': 7000, 'text': 'Line one.'},
          {'index': 2, 'startMs': 12000, 'endMs': 14000, 'text': 'Line two.'},
        ];
        final mediaA = await _importAndBind(
          bundle: bundle,
          title: 'media_A',
          sourceUri: 'smb://example.invalid/a.mkv',
          durationMs: 60000,
          srtBytes: _buildSrtBytes(rawCues),
        );
        final mediaB = await _importAndBind(
          bundle: bundle,
          title: 'media_B',
          sourceUri: 'smb://example.invalid/b.mkv',
          durationMs: 60000,
          srtBytes: _buildSrtBytes(rawCues, shiftMs: 4000),
        );
        final snapBBefore =
            await bundle.subtitleSnapshot.loadEffectiveSnapshot(StudyLibraryId.en, mediaB);
        final facade = PlayerSubtitleTrackFacade(
          bundle.subtitleRepositoryFor(StudyLibraryId.en),
        );
        final gated = _GatedEnvelopeExtractor();
        final updatedMediaIds = <String>[];

        Widget buildSheet(String mediaId) {
          return ProviderScope(
            overrides: <Override>[
              playerAudioEnvelopeExtractorProvider.overrideWithValue(gated),
            ],
            child: MaterialApp(
              theme: buildEchoTheme(
                EchoStyleRegistry.resolve(brightness: Brightness.light),
                Brightness.light,
              ),
              home: Scaffold(
                body: SubtitleTrackManagerSheet(
                  mediaId: mediaId,
                  repository: facade,
                  pickLocalSubtitle: () async => null,
                  onTrackUpdated: (t) => updatedMediaIds.add(t.mediaId),
                  sourceScheme: 'smb',
                  sourceUri: 'smb://example.invalid/$mediaId.mkv',
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(buildSheet(mediaA));
        await tester.pumpAndSettle();

        // Trigger auto-align for mediaA through the real UI button.
        final alignBtn = find.text('自动对齐');
        expect(alignBtn, findsOneWidget);
        await tester.tap(alignBtn);
        await tester.pump();
        await gated.started.future;
        expect(gated.lastCancelToken?.isCancelled, isFalse);

        // Switch active media from A -> B while A's extraction is still IN FLIGHT.
        await tester.pumpWidget(buildSheet(mediaB));
        await tester.pumpAndSettle();
        expect(gated.lastCancelToken?.isCancelled, isTrue);

        // Now release A's late response; B's snapshot MUST NOT be overwritten.
        gated.release.complete(
          Ok(
            AudioSpeechEnvelope.fromSpeechSpans(
              const <AudioSpeechSpan>[
                AudioSpeechSpan(startMs: 3000, endMs: 5000),
                AudioSpeechSpan(startMs: 10000, endMs: 12000),
              ],
              durationMs: 60000,
              isNeuralVad: true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(updatedMediaIds, isNot(contains(mediaB)));
        final snapBAfter =
            await bundle.subtitleSnapshot.loadEffectiveSnapshot(StudyLibraryId.en, mediaB);
        expect(
          snapBAfter.valueOrNull!.cues.first.startMs,
          equals(snapBBefore.valueOrNull!.cues.first.startMs),
        );
      } finally {
        await bundle.closeAll();
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      }
    },
  );
}
