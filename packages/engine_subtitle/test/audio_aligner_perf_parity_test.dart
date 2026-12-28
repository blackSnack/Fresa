import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:test/test.dart';

({AudioSpeechEnvelope env, List<ParsedSubtitleCue> cues}) _buildScenario({
  required int durationMs,
  required int cueCount,
  required int shiftMs,
  double scale = 1.0,
  int adBreakAtMs = -1,
  int adBreakDurationMs = 0,
}) {
  final spans = <AudioSpeechSpan>[];
  final cues = <ParsedSubtitleCue>[];
  final stepMs = (durationMs - 20000) ~/ cueCount;

  // Deterministic pseudo-random speech durations so autocorrelation is sharp.
  var seed = 0x1234567;
  int nextRand(int max) {
    seed = (seed * 1103515245 + 12345) & 0x7fffffff;
    return seed % max;
  }

  var cursor = 4000;
  for (var i = 0; i < cueCount; i++) {
    final gap = 600 + nextRand(stepMs);
    final dur = 900 + nextRand(2200);
    final subStart = cursor + gap;
    final subEnd = subStart + dur;
    cursor = subEnd;
    if (subEnd + 15000 >= durationMs) break;

    final extra = (adBreakAtMs > 0 && subStart >= adBreakAtMs)
        ? adBreakDurationMs
        : 0;
    final audioStart = (subStart * scale).round() + shiftMs + extra;
    final audioEnd = (subEnd * scale).round() + shiftMs + extra;
    if (audioStart >= 0 && audioEnd <= durationMs) {
      spans.add(AudioSpeechSpan(startMs: audioStart, endMs: audioEnd));
    }
    cues.add(ParsedSubtitleCue(
      index: i + 1,
      startMs: subStart,
      endMs: subEnd,
      text: 'Dialogue line ${i + 1}',
    ));
  }

  final env = AudioSpeechEnvelope.fromSpeechSpans(
    spans,
    durationMs: durationMs,
    frameMs: 100,
    isNeuralVad: true,
  );
  return (env: env, cues: cues);
}

void main() {
  group('AudioSubtitleAligner accuracy & sign parity (#230)', () {
    test('detects positive and negative constant offsets accurately on 45m track', () {
      final pos = _buildScenario(
        durationMs: 45 * 60 * 1000,
        cueCount: 600,
        shiftMs: 3400,
      );
      final posRes = AudioSubtitleAligner.alignTimeline(
        envelope: pos.env,
        cues: pos.cues,
      );
      expect(posRes.isReliable, isTrue);
      expect(posRes.globalOffsetMs, closeTo(3400, 150));
      expect(posRes.scale, closeTo(1.0, 0.001));
      expect(posRes.segmentCount, 1);

      final neg = _buildScenario(
        durationMs: 45 * 60 * 1000,
        cueCount: 600,
        shiftMs: -2800,
      );
      final negRes = AudioSubtitleAligner.alignTimeline(
        envelope: neg.env,
        cues: neg.cues,
      );
      expect(negRes.isReliable, isTrue);
      expect(negRes.globalOffsetMs, closeTo(-2800, 150));
      expect(negRes.scale, closeTo(1.0, 0.001));
      expect(negRes.segmentCount, 1);
    });

    test('detects 25/23.976 framerate drift across 45m track', () {
      const targetScale = 25.0 / 23.976;
      final drift = _buildScenario(
        durationMs: 50 * 60 * 1000,
        cueCount: 550,
        shiftMs: -1500,
        scale: targetScale,
      );
      final res = AudioSubtitleAligner.alignTimeline(
        envelope: drift.env,
        cues: drift.cues,
      );
      expect(res.isReliable, isTrue);
      expect(res.scale, closeTo(targetScale, 0.002));
      expect(res.globalOffsetMs, closeTo(-1500, 250));
    });

    test('detects mid-episode ad-break split via ALASS DP', () {
      final split = _buildScenario(
        durationMs: 45 * 60 * 1000,
        cueCount: 550,
        shiftMs: 1200,
        adBreakAtMs: 18 * 60 * 1000,
        adBreakDurationMs: 9000,
      );
      final res = AudioSubtitleAligner.alignTimeline(
        envelope: split.env,
        cues: split.cues,
      );
      expect(res.isReliable, isTrue);
      expect(res.segmentCount, greaterThanOrEqualTo(2));
      expect(res.timelineMap.segments.first.offsetMs, closeTo(1200, 300));
      expect(res.timelineMap.segments.last.offsetMs, closeTo(10200, 300));
    });

    test('eliminates negative bias on rolling overlapping captions with trailing display hold (#275)', () {
      // Simulate YouTube-style rolling captions: every cue overlaps the next by
      // ~2200ms and displays ~1600ms of trailing hold after speech ends.
      final spans = <AudioSpeechSpan>[];
      final cues = <ParsedSubtitleCue>[];
      var seed = 0x51a7c3;
      int nextRand(int max) {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        return seed % max;
      }

      var cursor = 3000;
      const totalDur = 8 * 60 * 1000;
      for (var i = 0; i < 120; i++) {
        final speechDur = 700 + nextRand(900); // 700..1600ms real speech
        final speechStart = cursor;
        final speechEnd = speechStart + speechDur;
        final pause = 400 + nextRand(1800);
        if (speechEnd + 10000 >= totalDur) break;

        spans.add(AudioSpeechSpan(startMs: speechStart, endMs: speechEnd));
        // Rolling caption carries a +2300ms display hold that overlaps next cue.
        cues.add(
          ParsedSubtitleCue(
            index: i,
            startMs: speechStart,
            endMs: speechEnd + 2300,
            text: i.isEven ? 'Okay, let us keep walking now.' : 'Short line.',
          ),
        );
        cursor = speechEnd + pause;
      }

      final env = AudioSpeechEnvelope.fromSpeechSpans(
        spans,
        durationMs: totalDur,
        frameMs: 100,
        isNeuralVad: true,
      );

      // Synced rolling track must stay near 0ms (not biased to -1000..-1500ms).
      final syncedRes = AudioSubtitleAligner.alignTimeline(
        envelope: env,
        cues: cues,
      );
      expect(syncedRes.isReliable, isTrue, reason: 'conf=${syncedRes.confidence}');
      expect(syncedRes.globalOffsetMs.abs(), lessThanOrEqualTo(200));

      // Shifted +3500ms rolling track must recover +3500ms accurately.
      final earlyCues = cues
          .map(
            (c) => c.copyWith(
              startMs: c.startMs - 3500 >= 0 ? c.startMs - 3500 : 0,
              endMs: c.endMs - 3500 >= 500 ? c.endMs - 3500 : 500,
            ),
          )
          .toList(growable: false);
      final shiftedRes = AudioSubtitleAligner.alignTimeline(
        envelope: env,
        cues: earlyCues,
      );
      expect(shiftedRes.isReliable, isTrue);
      expect((shiftedRes.globalOffsetMs - 3500).abs(), lessThanOrEqualTo(200));
    });

    test('script-aware speech duration cap preserves full duration for CJK captions (#275)', () {
      final zhCap = AudioSubtitleAligner.estimateSpeechDurationCapMs(
        '欢迎回到五分钟田野笔记，今天我们沿着河边散步。',
      );
      final enCap = AudioSubtitleAligner.estimateSpeechDurationCapMs(
        'Okay, now it is.',
      );
      expect(zhCap, greaterThanOrEqualTo(4500));
      expect(enCap, inInclusiveRange(1000, 1800));
    });

    test('onset-anchored refinement eliminates early plateau bias on BGM-faded VAD + TV trailing holds (#263)', () {
      // Simulate real TV audio with BGM where VAD detects speech onset cleanly
      // (+60..140ms) but trails off 350..600ms early while SRT cues add +450ms
      // trailing reading hold, ±180ms jitter, 25% unsubtitled chatter, and 15% SDH.
      final spans = <AudioSpeechSpan>[];
      final cuesPos = <ParsedSubtitleCue>[];
      final cuesNeg = <ParsedSubtitleCue>[];
      var seed = 0x9e3779b9;
      int nextRand(int max) {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        return seed % max;
      }

      var t = 6000;
      var idx = 1;
      const epDur = 45 * 60 * 1000;
      while (t < epDur - 20000) {
        final speechDur = 1400 + nextRand(2600);
        final gap = 500 + nextRand(3200);
        final kind = nextRand(100);
        if (kind < 25) {
          spans.add(AudioSpeechSpan(startMs: t, endMs: t + speechDur));
        } else if (kind < 40) {
          cuesPos.add(ParsedSubtitleCue(
            index: idx,
            startMs: (t - 3600).clamp(0, epDur),
            endMs: (t - 3600 + speechDur + 400).clamp(200, epDur),
            text: '[Music playing]',
          ));
          cuesNeg.add(ParsedSubtitleCue(
            index: idx,
            startMs: (t + 3600).clamp(0, epDur),
            endMs: (t + 3600 + speechDur + 400).clamp(200, epDur),
            text: '[Music playing]',
          ));
          idx++;
        } else {
          final vadS = t + 60 + nextRand(80);
          final vadE = t + speechDur - 350 - nextRand(250);
          if (vadE > vadS + 250) {
            spans.add(AudioSpeechSpan(startMs: vadS, endMs: vadE));
          }
          final j = nextRand(360) - 180;
          cuesPos.add(ParsedSubtitleCue(
            index: idx,
            startMs: (t - 3600 - 80 + j).clamp(0, epDur),
            endMs: (t - 3600 + speechDur + 450 + j).clamp(200, epDur),
            text: 'Dialogue line $idx.',
          ));
          cuesNeg.add(ParsedSubtitleCue(
            index: idx,
            startMs: (t + 3600 - 80 + j).clamp(0, epDur),
            endMs: (t + 3600 + speechDur + 450 + j).clamp(200, epDur),
            text: 'Dialogue line $idx.',
          ));
          idx++;
        }
        t += speechDur + gap;
      }

      final env = AudioSpeechEnvelope.fromSpeechSpans(
        spans,
        durationMs: epDur,
        frameMs: 100,
        isNeuralVad: true,
      );

      final posRes = AudioSubtitleAligner.alignTimeline(
        envelope: env,
        cues: cuesPos,
      );
      expect(posRes.isReliable, isTrue, reason: 'z=${posRes.confidence}');
      expect((posRes.globalOffsetMs - 3600).abs(), lessThanOrEqualTo(200));

      final negRes = AudioSubtitleAligner.alignTimeline(
        envelope: env,
        cues: cuesNeg,
      );
      expect(negRes.isReliable, isTrue, reason: 'z=${negRes.confidence}');
      expect((negRes.globalOffsetMs - (-3600)).abs(), lessThanOrEqualTo(200));
    });
  });
}
