import 'package:core_foundation/core_foundation.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';

/// Controls what happens when the intensive player is dismissed.
enum SettingsExitBehavior {
  pauseAndClose,
  miniFloatingPlayer,
}

/// Shared JSON contract under `app_settings` / `library_settings` key `'dictation.config.<lang>'`.
final class DictationDeckSettings {
  const DictationDeckSettings({
    this.batchSize = 10,
    this.enableClipsAndFavorites = true,
    this.enableIntensiveCues = true,
    this.enableMistakePool = true,
    this.excludedMediaIds = const <String>[],
    this.defaultInputMode = 'wordByWord',
  });

  final int batchSize;
  final bool enableClipsAndFavorites;
  final bool enableIntensiveCues;
  final bool enableMistakePool;
  final List<String> excludedMediaIds;

  /// `'wordByWord'` (default) or `'fullSentence'`.
  final String defaultInputMode;

  DictationDeckSettings copyWith({
    int? batchSize,
    bool? enableClipsAndFavorites,
    bool? enableIntensiveCues,
    bool? enableMistakePool,
    List<String>? excludedMediaIds,
    String? defaultInputMode,
  }) {
    return DictationDeckSettings(
      batchSize: batchSize ?? this.batchSize,
      enableClipsAndFavorites:
          enableClipsAndFavorites ?? this.enableClipsAndFavorites,
      enableIntensiveCues: enableIntensiveCues ?? this.enableIntensiveCues,
      enableMistakePool: enableMistakePool ?? this.enableMistakePool,
      excludedMediaIds: excludedMediaIds ?? this.excludedMediaIds,
      defaultInputMode: defaultInputMode ?? this.defaultInputMode,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'batchSize': batchSize,
        'enableClipsAndFavorites': enableClipsAndFavorites,
        'enableIntensiveCues': enableIntensiveCues,
        'enableMistakePool': enableMistakePool,
        'excludedMediaIds': excludedMediaIds,
        'defaultInputMode': defaultInputMode,
      };

  factory DictationDeckSettings.fromJson(Map<String, dynamic> json) {
    final rawExcluded = json['excludedMediaIds'] as List<dynamic>? ?? const [];
    final modeRaw = json['defaultInputMode'] as String?;
    return DictationDeckSettings(
      batchSize: (json['batchSize'] as num?)?.toInt() ?? 10,
      enableClipsAndFavorites: json['enableClipsAndFavorites'] as bool? ?? true,
      enableIntensiveCues: json['enableIntensiveCues'] as bool? ?? true,
      enableMistakePool: json['enableMistakePool'] as bool? ?? true,
      excludedMediaIds:
          rawExcluded.map((e) => e.toString()).toList(growable: false),
      defaultInputMode:
          modeRaw == 'fullSentence' ? 'fullSentence' : 'wordByWord',
    );
  }
}

/// Active media option listed in Dictation Deck Configuration checkboxes.
final class DictationMediaOption {
  const DictationMediaOption({
    required this.id,
    required this.title,
  });

  final String id;
  final String title;
}

/// Persisted study playback preferences for tap-to-pause & background audio.
final class StudyPlaybackSettings {
  const StudyPlaybackSettings({
    this.autoPauseOnWordTap = true,
    this.backgroundPlayback = true,
  });

  final bool autoPauseOnWordTap;
  final bool backgroundPlayback;

  StudyPlaybackSettings copyWith({
    bool? autoPauseOnWordTap,
    bool? backgroundPlayback,
  }) {
    return StudyPlaybackSettings(
      autoPauseOnWordTap: autoPauseOnWordTap ?? this.autoPauseOnWordTap,
      backgroundPlayback: backgroundPlayback ?? this.backgroundPlayback,
    );
  }
}

/// Persisted independent input & output audio device IDs for Anti-HFP shadowing.
final class AudioDevicePrefs {
  const AudioDevicePrefs({
    this.preferredInputDeviceId,
    this.preferredOutputDeviceId,
  });

  final String? preferredInputDeviceId;
  final String? preferredOutputDeviceId;

  AudioDevicePrefs copyWith({
    String? preferredInputDeviceId,
    bool clearInput = false,
    String? preferredOutputDeviceId,
    bool clearOutput = false,
  }) {
    return AudioDevicePrefs(
      preferredInputDeviceId: clearInput
          ? null
          : (preferredInputDeviceId ?? this.preferredInputDeviceId),
      preferredOutputDeviceId: clearOutput
          ? null
          : (preferredOutputDeviceId ?? this.preferredOutputDeviceId),
    );
  }
}

/// Metadata source used to fetch poster covers for TV series containers.
enum CoverScraperSource {
  auto,
  tvmaze,
  itunes,
  tmdb,
}

/// Persisted configuration for optional TV series cover scraping.
final class CoverScraperSettings {
  const CoverScraperSettings({
    this.enabled = true,
    this.autoScrapeOnImport = true,
    this.provider = CoverScraperSource.auto,
    this.tmdbApiKey = '',
  });

  final bool enabled;
  final bool autoScrapeOnImport;
  final CoverScraperSource provider;
  final String tmdbApiKey;

  CoverScraperSettings copyWith({
    bool? enabled,
    bool? autoScrapeOnImport,
    CoverScraperSource? provider,
    String? tmdbApiKey,
  }) {
    return CoverScraperSettings(
      enabled: enabled ?? this.enabled,
      autoScrapeOnImport: autoScrapeOnImport ?? this.autoScrapeOnImport,
      provider: provider ?? this.provider,
      tmdbApiKey: tmdbApiKey ?? this.tmdbApiKey,
    );
  }
}

/// Current storage usage breakdown across `TempCache/` and `PersistentAssets/`.
final class StorageStats {
  const StorageStats({
    required this.tempCacheBytes,
    required this.persistentAssetBytes,
    required this.orphanBlobCount,
  });

  final int tempCacheBytes;
  final int persistentAssetBytes;
  final int orphanBlobCount;
}

/// Summary returned after cache and orphan cleanup.
final class StorageCleanupReport {
  const StorageCleanupReport({
    required this.deletedTempBytes,
    required this.deletedOrphanCount,
    required this.preservedPersistentBytes,
  });

  final int deletedTempBytes;
  final int deletedOrphanCount;
  final int preservedPersistentBytes;
}

/// Pure-Dart language proficiency profile snapshot decoupled from Drift rows.
final class SettingsLanguageProfile {
  const SettingsLanguageProfile({
    required this.languageCode,
    required this.levelLabel,
    this.packInstalled = false,
    this.packVersion,
    this.updatedAt = 0,
  });

  final String languageCode;
  final String levelLabel;
  final bool packInstalled;
  final String? packVersion;
  final int updatedAt;
}

/// Outcome returned after a study-language switch commits cleanly.
final class StudyLanguageSwitchOutcome {
  const StudyLanguageSwitchOutcome({
    required this.languageCode,
    required this.levelLabel,
    required this.cefrLevel,
    required this.vocabPrefs,
  });

  final String languageCode;
  final String levelLabel;
  final CefrLevel cefrLevel;
  final VocabRecognitionPrefs vocabPrefs;
}

/// Composition-root hook executing the verified `A -> B` study library switch.
typedef StudyLanguageSwitchCallback =
    Future<Result<StudyLanguageSwitchOutcome, EchoError>> Function(
  String languageCode,
);

/// Pure-Dart settings persistence port isolating `feature_settings` views and
/// widget tests from Drift and concrete database implementations.
abstract interface class SettingsPort {
  Future<String> loadOrCreateInstallId();

  Future<Result<SettingsLanguageProfile, EchoError>> loadLanguageProfile(
    String languageCode,
  );

  Future<Result<SettingsLanguageProfile, EchoError>> updateCefrLevel(
    String languageCode,
    CefrLevel level,
  );

  Future<Result<VocabRecognitionPrefs, EchoError>> loadVocabPrefs(
    String languageCode,
  );

  Future<Result<void, EchoError>> saveVocabPrefs(
    String languageCode,
    VocabRecognitionPrefs prefs,
  );

  Future<StudyPlaybackSettings> loadStudyPlaybackSettings();
  Future<void> saveStudyPlaybackSettings(StudyPlaybackSettings settings);

  Future<SettingsExitBehavior> loadExitBehavior();
  Future<void> saveExitBehavior(SettingsExitBehavior behavior);

  Future<bool> loadShadowAutoCompare();
  Future<void> saveShadowAutoCompare(bool enabled);

  Future<int> loadClipMaxDurationSec();
  Future<void> saveClipMaxDurationSec(int seconds);

  Future<ShadowingConfig> loadShadowingConfig();
  Future<void> saveShadowingConfig(ShadowingConfig config);

  Future<AudioDevicePrefs> loadAudioDevicePrefs();
  Future<void> saveAudioDevicePrefs(AudioDevicePrefs prefs);

  Future<void> saveThemeModeName(String modeName);

  Future<String?> loadStyleId();
  Future<void> saveStyleId(String styleId);

  Future<String> loadNativeLanguageCode();
  Future<void> saveNativeLanguageCode(String code);

  Future<bool> loadSubtitleAutoAlign();
  Future<void> saveSubtitleAutoAlign(bool enabled);

  Future<DictationSfxSettings> loadDictationSfx();
  Future<void> saveDictationSfx(DictationSfxSettings settings);

  Future<bool> loadOnboardingCompleted();
  Future<void> markOnboardingCompleted();

  Future<String> loadSubtitleGatewayBaseUrl();

  Future<CoverScraperSettings> loadCoverScraperSettings();
  Future<void> saveCoverScraperSettings(CoverScraperSettings settings);

  Future<bool> hasTmdbCredential();

  Future<Result<DictationDeckSettings, EchoError>> loadDictationConfig(
    String languageCode,
  );

  Future<Result<void, EchoError>> saveDictationConfig(
    String languageCode,
    DictationDeckSettings config,
  );

  Future<List<DictationMediaOption>> loadMediaOptions(String languageCode);
}

/// Pure-Dart storage maintenance port backing cache inspection and cleanup.
abstract interface class SettingsStorageMaintenancePort {
  Future<Result<StorageStats, EchoError>> inspectStorage();
  Future<Result<StorageCleanupReport, EchoError>> cleanCacheAndOrphans();
}

/// Optional pure-Dart provider catalog port isolating `SubtitleProvidersSettingsView`
/// from Drift in pure-port widget tests.
abstract interface class SettingsProviderCatalogPort {
  Future<void> ensureSeededAndMigrated();
  Future<Result<List<ServiceProviderInstance>, EchoError>> listByDomain(
    String domain,
  );
  Future<Result<void, EchoError>> setEnabled(String instanceId, bool enabled);
  Future<Result<ServiceProviderInstance, EchoError>> saveInstance(
    ServiceProviderInstance instance, {
    String? secretPlaintext,
  });
  Future<Result<void, EchoError>> deleteInstance(String instanceId);
  Future<String?> loadQuotaLabel(ServiceProviderInstance instance);
}
