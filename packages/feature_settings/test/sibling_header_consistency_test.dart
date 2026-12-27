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
  Widget buildHarness({
    required Widget child,
    required DeviceClass deviceClass,
    required Size size,
    EdgeInsets padding = EdgeInsets.zero,
    required BackgroundTaskManager manager,
  }) {
    final registry = LanguagePackRegistry.defaults();
    final settingsPort = FakeSettingsPort(registry: registry);
    final catalogPort = FakeProviderCatalogPort(seedDefaults: true);
    final maintenancePort = FakeMaintenancePort(
      tempCacheBytes: 0,
      persistentAssetBytes: 0,
      orphanBlobCount: 0,
    );
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: <Override>[
        ...buildBaseSettingsOverrides(
          settingsPort: settingsPort,
          registry: registry,
          catalogPort: catalogPort,
          maintenancePort: maintenancePort,
        ),
        backgroundTaskCenterProvider.overrideWithValue(manager),
      ],
      child: EchoDeviceClassScope(
        deviceClass: deviceClass,
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light).copyWith(
            splashFactory: NoSplash.splashFactory,
          ),
          home: MediaQuery(
            data: MediaQueryData(size: size, padding: padding),
            child: Scaffold(
              body: SafeArea(bottom: false, child: child),
            ),
          ),
        ),
      ),
    );
  }

  for (final spec in const <({
    String label,
    DeviceClass deviceClass,
    Size size,
    EdgeInsets padding,
  })>[
    (
      label: 'iPhone portrait 390x844',
      deviceClass: DeviceClass(
        os: HostOperatingSystem.ios,
        formFactor: DeviceFormFactor.phone,
        orientation: ScreenOrientation.portrait,
      ),
      size: Size(390, 844),
      padding: EdgeInsets.only(top: 47, bottom: 34),
    ),
    (
      label: 'iPad portrait 768x1024',
      deviceClass: DeviceClass(
        os: HostOperatingSystem.ios,
        formFactor: DeviceFormFactor.tablet,
        orientation: ScreenOrientation.portrait,
      ),
      size: Size(768, 1024),
      padding: EdgeInsets.only(top: 24, bottom: 20),
    ),
    (
      label: 'Windows desktop 1280x800',
      deviceClass: DeviceClass(
        os: HostOperatingSystem.windows,
        formFactor: DeviceFormFactor.desktop,
        orientation: ScreenOrientation.landscape,
      ),
      size: Size(1280, 800),
      padding: EdgeInsets.zero,
    ),
  ]) {
    testWidgets(
      'Settings and Task Center share identical EchoPageHeader geometry (${spec.label})',
      (tester) async {
        tester.view.physicalSize = spec.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final manager = BackgroundTaskManager(
          mediaLibrary: _StubMediaLibraryPort(),
          learningRecords: _StubLearningRecordPort(),
          maxConcurrentTasks: 1,
        );
        addTearDown(manager.dispose);

        await tester.pumpWidget(
          buildHarness(
            deviceClass: spec.deviceClass,
            size: spec.size,
            padding: spec.padding,
            manager: manager,
            child: SettingsView(onBack: () {}),
          ),
        );
        await tester.pumpAndSettle();

        final settingsHeaderRect = tester.getRect(find.byType(EchoPageHeader));
        final settingsBackRect = tester.getRect(
          find.byKey(const ValueKey<String>('settings_back_btn')),
        );
        final settingsTitle = tester.widget<Text>(find.text('设置'));
        final settingsTitleRect = tester.getRect(find.text('设置'));

        await tester.pumpWidget(
          buildHarness(
            deviceClass: spec.deviceClass,
            size: spec.size,
            padding: spec.padding,
            manager: manager,
            child: TaskCenterView(onBack: () {}),
          ),
        );
        await tester.pumpAndSettle();

        final taskHeaderRect = tester.getRect(find.byType(EchoPageHeader));
        final taskBackRect = tester.getRect(
          find.byKey(const ValueKey<String>('task_center_back_btn')),
        );
        final taskTitle = tester.widget<Text>(find.text('任务中心'));
        final taskTitleRect = tester.getRect(find.text('任务中心'));

        expect(taskHeaderRect.height, settingsHeaderRect.height);
        expect(taskHeaderRect.height, EchoPageHeader.defaultHeight);
        expect(taskHeaderRect.bottom, settingsHeaderRect.bottom);
        expect(taskBackRect, settingsBackRect);
        expect(taskTitle.style?.fontSize, settingsTitle.style?.fontSize);
        expect(taskTitle.style?.fontWeight, settingsTitle.style?.fontWeight);
        expect(taskTitleRect.center.dy, settingsTitleRect.center.dy);
        expect(taskTitleRect.center.dx, closeTo(spec.size.width / 2, 1.0));
      },
    );
  }

  testWidgets(
      'ProfileTabView nested iOS edge-swipe pops Settings subview -> Settings -> ProfileHome',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final manager = BackgroundTaskManager(
      mediaLibrary: _StubMediaLibraryPort(),
      learningRecords: _StubLearningRecordPort(),
      maxConcurrentTasks: 1,
    );
    addTearDown(manager.dispose);

    await tester.pumpWidget(
      buildHarness(
        deviceClass: const DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.phone,
          orientation: ScreenOrientation.portrait,
        ),
        size: const Size(390, 844),
        padding: const EdgeInsets.only(top: 47, bottom: 34),
        manager: manager,
        child: const ProfileTabView(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('profile_open_settings_btn')),
    );
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('settings_nav_appearance_btn')),
    );
    await tester.pumpAndSettle();
    expect(find.text('外观与皮肤'), findsOneWidget);

    // First edge swipe pops Level 3 (外观与皮肤) -> Level 2 (设置).
    await tester.dragFrom(const Offset(4, 300), const Offset(280, 0));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);

    // Second edge swipe pops Level 2 (设置) -> Level 1 (我的).
    await tester.dragFrom(const Offset(4, 300), const Offset(280, 0));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('profile_open_settings_btn')),
      findsOneWidget,
    );
  });
}

final class _StubMediaLibraryPort implements MediaLibraryPort {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final class _StubLearningRecordPort implements LearningRecordPort {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
