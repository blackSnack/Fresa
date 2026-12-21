import 'dart:math' as math;

import 'subtitle_models.dart';

/// Stage 4: Maps secondary native cues onto primary target cues by maximum
/// time-overlap ratio.
///
/// [primaryOffsetMs] shifts BOTH primary and secondary tracks together so
/// adjusting audio-video sync never pulls dual tracks apart.
/// [secondaryOffsetMs] acts strictly as the relative calibration offset
/// between secondary and primary tracks.
final class DualTrackAligner {
  DualTrackAligner._();

  /// Aligns [secondary] (shifted by `primaryOffsetMs + secondaryOffsetMs`)
  /// onto [primary] (shifted by [primaryOffsetMs]).
  static List<ParsedSubtitleCue> align({
    required List<ParsedSubtitleCue> primary,
    required List<ParsedSubtitleCue> secondary,
    int primaryOffsetMs = 0,
    int secondaryOffsetMs = 0,
  }) {
    if (primary.isEmpty) return const <ParsedSubtitleCue>[];

    ParsedSubtitleCue shiftPrimary(ParsedSubtitleCue p, int idx) {
      if (primaryOffsetMs == 0) return p.copyWith(index: idx);
      final shiftedStart = math.max<int>(0, p.startMs + primaryOffsetMs);
      final shiftedEnd = math.max<int>(shiftedStart, p.endMs + primaryOffsetMs);
      return p.copyWith(
        index: idx,
        startMs: shiftedStart,
        endMs: shiftedEnd,
      );
    }

    if (secondary.isEmpty) {
      return List<ParsedSubtitleCue>.generate(
        primary.length,
        (i) => shiftPrimary(primary[i], i),
        growable: false,
      );
    }

    final totalSecondaryShift = primaryOffsetMs + secondaryOffsetMs;
    return List<ParsedSubtitleCue>.generate(primary.length, (i) {
      final p = shiftPrimary(primary[i], i);
      var bestOverlap = 0;
      String? bestText;

      for (final s in secondary) {
        final sStart = s.startMs + totalSecondaryShift;
        final sEnd = s.endMs + totalSecondaryShift;
        final overlap =
            math.min<int>(p.endMs, sEnd) - math.max<int>(p.startMs, sStart);
        if (overlap > bestOverlap) {
          bestOverlap = overlap;
          bestText = s.text;
        }
      }

      return p.copyWith(
        index: i,
        translation: bestText ?? p.translation,
      );
    }, growable: false);
  }

  /// Estimates the constant relative shift (in ms) added to [secondary] so its
  /// timeline locks onto [primary], using histogram voting + overlap scoring.
  static ({int offsetMs, double baselineCoverage, double bestCoverage})
      estimateRelativeOffsetMs({
    required List<ParsedSubtitleCue> primary,
    required List<ParsedSubtitleCue> secondary,
    int maxShiftMs = 60000,
    int stepMs = 100,
  }) {
    if (primary.isEmpty || secondary.isEmpty || stepMs <= 0) {
      return (offsetMs: 0, baselineCoverage: 0.0, bestCoverage: 0.0);
    }

    final sampleCount = math.min<int>(40, primary.length);
    final votes = <int, int>{};
    for (var sIdx = 0; sIdx < sampleCount; sIdx++) {
      final pIdx = sampleCount == 1
          ? 0
          : ((sIdx * (primary.length - 1)) / (sampleCount - 1)).round();
      final p = primary[pIdx];
      for (final s in secondary) {
        final diff = p.startMs - s.startMs;
        if (diff.abs() > maxShiftMs) continue;
        final bucket = (diff / stepMs).round() * stepMs;
        votes[bucket] = (votes[bucket] ?? 0) + 1;
      }
    }

    final sortedBuckets = votes.entries.toList(growable: false)
      ..sort((a, b) => b.value.compareTo(a.value));
    final candidateOffsets = <int>{0};
    for (final entry in sortedBuckets.take(20)) {
      candidateOffsets.add(entry.key);
    }

    ({int overlapMs, double coverage}) scoreShift(int shiftMs) {
      var totalOverlap = 0;
      var matched = 0;
      for (final p in primary) {
        var bestForCue = 0;
        for (final s in secondary) {
          final sStart = s.startMs + shiftMs;
          final sEnd = s.endMs + shiftMs;
          final overlap =
              math.min<int>(p.endMs, sEnd) - math.max<int>(p.startMs, sStart);
          if (overlap > bestForCue) {
            bestForCue = overlap;
          }
        }
        if (bestForCue > 0) {
          totalOverlap += bestForCue;
          final duration = math.max<int>(1, p.endMs - p.startMs);
          if (bestForCue * 2 >= duration) {
            matched++;
          }
        }
      }
      return (
        overlapMs: totalOverlap,
        coverage: matched / primary.length,
      );
    }

    final baseline = scoreShift(0);
    var bestOffset = 0;
    var bestScore = baseline;

    for (final shift in candidateOffsets) {
      if (shift == 0) continue;
      final score = scoreShift(shift);
      if (score.overlapMs > bestScore.overlapMs ||
          (score.overlapMs == bestScore.overlapMs &&
              shift.abs() < bestOffset.abs())) {
        bestOffset = shift;
        bestScore = score;
      }
    }

    // Refine around the winning bucket by ±stepMs.
    for (final neighbor in <int>[bestOffset - stepMs, bestOffset + stepMs]) {
      if (neighbor.abs() > maxShiftMs) continue;
      final score = scoreShift(neighbor);
      if (score.overlapMs > bestScore.overlapMs ||
          (score.overlapMs == bestScore.overlapMs &&
              neighbor.abs() < bestOffset.abs())) {
        bestOffset = neighbor;
        bestScore = score;
      }
    }

    return (
      offsetMs: bestOffset,
      baselineCoverage: baseline.coverage,
      bestCoverage: bestScore.coverage,
    );
  }
}
