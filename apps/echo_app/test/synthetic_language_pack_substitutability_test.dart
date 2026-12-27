import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:feature_flashcards/feature_flashcards.dart';
import 'package:feature_player/feature_player.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'support/test_dictionary_port.dart';

/// Test-only synthetic 6th base language pack proving Dimension 9
/// substitutability (#157) with zero edits to player, dictation, flashcards,
/// or UI core code. Never registered in production builds.
const BaseLanguagePack _syntheticFrenchPack = BaseLanguagePack(
  code: 'fr',
  displayNameZh: '法语',
  nativeName: 'Français',
  hasSemanticSupport: false,
  audioTagAliases: <String>{'fr', 'fra', 'fre', 'french'},
  subtitleTagAliases: <String>{'fr', 'fra', 'fre', 'french'},
  dictationTokenizerMode: DictationTokenizerMode.whitespace,
  levels: <LanguageLevelEntry>[
    LanguageLevelEntry(
      cefrLevel: CefrLevel.a1,
      displayLabel: 'A1',
      descriptorZh: '入门',
    ),
    LanguageLevelEntry(
      cefrLevel: CefrLevel.a2,
      displayLabel: 'A2',
      descriptorZh: '基础',
    ),
    LanguageLevelEntry(
      cefrLevel: CefrLevel.b1,
      displayLabel: 'B1',
      descriptorZh: '进阶',
    ),
  ],
  semanticUnavailableNoticeZh: '法语离线语义包暂未安装，基础听写与设置不受影响。',
);

void main() {
  test(
    'synthetic 6th language pack (fr) integrates via LanguagePackRegistry alone: registration, starting level, tokenization, and explicit semantic-unavailable state',
    () async {
      final tempDir =
          await Directory.systemTemp.createTemp('echo_synthetic_fr_');
      final db = EchoDatabase.inMemory();
      final bus = DomainEventBus();
      final bundle = SqliteStorageBundle.open(
        rootDir: tempDir,
        eventBus: bus,
      );
      addTearDown(() async {
        await bundle.closeAll();
        await bus.dispose();
        await db.close();
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      final extendedRegistry =
          LanguagePackRegistry.defaults().withPack(_syntheticFrenchPack);
      final frId = StudyLibraryId('fr');

      // 1. Default production catalog contains only the 5 approved packs.
      expect(
        LanguagePackRegistry.defaults().packs.map((p) => p.code),
        <String>['en', 'es', 'ja', 'zh', 'ko'],
      );
      expect(
        extendedRegistry.packs.map((p) => p.code),
        <String>['en', 'es', 'ja', 'zh', 'ko', 'fr'],
      );
      expect(
        extendedRegistry.inferKnownLanguageTagFromFileName('amelie.fr.srt'),
        'fr',
      );

      // 2. Starting level & tokenization / loose grading work without code changes.
      final profileService = DriftLanguageProfileService(
        db: db,
        eventBus: bus,
        languagePackRegistry: extendedRegistry,
      );
      final frProfile = (await profileService.loadProfile('fr')).valueOrNull!;
      expect(frProfile.levelLabel, 'A1');
      expect(frProfile.packInstalled, isFalse);

      final tokens = _syntheticFrenchPack.tokenizeSentence("Bonjour l'ami!");
      expect(
        tokens.map((t) => t.word.toLowerCase()).toList(),
        <String>['bonjour', "l'ami"],
      );
      expect(_syntheticFrenchPack.isWordMatchLoose('lami', "l'ami"), isTrue);

      // 3. Composition root wires the extended registry cleanly with zero core edits.
      final container = ProviderContainer(
        overrides: buildRootProviderOverrides(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
          database: db,
          storageBundle: bundle,
          eventBus: bus,
          storageRoot: tempDir,
          languagePackRegistry: extendedRegistry,
          initialActiveLibraryId: frId,
          mediaEngine: FakeMediaEngine(),
          seedBundledDemo: false,
          animateDictationBreathing: false,
        ),
      );
      addTearDown(container.dispose);

      expect(
        container.read(languagePackRegistryProvider).byCode('fr'),
        isNotNull,
      );
      expect(
        initialLevelLabelForLibrary(
          frId,
          registry: container.read(languagePackRegistryProvider),
        ),
        'A1',
      );
      expect(container.read(dictationLanguagePackProvider).code, 'fr');
      expect(
        container.read(dictationActiveLanguageSummaryProvider).displayNameZh,
        '法语',
      );

      // 4. Explicit semantic-unavailable state (manual lookup reports resourceUnavailable, pack port unavailable).
      final dictLookup =
          await container.read(dictionaryPortProvider).lookupWord(
                studyLanguage: frId,
                surfaceWord: 'bonjour',
                glossLanguage: LanguageTag.parse('zh').valueOrNull!,
              );
      expect(dictLookup.isErr, isTrue);
      expect(
        dictLookup.errorOrNull!.code,
        EchoErrorCode.resourceUnavailable,
      );
      expect(
        dictLookup.errorOrNull!.cause,
        ResourceUnavailableReason.packMissing,
      );

      final packAvail = await container
          .read(languageResourcePackPortProvider)
          .inspectPack(frId);
      expect(packAvail.isOk, isTrue);
      expect(packAvail.valueOrNull!.isAvailable, isFalse);
    },
  );

  testWidgets(
    'SettingsView displays synthetic fr row and switches active language without core UI edits',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final db = EchoDatabase.inMemory();
      final bus = DomainEventBus();
      addTearDown(() async {
        await bus.dispose();
        await db.close();
      });

      final extendedRegistry =
          LanguagePackRegistry.defaults().withPack(_syntheticFrenchPack);
      final container = ProviderContainer(
        overrides: buildRootProviderOverrides(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
          database: db,
          eventBus: bus,
          languagePackRegistry: extendedRegistry,
          initialActiveLibraryId: StudyLibraryId.en,
          mediaEngine: FakeMediaEngine(),
          seedBundledDemo: false,
          animateDictationBreathing: false,
        ),
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: EchoDeviceClassScope(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.windows,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
            child: MaterialApp(
              theme: buildEchoTheme(
                EchoStyleRegistry.resolve(brightness: Brightness.light),
                Brightness.light,
              ),
              home: const Scaffold(body: SettingsView()),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await tester
          .tap(find.byKey(const ValueKey<String>('settings_nav_langs_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final frRow = find.byKey(const ValueKey<String>('settings_lang_row_fr'));
      expect(frRow, findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('settings_lang_level_fr')),
          matching: find.text('A1'),
        ),
        findsOneWidget,
      );

      await tester.ensureVisible(frRow);
      await tester.tap(frRow);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('切换学习语言？'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_switch_lang_confirm')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.byKey(
          const ValueKey<String>('settings_lang_semantic_unavailable_notice'),
        ),
        findsOneWidget,
      );
      expect(
        find.text(_syntheticFrenchPack.semanticUnavailableNoticeZh),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'DictationTabView, FlashcardsView, and IntensivePlayerView render cleanly under synthetic fr pack with zero core edits',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final tempDir =
          Directory.systemTemp.createTempSync('echo_synthetic_fr_ui_');
      final db = EchoDatabase.inMemory();
      final bus = DomainEventBus();
      final bundle = SqliteStorageBundle.inMemory(
        rootDir: tempDir,
        eventBus: bus,
      );
      addTearDown(() async {
        await bundle.closeAll();
        await bus.dispose();
        await db.close();
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      final extendedRegistry =
          LanguagePackRegistry.defaults().withPack(_syntheticFrenchPack);
      final frId = StudyLibraryId('fr');
      final container = ProviderContainer(
        overrides: buildRootProviderOverrides(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
          database: db,
          storageBundle: bundle,
          eventBus: bus,
          storageRoot: tempDir,
          languagePackRegistry: extendedRegistry,
          initialActiveLibraryId: frId,
          mediaEngine: FakeMediaEngine(duration: const Duration(seconds: 20)),
          seedBundledDemo: false,
          animateDictationBreathing: false,
        ),
      );
      addTearDown(container.dispose);

      Widget wrap(Widget child) => UncontrolledProviderScope(
            container: container,
            child: EchoDeviceClassScope(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.windows,
                formFactor: DeviceFormFactor.desktop,
                orientation: ScreenOrientation.landscape,
              ),
              child: MaterialApp(
                theme: buildEchoTheme(
                  EchoStyleRegistry.resolve(brightness: Brightness.light),
                  Brightness.light,
                ),
                home: Scaffold(body: child),
              ),
            ),
          );

      // Dictation entry under synthetic `fr`
      await tester.pumpWidget(wrap(const DictationTabView(animateBreathing: false)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(DictationTabView), findsOneWidget);
      expect(find.textContaining('法语'), findsWidgets);

      // Flashcards view under synthetic `fr`
      await tester.pumpWidget(wrap(const FlashcardsView()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(FlashcardsView), findsOneWidget);

      // Intensive player view under synthetic `fr` with explicit semantic-unavailable state
      await tester.pumpWidget(
        wrap(
          IntensivePlayerView(
            request: const PlayerLaunchRequest(
              mediaId: 'fr-demo-1',
              title: 'Le Petit Film',
              sourceScheme: 'asset',
              sourceUri: 'assets/demo/fr.mp4',
              primaryLanguageCode: 'fr',
              primarySlotLabel: '主字幕 · fr',
              cues: <PlayerCueItem>[
                PlayerCueItem(
                  index: 0,
                  startMs: 0,
                  endMs: 2500,
                  text: "Bonjour l'ami!",
                ),
              ],
            ),
            onBack: () {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(IntensivePlayerView), findsOneWidget);
      expect(find.textContaining("Bonjour"), findsWidgets);
    },
  );
}
