import 'package:core_foundation/core_foundation.dart';

import 'review_scheduler_port.dart';

/// Top-level flashcard queue filter options.
enum FlashcardStatusFilter {
  dueToday,
  all,
  archived,
}

/// Three frozen Stage 1 flashcard categories.
enum FlashcardCategory {
  word,
  subtitle,
  clip,
}

/// Preferred Flashcards layout mode.
enum FlashcardViewMode {
  card,
  list,
}

/// Persisted Flashcards module preferences stored in `app_settings`.
final class FlashcardSettings {
  const FlashcardSettings({
    this.defaultViewMode = FlashcardViewMode.card,
    this.autoPlayAudio = true,
    this.showContextSentence = true,
    this.showTranslationOnFront = false,
    this.hapticFeedback = true,
    this.englishAccentTag = 'en-GB',
    this.audioSpeed = 1.0,
  });

  final FlashcardViewMode defaultViewMode;
  final bool autoPlayAudio;
  final bool showContextSentence;
  final bool showTranslationOnFront;
  final bool hapticFeedback;
  final String englishAccentTag;
  final double audioSpeed;

  FlashcardSettings copyWith({
    FlashcardViewMode? defaultViewMode,
    bool? autoPlayAudio,
    bool? showContextSentence,
    bool? showTranslationOnFront,
    bool? hapticFeedback,
    String? englishAccentTag,
    double? audioSpeed,
  }) {
    return FlashcardSettings(
      defaultViewMode: defaultViewMode ?? this.defaultViewMode,
      autoPlayAudio: autoPlayAudio ?? this.autoPlayAudio,
      showContextSentence: showContextSentence ?? this.showContextSentence,
      showTranslationOnFront:
          showTranslationOnFront ?? this.showTranslationOnFront,
      hapticFeedback: hapticFeedback ?? this.hapticFeedback,
      englishAccentTag: englishAccentTag ?? this.englishAccentTag,
      audioSpeed: audioSpeed ?? this.audioSpeed,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'defaultViewMode': defaultViewMode.name,
        'autoPlayAudio': autoPlayAudio,
        'showContextSentence': showContextSentence,
        'showTranslationOnFront': showTranslationOnFront,
        'hapticFeedback': hapticFeedback,
        'englishAccentTag': englishAccentTag,
        'audioSpeed': audioSpeed,
      };

  factory FlashcardSettings.fromJson(Map<String, dynamic> json) {
    final modeName = json['defaultViewMode'] as String?;
    return FlashcardSettings(
      defaultViewMode: modeName == FlashcardViewMode.list.name
          ? FlashcardViewMode.list
          : FlashcardViewMode.card,
      autoPlayAudio: json['autoPlayAudio'] as bool? ?? true,
      showContextSentence: json['showContextSentence'] as bool? ?? true,
      showTranslationOnFront: json['showTranslationOnFront'] as bool? ?? false,
      hapticFeedback: json['hapticFeedback'] as bool? ?? true,
      englishAccentTag: json['englishAccentTag'] as String? ?? 'en-GB',
      audioSpeed: (json['audioSpeed'] as num?)?.toDouble() ?? 1.0,
    );
  }
}

/// Hydrated flashcard item paired with source detachment status and an
/// algorithm-agnostic [scheduleDisplay] projection.
final class FlashcardViewItem {
  const FlashcardViewItem({
    required this.card,
    required this.isSourceDetached,
    required this.scheduleDisplay,
    this.sourceTitle,
    this.clipStartMs,
    this.clipEndMs,
    this.clipSegments = const <ClipTranscriptSegment>[],
  });

  final FlashcardRecord card;
  final bool isSourceDetached;
  final ReviewScheduleDisplayState scheduleDisplay;
  final String? sourceTitle;
  final int? clipStartMs;
  final int? clipEndMs;
  final List<ClipTranscriptSegment> clipSegments;
}

/// Pure-Dart port managing spaced-repetition flashcard scheduling, language
/// isolation, mistake-pool feedback into Dictation, and CAS audio resolution.
///
/// Concrete SQLite/Drift implementation lives strictly in `adapter_storage`.
abstract interface class FlashcardRepository {
  static const String settingsKey = 'flashcards.settings';

  Future<Result<List<FlashcardViewItem>, EchoError>> loadCards({
    required String languageCode,
    FlashcardStatusFilter statusFilter = FlashcardStatusFilter.dueToday,
    FlashcardCategory? category,
    int? nowMs,
  });

  Future<Result<FlashcardRecord, EchoError>> reviewCard({
    required String cardId,
    required ReviewRating rating,
    int? elapsedMs,
    int? nowMs,
  });

  Future<Result<FlashcardRecord, EchoError>> postponeCard({
    required String cardId,
    required int dueAtMs,
    int? nowMs,
  });

  Future<Result<void, EchoError>> editCardNote(
    String cardId,
    String backMeaning,
  );

  Future<Result<void, EchoError>> setArchived(
    String cardId, {
    required bool archived,
  });

  Future<Result<void, EchoError>> deleteCard(String cardId);

  Future<Result<FlashcardSettings, EchoError>> loadSettings();

  Future<Result<void, EchoError>> saveSettings(FlashcardSettings settings);
}
