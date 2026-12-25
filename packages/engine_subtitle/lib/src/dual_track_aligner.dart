import 'dart:math' as math;

import 'subtitle_models.dart';

/// Stage 4: Maps secondary native cues onto primary target cues by maximum
/// time-overlap ratio.
///
/// Both [primaryOffsetMs] and [secondaryOffsetMs] are anchored directly to the
/// video timeline so either track can be aligned independently (including when
/// only a secondary track has been imported).
final class DualTrackAligner {
  DualTrackAligner._();

  /// Aligns [secondary] (shifted by [secondaryOffsetMs]) onto [primary]
  /// (shifted by [primaryOffsetMs]), both relative to the video timeline.
  static List<ParsedSubtitleCue> align({
    required List<ParsedSubtitleCue> primary,
    required List<ParsedSubtitleCue> secondary,
    int primaryOffsetMs = 0,
    int secondaryOffsetMs = 0,
  }) =>
      alignWithSources(
        primary: primary,
        secondary: secondary,
        primaryOffsetMs: primaryOffsetMs,
        secondaryOffsetMs: secondaryOffsetMs,
      ).cues;

  /// Aligns [secondary] onto [primary] while retaining each output cue's
  /// original raw cue index in [sourceCueIndices] (including secondary-only
  /// cues when [primary] is empty).
  ///
  /// Raw cue indices listed in [preservePrimaryTranslationRawIndices] keep
  /// their explicitly patched primary translation instead of being overwritten
  /// by overlapping secondary text.
  static ({List<ParsedSubtitleCue> cues, List<List<int>> sourceCueIndices})
      alignWithSources({
    required List<ParsedSubtitleCue> primary,
    required List<ParsedSubtitleCue> secondary,
    int primaryOffsetMs = 0,
    int secondaryOffsetMs = 0,
    Set<int> preservePrimaryTranslationRawIndices = const <int>{},
  }) {
    if (primary.isEmpty) {
      if (secondary.isEmpty) {
        return (
          cues: const <ParsedSubtitleCue>[],
          sourceCueIndices: const <List<int>>[],
        );
      }
      final cues = List<ParsedSubtitleCue>.generate(secondary.length, (i) {
        final s = secondary[i];
        if (secondaryOffsetMs == 0) return s.copyWith(index: i);
        final shiftedStart = math.max<int>(0, s.startMs + secondaryOffsetMs);
        final shiftedEnd =
            math.max<int>(shiftedStart, s.endMs + secondaryOffsetMs);
        return s.copyWith(
          index: i,
          startMs: shiftedStart,
          endMs: shiftedEnd,
        );
      }, growable: false);
      final sources = List<List<int>>.generate(
        secondary.length,
        (i) => List<int>.unmodifiable(<int>[secondary[i].index]),
        growable: false,
      );
      return (cues: cues, sourceCueIndices: sources);
    }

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

    final sources = List<List<int>>.generate(
      primary.length,
      (i) => List<int>.unmodifiable(<int>[primary[i].index]),
      growable: false,
    );

    if (secondary.isEmpty) {
      final cues = List<ParsedSubtitleCue>.generate(
        primary.length,
        (i) => shiftPrimary(primary[i], i),
        growable: false,
      );
      return (cues: cues, sourceCueIndices: sources);
    }

    final cues = List<ParsedSubtitleCue>.generate(primary.length, (i) {
      final rawPrimary = primary[i];
      final p = shiftPrimary(rawPrimary, i);
      if (preservePrimaryTranslationRawIndices.contains(rawPrimary.index)) {
        return p;
      }
      var bestOverlap = 0;
      String? bestText;

      for (final s in secondary) {
        if (s.text.trim().isEmpty) continue;
        final sStart = math.max<int>(0, s.startMs + secondaryOffsetMs);
        final sEnd = math.max<int>(sStart, s.endMs + secondaryOffsetMs);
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

    return (cues: cues, sourceCueIndices: sources);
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
