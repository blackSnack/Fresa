import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_settings_ports.dart';

typedef _Preset = ({
  String name,
  DeviceClass deviceClass,
  Size size,
  bool expectBottomSheet,
});

const List<_Preset> _presets = <_Preset>[
  (
    name: 'iPhone portrait 390x844',
    deviceClass: DeviceClass(
      os: HostOperatingSystem.ios,
      formFactor: DeviceFormFactor.phone,
      orientation: ScreenOrientation.portrait,
    ),
    size: Size(390, 844),
    expectBottomSheet: true,
  ),
  (
    name: 'iPad Slide Over 375x1024',
    deviceClass: DeviceClass(
      os: HostOperatingSystem.ios,
      formFactor: DeviceFormFactor.tablet,
      orientation: ScreenOrientation.portrait,
    ),
    size: Size(375, 1024),
    expectBottomSheet: false,
  ),
  (
    name: 'Desktop 1280x800',
    deviceClass: DeviceClass(
      os: HostOperatingSystem.windows,
      formFactor: DeviceFormFactor.desktop,
      orientation: ScreenOrientation.landscape,
    ),
    size: Size(1280, 800),
    expectBottomSheet: false,
  ),
];

void main() {
  late FakeSettingsPort settingsPort;
  late FakeProviderCatalogPort catalogPort;
  late FakeMaintenancePort maintenancePort;
  late DomainEventBus eventBus;

  setUp(() {
    settingsPort = FakeSettingsPort();
    catalogPort = FakeProviderCatalogPort(seedDefaults: true);
    maintenancePort = FakeMaintenancePort(
      tempCacheBytes: 0,
      persistentAssetBytes: 0,
      orphanBlobCount: 0,
    );
    eventBus = DomainEventBus();
  });

  tearDown(() async {
    await eventBus.dispose();
  });

  Widget buildHarness({
    required Widget child,
    required DeviceClass deviceClass,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: <Override>[
        ...buildBaseSettingsOverrides(
          settingsPort: settingsPort,
          catalogPort: catalogPort,
          maintenancePort: maintenancePort,
          eventBus: eventBus,
        ),
      ],
      child: EchoDeviceClassScope(
        deviceClass: deviceClass,
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: Scaffold(body: child),
        ),
      ),
    );
  }

  void expectModalMatchesDevice(
    WidgetTester tester,
    Finder anchorFinder,
    _Preset preset,
  ) {
    expect(anchorFinder, findsOneWidget);
    final route = ModalRoute.of(tester.element(anchorFinder));
    expect(route, isNotNull);
    if (preset.expectBottomSheet) {
      expect(find.byType(Dialog), findsNothing);
      expect(route, isA<ModalBottomSheetRoute<dynamic>>());
      final sheetContainer = find
          .ancestor(
            of: anchorFinder,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration! as BoxDecoration).borderRadius
                      is BorderRadius &&
                  ((w.decoration! as BoxDecoration).borderRadius!
                              as BorderRadius)
                          .topLeft
                          .y >
                      0 &&
                  ((w.decoration! as BoxDecoration).borderRadius!
                              as BorderRadius)
                          .bottomLeft
                          .y ==
                      0,
            ),
          )
          .first;
      final sheetRect = tester.getRect(sheetContainer);
      expect(sheetRect.bottom, closeTo(preset.size.height, 0.5));
      expect(sheetRect.left, closeTo(0.0, 0.5));
      expect(sheetRect.right, closeTo(preset.size.width, 0.5));
      expect(sheetRect.top, greaterThan(0.0));
    } else {
      expect(find.byType(Dialog), findsOneWidget);
      expect(route, isNot(isA<ModalBottomSheetRoute<dynamic>>()));
      final rect = tester.getRect(find.byType(Dialog));
      expect((rect.center.dy - preset.size.height / 2).abs(), lessThan(48.0));
    }
  }

  group('feature_settings modal DeviceClass contract (#143)', () {
    for (final preset in _presets) {
      testWidgets(
          'CoverScraper key modal follows DeviceClass (${preset.name})',
          (tester) async {
        await tester.binding.setSurfaceSize(preset.size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildHarness(
            deviceClass: preset.deviceClass,
            child: const SettingsView(),
          ),
        );
        await tester.pumpAndSettle();

        final scraperNav =
            find.byKey(const ValueKey<String>('settings_nav_scraper_btn'));
        await tester.ensureVisible(scraperNav);
        await tester.tap(scraperNav);
        await tester.pumpAndSettle();

        final keyBtn = find.byKey(
          const ValueKey<String>('settings_cover_key_builtin_cover_tmdb'),
        );
        await tester.ensureVisible(keyBtn);
        await tester.tap(keyBtn);
        await tester.pumpAndSettle();

        expectModalMatchesDevice(
          tester,
          find.byKey(const ValueKey<String>('settings_cover_key_input')),
          preset,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          'ProfileHomeView Relay pairing modal follows DeviceClass (${preset.name})',
          (tester) async {
        await tester.binding.setSurfaceSize(preset.size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildHarness(
            deviceClass: preset.deviceClass,
            child: ProfileHomeView(onOpenSettings: () {}),
          ),
        );
        await tester.pumpAndSettle();

        final relayTile =
            find.byKey(const ValueKey<String>('profile_relay_tile'));
        await tester.ensureVisible(relayTile);
        await tester.tap(relayTile);
        await tester.pumpAndSettle();

        expectModalMatchesDevice(
          tester,
          find.byKey(const ValueKey<String>('relay_pair_code')),
          preset,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          'SubtitleProviders official & custom modals follow DeviceClass (${preset.name})',
          (tester) async {
        await tester.binding.setSurfaceSize(preset.size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildHarness(
            deviceClass: preset.deviceClass,
            child: const SettingsView(),
          ),
        );
        await tester.pumpAndSettle();

        final subNav =
            find.byKey(const ValueKey<String>('settings_nav_subtitles_btn'));
        await tester.ensureVisible(subNav);
        await tester.tap(subNav);
        await tester.pumpAndSettle();

        final providersNav = find.byKey(
          const ValueKey<String>('settings_nav_subtitle_providers_btn'),
        );
        await tester.ensureVisible(providersNav);
        await tester.tap(providersNav);
        await tester.pumpAndSettle();

        final officialBtn = find.byKey(
          const ValueKey<String>('settings_provider_config_official_sub_subdl'),
        );
        await tester.ensureVisible(officialBtn);
        await tester.tap(officialBtn);
        await tester.pumpAndSettle();
        expectModalMatchesDevice(
          tester,
          find.byKey(const ValueKey<String>('settings_official_key_input')),
          preset,
        );
        Navigator.of(
          tester.element(
            find.byKey(const ValueKey<String>('settings_official_key_input')),
          ),
        ).pop();
        await tester.pumpAndSettle();

        final addBtn = find.byKey(
          const ValueKey<String>('settings_add_custom_sub_provider_btn'),
        );
        await tester.ensureVisible(addBtn);
        await tester.tap(addBtn);
        await tester.pumpAndSettle();
        expectModalMatchesDevice(
          tester,
          find.byKey(const ValueKey<String>('settings_custom_provider_name')),
          preset,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });
}
