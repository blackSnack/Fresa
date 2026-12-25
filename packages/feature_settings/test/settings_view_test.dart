import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_settings_ports.dart';

void main() {
  late FakeSettingsPort settingsPort;
  late FakeMaintenancePort maintenancePort;
  late FakeProviderCatalogPort catalogPort;
  late DomainEventBus eventBus;

  setUp(() {
    settingsPort = FakeSettingsPort(
      mediaOptionsByLang: const <String, List<DictationMediaOption>>{
        'en': <DictationMediaOption>[
          DictationMediaOption(id: 'm1', title: 'Sprite Fright EN'),
        ],
      },
    );
    maintenancePort = FakeMaintenancePort(
      tempCacheBytes: 5,
      persistentAssetBytes: 4096,
      orphanBlobCount: 1,
    );
    catalogPort = FakeProviderCatalogPort(seedDefaults: true);
    eventBus = DomainEventBus();
  });

  tearDown(() async {
    await eventBus.dispose();
  });

  Widget wrapSettingsApp({
    Widget? child,
    SettingsLogExporter? logExporter,
    void Function(ProviderContainer)? onContainer,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: <Override>[
        ...buildBaseSettingsOverrides(
          settingsPort: settingsPort,
          maintenancePort: maintenancePort,
          catalogPort: catalogPort,
          eventBus: eventBus,
          logExporter: logExporter,
        ),
      ],
      child: Builder(
        builder: (ctx) {
          onContainer?.call(ProviderScope.containerOf(ctx));
          return EchoDeviceClassScope(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.windows,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
            child: MaterialApp(
              theme: buildEchoTheme(tokens, Brightness.light),
              home: Scaffold(body: child ?? const ProfileTabView()),
            ),
          );
        },
      ),
    );
  }

  group('ProfileHomeView & SettingsView (#16)', () {
    testWidgets(
      'ProfileHomeView renders Relay card (zero schema jargon), copies app id, and invokes log exporter',
      (tester) async {
        String? copiedClipboard;
        var exportCalls = 0;

        await tester.pumpWidget(
          wrapSettingsApp(
            logExporter: () async {
              exportCalls++;
              return const Ok<String, EchoError>('/virtual/logs/echo.log.gz');
            },
          ),
        );
        await tester.pumpAndSettle();

        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedClipboard = (call.arguments as Map)['text'] as String?;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );

        expect(
          find.byKey(const ValueKey<String>('profile_relay_tile')),
          findsOneWidget,
        );
        expect(find.textContaining('sync_ops'), findsNothing);

        await tester
            .tap(find.byKey(const ValueKey<String>('profile_relay_tile')));
        await tester.pumpAndSettle();
        expect(find.text('Relay 跨端配对'), findsOneWidget);
        expect(find.textContaining('sync_ops'), findsNothing);
        await tester
            .tap(find.byKey(const ValueKey<String>('relay_close_btn')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('profile_app_id_tile')),
        );
        await tester
            .tap(find.byKey(const ValueKey<String>('profile_app_id_tile')));
        await tester.pumpAndSettle();
        expect(copiedClipboard, 'fake-install-id');

        // Advance past the copy SnackBar so the export SnackBar becomes visible.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('profile_export_logs_btn')),
        );
        await tester
            .tap(find.byKey(const ValueKey<String>('profile_export_logs_btn')));
        await tester.pumpAndSettle();
        expect(exportCalls, 1);
        expect(
          find.text('已导出脱敏诊断日志：/virtual/logs/echo.log.gz'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'SettingsView 6-level CEFR picker updates port, appearance, dictation config & cleans cache via port',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        late ProviderContainer container;
        await tester.pumpWidget(
          wrapSettingsApp(
            child: const ProfileTabView(initialShowSettings: true),
            onContainer: (c) => container = c,
          ),
        );
        await tester.pumpAndSettle();

        // Auto-add to flashcards defaults OFF.
        final autoAddSwitch = tester.widget<SwitchListTile>(
          find.byKey(const ValueKey<String>('settings_vocab_autoadd_switch')),
        );
        expect(autoAddSwitch.value, isFalse);

        // Navigate into layered language view and choose B2.
        await tester
            .tap(find.byKey(const ValueKey<String>('settings_nav_langs_btn')));
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('settings_lang_level_en')));
        await tester.pumpAndSettle();
        for (final lvl in const <String>['A1', 'A2', 'B1', 'B2', 'C1', 'C2']) {
          expect(
            find.byKey(ValueKey<String>('settings_cefr_$lvl')),
            findsOneWidget,
          );
        }
        await tester
            .tap(find.byKey(const ValueKey<String>('settings_cefr_B2')));
        await tester.pumpAndSettle();
        expect(settingsPort.levels['en'], 'B2');
        await tester
            .tap(find.byKey(const ValueKey<String>('settings_back_btn')));
        await tester.pumpAndSettle();

        // Switch appearance to dark.
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_nav_appearance_btn')),
        );
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('settings_theme_dark')));
        await tester.pumpAndSettle();
        expect(container.read(settingsThemeModeProvider), ThemeMode.dark);
        expect(settingsPort.themeModeName, 'dark');
        await tester
            .tap(find.byKey(const ValueKey<String>('settings_back_btn')));
        await tester.pumpAndSettle();

        // Dictation deck config: batch 20 & exclude m1.
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_nav_dictation_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_dictation_batch_20')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('settings_dictation_media_m1')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_dictation_media_m1')),
        );
        await tester.pumpAndSettle();

        final savedCfg = settingsPort.dictationConfigs['en']!;
        expect(savedCfg.batchSize, 20);
        expect(savedCfg.excludedMediaIds, <String>['m1']);
        await tester
            .tap(find.byKey(const ValueKey<String>('settings_back_btn')));
        await tester.pumpAndSettle();

        // Clean cache via confirmation modal.
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('settings_clean_cache_btn')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_clean_cache_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('清理本地缓存'), findsOneWidget);
        expect(maintenancePort.cleanCalls, 0);
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_clean_cache_confirm')),
        );
        await tester.pumpAndSettle();
        expect(maintenancePort.cleanCalls, 1);
        expect(maintenancePort.tempCacheBytes, 0);
        expect(maintenancePort.orphanBlobCount, 0);
      },
    );

    testWidgets(
      'SettingsView selects Kyoto Paper & Braun Acoustic style presets and persists styleId (#19)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        late ProviderContainer container;
        await tester.pumpWidget(
          wrapSettingsApp(
            child: const ProfileTabView(initialShowSettings: true),
            onContainer: (c) => container = c,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('settings_nav_appearance_btn')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('settings_style_kyoto')),
        );
        await tester
            .tap(find.byKey(const ValueKey<String>('settings_style_kyoto')));
        await tester.pumpAndSettle();
        expect(
          container.read(settingsStyleIdProvider),
          EchoStyleRegistry.kyotoStyleId,
        );
        expect(settingsPort.styleId, 'kyoto');

        await tester
            .tap(find.byKey(const ValueKey<String>('settings_style_braun')));
        await tester.pumpAndSettle();
        expect(
          container.read(settingsStyleIdProvider),
          EchoStyleRegistry.braunStyleId,
        );
        expect(settingsPort.styleId, 'braun');
      },
    );

    testWidgets(
      'OnboardingFlowView 3-step flow updates CEFR, toggles live vocab preview (auto-add OFF), and completes (#20)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 860));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var finishCount = 0;
        await tester.pumpWidget(
          wrapSettingsApp(
            child: OnboardingFlowView(onFinished: () => finishCount++),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('选择学习语言与水平'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('onboarding_progress_0')),
          findsOneWidget,
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('onboarding_cefr_B2')),
        );
        await tester
            .tap(find.byKey(const ValueKey<String>('onboarding_cefr_B2')));
        await tester.pumpAndSettle();
        expect(settingsPort.levels['en'], 'B2');

        await tester
            .tap(find.byKey(const ValueKey<String>('onboarding_next_btn')));
        await tester.pumpAndSettle();

        expect(find.text('生词识别预览'), findsOneWidget);
        final preview =
            find.byKey(const ValueKey<String>('onboarding_live_preview'));
        expect(preview, findsOneWidget);
        final autoAdd = tester.widget<SwitchListTile>(
          find.byKey(const ValueKey<String>('onboarding_vocab_autoadd_switch')),
        );
        expect(autoAdd.value, isFalse);

        expect(
          find.descendant(
            of: preview,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is RichText &&
                  widget.text.toPlainText().contains('to take on board'),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: preview,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is RichText &&
                  widget.text.toPlainText().contains('cartographer'),
            ),
          ),
          findsOneWidget,
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('onboarding_vocab_blind_switch')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('onboarding_vocab_blind_switch')),
        );
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('onboarding_next_btn')));
        await tester.pumpAndSettle();

        expect(find.text('核心能力速览'), findsOneWidget);
        await tester
            .tap(find.byKey(const ValueKey<String>('onboarding_finish_btn')));
        await tester.pumpAndSettle();
        expect(finishCount, 1);
        expect(settingsPort.onboardingCompleted, isTrue);
      },
    );

    testWidgets(
      'SettingsView hides legacy gateway card and shows built-in subtitle providers (#149)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          wrapSettingsApp(
            child: const ProfileTabView(initialShowSettings: true),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('settings_nav_subtitles_btn')),
        );
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('settings_nav_models_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('settings_gateway_card')),
          findsNothing,
        );
        await tester.tap(
          find.byKey(
            const ValueKey<String>('settings_nav_subtitle_providers_btn'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('OpenSubtitles'), findsOneWidget);
      },
    );

    testWidgets(
      'SettingsView moves cover scraper to dedicated 刮削器 subpage with provider list and reorderable 首选刮削源',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          wrapSettingsApp(
            child: const ProfileTabView(initialShowSettings: true),
          ),
        );
        await tester.pumpAndSettle();

        final scraperNav =
            find.byKey(const ValueKey<String>('settings_nav_scraper_btn'));
        expect(scraperNav, findsOneWidget);
        await tester.ensureVisible(scraperNav);
        await tester.tap(scraperNav);
        await tester.pumpAndSettle();

        expect(find.text('刮削器'), findsOneWidget);
        expect(find.text('首选刮削源'), findsOneWidget);
        expect(find.text('自动推荐'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('settings_cover_scraper_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('settings_tmdb_key_btn')),
          findsNothing,
        );
        expect(
          find.byKey(
            const ValueKey<String>(
              'settings_cover_preferred_builtin_cover_tmdb',
            ),
          ),
          findsNothing,
        );
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(
                  const ValueKey<String>(
                    'settings_cover_test_builtin_cover_tmdb',
                  ),
                ),
              )
              .onPressed,
          isNull,
        );

        final moveUpItunes = find.byKey(
          const ValueKey<String>('settings_cover_move_up_builtin_cover_itunes'),
        );
        await tester.ensureVisible(moveUpItunes);
        await tester.tap(moveUpItunes);
        await tester.pumpAndSettle();

        final coverProviders = (await catalogPort
                .listByDomain(ServiceDomains.coverScraper))
            .valueOrNull!;
        expect(coverProviders.first.instanceId, 'builtin_cover_itunes');
        expect(
          find.byKey(
            const ValueKey<String>(
              'settings_cover_preferred_badge_builtin_cover_itunes',
            ),
          ),
          findsOneWidget,
        );

        await tester
            .tap(find.byKey(const ValueKey<String>('settings_back_btn')));
        await tester.pumpAndSettle();
        expect(find.text('iTunes ›'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('settings_nav_subtitles_btn')),
        );
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('settings_nav_models_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('settings_cover_scraper_card')),
          findsNothing,
        );
      },
    );
  });
}
