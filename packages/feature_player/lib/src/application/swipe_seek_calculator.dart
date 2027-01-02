import 'dart:math' as math;

import 'package:meta/meta.dart';

/// Deterministic preview computed during a horizontal swipe-seek drag
/// (ADR-0011, #354).
@immutable
final class SwipeSeekPreview {
  const SwipeSeekPreview({
    required this.startPositionMs,
    required this.targetPositionMs,
    required this.durationMs,
    required this.isCancelled,
  });

  final int startPositionMs;
  final int targetPositionMs;
  final int durationMs;
  final bool isCancelled;

  int get deltaMs => targetPositionMs - startPositionMs;
  bool get isForward => deltaMs >= 0;

  /// Only commits on release when not cancelled and effective delta >= 1000ms.
  bool get shouldCommit =>
      !isCancelled && deltaMs.abs() >= SwipeSeekCalculator.minCommitDeltaMs;

  double get startFraction =>
      durationMs > 0 ? (startPositionMs / durationMs).clamp(0.0, 1.0) : 0.0;

  double get targetFraction =>
      durationMs > 0 ? (targetPositionMs / durationMs).clamp(0.0, 1.0) : 0.0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SwipeSeekPreview &&
          runtimeType == other.runtimeType &&
          startPositionMs == other.startPositionMs &&
          targetPositionMs == other.targetPositionMs &&
          durationMs == other.durationMs &&
          isCancelled == other.isCancelled;

  @override
  int get hashCode => Object.hash(
        startPositionMs,
        targetPositionMs,
        durationMs,
        isCancelled,
      );
}

/// Pure-Dart distance-proportional swipe-seek curve calculator (ADR-0011, #354).
///
/// Curve specification:
/// - Dead zone: `|dx| <= 16pt` -> `0s`.
/// - Precision zone (`eff <= fineEnd`): linear `0.25 s/pt` covering up to
///   `min(20s, maxSpan * 0.5)` (full `±20s` across first `80pt` on standard clips).
/// - Acceleration zone (`eff > fineEnd`): smooth `t^1.8` progression up to
///   adaptive cap `maxSwipeSpanSec = duration <= 30s ? duration : clamp(duration * 0.25, 30s, 300s)`.
abstract final class SwipeSeekCalculator {
  static const double deadZonePt = 16.0;
  static const double aspectRatioThreshold = 1.5;
  static const double cancelDyThresholdPt = -56.0;
  static const double fineSlopeSecPerPt = 0.25;
  static const double fineMaxSec = 20.0;
  static const double accelerationExponent = 1.8;
  static const double minTrackWidthPt = 220.0;
  static const double maxTrackWidthPt = 640.0;
  static const double trackWidthRatio = 0.72;
  static const double minSpanSec = 30.0;
  static const double maxSpanSec = 300.0;
  static const double spanDurationRatio = 0.25;
  static const int minCommitDeltaMs = 1000;

  /// Computes duration-adaptive maximum seek span for a full swipe track.
  static double maxSwipeSpanSec(double durationSec) {
    if (!durationSec.isFinite || durationSec <= 0) return 0.0;
    if (durationSec <= minSpanSec) return durationSec;
    return (durationSec * spanDurationRatio).clamp(minSpanSec, maxSpanSec);
  }

  /// Normalizes horizontal drag track width across phones, tablets, and desktop.
  static double effectiveTrackWidth(double stageWidth) {
    if (!stageWidth.isFinite || stageWidth <= 0) return minTrackWidthPt;
    return (stageWidth * trackWidthRatio).clamp(
      minTrackWidthPt,
      maxTrackWidthPt,
    );
  }

  /// Maps raw horizontal displacement [dx] (logical px) to signed delta seconds.
  static double computeDeltaSec({
    required double dx,
    required double stageWidth,
    required double durationSec,
  }) {
    if (!dx.isFinite || !durationSec.isFinite || durationSec <= 0) return 0.0;
    final absDx = dx.abs();
    if (absDx <= deadZonePt) return 0.0;

    final sign = dx >= 0 ? 1.0 : -1.0;
    final eff = absDx - deadZonePt;
    final span = maxSwipeSpanSec(durationSec);
    if (span <= 0) return 0.0;

    final fineCap = math.min(fineMaxSec, span * 0.5);
    final fineEnd = fineCap / fineSlopeSecPerPt;
    if (eff <= fineEnd) {
      return sign * eff * fineSlopeSecPerPt;
    }

    final track = effectiveTrackWidth(stageWidth);
    final accelTrack = math.max(60.0, track - fineEnd);
    final t = ((eff - fineEnd) / accelTrack).clamp(0.0, 1.0);
    final accelSec = fineCap + (span - fineCap) * math.pow(t, accelerationExponent);
    return sign * accelSec;
  }

  /// Evaluates a full [SwipeSeekPreview] including `[0, durationMs]` clamping
  /// and upward cancel zone (`dy < -56pt`).
  static SwipeSeekPreview evaluate({
    required double dx,
    required double dy,
    required double stageWidth,
    required int startPositionMs,
    required int durationMs,
  }) {
    final safeDurationMs = math.max(0, durationMs);
    final safeStartMs = startPositionMs.clamp(0, safeDurationMs);
    final deltaSec = computeDeltaSec(
      dx: dx,
      stageWidth: stageWidth,
      durationSec: safeDurationMs / 1000.0,
    );
    final rawTargetMs = safeStartMs + (deltaSec * 1000.0).round();
    final clampedTargetMs = rawTargetMs.clamp(0, safeDurationMs);
    return SwipeSeekPreview(
      startPositionMs: safeStartMs,
      targetPositionMs: clampedTargetMs,
      durationMs: safeDurationMs,
      isCancelled: dy < cancelDyThresholdPt,
    );
  }

  /// Formats signed millisecond delta as `+0:12` or `−1:15` (Unicode minus).
  static String formatDeltaMs(int deltaMs) {
    final sign = deltaMs >= 0 ? '+' : '−';
    final absSec = (deltaMs.abs() / 1000.0).round();
    final mins = absSec ~/ 60;
    final secs = absSec % 60;
    final ss = secs.toString().padLeft(2, '0');
    return '$sign$mins:$ss';
  }
}
