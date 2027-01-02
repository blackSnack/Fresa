import 'dart:math' as math;

import 'package:engine_subtitle/engine_subtitle.dart';

/// Measures how tightly [candidateSecondary] aligns onto [targetPrimary]
/// across beginning, middle, and end using nearest-timestamp cue pairs.
({
  int matchedCount,
  int medianAbsErrMs,
  int endToEndDriftMs,
}) _evaluateSecondaryFit({
  required List<ParsedSubtitleCue> targetPrimary,
  required List<ParsedSubtitleCue> candidateSecondary,
}) {
  if (targetPrimary.isEmpty || candidateSecondary.isEmpty) {
    return (matchedCount: 0, medianAbsErrMs: 999999, endToEndDriftMs: 999999);
  }
  final orderedP = List<ParsedSubtitleCue>.of(targetPrimary)
    ..sort((a, b) => a.startMs.compareTo(b.startMs));
  final orderedS = List<ParsedSubtitleCue>.of(candidateSecondary)
    ..sort((a, b) => a.startMs.compareTo(b.startMs));

  const maxMatchMs = 1500;
  final absErrs = <int>[];
  final signedErrs = <int>[];
  var pCursor = 0;

  for (final sec in orderedS) {
    while (pCursor + 1 < orderedP.length) {
      final curDist = (orderedP[pCursor].startMs - sec.startMs).abs();
      final nextDist = (orderedP[pCursor + 1].startMs - sec.startMs).abs();
      if (nextDist <= curDist) {
        pCursor++;
      } else {
        break;
      }
    }
    final err = sec.startMs - orderedP[pCursor].startMs;
    if (err.abs() <= maxMatchMs) {
      absErrs.add(err.abs());
      signedErrs.add(err);
    }
  }

  if (absErrs.isEmpty) {
    return (matchedCount: 0, medianAbsErrMs: 999999, endToEndDriftMs: 999999);
  }
  final sortedAbs = List<int>.of(absErrs)..sort();
  final medianAbs = sortedAbs[sortedAbs.length ~/ 2];

  // Compare average signed residual of the first third vs last third to
  // detect progressive drift (e.g. double-scaled framerate mismatch).
  var driftMs = 0;
  if (signedErrs.length >= 4) {
    final third = math.max<int>(1, signedErrs.length ~/ 3);
    final headMean =
        signedErrs.take(third).reduce((a, b) => a + b) / third;
    final tailMean = signedErrs
            .skip(signedErrs.length - third)
            .reduce((a, b) => a + b) /
        third;
    driftMs = (tailMean - headMean).abs().round();
  }

  return (
    matchedCount: absErrs.length,
    medianAbsErrMs: medianAbs,
    endToEndDriftMs: driftMs,
  );
}

/// Computes the secondary subtitle track's persisted `(offsetMs, timelineMap)`
/// so secondary-to-primary alignment inherits framerate scaling and piecewise
/// cut segments from [primaryMap] **only** when evidence confirms the
/// secondary shares the primary track's raw pre-scale timebase.
///
/// If the secondary subtitle already matches the video's mapped timebase (or
/// evidence is ambiguous/insufficient), this falls back cleanly to scalar
/// alignment against [mappedPrimaryCues] with `timelineMap = null` so an
/// already-correct secondary track is never double-scaled.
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
  final estMapped = DualTrackAligner.estimateRelativeOffsetMs(
    primary: mappedPrimaryCues,
    secondary: secondaryCues,
  );
  final scalarOffset = primaryOffsetMs + estMapped.offsetMs;
  final scalarResult = (
    offsetMs: scalarOffset,
    timelineMap: null,
    appliedOffsetMs: scalarOffset,
  );

  if (primaryMap == null || primaryMap.isSingleConstantShift) {
    return scalarResult;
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
    return scalarResult;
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

  int findNearestPrimaryIndex(int targetStartMs) {
    var lo = 0;
    var hi = orderedPrimary.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (orderedPrimary[mid].startMs < targetStartMs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo > 0) {
      final prevDist = (orderedPrimary[lo - 1].startMs - targetStartMs).abs();
      final currDist = (orderedPrimary[lo].startMs - targetStartMs).abs();
      if (prevDist <= currDist) {
        return lo - 1;
      }
    }
    return lo;
  }

  // Map each secondary cue independently (by binary search in raw primary
  // timestamp space) so non-monotonic secondary cue indices never leak a late
  // segment offset back onto earlier cues, then assemble segments in cue-index
  // order.
  final secondarySegments = <SubtitleTimelineSegment>[];
  for (final secCue in orderedSecondary) {
    final targetPrimaryStart = secCue.startMs + estRaw.offsetMs;
    final nearestIdx = findNearestPrimaryIndex(targetPrimaryStart);
    final segOffset =
        segmentOffsetForPrimaryCueIndex(orderedPrimary[nearestIdx].index) +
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

  final inheritedMap = SubtitleTimelineMap(
    scale: primaryMap.scale,
    segments: secondarySegments,
  );

  // Compare candidate alignment against mappedPrimaryCues (without double-
  // counting primaryOffsetMs, which applies identically to both candidates).
  final scalarCandidateCues = secondaryCues
      .map(
        (c) => c.copyWith(
          startMs: math.max<int>(0, c.startMs + estMapped.offsetMs),
          endMs: math.max<int>(200, c.endMs + estMapped.offsetMs),
        ),
      )
      .toList(growable: false);
  final inheritedCandidateCues = inheritedMap.apply(secondaryCues);

  final scalarFit = _evaluateSecondaryFit(
    targetPrimary: mappedPrimaryCues,
    candidateSecondary: scalarCandidateCues,
  );
  final inheritedFit = _evaluateSecondaryFit(
    targetPrimary: mappedPrimaryCues,
    candidateSecondary: inheritedCandidateCues,
  );

  // Inherit primaryMap ONLY when the raw-timebase candidate has solid
  // multi-cue support and clearly beats scalar alignment against the already-
  // mapped primary track. Ambiguous or already-synced secondary tracks keep
  // scalar alignment (never force-scaling an independent track).
  final hasSolidSupport =
      inheritedFit.matchedCount >= 2 &&
      inheritedFit.matchedCount >= scalarFit.matchedCount;
  final clearlyBeatsScalar =
      inheritedFit.matchedCount > scalarFit.matchedCount ||
      (scalarFit.medianAbsErrMs - inheritedFit.medianAbsErrMs) >= 150 ||
      (scalarFit.endToEndDriftMs - inheritedFit.endToEndDriftMs) >= 300;

  if (!hasSolidSupport || !clearlyBeatsScalar) {
    return scalarResult;
  }

  return (
    offsetMs: primaryOffsetMs,
    timelineMap: inheritedMap,
    appliedOffsetMs: inheritedMap.primaryOffsetMs + primaryOffsetMs,
  );
}
