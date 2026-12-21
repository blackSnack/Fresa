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

/// Stored subtitle candidate attached to a specific media slot so users can
/// switch between imported/downloaded/AI subtitles with mutually exclusive toggles.
final class SubtitleTrackCandidate {
  const SubtitleTrackCandidate({
    required this.id,
    required this.slot,
    required this.originType,
    required this.label,
    required this.languageCode,
    required this.fileBlobHash,
    required this.addedAtMs,
    this.isActive = false,
  });

  final String id;
  final SubtitleSlot slot;
  final SubtitleOriginType originType;
  final String label;
  final String languageCode;
  final String fileBlobHash;
  final int addedAtMs;
  final bool isActive;

  SubtitleTrackCandidate copyWith({
    String? label,
    String? languageCode,
    bool? isActive,
  }) {
    return SubtitleTrackCandidate(
      id: id,
      slot: slot,
      originType: originType,
      label: label ?? this.label,
      languageCode: languageCode ?? this.languageCode,
      fileBlobHash: fileBlobHash,
      addedAtMs: addedAtMs,
      isActive: isActive ?? this.isActive,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'slot': slot.dbValue,
        'originType': originType.dbValue,
        'label': label,
        'languageCode': languageCode,
        'fileBlobHash': fileBlobHash,
        'addedAtMs': addedAtMs,
      };

  factory SubtitleTrackCandidate.fromJson(
    Map<String, dynamic> json, {
    bool isActive = false,
  }) {
    final slotDb = json['slot'] as String? ?? SubtitleSlot.primaryTarget.dbValue;
    final originDb =
        json['originType'] as String? ?? SubtitleOriginType.localFile.dbValue;
    return SubtitleTrackCandidate(
      id: json['id'] as String? ?? '',
      slot: SubtitleSlot.values.firstWhere(
        (s) => s.dbValue == slotDb,
        orElse: () => SubtitleSlot.primaryTarget,
      ),
      originType: SubtitleOriginType.values.firstWhere(
        (o) => o.dbValue == originDb,
        orElse: () => SubtitleOriginType.localFile,
      ),
      label: json['label'] as String? ?? '已导入字幕',
      languageCode: json['languageCode'] as String? ?? 'en',
      fileBlobHash: json['fileBlobHash'] as String? ?? '',
      addedAtMs: (json['addedAtMs'] as num?)?.toInt() ?? 0,
      isActive: isActive,
    );
  }
}

/// Persisted subtitle track snapshot after alignment and non-destructive patches.
final class AlignedSubtitleTrack {
  const AlignedSubtitleTrack({
    required this.mediaId,
    required this.cues,
    this.primaryBindingId,
    this.primaryLanguageCode,
    this.primaryOriginType,
    this.primaryOffsetMs = 0,
    this.primarySegmentCount = 1,
    this.primaryScale = 1.0,
    this.secondaryBindingId,
    this.secondaryLanguageCode,
    this.secondaryOriginType,
    this.secondaryOffsetMs = 0,
    this.secondarySegmentCount = 1,
    this.secondaryScale = 1.0,
  });

  final String mediaId;
  final List<ParsedSubtitleCue> cues;
  final String? primaryBindingId;
  final String? primaryLanguageCode;
  final String? primaryOriginType;
  final int primaryOffsetMs;
  final int primarySegmentCount;
  final double primaryScale;
  final String? secondaryBindingId;
  final String? secondaryLanguageCode;
  final String? secondaryOriginType;
  final int secondaryOffsetMs;
  final int secondarySegmentCount;
  final double secondaryScale;
}
