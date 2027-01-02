import 'dart:math' as math;

import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:test/test.dart';

({
  List<AudioSpeechSpan> allSpans,
  List<ParsedSubtitleCue> cues,
  int durationMs,
}) _buildEpisode({
  required int durationMs,
  required int cueCount,
  required int shiftMs,
  double scale = 1.0,
  int adBreakAtMs = -1,
  int adBreakDurationMs = 0,
  int seed = 0x1234567,
  bool simulateTvBgmHold = false,
}) {
  final spans = <AudioSpeechSpan>[];
  final cues = <ParsedSubtitleCue>[];
  final stepMs = (durationMs - 40000) ~/ cueCount;

  var state = seed;
  int nextRand(int max) {
    state = (state * 1103515245 + 12345) & 0x7fffffff;
    return state % max;
  }

  var cursor = 12000;
  var idx = 1;
  for (var i = 0; i < cueCount; i++) {
    final gap = 500 + nextRand(stepMs > 600 ? stepMs : 600);
    final dur = 1100 + nextRand(2300);
    final subStart = cursor + gap;
    final subEnd = subStart + dur;
    cursor = subEnd;
    if (subEnd + 20000 >= durationMs) break;

    final extra = (adBreakAtMs > 0 && subStart >= adBreakAtMs)
        ? adBreakDurationMs
        : 0;
    final audioStart = (subStart * scale).round() + shiftMs + extra;
    final audioEnd = (subEnd * scale).round() + shiftMs + extra;

    if (simulateTvBgmHold) {
      final kind = nextRand(100);
      if (kind < 20) {
        if (audioStart >= 0 && audioEnd <= durationMs) {
          spans.add(AudioSpeechSpan(startMs: audioStart, endMs: audioEnd));
        }
        continue;
      }
      if (kind < 32) {
        cues.add(
          ParsedSubtitleCue(
            index: idx++,
            startMs: subStart,
            endMs: subEnd + 400,
            text: '[Music playing]',
          ),
        );
        continue;
      }
      final vadS = audioStart + 50 + nextRand(70);
      final vadE = audioEnd - 300 - nextRand(200);
      if (vadS >= 0 && vadE <= durationMs && vadE > vadS + 250) {
        spans.add(AudioSpeechSpan(startMs: vadS, endMs: vadE));
      }
      final jitter = nextRand(320) - 160;
      cues.add(
        ParsedSubtitleCue(
          index: idx++,
          startMs: (subStart - 60 + jitter).clamp(0, durationMs),
          endMs: (subEnd + 450 + jitter).clamp(200, durationMs),
          text: 'TV dialogue line $idx.',
        ),
      );
    } else {
      if (audioStart >= 0 && audioEnd <= durationMs) {
        spans.add(AudioSpeechSpan(startMs: audioStart, endMs: audioEnd));
      }
      cues.add(
        ParsedSubtitleCue(
          index: idx++,
          startMs: subStart,
          endMs: subEnd,
          text: 'Dialogue line $idx.',
        ),
      );
    }
  }

  return (allSpans: spans, cues: cues, durationMs: durationMs);
}

AudioSpeechEnvelope _sliceSparseEnvelope({
  required List<AudioSpeechSpan> allSpans,
  required List<AudioProbeWindow> windows,
  int keyframeLeadOffsetMs = 0,
  Set<int> silenceWindowIndices = const <int>{},
}) {
  final probeWindows = <AudioSpeechWindow>[];
  for (var i = 0; i < windows.length; i++) {
    final w = windows[i];
    final actualStart = (w.targetStartMs - keyframeLeadOffsetMs).clamp(0, 1 << 30);
    final actualEnd = actualStart + w.durationMs;
    final clipped = <AudioSpeechSpan>[];
    if (!silenceWindowIndices.contains(i)) {
      for (final s in allSpans) {
        if (s.endMs <= actualStart || s.startMs >= actualEnd) continue;
        final lo = s.startMs < actualStart ? actualStart : s.startMs;
        final hi = s.endMs > actualEnd ? actualEnd : s.endMs;
        if (hi > lo) {
          clipped.add(AudioSpeechSpan(startMs: lo, endMs: hi));
        }
      }
    }
    probeWindows.add(
      AudioSpeechWindow(
        startMs: actualStart,
        durationMs: w.durationMs,
        speechSpans: clipped,
        isNeuralVad: true,
      ),
    );
  }
  return AudioSpeechEnvelope.fromProbeWindows(probeWindows, frameMs: 100);
}

void main() {
  group('AudioSubtitleAligner sparse multi-anchor alignment (#263)', () {
    test('planProbeWindows skips short media and selects 3 primary + 2 fallback anchors for 1h/2h media', () {
      final shortEp = _buildEpisode(
        durationMs: 2 * 60 * 1000,
        cueCount: 30,
        shiftMs: 0,
      );
      final shortPlan = AudioSubtitleAligner.planProbeWindows(
        cues: shortEp.cues,
        mediaDurationMs: shortEp.durationMs,
      );
      expect(shortPlan.primary, isEmpty);
      expect(shortPlan.fallback, isEmpty);

      final hourEp = _buildEpisode(
        durationMs: 60 * 60 * 1000,
        cueCount: 750,
        shiftMs: 0,
      );
      final hourPlan = AudioSubtitleAligner.planProbeWindows(
        cues: hourEp.cues,
        mediaDurationMs: hourEp.durationMs,
      );
      expect(hourPlan.primary, hasLength(3));
      expect(hourPlan.fallback, hasLength(2));
      for (final w in hourPlan.primary) {
        expect(w.durationMs, AudioSubtitleAligner.sparseDefaultWindowDurationMs);
        expect(w.targetStartMs, greaterThanOrEqualTo(4 * 60 * 1000));
        expect(w.targetStartMs, lessThanOrEqualTo(56 * 60 * 1000));
      }
      expect(hourPlan.primary[0].targetStartMs, lessThan(hourPlan.primary[1].targetStartMs));
      expect(hourPlan.primary[1].targetStartMs, lessThan(hourPlan.primary[2].targetStartMs));
    });

    test('accurately aligns 1-hour track across 0ms, +3.6s, +55s, -2.4s, -48s within <= 200ms', () {
      for (final shiftMs in const <int>[0, 3600, 55000, -2400, -48000]) {
        final ep = _buildEpisode(
          durationMs: 60 * 60 * 1000,
          cueCount: 780,
          shiftMs: shiftMs,
        );
        final plan = AudioSubtitleAligner.planProbeWindows(
          cues: ep.cues,
          mediaDurationMs: ep.durationMs,
        );
        final env = _sliceSparseEnvelope(
          allSpans: ep.allSpans,
          windows: plan.primary,
        );

        final sw = Stopwatch()..start();
        final res = AudioSubtitleAligner.alignTimeline(
          envelope: env,
          cues: ep.cues,
        );
        sw.stop();

        expect(res.isReliable, isTrue, reason: 'shift=$shiftMs conf=${res.confidence}');
        expect(
          (res.globalOffsetMs - shiftMs).abs(),
          lessThanOrEqualTo(200),
          reason: 'shift=$shiftMs got=${res.globalOffsetMs}',
        );
        expect(res.scale, closeTo(1.0, 0.001));
        expect(res.segmentCount, 1);
        expect(sw.elapsedMilliseconds, lessThan(500));
      }
    });

    test('accurately aligns 2-hour movie across +12.5s and -18.0s with non-exact keyframe actualStartMs', () {
      for (final shiftMs in const <int>[12500, -18000]) {
        final ep = _buildEpisode(
          durationMs: 120 * 60 * 1000,
          cueCount: 1500,
          shiftMs: shiftMs,
          seed: 0x7712345,
        );
        final plan = AudioSubtitleAligner.planProbeWindows(
          cues: ep.cues,
          mediaDurationMs: ep.durationMs,
        );
        // Simulate hr-seek=no landing 1730ms early on a video keyframe.
        final env = _sliceSparseEnvelope(
          allSpans: ep.allSpans,
          windows: plan.primary,
          keyframeLeadOffsetMs: 1730,
        );

        final res = AudioSubtitleAligner.alignTimeline(
          envelope: env,
          cues: ep.cues,
        );
        expect(res.isReliable, isTrue, reason: 'shift=$shiftMs conf=${res.confidence}');
        expect(
          (res.globalOffsetMs - shiftMs).abs(),
          lessThanOrEqualTo(200),
          reason: 'shift=$shiftMs got=${res.globalOffsetMs}',
        );
      }
    });

    test('eliminates early plateau bias on 1h TV BGM-faded VAD + trailing holds', () {
      for (final shiftMs in const <int>[3600, -3600]) {
        final ep = _buildEpisode(
          durationMs: 60 * 60 * 1000,
          cueCount: 820,
          shiftMs: shiftMs,
          seed: 0x9e3779b9,
          simulateTvBgmHold: true,
        );
        final plan = AudioSubtitleAligner.planProbeWindows(
          cues: ep.cues,
          mediaDurationMs: ep.durationMs,
        );
        final env = _sliceSparseEnvelope(
          allSpans: ep.allSpans,
          windows: plan.primary,
        );

        final res = AudioSubtitleAligner.alignTimeline(
          envelope: env,
          cues: ep.cues,
        );
        expect(res.isReliable, isTrue, reason: 'shift=$shiftMs conf=${res.confidence}');
        expect(
          (res.globalOffsetMs - shiftMs).abs(),
          lessThanOrEqualTo(200),
          reason: 'shift=$shiftMs got=${res.globalOffsetMs}',
        );
      }
    });

    test('succeeds when one of 3 probe windows lands on pure music/silence', () {
      final ep = _buildEpisode(
        durationMs: 60 * 60 * 1000,
        cueCount: 780,
        shiftMs: 4200,
      );
      final plan = AudioSubtitleAligner.planProbeWindows(
        cues: ep.cues,
        mediaDurationMs: ep.durationMs,
      );
      final env = _sliceSparseEnvelope(
        allSpans: ep.allSpans,
        windows: plan.primary,
        silenceWindowIndices: const <int>{1},
      );

      final res = AudioSubtitleAligner.alignTimeline(
        envelope: env,
        cues: ep.cues,
      );
      expect(res.isReliable, isTrue);
      expect((res.globalOffsetMs - 4200).abs(), lessThanOrEqualTo(200));
    });

    test('detects standard 25/23.976 framerate drift across sparse anchors', () {
      const targetScale = 25.0 / 23.976023976;
      final ep = _buildEpisode(
        durationMs: 60 * 60 * 1000,
        cueCount: 780,
        shiftMs: -1500,
        scale: targetScale,
      );
      final plan = AudioSubtitleAligner.planProbeWindows(
        cues: ep.cues,
        mediaDurationMs: ep.durationMs,
      );
      final env = _sliceSparseEnvelope(
        allSpans: ep.allSpans,
        windows: plan.primary,
      );

      final res = AudioSubtitleAligner.alignTimeline(
        envelope: env,
        cues: ep.cues,
      );
      expect(res.isReliable, isTrue, reason: 'conf=${res.confidence}');
      expect(res.scale, closeTo(targetScale, 0.002));
      expect((res.globalOffsetMs - (-1500)).abs(), lessThanOrEqualTo(250));
    });

    test('fails closed on mid-episode ad-break cut jump instead of writing bad constant shift', () {
      final ep = _buildEpisode(
        durationMs: 60 * 60 * 1000,
        cueCount: 780,
        shiftMs: 1200,
        adBreakAtMs: 26 * 60 * 1000,
        adBreakDurationMs: 9000,
      );
      final plan = AudioSubtitleAligner.planProbeWindows(
        cues: ep.cues,
        mediaDurationMs: ep.durationMs,
      );
      final env = _sliceSparseEnvelope(
        allSpans: ep.allSpans,
        windows: plan.primary,
      );

      final res = AudioSubtitleAligner.alignTimeline(
        envelope: env,
        cues: ep.cues,
      );
      expect(res.isReliable, isFalse);
    });

    test('fails closed on wrong-episode subtitles and out-of-range +180s shift', () {
      final epA = _buildEpisode(
        durationMs: 60 * 60 * 1000,
        cueCount: 780,
        shiftMs: 0,
        seed: 0x111111,
      );
      final epB = _buildEpisode(
        durationMs: 60 * 60 * 1000,
        cueCount: 780,
        shiftMs: 0,
        seed: 0x999999,
      );
      final planB = AudioSubtitleAligner.planProbeWindows(
        cues: epB.cues,
        mediaDurationMs: epB.durationMs,
      );
      final wrongEnv = _sliceSparseEnvelope(
        allSpans: epA.allSpans,
        windows: planB.primary,
      );
      final wrongRes = AudioSubtitleAligner.alignTimeline(
        envelope: wrongEnv,
        cues: epB.cues,
      );
      expect(wrongRes.isReliable, isFalse);

      final farEp = _buildEpisode(
        durationMs: 60 * 60 * 1000,
        cueCount: 780,
        shiftMs: 180000,
      );
      final farPlan = AudioSubtitleAligner.planProbeWindows(
        cues: farEp.cues,
        mediaDurationMs: farEp.durationMs,
      );
      final farEnv = _sliceSparseEnvelope(
        allSpans: farEp.allSpans,
        windows: farPlan.primary,
      );
      final farRes = AudioSubtitleAligner.alignTimeline(
        envelope: farEnv,
        cues: farEp.cues,
        maxShiftMs: 120000,
      );
      expect(farRes.isReliable, isFalse);
    });

    test(
      'aligns reliably under realistic TV/BGM conditions (trailing hold, SDH cues, BGM masking, unsubtitled chatter) without mis-shifting 0ms cues (#263)',
      () {
        final rng = math.Random(0x263B6);
        const durationMs = 55 * 60 * 1000;
        const trueShiftMs = -14300;
        final allSpans = <AudioSpeechSpan>[];
        final cues = <ParsedSubtitleCue>[];
        var t = 25000;
        var cueIdx = 1;
        while (t < durationMs - 25000) {
          final spDur = 700 + rng.nextInt(2600);
          final start = t;
          final end = t + spDur;
          // 14% BGM masking misses speech, 8% BGM false-positive spans
          if (rng.nextDouble() >= 0.14) {
            allSpans.add(AudioSpeechSpan(startMs: start, endMs: end));
          }
          // 20% unsubtitled chatter; remaining cues carry +450ms hold & ±180ms jitter
          if (rng.nextDouble() >= 0.20) {
            final jit = rng.nextInt(361) - 180;
            final hold = 200 + rng.nextInt(350);
            final cs = math.max<int>(0, start - trueShiftMs + jit);
            cues.add(
              ParsedSubtitleCue(
                index: cueIdx++,
                startMs: cs,
                endMs: cs + spDur + hold,
                text: 'Line $cueIdx spoken dialogue text with typical length.',
              ),
            );
          }
          if (rng.nextDouble() < 0.15) {
            final sdhS = math.max<int>(0, end - trueShiftMs + 200);
            cues.add(
              ParsedSubtitleCue(
                index: cueIdx++,
                startMs: sdhS,
                endMs: sdhS + 1600,
                text: '[upbeat music playing]',
              ),
            );
          }
          final gap = rng.nextDouble() < 0.12
              ? 4500 + rng.nextInt(5500)
              : 400 + rng.nextInt(2200);
          if (gap > 2000 && rng.nextDouble() < 0.08) {
            allSpans.add(
              AudioSpeechSpan(
                startMs: end + 400,
                endMs: end + 400 + 600 + rng.nextInt(900),
              ),
            );
          }
          t = end + gap;
        }

        final plan = AudioSubtitleAligner.planProbeWindows(
          cues: cues,
          mediaDurationMs: durationMs,
        );
        final env = _sliceSparseEnvelope(
          allSpans: allSpans,
          windows: plan.primary,
        );
        final res = AudioSubtitleAligner.alignTimeline(
          envelope: env,
          cues: cues,
        );
        expect(res.isReliable, isTrue, reason: res.diagnosticSummary);
        expect(
          (res.globalOffsetMs - trueShiftMs).abs(),
          lessThanOrEqualTo(250),
          reason: res.diagnosticSummary,
        );
        expect(res.diagnosticSummary, contains('mode=sparse'));
        expect(res.diagnosticSummary, contains('perWin='));
      },
    );

    test(
      'rejects single-cue-per-window coincidental wrong-episode match while accepting sparse legitimate multi-cue windows (#263)',
      () {
        // Deterministic counterexample mirroring 1h wrong_ep in task-1189:
        // 3 windows, each containing only 1 isolated short cue coincidentally
        // matching a speech burst at the same lag (+49625ms).
        final negWindows = <AudioSpeechWindow>[
          const AudioSpeechWindow(
            startMs: 50000,
            durationMs: 40000,
            speechSpans: <AudioSpeechSpan>[
              AudioSpeechSpan(startMs: 65700, endMs: 68200),
            ],
          ),
          const AudioSpeechWindow(
            startMs: 550000,
            durationMs: 40000,
            speechSpans: <AudioSpeechSpan>[
              AudioSpeechSpan(startMs: 565700, endMs: 568400),
            ],
          ),
          const AudioSpeechWindow(
            startMs: 1200000,
            durationMs: 40000,
            speechSpans: <AudioSpeechSpan>[
              AudioSpeechSpan(startMs: 1215700, endMs: 1218300),
            ],
          ),
        ];
        final singleCuePerWin = <ParsedSubtitleCue>[
          const ParsedSubtitleCue(index: 1, startMs: 16075, endMs: 18575, text: 'A'),
          const ParsedSubtitleCue(index: 2, startMs: 516075, endMs: 518775, text: 'B'),
          const ParsedSubtitleCue(index: 3, startMs: 1166075, endMs: 1168675, text: 'C'),
        ];
        final negRes = AudioSubtitleAligner.alignTimeline(
          envelope: AudioSpeechEnvelope.fromProbeWindows(negWindows),
          cues: singleCuePerWin,
        );
        expect(negRes.isReliable, isFalse, reason: negRes.diagnosticSummary);

        // Legitimate sparse positive: 1 silent/music window + 2 sparse dialogue
        // windows each carrying 3 varied sentences shifted by -5200ms.
        const shiftMs = -5200;
        final posSpans = <AudioSpeechSpan>[
          const AudioSpeechSpan(startMs: 505000, endMs: 508200),
          const AudioSpeechSpan(startMs: 513100, endMs: 515900),
          const AudioSpeechSpan(startMs: 521800, endMs: 525400),
          const AudioSpeechSpan(startMs: 1806000, endMs: 1809000),
          const AudioSpeechSpan(startMs: 1814900, endMs: 1817600),
          const AudioSpeechSpan(startMs: 1824200, endMs: 1827500),
        ];
        final posWindows = <AudioSpeechWindow>[
          AudioSpeechWindow(
            startMs: 500000,
            durationMs: 40000,
            speechSpans: posSpans.sublist(0, 3),
          ),
          const AudioSpeechWindow(
            startMs: 1150000,
            durationMs: 40000,
            speechSpans: <AudioSpeechSpan>[],
          ),
          AudioSpeechWindow(
            startMs: 1800000,
            durationMs: 40000,
            speechSpans: posSpans.sublist(3, 6),
          ),
        ];
        final posCues = <ParsedSubtitleCue>[
          for (var i = 0; i < posSpans.length; i++)
            ParsedSubtitleCue(
              index: i + 1,
              startMs: posSpans[i].startMs - shiftMs,
              endMs: posSpans[i].endMs - shiftMs,
              text: 'Sparse legitimate spoken line number ${i + 1}.',
            ),
        ];
        final posRes = AudioSubtitleAligner.alignTimeline(
          envelope: AudioSpeechEnvelope.fromProbeWindows(posWindows),
          cues: posCues,
        );
        expect(posRes.isReliable, isTrue, reason: posRes.diagnosticSummary);
        expect(
          (posRes.globalOffsetMs - shiftMs).abs(),
          lessThanOrEqualTo(250),
          reason: posRes.diagnosticSummary,
        );
        expect(posRes.diagnosticSummary, contains('mcWins=2'));
      },
    );
  });
}
