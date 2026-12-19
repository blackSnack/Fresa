import 'dart:math' as math;

/// Lightweight subtitle timing span used for magnetic boundary snapping.
final class CueTimeSpan {
  const CueTimeSpan({
    required this.startMs,
    required this.endMs,
    this.label = '',
  });

  final int startMs;
  final int endMs;
  final String label;
}

/// Active `[startMs, endMs]` interval inside the Magnetic Clipper.
final class ClipSelection {
  const ClipSelection({
    required this.startMs,
    required this.endMs,
  });

  final int startMs;
  final int endMs;

  int get durationMs => endMs - startMs;

  ClipSelection copyWith({
    int? startMs,
    int? endMs,
  }) {
    return ClipSelection(
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
    );
  }
}

/// Pure magnetic snap, boundary clamp, and `1x–8x` timeline zoom helpers.
final class MagneticSnapMath {
  MagneticSnapMath._();

  static const int minSpanMs = 300;
  static const int defaultToleranceMs = 150;
  static const double minZoom = 1.0;
  static const double maxZoom = 8.0;

  /// Step applied by the timeline zoom-in / zoom-out buttons and wheel.
  static const double zoomProgressStep = 0.08;

  static double clampZoom(double zoom) => zoom.clamp(minZoom, maxZoom);

  /// Snaps [rawMs] onto nearest cue `startMs` or `endMs` if within `±toleranceMs`.
  static int snapPosition(
    int rawMs, {
    required List<CueTimeSpan> cues,
    int toleranceMs = defaultToleranceMs,
  }) {
    var best = rawMs;
    var bestDist = toleranceMs + 1;

    for (final cue in cues) {
      final dStart = (rawMs - cue.startMs).abs();
      if (dStart < bestDist) {
        bestDist = dStart;
        best = cue.startMs;
      }
      final dEnd = (rawMs - cue.endMs).abs();
      if (dEnd < bestDist) {
        bestDist = dEnd;
        best = cue.endMs;
      }
    }
    return best;
  }

  /// Deepest visible window for a video: at maximum zoom the timeline should
  /// be tight enough to read individual subtitle cues rather than piling many
  /// cues together. It is deliberately decoupled from the saved clip duration
  /// cap, so a longer clip setting never makes the timeline unreadable.
  static const int detailZoomSpanMs = 4000;

  static int deepestZoomSpanMs({
    required int durationMs,
    required int maxClipDurationMs,
  }) {
    final safeDuration = durationMs < minSpanMs ? minSpanMs : durationMs;
    return math.min(safeDuration, detailZoomSpanMs);
  }

  /// Visible span for [progress] in `[0, 1]`, where `0` fits the whole video
  /// and `1` shows the deepest clip-sized window. Interpolation is geometric so
  /// each step feels like the same zoom ratio.
  static int spanForZoomProgress({
    required int durationMs,
    required int maxClipDurationMs,
    required double progress,
  }) {
    final safeDuration = durationMs < minSpanMs ? minSpanMs : durationMs;
    final deepest = deepestZoomSpanMs(
      durationMs: safeDuration,
      maxClipDurationMs: maxClipDurationMs,
    );
    if (deepest >= safeDuration) return safeDuration;
    final p = progress.clamp(0.0, 1.0).toDouble();
    final ratio = deepest / safeDuration;
    final span = safeDuration * math.pow(ratio, p);
    return span.round().clamp(deepest, safeDuration).toInt();
  }

  /// Inverse of [spanForZoomProgress]: which progress produces [spanMs].
  static double zoomProgressForSpan({
    required int durationMs,
    required int maxClipDurationMs,
    required int spanMs,
  }) {
    final safeDuration = durationMs < minSpanMs ? minSpanMs : durationMs;
    final deepest = deepestZoomSpanMs(
      durationMs: safeDuration,
      maxClipDurationMs: maxClipDurationMs,
    );
    if (deepest >= safeDuration) return 0;
    final clampedSpan = spanMs.clamp(deepest, safeDuration).toDouble();
    final ratio = clampedSpan / safeDuration;
    final progress = math.log(ratio) / math.log(deepest / safeDuration);
    return progress.clamp(0.0, 1.0).toDouble();
  }

  /// Clamps a right-handle drag so the selection never becomes longer than
  /// [maxSpanMs] instead of sliding the whole selection past the cap.
  static ClipSelection adjustEnd({
    required ClipSelection current,
    required int rawEndMs,
    required int durationMs,
    required List<CueTimeSpan> cues,
    int toleranceMs = defaultToleranceMs,
    int? maxSpanMs,
  }) {
    final safeDuration = durationMs < minSpanMs ? minSpanMs : durationMs;
    final minEnd = (current.startMs + minSpanMs).clamp(0, safeDuration);
    final cappedEnd = maxSpanMs == null
        ? safeDuration
        : math.min(
            safeDuration, current.startMs + math.max(minSpanMs, maxSpanMs));
    final upperEnd = cappedEnd < minEnd ? minEnd : cappedEnd;
    final boundedRaw = rawEndMs.clamp(minEnd, upperEnd).toInt();
    final snapped =
        snapPosition(boundedRaw, cues: cues, toleranceMs: toleranceMs);
    return current.copyWith(
      endMs: snapped.clamp(minEnd, upperEnd).toInt(),
    );
  }

  /// Left-handle counterpart of [adjustEnd]: dragging left stops at the
  /// maximum span instead of pushing the whole selection along.
  static ClipSelection adjustStart({
    required ClipSelection current,
    required int rawStartMs,
    required int durationMs,
    required List<CueTimeSpan> cues,
    int toleranceMs = defaultToleranceMs,
    int? maxSpanMs,
  }) {
    final safeDuration = durationMs < minSpanMs ? minSpanMs : durationMs;
    final maxStart = (current.endMs - minSpanMs).clamp(0, safeDuration);
    final cappedStart = maxSpanMs == null
        ? 0
        : math.max(0, current.endMs - math.max(minSpanMs, maxSpanMs));
    final lowerStart = cappedStart > maxStart ? maxStart : cappedStart;
    final boundedRaw = rawStartMs.clamp(lowerStart, maxStart).toInt();
    final snapped =
        snapPosition(boundedRaw, cues: cues, toleranceMs: toleranceMs);
    return current.copyWith(
      startMs: snapped.clamp(lowerStart, maxStart).toInt(),
    );
  }

  /// Translates `[startMs, endMs]` preserving clip duration inside `[0, durationMs]`.
  static ClipSelection panSelection({
    required ClipSelection current,
    required int deltaMs,
    required int durationMs,
  }) {
    final span = current.durationMs.clamp(minSpanMs, durationMs);
    var nextStart = current.startMs + deltaMs;
    var nextEnd = nextStart + span;
    if (nextStart < 0) {
      nextStart = 0;
      nextEnd = span;
    } else if (nextEnd > durationMs) {
      nextEnd = durationMs;
      nextStart = (durationMs - span).clamp(0, durationMs);
    }
    return ClipSelection(startMs: nextStart, endMs: nextEnd);
  }
}
