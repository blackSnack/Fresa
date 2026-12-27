import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_media/engine_media.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_dictionary_port.dart';

Widget _pumpEchoHarness({
  required EchoDatabase db,
  required SqliteStorageBundle storageBundle,
  required HostOperatingSystem hostOs,
  required DeviceFormFactor hostFormFactor,
}) {
  return ProviderScope(
    overrides: buildRootProviderOverrides(
      dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
      database: db,
      storageBundle: storageBundle,
      initialActiveLibraryId: StudyLibraryId.en,
      assetStringLoader: (assetPath) async {
        final direct = File(assetPath);
        if (direct.existsSync()) return direct.readAsStringSync();
        return File('apps/echo_app/$assetPath').readAsStringSync();
      },
      mediaEngine: FakeMediaEngine(),
      hostOs: hostOs,
      hostFormFactor: hostFormFactor,
    ),
    child: const EchoApp(),
  );
}

void main() {
  late EchoDatabase db;
  late Directory tempDir;
  late SqliteStorageBundle storageBundle;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('echo_shell_nav_test_');
    db = EchoDatabase.inMemory();
    storageBundle = SqliteStorageBundle.inMemory(rootDir: tempDir);
  });

  tearDown(() async {
    await storageBundle.closeAll();
    await db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  testWidgets(
      'iPhone 390x844: Library -> MediaDetail -> edge swipe cancel/complete, Import -> RSS, Flashcards/Dictation root safe, modal covers bottom nav',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _pumpEchoHarness(
        db: db,
        storageBundle: storageBundle,
        hostOs: HostOperatingSystem.ios,
        hostFormFactor: DeviceFormFactor.phone,
      ),
    );
    await tester.pumpAndSettle();

    final bottomNav = find.byKey(const ValueKey<String>('echo_bottom_nav'));
    expect(bottomNav, findsOneWidget);

    // 1. Open MediaDetailView from Library.
    final demoCard =
        find.byKey(const ValueKey<String>('library_card_demo-sprite-fright'));
    await tester.tap(demoCard);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('detail_back_btn')), findsOneWidget);

    // 2. Cancelled left-edge swipe stays on MediaDetailView.
    final cancelGesture = await tester.startGesture(const Offset(4, 320));
    await cancelGesture.moveBy(const Offset(35, 0));
    await tester.pump();
    await cancelGesture.moveBy(const Offset(35, 0));
    await tester.pump();
    await cancelGesture.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('detail_back_btn')), findsOneWidget);

    // 3. Complete left-edge swipe pops MediaDetailView -> LibraryHomeView.
    await tester.dragFrom(const Offset(4, 320), const Offset(280, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('detail_back_btn')), findsNothing);
    expect(demoCard, findsOneWidget);

    // 4. Root Library tab edge swipe does not break or hide bottom nav.
    await tester.dragFrom(const Offset(4, 320), const Offset(280, 0));
    await tester.pumpAndSettle();
    expect(bottomNav, findsOneWidget);
    expect(demoCard, findsOneWidget);

    // 5. Switch to Import tab, open RSS subpage, verify edge swipe pops back,
    //    and verify modal sheet renders on root Navigator above bottom nav.
    await tester.tap(
      find.descendant(of: bottomNav, matching: find.text('导入')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('import_rss_card')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('rss_back_btn')), findsOneWidget);

    await tester.dragFrom(const Offset(4, 320), const Offset(280, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('rss_back_btn')), findsNothing);
    expect(find.byKey(const ValueKey<String>('import_video_card')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('import_video_card')));
    await tester.pumpAndSettle();
    final sheetRect = tester.getRect(
      find.byKey(const ValueKey<String>('echo_modal_sheet_surface')),
    );
    final bottomNavRect = tester.getRect(bottomNav);
    // Root-navigator modal sheet overlaps the bottom area instead of floating above it.
    expect(sheetRect.bottom, greaterThan(bottomNavRect.top));
    Navigator.of(tester.element(find.text('从「文件」选择'))).pop();
    await tester.pumpAndSettle();

    // 6. Flashcards & Dictation root tabs stay safe on edge swipe.
    for (final tabLabel in const <String>['闪卡', '听写']) {
      await tester.tap(
        find.descendant(of: bottomNav, matching: find.text(tabLabel)),
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.dragFrom(const Offset(4, 320), const Offset(280, 0));
      await tester.pump(const Duration(milliseconds: 350));
      expect(bottomNav, findsOneWidget);
    }

    // 7. Profile -> Task Center header uses shared EchoPageHeader (52px).
    await tester.tap(
      find.descendant(of: bottomNav, matching: find.text('我的')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('profile_open_task_center_btn')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(EchoPageHeader), findsOneWidget);
    expect(
      tester.getSize(find.byType(EchoPageHeader)).height,
      EchoPageHeader.defaultHeight,
    );
    await tester.dragFrom(const Offset(4, 320), const Offset(280, 0));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('profile_open_task_center_btn')),
      findsOneWidget,
    );
  });

  testWidgets(
      'iPad landscape 1024x768 keeps sidebar and supports iOS edge-swipe pop',
      (tester) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _pumpEchoHarness(
        db: db,
        storageBundle: storageBundle,
        hostOs: HostOperatingSystem.ios,
        hostFormFactor: DeviceFormFactor.tablet,
      ),
    );
    await tester.pumpAndSettle();

    final sidebar = find.byKey(const ValueKey<String>('echo_desktop_sidebar'));
    expect(sidebar, findsOneWidget);
    final sidebarWidth = tester.getSize(sidebar).width;

    await tester.tap(
      find.byKey(const ValueKey<String>('library_card_demo-sprite-fright')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('detail_back_btn')), findsOneWidget);

    // Drag starts at left edge of the content navigator (just right of sidebar).
    await tester.dragFrom(Offset(sidebarWidth + 4, 300), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('detail_back_btn')), findsNothing);
    expect(sidebar, findsOneWidget);
  });

  testWidgets('Windows desktop 1280x800 disables edge-swipe pop',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _pumpEchoHarness(
        db: db,
        storageBundle: storageBundle,
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
      ),
    );
    await tester.pumpAndSettle();

    final sidebarWidth = tester
        .getSize(find.byKey(const ValueKey<String>('echo_desktop_sidebar')))
        .width;

    await tester.tap(
      find.byKey(const ValueKey<String>('library_card_demo-sprite-fright')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('detail_back_btn')), findsOneWidget);

    await tester.dragFrom(Offset(sidebarWidth + 4, 300), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('detail_back_btn')), findsOneWidget);
  });
}
