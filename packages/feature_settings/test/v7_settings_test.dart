import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory tempDir;
  late EchoDatabase db;
  late DomainEventBus eventBus;
  late EchoLogger logger;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('echo_v7_settings_test_');
    db = EchoDatabase.inMemory();
    eventBus = DomainEventBus();
    logger = EchoLogger(logDirectory: Directory('${tempDir.path}/logs'));
  });

  tearDown(() async {
    await logger.dispose();
    await eventBus.dispose();
    await db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  testWidgets(
      'V7 settings default to ThemeMode.system, confirm cache cleanup, embed CEFR ladder, and configure 6 SFX sets',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final cacheFile = File('${tempDir.path}/TempCache/stale.tmp');
    cacheFile.parent.createSync(recursive: true);
    cacheFile.writeAsBytesSync(List<int>.filled(1024, 3));

    final playedSfx = <({String assetPath, int volume})>[];
    late ProviderContainer container;
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          settingsDatabaseProvider.overrideWithValue(db),
          settingsEventBusProvider.overrideWithValue(eventBus),
          settingsLoggerProvider.overrideWithValue(logger),
          settingsStorageRootProvider.overrideWithValue(tempDir),
          settingsPlaySfxAssetProvider.overrideWithValue(
            (assetPath, volume) async {
              playedSfx.add((assetPath: assetPath, volume: volume));
            },
          ),
        ],
        child: Builder(
          builder: (ctx) {
            container = ProviderScope.containerOf(ctx);
            return EchoDeviceClassScope(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.windows,
                formFactor: DeviceFormFactor.desktop,
                orientation: ScreenOrientation.landscape,
              ),
              child: MaterialApp(
                theme: buildEchoTheme(tokens, Brightness.light),
                home: const Scaffold(body: SettingsView()),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Default ThemeMode is system.
    expect(container.read(settingsThemeModeProvider), ThemeMode.system);

    // Inline native language dropdown exists on root Settings.
    expect(
      find.byKey(const ValueKey<String>('settings_native_lang_dropdown')),
      findsOneWidget,
    );

    // Cache cleanup requires explicit modal confirmation; cancel keeps file.
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('settings_clean_cache_btn')),
    );
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_clean_cache_btn')));
    await tester.pumpAndSettle();
    expect(find.text('清理本地缓存'), findsOneWidget);
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_clean_cache_cancel')));
    await tester.pumpAndSettle();
    expect(cacheFile.existsSync(), isTrue);

    // Navigate to Languages -> verify embedded CEFR ladder, read-only inactive badge,
    // single confirmation dialog, and Japanese starting level N5.
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('settings_nav_langs_btn')),
    );
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_nav_langs_btn')));
    await tester.pumpAndSettle();
    expect(find.byType(EchoCefrLadderCard), findsOneWidget);
    // Inactive badge tap is read-only and does NOT switch.
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_lang_level_ja')));
    await tester.pumpAndSettle();
    expect(find.text('切换学习语言？'), findsNothing);
    expect(container.read(settingsActiveLanguageProvider), 'en');
    // Tapping inactive row opens single confirmation dialog (no level picker).
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_lang_row_ja')));
    await tester.pumpAndSettle();
    expect(find.text('切换学习语言？'), findsOneWidget);
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_switch_lang_confirm')));
    await tester.pumpAndSettle();
    expect(container.read(settingsActiveLanguageProvider), 'ja');
    expect(find.text('N5'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey<String>('settings_back_btn')));
    await tester.pumpAndSettle();

    // Navigate to Dictation -> SFX Config (6 sets).
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_nav_dictation_btn')));
    await tester.pumpAndSettle();
    await tester.tap(
        find.byKey(const ValueKey<String>('settings_nav_dictation_sfx_btn')));
    await tester.pumpAndSettle();

    for (final id in const <String>['01', '02', '03', '04', '05', '06']) {
      expect(find.byKey(ValueKey<String>('settings_sfx_card_$id')),
          findsOneWidget);
    }
    expect(
      find.byKey(const ValueKey<String>('settings_sfx_correct_dropdown')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('settings_sfx_delete_dropdown')),
      findsOneWidget,
    );
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_sfx_card_02')));
    await tester.pump(const Duration(milliseconds: 260));
    expect(container.read(settingsDictationSfxProvider).keySfxId, '02');
    expect(container.read(settingsDictationSfxProvider).errorSfxId, '02');
    expect(container.read(settingsDictationSfxProvider).correctSfxId, '02');
    expect(container.read(settingsDictationSfxProvider).deleteSfxId, '02');
    expect(
      playedSfx.any((e) => e.assetPath == 'assets/sfx/02/Key_02_Wood.wav'),
      isTrue,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
