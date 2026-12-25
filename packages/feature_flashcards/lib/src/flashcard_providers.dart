import 'dart:async';
import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_srs/engine_srs.dart' as srs;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Public aliases keep the feature API concise while the persisted repository
/// remains owned by engine_srs.
typedef FlashcardStatusFilter = srs.FlashcardStatusFilter;
typedef FlashcardCategory = srs.FlashcardCategory;
typedef FlashcardViewMode = srs.FlashcardViewMode;

/// Shared database provider expected to be overridden at app root [ProviderScope].
final flashcardsDatabaseProvider = Provider<EchoDatabase>((ref) {
  throw UnimplementedError('flashcardsDatabaseProvider must be overridden');
});

/// Optional cross-feature domain event bus seam.
final flashcardsEventBusProvider = Provider<DomainEventBus?>((ref) => null);

/// Content-addressed blob storage seam derived from [flashcardsDatabaseProvider].
final flashcardsCasAssetStoreProvider = Provider<CasAssetStore>((ref) {
  return CasAssetStore(db: ref.watch(flashcardsDatabaseProvider));
});

/// Offline UK/US pronunciation speaker seam.
final flashcardsPronunciationProvider = Provider<PronunciationSpeaker>((ref) {
  final speaker = FakePronunciationSpeaker();
  ref.onDispose(() {
    unawaited(speaker.stop());
  });
  return speaker;
});

/// Active target learning language code for isolated flashcards (defaults `en`).
final flashcardActiveLanguageProvider = StateProvider<String>((ref) => 'en');

/// Current queue filter (`今日待复习 | 全部 | 已归档`).
final flashcardStatusFilterProvider = StateProvider<FlashcardStatusFilter>(
  (ref) => FlashcardStatusFilter.dueToday,
);

/// V6 exposes three category tabs. The prototype opens on subtitle cards.
final flashcardCategoryProvider = StateProvider<FlashcardCategory?>(
  (ref) => FlashcardCategory.subtitle,
);

/// Layout toggle between Card Stage and List View on narrower viewports.
final flashcardIsCardModeProvider = StateProvider<bool>((ref) => true);

/// Incrementing tick to refresh queries after reviews, edits, or events.
final flashcardRefreshTickProvider = StateProvider<int>((ref) => 0);

/// V6 settings extend the engine settings with feature-owned sidebar controls.
///
/// The engine package remains untouched: [toEngineSettings] preserves the
/// repository's existing persisted contract, while [toJson] stores the extra
/// V6 fields alongside it in the same app setting.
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

  factory FlashcardSettings.fromEngine(
    srs.FlashcardSettings base, {
    bool sidebarDelete = true,
    bool sidebarArchive = true,
    bool sidebarDefinition = true,
    bool sidebarNetwork = false,
  }) {
    return FlashcardSettings(
      defaultViewMode: base.defaultViewMode,
      autoPlayAudio: base.autoPlayAudio,
      showContextSentence: base.showContextSentence,
      showTranslationOnFront: base.showTranslationOnFront,
      hapticFeedback: base.hapticFeedback,
      englishAccentTag: base.englishAccentTag,
      audioSpeed: base.audioSpeed,
      sidebarDelete: sidebarDelete,
      sidebarArchive: sidebarArchive,
      sidebarDefinition: sidebarDefinition,
      sidebarNetwork: sidebarNetwork,
    );
  }

  factory FlashcardSettings.fromJson(Map<String, dynamic> json) {
    final engine = srs.FlashcardSettings.fromJson(json);
    return FlashcardSettings.fromEngine(
      engine,
      sidebarDelete: json['sidebarDelete'] as bool? ?? true,
      sidebarArchive: json['sidebarArchive'] as bool? ?? true,
      sidebarDefinition: json['sidebarDefinition'] as bool? ?? true,
      sidebarNetwork: json['sidebarNetwork'] as bool? ?? false,
    );
  }

  srs.FlashcardSettings toEngineSettings() {
    return srs.FlashcardSettings(
      defaultViewMode: defaultViewMode,
      autoPlayAudio: autoPlayAudio,
      showContextSentence: showContextSentence,
      showTranslationOnFront: showTranslationOnFront,
      hapticFeedback: hapticFeedback,
      englishAccentTag: englishAccentTag,
      audioSpeed: audioSpeed,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      ...toEngineSettings().toJson(),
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

/// Review-scheduler-backed flashcard repository.
final flashcardRepositoryProvider = Provider<srs.FlashcardRepository>((ref) {
  return srs.FlashcardRepository(
    db: ref.watch(flashcardsDatabaseProvider),
    casStore: ref.watch(flashcardsCasAssetStoreProvider),
    eventBus: ref.watch(flashcardsEventBusProvider),
    scheduler: ref.watch(srs.reviewSchedulerPortProvider),
  );
});

/// Persisted [FlashcardSettings] loaded from `app_settings`.
final flashcardSettingsProvider = FutureProvider<FlashcardSettings>((ref) async {
  ref.watch(flashcardRefreshTickProvider);
  final db = ref.watch(flashcardsDatabaseProvider);
  final raw = await db.getSetting(FlashcardSettings.settingsKey);
  if (raw != null && raw.isNotEmpty) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return FlashcardSettings.fromJson(decoded);
      }
      if (decoded is Map) {
        return FlashcardSettings.fromJson(
          Map<String, dynamic>.from(decoded),
        );
      }
    } catch (_) {
      // Fall through to the engine-owned decoder and its safe defaults.
    }
  }

  final res = await ref.read(flashcardRepositoryProvider).loadSettings();
  return res.fold(
    onOk: FlashcardSettings.fromEngine,
    onErr: (_) => const FlashcardSettings(),
  );
});

/// Language-isolated flashcards filtered by status & category.
final flashcardsListProvider =
    FutureProvider<List<srs.FlashcardViewItem>>((ref) async {
  ref.watch(flashcardRefreshTickProvider);
  final repo = ref.watch(flashcardRepositoryProvider);
  final lang = ref.watch(flashcardActiveLanguageProvider);
  final filter = ref.watch(flashcardStatusFilterProvider);
  final category = ref.watch(flashcardCategoryProvider);
  final res = await repo.loadCards(
    languageCode: lang,
    statusFilter: filter,
    category: category,
  );
  return res.fold(
    onOk: (v) => v,
    onErr: (_) => const <srs.FlashcardViewItem>[],
  );
});
