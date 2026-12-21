import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';

/// Controls what happens when the intensive player is dismissed.
enum SettingsExitBehavior {
  pauseAndClose,
  miniFloatingPlayer,
}

/// Shared JSON contract under `app_settings` key `'dictation.config.<lang>'`.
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

/// Repository persisting Stage 1 Profile identity, CEFR profiles, vocab
/// recognition toggles, study settings, theme/locale, and dictation deck rules.
final class SettingsRepository {
  SettingsRepository({
    required this.db,
    this.eventBus,
  }) : _profileService = LanguageProfileService(db: db, eventBus: eventBus);

  static const String installIdKey = 'app.installId';
  static const String themeModeKey = 'app.themeMode';
  static const String styleIdKey = 'app.styleId';
  static const String localeKey = 'app.locale';
  static const String onboardingCompletedKey = 'app.onboardingCompleted';
  static const String studyAutoPauseKey = 'study.autoPauseOnWordTap';
  static const String studyBackgroundKey = 'study.backgroundPlayback';
  static const String studyExitBehaviorKey = 'study.exitBehavior';
  static const String studyShadowAutoCompareKey = 'study.shadowAutoCompare';
  static const String studyClipMaxDurationSecKey = 'study.clipMaxDurationSec';
  static const List<int> clipMaxDurationOptions = <int>[10, 20, 30];
  static const String audioPreferredInputKey = 'audio.preferredInputDeviceId';
  static const String audioPreferredOutputKey = 'audio.preferredOutputDeviceId';
  static const String audioEchoAutoPauseKey = 'audio.echoAutoPause';
  static const String audioSkipSilenceKey = 'audio.skipSilence';
  static const String audioRepeatCountKey = 'audio.repeatCount';
  static const String audioAntiHfpEnabledKey = 'audio.antiHfpEnabled';
  static const String audioEchoPauseDurationMsKey =
      'audio.echoPauseDurationMs';
  static const String audioMinSilenceGapMsKey = 'audio.minSilenceGapMs';
  static const String subtitleGatewayBaseUrlKey =
      'cloud.subtitleGatewayBaseUrl';
  static const String coverScraperEnabledKey = 'cover.scraperEnabled';
  static const String coverAutoScrapeKey = 'cover.autoScrapeOnImport';
  static const String coverScraperProviderKey = 'cover.scraperProvider';
  static const String coverTmdbApiKey = 'cover.tmdbApiKey';

  final EchoDatabase db;
  final DomainEventBus? eventBus;
  final LanguageProfileService _profileService;

  Future<String> loadOrCreateInstallId() async {
    final existing = await db.getSetting(installIdKey);
    if (existing != null && existing.isNotEmpty) {
      return jsonDecode(existing) as String;
    }
    final generated = 'echo-${UuidV7.generate().substring(0, 12)}';
    await db.setSetting(installIdKey, jsonEncode(generated));
    return generated;
  }

  Future<Result<LanguageProfile, EchoError>> loadLanguageProfile(
    String languageCode,
  ) =>
      _profileService.loadProfile(languageCode);

  Future<Result<LanguageProfile, EchoError>> updateCefrLevel(
    String languageCode,
    CefrLevel level,
  ) =>
      _profileService.updateCefrLevel(languageCode, level);

  Future<Result<VocabRecognitionPrefs, EchoError>> loadVocabPrefs(
    String languageCode,
  ) =>
      _profileService.loadRecognitionPrefs(languageCode);

  Future<Result<void, EchoError>> saveVocabPrefs(
    String languageCode,
    VocabRecognitionPrefs prefs,
  ) =>
      _profileService.saveRecognitionPrefs(languageCode, prefs);

  Future<StudyPlaybackSettings> loadStudyPlaybackSettings() async {
    final autoPauseRaw = await db.getSetting(studyAutoPauseKey);
    final bgRaw = await db.getSetting(studyBackgroundKey);
    return StudyPlaybackSettings(
      autoPauseOnWordTap:
          autoPauseRaw != null ? jsonDecode(autoPauseRaw) as bool : true,
      backgroundPlayback:
          bgRaw != null ? jsonDecode(bgRaw) as bool : true,
    );
  }

  Future<void> saveStudyPlaybackSettings(StudyPlaybackSettings settings) async {
    await db.setSetting(
      studyAutoPauseKey,
      jsonEncode(settings.autoPauseOnWordTap),
    );
    await db.setSetting(
      studyBackgroundKey,
      jsonEncode(settings.backgroundPlayback),
    );
  }

  Future<SettingsExitBehavior> loadExitBehavior() async {
    final raw = await db.getSetting(studyExitBehaviorKey);
    final value = _decodeString(raw);
    return value == SettingsExitBehavior.miniFloatingPlayer.name
        ? SettingsExitBehavior.miniFloatingPlayer
        : SettingsExitBehavior.pauseAndClose;
  }

  Future<void> saveExitBehavior(SettingsExitBehavior behavior) => db.setSetting(
        studyExitBehaviorKey,
        jsonEncode(behavior.name),
      );

  Future<bool> loadShadowAutoCompare() async {
    final raw = await db.getSetting(studyShadowAutoCompareKey);
    return _decodeBool(raw) ?? true;
  }

  Future<void> saveShadowAutoCompare(bool enabled) => db.setSetting(
        studyShadowAutoCompareKey,
        jsonEncode(enabled),
      );

  Future<int> loadClipMaxDurationSec() async {
    final raw = await db.getSetting(studyClipMaxDurationSecKey);
    final value = _decodeInt(raw);
    return clipMaxDurationOptions.contains(value) ? value! : 20;
  }

  Future<void> saveClipMaxDurationSec(int seconds) => db.setSetting(
        studyClipMaxDurationSecKey,
        jsonEncode(
          clipMaxDurationOptions.contains(seconds) ? seconds : 20,
        ),
      );

  Future<ShadowingConfig> loadShadowingConfig() async {
    final audioPrefs = await loadAudioDevicePrefs();
    final repeatCount = _decodeInt(
      await db.getSetting(audioRepeatCountKey),
    );
    final echoPauseDurationMs = _decodeInt(
      await db.getSetting(audioEchoPauseDurationMsKey),
    );
    final minSilenceGapMs = _decodeInt(
      await db.getSetting(audioMinSilenceGapMsKey),
    );
    final safeRepeatCount = const <int>[1, 2, 3, 5].contains(repeatCount)
        ? repeatCount!
        : 1;
    final safeEchoPauseDurationMs =
        echoPauseDurationMs != null && echoPauseDurationMs > 0
            ? echoPauseDurationMs
            : 2500;
    final safeMinSilenceGapMs =
        minSilenceGapMs != null && minSilenceGapMs > 0
            ? minSilenceGapMs
            : 1500;
    return ShadowingConfig(
      repeatCount: safeRepeatCount,
      echoAutoPause:
          _decodeBool(await db.getSetting(audioEchoAutoPauseKey)) ?? false,
      echoPauseDurationMs: safeEchoPauseDurationMs,
      skipSilence:
          _decodeBool(await db.getSetting(audioSkipSilenceKey)) ?? false,
      minSilenceGapMs: safeMinSilenceGapMs,
      antiHfpEnabled:
          _decodeBool(await db.getSetting(audioAntiHfpEnabledKey)) ?? true,
      preferredInputDeviceId: audioPrefs.preferredInputDeviceId,
      preferredOutputDeviceId: audioPrefs.preferredOutputDeviceId,
    );
  }

  Future<void> saveShadowingConfig(ShadowingConfig config) async {
    await db.setSetting(
      audioEchoAutoPauseKey,
      jsonEncode(config.echoAutoPause),
    );
    await db.setSetting(audioSkipSilenceKey, jsonEncode(config.skipSilence));
    await db.setSetting(
      audioRepeatCountKey,
      jsonEncode(
        const <int>[1, 2, 3, 5].contains(config.repeatCount)
            ? config.repeatCount
            : 1,
      ),
    );
    await db.setSetting(
      audioAntiHfpEnabledKey,
      jsonEncode(config.antiHfpEnabled),
    );
    await db.setSetting(
      audioEchoPauseDurationMsKey,
      jsonEncode(config.echoPauseDurationMs),
    );
    await db.setSetting(
      audioMinSilenceGapMsKey,
      jsonEncode(config.minSilenceGapMs),
    );
    await saveAudioDevicePrefs(
      AudioDevicePrefs(
        preferredInputDeviceId: config.preferredInputDeviceId,
        preferredOutputDeviceId: config.preferredOutputDeviceId,
      ),
    );
  }

  Future<AudioDevicePrefs> loadAudioDevicePrefs() async {
    final inRaw = await db.getSetting(audioPreferredInputKey);
    final outRaw = await db.getSetting(audioPreferredOutputKey);
    return AudioDevicePrefs(
      preferredInputDeviceId:
          inRaw != null && inRaw.isNotEmpty ? jsonDecode(inRaw) as String? : null,
      preferredOutputDeviceId:
          outRaw != null && outRaw.isNotEmpty ? jsonDecode(outRaw) as String? : null,
    );
  }

  Future<void> saveAudioDevicePrefs(AudioDevicePrefs prefs) async {
    await db.setSetting(
      audioPreferredInputKey,
      jsonEncode(prefs.preferredInputDeviceId),
    );
    await db.setSetting(
      audioPreferredOutputKey,
      jsonEncode(prefs.preferredOutputDeviceId),
    );
  }

  Future<void> saveThemeModeName(String modeName) =>
      db.setSetting(themeModeKey, jsonEncode(modeName));

  Future<String?> loadStyleId() async {
    final raw = await db.getSetting(styleIdKey);
    if (raw == null || raw.isEmpty) return null;
    return jsonDecode(raw) as String?;
  }

  Future<void> saveStyleId(String styleId) =>
      db.setSetting(styleIdKey, jsonEncode(styleId));

  Future<void> saveLocaleCode(String code) =>
      db.setSetting(localeKey, jsonEncode(code));

  static const String nativeLanguageKey = 'app.nativeLanguage';

  Future<String> loadNativeLanguageCode() async {
    final raw = _decodeString(await db.getSetting(nativeLanguageKey));
    if (raw != null && raw.isNotEmpty) return raw;
    final legacyLocale = _decodeString(await db.getSetting(localeKey));
    if (legacyLocale == 'en') return 'en';
    return 'zh-Hans';
  }

  Future<void> saveNativeLanguageCode(String code) =>
      db.setSetting(nativeLanguageKey, jsonEncode(code));

  Future<DictationSfxSettings> loadDictationSfx() async {
    final raw = await db.getSetting(DictationSfxSettings.storageKey);
    if (raw == null || raw.isEmpty) return const DictationSfxSettings();
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return DictationSfxSettings.fromJson(map);
    } catch (_) {
      return const DictationSfxSettings();
    }
  }

  Future<void> saveDictationSfx(DictationSfxSettings settings) => db.setSetting(
        DictationSfxSettings.storageKey,
        jsonEncode(settings.toJson()),
      );

  Future<bool> loadOnboardingCompleted() async {
    final raw = await db.getSetting(onboardingCompletedKey);
    if (raw == null || raw.isEmpty) return false;
    return jsonDecode(raw) as bool? ?? false;
  }

  Future<void> markOnboardingCompleted() =>
      db.setSetting(onboardingCompletedKey, jsonEncode(true));

  /// Loads configured subtitle/translation gateway base URL (empty if unset).
  Future<String> loadSubtitleGatewayBaseUrl() async {
    final raw = await db.getSetting(subtitleGatewayBaseUrlKey);
    if (raw == null || raw.isEmpty) return '';
    try {
      final decoded = jsonDecode(raw);
      return (decoded is String ? decoded : '').trim();
    } catch (_) {
      return '';
    }
  }

  /// Validates and persists [baseUrl] (`''` clears configuration back to offline mode).
  Future<Result<String, EchoError>> saveSubtitleGatewayBaseUrl(
    String baseUrl,
  ) async {
    final normalized = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (normalized.isNotEmpty) {
      final uri = Uri.tryParse(normalized);
      if (uri == null ||
          !uri.hasScheme ||
          (uri.scheme != 'http' && uri.scheme != 'https') ||
          uri.host.isEmpty) {
        return const Err<String, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '网关地址格式无效，请输入以 http:// 或 https:// 开头的服务地址',
          ),
        );
      }
    }
    try {
      await db.setSetting(subtitleGatewayBaseUrlKey, jsonEncode(normalized));
      return Ok<String, EchoError>(normalized);
    } catch (e) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '保存字幕网关地址失败',
          cause: e,
        ),
      );
    }
  }

  /// Loads persisted series cover scraper configuration.
  Future<CoverScraperSettings> loadCoverScraperSettings() async {
    final enabled = _decodeBool(await db.getSetting(coverScraperEnabledKey));
    final autoScrape = _decodeBool(await db.getSetting(coverAutoScrapeKey));
    final rawProvider = _decodeString(await db.getSetting(coverScraperProviderKey));
    final rawKey = _decodeString(await db.getSetting(coverTmdbApiKey));
    final provider = switch (rawProvider) {
      'tvmaze' => CoverScraperSource.tvmaze,
      'itunes' => CoverScraperSource.itunes,
      'tmdb' => CoverScraperSource.tmdb,
      _ => CoverScraperSource.auto,
    };
    return CoverScraperSettings(
      enabled: enabled ?? true,
      autoScrapeOnImport: autoScrape ?? true,
      provider: provider,
      tmdbApiKey: (rawKey ?? '').trim(),
    );
  }

  /// Persists series cover scraper preferences.
  Future<void> saveCoverScraperSettings(CoverScraperSettings settings) async {
    await db.setSetting(coverScraperEnabledKey, jsonEncode(settings.enabled));
    await db.setSetting(
      coverAutoScrapeKey,
      jsonEncode(settings.autoScrapeOnImport),
    );
    await db.setSetting(
      coverScraperProviderKey,
      jsonEncode(settings.provider.name),
    );
    // Secrets must live strictly in encrypted SecretStore, never plaintext app_settings.
    await (db.delete(db.appSettings)
          ..where((t) => t.key.equals(coverTmdbApiKey)))
        .go();
  }

  Future<Result<DictationDeckSettings, EchoError>> loadDictationConfig(
    String languageCode,
  ) async {
    try {
      final raw = await db.getSetting('dictation.config.$languageCode');
      if (raw == null || raw.isEmpty) {
        return const Ok<DictationDeckSettings, EchoError>(
          DictationDeckSettings(),
        );
      }
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return Ok<DictationDeckSettings, EchoError>(
        DictationDeckSettings.fromJson(map),
      );
    } catch (e) {
      return Err<DictationDeckSettings, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取听写牌组设置失败',
          cause: e,
        ),
      );
    }
  }

  Future<Result<void, EchoError>> saveDictationConfig(
    String languageCode,
    DictationDeckSettings config,
  ) async {
    try {
      await db.setSetting(
        'dictation.config.$languageCode',
        jsonEncode(config.toJson()),
      );
      eventBus?.emit(
        MediaLibraryChangedEvent(reason: 'dictation_config_updated'),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '保存听写牌组设置失败',
          cause: e,
        ),
      );
    }
  }

  Future<List<DictationMediaOption>> loadMediaOptions(
    String languageCode,
  ) async {
    final activeMedia = await (db.select(db.mediaItems)
          ..where((t) => t.isDeleted.equals(false))
          ..orderBy([(t) => OrderingTerm(expression: t.title)]))
        .get();
    if (activeMedia.isEmpty) return const <DictationMediaOption>[];

    final bindings = await (db.select(db.subtitleBindings)
          ..where((t) => t.slot.equals('primary_target')))
        .get();
    final langByMedia = <String, String>{
      for (final b in bindings) b.mediaId: b.languageCode,
    };

    return activeMedia
        .where(
          (m) =>
              langByMedia[m.id] == null || langByMedia[m.id] == languageCode,
        )
        .map((m) => DictationMediaOption(id: m.id, title: m.title))
        .toList(growable: false);
  }

  static String? _decodeString(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is String ? decoded : decoded?.toString();
    } catch (_) {
      return raw;
    }
  }

  static bool? _decodeBool(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is bool ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static int? _decodeInt(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is num ? decoded.toInt() : int.tryParse(decoded.toString());
    } catch (_) {
      return int.tryParse(raw);
    }
  }
}
