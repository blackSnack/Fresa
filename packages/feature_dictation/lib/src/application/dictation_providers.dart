import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:riverpod/riverpod.dart';

import 'dictation_grader.dart';
import 'dictation_models.dart';
import 'dictation_scheduler.dart';

/// Fail-fast placeholder for the bound [StudyLibraryId] owned by dictation
/// (ADR-0007 Rule #11).
final dictationLibraryIdProvider = Provider<StudyLibraryId>(
  (ref) => requirePortOverride(
    'dictationLibraryIdProvider',
    moduleName: 'feature_dictation',
  ),
);

/// Fail-fast placeholder for [LearningRecordPort] so dictation review logs use
/// `target_kind = 'dictation'` with zero fake `dictation-anchor-<lang>`
/// flashcard rows (ADR-0007 Rule #11, #124 §5, #155).
final dictationLearningRecordPortProvider = Provider<LearningRecordPort>(
  (ref) => requirePortOverride(
    'dictationLearningRecordPortProvider',
    moduleName: 'feature_dictation',
  ),
);

/// Fail-fast placeholder for [MediaLibraryPort] supplying active media and
/// subtitle bindings (ADR-0007 Rule #11).
final dictationMediaLibraryPortProvider = Provider<MediaLibraryPort>(
  (ref) => requirePortOverride(
    'dictationMediaLibraryPortProvider',
    moduleName: 'feature_dictation',
  ),
);

/// Fail-fast placeholder for [ContainerAndGroupPort] enumerating series
/// episodes (ADR-0007 Rule #11).
final dictationContainerAndGroupPortProvider = Provider<ContainerAndGroupPort>(
  (ref) => requirePortOverride(
    'dictationContainerAndGroupPortProvider',
    moduleName: 'feature_dictation',
  ),
);

/// Fail-fast placeholder for [StudyLibraryLifecyclePort] persisting
/// `dictation.config.<lang>` (ADR-0007 Rule #11).
final dictationStudyLibraryLifecyclePortProvider =
    Provider<StudyLibraryLifecyclePort>(
  (ref) => requirePortOverride(
    'dictationStudyLibraryLifecyclePortProvider',
    moduleName: 'feature_dictation',
  ),
);

/// Fail-fast placeholder for the cross-feature [DomainEventBus] seam
/// (ADR-0007 Rule #11).
final dictationEventBusProvider = Provider<DomainEventBus>(
  (ref) => requirePortOverride(
    'dictationEventBusProvider',
    moduleName: 'feature_dictation',
  ),
);

/// Fail-fast placeholder for [CasAssetStorePort] (ADR-0007 Rule #11).
final dictationCasAssetStoreProvider = Provider<CasAssetStorePort>(
  (ref) => requirePortOverride(
    'dictationCasAssetStoreProvider',
    moduleName: 'feature_dictation',
  ),
);

/// Fail-fast placeholder for offline UK/US [PronunciationSpeaker]
/// (ADR-0007 Rule #11).
final dictationPronunciationProvider = Provider<PronunciationSpeaker>(
  (ref) => requirePortOverride(
    'dictationPronunciationProvider',
    moduleName: 'feature_dictation',
  ),
);

/// Fail-fast placeholder for [DictionaryPort] used when looking up and
/// normalizing missed dictation words (ADR-0007 Rule #11, ADR-0009, #220).
final dictationDictionaryPortProvider = Provider<DictionaryPort>(
  (ref) => requirePortOverride(
    'dictationDictionaryPortProvider',
    moduleName: 'feature_dictation',
  ),
);

/// Active native/gloss language forwarded to [DictionaryPort.lookupWord] when
/// collecting missed dictation words (`apps/echo_app` overrides from
/// `settingsNativeLanguageProvider`).
final dictationGlossLanguageProvider = Provider<LanguageTag?>((ref) => null);

/// Fail-fast placeholder for the authoritative [SubtitleSnapshotPort] shared
/// with player & library (ADR-0007 Rule #11).
final dictationSubtitleSnapshotPortProvider = Provider<SubtitleSnapshotPort>(
  (ref) => requirePortOverride(
    'dictationSubtitleSnapshotPortProvider',
    moduleName: 'feature_dictation',
  ),
);

/// Active target learning language code for Dictation (defaults `en`).
final dictationActiveLanguageProvider = StateProvider<String>((ref) => 'en');

/// Active [StudyLanguagePack] port resolved dynamically from
/// [languagePackRegistryProvider] for [dictationActiveLanguageProvider]
/// (#124 §5, #154).
///
/// Supports dynamically registered packs (e.g. a synthetic `fr` pack) without
/// hardcoding 5 languages. Throws [StateError] when unregistered instead of
/// silently falling back to English.
final dictationLanguagePackProvider = Provider<StudyLanguagePack>((ref) {
  final code = ref.watch(dictationActiveLanguageProvider);
  final registry = ref.watch(languagePackRegistryProvider);
  final pack = registry.byCode(code);
  if (pack == null) {
    throw StateError('Unsupported study language code for dictation: "$code"');
  }
  return pack;
});

/// UI-safe summary of the active language pack for presentation widgets so
/// `lib/src/ui/` never imports `engine_language` (ADR-0007 Rule #1).
final dictationActiveLanguageSummaryProvider =
    Provider<LanguagePackSummary>((ref) {
  final code = ref.watch(dictationActiveLanguageProvider);
  final registry = ref.watch(languagePackRegistryProvider);
  final summary = registry.summaryByCode(code);
  if (summary == null) {
    throw StateError('Unsupported study language code for dictation: "$code"');
  }
  return summary;
});

/// UI-safe dictation grading facade bound to [dictationLanguagePackProvider].
final dictationActiveGraderProvider = Provider<DictationSessionGrader>(
  (ref) => DictationSessionGrader(ref.watch(dictationLanguagePackProvider)),
);

/// UI-safe audio playback/TTS facade shielding `lib/src/ui/` from direct
/// `engine_library` and `engine_language` imports (ADR-0007 Rule #1).
final class DictationAudioActions {
  const DictationAudioActions({
    required Future<Uint8List?> Function(String sha256Hash) readAudioBytes,
    required Future<Result<void, EchoError>> Function(
      String text, {
      required PronunciationAccent accent,
    }) speak,
    required Future<void> Function() stop,
  })  : _readAudioBytes = readAudioBytes,
        _speak = speak,
        _stop = stop;

  final Future<Uint8List?> Function(String sha256Hash) _readAudioBytes;
  final Future<Result<void, EchoError>> Function(
    String text, {
    required PronunciationAccent accent,
  }) _speak;
  final Future<void> Function() _stop;

  Future<Uint8List?> readAudioBytes(String sha256Hash) =>
      _readAudioBytes(sha256Hash);

  Future<Result<void, EchoError>> speak(
    String text, {
    required PronunciationAccent accent,
  }) =>
      _speak(text, accent: accent);

  Future<void> stop() => _stop();
}

/// Provides UI-safe [DictationAudioActions] wired to the injected ports.
final dictationAudioActionsProvider = Provider<DictationAudioActions>((ref) {
  final casStore = ref.watch(dictationCasAssetStoreProvider);
  final speaker = ref.watch(dictationPronunciationProvider);
  return DictationAudioActions(
    readAudioBytes: (sha256) async =>
        (await casStore.readBytes(sha256)).valueOrNull,
    speak: speaker.speak,
    stop: speaker.stop,
  );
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

/// Optional UI callback hook injected at app root (`apps/echo_app`) using a
/// dedicated `CasAudioBytesPlayer` instance so short SFX never interrupt
/// sentence audio playback.
final dictationSfxPlayAssetProvider =
    Provider<DictationSfxPlayCallback?>((ref) => null);

/// Pure-Dart 3-source scheduler for Dictation batches & mistake persistence
/// backed solely by study-library ports.
final dictationSchedulerProvider = Provider<DictationScheduler>((ref) {
  return DictationScheduler.forStudyLibrary(
    libraryId: ref.watch(dictationLibraryIdProvider),
    learningRecords: ref.watch(dictationLearningRecordPortProvider),
    mediaLibrary: ref.watch(dictationMediaLibraryPortProvider),
    containerAndGroup: ref.watch(dictationContainerAndGroupPortProvider),
    libraryLifecycle: ref.watch(dictationStudyLibraryLifecyclePortProvider),
    dictionaryPort: ref.watch(dictationDictionaryPortProvider),
    glossLanguage: ref.watch(dictationGlossLanguageProvider),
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
