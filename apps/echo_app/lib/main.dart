import 'dart:convert';
import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

import 'src/device_identity_source.dart';
import 'src/echo_app.dart';
import 'src/providers.dart';

const String _kCoreEnDictAssetPath = 'assets/dict/en_core_dict.sqlite';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  final hostOs = detectHostOperatingSystem();
  final hostFormFactor = await resolveHostDeviceFormFactor(osOverride: hostOs);
  final debugDeviceOverride = initialDebugDeviceOverrideFromEnvironment();

  final supportDir = await getApplicationSupportDirectory();
  if (!supportDir.existsSync()) {
    supportDir.createSync(recursive: true);
  }
  final dbFile = File(
    '${supportDir.path}${Platform.pathSeparator}echo_speak.sqlite',
  );
  final db = EchoDatabase.openFile(dbFile);
  await ServiceProviderStore(db: db).ensureSeededAndMigrated();
  await _cleanupLegacyDemoIfUnused(db);
  final coreDict = await _loadBundledEnDictionary(supportDir);
  final initial = await _hydrateStartupPrefs(db);

  runApp(
    ProviderScope(
      overrides: buildRootProviderOverrides(
        database: db,
        storageRoot: supportDir,
        coreEnDictionary: coreDict,
        hostOs: hostOs,
        hostFormFactor: hostFormFactor,
        initialDebugDeviceOverride: debugDeviceOverride,
        initialThemeMode: initial.themeMode,
        initialStyleId: initial.styleId,
        initialLocale: initial.locale,
        initialNativeLanguageCode: initial.nativeLanguageCode,
        initialDictationSfx: initial.dictationSfx,
        initialCefrLevel: initial.cefrLevel,
        initialVocabPrefs: initial.vocabPrefs,
        initialSubtitleGatewayBaseUrl: initial.subtitleGatewayBaseUrl,
        initialCoverScraperSettings: initial.coverScraperSettings,
        initialStudyPlayback: initial.studyPlayback,
        onboardingCompleted: initial.onboardingCompleted,
        seedBundledDemo: false,
      ),
      child: const EchoApp(),
    ),
  );
}

Future<CoreEnDictionary> _loadBundledEnDictionary(Directory supportDir) async {
  try {
    final dictFile = File(
      '${supportDir.path}${Platform.pathSeparator}en_core_dict.sqlite',
    );
    final data = await rootBundle.load(_kCoreEnDictAssetPath);
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    if (!dictFile.existsSync() || dictFile.lengthSync() != bytes.length) {
      await dictFile.writeAsBytes(bytes, flush: true);
    }
    return CoreEnDictionary.openFile(dictFile.path);
  } catch (_) {
    // Graceful fallback so startup never fails if asset extraction fails.
    return CoreEnDictionary.inMemory();
  }
}

/// Removes the legacy bundled `Sprite Fright` demo row on startup when it has
/// zero dependent clips or flashcards so only real user media is displayed.
Future<void> _cleanupLegacyDemoIfUnused(EchoDatabase db) async {
  try {
    const demoId = DemoSeeder.demoMediaId;
    final existing = await (db.select(db.mediaItems)
          ..where((t) => t.id.equals(demoId)))
        .getSingleOrNull();
    if (existing == null) return;

    final clipCount = await (db.select(db.clips)
          ..where((t) => t.mediaId.equals(demoId)))
        .get();
    final cardCount = await (db.select(db.flashcards)
          ..where((t) => t.mediaId.equals(demoId)))
        .get();
    if (clipCount.isNotEmpty || cardCount.isNotEmpty) return;

    await db.transaction(() async {
      await db.deleteSubtitleFtsForMedia(demoId);
      await (db.delete(db.mediaItems)..where((t) => t.id.equals(demoId))).go();
    });
    await db.setSetting(DemoSeeder.demoSeededSettingKey, 'true');
  } catch (_) {
    // Cleanup is best-effort and must never block app startup.
  }
}

Future<
    ({
      ThemeMode themeMode,
      String styleId,
      Locale locale,
      String nativeLanguageCode,
      DictationSfxSettings dictationSfx,
      CefrLevel cefrLevel,
      VocabRecognitionPrefs vocabPrefs,
      String subtitleGatewayBaseUrl,
      CoverScraperSettings coverScraperSettings,
      StudyPlaybackSettings studyPlayback,
      bool onboardingCompleted,
    })> _hydrateStartupPrefs(EchoDatabase db) async {
  var themeMode = ThemeMode.system;
  var styleId = EchoStyleRegistry.defaultStyleId;
  var locale = const Locale('zh');
  var nativeLanguageCode = 'zh-Hans';
  var dictationSfx = const DictationSfxSettings();
  var cefrLevel = CefrLevel.b1;
  var vocabPrefs = const VocabRecognitionPrefs.defaults();
  var subtitleGatewayBaseUrl = '';
  var coverScraperSettings = const CoverScraperSettings();
  var studyPlayback = const StudyPlaybackSettings();
  var onboardingCompleted = false;

  try {
    final settingsRepo = SettingsRepository(db: db);
    final rawTheme = await db.getSetting(SettingsRepository.themeModeKey);
    if (rawTheme != null && rawTheme.isNotEmpty) {
      final name = jsonDecode(rawTheme) as String?;
      themeMode = switch (name) {
        'dark' => ThemeMode.dark,
        'light' => ThemeMode.light,
        _ => ThemeMode.system,
      };
    }

    final savedStyle = await settingsRepo.loadStyleId();
    if (savedStyle != null && savedStyle.isNotEmpty) {
      styleId = savedStyle;
    }

    final rawLocale = await db.getSetting(SettingsRepository.localeKey);
    if (rawLocale != null && rawLocale.isNotEmpty) {
      final code = jsonDecode(rawLocale) as String?;
      if (code == 'en' || code == 'zh') {
        locale = Locale(code!);
      }
    }

    nativeLanguageCode = await settingsRepo.loadNativeLanguageCode();
    dictationSfx = await settingsRepo.loadDictationSfx();
    onboardingCompleted = await settingsRepo.loadOnboardingCompleted();
    subtitleGatewayBaseUrl = await settingsRepo.loadSubtitleGatewayBaseUrl();
    coverScraperSettings = await settingsRepo.loadCoverScraperSettings();
    studyPlayback = await settingsRepo.loadStudyPlaybackSettings();

    final profileSvc = LanguageProfileService(db: db);
    final profileRes = await profileSvc.loadProfile('en');
    profileRes.fold(
      onOk: (profile) => cefrLevel = CefrLevel.parse(profile.cefrLevel),
      onErr: (_) {},
    );
    final vocabRes = await profileSvc.loadRecognitionPrefs('en');
    vocabRes.fold(
      onOk: (prefs) => vocabPrefs = prefs,
      onErr: (_) {},
    );
  } catch (_) {
    // Fall back gracefully to defaults if settings have not been seeded yet.
  }

  return (
    themeMode: themeMode,
    styleId: styleId,
    locale: locale,
    nativeLanguageCode: nativeLanguageCode,
    dictationSfx: dictationSfx,
    cefrLevel: cefrLevel,
    vocabPrefs: vocabPrefs,
    subtitleGatewayBaseUrl: subtitleGatewayBaseUrl,
    coverScraperSettings: coverScraperSettings,
    studyPlayback: studyPlayback,
    onboardingCompleted: onboardingCompleted,
  );
}
