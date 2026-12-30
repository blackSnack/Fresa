import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/echo_shell.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'support/echo_app_test_bootstrap.dart';
import 'support/test_dictionary_port.dart';

void main() {
  late Directory tempDir;
  late EchoDatabase db;
  late SqliteStorageBundle storageBundle;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('echo_stage2a_e2e_');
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

  Widget pumpApp({bool onboardingCompleted = true}) {
    return ProviderScope(
      overrides: buildEchoAppTestOverrides(
          dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        database: db,
        storageBundle: storageBundle,
        initialActiveLibraryId: StudyLibraryId.en,
        storageRoot: tempDir,
        assetStringLoader: (path) async => File(path).readAsStringSync(),
        mediaEngine: FakeMediaEngine(),
        animateDictationBreathing: false,
        onboardingCompleted: onboardingCompleted,
      ),
      child: const EchoApp(),
    );
  }

  group('Stage 2A onboarding & hot-skin E2E (#19, #20)', () {
    testWidgets(
      'fresh launch displays 3-step onboarding and transitions cleanly into EchoShell on skip',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(pumpApp(onboardingCompleted: false));
        await tester.pumpAndSettle();

        expect(find.byType(OnboardingFlowView), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
          findsNothing,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('onboarding_cefr_B2')),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('onboarding_skip_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(OnboardingFlowView), findsNothing);
        expect(find.byType(EchoShell), findsOneWidget);
        final langBadgeFinder =
            find.byKey(const ValueKey<String>('sidebar_lang_badge'));
        expect(
          find.descendant(of: langBadgeFinder, matching: find.text('英语')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: langBadgeFinder, matching: find.text('B2 中高级')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'hot-switching to Kyoto Paper & Braun Acoustic updates live EchoStyleTokens and replay reopens onboarding',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(pumpApp());
        await tester.pumpAndSettle();

        // Navigate to Settings inside Tab 5 (我的)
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

         // Switch to Kyoto Paper -> tokens switch to brush & Kyoto palette
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('settings_style_kyoto')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_style_kyoto')),
        );
        await tester.pumpAndSettle();

        final kyotoCtx = tester.element(find.byType(EchoShell));
        final kyotoTokens = EchoStyleTokens.of(kyotoCtx);
        expect(kyotoTokens.bgCanvas, EchoStyleRegistry.kyotoLight.bgCanvas);
        expect(kyotoTokens.vocabHighlightStyle, VocabHighlightStyle.brush);

        // Switch to Braun Acoustic -> tokens switch to bracket & Braun palette
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_style_braun')),
        );
        await tester.pumpAndSettle();

        final braunCtx = tester.element(find.byType(EchoShell));
        final braunTokens = EchoStyleTokens.of(braunCtx);
        expect(braunTokens.bgCanvas, EchoStyleRegistry.braunLight.bgCanvas);
        expect(braunTokens.vocabHighlightStyle, VocabHighlightStyle.bracket);

        await tester.tap(find.byKey(const ValueKey<String>('settings_back_btn')));
        await tester.pumpAndSettle();

        // Replay onboarding CTA lives on Settings root and brings back OnboardingFlowView cleanly
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('settings_replay_onboarding_btn')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_replay_onboarding_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(OnboardingFlowView), findsOneWidget);
      },
    );
  });
}
