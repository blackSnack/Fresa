import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:riverpod/riverpod.dart';

import 'settings_providers.dart';
import 'settings_view_models.dart';

/// Pure-Dart application use case mediating between `feature_settings` UI
/// widgets and [SettingsPort], [SettingsStorageMaintenancePort], and
/// [LanguagePackRegistry] (ADR-0007 Rules #1, #2).
final class SettingsUseCase {
  const SettingsUseCase(this._ref);

  final Ref _ref;

  SettingsPort get _port => _ref.read(settingsPortProvider);
  SettingsStorageMaintenancePort get _maintenance =>
      _ref.read(settingsStorageMaintenancePortProvider);
  LanguagePackRegistry get _registry => _ref.read(languagePackRegistryProvider);

  List<LanguagePackSummary> get languagePacks => _registry.summaries;

  LanguagePackSummary? findPackSummary(String? code) =>
      _registry.summaryByCode(code);

  LanguagePackSummary requirePackSummary(String? code) =>
      _registry.requireSummaryByCode(code);

  String displayNameFor(String? code) =>
      _registry.displayNameOrNull(code) ?? (code?.trim().isNotEmpty == true ? code! : '');

  Future<SettingsHydrationVm> hydrate(String activeLanguage) async {
    final profileRes = await _port.loadLanguageProfile(activeLanguage);
    final prefsRes = await _port.loadVocabPrefs(activeLanguage);
    final savedStyleId = (await _port.loadStyleId()).valueOrNull;
    final savedNativeLang =
        (await _port.loadNativeLanguageCode()).valueOrNull ?? 'zh-Hans';
    final savedSubtitleAutoAlign =
        (await _port.loadSubtitleAutoAlign()).valueOrNull ?? true;
    final savedDictationSfx =
        (await _port.loadDictationSfx()).valueOrNull ??
            const DictationSfxSettings();
    final savedExitBehavior = (await _port.loadExitBehavior()).valueOrNull ??
        SettingsExitBehavior.pauseAndClose;
    final savedShadowAutoCompare =
        (await _port.loadShadowAutoCompare()).valueOrNull ?? true;
    final savedClipMaxDurationSec =
        (await _port.loadClipMaxDurationSec()).valueOrNull ?? 20;
    final savedShadowingConfig =
        (await _port.loadShadowingConfig()).valueOrNull ??
            const ShadowingConfig();
    final savedStudyPlayback =
        (await _port.loadStudyPlaybackSettings()).valueOrNull ??
            const StudyPlaybackSettings();
    final savedCoverScraper =
        (await _port.loadCoverScraperSettings()).valueOrNull ??
            const CoverScraperSettings();

    final profile = profileRes.valueOrNull;
    return SettingsHydrationVm(
      profile: profile == null
          ? null
          : SettingsLanguageProfileVm(
              languageCode: profile.languageCode,
              levelLabel: profile.levelLabel,
              packInstalled: profile.packInstalled,
              packVersion: profile.packVersion,
              updatedAt: profile.updatedAt,
            ),
      vocabPrefs: prefsRes.valueOrNull,
      styleId: savedStyleId,
      nativeLanguageCode: savedNativeLang,
      subtitleAutoAlign: savedSubtitleAutoAlign,
      dictationSfx: savedDictationSfx,
      exitMode: _toExitMode(savedExitBehavior),
      shadowAutoCompare: savedShadowAutoCompare,
      clipMaxDurationSec: savedClipMaxDurationSec,
      shadowingConfig: savedShadowingConfig,
      studyPlayback: SettingsStudyPlaybackVm(
        autoPauseOnWordTap: savedStudyPlayback.autoPauseOnWordTap,
        backgroundPlayback: savedStudyPlayback.backgroundPlayback,
      ),
      coverScraper: SettingsCoverScraperVm(
        enabled: savedCoverScraper.enabled,
        autoScrapeOnImport: savedCoverScraper.autoScrapeOnImport,
      ),
    );
  }

  /// Syncs hydrated preferences into shared providers and invokes composition
  /// root listeners cleanly.
  void applyHydrationToProviders(SettingsHydrationVm data) {
    _ref.read(settingsNativeLanguageProvider.notifier).state =
        data.nativeLanguageCode;
    _ref.read(settingsSubtitleAutoAlignProvider.notifier).state =
        data.subtitleAutoAlign;
    _ref.read(settingsDictationSfxProvider.notifier).state = data.dictationSfx;
    _ref.read(settingsOnDictationSfxChangedProvider)?.call(data.dictationSfx);

    final study = StudyPlaybackSettings(
      autoPauseOnWordTap: data.studyPlayback.autoPauseOnWordTap,
      backgroundPlayback: data.studyPlayback.backgroundPlayback,
    );
    _ref.read(settingsOnStudyPlaybackChangedProvider)?.call(study);

    final scraper = CoverScraperSettings(
      enabled: data.coverScraper.enabled,
      autoScrapeOnImport: data.coverScraper.autoScrapeOnImport,
    );
    _ref.read(settingsCoverScraperProvider.notifier).state = scraper;
    _ref.read(settingsOnCoverScraperChangedProvider)?.call(scraper);

    final exitBehavior = _toExitBehavior(data.exitMode);
    _ref.read(settingsExitBehaviorProvider.notifier).state = exitBehavior;
    _ref.read(settingsOnExitBehaviorChangedProvider)?.call(exitBehavior);

    _ref.read(settingsShadowAutoCompareProvider.notifier).state =
        data.shadowAutoCompare;
    _ref
        .read(settingsOnShadowAutoCompareChangedProvider)
        ?.call(data.shadowAutoCompare);

    _ref.read(settingsClipMaxDurationSecProvider.notifier).state =
        data.clipMaxDurationSec;
    _ref
        .read(settingsOnClipMaxDurationSecChangedProvider)
        ?.call(data.clipMaxDurationSec);

    _ref.read(settingsShadowingConfigProvider.notifier).state =
        data.shadowingConfig;
    _ref
        .read(settingsOnShadowingConfigChangedProvider)
        ?.call(data.shadowingConfig);

    final savedPresetId = data.styleId;
    if (savedPresetId != null && savedPresetId.isNotEmpty) {
      _ref.read(settingsStyleIdProvider.notifier).state = savedPresetId;
      _ref.read(settingsOnStyleIdChangedProvider)?.call(savedPresetId);
    }

    final vocab = data.vocabPrefs;
    if (vocab != null) {
      _ref.read(settingsVocabPrefsProvider.notifier).state = vocab;
      _ref.read(settingsOnVocabPrefsChangedProvider)?.call(vocab);
    }
  }

  Future<Result<({String languageCode, CefrLevel level}), EchoError>>
      switchStudyLanguage(String languageCode) async {
    final targetPack = requirePackSummary(languageCode);
    final switchHandler = _ref.read(settingsOnSwitchStudyLanguageProvider);
    if (switchHandler != null) {
      final switchRes = await switchHandler(languageCode);
      if (switchRes.isErr) {
        return Err<({String languageCode, CefrLevel level}), EchoError>(
          switchRes.errorOrNull!,
        );
      }
      final outcome = switchRes.valueOrNull!;
      final level = targetPack.toCefrLevel(outcome.levelLabel);
      if (_ref.read(settingsActiveLanguageProvider) != outcome.languageCode) {
        _ref.read(settingsActiveLanguageProvider.notifier).state =
            outcome.languageCode;
        _ref.read(settingsCefrLevelProvider.notifier).state = level;
        _ref.read(settingsOnCefrChangedProvider)?.call(level);
        _ref.read(settingsVocabPrefsProvider.notifier).state =
            outcome.vocabPrefs;
        _ref
            .read(settingsOnVocabPrefsChangedProvider)
            ?.call(outcome.vocabPrefs);
        _ref.read(settingsRefreshTickProvider.notifier).state++;
      }
      return Ok<({String languageCode, CefrLevel level}), EchoError>(
        (languageCode: outcome.languageCode, level: level),
      );
    }

    final profileRes = await _port.loadLanguageProfile(languageCode);
    if (profileRes.isErr) {
      return Err<({String languageCode, CefrLevel level}), EchoError>(
        profileRes.errorOrNull!,
      );
    }
    final prefsRes = await _port.loadVocabPrefs(languageCode);
    if (prefsRes.isErr) {
      return Err<({String languageCode, CefrLevel level}), EchoError>(
        prefsRes.errorOrNull!,
      );
    }
    final profile = profileRes.valueOrNull!;
    final prefs = prefsRes.valueOrNull!;
    final level = targetPack.toCefrLevel(profile.levelLabel);
    _ref.read(settingsActiveLanguageProvider.notifier).state = languageCode;
    _ref.read(settingsCefrLevelProvider.notifier).state = level;
    _ref.read(settingsOnCefrChangedProvider)?.call(level);
    _ref.read(settingsVocabPrefsProvider.notifier).state = prefs;
    _ref.read(settingsOnVocabPrefsChangedProvider)?.call(prefs);
    _ref.read(settingsRefreshTickProvider.notifier).state++;
    return Ok<({String languageCode, CefrLevel level}), EchoError>(
      (languageCode: languageCode, level: level),
    );
  }

  Future<Result<SettingsLanguageProfileVm, EchoError>> updateCefrLevel(
    String languageCode,
    CefrLevel level,
  ) async {
    final res = await _port.updateCefrLevel(languageCode, level);
    return res.map((profile) {
      if (_ref.read(settingsActiveLanguageProvider) == languageCode) {
        _ref.read(settingsCefrLevelProvider.notifier).state = level;
        _ref.read(settingsOnCefrChangedProvider)?.call(level);
      }
      return SettingsLanguageProfileVm(
        languageCode: profile.languageCode,
        levelLabel: profile.levelLabel,
        packInstalled: profile.packInstalled,
        packVersion: profile.packVersion,
        updatedAt: profile.updatedAt,
      );
    });
  }

  Future<Result<void, EchoError>> saveThemeModeName(String modeName) =>
      _port.saveThemeModeName(modeName);

  Future<Result<void, EchoError>> saveStyleId(String presetId) {
    _ref.read(settingsStyleIdProvider.notifier).state = presetId;
    _ref.read(settingsOnStyleIdChangedProvider)?.call(presetId);
    return _port.saveStyleId(presetId);
  }

  Future<Result<void, EchoError>> saveNativeLanguageCode(String code) {
    // #120 ruling 7 / #146: native/gloss language never changes UI locale.
    _ref.read(settingsNativeLanguageProvider.notifier).state = code;
    return _port.saveNativeLanguageCode(code);
  }

  Future<Result<void, EchoError>> saveSubtitleAutoAlign(bool enabled) {
    _ref.read(settingsSubtitleAutoAlignProvider.notifier).state = enabled;
    return _port.saveSubtitleAutoAlign(enabled);
  }

  Future<Result<void, EchoError>> saveVocabPrefs(
    String languageCode,
    VocabRecognitionPrefs next,
  ) {
    _ref.read(settingsVocabPrefsProvider.notifier).state = next;
    _ref.read(settingsOnVocabPrefsChangedProvider)?.call(next);
    return _port.saveVocabPrefs(languageCode, next);
  }

  Future<Result<void, EchoError>> saveDictationSfx(DictationSfxSettings next) {
    _ref.read(settingsDictationSfxProvider.notifier).state = next;
    _ref.read(settingsOnDictationSfxChangedProvider)?.call(next);
    return _port.saveDictationSfx(next);
  }

  Future<Result<void, EchoError>> saveDictationConfig(
    SettingsDictationDeckVm next,
  ) async {
    final languageCode = _ref.read(settingsActiveLanguageProvider);
    final res = await _port.saveDictationConfig(
      languageCode,
      DictationDeckSettings(
        batchSize: next.batchSize,
        enableClipsAndFavorites: next.enableClipsAndFavorites,
        enableIntensiveCues: next.enableIntensiveCues,
        enableMistakePool: next.enableMistakePool,
        excludedMediaIds: next.excludedMediaIds,
        defaultInputMode: next.defaultInputMode,
      ),
    );
    if (res.isOk) {
      _ref.read(settingsRefreshTickProvider.notifier).state++;
    }
    return res;
  }

  Future<Result<void, EchoError>> saveStudyPlayback(
    SettingsStudyPlaybackVm next,
  ) async {
    final dto = StudyPlaybackSettings(
      autoPauseOnWordTap: next.autoPauseOnWordTap,
      backgroundPlayback: next.backgroundPlayback,
    );
    _ref.read(settingsOnStudyPlaybackChangedProvider)?.call(dto);
    final res = await _port.saveStudyPlaybackSettings(dto);
    if (res.isOk) {
      _ref.read(settingsRefreshTickProvider.notifier).state++;
    }
    return res;
  }

  Future<Result<void, EchoError>> saveExitMode(SettingsExitMode mode) {
    final behavior = _toExitBehavior(mode);
    _ref.read(settingsExitBehaviorProvider.notifier).state = behavior;
    _ref.read(settingsOnExitBehaviorChangedProvider)?.call(behavior);
    return _port.saveExitBehavior(behavior);
  }

  Future<Result<void, EchoError>> saveShadowAutoCompare(bool enabled) {
    _ref.read(settingsShadowAutoCompareProvider.notifier).state = enabled;
    _ref.read(settingsOnShadowAutoCompareChangedProvider)?.call(enabled);
    return _port.saveShadowAutoCompare(enabled);
  }

  Future<Result<void, EchoError>> saveClipMaxDurationSec(int seconds) async {
    if (!kSettingsClipMaxDurationOptions.contains(seconds)) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '不支持的切片时长上限',
        ),
      );
    }
    _ref.read(settingsClipMaxDurationSecProvider.notifier).state = seconds;
    _ref.read(settingsOnClipMaxDurationSecChangedProvider)?.call(seconds);
    return _port.saveClipMaxDurationSec(seconds);
  }

  Future<Result<void, EchoError>> saveShadowingConfig(ShadowingConfig next) {
    _ref.read(settingsShadowingConfigProvider.notifier).state = next;
    _ref.read(settingsOnShadowingConfigChangedProvider)?.call(next);
    return _port.saveShadowingConfig(next);
  }

  Future<Result<void, EchoError>> saveCoverScraper(
    SettingsCoverScraperVm next,
  ) {
    final dto = CoverScraperSettings(
      enabled: next.enabled,
      autoScrapeOnImport: next.autoScrapeOnImport,
    );
    _ref.read(settingsCoverScraperProvider.notifier).state = dto;
    _ref.read(settingsOnCoverScraperChangedProvider)?.call(dto);
    return _port.saveCoverScraperSettings(dto);
  }

  Future<Result<void, EchoError>> markOnboardingCompleted() =>
      _port.markOnboardingCompleted();

  Future<Result<SettingsStorageCleanupVm, EchoError>>
      cleanCacheAndOrphans() async {
    final res = await _maintenance.cleanCacheAndOrphans();
    return res.map((report) {
      _ref.read(settingsRefreshTickProvider.notifier).state++;
      return SettingsStorageCleanupVm(
        deletedTempBytes: report.deletedTempBytes,
        deletedOrphanCount: report.deletedOrphanCount,
        preservedPersistentBytes: report.preservedPersistentBytes,
      );
    });
  }

  static SettingsExitMode _toExitMode(SettingsExitBehavior behavior) =>
      switch (behavior) {
        SettingsExitBehavior.pauseAndClose => SettingsExitMode.pauseAndClose,
        SettingsExitBehavior.miniFloatingPlayer =>
          SettingsExitMode.miniFloatingPlayer,
      };

  static SettingsExitBehavior _toExitBehavior(SettingsExitMode mode) =>
      switch (mode) {
        SettingsExitMode.pauseAndClose => SettingsExitBehavior.pauseAndClose,
        SettingsExitMode.miniFloatingPlayer =>
          SettingsExitBehavior.miniFloatingPlayer,
      };
}

/// Application-layer provider mediating UI access to settings ports.
final settingsUseCaseProvider = Provider<SettingsUseCase>(
  (ref) => SettingsUseCase(ref),
);
