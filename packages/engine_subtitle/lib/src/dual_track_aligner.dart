import 'dart:math' as math;

import 'subtitle_models.dart';

/// Stage 4: Maps secondary native cues onto primary target cues by maximum
/// time-overlap ratio after applying [secondaryOffsetMs] (`±100ms` nudges).
final class DualTrackAligner {
  DualTrackAligner._();

  /// Aligns [secondary] onto [primary] timestamps shifted by [secondaryOffsetMs].
  static List<ParsedSubtitleCue> align({
    required List<ParsedSubtitleCue> primary,
    required List<ParsedSubtitleCue> secondary,
    int secondaryOffsetMs = 0,
  }) {
    if (primary.isEmpty) return const <ParsedSubtitleCue>[];
    if (secondary.isEmpty) {
      return List<ParsedSubtitleCue>.generate(
        primary.length,
        (i) => primary[i].copyWith(index: i),
        growable: false,
      );
    }

    return List<ParsedSubtitleCue>.generate(primary.length, (i) {
      final p = primary[i];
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
