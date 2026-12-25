import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_settings_ports.dart';

void main() {
  Widget wrapWithPorts({
    required FakeSettingsPort port,
    required Widget child,
    LanguagePackRegistry? registry,
    String initialLanguage = 'en',
    CefrLevel initialCefr = CefrLevel.a1,
    Map<String, String> mirrors = const <String, String>{},
    StudyLanguageSwitchCallback? onSwitchLanguage,
    ValueChanged<Locale>? onLocaleChanged,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: <Override>[
        ...buildBaseSettingsOverrides(
          settingsPort: port,
          registry: registry,
        ),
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
    final port = FakeSettingsPort();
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
              levelLabel: LanguagePackRegistry.defaults()
                  .requireByCode(code)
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
      find.byKey(
        const ValueKey<String>('settings_lang_semantic_unavailable_notice'),
      ),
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
    expect(find.byType(EchoCefrLadderCard), findsOneWidget);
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
      'Synthetic 6th language pack (fr) renders row, switches seamlessly, uses starting level A1, and shows semantic-unavailable notice',
      (tester) async {
    final extendedRegistry =
        LanguagePackRegistry.defaults().withPack(syntheticFrenchPack);
    final port = FakeSettingsPort(registry: extendedRegistry);

    await tester.pumpWidget(
      wrapWithPorts(
        port: port,
        registry: extendedRegistry,
        initialLanguage: 'en',
        initialCefr: CefrLevel.b1,
        child: const SettingsView(),
      ),
    );
    await tester.pumpAndSettle();

    await tester
        .tap(find.byKey(const ValueKey<String>('settings_nav_langs_btn')));
    await tester.pumpAndSettle();

    final frRow = find.byKey(const ValueKey<String>('settings_lang_row_fr'));
    expect(frRow, findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('settings_lang_level_fr')),
        matching: find.text('A1'),
      ),
      findsOneWidget,
    );

    // Switch to synthetic 6th pack `fr`.
    await tester.ensureVisible(frRow);
    await tester.tap(frRow);
    await tester.pumpAndSettle();
    expect(find.text('切换学习语言？'), findsOneWidget);
    expect(find.textContaining('法语'), findsWidgets);
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_switch_lang_confirm')));
    await tester.pumpAndSettle();

    expect(find.text('法语 · 等级阶梯'), findsOneWidget);
    expect(
      find.byKey(
        const ValueKey<String>('settings_lang_semantic_unavailable_notice'),
      ),
      findsOneWidget,
    );
    expect(
      find.text(syntheticFrenchPack.semanticUnavailableNoticeZh),
      findsOneWidget,
    );

    // Opening level picker for active `fr` uses its registered display name.
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_lang_level_fr')));
    await tester.pumpAndSettle();
    expect(find.text('法语 · 选择等级'), findsOneWidget);
  });

  testWidgets(
      'OnboardingFlowView renders synthetic 6th language pack (fr) with semantic-unavailable notice',
      (tester) async {
    final extendedRegistry =
        LanguagePackRegistry.defaults().withPack(syntheticFrenchPack);
    final port = FakeSettingsPort(registry: extendedRegistry);

    await tester.pumpWidget(
      wrapWithPorts(
        port: port,
        registry: extendedRegistry,
        initialLanguage: 'fr',
        initialCefr: CefrLevel.a1,
        child: OnboardingFlowView(onFinished: () {}),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('法语'), findsOneWidget);
    expect(find.text('法语 · 等级阶梯'), findsOneWidget);
    expect(
      find.byKey(
        const ValueKey<String>('onboarding_semantic_unavailable_notice'),
      ),
      findsOneWidget,
    );
    expect(
      find.text(syntheticFrenchPack.semanticUnavailableNoticeZh),
      findsOneWidget,
    );
  });

  testWidgets(
      'Native language stays decoupled from UI locale, cache cleanup copy cites shared downloads, general prefs sit above 3 tabs, and ASR models are static unavailable',
      (tester) async {
    final port = FakeSettingsPort();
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

    await tester
        .tap(find.byKey(const ValueKey<String>('settings_native_lang_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();
    expect(port.nativeLanguage, 'en');
    expect(localeUpdates, isEmpty);

    final cleanBtn =
        find.byKey(const ValueKey<String>('settings_clean_cache_btn'));
    await tester.ensureVisible(cleanBtn);
    await tester.tap(cleanBtn);
    await tester.pumpAndSettle();
    expect(find.textContaining('不影响其他学习语库正在引用的下载'), findsOneWidget);
    await tester
        .tap(find.byKey(const ValueKey<String>('settings_clean_cache_cancel')));
    await tester.pumpAndSettle();

    await tester
        .tap(find.byKey(const ValueKey<String>('settings_nav_subtitles_btn')));
    await tester.pumpAndSettle();
    final generalRect = tester.getRect(
      find.byKey(const ValueKey<String>('settings_subtitles_general_prefs')),
    );
    final tabRect = tester.getRect(
      find.byKey(const ValueKey<String>('settings_nav_subtitle_providers_btn')),
    );
    expect(generalRect.bottom, lessThan(tabRect.top));

    await tester.tap(
      find.byKey(const ValueKey<String>('settings_subtitle_auto_align_switch')),
    );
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
    final port = FakeSettingsPort();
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
      find.byKey(
        const ValueKey<String>('onboarding_semantic_unavailable_notice'),
      ),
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

  test('required port placeholders throw UnboundPortError when not overridden',
      () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      () => container.read(settingsPortProvider),
      throwsA(isA<UnboundPortError>()),
    );
    expect(
      () => container.read(settingsStorageMaintenancePortProvider),
      throwsA(isA<UnboundPortError>()),
    );
    expect(
      () => container.read(settingsProviderCatalogPortProvider),
      throwsA(isA<UnboundPortError>()),
    );
    expect(
      () => container.read(settingsEventBusProvider),
      throwsA(isA<UnboundPortError>()),
    );
    expect(
      () => container.read(settingsLoggerProvider),
      throwsA(isA<UnboundPortError>()),
    );
    expect(
      () => container.read(settingsAudioSessionBridgeProvider),
      throwsA(isA<UnboundPortError>()),
    );
    expect(
      () => container.read(settingsAudioFocusCoordinatorProvider),
      throwsA(isA<UnboundPortError>()),
    );
    expect(
      () => container.read(settingsShadowAudioRecorderProvider),
      throwsA(isA<UnboundPortError>()),
    );
    expect(
      () => container.read(settingsLanguagePackSummariesProvider),
      throwsA(isA<UnboundPortError>()),
    );
  });
}
