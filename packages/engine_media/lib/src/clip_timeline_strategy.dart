import 'dart:math' as math;

import 'package:core_foundation/core_foundation.dart';
import 'package:riverpod/riverpod.dart';

import 'magnetic_snap_math.dart';

/// Pure-Dart port defining magnetic timeline snapping (`±150ms`), minimum span
/// enforcement (`300ms`), zoom mapping, and thumbnail sampling strategy
/// (ADR-0007, #124 §1).
abstract interface class ClipTimelineStrategy {
  int get minSpanMs;
  int get defaultToleranceMs;

  int snapPosition(
    int rawMs, {
    required List<CueTimeSpan> cues,
    int? toleranceMs,
  });

  ClipSelection adjustStart({
    required ClipSelection current,
    required int rawStartMs,
    required int durationMs,
    required List<CueTimeSpan> cues,
    int? toleranceMs,
    int? maxSpanMs,
  });

  ClipSelection adjustEnd({
    required ClipSelection current,
    required int rawEndMs,
    required int durationMs,
    required List<CueTimeSpan> cues,
    int? toleranceMs,
    int? maxSpanMs,
  });

  ClipSelection panSelection({
    required ClipSelection current,
    required int deltaMs,
    required int durationMs,
  });

  int deepestZoomSpanMs({
    required int durationMs,
    required int maxClipDurationMs,
  });

  int spanForZoomProgress({
    required int durationMs,
    required int maxClipDurationMs,
    required double progress,
  });

  double zoomProgressForSpan({
    required int durationMs,
    required int maxClipDurationMs,
    required int spanMs,
  });

  /// Computes evenly spaced sample timestamps covering `[viewStartMs, viewEndMs]`.
  ///
  /// When [prioritySampleMs] is provided, it is placed first so the currently
  /// decoded frame can paint immediately before background workers finish.
  List<int> computeThumbnailSampleTimes({
    required int viewStartMs,
    required int viewEndMs,
    required int totalDurationMs,
    int? prioritySampleMs,
    int sampleCount = 12,
  });
}

/// Fail-fast composition-root placeholder for [ClipTimelineStrategy].
final clipTimelineStrategyProvider = Provider<ClipTimelineStrategy>(
  (ref) => requirePortOverride(
    'clipTimelineStrategy',
    moduleName: 'engine_media',
  ),
);

/// Default production implementation delegating to [MagneticSnapMath]
/// (`±150ms` snap tolerance, `300ms` min span, geometric zoom, 12-tile strip).
final class MagneticClipTimelineStrategy implements ClipTimelineStrategy {
  const MagneticClipTimelineStrategy();

  @override
  int get minSpanMs => MagneticSnapMath.minSpanMs;

  @override
  int get defaultToleranceMs => MagneticSnapMath.defaultToleranceMs;

  @override
  int snapPosition(
    int rawMs, {
    required List<CueTimeSpan> cues,
    int? toleranceMs,
  }) {
    return MagneticSnapMath.snapPosition(
      rawMs,
      cues: cues,
      toleranceMs: toleranceMs ?? defaultToleranceMs,
    );
  }

  @override
  ClipSelection adjustStart({
    required ClipSelection current,
    required int rawStartMs,
    required int durationMs,
    required List<CueTimeSpan> cues,
    int? toleranceMs,
    int? maxSpanMs,
  }) {
    return MagneticSnapMath.adjustStart(
      current: current,
      rawStartMs: rawStartMs,
      durationMs: durationMs,
      cues: cues,
      toleranceMs: toleranceMs ?? defaultToleranceMs,
      maxSpanMs: maxSpanMs,
    );
  }

  @override
  ClipSelection adjustEnd({
    required ClipSelection current,
    required int rawEndMs,
    required int durationMs,
    required List<CueTimeSpan> cues,
    int? toleranceMs,
    int? maxSpanMs,
  }) {
    return MagneticSnapMath.adjustEnd(
      current: current,
      rawEndMs: rawEndMs,
      durationMs: durationMs,
      cues: cues,
      toleranceMs: toleranceMs ?? defaultToleranceMs,
      maxSpanMs: maxSpanMs,
    );
  }

  @override
  ClipSelection panSelection({
    required ClipSelection current,
    required int deltaMs,
    required int durationMs,
  }) {
    return MagneticSnapMath.panSelection(
      current: current,
      deltaMs: deltaMs,
      durationMs: durationMs,
    );
  }

  @override
  int deepestZoomSpanMs({
    required int durationMs,
    required int maxClipDurationMs,
  }) {
    return MagneticSnapMath.deepestZoomSpanMs(
      durationMs: durationMs,
      maxClipDurationMs: maxClipDurationMs,
    );
  }

  @override
  int spanForZoomProgress({
    required int durationMs,
    required int maxClipDurationMs,
    required double progress,
  }) {
    return MagneticSnapMath.spanForZoomProgress(
      durationMs: durationMs,
      maxClipDurationMs: maxClipDurationMs,
      progress: progress,
    );
  }

  @override
  double zoomProgressForSpan({
    required int durationMs,
    required int maxClipDurationMs,
    required int spanMs,
  }) {
    return MagneticSnapMath.zoomProgressForSpan(
      durationMs: durationMs,
      maxClipDurationMs: maxClipDurationMs,
      spanMs: spanMs,
    );
  }

  @override
  List<int> computeThumbnailSampleTimes({
    required int viewStartMs,
    required int viewEndMs,
    required int totalDurationMs,
    int? prioritySampleMs,
    int sampleCount = 12,
  }) {
    if (sampleCount <= 0) return const <int>[];
    final safeStart = math.max(0, viewStartMs);
    final span = math.max(1, viewEndMs - safeStart);
    final maxMs = math.max(safeStart, totalDurationMs);
    final targets = <int>[];
    void addTarget(int sampleMs) {
      if (targets.length >= sampleCount || targets.contains(sampleMs)) return;
      targets.add(sampleMs);
    }

    if (prioritySampleMs != null) {
      addTarget(prioritySampleMs.clamp(safeStart, maxMs).toInt());
    }
    for (var index = 0; index < sampleCount; index++) {
      addTarget(
        (safeStart + ((index + 0.5) * span / sampleCount).round())
            .clamp(0, maxMs)
            .toInt(),
      );
    }
    return List<int>.unmodifiable(targets);
  }
}

/// Second pure-Dart implementation of [ClipTimelineStrategy] using a sorted
/// boundary index with binary search lookup and uniform midpoint sampling.
final class IndexedClipTimelineStrategy implements ClipTimelineStrategy {
  const IndexedClipTimelineStrategy({
    this.minSpanMs = 300,
    this.defaultToleranceMs = 150,
    this.detailZoomSpanMs = 4000,
  });

  @override
  final int minSpanMs;

  @override
  final int defaultToleranceMs;

  final int detailZoomSpanMs;

  List<int> _sortedBoundaries(List<CueTimeSpan> cues) {
    final points = <int>[];
    for (final cue in cues) {
      points.add(cue.startMs);
      points.add(cue.endMs);
    }
    points.sort();
    return points;
  }

  @override
  int snapPosition(
    int rawMs, {
    required List<CueTimeSpan> cues,
    int? toleranceMs,
  }) {
    if (cues.isEmpty) return rawMs;
    final tol = toleranceMs ?? defaultToleranceMs;
    final boundaries = _sortedBoundaries(cues);

    var lo = 0;
    var hi = boundaries.length;
    while (lo < hi) {
      final mid = lo + ((hi - lo) >> 1);
      if (boundaries[mid] < rawMs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }

    var best = rawMs;
    var bestDist = tol + 1;
    // Check predecessor first so ties break toward the earlier boundary,
    // matching MagneticSnapMath's strict `<` comparison on sorted cues.
    if (lo > 0) {
      final prev = boundaries[lo - 1];
      final dist = (rawMs - prev).abs();
      if (dist < bestDist) {
        bestDist = dist;
        best = prev;
      }
    }
    if (lo < boundaries.length) {
      final next = boundaries[lo];
      final dist = (rawMs - next).abs();
      if (dist < bestDist) {
        bestDist = dist;
        best = next;
      }
    }
    return best;
  }

  @override
  ClipSelection adjustStart({
    required ClipSelection current,
    required int rawStartMs,
    required int durationMs,
    required List<CueTimeSpan> cues,
    int? toleranceMs,
    int? maxSpanMs,
  }) {
    final safeDuration = durationMs < minSpanMs ? minSpanMs : durationMs;
    final maxStart = (current.endMs - minSpanMs).clamp(0, safeDuration);
    final cappedStart = maxSpanMs == null
        ? 0
        : math.max(0, current.endMs - math.max(minSpanMs, maxSpanMs));
    final lowerStart = cappedStart > maxStart ? maxStart : cappedStart;
    final boundedRaw = rawStartMs.clamp(lowerStart, maxStart).toInt();
    final snapped = snapPosition(
      boundedRaw,
      cues: cues,
      toleranceMs: toleranceMs,
    );
    return current.copyWith(
      startMs: snapped.clamp(lowerStart, maxStart).toInt(),
    );
  }

  @override
  ClipSelection adjustEnd({
    required ClipSelection current,
    required int rawEndMs,
    required int durationMs,
    required List<CueTimeSpan> cues,
    int? toleranceMs,
    int? maxSpanMs,
  }) {
    final safeDuration = durationMs < minSpanMs ? minSpanMs : durationMs;
    final minEnd = (current.startMs + minSpanMs).clamp(0, safeDuration);
    final cappedEnd = maxSpanMs == null
        ? safeDuration
        : math.min(
            safeDuration,
            current.startMs + math.max(minSpanMs, maxSpanMs),
          );
    final upperEnd = cappedEnd < minEnd ? minEnd : cappedEnd;
    final boundedRaw = rawEndMs.clamp(minEnd, upperEnd).toInt();
    final snapped = snapPosition(
      boundedRaw,
      cues: cues,
      toleranceMs: toleranceMs,
    );
    return current.copyWith(
      endMs: snapped.clamp(minEnd, upperEnd).toInt(),
    );
  }

  @override
  ClipSelection panSelection({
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

  @override
  int deepestZoomSpanMs({
    required int durationMs,
    required int maxClipDurationMs,
  }) {
    final safeDuration = durationMs < minSpanMs ? minSpanMs : durationMs;
    return math.min(safeDuration, detailZoomSpanMs);
  }

  @override
  int spanForZoomProgress({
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
    final span = safeDuration * math.pow(deepest / safeDuration, p);
    return span.round().clamp(deepest, safeDuration).toInt();
  }

  @override
  double zoomProgressForSpan({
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
    return (math.log(clampedSpan / safeDuration) /
            math.log(deepest / safeDuration))
        .clamp(0.0, 1.0)
        .toDouble();
  }

  @override
  List<int> computeThumbnailSampleTimes({
    required int viewStartMs,
    required int viewEndMs,
    required int totalDurationMs,
    int? prioritySampleMs,
    int sampleCount = 12,
  }) {
    if (sampleCount <= 0) return const <int>[];
    final safeStart = math.max(0, viewStartMs);
    final span = math.max(1, viewEndMs - safeStart);
    final maxMs = math.max(safeStart, totalDurationMs);
    final seen = <int>{};
    final out = <int>[];
    void push(int ms) {
      if (out.length >= sampleCount || !seen.add(ms)) return;
      out.add(ms);
    }

    if (prioritySampleMs != null) {
      push(prioritySampleMs.clamp(safeStart, maxMs).toInt());
    }
    for (var i = 0; i < sampleCount; i++) {
      final t = safeStart + (((i + 0.5) * span) / sampleCount).round();
      push(t.clamp(0, maxMs).toInt());
    }
    return List<int>.unmodifiable(out);
  }
}
