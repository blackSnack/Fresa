import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'application/settings_port.dart';
import 'settings_repository.dart';
import 'storage_maintenance_service.dart';

/// Shared database provider expected to be overridden at app root `ProviderScope`.
final settingsDatabaseProvider = Provider<EchoDatabase>((ref) {
  throw UnimplementedError('settingsDatabaseProvider must be overridden');
});

/// Optional cross-feature domain event bus seam.
final settingsEventBusProvider = Provider<DomainEventBus?>((ref) => null);

/// Feature flag seam for Stage 1 vs commercial modules.
final settingsFeatureFlagsProvider = Provider<FeatureFlags>(
  (ref) => const FeatureFlags.stage1Defaults(),
);

/// Rolling credential-redacting logger seam.
final settingsLoggerProvider = Provider<EchoLogger>((ref) {
  final dir = Directory('${Directory.systemTemp.path}/echo_speak_logs');
  final logger = EchoLogger(logDirectory: dir);
  ref.onDispose(() {
    unawaited(logger.dispose());
  });
  return logger;
});

/// App storage root (`TempCache/`, `PersistentAssets/`). Defaults to null
/// in pure in-memory environments; override on desktop/mobile and in storage tests.
final settingsStorageRootProvider = Provider<Directory?>((ref) => null);

/// Fail-fast cross-platform audio routing bridge seam (iOS AVAudioSession /
/// Windows WASAPI). Must be overridden at the composition root or in tests.
final settingsAudioSessionBridgeProvider = Provider<AudioSessionPlatformBridge>(
  (ref) => requirePortOverride(
    'settingsAudioSessionBridge',
    moduleName: 'feature_settings',
  ),
);

/// Optional synchronization callback when audio input/output selection changes.
final settingsOnAudioDevicesChangedProvider =
    Provider<void Function(String? inputId, String? outputId)?>((ref) => null);

/// Optional strict device-routing applier forwarding both ID and friendly name
/// to main playback and CAS playback while returning explicit errors.
typedef AudioDeviceSelectionApplier = Future<Result<void, EchoError>> Function({
  String? inputId,
  String? inputName,
  String? outputId,
  String? outputName,
});

final settingsApplyAudioDeviceSelectionProvider =
    Provider<AudioDeviceSelectionApplier?>((ref) => null);

/// Optional shared 5-channel [AudioFocusCoordinator] injected by `apps/echo_app`
/// so Settings mic self-tests participate in tab/background/interruption aborts.
final settingsAudioFocusCoordinatorProvider = Provider<AudioFocusCoordinator?>(
  (ref) => null,
);

/// Optional microphone recorder seam used by Settings desktop mic self-test.
final settingsShadowAudioRecorderProvider = Provider<ShadowAudioRecorder?>(
  (ref) => null,
);

/// Optional WAV playback seam used by Settings desktop mic/speaker self-test.
final settingsPlayTestAudioProvider =
    Provider<Future<void> Function(Uint8List wavBytes)?>((ref) => null);

/// Optional stop hook paired with [settingsPlayTestAudioProvider].
final settingsStopTestAudioProvider =
    Provider<Future<void> Function()?>((ref) => null);

/// App-root synchronization seams for persisted audio/study preferences.
final settingsOnStudyPlaybackChangedProvider =
    Provider<ValueChanged<StudyPlaybackSettings>?>((ref) => null);
final settingsOnExitBehaviorChangedProvider =
    Provider<ValueChanged<SettingsExitBehavior>?>((ref) => null);
final settingsOnShadowAutoCompareChangedProvider =
    Provider<ValueChanged<bool>?>((ref) => null);
final settingsOnClipMaxDurationSecChangedProvider =
    Provider<ValueChanged<int>?>((ref) => null);
final settingsOnShadowingConfigChangedProvider =
    Provider<ValueChanged<ShadowingConfig>?>((ref) => null);

final settingsThemeModeProvider = StateProvider<ThemeMode>(
  (ref) => ThemeMode.system,
);
final settingsStyleIdProvider = StateProvider<String>(
  (ref) => EchoStyleRegistry.defaultStyleId,
);
final settingsLocaleProvider = StateProvider<Locale>(
  (ref) => const Locale('zh'),
);
final settingsNativeLanguageProvider = StateProvider<String>(
  (ref) => 'zh-Hans',
);
final settingsDictationSfxProvider = StateProvider<DictationSfxSettings>(
  (ref) => const DictationSfxSettings(),
);
final settingsOnDictationSfxChangedProvider =
    Provider<ValueChanged<DictationSfxSettings>?>((ref) => null);
final settingsPlaySfxAssetProvider =
    Provider<Future<void> Function(String assetPath, int volume)?>((ref) => null);
final settingsActiveLanguageProvider = StateProvider<String>((ref) => 'en');
final settingsCefrLevelProvider = StateProvider<CefrLevel>((ref) => CefrLevel.a1);
final settingsSubtitleAutoAlignProvider = StateProvider<bool>((ref) => true);
final settingsVocabPrefsProvider = StateProvider<VocabRecognitionPrefs>(
  (ref) => const VocabRecognitionPrefs.defaults(),
);

/// Read-only per-language level mirror labels displayed on inactive language
/// rows without opening or creating unused study libraries (D1, D2, D4).
final settingsLanguageLevelMirrorsProvider =
    FutureProvider<Map<String, String>>((ref) async => const <String, String>{});

/// Verified study-language switch hook injected by the app composition root
/// (or by pure-port widget tests). When null, SettingsView falls back to reading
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
    Provider<ValueChanged<bool>?>((ref) => null);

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
final settingsSubtitleGatewayUrlProvider = StateProvider<String>((ref) => '');

/// Revision counter bumped whenever service provider instances change so
/// other modules (e.g., player subtitle search) can refresh reactively.
final settingsServiceProvidersRevisionProvider = StateProvider<int>((ref) => 0);

/// Persistent row-isolated store for modular service providers and encrypted secrets.
final settingsServiceProviderStoreProvider = Provider<ServiceProviderStore>(
  (ref) => ServiceProviderStore(db: ref.watch(settingsDatabaseProvider)),
);

/// Optional pure-Dart catalog port overriding [settingsServiceProviderStoreProvider]
/// in Drift-free widget tests or port-backed hosts.
final settingsProviderCatalogPortProvider =
    Provider<SettingsProviderCatalogPort?>((ref) => null);

/// Optional health-probe callback injected at app bootstrap so `feature_settings`
/// stays decoupled from `engine_subtitle`.
typedef ProviderHealthChecker = Future<Result<bool, EchoError>> Function(
  ServiceProviderInstance instance,
);

final settingsProviderHealthCheckerProvider =
    Provider<ProviderHealthChecker?>((ref) => null);

/// Connectivity probe signature used by Settings to verify the configured gateway.
typedef GatewayConnectivityChecker = Future<Result<bool, EchoError>> Function(
  String baseUrl,
);

/// Probing hook for subtitle/translation gateway `/health` endpoint.
final settingsGatewayHealthCheckProvider = Provider<GatewayConnectivityChecker>(
  (ref) => _defaultProbeGatewayHealth,
);

Future<Result<bool, EchoError>> _defaultProbeGatewayHealth(
  String baseUrl,
) async {
  final normalized = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
  if (normalized.isEmpty) {
    return const Err<bool, EchoError>(
      EchoError(
        code: EchoErrorCode.invalidInput,
        message: '尚未配置字幕与智能翻译网关地址，请填写后重试',
      ),
    );
  }
  final uri = Uri.tryParse('$normalized/health');
  if (uri == null ||
      !uri.hasScheme ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    return const Err<bool, EchoError>(
      EchoError(
        code: EchoErrorCode.invalidInput,
        message: '网关地址格式无效，请输入以 http:// 或 https:// 开头的服务地址',
      ),
    );
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final request = await client.getUrl(uri);
    final response = await request.close().timeout(const Duration(seconds: 5));
    await response.drain<void>();
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return const Ok<bool, EchoError>(true);
    }
    return Err<bool, EchoError>(
      EchoError(
        code: EchoErrorCode.networkError,
        message: '网关返回 HTTP ${response.statusCode}，请确认已部署 Echo Speak Gateway',
      ),
    );
  } catch (e) {
    return Err<bool, EchoError>(
      EchoError(
        code: EchoErrorCode.networkError,
        message: '网关不可达（$normalized），请检查网络连接或确认服务已启动',
        cause: e,
      ),
    );
  } finally {
    client.close(force: true);
  }
}

/// Optional app-root synchronization callbacks wired in `apps/echo_app`.
final settingsOnThemeModeChangedProvider =
    Provider<ValueChanged<ThemeMode>?>((ref) => null);
final settingsOnStyleIdChangedProvider =
    Provider<ValueChanged<String>?>((ref) => null);
final settingsOnLocaleChangedProvider =
    Provider<ValueChanged<Locale>?>((ref) => null);
final settingsOnCefrChangedProvider =
    Provider<ValueChanged<CefrLevel>?>((ref) => null);
final settingsOnVocabPrefsChangedProvider =
    Provider<ValueChanged<VocabRecognitionPrefs>?>((ref) => null);
final settingsOnReplayOnboardingProvider =
    Provider<VoidCallback?>((ref) => null);
final settingsOnSubtitleGatewayUrlChangedProvider =
    Provider<ValueChanged<String>?>((ref) => null);

final settingsRefreshTickProvider = StateProvider<int>((ref) => 0);

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository(
    db: ref.watch(settingsDatabaseProvider),
    eventBus: ref.watch(settingsEventBusProvider),
  );
});

/// Pure-Dart settings persistence port used by Settings/Onboarding widgets and
/// Drift-free contract tests. Defaults to [settingsRepositoryProvider].
final settingsPortProvider = Provider<SettingsPort>(
  (ref) => ref.watch(settingsRepositoryProvider),
);

final storageMaintenanceProvider = Provider<StorageMaintenanceService>((ref) {
  return StorageMaintenanceService(
    db: ref.watch(settingsDatabaseProvider),
    storageRoot: ref.watch(settingsStorageRootProvider),
  );
});

/// Pure-Dart storage maintenance port used by cache cleanup UI and tests.
final settingsStorageMaintenancePortProvider =
    Provider<SettingsStorageMaintenancePort>(
  (ref) => ref.watch(storageMaintenanceProvider),
);

final settingsInstallIdProvider = FutureProvider<String>((ref) async {
  return ref.watch(settingsPortProvider).loadOrCreateInstallId();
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

final settingsDictationConfigProvider =
    FutureProvider<DictationDeckSettings>((ref) async {
  ref.watch(settingsRefreshTickProvider);
  final lang = ref.watch(settingsActiveLanguageProvider);
  final res = await ref.watch(settingsPortProvider).loadDictationConfig(lang);
  return res.fold(onOk: (v) => v, onErr: (_) => const DictationDeckSettings());
});

final settingsMediaOptionsProvider =
    FutureProvider<List<DictationMediaOption>>((ref) async {
  ref.watch(settingsRefreshTickProvider);
  final lang = ref.watch(settingsActiveLanguageProvider);
  return ref.watch(settingsPortProvider).loadMediaOptions(lang);
});

final settingsStudyPlaybackProvider =
    FutureProvider<StudyPlaybackSettings>((ref) async {
  ref.watch(settingsRefreshTickProvider);
  return ref.watch(settingsPortProvider).loadStudyPlaybackSettings();
});

/// Persisted action used when dismissing the intensive player.
final settingsExitBehaviorProvider =
    StateProvider<SettingsExitBehavior>((ref) => SettingsExitBehavior.pauseAndClose);

/// Whether a completed shadowing take immediately plays original then self audio.
final settingsShadowAutoCompareProvider = StateProvider<bool>((ref) => true);

/// Maximum duration, in seconds, that the clipper may select at once.
final settingsClipMaxDurationSecProvider = StateProvider<int>((ref) => 20);

/// Shared Echo Shadowing Studio configuration persisted by [SettingsRepository].
final settingsShadowingConfigProvider =
    StateProvider<ShadowingConfig>((ref) => const ShadowingConfig());

/// Persisted TV series cover scraper configuration.
final settingsCoverScraperProvider =
    StateProvider<CoverScraperSettings>((ref) => const CoverScraperSettings());

final settingsOnCoverScraperChangedProvider =
    Provider<ValueChanged<CoverScraperSettings>?>((ref) => null);

/// Capability seam controlling whether manual desktop audio input/output
/// device routing is exposed. Overridden at the composition root
/// (`apps/echo_app`) without inferring capability from `DeviceClass` (ADR-0005).
final settingsIsDesktopPlatformProvider = Provider<bool>((_) => false);

/// Shared `kDebugMode` override source backing both `设置 → 诊断` and
/// `--dart-define=ECHO_DEBUG_FORM_FACTOR` (ADR-0005). Ignored in Release.
final settingsDebugDevicePreviewProvider =
    StateProvider<DevicePreviewOverride?>((_) => null);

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
  return ref.watch(settingsPortProvider).loadAudioDevicePrefs();
});
