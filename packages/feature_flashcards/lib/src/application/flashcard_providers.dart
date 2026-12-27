import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_srs/engine_srs.dart' as srs;
import 'package:riverpod/riverpod.dart';

import 'flashcard_models.dart';

/// Fail-fast placeholder for [AppSettingStorePort] persisting extended V6
/// flashcard settings (ADR-0007 Rule #11).
final flashcardsAppSettingStoreProvider = Provider<AppSettingStorePort>(
  (ref) => requirePortOverride(
    'flashcardsAppSettingStoreProvider',
    moduleName: 'feature_flashcards',
  ),
);

/// Fail-fast placeholder for the cross-feature [DomainEventBus] seam
/// (ADR-0007 Rule #11).
final flashcardsEventBusProvider = Provider<DomainEventBus>(
  (ref) => requirePortOverride(
    'flashcardsEventBusProvider',
    moduleName: 'feature_flashcards',
  ),
);

/// Fail-fast placeholder for [CasAssetStorePort] (ADR-0007 Rule #11).
final flashcardsCasAssetStoreProvider = Provider<CasAssetStorePort>(
  (ref) => requirePortOverride(
    'flashcardsCasAssetStoreProvider',
    moduleName: 'feature_flashcards',
  ),
);

/// Fail-fast placeholder for offline UK/US [PronunciationSpeaker]
/// (ADR-0007 Rule #11).
final flashcardsPronunciationProvider = Provider<PronunciationSpeaker>(
  (ref) => requirePortOverride(
    'flashcardsPronunciationProvider',
    moduleName: 'feature_flashcards',
  ),
);

/// Fail-fast placeholder for [srs.FlashcardRepository] (ADR-0007 Rule #11).
final flashcardRepositoryProvider = Provider<srs.FlashcardRepository>(
  (ref) => requirePortOverride(
    'flashcardRepositoryProvider',
    moduleName: 'feature_flashcards',
  ),
);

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

srs.FlashcardStatusFilter _toEngineStatusFilter(FlashcardStatusFilter filter) =>
    switch (filter) {
      FlashcardStatusFilter.dueToday => srs.FlashcardStatusFilter.dueToday,
      FlashcardStatusFilter.all => srs.FlashcardStatusFilter.all,
      FlashcardStatusFilter.archived => srs.FlashcardStatusFilter.archived,
    };

srs.FlashcardCategory _toEngineCategory(FlashcardCategory category) =>
    switch (category) {
      FlashcardCategory.word => srs.FlashcardCategory.word,
      FlashcardCategory.subtitle => srs.FlashcardCategory.subtitle,
      FlashcardCategory.clip => srs.FlashcardCategory.clip,
    };

FlashcardViewMode _fromEngineViewMode(srs.FlashcardViewMode mode) =>
    switch (mode) {
      srs.FlashcardViewMode.card => FlashcardViewMode.card,
      srs.FlashcardViewMode.list => FlashcardViewMode.list,
    };

srs.FlashcardViewMode _toEngineViewMode(FlashcardViewMode mode) =>
    switch (mode) {
      FlashcardViewMode.card => srs.FlashcardViewMode.card,
      FlashcardViewMode.list => srs.FlashcardViewMode.list,
    };

FlashcardSettings _flashcardSettingsFromEngine(
  srs.FlashcardSettings base, {
  bool sidebarDelete = true,
  bool sidebarArchive = true,
  bool sidebarDefinition = true,
  bool sidebarNetwork = false,
}) {
  return FlashcardSettings(
    defaultViewMode: _fromEngineViewMode(base.defaultViewMode),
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

srs.FlashcardSettings _flashcardSettingsToEngine(FlashcardSettings settings) {
  return srs.FlashcardSettings(
    defaultViewMode: _toEngineViewMode(settings.defaultViewMode),
    autoPlayAudio: settings.autoPlayAudio,
    showContextSentence: settings.showContextSentence,
    showTranslationOnFront: settings.showTranslationOnFront,
    hapticFeedback: settings.hapticFeedback,
    englishAccentTag: settings.englishAccentTag,
    audioSpeed: settings.audioSpeed,
  );
}

FlashcardQueueItem _toQueueItem(srs.FlashcardViewItem item) {
  final clipSegments = item.card.cardType == 'clip'
      ? (item.clipSegments.isNotEmpty
          ? item.clipSegments
          : ClipTranscriptCodec.decodeSegments(
              null,
              fallbackText: item.card.contextSentence,
              fallbackTranslation: item.card.contextTrans,
              fallbackStartMs: item.clipStartMs ?? 0,
              fallbackEndMs: item.clipEndMs ?? 0,
            ))
      : const <ClipTranscriptSegment>[];
  return FlashcardQueueItem(
    card: item.card,
    isSourceDetached: item.isSourceDetached,
    isNew: item.scheduleDisplay.isNew,
    intervalDays: item.scheduleDisplay.intervalDays,
    dueAtMs: item.scheduleDisplay.dueAtMs,
    badgeLabel: item.scheduleDisplay.badgeLabel,
    queueLabel: item.scheduleDisplay.queueLabel,
    sourceTitle: item.sourceTitle,
    clipStartMs: item.clipStartMs,
    clipEndMs: item.clipEndMs,
    clipSegments: clipSegments,
  );
}

/// UI-safe use-case facade shielding `lib/src/ui/` from direct `engine_*`
/// imports and database writes (ADR-0007 Rules #1, #6).
final class FlashcardActions {
  const FlashcardActions({
    required srs.FlashcardRepository repository,
    required AppSettingStorePort settingsStore,
    required CasAssetStorePort casStore,
    required PronunciationSpeaker speaker,
  })  : _repository = repository,
        _settingsStore = settingsStore,
        _casStore = casStore,
        _speaker = speaker;

  final srs.FlashcardRepository _repository;
  final AppSettingStorePort _settingsStore;
  final CasAssetStorePort _casStore;
  final PronunciationSpeaker _speaker;

  Future<Result<void, EchoError>> saveSettings(FlashcardSettings next) async {
    final engineRes = await _repository.saveSettings(
      _flashcardSettingsToEngine(next),
    );
    if (engineRes.isErr) {
      return engineRes;
    }
    return _settingsStore.setSetting(
      FlashcardSettings.settingsKey,
      jsonEncode(next.toJson()),
    );
  }

  Future<Result<void, EchoError>> deleteCard(String cardId) =>
      _repository.deleteCard(cardId);

  Future<Result<FlashcardRecord, EchoError>> reviewCard({
    required String cardId,
    required ReviewRating rating,
    int? elapsedMs,
    int? nowMs,
  }) =>
      _repository.reviewCard(
        cardId: cardId,
        rating: rating,
        elapsedMs: elapsedMs,
        nowMs: nowMs,
      );

  Future<Uint8List?> readCardAudioBytes(String sha256Hash) async =>
      (await _casStore.readBytes(sha256Hash)).valueOrNull;

  Future<Result<void, EchoError>> speakText(
    String text, {
    required PronunciationAccent accent,
  }) =>
      _speaker.speak(text, accent: accent);

  Future<void> stopSpeech() => _speaker.stop();
}

/// Provides UI-safe [FlashcardActions] wired to the injected ports.
final flashcardActionsProvider = Provider<FlashcardActions>((ref) {
  return FlashcardActions(
    repository: ref.watch(flashcardRepositoryProvider),
    settingsStore: ref.watch(flashcardsAppSettingStoreProvider),
    casStore: ref.watch(flashcardsCasAssetStoreProvider),
    speaker: ref.watch(flashcardsPronunciationProvider),
  );
});

/// Persisted [FlashcardSettings] loaded through [AppSettingStorePort] with
/// fallback to [srs.FlashcardRepository.loadSettings].
final flashcardSettingsProvider =
    FutureProvider<FlashcardSettings>((ref) async {
  ref.watch(flashcardRefreshTickProvider);
  final settingsStore = ref.watch(flashcardsAppSettingStoreProvider);
  final rawRes = await settingsStore.getSetting(FlashcardSettings.settingsKey);
  final raw = rawRes.valueOrNull;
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
      // Fall through to the repository-owned decoder and its safe defaults.
    }
  }

  final res = await ref.read(flashcardRepositoryProvider).loadSettings();
  return res.fold(
    onOk: _flashcardSettingsFromEngine,
    onErr: (_) => const FlashcardSettings(),
  );
});

/// Language-isolated flashcards filtered by status & category, projected into
/// UI-safe [FlashcardQueueItem]s.
final flashcardsListProvider =
    FutureProvider<List<FlashcardQueueItem>>((ref) async {
  ref.watch(flashcardRefreshTickProvider);
  final repo = ref.watch(flashcardRepositoryProvider);
  final lang = ref.watch(flashcardActiveLanguageProvider);
  final filter = ref.watch(flashcardStatusFilterProvider);
  final category = ref.watch(flashcardCategoryProvider);
  final res = await repo.loadCards(
    languageCode: lang,
    statusFilter: _toEngineStatusFilter(filter),
    category: category == null ? null : _toEngineCategory(category),
  );
  return res.fold(
    onOk: (items) => items.map(_toQueueItem).toList(growable: false),
    onErr: (_) => const <FlashcardQueueItem>[],
  );
});
