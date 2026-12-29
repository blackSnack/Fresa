import 'dart:async';
import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/echo_shell.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_flashcards/feature_flashcards.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'support/echo_app_test_bootstrap.dart';
import 'support/test_dictionary_port.dart';

Widget _pumpEchoHarness({
  required EchoDatabase db,
  required SqliteStorageBundle storageBundle,
  FakeMediaEngine? mediaEngine,
  HostOperatingSystem hostOs = HostOperatingSystem.windows,
  DeviceFormFactor hostFormFactor = DeviceFormFactor.desktop,
  DevicePreviewOverride? initialDebugDeviceOverride,
}) {
  return ProviderScope(
    overrides: buildRootProviderOverrides(
        dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
      database: db,
      storageBundle: storageBundle,
      initialActiveLibraryId: StudyLibraryId.en,
      assetStringLoader: (assetPath) async =>
          File(assetPath).readAsStringSync(),
      mediaEngine: mediaEngine ?? FakeMediaEngine(),
      hostOs: hostOs,
      hostFormFactor: hostFormFactor,
      initialDebugDeviceOverride: initialDebugDeviceOverride,
    ),
    child: const EchoApp(),
  );
}

void main() {
  late EchoDatabase db;
  late Directory tempDir;
  late SqliteStorageBundle storageBundle;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('echo_shell_test_');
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

  group('EchoShell responsive navigation & theme invariants', () {
    testWidgets('iPhone portrait (390x844) shows bottom 5-Tab bar and no sidebar',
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

      final bottomNavFinder = find.byKey(const ValueKey<String>('echo_bottom_nav'));
      expect(bottomNavFinder, findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(tester.getSize(bottomNavFinder).height, 56.0);
      expect(
        find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
        findsNothing,
      );

      for (final label in const ['资料库', '听写', '闪卡', '导入', '我的']) {
        expect(find.text(label), findsWidgets);
      }

      // Tapping bottom nav item switches tabs cleanly
      await tester.tap(
        find.descendant(of: bottomNavFinder, matching: find.text('导入')),
      );
      await tester.pumpAndSettle();
      expect(find.text('导入视频'), findsOneWidget);

      // Phone identity renders showEchoModal as a bottom sheet (never Dialog).
      await tester.tap(find.byKey(const ValueKey<String>('import_video_card')));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('从「文件」选择'), findsOneWidget);
      Navigator.of(tester.element(find.text('从「文件」选择'))).pop();
      await tester.pumpAndSettle();
    });

    testWidgets('iPad portrait (768x1024) uses bottom 5-Tab bar per DEC-01',
        (tester) async {
      tester.view.physicalSize = const Size(768, 1024);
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

      expect(
        find.byKey(const ValueKey<String>('echo_bottom_nav')),
        findsOneWidget,
      );
      expect(find.byType(NavigationBar), findsNothing);
      expect(
        tester
            .getSize(find.byKey(const ValueKey<String>('echo_bottom_nav')))
            .height,
        56.0,
      );
      expect(
        find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
        findsNothing,
      );
    });

    testWidgets(
        'Desktop / iPad landscape (1280x800) uses fixed left sidebar and preserves tab state',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_pumpEchoHarness(db: db, storageBundle: storageBundle));
      await tester.pumpAndSettle();

      final sidebarFinder =
          find.byKey(const ValueKey<String>('echo_desktop_sidebar'));
      expect(sidebarFinder, findsOneWidget);
      expect(EchoShell.sidebarWidth, 208.0);
      expect(tester.getSize(sidebarFinder).width, 208.0);
      expect(
        find.byKey(const ValueKey<String>('echo_bottom_nav')),
        findsNothing,
      );

      // Mutate filter state on Library tab
      final videoFilterFinder = find.descendant(
         of: find.byType(SingleChildScrollView).first,
         matching: find.text('视频'),
       );
       expect(videoFilterFinder, findsOneWidget);
       await tester.tap(videoFilterFinder);
      await tester.pumpAndSettle();
      expect(find.textContaining('Sprite Fright 2021'), findsOneWidget);

      // Switch to Import tab, then back to Library tab
      await tester.tap(find.text('导入'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('资料库').first);
      await tester.pumpAndSettle();

      // Appearance settings own the theme switcher; the sidebar stays focused.
      final demoCard =
          find.byKey(const ValueKey<String>('library_card_demo-sprite-fright'));
      expect(demoCard, findsOneWidget);

      final lightSize = tester.getSize(demoCard);
      final lightContext = tester.element(demoCard);
      expect(
        EchoStyleTokens.of(lightContext).bgCanvas,
        EchoStyleRegistry.cobaltLight.bgCanvas,
      );

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
          matching: find.text('我的'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('profile_open_settings_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
         find.byKey(const ValueKey<String>('settings_nav_appearance_btn')),
       );
       await tester.pumpAndSettle();
       await tester.ensureVisible(
        find.byKey(const ValueKey<String>('settings_theme_dark')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_theme_dark')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
          matching: find.text('资料库'),
        ),
      );
      await tester.pumpAndSettle();

      final darkSize = tester.getSize(demoCard);
      final darkContext = tester.element(demoCard);
      expect(darkSize, lightSize);
      expect(
        EchoStyleTokens.of(darkContext).bgCanvas,
        EchoStyleRegistry.cobaltDark.bgCanvas,
      );
    });

    testWidgets(
        'tapping sidebar_lang_badge opens SettingsView inside Profile tab (#32)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_pumpEchoHarness(db: db, storageBundle: storageBundle));
      await tester.pumpAndSettle();

      final badgeFinder =
          find.byKey(const ValueKey<String>('sidebar_lang_badge'));
      expect(
        find.descendant(of: badgeFinder, matching: find.text('英语')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: badgeFinder, matching: find.text('B1 中级')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: badgeFinder, matching: find.text('›')),
        findsOneWidget,
      );

      await tester.tap(badgeFinder);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsView), findsOneWidget);

      // Returning to ProfileHomeView and tapping badge again reopens SettingsView
      await tester.tap(find.byKey(const ValueKey<String>('settings_back_btn')));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsView), findsNothing);
      expect(find.byType(ProfileHomeView), findsOneWidget);

      await tester.tap(badgeFinder);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsView), findsOneWidget);
    });

    testWidgets(
      'backgroundPlayback lifecycle pauses engine only when disabled (#14)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final engine = FakeMediaEngine();
        addTearDown(engine.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: buildEchoAppTestOverrides(
                dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
              database: db,
              storageBundle: storageBundle,
              initialActiveLibraryId: StudyLibraryId.en,
              assetStringLoader: (assetPath) async =>
                  File(assetPath).readAsStringSync(),
              mediaEngine: engine,
              initialStudyPlayback: const StudyPlaybackSettings(
                autoPauseOnWordTap: true,
                backgroundPlayback: false,
              ),
            ),
            child: const EchoApp(),
          ),
        );
        await tester.pumpAndSettle();
        await engine.play();
        expect(engine.currentState.isPlaying, isTrue);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(engine.currentState.isPlaying, isFalse);

        // When enabled, entering paused leaves playback running.
        final container = ProviderScope.containerOf(
          tester.element(find.byType(EchoShell)),
        );
        container
            .read(settingsOnStudyPlaybackChangedProvider)
            ?.call(const StudyPlaybackSettings(
              autoPauseOnWordTap: true,
              backgroundPlayback: true,
            ));
        await engine.play();
        expect(engine.currentState.isPlaying, isTrue);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(engine.currentState.isPlaying, isTrue);
      },
    );

    testWidgets(
      'Windows narrow (760x600 & 640x480) stays on left icon rail and opens centered dialogs without overflow',
      (tester) async {
        final errors = <FlutterErrorDetails>[];
        final prev = FlutterError.onError;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        FlutterError.onError = errors.add;
        try {
          for (final size in const <Size>[Size(760, 600), Size(640, 480)]) {
            tester.view.physicalSize = size;
            await tester.pumpWidget(
              _pumpEchoHarness(
                db: db,
                storageBundle: storageBundle,
                hostOs: HostOperatingSystem.windows,
                hostFormFactor: DeviceFormFactor.desktop,
              ),
            );
            await tester.pumpAndSettle();

            final sidebar =
                find.byKey(const ValueKey<String>('echo_desktop_sidebar'));
            expect(sidebar, findsOneWidget, reason: 'size=$size');
            expect(
              tester.getSize(sidebar).width,
              EchoShell.sidebarRailWidth,
              reason: 'size=$size',
            );
            expect(
              find.byKey(const ValueKey<String>('echo_bottom_nav')),
              findsNothing,
              reason: 'size=$size',
            );

            final ctx = tester.element(find.byType(EchoShell));
            unawaited(
              showEchoModal<void>(
                context: ctx,
                builder: (_) => const SizedBox(
                  height: 80,
                  child: Center(child: Text('桌面窄窗弹层')),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(find.byType(Dialog), findsOneWidget, reason: 'size=$size');
            Navigator.of(tester.element(find.text('桌面窄窗弹层'))).pop();
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: 'size=$size');
          }
        } finally {
          FlutterError.onError = prev;
        }
        expect(errors, isEmpty);
      },
    );

    testWidgets(
      'iPad landscape (1024x768) uses full left sidebar and Slide Over (375x1024) stays bottom 5-Tab with centered dialogs',
      (tester) async {
        final errors = <FlutterErrorDetails>[];
        final prev = FlutterError.onError;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        FlutterError.onError = errors.add;
        try {
          // iPad Landscape 1024x768
          tester.view.physicalSize = const Size(1024, 768);
          await tester.pumpWidget(
            _pumpEchoHarness(
              db: db,
              storageBundle: storageBundle,
              hostOs: HostOperatingSystem.ios,
              hostFormFactor: DeviceFormFactor.tablet,
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
            findsOneWidget,
          );
          expect(
            tester
                .getSize(
                  find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
                )
                .width,
            EchoShell.sidebarWidth,
          );
          expect(
            find.byKey(const ValueKey<String>('echo_bottom_nav')),
            findsNothing,
          );

          // iPad Slide Over 375x1024
          tester.view.physicalSize = const Size(375, 1024);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey<String>('echo_bottom_nav')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
            findsNothing,
          );

          final ctx = tester.element(find.byType(EchoShell));
          unawaited(
            showEchoModal<void>(
              context: ctx,
              builder: (_) => const SizedBox(
                height: 80,
                child: Center(child: Text('平板分屏弹层')),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(Dialog), findsOneWidget);
          Navigator.of(tester.element(find.text('平板分屏弹层'))).pop();
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        } finally {
          FlutterError.onError = prev;
        }
        expect(errors, isEmpty);
      },
    );

    testWidgets(
      'Settings -> Diagnostics switches all 4 debug viewport presets and resets cleanly',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _pumpEchoHarness(
            db: db,
            storageBundle: storageBundle,
            hostOs: HostOperatingSystem.windows,
            hostFormFactor: DeviceFormFactor.desktop,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('sidebar_lang_badge')));
        await tester.pumpAndSettle();

        final diagBtn =
            find.byKey(const ValueKey<String>('settings_nav_diagnostics_btn'));
        await tester.ensureVisible(diagBtn);
        await tester.tap(diagBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('settings_diagnostics_debug_preview')),
          findsOneWidget,
        );

        for (final preset in kEchoDevicePreviewPresets) {
          final btn = find.byKey(
            ValueKey<String>('settings_debug_preset_${preset.id}'),
          );
          await tester.ensureVisible(btn);
          await tester.tap(btn);
          await tester.pumpAndSettle();

          final frame =
              find.byKey(const ValueKey<String>('echo_debug_viewport_frame'));
          expect(frame, findsOneWidget, reason: preset.id);
          expect(
            tester.getSize(frame),
            preset.viewportSize,
            reason: preset.id,
          );
          final expectsSidebar =
              preset.formFactor == DeviceFormFactor.tablet &&
                  preset.orientation == ScreenOrientation.landscape;
          expect(
            find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
            expectsSidebar ? findsOneWidget : findsNothing,
            reason: preset.id,
          );
          expect(
            find.byKey(const ValueKey<String>('echo_bottom_nav')),
            expectsSidebar ? findsNothing : findsOneWidget,
            reason: preset.id,
          );
        }

        final resetBtn =
            find.byKey(const ValueKey<String>('settings_debug_reset_btn'));
        await tester.ensureVisible(resetBtn);
        await tester.tap(resetBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('echo_debug_viewport_frame')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '#137 FlashcardSavedEvent refreshes only when libraryId matches active study library',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _pumpEchoHarness(
            db: db,
            storageBundle: storageBundle,
            hostOs: HostOperatingSystem.windows,
            hostFormFactor: DeviceFormFactor.desktop,
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(EchoShell)),
        );
        final bus = container.read(domainEventBusProvider);
        final before = container.read(flashcardRefreshTickProvider);

        bus.emit(
          FlashcardSavedEvent(
            cardId: 'card-zh',
            libraryId: StudyLibraryId.zh,
            cardType: 'subtitle',
          ),
        );
        await tester.pump();
        expect(container.read(flashcardRefreshTickProvider), before);

        bus.emit(
          FlashcardSavedEvent(
            cardId: 'card-en',
            libraryId: StudyLibraryId.en,
            cardType: 'subtitle',
          ),
        );
        await tester.pump();
        expect(container.read(flashcardRefreshTickProvider), before + 1);
      },
    );
  });
}
