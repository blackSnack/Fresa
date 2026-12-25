import 'package:core_foundation/core_foundation.dart' show ParsedSubtitleCue;

export 'package:core_foundation/core_foundation.dart'
    show
        AlignedSubtitleTrack,
        ParsedSubtitleCue,
        SubtitleOriginType,
        SubtitleSlot,
        SubtitleTrackCandidate;

/// Decoded subtitle text alongside detected encoding name.
final class DecodedSubtitle {
  const DecodedSubtitle({
    required this.encodingName,
    required this.text,
  });

  final String encodingName;
  final String text;
}

/// Output of mixed bilingual line splitting.
final class BilingualSplitResult {
  const BilingualSplitResult({
    required this.isBilingualDetected,
    required this.primaryCues,
    required this.secondaryCues,
  });

  final bool isBilingualDetected;
  final List<ParsedSubtitleCue> primaryCues;
  final List<ParsedSubtitleCue> secondaryCues;
}
