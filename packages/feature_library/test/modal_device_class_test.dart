import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_library/feature_library.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_library_ports.dart';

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
    required FakeLibraryDataPort port,
    required DeviceClass deviceClass,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: <Override>[
        libraryDataPortProvider.overrideWithValue(port),
        languagePackRegistryProvider.overrideWithValue(
          LanguagePackRegistry.defaults(),
        ),
        seedBundledDemoProvider.overrideWithValue(false),
      ],
      child: EchoDeviceClassScope(
        deviceClass: deviceClass,
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: Scaffold(body: LibraryHomeView(onOpenMedia: (_) {})),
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

  group('feature_library modal DeviceClass contract (#143)', () {
    for (final preset in _presets) {
      testWidgets(
          'new-group and rename modals follow DeviceClass (${preset.name})',
          (tester) async {
        await tester.binding.setSurfaceSize(preset.size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final port = FakeLibraryDataPort(
          entries: const <LibraryEntry>[
            LibraryEntry(
              id: 'm1',
              isContainer: false,
              mediaType: 'video',
              title: 'Sample Talk',
              sourceScheme: 'local',
              sourceLabel: '本地',
              durationMs: 12000,
              lastPositionMs: 0,
              updatedAt: 100,
              sourceStatus: MediaSourceStatus.available,
            ),
          ],
        );

        await tester.pumpWidget(
          buildHarness(port: port, deviceClass: preset.deviceClass),
        );
        await tester.pumpAndSettle();

        // 1. New custom group modal.
        await tester.tap(
          find.byKey(const ValueKey<String>('library_more_menu_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('library_menu_new_group')),
        );
        await tester.pumpAndSettle();
        expectModalMatchesDevice(
          tester,
          find.byKey(const ValueKey<String>('new_group_name_input')),
          preset,
        );
        Navigator.of(
          tester.element(
            find.byKey(const ValueKey<String>('new_group_name_input')),
          ),
        ).pop();
        await tester.pumpAndSettle();

        // 2. Rename modal via long-press action sheet -> rename.
        await tester.longPress(find.byKey(const ValueKey<String>('library_card_m1')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('library_rename_action_m1')),
        );
        await tester.pumpAndSettle();
        expectModalMatchesDevice(
          tester,
          find.byKey(const ValueKey<String>('library_rename_sheet')),
          preset,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });
}
