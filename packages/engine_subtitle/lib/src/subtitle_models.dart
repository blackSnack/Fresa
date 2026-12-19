/// Database slot names for the dual-track subtitle model.
enum SubtitleSlot {
  primaryTarget('primary_target'),
  secondaryNative('secondary_native');

  const SubtitleSlot(this.dbValue);
  final String dbValue;
}

/// Subtitle source provenance stored in `subtitle_bindings.origin_type`.
enum SubtitleOriginType {
  embedded('embedded'),
  localFile('local_file'),
  onlineDl('online_dl'),
  aiAsr('ai_asr'),
  aiTranslate('ai_translate');

  const SubtitleOriginType(this.dbValue);
  final String dbValue;
}

/// Decoded subtitle text alongside detected encoding name.
final class DecodedSubtitle {
  const DecodedSubtitle({
    required this.encodingName,
    required this.text,
  });

  final String encodingName;
  final String text;
}

/// Single normalized subtitle cue produced by [FormatParser] and [DualTrackAligner].
final class ParsedSubtitleCue {
  const ParsedSubtitleCue({
    required this.index,
    required this.startMs,
    required this.endMs,
    required this.text,
    this.translation = '',
  });

  final int index;
  final int startMs;
  final int endMs;
  final String text;
  final String translation;

  ParsedSubtitleCue copyWith({
    int? index,
    int? startMs,
    int? endMs,
    String? text,
    String? translation,
  }) {
    return ParsedSubtitleCue(
      index: index ?? this.index,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      text: text ?? this.text,
      translation: translation ?? this.translation,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'index': index,
        'startMs': startMs,
        'endMs': endMs,
        'text': text,
        'translation': translation,
      };

  factory ParsedSubtitleCue.fromJson(Map<String, dynamic> json) {
    return ParsedSubtitleCue(
      index: (json['index'] as num).toInt(),
      startMs: (json['startMs'] as num).toInt(),
      endMs: (json['endMs'] as num).toInt(),
      text: json['text'] as String? ?? '',
      translation: json['translation'] as String? ?? '',
    );
  }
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

/// Persisted subtitle track snapshot after alignment and non-destructive patches.
final class AlignedSubtitleTrack {
  const AlignedSubtitleTrack({
    required this.mediaId,
    required this.cues,
    this.primaryBindingId,
    this.primaryLanguageCode,
    this.primaryOriginType,
    this.secondaryBindingId,
    this.secondaryLanguageCode,
    this.secondaryOriginType,
    this.secondaryOffsetMs = 0,
  });

  final String mediaId;
  final List<ParsedSubtitleCue> cues;
  final String? primaryBindingId;
  final String? primaryLanguageCode;
  final String? primaryOriginType;
  final String? secondaryBindingId;
  final String? secondaryLanguageCode;
  final String? secondaryOriginType;
  final int secondaryOffsetMs;
}
