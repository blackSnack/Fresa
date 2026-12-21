import 'dart:math' as math;

import 'subtitle_models.dart';

/// Stage 4: Maps secondary native cues onto primary target cues by maximum
/// time-overlap ratio after applying [secondaryOffsetMs] (`±100ms` nudges).
final class DualTrackAligner {
  DualTrackAligner._();

  /// Aligns [secondary] (shifted by [secondaryOffsetMs]) onto [primary]
  /// (shifted independently by [primaryOffsetMs]).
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

    return List<ParsedSubtitleCue>.generate(primary.length, (i) {
      final p = shiftPrimary(primary[i], i);
      var bestOverlap = 0;
      String? bestText;

      for (final s in secondary) {
        final sStart = s.startMs + secondaryOffsetMs;
        final sEnd = s.endMs + secondaryOffsetMs;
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
}
