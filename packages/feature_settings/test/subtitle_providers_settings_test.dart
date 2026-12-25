import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_settings_ports.dart';

void main() {
  group('Settings > Subtitles & Modular Providers (#44)', () {
    late FakeSettingsPort settingsPort;
    late FakeProviderCatalogPort catalog;

    setUp(() async {
      settingsPort = FakeSettingsPort();
      catalog = FakeProviderCatalogPort(seedDefaults: true);
    });

    Widget buildApp({ProviderHealthChecker? healthChecker}) {
      return ProviderScope(
        overrides: <Override>[
          ...buildBaseSettingsOverrides(
            settingsPort: settingsPort,
            catalogPort: catalog,
          ),
          if (healthChecker != null)
            settingsProviderHealthCheckerProvider
                .overrideWithValue(healthChecker),
        ],
        child: EchoDeviceClassScope(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.windows,
            formFactor: DeviceFormFactor.desktop,
            orientation: ScreenOrientation.landscape,
          ),
          child: MaterialApp(
            theme: ThemeData.light().copyWith(
              extensions: <ThemeExtension<dynamic>>[
                EchoStyleRegistry.cobaltLight,
              ],
            ),
            home: const Scaffold(body: SettingsView()),
          ),
        ),
      );
    }

    testWidgets(
      'navigates Settings -> Subtitles -> Subtitle Providers, adds keyless & keyed custom Echo providers, probes health, and deletes',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 960));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final probedIds = <String>[];
        await tester.pumpWidget(
          buildApp(
            healthChecker: (inst) async {
              probedIds.add(inst.instanceId);
              return const Ok<bool, EchoError>(true);
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('settings_nav_subtitles_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('通用字幕偏好'), findsOneWidget);
        expect(find.text('字幕供应商'), findsOneWidget);
        expect(find.text('智能翻译'), findsOneWidget);
        expect(find.text('AI 字幕模型'), findsOneWidget);

        await tester.tap(
          find.byKey(
            const ValueKey<String>('settings_nav_subtitle_providers_btn'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('OpenSubtitles'), findsOneWidget);
        expect(find.text('无需密钥'), findsNothing);
        expect(find.text('Assrt（射手字幕）'), findsOneWidget);
        expect(find.text('官方接口（需免费 Key）'), findsOneWidget);

        expect(
          find.byKey(
            const ValueKey<String>(
              'settings_provider_switch_official_sub_subdl',
            ),
          ),
          findsNothing,
        );
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(
                  const ValueKey<String>(
                    'settings_provider_test_official_sub_subdl',
                  ),
                ),
              )
              .onPressed,
          isNull,
        );
        expect(find.text('免费 Key · 50 次下载/天'), findsOneWidget);
        expect(find.text('免费 Key · 5 次下载/天'), findsOneWidget);
        expect(find.text('免费 Token · 20 次/分钟'), findsOneWidget);

        // Configuring SubDL Key unlocks switch without auto-enabling.
        await tester.tap(
          find.byKey(
            const ValueKey<String>(
              'settings_provider_config_official_sub_subdl',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byType(DropdownButtonFormField<ProviderSyncScope>),
          findsNothing,
        );
        expect(find.textContaining('subdl.com'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey<String>('settings_official_key_input')),
          'subdl-free-key-123',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_official_key_save_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            const ValueKey<String>(
              'settings_provider_switch_official_sub_subdl',
            ),
          ),
          findsOneWidget,
        );
        expect(catalog.instances['official_sub_subdl']!.enabled, isFalse);
        expect(find.textContaining('今日剩余 50/50 次'), findsOneWidget);
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(
                  const ValueKey<String>(
                    'settings_provider_test_official_sub_subdl',
                  ),
                ),
              )
              .onPressed,
          isNull,
        );

        // Toggle OpenSubtitles ON.
        await tester.tap(
          find.byKey(
            const ValueKey<String>('settings_provider_switch_builtin_sub_osv3'),
          ),
        );
        await tester.pumpAndSettle();
        expect(catalog.instances['builtin_sub_osv3']!.enabled, isTrue);

        // Add custom provider WITHOUT API key.
        final addBtn = find.byKey(
          const ValueKey<String>('settings_add_custom_sub_provider_btn'),
        );
        await tester.ensureVisible(addBtn);
        await tester.tap(addBtn);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('settings_custom_provider_name')),
          '我的开放网关',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('settings_custom_provider_url')),
          'https://open-sub.example.com',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_custom_provider_save')),
        );
        await tester.pumpAndSettle();

        final list1 = (await catalog
                .listByDomain(ServiceDomains.subtitleSearch))
            .valueOrNull!;
        final openInst = list1.firstWhere((e) => e.displayName == '我的开放网关');
        expect(openInst.enabled, isFalse);
        expect(openInst.hasCredential, isFalse);
        expect(openInst.baseUrl, 'https://open-sub.example.com');
        expect(find.textContaining('无鉴权'), findsOneWidget);
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(
                  ValueKey<String>(
                    'settings_provider_test_${openInst.instanceId}',
                  ),
                ),
              )
              .onPressed,
          isNull,
        );

        // Enable manually before probing.
        final openSwitch = find.byKey(
          ValueKey<String>('settings_provider_switch_${openInst.instanceId}'),
        );
        await tester.ensureVisible(openSwitch);
        await tester.tap(openSwitch);
        await tester.pumpAndSettle();
        expect(catalog.instances[openInst.instanceId]!.enabled, isTrue);

        final probeBtn = find.byKey(
          ValueKey<String>('settings_provider_test_${openInst.instanceId}'),
        );
        await tester.ensureVisible(probeBtn);
        await tester.tap(probeBtn);
        await tester.pumpAndSettle();
        expect(probedIds, contains(openInst.instanceId));
        expect(find.text('连通正常'), findsOneWidget);

        // Add custom provider WITH API key -> secret stored separately from config JSON.
        await tester.ensureVisible(addBtn);
        await tester.tap(addBtn);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('settings_custom_provider_name')),
          '私有加密网关',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('settings_custom_provider_url')),
          'https://priv-sub.example.com',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('settings_custom_provider_key')),
          'super-secret-bearer',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_custom_provider_save')),
        );
        await tester.pumpAndSettle();

        final list2 = (await catalog
                .listByDomain(ServiceDomains.subtitleSearch))
            .valueOrNull!;
        final privInst = list2.firstWhere((e) => e.displayName == '私有加密网关');
        expect(privInst.hasCredential, isTrue);
        expect(catalog.secrets[privInst.credentialRef], 'super-secret-bearer');
        expect(privInst.configJson, isNot(contains('super-secret-bearer')));

        // Delete open custom provider.
        final delBtn = find.byKey(
          ValueKey<String>('settings_provider_delete_${openInst.instanceId}'),
        );
        await tester.ensureVisible(delBtn);
        await tester.tap(delBtn);
        await tester.pumpAndSettle();
        expect(catalog.instances[openInst.instanceId], isNull);
      },
    );

    testWidgets(
      'adds OpenAI-compatible translation provider and retires legacy gateway card from AI models page',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 960));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(buildApp());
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
            const ValueKey<String>('settings_nav_translation_providers_btn'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('settings_add_openai_translate_btn')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('settings_custom_provider_name')),
          '本地 Ollama',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('settings_custom_provider_url')),
          'http://127.0.0.1:11434/v1',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('settings_custom_provider_model')),
          'qwen2.5',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_custom_provider_save')),
        );
        await tester.pumpAndSettle();

        final trans = (await catalog
                .listByDomain(ServiceDomains.subtitleTranslation))
            .valueOrNull!;
        expect(trans.length, 1);
        expect(trans.first.enabled, isFalse);
        expect(trans.first.model, 'qwen2.5');
        expect(trans.first.hasCredential, isFalse);

        expect(
          find.byKey(
            ValueKey<String>(
              'settings_provider_config_${trans.first.instanceId}',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(
            ValueKey<String>(
              'settings_provider_edit_${trans.first.instanceId}',
            ),
          ),
          findsOneWidget,
        );

        // Saving a Key on translation row does NOT auto-enable it.
        await tester.tap(
          find.byKey(
            ValueKey<String>(
              'settings_provider_config_${trans.first.instanceId}',
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('settings_official_key_input')),
          'sk-ollama-optional',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_official_key_save_btn')),
        );
        await tester.pumpAndSettle();
        final reloaded = catalog.instances[trans.first.instanceId]!;
        expect(reloaded.hasCredential, isTrue);
        expect(reloaded.enabled, isFalse);
        expect(find.text('修改 Key'), findsOneWidget);
      },
    );
  });
}
