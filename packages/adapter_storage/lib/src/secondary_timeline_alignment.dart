import 'package:engine_subtitle/engine_subtitle.dart';

/// Computes the secondary subtitle track's persisted `(offsetMs, timelineMap)`
/// so secondary-to-primary alignment preserves framerate scaling and piecewise
/// cut segments from [primaryMap] instead of collapsing them into a single
/// scalar offset.
({
  int offsetMs,
  SubtitleTimelineMap? timelineMap,
  int appliedOffsetMs,
}) resolveSecondaryTrackAlignment({
  required List<ParsedSubtitleCue> rawPrimaryCues,
  required List<ParsedSubtitleCue> mappedPrimaryCues,
  required int primaryOffsetMs,
  required SubtitleTimelineMap? primaryMap,
  required List<ParsedSubtitleCue> secondaryCues,
}) {
  if (primaryMap == null || primaryMap.isSingleConstantShift) {
    final est = DualTrackAligner.estimateRelativeOffsetMs(
      primary: mappedPrimaryCues,
      secondary: secondaryCues,
    );
    final absoluteOffset = primaryOffsetMs + est.offsetMs;
    return (
      offsetMs: absoluteOffset,
      timelineMap: null,
      appliedOffsetMs: absoluteOffset,
    );
  }

  final estRaw = DualTrackAligner.estimateRelativeOffsetMs(
    primary: rawPrimaryCues,
    secondary: secondaryCues,
  );
  final scaledShiftMs = (estRaw.offsetMs * primaryMap.scale).round();

  final orderedPrimary = List<ParsedSubtitleCue>.of(rawPrimaryCues)
    ..sort((a, b) {
      final cmp = a.startMs.compareTo(b.startMs);
      return cmp != 0 ? cmp : a.index.compareTo(b.index);
    });
  final orderedSecondary = List<ParsedSubtitleCue>.of(secondaryCues)
    ..sort((a, b) {
      final cmp = a.index.compareTo(b.index);
      return cmp != 0 ? cmp : a.startMs.compareTo(b.startMs);
    });

  if (orderedPrimary.isEmpty ||
      orderedSecondary.isEmpty ||
      primaryMap.segments.isEmpty) {
    final fallbackMap = SubtitleTimelineMap(
      scale: primaryMap.scale,
      segments: primaryMap.segments
          .map(
            (s) => SubtitleTimelineSegment(
              startCueIndex: s.startCueIndex,
              endCueIndex: s.endCueIndex,
              offsetMs: s.offsetMs + scaledShiftMs,
            ),
          )
          .toList(growable: false),
    );
    return (
      offsetMs: primaryOffsetMs,
      timelineMap: fallbackMap,
      appliedOffsetMs: fallbackMap.primaryOffsetMs + primaryOffsetMs,
    );
  }

  int segmentOffsetForPrimaryCueIndex(int cueIndex) {
    var seg = primaryMap.segments.first;
    for (final candidate in primaryMap.segments) {
      if (cueIndex >= candidate.startCueIndex &&
          cueIndex <= candidate.endCueIndex) {
        return candidate.offsetMs;
      }
      if (cueIndex >= candidate.startCueIndex) {
        seg = candidate;
      }
    }
    return seg.offsetMs;
  }

  // Map each secondary cue (in cue-index order) to the nearest raw primary
  // cue timestamp shifted into secondary's pre-scale coordinate space.
  final secondarySegments = <SubtitleTimelineSegment>[];
  var primaryCursor = 0;
  for (final secCue in orderedSecondary) {
    final targetPrimaryStart = secCue.startMs + estRaw.offsetMs;
    while (primaryCursor + 1 < orderedPrimary.length) {
      final curDist =
          (orderedPrimary[primaryCursor].startMs - targetPrimaryStart).abs();
      final nextDist =
          (orderedPrimary[primaryCursor + 1].startMs - targetPrimaryStart)
              .abs();
      if (nextDist <= curDist) {
        primaryCursor++;
      } else {
        break;
      }
    }
    final segOffset =
        segmentOffsetForPrimaryCueIndex(orderedPrimary[primaryCursor].index) +
            scaledShiftMs;
    if (secondarySegments.isNotEmpty &&
        secondarySegments.last.offsetMs == segOffset) {
      final prev = secondarySegments.last;
      secondarySegments[secondarySegments.length - 1] = SubtitleTimelineSegment(
        startCueIndex: prev.startCueIndex,
        endCueIndex: secCue.index,
        offsetMs: prev.offsetMs,
      );
    } else {
      secondarySegments.add(
        SubtitleTimelineSegment(
          startCueIndex: secCue.index,
          endCueIndex: secCue.index,
          offsetMs: segOffset,
        ),
      );
    }
  }

  final secondaryMap = SubtitleTimelineMap(
    scale: primaryMap.scale,
    segments: secondarySegments,
  );
  return (
    offsetMs: primaryOffsetMs,
    timelineMap: secondaryMap,
    appliedOffsetMs: secondaryMap.primaryOffsetMs + primaryOffsetMs,
  );
}
