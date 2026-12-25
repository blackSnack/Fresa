import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';

import 'drift_language_profile_service.dart';
import 'echo_database_write_ops.dart';

/// Drift-backed implementation of [SettingsPort] confined to `adapter_storage`.
final class SettingsRepository implements SettingsPort {
  SettingsRepository({
    required this.db,
    this.eventBus,
    LanguagePackRegistry? languagePackRegistry,
  }) : _profileService = DriftLanguageProfileService(
          db: db,
          eventBus: eventBus,
          languagePackRegistry: languagePackRegistry,
        );

  static const String installIdKey = 'app.installId';
  static const String themeModeKey = 'app.themeMode';
  static const String styleIdKey = 'app.styleId';
  static const String localeKey = 'app.locale';
  static const String nativeLanguageKey = 'app.nativeLanguage';
  static const String onboardingCompletedKey = 'app.onboardingCompleted';
  static const String studyAutoPauseKey = 'study.autoPauseOnWordTap';
  static const String studyBackgroundKey = 'study.backgroundPlayback';
  static const String studySubtitleAutoAlignKey = 'study.subtitleAutoAlign';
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
  static const String coverScraperEnabledKey = 'cover.scraperEnabled';
  static const String coverAutoScrapeKey = 'cover.autoScrapeOnImport';

  final EchoDatabase db;
  final DomainEventBus? eventBus;
  final LanguageProfileService _profileService;

  Future<Result<T, EchoError>> _guard<T>(
    String message,
    Future<T> Function() op,
  ) async {
    try {
      return Ok<T, EchoError>(await op());
    } catch (e) {
      return Err<T, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: message,
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<String, EchoError>> loadOrCreateInstallId() => _guard(
        '读取设备标识失败',
        () async {
          final existing = await db.getSetting(installIdKey);
          if (existing != null && existing.isNotEmpty) {
            return jsonDecode(existing) as String;
          }
          final generated = 'echo-${UuidV7.generate().substring(0, 12)}';
          await db.setSetting(installIdKey, jsonEncode(generated));
          return generated;
        },
      );

  @override
  Future<Result<SettingsLanguageProfile, EchoError>> loadLanguageProfile(
    String languageCode,
  ) async {
    final res = await _profileService.loadProfile(languageCode);
    return res.map(
      (profile) => SettingsLanguageProfile(
        languageCode: profile.languageCode,
        levelLabel: profile.levelLabel,
        packInstalled: profile.packInstalled,
        packVersion: profile.packVersion,
        updatedAt: profile.updatedAt,
      ),
    );
  }

  @override
  Future<Result<SettingsLanguageProfile, EchoError>> updateCefrLevel(
    String languageCode,
    CefrLevel level,
  ) async {
    final res = await _profileService.updateCefrLevel(languageCode, level);
    return res.map(
      (profile) => SettingsLanguageProfile(
        languageCode: profile.languageCode,
        levelLabel: profile.levelLabel,
        packInstalled: profile.packInstalled,
        packVersion: profile.packVersion,
        updatedAt: profile.updatedAt,
      ),
    );
  }

  @override
  Future<Result<VocabRecognitionPrefs, EchoError>> loadVocabPrefs(
    String languageCode,
  ) =>
      _profileService.loadRecognitionPrefs(languageCode);

  @override
  Future<Result<void, EchoError>> saveVocabPrefs(
    String languageCode,
    VocabRecognitionPrefs prefs,
  ) =>
      _profileService.saveRecognitionPrefs(languageCode, prefs);

  @override
  Future<Result<StudyPlaybackSettings, EchoError>> loadStudyPlaybackSettings() =>
      _guard(
        '读取学习播放设置失败',
        () async {
          final autoPauseRaw = await db.getSetting(studyAutoPauseKey);
          final bgRaw = await db.getSetting(studyBackgroundKey);
          return StudyPlaybackSettings(
            autoPauseOnWordTap:
                autoPauseRaw != null ? jsonDecode(autoPauseRaw) as bool : true,
            backgroundPlayback:
                bgRaw != null ? jsonDecode(bgRaw) as bool : true,
          );
        },
      );

  @override
  Future<Result<void, EchoError>> saveStudyPlaybackSettings(
    StudyPlaybackSettings settings,
  ) =>
      _guard(
        '保存学习播放设置失败',
        () async {
          await db.setSetting(
            studyAutoPauseKey,
            jsonEncode(settings.autoPauseOnWordTap),
          );
          await db.setSetting(
            studyBackgroundKey,
            jsonEncode(settings.backgroundPlayback),
          );
        },
      );

  @override
  Future<Result<SettingsExitBehavior, EchoError>> loadExitBehavior() => _guard(
        '读取退出行为设置失败',
        () async {
          final raw = await db.getSetting(studyExitBehaviorKey);
          final value = _decodeString(raw);
          return value == SettingsExitBehavior.miniFloatingPlayer.name
              ? SettingsExitBehavior.miniFloatingPlayer
              : SettingsExitBehavior.pauseAndClose;
        },
      );

  @override
  Future<Result<void, EchoError>> saveExitBehavior(
    SettingsExitBehavior behavior,
  ) =>
      _guard(
        '保存退出行为设置失败',
        () => db.setSetting(studyExitBehaviorKey, jsonEncode(behavior.name)),
      );

  @override
  Future<Result<bool, EchoError>> loadShadowAutoCompare() => _guard(
        '读取跟读对比设置失败',
        () async {
          final raw = await db.getSetting(studyShadowAutoCompareKey);
          return _decodeBool(raw) ?? true;
        },
      );

  @override
  Future<Result<void, EchoError>> saveShadowAutoCompare(bool enabled) => _guard(
        '保存跟读对比设置失败',
        () => db.setSetting(studyShadowAutoCompareKey, jsonEncode(enabled)),
      );

  @override
  Future<Result<int, EchoError>> loadClipMaxDurationSec() => _guard(
        '读取切片时长上限失败',
        () async {
          final raw = await db.getSetting(studyClipMaxDurationSecKey);
          final value = _decodeInt(raw);
          return clipMaxDurationOptions.contains(value) ? value! : 20;
        },
      );

  @override
  Future<Result<void, EchoError>> saveClipMaxDurationSec(int seconds) => _guard(
        '保存切片时长上限失败',
        () => db.setSetting(
          studyClipMaxDurationSecKey,
          jsonEncode(clipMaxDurationOptions.contains(seconds) ? seconds : 20),
        ),
      );

  @override
  Future<Result<ShadowingConfig, EchoError>> loadShadowingConfig() => _guard(
        '读取跟读参数失败',
        () async {
          final audioPrefsRes = await loadAudioDevicePrefs();
          final audioPrefs =
              audioPrefsRes.valueOrNull ?? const AudioDevicePrefs();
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
                _decodeBool(await db.getSetting(audioEchoAutoPauseKey)) ??
                    false,
            echoPauseDurationMs: safeEchoPauseDurationMs,
            skipSilence:
                _decodeBool(await db.getSetting(audioSkipSilenceKey)) ?? false,
            minSilenceGapMs: safeMinSilenceGapMs,
            antiHfpEnabled:
                _decodeBool(await db.getSetting(audioAntiHfpEnabledKey)) ??
                    true,
            preferredInputDeviceId: audioPrefs.preferredInputDeviceId,
            preferredOutputDeviceId: audioPrefs.preferredOutputDeviceId,
          );
        },
      );

  @override
  Future<Result<void, EchoError>> saveShadowingConfig(ShadowingConfig config) =>
      _guard(
        '保存跟读参数失败',
        () async {
          await db.setSetting(
            audioEchoAutoPauseKey,
            jsonEncode(config.echoAutoPause),
          );
          await db.setSetting(
            audioSkipSilenceKey,
            jsonEncode(config.skipSilence),
          );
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
        },
      );

  @override
  Future<Result<AudioDevicePrefs, EchoError>> loadAudioDevicePrefs() => _guard(
        '读取音频设备偏好失败',
        () async {
          final inRaw = await db.getSetting(audioPreferredInputKey);
          final outRaw = await db.getSetting(audioPreferredOutputKey);
          return AudioDevicePrefs(
            preferredInputDeviceId: inRaw != null && inRaw.isNotEmpty
                ? jsonDecode(inRaw) as String?
                : null,
            preferredOutputDeviceId: outRaw != null && outRaw.isNotEmpty
                ? jsonDecode(outRaw) as String?
                : null,
          );
        },
      );

  @override
  Future<Result<void, EchoError>> saveAudioDevicePrefs(
    AudioDevicePrefs prefs,
  ) =>
      _guard(
        '保存音频设备偏好失败',
        () async {
          await db.setSetting(
            audioPreferredInputKey,
            jsonEncode(prefs.preferredInputDeviceId),
          );
          await db.setSetting(
            audioPreferredOutputKey,
            jsonEncode(prefs.preferredOutputDeviceId),
          );
        },
      );

  @override
  Future<Result<void, EchoError>> saveThemeModeName(String modeName) => _guard(
        '保存主题模式失败',
        () => db.setSetting(themeModeKey, jsonEncode(modeName)),
      );

  @override
  Future<Result<String?, EchoError>> loadStyleId() => _guard(
        '读取界面风格失败',
        () async {
          final raw = await db.getSetting(styleIdKey);
          if (raw == null || raw.isEmpty) return null;
          return jsonDecode(raw) as String?;
        },
      );

  @override
  Future<Result<void, EchoError>> saveStyleId(String styleId) => _guard(
        '保存界面风格失败',
        () => db.setSetting(styleIdKey, jsonEncode(styleId)),
      );

  Future<Result<void, EchoError>> saveLocaleCode(String code) => _guard(
        '保存界面语言失败',
        () => db.setSetting(localeKey, jsonEncode(code)),
      );

  @override
  Future<Result<String, EchoError>> loadNativeLanguageCode() => _guard(
        '读取母语设置失败',
        () async {
          final raw = _decodeString(await db.getSetting(nativeLanguageKey));
          if (raw != null && raw.isNotEmpty) return raw;
          final legacyLocale = _decodeString(await db.getSetting(localeKey));
          if (legacyLocale == 'en') return 'en';
          return 'zh-Hans';
        },
      );

  @override
  Future<Result<void, EchoError>> saveNativeLanguageCode(String code) => _guard(
        '保存母语设置失败',
        () => db.setSetting(nativeLanguageKey, jsonEncode(code)),
      );

  @override
  Future<Result<bool, EchoError>> loadSubtitleAutoAlign() => _guard(
        '读取字幕自动对齐设置失败',
        () async {
          final raw = await db.getSetting(studySubtitleAutoAlignKey);
          return _decodeBool(raw) ?? true;
        },
      );

  @override
  Future<Result<void, EchoError>> saveSubtitleAutoAlign(bool enabled) => _guard(
        '保存字幕自动对齐设置失败',
        () => db.setSetting(studySubtitleAutoAlignKey, jsonEncode(enabled)),
      );

  @override
  Future<Result<DictationSfxSettings, EchoError>> loadDictationSfx() => _guard(
        '读取听写音效设置失败',
        () async {
          final raw = await db.getSetting(DictationSfxSettings.storageKey);
          if (raw == null || raw.isEmpty) return const DictationSfxSettings();
          try {
            final map = jsonDecode(raw) as Map<String, dynamic>;
            return DictationSfxSettings.fromJson(map);
          } catch (_) {
            return const DictationSfxSettings();
          }
        },
      );

  @override
  Future<Result<void, EchoError>> saveDictationSfx(
    DictationSfxSettings settings,
  ) =>
      _guard(
        '保存听写音效设置失败',
        () => db.setSetting(
          DictationSfxSettings.storageKey,
          jsonEncode(settings.toJson()),
        ),
      );

  @override
  Future<Result<bool, EchoError>> loadOnboardingCompleted() => _guard(
        '读取引导完成状态失败',
        () async {
          final raw = await db.getSetting(onboardingCompletedKey);
          if (raw == null || raw.isEmpty) return false;
          return jsonDecode(raw) as bool? ?? false;
        },
      );

  @override
  Future<Result<void, EchoError>> markOnboardingCompleted() => _guard(
        '保存引导完成状态失败',
        () => db.setSetting(onboardingCompletedKey, jsonEncode(true)),
      );

  @override
  Future<Result<CoverScraperSettings, EchoError>> loadCoverScraperSettings() =>
      _guard(
        '读取封面刮削设置失败',
        () async {
          final enabled =
              _decodeBool(await db.getSetting(coverScraperEnabledKey));
          final autoScrape =
              _decodeBool(await db.getSetting(coverAutoScrapeKey));
          return CoverScraperSettings(
            enabled: enabled ?? true,
            autoScrapeOnImport: autoScrape ?? true,
          );
        },
      );

  @override
  Future<Result<void, EchoError>> saveCoverScraperSettings(
    CoverScraperSettings settings,
  ) =>
      _guard(
        '保存封面刮削设置失败',
        () async {
          await db.setSetting(
            coverScraperEnabledKey,
            jsonEncode(settings.enabled),
          );
          await db.setSetting(
            coverAutoScrapeKey,
            jsonEncode(settings.autoScrapeOnImport),
          );
        },
      );

  @override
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

  @override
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

  @override
  Future<Result<List<DictationMediaOption>, EchoError>> loadMediaOptions(
    String languageCode,
  ) =>
      _guard(
        '读取听写媒体列表失败',
        () async {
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
                    langByMedia[m.id] == null ||
                    langByMedia[m.id] == languageCode,
              )
              .map((m) => DictationMediaOption(id: m.id, title: m.title))
              .toList(growable: false);
        },
      );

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
