import 'dart:convert';
import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

import 'src/echo_app.dart';
import 'src/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  final supportDir = await getApplicationSupportDirectory();
  if (!supportDir.existsSync()) {
    supportDir.createSync(recursive: true);
  }
  final dbFile = File(
    '${supportDir.path}${Platform.pathSeparator}echo_speak.sqlite',
  );
  final db = EchoDatabase.openFile(dbFile);
  final initial = await _hydrateStartupPrefs(db);

  runApp(
    ProviderScope(
      overrides: buildRootProviderOverrides(
        database: db,
        storageRoot: supportDir,
        initialThemeMode: initial.themeMode,
        initialStyleId: initial.styleId,
        initialLocale: initial.locale,
        initialCefrLevel: initial.cefrLevel,
        initialVocabPrefs: initial.vocabPrefs,
        initialSubtitleGatewayBaseUrl: initial.subtitleGatewayBaseUrl,
        onboardingCompleted: initial.onboardingCompleted,
      ),
      child: const EchoApp(),
    ),
  );
}

Future<
    ({
      ThemeMode themeMode,
      String styleId,
      Locale locale,
      CefrLevel cefrLevel,
      VocabRecognitionPrefs vocabPrefs,
      String subtitleGatewayBaseUrl,
      bool onboardingCompleted,
    })> _hydrateStartupPrefs(EchoDatabase db) async {
  var themeMode = ThemeMode.light;
  var styleId = EchoStyleRegistry.defaultStyleId;
  var locale = const Locale('zh');
  var cefrLevel = CefrLevel.b1;
  var vocabPrefs = const VocabRecognitionPrefs.defaults();
  var subtitleGatewayBaseUrl = '';
  var onboardingCompleted = false;

  try {
    final settingsRepo = SettingsRepository(db: db);
    final rawTheme = await db.getSetting(SettingsRepository.themeModeKey);
    if (rawTheme != null && rawTheme.isNotEmpty) {
      final name = jsonDecode(rawTheme) as String?;
      themeMode = switch (name) {
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.light,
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

    onboardingCompleted = await settingsRepo.loadOnboardingCompleted();
    subtitleGatewayBaseUrl = await settingsRepo.loadSubtitleGatewayBaseUrl();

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
    cefrLevel: cefrLevel,
    vocabPrefs: vocabPrefs,
    subtitleGatewayBaseUrl: subtitleGatewayBaseUrl,
    onboardingCompleted: onboardingCompleted,
  );
}
