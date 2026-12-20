import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/echo_shell.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _pumpEchoHarness({
  required EchoDatabase db,
  FakeMediaEngine? mediaEngine,
}) {
  return ProviderScope(
    overrides: buildRootProviderOverrides(
      database: db,
      assetStringLoader: (assetPath) async =>
          File(assetPath).readAsStringSync(),
      mediaEngine: mediaEngine ?? FakeMediaEngine(),
    ),
    child: const EchoApp(),
  );
}

void main() {
  late EchoDatabase db;

  setUp(() {
    db = EchoDatabase.inMemory();
  });

  tearDown(() async {
    await db.close();
  });

  group('EchoShell responsive navigation & theme invariants', () {
    testWidgets('iPhone portrait (390x844) shows bottom 5-Tab bar and no sidebar',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_pumpEchoHarness(db: db));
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
    });

    testWidgets('iPad portrait (768x1024) uses bottom 5-Tab bar per DEC-01',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(768, 1024));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_pumpEchoHarness(db: db));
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

      await tester.pumpWidget(_pumpEchoHarness(db: db));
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

      await tester.pumpWidget(_pumpEchoHarness(db: db));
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
            overrides: buildRootProviderOverrides(
              database: db,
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
  });
}
