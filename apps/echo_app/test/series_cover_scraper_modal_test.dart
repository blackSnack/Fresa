import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/providers.dart';
import 'package:echo_app/src/series_cover_scraper_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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
  late Directory tempDir;
  late SqliteStorageBundle storageBundle;
  late String containerId;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('scraper_modal_test_');
    storageBundle = SqliteStorageBundle.inMemory(rootDir: tempDir);
    final created = await storageBundle.containerAndGroup.createContainer(
      StudyLibraryId.en,
      kind: MediaContainerKind.series,
      title: 'Sample Series',
    );
    containerId = created.valueOrNull!.id;
  });

  tearDown(() async {
    await storageBundle.closeAll();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('showSeriesCoverScraperDialog DeviceClass contract (#143)', () {
    for (final preset in _presets) {
      testWidgets('follows DeviceClass (${preset.name})', (tester) async {
        await tester.binding.setSurfaceSize(preset.size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              ...buildRootProviderOverrides(
                storageBundle: storageBundle,
                initialActiveLibraryId: StudyLibraryId.en,
                assetStringLoader: (assetPath) async =>
                    File(assetPath).readAsStringSync(),
                hostOs: preset.deviceClass.os,
                hostFormFactor: preset.deviceClass.formFactor,
              ),
              contentProviderRegistryProvider
                  .overrideWithValue(ServiceProviderRegistry()),
            ],
            child: EchoDeviceClassScope(
              deviceClass: preset.deviceClass,
              child: MaterialApp(
                theme: buildEchoTheme(tokens, Brightness.light),
                home: Scaffold(
                  body: Consumer(
                    builder: (context, ref, _) => ElevatedButton(
                      key: const ValueKey<String>('open_scraper_btn'),
                      onPressed: () => showSeriesCoverScraperDialog(
                        context: context,
                        ref: ref,
                        containerId: containerId,
                      ),
                      child: const Text('open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('open_scraper_btn')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        final anchor =
            find.byKey(const ValueKey<String>('cover_scraper_query_input'));
        for (var i = 0; i < 10 && anchor.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(anchor, findsOneWidget);
        final route = ModalRoute.of(tester.element(anchor));
        expect(route, isNotNull);

        if (preset.expectBottomSheet) {
          expect(find.byType(Dialog), findsNothing);
          expect(route, isA<ModalBottomSheetRoute<dynamic>>());
          final sheetContainer = find
              .ancestor(
                of: anchor,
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
          expect(
            (rect.center.dy - preset.size.height / 2).abs(),
            lessThan(48.0),
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
  });
}
