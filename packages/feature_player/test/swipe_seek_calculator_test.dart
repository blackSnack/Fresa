import 'dart:math' as math;

import 'package:feature_player/feature_player.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SwipeSeekCalculator (ADR-0011 / #354)', () {
    test('returns 0 inside 16pt dead zone', () {
      expect(
        SwipeSeekCalculator.computeDeltaSec(
          dx: 0,
          stageWidth: 844,
          durationSec: 2535,
        ),
        0.0,
      );
      expect(
        SwipeSeekCalculator.computeDeltaSec(
          dx: 16,
          stageWidth: 844,
          durationSec: 2535,
        ),
        0.0,
      );
      expect(
        SwipeSeekCalculator.computeDeltaSec(
          dx: -16,
          stageWidth: 844,
          durationSec: 2535,
        ),
        0.0,
      );
    });

    test('uses linear 0.25 s/pt precision zone for first 80pt effective drag (±20s)', () {
      // dx = 16 + 40 = 56pt -> +10s
      expect(
        SwipeSeekCalculator.computeDeltaSec(
          dx: 56,
          stageWidth: 844,
          durationSec: 2535,
        ),
        closeTo(10.0, 1e-6),
      );
      // dx = 16 + 80 = 96pt -> +20s
      expect(
        SwipeSeekCalculator.computeDeltaSec(
          dx: 96,
          stageWidth: 844,
          durationSec: 2535,
        ),
        closeTo(20.0, 1e-6),
      );
      // Negative symmetric
      expect(
        SwipeSeekCalculator.computeDeltaSec(
          dx: -96,
          stageWidth: 844,
          durationSec: 2535,
        ),
        closeTo(-20.0, 1e-6),
      );
    });

    test('accelerates smoothly via t^1.8 beyond 80pt up to adaptive max span', () {
      // For duration=2535s, 25% = 633.75s -> clamped to 300s.
      expect(SwipeSeekCalculator.maxSwipeSpanSec(2535), 300.0);
      // For duration=200s, 25% = 50s -> 50s.
      expect(SwipeSeekCalculator.maxSwipeSpanSec(200), 50.0);
      // For duration=60s, 25% = 15s -> clamped up to 30s.
      expect(SwipeSeekCalculator.maxSwipeSpanSec(60), 30.0);
      // For short clip duration=20s (<=30s) -> cap is duration itself (20s).
      expect(SwipeSeekCalculator.maxSwipeSpanSec(20), 20.0);
      // For zero/negative duration -> 0.
      expect(SwipeSeekCalculator.maxSwipeSpanSec(0), 0.0);

      // Verify exact t^1.8 value at midpoint of acceleration track on 844px stage.
      final effTrack = SwipeSeekCalculator.effectiveTrackWidth(844);
      expect(effTrack, closeTo(844 * 0.72, 1e-6));
      final midEff = 80.0 + (effTrack - 80.0) * 0.5;
      final expected = 20.0 + (300.0 - 20.0) * math.pow(0.5, 1.8);
      expect(
        SwipeSeekCalculator.computeDeltaSec(
          dx: 16.0 + midEff,
          stageWidth: 844,
          durationSec: 2535,
        ),
        closeTo(expected, 1e-5),
      );

      // At full effective track or beyond, saturates at maxSwipeSpanSec.
      expect(
        SwipeSeekCalculator.computeDeltaSec(
          dx: 16.0 + effTrack + 100,
          stageWidth: 844,
          durationSec: 2535,
        ),
        closeTo(300.0, 1e-6),
      );
    });

    test('clamps target position to [0, duration], enforces >=1000ms commit threshold, and handles upward cancel', () {
      // Head clamp at 0
      final headPreview = SwipeSeekCalculator.evaluate(
        dx: -400,
        dy: 0,
        stageWidth: 844,
        startPositionMs: 5000,
        durationMs: 600000,
      );
      expect(headPreview.targetPositionMs, 0);
      expect(headPreview.deltaMs, -5000);
      expect(headPreview.shouldCommit, isTrue);

      // Tail clamp at duration
      final tailPreview = SwipeSeekCalculator.evaluate(
        dx: 400,
        dy: 0,
        stageWidth: 844,
        startPositionMs: 595000,
        durationMs: 600000,
      );
      expect(tailPreview.targetPositionMs, 600000);
      expect(tailPreview.deltaMs, 5000);
      expect(tailPreview.shouldCommit, isTrue);

      // Small offset (< 1000ms) -> shouldCommit false
      final tinyPreview = SwipeSeekCalculator.evaluate(
        dx: 18, // eff=2pt -> 0.5s = 500ms
        dy: 0,
        stageWidth: 844,
        startPositionMs: 60000,
        durationMs: 600000,
      );
      expect(tinyPreview.deltaMs.abs(), lessThan(1000));
      expect(tinyPreview.shouldCommit, isFalse);

      // Upward swipe past -56pt -> cancelled, shouldCommit false
      final cancelled = SwipeSeekCalculator.evaluate(
        dx: 120,
        dy: -57,
        stageWidth: 844,
        startPositionMs: 60000,
        durationMs: 600000,
      );
      expect(cancelled.isCancelled, isTrue);
      expect(cancelled.shouldCommit, isFalse);

      // Exactly -56pt is not yet < -56pt
      final boundary = SwipeSeekCalculator.evaluate(
        dx: 120,
        dy: -56,
        stageWidth: 844,
        startPositionMs: 60000,
        durationMs: 600000,
      );
      expect(boundary.isCancelled, isFalse);
      expect(boundary.shouldCommit, isTrue);
    });

    test('formats signed delta labels deterministically', () {
      expect(SwipeSeekCalculator.formatDeltaMs(0), '+0:00');
      expect(SwipeSeekCalculator.formatDeltaMs(12000), '+0:12');
      expect(SwipeSeekCalculator.formatDeltaMs(-75000), '−1:15');
    });
  });
}
