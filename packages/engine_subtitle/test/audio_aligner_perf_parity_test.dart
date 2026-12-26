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
  });
}
