import 'package:core_foundation/core_foundation.dart';

/// Supported options for the maximum single-clip selection duration in seconds.
const List<int> kSettingsClipMaxDurationOptions = <int>[10, 20, 30];

/// UI-facing mirror of the intensive player dismissal mode (keeps `lib/src/ui/`
/// completely decoupled from `engine_library` per ADR-0007 Rule #1).
enum SettingsExitMode {
  pauseAndClose,
  miniFloatingPlayer,
}

/// UI-facing snapshot of persisted dictation deck rules.
final class SettingsDictationDeckVm {
  const SettingsDictationDeckVm({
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
  final String defaultInputMode;

  SettingsDictationDeckVm copyWith({
    int? batchSize,
    bool? enableClipsAndFavorites,
    bool? enableIntensiveCues,
    bool? enableMistakePool,
    List<String>? excludedMediaIds,
    String? defaultInputMode,
  }) {
    return SettingsDictationDeckVm(
      batchSize: batchSize ?? this.batchSize,
      enableClipsAndFavorites:
          enableClipsAndFavorites ?? this.enableClipsAndFavorites,
      enableIntensiveCues: enableIntensiveCues ?? this.enableIntensiveCues,
      enableMistakePool: enableMistakePool ?? this.enableMistakePool,
      excludedMediaIds: excludedMediaIds ?? this.excludedMediaIds,
      defaultInputMode: defaultInputMode ?? this.defaultInputMode,
    );
  }
}

/// UI-facing active media option listed inside dictation deck checkboxes.
final class SettingsDictationMediaVm {
  const SettingsDictationMediaVm({
    required this.id,
    required this.title,
  });

  final String id;
  final String title;
}

/// UI-facing study playback preferences for tap-to-pause & background audio.
final class SettingsStudyPlaybackVm {
  const SettingsStudyPlaybackVm({
    this.autoPauseOnWordTap = true,
    this.backgroundPlayback = true,
  });

  final bool autoPauseOnWordTap;
  final bool backgroundPlayback;

  SettingsStudyPlaybackVm copyWith({
    bool? autoPauseOnWordTap,
    bool? backgroundPlayback,
  }) {
    return SettingsStudyPlaybackVm(
      autoPauseOnWordTap: autoPauseOnWordTap ?? this.autoPauseOnWordTap,
      backgroundPlayback: backgroundPlayback ?? this.backgroundPlayback,
    );
  }
}

/// UI-facing independent input/output audio device ID preferences.
final class SettingsAudioDevicePrefsVm {
  const SettingsAudioDevicePrefsVm({
    this.preferredInputDeviceId,
    this.preferredOutputDeviceId,
  });

  final String? preferredInputDeviceId;
  final String? preferredOutputDeviceId;

  SettingsAudioDevicePrefsVm copyWith({
    String? preferredInputDeviceId,
    bool clearInput = false,
    String? preferredOutputDeviceId,
    bool clearOutput = false,
  }) {
    return SettingsAudioDevicePrefsVm(
      preferredInputDeviceId: clearInput
          ? null
          : (preferredInputDeviceId ?? this.preferredInputDeviceId),
      preferredOutputDeviceId: clearOutput
          ? null
          : (preferredOutputDeviceId ?? this.preferredOutputDeviceId),
    );
  }
}

/// UI-facing configuration for optional TV series cover scraping.
final class SettingsCoverScraperVm {
  const SettingsCoverScraperVm({
    this.enabled = true,
    this.autoScrapeOnImport = true,
  });

  final bool enabled;
  final bool autoScrapeOnImport;

  SettingsCoverScraperVm copyWith({
    bool? enabled,
    bool? autoScrapeOnImport,
  }) {
    return SettingsCoverScraperVm(
      enabled: enabled ?? this.enabled,
      autoScrapeOnImport: autoScrapeOnImport ?? this.autoScrapeOnImport,
    );
  }
}

/// UI-facing storage usage breakdown across `TempCache/` and `PersistentAssets/`.
final class SettingsStorageStatsVm {
  const SettingsStorageStatsVm({
    required this.tempCacheBytes,
    required this.persistentAssetBytes,
    required this.orphanBlobCount,
  });

  final int tempCacheBytes;
  final int persistentAssetBytes;
  final int orphanBlobCount;
}

/// UI-facing summary returned after cache and orphan cleanup completes.
final class SettingsStorageCleanupVm {
  const SettingsStorageCleanupVm({
    required this.deletedTempBytes,
    required this.deletedOrphanCount,
    required this.preservedPersistentBytes,
  });

  final int deletedTempBytes;
  final int deletedOrphanCount;
  final int preservedPersistentBytes;
}

/// UI-facing snapshot of a language proficiency profile.
final class SettingsLanguageProfileVm {
  const SettingsLanguageProfileVm({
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

/// UI-facing hydrated settings snapshot loaded once when Settings opens.
final class SettingsHydrationVm {
  const SettingsHydrationVm({
    required this.profile,
    required this.vocabPrefs,
    required this.styleId,
    required this.nativeLanguageCode,
    required this.subtitleAutoAlign,
    required this.dictationSfx,
    required this.exitMode,
    required this.shadowAutoCompare,
    required this.clipMaxDurationSec,
    required this.shadowingConfig,
    required this.studyPlayback,
    required this.coverScraper,
  });

  final SettingsLanguageProfileVm? profile;
  final VocabRecognitionPrefs? vocabPrefs;
  final String? styleId;
  final String nativeLanguageCode;
  final bool subtitleAutoAlign;
  final DictationSfxSettings dictationSfx;
  final SettingsExitMode exitMode;
  final bool shadowAutoCompare;
  final int clipMaxDurationSec;
  final ShadowingConfig shadowingConfig;
  final SettingsStudyPlaybackVm studyPlayback;
  final SettingsCoverScraperVm coverScraper;
}

/// UI-facing state for microphone and speaker self-tests in Settings.
final class SettingsAudioTestState {
  const SettingsAudioTestState({
    this.isTestingMic = false,
    this.isTestingSpeaker = false,
    this.micTestLevel = 0.0,
    this.micTestStatus,
    this.micTestIsError = false,
    this.speakerTestStatus,
    this.speakerTestIsError = false,
    this.audioRoutingError,
  });

  final bool isTestingMic;
  final bool isTestingSpeaker;
  final double micTestLevel;
  final String? micTestStatus;
  final bool micTestIsError;
  final String? speakerTestStatus;
  final bool speakerTestIsError;
  final String? audioRoutingError;

  SettingsAudioTestState copyWith({
    bool? isTestingMic,
    bool? isTestingSpeaker,
    double? micTestLevel,
    String? micTestStatus,
    bool clearMicStatus = false,
    bool? micTestIsError,
    String? speakerTestStatus,
    bool clearSpeakerStatus = false,
    bool? speakerTestIsError,
    String? audioRoutingError,
    bool clearAudioRoutingError = false,
  }) {
    return SettingsAudioTestState(
      isTestingMic: isTestingMic ?? this.isTestingMic,
      isTestingSpeaker: isTestingSpeaker ?? this.isTestingSpeaker,
      micTestLevel: micTestLevel ?? this.micTestLevel,
      micTestStatus:
          clearMicStatus ? null : (micTestStatus ?? this.micTestStatus),
      micTestIsError: micTestIsError ?? this.micTestIsError,
      speakerTestStatus: clearSpeakerStatus
          ? null
          : (speakerTestStatus ?? this.speakerTestStatus),
      speakerTestIsError: speakerTestIsError ?? this.speakerTestIsError,
      audioRoutingError: clearAudioRoutingError
          ? null
          : (audioRoutingError ?? this.audioRoutingError),
    );
  }
}
