import 'dart:async';
import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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

/// Cross-platform audio routing bridge (iOS AVAudioSession / Windows WASAPI).
final settingsAudioSessionBridgeProvider = Provider<AudioSessionPlatformBridge>(
  (ref) => FakeAudioSessionBridge(),
);

/// Optional synchronization callback when audio input/output selection changes.
final settingsOnAudioDevicesChangedProvider =
    Provider<void Function(String? inputId, String? outputId)?>((ref) => null);

final settingsThemeModeProvider = StateProvider<ThemeMode>(
  (ref) => ThemeMode.light,
);
final settingsStyleIdProvider = StateProvider<String>(
  (ref) => EchoStyleRegistry.defaultStyleId,
);
final settingsLocaleProvider = StateProvider<Locale>(
  (ref) => const Locale('zh'),
);
final settingsActiveLanguageProvider = StateProvider<String>((ref) => 'en');
final settingsCefrLevelProvider = StateProvider<CefrLevel>((ref) => CefrLevel.b1);
final settingsVocabPrefsProvider = StateProvider<VocabRecognitionPrefs>(
  (ref) => const VocabRecognitionPrefs.defaults(),
);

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

final settingsRefreshTickProvider = StateProvider<int>((ref) => 0);

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository(
    db: ref.watch(settingsDatabaseProvider),
    eventBus: ref.watch(settingsEventBusProvider),
  );
});

final storageMaintenanceProvider = Provider<StorageMaintenanceService>((ref) {
  return StorageMaintenanceService(
    db: ref.watch(settingsDatabaseProvider),
    storageRoot: ref.watch(settingsStorageRootProvider),
  );
});

final settingsInstallIdProvider = FutureProvider<String>((ref) async {
  return ref.watch(settingsRepositoryProvider).loadOrCreateInstallId();
});

final settingsStorageStatsProvider = FutureProvider<StorageStats>((ref) async {
  ref.watch(settingsRefreshTickProvider);
  final res = await ref.watch(storageMaintenanceProvider).inspectStorage();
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
  final res = await ref.watch(settingsRepositoryProvider).loadDictationConfig(lang);
  return res.fold(onOk: (v) => v, onErr: (_) => const DictationDeckSettings());
});

final settingsMediaOptionsProvider =
    FutureProvider<List<DictationMediaOption>>((ref) async {
  ref.watch(settingsRefreshTickProvider);
  final lang = ref.watch(settingsActiveLanguageProvider);
  return ref.watch(settingsRepositoryProvider).loadMediaOptions(lang);
});

final settingsStudyPlaybackProvider =
    FutureProvider<StudyPlaybackSettings>((ref) async {
  ref.watch(settingsRefreshTickProvider);
  return ref.watch(settingsRepositoryProvider).loadStudyPlaybackSettings();
});

final settingsAudioDevicesProvider =
    FutureProvider<List<AudioDeviceInfo>>((ref) async {
  ref.watch(settingsRefreshTickProvider);
  final res =
      await ref.watch(settingsAudioSessionBridgeProvider).listAudioDevices();
  return res.fold(
    onOk: (devices) => devices,
    onErr: (_) => const <AudioDeviceInfo>[],
  );
});

final settingsAudioDevicePrefsProvider =
    FutureProvider<AudioDevicePrefs>((ref) async {
  ref.watch(settingsRefreshTickProvider);
  return ref.watch(settingsRepositoryProvider).loadAudioDevicePrefs();
});
