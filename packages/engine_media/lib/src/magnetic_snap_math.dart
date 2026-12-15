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

  /// Moves left In handle with magnetic snap and clamps safely within `[0, durationMs]`.
  static ClipSelection adjustStart({
    required ClipSelection current,
    required int rawStartMs,
    required int durationMs,
    required List<CueTimeSpan> cues,
    int toleranceMs = defaultToleranceMs,
  }) {
    final safeDuration = durationMs < minSpanMs ? minSpanMs : durationMs;
    final snapped = snapPosition(rawStartMs, cues: cues, toleranceMs: toleranceMs);
    final maxStart = (current.endMs - minSpanMs).clamp(0, safeDuration);
    return current.copyWith(startMs: snapped.clamp(0, maxStart));
  }

  /// Moves right Out handle with magnetic snap and clamps safely within `[0, durationMs]`.
  static ClipSelection adjustEnd({
    required ClipSelection current,
    required int rawEndMs,
    required int durationMs,
    required List<CueTimeSpan> cues,
    int toleranceMs = defaultToleranceMs,
  }) {
    final safeDuration = durationMs < minSpanMs ? minSpanMs : durationMs;
    final snapped = snapPosition(rawEndMs, cues: cues, toleranceMs: toleranceMs);
    final minEnd = (current.startMs + minSpanMs).clamp(0, safeDuration);
    return current.copyWith(endMs: snapped.clamp(minEnd, safeDuration));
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
