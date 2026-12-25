import 'dart:async';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dictation_models.dart';
import 'dictation_scheduler.dart';

/// Shared database provider expected to be overridden at app root `ProviderScope`.
final dictationDatabaseProvider = Provider<EchoDatabase>((ref) {
  throw UnimplementedError('dictationDatabaseProvider must be overridden');
});

/// Optional transitional override enabling pure-port study-library mode on
/// [dictationSchedulerProvider] without touching legacy `EchoDatabase`.
///
/// Remains nullable only until Flashcards and Dictation migrate off
/// `EchoDatabase` together (avoiding split-brain between stores).
final dictationLibraryIdProvider = Provider<StudyLibraryId?>((ref) => null);

/// Optional [LearningRecordPort] paired with [dictationLibraryIdProvider] so
/// dictation review logs use `target_kind = 'dictation'` with zero fake
/// `dictation-anchor-<lang>` flashcard rows (ADR-0007, #124 §5, #155).
final dictationLearningRecordPortProvider =
    Provider<LearningRecordPort?>((ref) => null);

/// Optional [MediaLibraryPort] supplying active media and subtitle bindings in
/// study-library mode.
final dictationMediaLibraryPortProvider =
    Provider<MediaLibraryPort?>((ref) => null);

/// Optional [ContainerAndGroupPort] enumerating series episodes in
/// study-library mode.
final dictationContainerAndGroupPortProvider =
    Provider<ContainerAndGroupPort?>((ref) => null);

/// Optional [StudyLibraryLifecyclePort] persisting `dictation.config.<lang>` in
/// study-library mode.
final dictationStudyLibraryLifecyclePortProvider =
    Provider<StudyLibraryLifecyclePort?>((ref) => null);

/// Optional cross-feature domain event bus seam.
final dictationEventBusProvider = Provider<DomainEventBus?>((ref) => null);

/// Content-addressed blob storage seam derived from [dictationDatabaseProvider].
final dictationCasAssetStoreProvider = Provider<CasAssetStore>((ref) {
  return CasAssetStore(db: ref.watch(dictationDatabaseProvider));
});

/// Offline UK/US pronunciation speaker seam for sentences without CAS blobs.
final dictationPronunciationProvider = Provider<PronunciationSpeaker>((ref) {
  final speaker = FakePronunciationSpeaker();
  ref.onDispose(() {
    unawaited(speaker.stop());
  });
  return speaker;
});

/// Compact core English dictionary used when saving missed dictation words.
final dictationCoreDictionaryProvider = Provider<CoreEnDictionary>((ref) {
  final dict = CoreEnDictionary.inMemory();
  ref.onDispose(dict.dispose);
  return dict;
});

/// Active target learning language code for Dictation (defaults `en`).
final dictationActiveLanguageProvider = StateProvider<String>((ref) => 'en');

/// Active [StudyLanguagePack] port providing dictation tokenization and loose
/// grading for [dictationActiveLanguageProvider] (#124 §5, #154).
///
/// Throws [StateError] when the active language code is unsupported instead of
/// silently falling back to English.
final dictationLanguagePackProvider = Provider<StudyLanguagePack>((ref) {
  final code = ref.watch(dictationActiveLanguageProvider);
  final pack = BaseLanguagePacks.byCode(code);
  if (pack == null) {
    throw StateError('Unsupported study language code for dictation: "$code"');
  }
  return pack;
});

/// Current CEFR level displayed on the minimalist breathing Entry Screen.
final dictationCefrLevelProvider = StateProvider<CefrLevel>((ref) => CefrLevel.b1);

/// Controls Zen Mode navigation suppression in [EchoShell] (bottom tabs & sidebar hidden).
final dictationZenModeProvider = StateProvider<bool>((ref) => false);

/// Incrementing tick used when Settings / clips / reviews update the dictation pool.
final dictationRefreshTickProvider = StateProvider<int>((ref) => 0);

/// Persisted 6-set dictation keystroke/error SFX settings synchronized from Settings.
final dictationSfxSettingsProvider =
    StateProvider<DictationSfxSettings>((ref) => const DictationSfxSettings());

/// Optional callback that plays a bundled WAV SFX asset path at [volume] (`0..100`).
typedef DictationSfxPlayCallback = Future<void> Function(
  String assetPath,
  int volume,
);

/// Injected at app root (`apps/echo_app`) using a dedicated `CasAudioBytesPlayer`
/// instance so short SFX never interrupt sentence audio playback.
final dictationSfxPlayAssetProvider =
    Provider<DictationSfxPlayCallback?>((ref) => null);

/// Authoritative subtitle snapshot port shared with player & library.
final dictationSubtitleSnapshotPortProvider = Provider<SubtitleSnapshotPort>(
  (ref) => SubtitleRepository(db: ref.watch(dictationDatabaseProvider)),
);

/// Pure-Dart 3-source scheduler for Dictation batches & mistake persistence.
///
/// When both [dictationLibraryIdProvider] and
/// [dictationLearningRecordPortProvider] are supplied, constructs the
/// study-library pure-port scheduler (`db == null`) so review logs never emit
/// fake `dictation-anchor-<lang>` flashcard rows.
final dictationSchedulerProvider = Provider<DictationScheduler>((ref) {
  final learningRecords = ref.watch(dictationLearningRecordPortProvider);
  final libraryId = ref.watch(dictationLibraryIdProvider);
  if (learningRecords != null && libraryId != null) {
    return DictationScheduler.forStudyLibrary(
      libraryId: libraryId,
      learningRecords: learningRecords,
      mediaLibrary: ref.watch(dictationMediaLibraryPortProvider),
      containerAndGroup: ref.watch(dictationContainerAndGroupPortProvider),
      libraryLifecycle: ref.watch(dictationStudyLibraryLifecyclePortProvider),
      dictionary: ref.watch(dictationCoreDictionaryProvider),
      eventBus: ref.watch(dictationEventBusProvider),
      snapshotPort: ref.watch(dictationSubtitleSnapshotPortProvider),
      cefrLevel: ref.watch(dictationCefrLevelProvider).label,
    );
  }
  return DictationScheduler(
    db: ref.watch(dictationDatabaseProvider),
    dictionary: ref.watch(dictationCoreDictionaryProvider),
    eventBus: ref.watch(dictationEventBusProvider),
    snapshotPort: ref.watch(dictationSubtitleSnapshotPortProvider),
    cefrLevel: ref.watch(dictationCefrLevelProvider).label,
  );
});

/// Reactive [DictationDeckConfig] reflecting `dictation.config.<lang>` changes.
final dictationConfigProvider = FutureProvider<DictationDeckConfig>((ref) async {
  ref.watch(dictationRefreshTickProvider);
  final lang = ref.watch(dictationActiveLanguageProvider);
  final scheduler = ref.watch(dictationSchedulerProvider);
  final res = await scheduler.loadConfig(lang);
  return res.fold(
    onOk: (v) => v,
    onErr: (_) => const DictationDeckConfig(),
  );
});
