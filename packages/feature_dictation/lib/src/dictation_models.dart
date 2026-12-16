/// Dictation deck configuration persisted in Settings under
/// `dictation.config.<langCode>`.
final class DictationDeckConfig {
  const DictationDeckConfig({
    this.batchSize = 10,
    this.enableClipsAndFavorites = true,
    this.enableIntensiveCues = true,
    this.enableMistakePool = true,
    this.excludedMediaIds = const <String>[],
  });

  /// `5`, `10`, `20`, or `0` for unlimited.
  final int batchSize;
  final bool enableClipsAndFavorites;
  final bool enableIntensiveCues;
  final bool enableMistakePool;
  final List<String> excludedMediaIds;

  DictationDeckConfig copyWith({
    int? batchSize,
    bool? enableClipsAndFavorites,
    bool? enableIntensiveCues,
    bool? enableMistakePool,
    List<String>? excludedMediaIds,
  }) {
    return DictationDeckConfig(
      batchSize: batchSize ?? this.batchSize,
      enableClipsAndFavorites:
          enableClipsAndFavorites ?? this.enableClipsAndFavorites,
      enableIntensiveCues: enableIntensiveCues ?? this.enableIntensiveCues,
      enableMistakePool: enableMistakePool ?? this.enableMistakePool,
      excludedMediaIds: excludedMediaIds ?? this.excludedMediaIds,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'batchSize': batchSize,
        'enableClipsAndFavorites': enableClipsAndFavorites,
        'enableIntensiveCues': enableIntensiveCues,
        'enableMistakePool': enableMistakePool,
        'excludedMediaIds': excludedMediaIds,
      };

  factory DictationDeckConfig.fromJson(Map<String, dynamic> json) {
    final excludedRaw = json['excludedMediaIds'] as List<dynamic>? ?? const [];
    return DictationDeckConfig(
      batchSize: (json['batchSize'] as num?)?.toInt() ?? 10,
      enableClipsAndFavorites: json['enableClipsAndFavorites'] as bool? ?? true,
      enableIntensiveCues: json['enableIntensiveCues'] as bool? ?? true,
      enableMistakePool: json['enableMistakePool'] as bool? ?? true,
      excludedMediaIds:
          excludedRaw.map((e) => e.toString()).toList(growable: false),
    );
  }
}

/// Origin bucket of a scheduled dictation sentence.
enum DictationSourceKind {
  clipOrFavorite,
  intensiveCue,
  mistakePool,
}

/// Playable dictation prompt item drawn from 1 of the 3 configured pools.
final class DictationQueueItem {
  const DictationQueueItem({
    required this.id,
    required this.languageCode,
    required this.sourceKind,
    required this.sentenceText,
    this.translationText,
    this.mediaId,
    this.clipId,
    this.cardId,
    this.audioBlobHash,
    this.mistakeCount = 0,
    this.updatedAtMs = 0,
  });

  final String id;
  final String languageCode;
  final DictationSourceKind sourceKind;
  final String sentenceText;
  final String? translationText;
  final String? mediaId;
  final String? clipId;
  final String? cardId;
  final String? audioBlobHash;
  final int mistakeCount;
  final int updatedAtMs;
}

/// Typewriter input mode toggled via Zen `...` menu.
enum DictationInputMode {
  wordByWord,
  fullSentence,
}
