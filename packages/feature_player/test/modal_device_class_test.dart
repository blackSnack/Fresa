import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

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
  Widget buildHarness({
    required Widget child,
    required DeviceClass deviceClass,
    InMemorySubtitleRepository? subtitleRepo,
    InMemoryServiceProviderStore? providerStore,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: <Override>[
        languagePackRegistryProvider.overrideWithValue(
          LanguagePackRegistry.defaults(),
        ),
        if (subtitleRepo != null)
          subtitleRepositoryProvider.overrideWithValue(subtitleRepo),
        if (providerStore != null)
          playerServiceProviderStoreProvider.overrideWithValue(providerStore),
        playerServiceProviderRegistryProvider.overrideWithValue(
          ServiceProviderRegistry(),
        ),
        playerSubtitleSearchAggregatorProvider.overrideWithValue(
          SubtitleSearchAggregator(),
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

  group('feature_player modal DeviceClass contract (#143)', () {
    for (final preset in _presets) {
      testWidgets(
          'showEchoConfirmSeriesApplyDialog follows DeviceClass (${preset.name})',
          (tester) async {
        await tester.binding.setSurfaceSize(preset.size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildHarness(
            deviceClass: preset.deviceClass,
            child: Builder(
              builder: (context) => ElevatedButton(
                key: const ValueKey<String>('open_apply_btn'),
                onPressed: () => showEchoApplyTrackToSeriesDialog(context),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const ValueKey<String>('open_apply_btn')));
        await tester.pumpAndSettle();

        expectModalMatchesDevice(
          tester,
          find.byKey(const ValueKey<String>('audio_apply_series_confirm_btn')),
          preset,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          'SubtitleTrackManagerSheet bilingual split & online search modals follow DeviceClass (${preset.name})',
          (tester) async {
        await tester.binding.setSurfaceSize(preset.size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = InMemorySubtitleRepository();
        final providerStore = InMemoryServiceProviderStore();
        await providerStore.ensureSeededAndMigrated();
        const bilingualSrt = '''
1
00:00:00,500 --> 00:00:03,000
Hello world!
你好世界！
''';

        await tester.pumpWidget(
          buildHarness(
            deviceClass: preset.deviceClass,
            subtitleRepo: repo,
            providerStore: providerStore,
            child: SubtitleTrackManagerSheet(
              mediaId: 'm-modal-1',
              repository: PlayerSubtitleTrackFacade(repo),
              pickLocalSubtitle: () async => LocalSubtitlePick(
                fileName: 'mystery_bilingual.srt',
                bytes: Uint8List.fromList(utf8.encode(bilingualSrt)),
              ),
              onTrackUpdated: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('sub_primary_slot_card')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_import_local_btn')),
        );
        await tester.pumpAndSettle();
        expectModalMatchesDevice(
          tester,
          find.byKey(const ValueKey<String>('bilingual_split_confirm_btn')),
          preset,
        );
        Navigator.of(
          tester.element(
            find.byKey(const ValueKey<String>('bilingual_split_confirm_btn')),
          ),
        ).pop();
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('sub_online_fallback_btn')),
        );
        await tester.pumpAndSettle();
        expectModalMatchesDevice(
          tester,
          find.byKey(const ValueKey<String>('online_sub_close_btn')),
          preset,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
        'showSkipIntroOutroDialog remains centered Dialog on phone (#120 exception)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildHarness(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.phone,
            orientation: ScreenOrientation.portrait,
          ),
          child: Builder(
            builder: (context) => ElevatedButton(
              key: const ValueKey<String>('open_skip_btn'),
              onPressed: () => showSkipIntroOutroDialog(
                context: context,
                initialConfig: SkipIntroOutroConfig.disabled,
                currentPositionMs: 10000,
                totalDurationMs: 120000,
                onSaveCurrentEpisode: (_) {},
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey<String>('open_skip_btn')));
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsOneWidget);
      final rect = tester.getRect(find.byType(Dialog));
      expect((rect.center.dy - 422.0).abs(), lessThan(48.0));
      expect(tester.takeException(), isNull);
    });
  });
}
