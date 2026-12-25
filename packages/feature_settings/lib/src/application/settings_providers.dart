import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:riverpod/riverpod.dart';

import 'settings_view_models.dart';

/// Pure-Dart callback typedefs matching Flutter's `ValueChanged` / `VoidCallback`
/// runtime signatures without importing `package:flutter/`.
typedef SettingsValueChanged<T> = void Function(T value);
typedef SettingsVoidCallback = void Function();

/// Optional strict device-routing applier forwarding both ID and friendly name
/// to main playback and CAS playback while returning explicit errors.
typedef AudioDeviceSelectionApplier = Future<Result<void, EchoError>> Function({
  String? inputId,
  String? inputName,
  String? outputId,
  String? outputName,
});

/// Optional health-probe callback injected at app bootstrap so `feature_settings`
/// stays decoupled from `adapter_providers`.
typedef ProviderHealthChecker = Future<Result<bool, EchoError>> Function(
  ServiceProviderInstance instance,
);

/// Optional atomic reorder callback for provider priority persistence.
typedef SettingsProviderReorderCallback =
    Future<Result<void, EchoError>> Function(
  String domain,
  List<String> orderedInstanceIds,
);

/// Optional diagnostics log archive exporter injected by `apps/echo_app` so
/// `feature_settings` never touches `dart:io` or `Directory`.
typedef SettingsLogExporter = Future<Result<String, EchoError>> Function();

/// Pure-Dart settings persistence port placeholder (ADR-0007 Rule #11).
final settingsPortProvider = Provider<SettingsPort>(
  (ref) => requirePortOverride(
    'settingsPortProvider',
    moduleName: 'feature_settings',
  ),
);

/// Pure-Dart storage maintenance port placeholder (ADR-0007 Rule #11).
final settingsStorageMaintenancePortProvider =
    Provider<SettingsStorageMaintenancePort>(
  (ref) => requirePortOverride(
    'settingsStorageMaintenancePortProvider',
    moduleName: 'feature_settings',
  ),
);

/// Pure-Dart provider catalog port placeholder (ADR-0007 Rule #11).
final settingsProviderCatalogPortProvider =
    Provider<SettingsProviderCatalogPort>(
  (ref) => requirePortOverride(
    'settingsProviderCatalogPortProvider',
    moduleName: 'feature_settings',
  ),
);

/// Cross-feature domain event bus placeholder (ADR-0007 Rule #11).
final settingsEventBusProvider = Provider<DomainEventBus>(
  (ref) => requirePortOverride(
    'settingsEventBusProvider',
    moduleName: 'feature_settings',
  ),
);

/// Feature flag configuration (pure immutable config data, not a port).
final settingsFeatureFlagsProvider = Provider<FeatureFlags>(
  (ref) => const FeatureFlags.stage1Defaults(),
);

/// Rolling credential-redacting logger placeholder (ADR-0007 Rule #11).
final settingsLoggerProvider = Provider<EchoLogger>(
  (ref) => requirePortOverride(
    'settingsLoggerProvider',
    moduleName: 'feature_settings',
  ),
);

/// Optional host-supplied sanitized log exporter (replaces `dart:io` usage in UI).
final settingsExportLogsProvider = Provider<SettingsLogExporter?>(
  (ref) => null,
);

/// Fail-fast cross-platform audio routing bridge placeholder (iOS AVAudioSession
/// / Windows WASAPI, ADR-0007 Rule #11).
final settingsAudioSessionBridgeProvider = Provider<AudioSessionPlatformBridge>(
  (ref) => requirePortOverride(
    'settingsAudioSessionBridgeProvider',
    moduleName: 'feature_settings',
  ),
);

/// Shared 5-channel [AudioFocusCoordinator] placeholder (ADR-0007 Rule #11).
final settingsAudioFocusCoordinatorProvider = Provider<AudioFocusCoordinator>(
  (ref) => requirePortOverride(
    'settingsAudioFocusCoordinatorProvider',
    moduleName: 'feature_settings',
  ),
);

/// Microphone recorder placeholder for Settings desktop mic self-test
/// (ADR-0007 Rule #11).
final settingsShadowAudioRecorderProvider = Provider<ShadowAudioRecorder>(
  (ref) => requirePortOverride(
    'settingsShadowAudioRecorderProvider',
    moduleName: 'feature_settings',
  ),
);

/// Optional synchronization callback when audio input/output selection changes.
final settingsOnAudioDevicesChangedProvider =
    Provider<void Function(String? inputId, String? outputId)?>((ref) => null);

final settingsApplyAudioDeviceSelectionProvider =
    Provider<AudioDeviceSelectionApplier?>((ref) => null);

/// Optional WAV playback seam used by Settings desktop mic/speaker self-test.
final settingsPlayTestAudioProvider =
    Provider<Future<void> Function(Uint8List wavBytes)?>((ref) => null);

/// Optional stop hook paired with [settingsPlayTestAudioProvider].
final settingsStopTestAudioProvider =
    Provider<Future<void> Function()?>((ref) => null);

/// App-root synchronization seams for persisted audio/study preferences.
final settingsOnStudyPlaybackChangedProvider =
    Provider<SettingsValueChanged<StudyPlaybackSettings>?>((ref) => null);
final settingsOnExitBehaviorChangedProvider =
    Provider<SettingsValueChanged<SettingsExitBehavior>?>((ref) => null);
final settingsOnShadowAutoCompareChangedProvider =
    Provider<SettingsValueChanged<bool>?>((ref) => null);
final settingsOnClipMaxDurationSecChangedProvider =
    Provider<SettingsValueChanged<int>?>((ref) => null);
final settingsOnShadowingConfigChangedProvider =
    Provider<SettingsValueChanged<ShadowingConfig>?>((ref) => null);
final settingsOnCoverScraperChangedProvider =
    Provider<SettingsValueChanged<CoverScraperSettings>?>((ref) => null);

/// Default matches `EchoStyleRegistry.defaultStyleId` without importing `core_style`.
final settingsStyleIdProvider = StateProvider<String>((ref) => 'cobalt');

final settingsNativeLanguageProvider = StateProvider<String>(
  (ref) => 'zh-Hans',
);
final settingsDictationSfxProvider = StateProvider<DictationSfxSettings>(
  (ref) => const DictationSfxSettings(),
);
final settingsOnDictationSfxChangedProvider =
    Provider<SettingsValueChanged<DictationSfxSettings>?>((ref) => null);
final settingsPlaySfxAssetProvider =
    Provider<Future<void> Function(String assetPath, int volume)?>((ref) => null);
final settingsActiveLanguageProvider = StateProvider<String>((ref) => 'en');
final settingsCefrLevelProvider = StateProvider<CefrLevel>((ref) => CefrLevel.a1);
final settingsSubtitleAutoAlignProvider = StateProvider<bool>((ref) => true);
final settingsVocabPrefsProvider = StateProvider<VocabRecognitionPrefs>(
  (ref) => const VocabRecognitionPrefs.defaults(),
);

/// UI-safe summaries for all registered base language packs backed solely by
/// [languagePackRegistryProvider].
final settingsLanguagePackSummariesProvider =
    Provider<List<LanguagePackSummary>>(
  (ref) => ref.watch(languagePackRegistryProvider).summaries,
);

/// UI-safe summary for the currently active study language.
final settingsActiveLanguagePackSummaryProvider = Provider<LanguagePackSummary>(
  (ref) => ref
      .watch(languagePackRegistryProvider)
      .requireSummaryByCode(ref.watch(settingsActiveLanguageProvider)),
);

/// Read-only per-language level mirror labels displayed on inactive language
/// rows without opening or creating unused study libraries (D1, D2, D4).
final settingsLanguageLevelMirrorsProvider =
    FutureProvider<Map<String, String>>((ref) async => const <String, String>{});

/// Verified study-language switch hook injected by the app composition root
/// (or by pure-port widget tests). When null, Settings falls back to reading
/// the active profile through [settingsPortProvider] after user confirmation.
final settingsOnSwitchStudyLanguageProvider =
    Provider<StudyLanguageSwitchCallback?>((ref) => null);

/// Availability of the active learning language's semantic resource pack for
/// the "盲听显示极简释义" control (ADR-0009 §5, #170).
///
/// Defaults to fail-closed (`packMissing`) when unconfigured.
final settingsBlindGlossPackAvailabilityProvider =
    Provider<LanguageResourcePackAvailability>(
  (ref) => const LanguageResourcePackAvailability.unavailable(
    studyLanguage: StudyLibraryId.en,
    reason: ResourceUnavailableReason.packMissing,
  ),
);

/// User preference mirror for "盲听显示极简释义" in Settings.
final settingsBlindGlossEnabledProvider = StateProvider<bool>((ref) => true);

/// Optional callback keeping player subtitle appearance prefs in sync.
final settingsOnBlindGlossEnabledChangedProvider =
    Provider<SettingsValueChanged<bool>?>((ref) => null);

/// Concise user-facing reason shown when "盲听显示极简释义" is disabled.
String settingsBlindGlossUnavailableReasonText(
  ResourceUnavailableReason reason,
) =>
    switch (reason) {
      ResourceUnavailableReason.unsupportedLanguage =>
        '当前学习语言暂不支持盲听极简释义（无语义资源包），手动查词不受影响',
      ResourceUnavailableReason.packMissing =>
        '未安装离线语义资源包，盲听极简释义暂不可用，手动查词不受影响',
      ResourceUnavailableReason.packUninstalled =>
        '离线语义资源包已卸载，重新安装后可开启，手动查词不受影响',
      ResourceUnavailableReason.integrityCheckFailed =>
        '离线语义资源包校验失败，已停用，请重新下载或卸载，手动查词不受影响',
      ResourceUnavailableReason.tierUnavailable =>
        '离线语义层级暂不可用，盲听极简释义已停用，手动查词不受影响',
    };

/// Revision counter bumped whenever service provider instances change so
/// other modules (e.g., player subtitle search) can refresh reactively.
final settingsServiceProvidersRevisionProvider = StateProvider<int>((ref) => 0);

/// Optional health-probe callback injected at app bootstrap.
final settingsProviderHealthCheckerProvider =
    Provider<ProviderHealthChecker?>((ref) => null);

/// Optional atomic reorder override for `service_provider_instances` priorities.
final settingsProviderReorderCallbackProvider =
    Provider<SettingsProviderReorderCallback?>((ref) => null);

/// Optional app-root synchronization callbacks wired in `apps/echo_app`.
final settingsOnStyleIdChangedProvider =
    Provider<SettingsValueChanged<String>?>((ref) => null);
final settingsOnCefrChangedProvider =
    Provider<SettingsValueChanged<CefrLevel>?>((ref) => null);
final settingsOnVocabPrefsChangedProvider =
    Provider<SettingsValueChanged<VocabRecognitionPrefs>?>((ref) => null);
final settingsOnReplayOnboardingProvider =
    Provider<SettingsVoidCallback?>((ref) => null);

final settingsRefreshTickProvider = StateProvider<int>((ref) => 0);

final settingsInstallIdProvider = FutureProvider<String>((ref) async {
  final res = await ref.watch(settingsPortProvider).loadOrCreateInstallId();
  return res.fold(
    onOk: (id) => id,
    onErr: (err) => throw err,
  );
});

final settingsStorageStatsProvider = FutureProvider<StorageStats>((ref) async {
  ref.watch(settingsRefreshTickProvider);
  final res =
      await ref.watch(settingsStorageMaintenancePortProvider).inspectStorage();
  return res.fold(
    onOk: (v) => v,
    onErr: (_) => const StorageStats(
      tempCacheBytes: 0,
      persistentAssetBytes: 0,
      orphanBlobCount: 0,
    ),
  );
});

final settingsStorageStatsVmProvider =
    FutureProvider<SettingsStorageStatsVm>((ref) async {
  final stats = await ref.watch(settingsStorageStatsProvider.future);
  return SettingsStorageStatsVm(
    tempCacheBytes: stats.tempCacheBytes,
    persistentAssetBytes: stats.persistentAssetBytes,
    orphanBlobCount: stats.orphanBlobCount,
  );
});

final settingsDictationConfigProvider =
    FutureProvider<DictationDeckSettings>((ref) async {
  ref.watch(settingsRefreshTickProvider);
  final lang = ref.watch(settingsActiveLanguageProvider);
  final res = await ref.watch(settingsPortProvider).loadDictationConfig(lang);
  return res.fold(onOk: (v) => v, onErr: (_) => const DictationDeckSettings());
});

final settingsDictationDeckVmProvider =
    FutureProvider<SettingsDictationDeckVm>((ref) async {
  final config = await ref.watch(settingsDictationConfigProvider.future);
  return SettingsDictationDeckVm(
    batchSize: config.batchSize,
    enableClipsAndFavorites: config.enableClipsAndFavorites,
    enableIntensiveCues: config.enableIntensiveCues,
    enableMistakePool: config.enableMistakePool,
    excludedMediaIds: config.excludedMediaIds,
    defaultInputMode: config.defaultInputMode,
  );
});

final settingsMediaOptionsProvider =
    FutureProvider<List<DictationMediaOption>>((ref) async {
  ref.watch(settingsRefreshTickProvider);
  final lang = ref.watch(settingsActiveLanguageProvider);
  final res = await ref.watch(settingsPortProvider).loadMediaOptions(lang);
  return res.fold(
    onOk: (v) => v,
    onErr: (_) => const <DictationMediaOption>[],
  );
});

final settingsMediaOptionVmsProvider =
    FutureProvider<List<SettingsDictationMediaVm>>((ref) async {
  final options = await ref.watch(settingsMediaOptionsProvider.future);
  return options
      .map((o) => SettingsDictationMediaVm(id: o.id, title: o.title))
      .toList(growable: false);
});

final settingsStudyPlaybackProvider =
    FutureProvider<StudyPlaybackSettings>((ref) async {
  ref.watch(settingsRefreshTickProvider);
  final res = await ref.watch(settingsPortProvider).loadStudyPlaybackSettings();
  return res.fold(
    onOk: (v) => v,
    onErr: (_) => const StudyPlaybackSettings(),
  );
});

final settingsStudyPlaybackVmProvider =
    FutureProvider<SettingsStudyPlaybackVm>((ref) async {
  final s = await ref.watch(settingsStudyPlaybackProvider.future);
  return SettingsStudyPlaybackVm(
    autoPauseOnWordTap: s.autoPauseOnWordTap,
    backgroundPlayback: s.backgroundPlayback,
  );
});

/// Persisted action used when dismissing the intensive player.
final settingsExitBehaviorProvider = StateProvider<SettingsExitBehavior>(
  (ref) => SettingsExitBehavior.pauseAndClose,
);

/// UI-safe view projection of [settingsExitBehaviorProvider].
final settingsExitModeProvider = Provider<SettingsExitMode>((ref) {
  return switch (ref.watch(settingsExitBehaviorProvider)) {
    SettingsExitBehavior.pauseAndClose => SettingsExitMode.pauseAndClose,
    SettingsExitBehavior.miniFloatingPlayer =>
      SettingsExitMode.miniFloatingPlayer,
  };
});

/// Whether a completed shadowing take immediately plays original then self audio.
final settingsShadowAutoCompareProvider = StateProvider<bool>((ref) => true);

/// Maximum duration, in seconds, that the clipper may select at once.
final settingsClipMaxDurationSecProvider = StateProvider<int>((ref) => 20);

/// Shared Echo Shadowing Studio configuration persisted by [SettingsPort].
final settingsShadowingConfigProvider =
    StateProvider<ShadowingConfig>((ref) => const ShadowingConfig());

/// Persisted TV series cover scraper configuration.
final settingsCoverScraperProvider =
    StateProvider<CoverScraperSettings>((ref) => const CoverScraperSettings());

/// UI-safe view projection of [settingsCoverScraperProvider].
final settingsCoverScraperVmProvider = Provider<SettingsCoverScraperVm>((ref) {
  final cfg = ref.watch(settingsCoverScraperProvider);
  return SettingsCoverScraperVm(
    enabled: cfg.enabled,
    autoScrapeOnImport: cfg.autoScrapeOnImport,
  );
});

/// Capability seam controlling whether manual desktop audio input/output
/// device routing is exposed. Overridden at the composition root
/// (`apps/echo_app`) without inferring capability from `DeviceClass` (ADR-0005).
final settingsIsDesktopPlatformProvider = Provider<bool>((_) => false);

final settingsAudioDevicesProvider =
    FutureProvider<List<AudioDeviceInfo>>((ref) async {
  ref.watch(settingsRefreshTickProvider);
  final res =
      await ref.watch(settingsAudioSessionBridgeProvider).listAudioDevices();
  return res.fold(
    onOk: (devices) => devices,
    onErr: (err) => throw err,
  );
});

final settingsAudioDevicePrefsProvider =
    FutureProvider<AudioDevicePrefs>((ref) async {
  ref.watch(settingsRefreshTickProvider);
  final res = await ref.watch(settingsPortProvider).loadAudioDevicePrefs();
  return res.fold(
    onOk: (v) => v,
    onErr: (_) => const AudioDevicePrefs(),
  );
});

final settingsAudioDevicePrefsVmProvider =
    FutureProvider<SettingsAudioDevicePrefsVm>((ref) async {
  final prefs = await ref.watch(settingsAudioDevicePrefsProvider.future);
  return SettingsAudioDevicePrefsVm(
    preferredInputDeviceId: prefs.preferredInputDeviceId,
    preferredOutputDeviceId: prefs.preferredOutputDeviceId,
  );
});
