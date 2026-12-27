import 'package:core_foundation/core_foundation.dart';

/// Top-level flashcard queue filter options exposed to presentation widgets
/// without re-exporting `engine_srs` types (ADR-0007 Rule #1).
enum FlashcardStatusFilter {
  dueToday,
  all,
  archived,
}

/// Three frozen Stage 1 flashcard categories exposed to presentation widgets.
enum FlashcardCategory {
  word,
  subtitle,
  clip,
}

/// Preferred Flashcards layout mode exposed to presentation widgets.
enum FlashcardViewMode {
  card,
  list,
}

/// V6 settings extending engine flashcard preferences with feature-owned
/// sidebar controls.
final class FlashcardSettings {
  const FlashcardSettings({
    this.defaultViewMode = FlashcardViewMode.card,
    this.autoPlayAudio = true,
    this.showContextSentence = true,
    this.showTranslationOnFront = false,
    this.hapticFeedback = true,
    this.englishAccentTag = 'en-GB',
    this.audioSpeed = 1.0,
    this.sidebarDelete = true,
    this.sidebarArchive = true,
    this.sidebarDefinition = true,
    this.sidebarNetwork = false,
  });

  static const String settingsKey = 'flashcards.settings';

  final FlashcardViewMode defaultViewMode;
  final bool autoPlayAudio;
  final bool showContextSentence;
  final bool showTranslationOnFront;
  final bool hapticFeedback;
  final String englishAccentTag;
  final double audioSpeed;
  final bool sidebarDelete;
  final bool sidebarArchive;
  final bool sidebarDefinition;
  final bool sidebarNetwork;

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
      sidebarDelete: json['sidebarDelete'] as bool? ?? true,
      sidebarArchive: json['sidebarArchive'] as bool? ?? true,
      sidebarDefinition: json['sidebarDefinition'] as bool? ?? true,
      sidebarNetwork: json['sidebarNetwork'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'defaultViewMode': defaultViewMode.name,
      'autoPlayAudio': autoPlayAudio,
      'showContextSentence': showContextSentence,
      'showTranslationOnFront': showTranslationOnFront,
      'hapticFeedback': hapticFeedback,
      'englishAccentTag': englishAccentTag,
      'audioSpeed': audioSpeed,
      'sidebarDelete': sidebarDelete,
      'sidebarArchive': sidebarArchive,
      'sidebarDefinition': sidebarDefinition,
      'sidebarNetwork': sidebarNetwork,
    };
  }

  FlashcardSettings copyWith({
    FlashcardViewMode? defaultViewMode,
    bool? autoPlayAudio,
    bool? showContextSentence,
    bool? showTranslationOnFront,
    bool? hapticFeedback,
    String? englishAccentTag,
    double? audioSpeed,
    bool? sidebarDelete,
    bool? sidebarArchive,
    bool? sidebarDefinition,
    bool? sidebarNetwork,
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
      sidebarDelete: sidebarDelete ?? this.sidebarDelete,
      sidebarArchive: sidebarArchive ?? this.sidebarArchive,
      sidebarDefinition: sidebarDefinition ?? this.sidebarDefinition,
      sidebarNetwork: sidebarNetwork ?? this.sidebarNetwork,
    );
  }
}

/// Pure-Dart view model representing a queued flashcard in `lib/src/ui/`
/// without exposing `engine_srs` types (ADR-0007 Rule #1).
final class FlashcardQueueItem {
  const FlashcardQueueItem({
    required this.card,
    required this.isSourceDetached,
    required this.isNew,
    required this.dueAtMs,
    required this.badgeLabel,
    required this.queueLabel,
    this.intervalDays,
    this.sourceTitle,
    this.clipStartMs,
    this.clipEndMs,
    this.clipSegments = const <ClipTranscriptSegment>[],
  });

  final FlashcardRecord card;
  final bool isSourceDetached;
  final bool isNew;
  final int? intervalDays;
  final int dueAtMs;
  final String badgeLabel;
  final String queueLabel;
  final String? sourceTitle;
  final int? clipStartMs;
  final int? clipEndMs;
  final List<ClipTranscriptSegment> clipSegments;
}
