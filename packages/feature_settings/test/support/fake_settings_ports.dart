import 'package:core_foundation/core_foundation.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Synthetic 6th language pack (`fr`) used to prove zero hardcoding of 5 languages
/// across Settings, Onboarding, and Task Center.
const BaseLanguagePack syntheticFrenchPack = BaseLanguagePack(
  code: 'fr',
  displayNameZh: '法语',
  nativeName: 'Français',
  levels: <LanguageLevelEntry>[
    LanguageLevelEntry(
      cefrLevel: CefrLevel.a1,
      displayLabel: 'A1',
      descriptorZh: '入门',
    ),
    LanguageLevelEntry(
      cefrLevel: CefrLevel.a2,
      displayLabel: 'A2',
      descriptorZh: '初级',
    ),
    LanguageLevelEntry(
      cefrLevel: CefrLevel.b1,
      displayLabel: 'B1',
      descriptorZh: '中级',
    ),
    LanguageLevelEntry(
      cefrLevel: CefrLevel.b2,
      displayLabel: 'B2',
      descriptorZh: '中高级',
    ),
    LanguageLevelEntry(
      cefrLevel: CefrLevel.c1,
      displayLabel: 'C1',
      descriptorZh: '高级',
    ),
    LanguageLevelEntry(
      cefrLevel: CefrLevel.c2,
      displayLabel: 'C2',
      descriptorZh: '精通',
    ),
  ],
  hasSemanticSupport: false,
  audioTagAliases: <String>{'fr', 'fra', 'french'},
  subtitleTagAliases: <String>{'fr', 'fra', 'french'},
  semanticUnavailableNoticeZh: '法语离线语义能力暂不可用，不影响基础听写、设置与引导',
);

/// Pure in-memory [SettingsPort] fake with zero Drift/database dependencies.
final class FakeSettingsPort implements SettingsPort {
  FakeSettingsPort({
    LanguagePackRegistry? registry,
    Map<String, String>? initialLevels,
    this.mediaOptionsByLang = const <String, List<DictationMediaOption>>{},
    this.installId = 'fake-install-id',
  }) : _registry = registry ?? LanguagePackRegistry.defaults() {
    for (final pack in _registry.packs) {
      levels[pack.code] =
          initialLevels?[pack.code] ?? pack.startingLevel.cefrLevel.label;
    }
  }

  final LanguagePackRegistry _registry;
  final Map<String, List<DictationMediaOption>> mediaOptionsByLang;
  final Map<String, String> levels = <String, String>{};
  final Map<String, VocabRecognitionPrefs> vocabPrefs =
      <String, VocabRecognitionPrefs>{};
  final Map<String, DictationDeckSettings> dictationConfigs =
      <String, DictationDeckSettings>{};
  final List<String> loadedProfileLanguages = <String>[];
  String installId;
  String themeModeName = 'system';
  String nativeLanguage = 'zh-Hans';
  String styleId = 'cobalt';
  bool subtitleAutoAlign = true;
  bool onboardingCompleted = false;
  StudyPlaybackSettings studyPlayback = const StudyPlaybackSettings();
  SettingsExitBehavior exitBehavior = SettingsExitBehavior.pauseAndClose;
  bool shadowAutoCompare = true;
  int clipMaxDurationSec = 20;
  ShadowingConfig shadowingConfig = const ShadowingConfig();
  AudioDevicePrefs audioDevicePrefs = const AudioDevicePrefs();
  CoverScraperSettings coverScraper = const CoverScraperSettings();
  DictationSfxSettings dictationSfx = const DictationSfxSettings();

  @override
  Future<Result<String, EchoError>> loadOrCreateInstallId() async =>
      Ok<String, EchoError>(installId);

  @override
  Future<Result<SettingsLanguageProfile, EchoError>> loadLanguageProfile(
    String languageCode,
  ) async {
    loadedProfileLanguages.add(languageCode);
    final pack = _registry.requireByCode(languageCode);
    final level = levels[languageCode] ?? pack.startingLevel.cefrLevel.label;
    return Ok<SettingsLanguageProfile, EchoError>(
      SettingsLanguageProfile(
        languageCode: languageCode,
        levelLabel: level,
        packInstalled: pack.hasSemanticSupport,
      ),
    );
  }

  @override
  Future<Result<SettingsLanguageProfile, EchoError>> updateCefrLevel(
    String languageCode,
    CefrLevel level,
  ) async {
    levels[languageCode] = level.label;
    final pack = _registry.requireByCode(languageCode);
    return Ok<SettingsLanguageProfile, EchoError>(
      SettingsLanguageProfile(
        languageCode: languageCode,
        levelLabel: level.label,
        packInstalled: pack.hasSemanticSupport,
      ),
    );
  }

  @override
  Future<Result<VocabRecognitionPrefs, EchoError>> loadVocabPrefs(
    String languageCode,
  ) async =>
      Ok<VocabRecognitionPrefs, EchoError>(
        vocabPrefs[languageCode] ?? const VocabRecognitionPrefs.defaults(),
      );

  @override
  Future<Result<void, EchoError>> saveVocabPrefs(
    String languageCode,
    VocabRecognitionPrefs prefs,
  ) async {
    vocabPrefs[languageCode] = prefs;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<StudyPlaybackSettings, EchoError>>
      loadStudyPlaybackSettings() async =>
          Ok<StudyPlaybackSettings, EchoError>(studyPlayback);

  @override
  Future<Result<void, EchoError>> saveStudyPlaybackSettings(
    StudyPlaybackSettings settings,
  ) async {
    studyPlayback = settings;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<SettingsExitBehavior, EchoError>> loadExitBehavior() async =>
      Ok<SettingsExitBehavior, EchoError>(exitBehavior);

  @override
  Future<Result<void, EchoError>> saveExitBehavior(
    SettingsExitBehavior behavior,
  ) async {
    exitBehavior = behavior;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<bool, EchoError>> loadShadowAutoCompare() async =>
      Ok<bool, EchoError>(shadowAutoCompare);

  @override
  Future<Result<void, EchoError>> saveShadowAutoCompare(bool enabled) async {
    shadowAutoCompare = enabled;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<int, EchoError>> loadClipMaxDurationSec() async =>
      Ok<int, EchoError>(clipMaxDurationSec);

  @override
  Future<Result<void, EchoError>> saveClipMaxDurationSec(int seconds) async {
    clipMaxDurationSec = seconds;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<ShadowingConfig, EchoError>> loadShadowingConfig() async =>
      Ok<ShadowingConfig, EchoError>(shadowingConfig);

  @override
  Future<Result<void, EchoError>> saveShadowingConfig(
    ShadowingConfig config,
  ) async {
    shadowingConfig = config;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<AudioDevicePrefs, EchoError>> loadAudioDevicePrefs() async =>
      Ok<AudioDevicePrefs, EchoError>(audioDevicePrefs);

  @override
  Future<Result<void, EchoError>> saveAudioDevicePrefs(
    AudioDevicePrefs prefs,
  ) async {
    audioDevicePrefs = prefs;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> saveThemeModeName(String modeName) async {
    themeModeName = modeName;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<String?, EchoError>> loadStyleId() async =>
      Ok<String?, EchoError>(styleId);

  @override
  Future<Result<void, EchoError>> saveStyleId(String styleId) async {
    this.styleId = styleId;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<String, EchoError>> loadNativeLanguageCode() async =>
      Ok<String, EchoError>(nativeLanguage);

  @override
  Future<Result<void, EchoError>> saveNativeLanguageCode(String code) async {
    nativeLanguage = code;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<bool, EchoError>> loadSubtitleAutoAlign() async =>
      Ok<bool, EchoError>(subtitleAutoAlign);

  @override
  Future<Result<void, EchoError>> saveSubtitleAutoAlign(bool enabled) async {
    subtitleAutoAlign = enabled;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<DictationSfxSettings, EchoError>> loadDictationSfx() async =>
      Ok<DictationSfxSettings, EchoError>(dictationSfx);

  @override
  Future<Result<void, EchoError>> saveDictationSfx(
    DictationSfxSettings settings,
  ) async {
    dictationSfx = settings;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<bool, EchoError>> loadOnboardingCompleted() async =>
      Ok<bool, EchoError>(onboardingCompleted);

  @override
  Future<Result<void, EchoError>> markOnboardingCompleted() async {
    onboardingCompleted = true;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<CoverScraperSettings, EchoError>>
      loadCoverScraperSettings() async =>
          Ok<CoverScraperSettings, EchoError>(coverScraper);

  @override
  Future<Result<void, EchoError>> saveCoverScraperSettings(
    CoverScraperSettings settings,
  ) async {
    coverScraper = settings;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<DictationDeckSettings, EchoError>> loadDictationConfig(
    String languageCode,
  ) async =>
      Ok<DictationDeckSettings, EchoError>(
        dictationConfigs[languageCode] ?? const DictationDeckSettings(),
      );

  @override
  Future<Result<void, EchoError>> saveDictationConfig(
    String languageCode,
    DictationDeckSettings config,
  ) async {
    dictationConfigs[languageCode] = config;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<List<DictationMediaOption>, EchoError>> loadMediaOptions(
    String languageCode,
  ) async =>
      Ok<List<DictationMediaOption>, EchoError>(
        mediaOptionsByLang[languageCode] ?? const <DictationMediaOption>[],
      );
}

/// Pure in-memory [SettingsStorageMaintenancePort] fake.
final class FakeMaintenancePort implements SettingsStorageMaintenancePort {
  FakeMaintenancePort({
    this.tempCacheBytes = 2048,
    this.persistentAssetBytes = 4096,
    this.orphanBlobCount = 1,
  });

  int tempCacheBytes;
  int persistentAssetBytes;
  int orphanBlobCount;
  int cleanCalls = 0;

  @override
  Future<Result<StorageStats, EchoError>> inspectStorage() async =>
      Ok<StorageStats, EchoError>(
        StorageStats(
          tempCacheBytes: tempCacheBytes,
          persistentAssetBytes: persistentAssetBytes,
          orphanBlobCount: orphanBlobCount,
        ),
      );

  @override
  Future<Result<StorageCleanupReport, EchoError>> cleanCacheAndOrphans() async {
    cleanCalls++;
    final deletedBytes = tempCacheBytes;
    final deletedOrphans = orphanBlobCount;
    tempCacheBytes = 0;
    orphanBlobCount = 0;
    return Ok<StorageCleanupReport, EchoError>(
      StorageCleanupReport(
        deletedTempBytes: deletedBytes,
        deletedOrphanCount: deletedOrphans,
        preservedPersistentBytes: persistentAssetBytes,
      ),
    );
  }
}

/// Pure in-memory [SettingsProviderCatalogPort] fake matching production seed
/// rows and quota label contracts without SQLite.
final class FakeProviderCatalogPort implements SettingsProviderCatalogPort {
  FakeProviderCatalogPort({bool seedDefaults = false}) {
    if (seedDefaults) {
      _seed();
    }
  }

  final Map<String, ServiceProviderInstance> instances =
      <String, ServiceProviderInstance>{};
  final Map<String, String> secrets = <String, String>{};
  bool _seeded = false;

  void _seed() {
    if (_seeded) return;
    _seeded = true;
    const defaults = <ServiceProviderInstance>[
      ServiceProviderInstance(
        instanceId: 'builtin_sub_osv3',
        domain: ServiceDomains.subtitleSearch,
        typeId: ProviderTypeIds.openSubtitlesPublic,
        displayName: 'OpenSubtitles',
        enabled: false,
        priority: 10,
      ),
      ServiceProviderInstance(
        instanceId: 'official_sub_assrt',
        domain: ServiceDomains.subtitleSearch,
        typeId: ProviderTypeIds.assrtOfficial,
        displayName: 'Assrt（射手字幕）',
        enabled: false,
        priority: 30,
      ),
      ServiceProviderInstance(
        instanceId: 'official_sub_subdl',
        domain: ServiceDomains.subtitleSearch,
        typeId: ProviderTypeIds.subdlOfficial,
        displayName: 'SubDL',
        enabled: false,
        priority: 40,
      ),
      ServiceProviderInstance(
        instanceId: 'official_sub_opensubtitles',
        domain: ServiceDomains.subtitleSearch,
        typeId: ProviderTypeIds.openSubtitlesOfficial,
        displayName: 'OpenSubtitles 官方 API',
        enabled: false,
        priority: 50,
      ),
      ServiceProviderInstance(
        instanceId: 'builtin_cover_tvmaze',
        domain: ServiceDomains.coverScraper,
        typeId: ProviderTypeIds.tvmazeCover,
        displayName: 'TVmaze',
        enabled: true,
        priority: 10,
      ),
      ServiceProviderInstance(
        instanceId: 'builtin_cover_itunes',
        domain: ServiceDomains.coverScraper,
        typeId: ProviderTypeIds.itunesCover,
        displayName: 'iTunes',
        enabled: true,
        priority: 20,
      ),
      ServiceProviderInstance(
        instanceId: 'builtin_cover_tmdb',
        domain: ServiceDomains.coverScraper,
        typeId: ProviderTypeIds.tmdbCover,
        displayName: 'TMDB',
        enabled: false,
        priority: 30,
      ),
    ];
    for (final item in defaults) {
      instances.putIfAbsent(item.instanceId, () => item);
    }
  }

  @override
  Future<Result<void, EchoError>> ensureSeededAndMigrated() async {
    _seed();
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<List<ServiceProviderInstance>, EchoError>> listByDomain(
    String domain,
  ) async {
    final list = instances.values
        .where((e) => e.domain == domain)
        .toList(growable: false)
      ..sort((a, b) {
        final byPriority = a.priority.compareTo(b.priority);
        if (byPriority != 0) return byPriority;
        return a.displayName.compareTo(b.displayName);
      });
    return Ok<List<ServiceProviderInstance>, EchoError>(list);
  }

  @override
  Future<Result<void, EchoError>> setEnabled(
    String instanceId,
    bool enabled,
  ) async {
    final existing = instances[instanceId];
    if (existing != null) {
      instances[instanceId] = existing.copyWith(enabled: enabled);
    }
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<ServiceProviderInstance, EchoError>> saveInstance(
    ServiceProviderInstance instance, {
    String? secretPlaintext,
  }) async {
    var effective = instance;
    if (secretPlaintext != null) {
      final trimmed = secretPlaintext.trim();
      if (trimmed.isEmpty) {
        if (instance.hasCredential) {
          secrets.remove(instance.credentialRef);
        }
        effective = instance.copyWith(clearCredentialRef: true);
      } else {
        final ref = instance.credentialRef ?? 'sec_${instance.instanceId}';
        secrets[ref] = trimmed;
        effective = instance.copyWith(credentialRef: ref);
      }
    }
    instances[effective.instanceId] = effective;
    return Ok<ServiceProviderInstance, EchoError>(effective);
  }

  @override
  Future<Result<void, EchoError>> deleteInstance(String instanceId) async {
    final removed = instances.remove(instanceId);
    if (removed?.credentialRef != null) {
      secrets.remove(removed!.credentialRef);
    }
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<String?, EchoError>> loadQuotaLabel(
    ServiceProviderInstance instance,
  ) async {
    if (!instance.hasCredential) {
      return const Ok<String?, EchoError>(null);
    }
    final spec = ProviderQuotaSpecs.specFor(instance.typeId);
    if (spec?.dailyDownloadLimit != null) {
      return Ok<String?, EchoError>(
        '今日剩余 ${spec!.dailyDownloadLimit}/${spec.dailyDownloadLimit} 次 · 00:00 重置',
      );
    }
    if (spec?.rateLimitLabel != null) {
      return Ok<String?, EchoError>('已配置 · ${spec!.rateLimitLabel}');
    }
    return const Ok<String?, EchoError>(null);
  }
}

/// Helper building baseline pure-port overrides for widget tests.
List<Override> buildBaseSettingsOverrides({
  required SettingsPort settingsPort,
  SettingsStorageMaintenancePort? maintenancePort,
  SettingsProviderCatalogPort? catalogPort,
  LanguagePackRegistry? registry,
  AudioSessionPlatformBridge? audioBridge,
  AudioFocusCoordinator? audioFocusCoordinator,
  ShadowAudioRecorder? shadowRecorder,
  DomainEventBus? eventBus,
  SettingsLogExporter? logExporter,
}) {
  final bridge = audioBridge ?? FakeAudioSessionBridge();
  return <Override>[
    settingsPortProvider.overrideWithValue(settingsPort),
    settingsStorageMaintenancePortProvider.overrideWithValue(
      maintenancePort ?? FakeMaintenancePort(),
    ),
    settingsProviderCatalogPortProvider.overrideWithValue(
      catalogPort ?? FakeProviderCatalogPort(seedDefaults: true),
    ),
    languagePackRegistryProvider.overrideWithValue(
      registry ?? LanguagePackRegistry.defaults(),
    ),
    settingsAudioSessionBridgeProvider.overrideWithValue(bridge),
    settingsAudioFocusCoordinatorProvider.overrideWithValue(
      audioFocusCoordinator ?? AudioFocusCoordinator(sessionBridge: bridge),
    ),
    settingsShadowAudioRecorderProvider.overrideWithValue(
      shadowRecorder ?? SimulatedShadowAudioRecorder(),
    ),
    if (eventBus != null) settingsEventBusProvider.overrideWithValue(eventBus),
    if (logExporter != null)
      settingsExportLogsProvider.overrideWithValue(logExporter),
  ];
}
