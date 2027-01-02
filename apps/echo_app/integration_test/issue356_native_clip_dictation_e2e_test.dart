import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/adapters/media_kit_cas_backend.dart';
import 'package:echo_app/src/cas_audio_player.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';

import '../test/support/test_dictionary_port.dart';

/// Real native runtime E2E integration test for #356.
///
/// Generate the fixture reproducibly with:
///   `python tool/fixtures/generate_issue356_marker_mkv.py --output <mkv_path>`
/// Run on Windows with:
///   `cd apps/echo_app`
///   `flutter test -d windows integration_test/issue356_native_clip_dictation_e2e_test.dart \`
///   `  --dart-define=ECHO_356_MKV=<mkv_path> --reporter expanded`
///
/// Tracks:
///   Track 1: [1-3s]=440Hz, [4-6s]=880Hz, [7-9s]=1320Hz
///   Track 2: [1-3s]=660Hz, [4-6s]=440Hz, [7-9s]=880Hz
const String _markerMkvPath = String.fromEnvironment('ECHO_356_MKV');

const double _minRms = 0.05;
const double _minWinnerPower = 0.01;
const double _minDominanceRatio = 10.0;

final class _ToneAnalysis {
  const _ToneAnalysis({
    required this.dominantHz,
    required this.rms,
    required this.bestPower,
    required this.secondPower,
    required this.dominanceRatio,
    required this.sampleCount,
  });

  final double dominantHz;
  final double rms;
  final double bestPower;
  final double secondPower;
  final double dominanceRatio;
  final int sampleCount;
}

double _goertzelPower({
  required Uint8List pcm16Bytes,
  required int sampleRate,
  required double targetHz,
  int startSample = 0,
  int? endSample,
}) {
  final totalSamples = pcm16Bytes.length ~/ 2;
  final lo = startSample.clamp(0, totalSamples);
  final hi = (endSample ?? totalSamples).clamp(lo, totalSamples);
  final n = hi - lo;
  if (n <= 0) return 0.0;

  final bd = ByteData.sublistView(pcm16Bytes);
  final omega = 2.0 * math.pi * targetHz / sampleRate;
  final coeff = 2.0 * math.cos(omega);
  var sPrev = 0.0;
  var sPrev2 = 0.0;
  for (var i = lo; i < hi; i++) {
    final sample = bd.getInt16(i * 2, Endian.little) / 32768.0;
    final s = sample + coeff * sPrev - sPrev2;
    sPrev2 = sPrev;
    sPrev = s;
  }
  final power = sPrev2 * sPrev2 + sPrev * sPrev - coeff * sPrev * sPrev2;
  return power / (n * n);
}

double _windowRms({
  required Uint8List pcm16Bytes,
  required int sampleRate,
  int startSample = 0,
  int? endSample,
}) {
  final totalSamples = pcm16Bytes.length ~/ 2;
  final lo = startSample.clamp(0, totalSamples);
  final hi = (endSample ?? totalSamples).clamp(lo, totalSamples);
  final n = hi - lo;
  if (n <= 0) return 0.0;

  final bd = ByteData.sublistView(pcm16Bytes);
  var sumSq = 0.0;
  for (var i = lo; i < hi; i++) {
    final sample = bd.getInt16(i * 2, Endian.little) / 32768.0;
    sumSq += sample * sample;
  }
  return math.sqrt(sumSq / n);
}

/// Throws [StateError] when the window is too short/truncated, silent,
/// below minimum Goertzel power, or lacks a clear winning tone over the
/// second-strongest candidate. Never silently falls back to `candidatesHz.first`.
_ToneAnalysis _analyzeDominantFrequency({
  required Uint8List pcm16Bytes,
  required int sampleRate,
  required List<double> candidatesHz,
  required int minDurationMs,
  int startMs = 0,
  int? endMs,
  double minRms = _minRms,
  double minWinnerPower = _minWinnerPower,
  double minDominanceRatio = _minDominanceRatio,
}) {
  final totalSamples = pcm16Bytes.length ~/ 2;
  final s0 = (startMs * sampleRate) ~/ 1000;
  final s1 = endMs == null ? totalSamples : (endMs * sampleRate) ~/ 1000;
  final minSamples = (minDurationMs * sampleRate) ~/ 1000;
  if (s1 > totalSamples || (s1 - s0) < minSamples) {
    throw StateError(
      'PCM truncated: window=[$s0,$s1) totalSamples=$totalSamples '
      'minSamples=$minSamples bytes=${pcm16Bytes.length}',
    );
  }
  final rms = _windowRms(
    pcm16Bytes: pcm16Bytes,
    sampleRate: sampleRate,
    startSample: s0,
    endSample: s1,
  );
  if (rms < minRms) {
    throw StateError(
      'PCM silent or too quiet: rms=${rms.toStringAsFixed(5)} < $minRms',
    );
  }

  var bestHz = double.nan;
  var bestPower = -1.0;
  var secondPower = 0.0;
  for (final hz in candidatesHz) {
    final p = _goertzelPower(
      pcm16Bytes: pcm16Bytes,
      sampleRate: sampleRate,
      targetHz: hz,
      startSample: s0,
      endSample: s1,
    );
    if (p > bestPower) {
      secondPower = bestPower < 0 ? 0.0 : bestPower;
      bestPower = p;
      bestHz = hz;
    } else if (p > secondPower) {
      secondPower = p;
    }
  }
  if (bestHz.isNaN || bestPower < minWinnerPower) {
    throw StateError(
      'No tone met minimum power: bestHz=$bestHz '
      'bestPower=${bestPower.toStringAsFixed(5)} < $minWinnerPower',
    );
  }
  final ratio = secondPower <= 1e-12 ? double.infinity : bestPower / secondPower;
  if (ratio < minDominanceRatio) {
    throw StateError(
      'Ambiguous dominant tone: bestHz=$bestHz '
      'ratio=${ratio.toStringAsFixed(2)} < $minDominanceRatio',
    );
  }
  return _ToneAnalysis(
    dominantHz: bestHz,
    rms: rms,
    bestPower: bestPower,
    secondPower: secondPower,
    dominanceRatio: ratio,
    sampleCount: s1 - s0,
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    '#356 native scheduler-driven replay with hardened Goertzel oracle, silence/truncation negatives, real DB hash swap control, dual-track aid, delayMs, partial (#132), and gap exclusion',
    timeout: const Timeout(Duration(minutes: 2)),
    (tester) async {
      MediaKit.ensureInitialized();
      expect(
        _markerMkvPath,
        isNotEmpty,
        reason: 'Pass --dart-define=ECHO_356_MKV=/path/to/marker_dual_356.mkv',
      );
      final mkvFile = File(_markerMkvPath);
      expect(mkvFile.existsSync(), isTrue, reason: 'Missing MKV: $_markerMkvPath');

      // 0. Pure oracle negative controls: silence and truncated PCM MUST throw.
      const tones = <double>[440, 660, 880, 1320];
      final silencePcm = Uint8List(16000 * 2); // 1s of zeros
      expect(
        () => _analyzeDominantFrequency(
          pcm16Bytes: silencePcm,
          sampleRate: 16000,
          candidatesHz: tones,
          minDurationMs: 500,
        ),
        throwsStateError,
        reason: 'All-zero PCM must be rejected instead of returning 440 Hz',
      );
      final truncatedPcm = Uint8List(1600 * 2); // only 100ms
      expect(
        () => _analyzeDominantFrequency(
          pcm16Bytes: truncatedPcm,
          sampleRate: 16000,
          candidatesHz: tones,
          minDurationMs: 500,
        ),
        throwsStateError,
        reason: 'Truncated PCM must be rejected',
      );

      final tempDir = await Directory.systemTemp.createTemp('echo_356_native_');
      final root = await bootstrapEchoCompositionRoot(
        dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        storageRoot: tempDir,
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: Platform.isWindows
            ? HostOperatingSystem.windows
            : HostOperatingSystem.ios,
        hostFormFactor: Platform.isWindows
            ? DeviceFormFactor.desktop
            : DeviceFormFactor.phone,
        animateDictationBreathing: false,
      );
      final casPlayer = CasAudioBytesPlayer(
        storageRoot: tempDir,
        backendFactory: MediaKitCasPlaybackBackend.create,
      );
      addTearDown(() async {
        await casPlayer.dispose();
        await root.dispose();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final useCase = root.container.read(clipUseCaseProvider)!;
      final mediaRes = await root.bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'marker_dual_356',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: mkvFile.path,
        ),
      );
      expect(mediaRes.isOk, isTrue);
      final mediaId = mediaRes.valueOrNull!.id;
      final source = MediaSourceHandle(
        scheme: MediaSourceScheme.local,
        uri: mkvFile.path,
      );

      const cues = <PlayerCueItem>[
        PlayerCueItem(index: 1, startMs: 1000, endMs: 3000, text: 'alpha one'),
        PlayerCueItem(index: 2, startMs: 4000, endMs: 6000, text: 'bravo two'),
        PlayerCueItem(index: 3, startMs: 7000, endMs: 9000, text: 'charlie three'),
      ];

      Future<AtomicClipCommitResult> extractAndCommit({
        required String title,
        required int startMs,
        required int endMs,
        String? audioTrackId,
        int delayMs = 0,
        String? transcriptOverride,
      }) async {
        final segs = transcriptOverride != null
            ? const <ClipTranscriptSegment>[]
            : collectIntersectingClipSegments(
                cues: cues,
                startMs: startMs,
                endMs: endMs,
              );
        final res = await useCase.createClip(
          CreateClipCommand(
            libraryId: StudyLibraryId.en,
            mediaId: mediaId,
            source: source,
            title: title,
            startMs: startMs,
            endMs: endMs,
            transcriptText: transcriptOverride ?? '',
            segments: segs,
            audioTrackId: audioTrackId,
            delayMs: delayMs,
          ),
        );
        expect(res.isOk, isTrue, reason: 'native createClip failed for $title: ${res.errorOrNull}');
        return res.valueOrNull!;
      }

      // 1. Track 1 full cue [1000, 3000) -> 440 Hz ("alpha one")
      await extractAndCommit(title: 'full_cue', startMs: 1000, endMs: 3000, audioTrackId: '1');
      // 2. Track 1 partial-edge [2200, 4800) -> 440 Hz head + 880 Hz tail ("alpha one\nbravo two")
      await extractAndCommit(title: 'partial_cut', startMs: 2200, endMs: 4800, audioTrackId: '1');
      // 3. Track 2 [1000, 3000) -> 660 Hz ("track two marker")
      await extractAndCommit(
        title: 'track2_cue',
        startMs: 1000,
        endMs: 3000,
        audioTrackId: '2',
        transcriptOverride: 'track two marker',
      );
      // 4. Track 1 non-zero delayMs=+3000 on [4000, 6000) -> decodes [1000, 3000) = 440 Hz ("delayed marker")
      await extractAndCommit(
        title: 'delayed_cue',
        startMs: 4000,
        endMs: 6000,
        audioTrackId: '1',
        delayMs: 3000,
        transcriptOverride: 'delayed marker',
      );
      // 5. Gap / no-subtitle [3200, 3800) -> new dictation sentence MUST be "" (NOT scheduled)
      final gap = await extractAndCommit(
        title: 'My Custom Clip',
        startMs: 3200,
        endMs: 3800,
        audioTrackId: '1',
      );
      expect(gap.dictationItem.sentenceText, '');
      expect(gap.flashcard.frontText, 'My Custom Clip');

      final scheduler = DictationScheduler.forStudyLibrary(
        libraryId: StudyLibraryId.en,
        learningRecords: root.bundle.learningRecords,
        snapshotPort: root.bundle.subtitleSnapshot,
      );

      Future<Map<String, DictationQueueItem>> scheduleBySentence() async {
        final batchRes = await scheduler.scheduleBatch('en');
        expect(batchRes.isOk, isTrue);
        return <String, DictationQueueItem>{
          for (final item in batchRes.valueOrNull!) item.sentenceText: item,
        };
      }

      Future<({File file, Uint8List bytes})> resolveCas(DictationQueueItem item) async {
        expect(item.audioBlobHash, isNotNull);
        final blobRes = await root.bundle.assetLedger
            .getAssetBlob(StudyLibraryId.en, item.audioBlobHash!);
        expect(blobRes.isOk && blobRes.valueOrNull != null, isTrue);
        final file = root.bundle.paths
            .resolveRelativeFile(blobRes.valueOrNull!.localRelPath);
        final bytes = await file.readAsBytes();
        expect(bytes, isNotEmpty);
        return (file: file, bytes: bytes);
      }

      Future<Uint8List> decodeCasToPcm(File casFile, String label) async {
        final outFile = File('${tempDir.path}/pcm_$label.s16le');
        final pcmRes = await useCase.audioExtractionPort.extractPcm16(
          PcmExtractionRequest(
            source: MediaSourceHandle(
              scheme: MediaSourceScheme.local,
              uri: casFile.path,
            ),
            outputPath: outFile.path,
            sampleRateHz: 16000,
            maxDurationMs: 10000,
          ),
        );
        expect(pcmRes.isOk, isTrue, reason: 'native extractPcm16 failed for ${casFile.path}: ${pcmRes.errorOrNull}');
        return File(pcmRes.valueOrNull!.outputPath).readAsBytes();
      }

      Future<void> verifyScheduledAudioOracle(Map<String, DictationQueueItem> bySentence) async {
        expect(bySentence.keys, isNot(contains('My Custom Clip')));
        final alphaCas = await resolveCas(bySentence['alpha one']!);
        final partialCas = await resolveCas(bySentence['alpha one\nbravo two']!);
        final track2Cas = await resolveCas(bySentence['track two marker']!);
        final delayedCas = await resolveCas(bySentence['delayed marker']!);

        final alphaPcm = await decodeCasToPcm(alphaCas.file, 'alpha');
        final partialPcm = await decodeCasToPcm(partialCas.file, 'partial');
        final track2Pcm = await decodeCasToPcm(track2Cas.file, 'track2');
        final delayedPcm = await decodeCasToPcm(delayedCas.file, 'delayed');

        final a = _analyzeDominantFrequency(
          pcm16Bytes: alphaPcm, sampleRate: 16000, candidatesHz: tones, minDurationMs: 1500,
        );
        final ph = _analyzeDominantFrequency(
          pcm16Bytes: partialPcm, sampleRate: 16000, candidatesHz: tones, minDurationMs: 500, startMs: 0, endMs: 700,
        );
        final pt = _analyzeDominantFrequency(
          pcm16Bytes: partialPcm, sampleRate: 16000, candidatesHz: tones, minDurationMs: 500, startMs: 1900, endMs: 2500,
        );
        final t2 = _analyzeDominantFrequency(
          pcm16Bytes: track2Pcm, sampleRate: 16000, candidatesHz: tones, minDurationMs: 1500,
        );
        final d = _analyzeDominantFrequency(
          pcm16Bytes: delayedPcm, sampleRate: 16000, candidatesHz: tones, minDurationMs: 1500,
        );

        if (a.dominantHz != 440) throw StateError('alpha expected 440, got ${a.dominantHz}');
        if (ph.dominantHz != 440) throw StateError('partial head expected 440, got ${ph.dominantHz}');
        if (pt.dominantHz != 880) throw StateError('partial tail expected 880, got ${pt.dominantHz}');
        if (t2.dominantHz != 660) throw StateError('track2 expected 660, got ${t2.dominantHz}');
        if (d.dominantHz != 440) throw StateError('delayed expected 440, got ${d.dominantHz}');
      }

      Future<int> playRealCasBytes(Uint8List bytes, String label) async {
        final done = Completer<bool>();
        final sub = casPlayer.completedStream.listen((ok) {
          if (!done.isCompleted) done.complete(ok);
        });
        final sw = Stopwatch()..start();
        final playRes = await casPlayer.playBytesWithResult(bytes, 1.0, volume: 0.0);
        expect(playRes.isOk, isTrue, reason: 'CasAudioBytesPlayer failed for $label');
        final ok = await done.future.timeout(const Duration(seconds: 12));
        sw.stop();
        await sub.cancel();
        expect(ok, isTrue);
        return sw.elapsedMilliseconds;
      }

      // 1. Clean green pass via DictationScheduler.
      final bySentence = await scheduleBySentence();
      expect(
        bySentence.keys,
        containsAll(<String>[
          'alpha one',
          'alpha one\nbravo two',
          'track two marker',
          'delayed marker',
        ]),
      );
      await verifyScheduledAudioOracle(bySentence);

      // 2. Real persisted-DB swap negative control: swap alpha & track2 audioBlobHash
      //    inside SQLite (both dictation_items and Source-1 flashcards, since the
      //    scheduler resolves Source-1 clip flashcards before intensive rows),
      //    re-run the EXACT same scheduler + oracle (MUST fail), then restore.
      final listRes = await root.bundle.learningRecords.listDictationItems(StudyLibraryId.en);
      expect(listRes.isOk, isTrue);
      final alphaRow = listRes.valueOrNull!.firstWhere((r) => r.sentenceText == 'alpha one');
      final track2Row = listRes.valueOrNull!.firstWhere((r) => r.sentenceText == 'track two marker');
      final origAlphaHash = alphaRow.audioBlobHash;
      final origTrack2Hash = track2Row.audioBlobHash;
      expect(origAlphaHash, isNotNull);
      expect(origTrack2Hash, isNotNull);
      expect(origAlphaHash, isNot(equals(origTrack2Hash)));

      final cardsRes = await root.bundle.learningRecords.listFlashcards(StudyLibraryId.en);
      expect(cardsRes.isOk, isTrue);
      final alphaCard = cardsRes.valueOrNull!.firstWhere((c) => c.contextSentence == 'alpha one');
      final track2Card = cardsRes.valueOrNull!.firstWhere((c) => c.contextSentence == 'track two marker');

      Future<void> writePairHashes(String alphaHash, String track2Hash) async {
        final ts = DateTime.now().toUtc().millisecondsSinceEpoch;
        expect(
          (await root.bundle.learningRecords.saveDictationItem(
            StudyLibraryId.en,
            DictationItemRecord(
              id: alphaRow.id,
              languageCode: alphaRow.languageCode,
              sourceKind: alphaRow.sourceKind,
              sentenceText: alphaRow.sentenceText,
              clipId: alphaRow.clipId,
              mediaId: alphaRow.mediaId,
              audioBlobHash: alphaHash,
              mistakeCount: alphaRow.mistakeCount,
              updatedAt: ts,
            ),
          )).isOk,
          isTrue,
        );
        expect(
          (await root.bundle.learningRecords.saveDictationItem(
            StudyLibraryId.en,
            DictationItemRecord(
              id: track2Row.id,
              languageCode: track2Row.languageCode,
              sourceKind: track2Row.sourceKind,
              sentenceText: track2Row.sentenceText,
              clipId: track2Row.clipId,
              mediaId: track2Row.mediaId,
              audioBlobHash: track2Hash,
              mistakeCount: track2Row.mistakeCount,
              updatedAt: ts,
            ),
          )).isOk,
          isTrue,
        );
        FlashcardRecord copyCardWithHash(FlashcardRecord c, String h) =>
            FlashcardRecord(
              id: c.id,
              languageCode: c.languageCode,
              cardType: c.cardType,
              frontText: c.frontText,
              backMeaning: c.backMeaning,
              contextSentence: c.contextSentence,
              contextTrans: c.contextTrans,
              mediaId: c.mediaId,
              clipId: c.clipId,
              timestampMs: c.timestampMs,
              audioBlobHash: h,
              thumbBlobHash: c.thumbBlobHash,
              cefrLevel: c.cefrLevel,
              status: c.status,
              fsrsStability: c.fsrsStability,
              fsrsDifficulty: c.fsrsDifficulty,
              dueAt: c.dueAt,
              reps: c.reps,
              lapses: c.lapses,
              updatedAt: ts,
            );
        expect(
          (await root.bundle.learningRecords.saveFlashcard(
            StudyLibraryId.en,
            copyCardWithHash(alphaCard, alphaHash),
          )).isOk,
          isTrue,
        );
        expect(
          (await root.bundle.learningRecords.saveFlashcard(
            StudyLibraryId.en,
            copyCardWithHash(track2Card, track2Hash),
          )).isOk,
          isTrue,
        );
      }

      var dbSwapDetected = false;
      try {
        await writePairHashes(origTrack2Hash!, origAlphaHash!);
        final swappedSchedule = await scheduleBySentence();
        await expectLater(
          verifyScheduledAudioOracle(swappedSchedule),
          throwsStateError,
        );
        dbSwapDetected = true;
      } finally {
        await writePairHashes(origAlphaHash!, origTrack2Hash!);
      }
      expect(dbSwapDetected, isTrue);

      // Re-verify restored DB passes the exact same scheduler + oracle.
      final restoredBySentence = await scheduleBySentence();
      await verifyScheduledAudioOracle(restoredBySentence);

      // 3. Collect detailed oracle stats & verify real libmpv playback for every scheduled item.
      final alphaCas = await resolveCas(restoredBySentence['alpha one']!);
      final partialCas = await resolveCas(restoredBySentence['alpha one\nbravo two']!);
      final track2Cas = await resolveCas(restoredBySentence['track two marker']!);
      final delayedCas = await resolveCas(restoredBySentence['delayed marker']!);

      final a = _analyzeDominantFrequency(
        pcm16Bytes: await decodeCasToPcm(alphaCas.file, 'alpha_final'),
        sampleRate: 16000,
        candidatesHz: tones,
        minDurationMs: 1500,
      );
      final ph = _analyzeDominantFrequency(
        pcm16Bytes: await decodeCasToPcm(partialCas.file, 'partial_final'),
        sampleRate: 16000,
        candidatesHz: tones,
        minDurationMs: 500,
        startMs: 0,
        endMs: 700,
      );
      final pt = _analyzeDominantFrequency(
        pcm16Bytes: await decodeCasToPcm(partialCas.file, 'partial_final'),
        sampleRate: 16000,
        candidatesHz: tones,
        minDurationMs: 500,
        startMs: 1900,
        endMs: 2500,
      );
      final t2 = _analyzeDominantFrequency(
        pcm16Bytes: await decodeCasToPcm(track2Cas.file, 'track2_final'),
        sampleRate: 16000,
        candidatesHz: tones,
        minDurationMs: 1500,
      );
      final d = _analyzeDominantFrequency(
        pcm16Bytes: await decodeCasToPcm(delayedCas.file, 'delayed_final'),
        sampleRate: 16000,
        candidatesHz: tones,
        minDurationMs: 1500,
      );

      final alphaMs = await playRealCasBytes(alphaCas.bytes, 'alpha');
      final partialMs = await playRealCasBytes(partialCas.bytes, 'partial');
      final track2Ms = await playRealCasBytes(track2Cas.bytes, 'track2');
      final delayedMs = await playRealCasBytes(delayedCas.bytes, 'delayed');

      Map<String, Object?> stat(_ToneAnalysis x, int bytes, int playedMs) => {
            'hz': x.dominantHz,
            'rms': double.parse(x.rms.toStringAsFixed(4)),
            'power': double.parse(x.bestPower.toStringAsFixed(4)),
            'ratio': x.dominanceRatio.isInfinite
                ? 'inf'
                : double.parse(x.dominanceRatio.toStringAsFixed(1)),
            'samples': x.sampleCount,
            'bytes': bytes,
            'playedMs': playedMs,
          };

      // ignore: avoid_print
      print('[E356_ORACLE] ${jsonEncode(<String, Object?>{
        'alpha': stat(a, alphaCas.bytes.length, alphaMs),
        'partialHead': stat(ph, partialCas.bytes.length, partialMs),
        'partialTail': stat(pt, partialCas.bytes.length, partialMs),
        'track2': stat(t2, track2Cas.bytes.length, track2Ms),
        'delayed': stat(d, delayedCas.bytes.length, delayedMs),
        'gapScheduled': false,
        'silenceRejected': true,
        'truncatedRejected': true,
        'realDbSwapRejected': dbSwapDetected,
        'restoredDbVerified': true,
      })}');
    },
  );
}
