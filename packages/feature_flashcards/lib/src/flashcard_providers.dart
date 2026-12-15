import 'dart:async';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_srs/engine_srs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared database provider expected to be overridden at app root `ProviderScope`.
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

/// Active category filter (`null` shows all; or `word | subtitle | clip`).
final flashcardCategoryProvider = StateProvider<FlashcardCategory?>((ref) => null);

/// Layout toggle between Card Stage and List View on narrower viewports.
final flashcardIsCardModeProvider = StateProvider<bool>((ref) => true);

/// Incrementing tick to refresh queries after reviews, edits, or events.
final flashcardRefreshTickProvider = StateProvider<int>((ref) => 0);

/// FSRS flashcard repository.
final flashcardRepositoryProvider = Provider<FlashcardRepository>((ref) {
  return FlashcardRepository(
    db: ref.watch(flashcardsDatabaseProvider),
    casStore: ref.watch(flashcardsCasAssetStoreProvider),
    eventBus: ref.watch(flashcardsEventBusProvider),
  );
});

/// Persisted [FlashcardSettings] loaded from `app_settings`.
final flashcardSettingsProvider = FutureProvider<FlashcardSettings>((ref) async {
  ref.watch(flashcardRefreshTickProvider);
  final repo = ref.watch(flashcardRepositoryProvider);
  final res = await repo.loadSettings();
  return res.fold(
    onOk: (v) => v,
    onErr: (_) => const FlashcardSettings(),
  );
});

/// Language-isolated flashcards filtered by status & category.
final flashcardsListProvider =
    FutureProvider<List<FlashcardViewItem>>((ref) async {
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
  return res.fold(onOk: (v) => v, onErr: (_) => const <FlashcardViewItem>[]);
});
