import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Pure in-memory [SettingsPort] fake proving Settings & Onboarding tests
/// require ZERO Drift or database dependencies (#146 AC3).
final class _FakeSettingsPort implements SettingsPort {
  _FakeSettingsPort({
    Map<String, String>? initialLevels,
  }) {
    for (final pack in BaseLanguagePacks.all) {
      levels[pack.code] = initialLevels?[pack.code] ?? pack.startingLevel.cefrLevel.label;
    }
  }

  final Map<String, String> levels = <String, String>{};
  final Map<String, VocabRecognitionPrefs> vocabPrefs =
      <String, VocabRecognitionPrefs>{};
  final List<String> loadedProfileLanguages = <String>[];
  String nativeLanguage = 'zh-Hans';
  String styleId = EchoStyleRegistry.defaultStyleId;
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
  Future<String> loadOrCreateInstallId() async => 'fake-install-id';

  @override
  Future<Result<SettingsLanguageProfile, EchoError>> loadLanguageProfile(
    String languageCode,
  ) async {
    loadedProfileLanguages.add(languageCode);
    final pack = BaseLanguagePacks.requireByCode(languageCode);
    final level = levels[languageCode] ?? pack.startingLevel.cefrLevel.label;
    return Ok<SettingsLanguageProfile, EchoError>(
      SettingsLanguageProfile(
        languageCode: languageCode,
        levelLabel: level,
        packInstalled: languageCode == 'en',
      ),
    );
  }

  @override
  Future<Result<SettingsLanguageProfile, EchoError>> updateCefrLevel(
    String languageCode,
    CefrLevel level,
  ) async {
    levels[languageCode] = level.label;
    return Ok<SettingsLanguageProfile, EchoError>(
      SettingsLanguageProfile(
        languageCode: languageCode,
        levelLabel: level.label,
        packInstalled: languageCode == 'en',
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
  Future<StudyPlaybackSettings> loadStudyPlaybackSettings() async =>
      studyPlayback;

  @override
  Future<void> saveStudyPlaybackSettings(StudyPlaybackSettings settings) async {
    studyPlayback = settings;
  }

  @override
  Future<SettingsExitBehavior> loadExitBehavior() async => exitBehavior;

  @override
  Future<void> saveExitBehavior(SettingsExitBehavior behavior) async {
    exitBehavior = behavior;
  }

  @override
  Future<bool> loadShadowAutoCompare() async => shadowAutoCompare;

  @override
  Future<void> saveShadowAutoCompare(bool enabled) async {
    shadowAutoCompare = enabled;
  }

  @override
  Future<int> loadClipMaxDurationSec() async => clipMaxDurationSec;

  @override
  Future<void> saveClipMaxDurationSec(int seconds) async {
    clipMaxDurationSec = seconds;
  }

  @override
  Future<ShadowingConfig> loadShadowingConfig() async => shadowingConfig;

  @override
  Future<void> saveShadowingConfig(ShadowingConfig config) async {
    shadowingConfig = config;
  }

  @override
  Future<AudioDevicePrefs> loadAudioDevicePrefs() async => audioDevicePrefs;

  @override
  Future<void> saveAudioDevicePrefs(AudioDevicePrefs prefs) async {
    audioDevicePrefs = prefs;
  }

  @override
  Future<void> saveThemeModeName(String modeName) async {}

  @override
  Future<String?> loadStyleId() async => styleId;

  @override
  Future<void> saveStyleId(String styleId) async {
    this.styleId = styleId;
  }

  @override
  Future<String> loadNativeLanguageCode() async => nativeLanguage;

  @override
  Future<void> saveNativeLanguageCode(String code) async {
    nativeLanguage = code;
  }

  @override
  Future<bool> loadSubtitleAutoAlign() async => subtitleAutoAlign;

  @override
  Future<void> saveSubtitleAutoAlign(bool enabled) async {
    subtitleAutoAlign = enabled;
  }

  @override
  Future<DictationSfxSettings> loadDictationSfx() async => dictationSfx;

  @override
  Future<void> saveDictationSfx(DictationSfxSettings settings) async {
    dictationSfx = settings;
  }

  @override
  Future<bool> loadOnboardingCompleted() async => onboardingCompleted;

  @override
  Future<void> markOnboardingCompleted() async {
    onboardingCompleted = true;
  }

  @override
  Future<String> loadSubtitleGatewayBaseUrl() async => '';

  @override
  Future<CoverScraperSettings> loadCoverScraperSettings() async => coverScraper;

  @override
  Future<void> saveCoverScraperSettings(CoverScraperSettings settings) async {
    coverScraper = settings;
  }

  @override
  Future<bool> hasTmdbCredential() async => false;

  @override
  Future<Result<DictationDeckSettings, EchoError>> loadDictationConfig(
    String languageCode,
  ) async =>
      const Ok<DictationDeckSettings, EchoError>(DictationDeckSettings());

  @override
  Future<Result<void, EchoError>> saveDictationConfig(
    String languageCode,
    DictationDeckSettings config,
  ) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<List<DictationMediaOption>> loadMediaOptions(
    String languageCode,
  ) async =>
      const <DictationMediaOption>[];
}

final class _FakeMaintenancePort implements SettingsStorageMaintenancePort {
  @override
  Future<Result<StorageStats, EchoError>> inspectStorage() async =>
      const Ok<StorageStats, EchoError>(
        StorageStats(
          tempCacheBytes: 2048,
          persistentAssetBytes: 4096,
          orphanBlobCount: 1,
        ),
      );

  @override
  Future<Result<StorageCleanupReport, EchoError>> cleanCacheAndOrphans() async =>
      const Ok<StorageCleanupReport, EchoError>(
        StorageCleanupReport(
          deletedTempBytes: 2048,
          deletedOrphanCount: 1,
          preservedPersistentBytes: 4096,
        ),
      );
}

final class _FakeProviderCatalogPort implements SettingsProviderCatalogPort {
  @override
  Future<void> ensureSeededAndMigrated() async {}

  @override
  Future<Result<List<ServiceProviderInstance>, EchoError>> listByDomain(
    String domain,
  ) async =>
      const Ok<List<ServiceProviderInstance>, EchoError>(
        <ServiceProviderInstance>[],
      );

  @override
  Future<Result<void, EchoError>> setEnabled(
    String instanceId,
    bool enabled,
  ) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<ServiceProviderInstance, EchoError>> saveInstance(
    ServiceProviderInstance instance, {
    String? secretPlaintext,
  }) async =>
      Ok<ServiceProviderInstance, EchoError>(instance);

  @override
  Future<Result<void, EchoError>> deleteInstance(String instanceId) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<String?> loadQuotaLabel(ServiceProviderInstance instance) async => null;
}

void main() {
  Widget wrapWithPorts({
    required _FakeSettingsPort port,
    required Widget child,
    String initialLanguage = 'en',
    CefrLevel initialCefr = CefrLevel.a1,
    Map<String, String> mirrors = const <String, String>{},
    StudyLanguageSwitchCallback? onSwitchLanguage,
    ValueChanged<Locale>? onLocaleChanged,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: <Override>[
        settingsPortProvider.overrideWithValue(port),
        settingsStorageMaintenancePortProvider
            .overrideWithValue(_FakeMaintenancePort()),
        settingsProviderCatalogPortProvider
            .overrideWithValue(_FakeProviderCatalogPort()),
        settingsActiveLanguageProvider.overrideWith((_) => initialLanguage),
        settingsCefrLevelProvider.overrideWith((_) => initialCefr),
        settingsLanguageLevelMirrorsProvider.overrideWith((_) async => mirrors),
        if (onSwitchLanguage != null)
          settingsOnSwitchStudyLanguageProvider
              .overrideWithValue(onSwitchLanguage),
        if (onLocaleChanged != null)
          settingsOnLocaleChangedProvider.overrideWithValue(onLocaleChanged),
      ],
      child: EchoDeviceClassScope(
        deviceClass: const DeviceClass(
          os: HostOperatingSystem.windows,
          formFactor: DeviceFormFactor.desktop,
          orientation: ScreenOrientation.landscape,
        ),
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: Scaffold(body: child),
        ),
      ),
    );
  }

  testWidgets(
      'SettingsView enforces single-confirm switch, read-only inactive badges, own-scale labels, and initial ladder language without Drift',
      (tester) async {
    final port = _FakeSettingsPort();
    final switchedTo = <String>[];
    var failNextSwitch = false;

    await tester.pumpWidget(
      wrapWithPorts(
        port: port,
        initialLanguage: 'ja',
        initialCefr: CefrLevel.a1,
        mirrors: const <String, String>{'en': 'B2', 'ko': 'TOPIK 2'},
        onSwitchLanguage: (code) async {
          switchedTo.add(code);
          if (failNextSwitch) {
            return const Err<StudyLanguageSwitchOutcome, EchoError>(
              EchoError(
                code: EchoErrorCode.storageError,
                message: '模拟切库失败',
              ),
            );
          }
          return Ok<StudyLanguageSwitchOutcome, EchoError>(
            StudyLanguageSwitchOutcome(
              languageCode: code,
              levelLabel: BaseLanguagePacks.requireByCode(code)
                  .startingLevel
                  .displayLabel,
              cefrLevel: CefrLevel.a1,
              vocabPrefs: const VocabRecognitionPrefs.defaults(),
            ),
          );
        },
        child: const SettingsView(),
      ),
    );
    await tester.pumpAndSettle();

    // Only the active language profile was loaded (never pre-creating inactive DBs).
    expect(port.loadedProfileLanguages, <String>['ja']);

    // Navigate into Languages page -> ladder MUST start on active language (`日语`), NOT `英语`.
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_nav_langs_btn')));
    await tester.pumpAndSettle();
    expect(find.text('日语 · 等级阶梯'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('settings_lang_semantic_unavailable_notice')),
      findsOneWidget,
    );

    // Badges show ONLY each language's own scale label (no double labels or descriptors).
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('settings_lang_level_en')),
        matching: find.text('B2'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('settings_lang_level_es')),
        matching: find.text('A1'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('settings_lang_level_ja')),
        matching: find.text('N5'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('settings_lang_level_zh')),
        matching: find.text('HSK1'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('settings_lang_level_ko')),
        matching: find.text('TOPIK 2'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('A1 入门'), findsNothing);
    // Row badges show ONLY own-scale labels (no CEFR double labels inside row badges).
    for (final code in const <String>['en', 'es', 'ja', 'zh', 'ko']) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey<String>('settings_lang_level_$code')),
          matching: find.textContaining('·'),
        ),
        findsNothing,
      );
    }

    // Tapping inactive badge (`ko`) MUST do nothing (no picker, no switch dialog).
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_lang_level_ko')));
    await tester.pumpAndSettle();
    expect(find.text('切换学习语言？'), findsNothing);
    expect(find.text('韩语 · 选择等级'), findsNothing);
    expect(switchedTo, isEmpty);

    // Tapping active badge (`ja`) opens picker for `ja`.
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_lang_level_ja')));
    await tester.pumpAndSettle();
    expect(find.text('日语 · 选择等级'), findsOneWidget);
    expect(find.text('N5'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('settings_back_btn')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_nav_langs_btn')));
    await tester.pumpAndSettle();

    // Tapping inactive row (`zh`) opens single confirmation dialog without level picker.
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_lang_row_zh')));
    await tester.pumpAndSettle();
    expect(find.text('切换学习语言？'), findsOneWidget);
    expect(find.byType(EchoCefrLadderCard), findsOneWidget); // Only main ladder, none in dialog.
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_switch_lang_cancel')));
    await tester.pumpAndSettle();
    expect(switchedTo, isEmpty);
    expect(find.text('日语 · 等级阶梯'), findsOneWidget);

    // Failure keeps previous language and stays on Settings page.
    failNextSwitch = true;
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_lang_row_zh')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_switch_lang_confirm')));
    await tester.pumpAndSettle();
    expect(find.text('模拟切库失败'), findsOneWidget);
    expect(find.text('日语 · 等级阶梯'), findsOneWidget);

    // Confirm success switches to `zh`, stays on Settings page, updates ladder to `中文`.
    failNextSwitch = false;
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_lang_row_zh')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_switch_lang_confirm')));
    await tester.pumpAndSettle();
    expect(switchedTo, <String>['zh', 'zh']);
    expect(find.text('中文 · 等级阶梯'), findsOneWidget);
  });

  testWidgets(
      'Native language stays decoupled from UI locale, cache cleanup copy cites shared downloads, general prefs sit above 3 tabs, and ASR models are static unavailable',
      (tester) async {
    final port = _FakeSettingsPort();
    final localeUpdates = <Locale>[];

    await tester.pumpWidget(
      wrapWithPorts(
        port: port,
        onLocaleChanged: localeUpdates.add,
        child: const SettingsView(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('母语（释义语言）'), findsOneWidget);
    expect(find.textContaining('界面语言切换'), findsNothing);

    // Switch native language from zh-Hans -> English: UI locale callback must NOT fire.
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_native_lang_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();
    expect(port.nativeLanguage, 'en');
    expect(localeUpdates, isEmpty);

    // Cache cleanup retention copy explicitly protects other libraries' shared downloads.
    final cleanBtn =
        find.byKey(const ValueKey<String>('settings_clean_cache_btn'));
    await tester.ensureVisible(cleanBtn);
    await tester.tap(cleanBtn);
    await tester.pumpAndSettle();
    expect(find.textContaining('不影响其他学习语库正在引用的下载'), findsOneWidget);
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_clean_cache_cancel')));
    await tester.pumpAndSettle();

    // Subtitle page: 通用字幕偏好 sits ABOVE the 3 tabs; AI 字幕模型 shows static 未安装.
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_nav_subtitles_btn')));
    await tester.pumpAndSettle();
    final generalRect = tester
        .getRect(find.byKey(const ValueKey<String>('settings_subtitles_general_prefs')));
    final tabRect = tester.getRect(
      find.byKey(const ValueKey<String>('settings_nav_subtitle_providers_btn')),
    );
    expect(generalRect.bottom, lessThan(tabRect.top));

    await tester
        .tap(find.byKey(const ValueKey<String>('settings_subtitle_auto_align_switch')));
    await tester.pumpAndSettle();
    expect(port.subtitleAutoAlign, isFalse);

    await tester.tap(find.byKey(const ValueKey<String>('settings_nav_models_btn')));
    await tester.pumpAndSettle();
    expect(find.text('未安装'), findsNWidgets(2));
    expect(find.textContaining('本阶段不提供'), findsWidgets);
    expect(find.text('下载'), findsNothing);
    expect(find.text('删除'), findsNothing);
  });

  testWidgets(
      'OnboardingFlowView decouples native language from UI locale and initializes ladder to active language',
      (tester) async {
    final port = _FakeSettingsPort();
    final localeUpdates = <Locale>[];

    await tester.pumpWidget(
      wrapWithPorts(
        port: port,
        initialLanguage: 'ko',
        initialCefr: CefrLevel.a1,
        onLocaleChanged: localeUpdates.add,
        child: OnboardingFlowView(onFinished: () {}),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('母语（释义语言）'), findsOneWidget);
    expect(find.text('韩语 · 等级阶梯'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('onboarding_semantic_unavailable_notice')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('onboarding_native_lang_dropdown')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('日本語').last);
    await tester.pumpAndSettle();
    expect(port.nativeLanguage, 'ja');
    expect(localeUpdates, isEmpty);
  });
}
