import 'dart:convert';
import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'support/test_dictionary_port.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('echo_comp_root_test_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Composition root & startup port self-check (F1-05)', () {
    test('verifyCompositionRootPorts fails fast when any required port is unbound', () {
      final bare = ProviderContainer();
      addTearDown(bare.dispose);

      expect(
        () => verifyCompositionRootPorts(bare),
        throwsA(isA<UnboundPortError>()),
      );

      final bundle = SqliteStorageBundle.open(rootDir: tempDir);
      addTearDown(bundle.closeAll);

      // Missing smartDeletePortProvider must throw UnboundPortError (no fallback).
      final missingOne = ProviderContainer(
        overrides: <Override>[
          activeStudyLibraryIdProvider.overrideWith((_) => StudyLibraryId.en),
          globalStoragePortProvider.overrideWithValue(bundle.globalStorage),
          studyLibraryLifecyclePortProvider.overrideWithValue(bundle.lifecycle),
          mediaLibraryPortProvider.overrideWithValue(bundle.mediaLibrary),
          containerAndGroupPortProvider.overrideWithValue(
            bundle.containerAndGroup,
          ),
          learningRecordPortProvider.overrideWithValue(bundle.learningRecords),
          assetLedgerPortProvider.overrideWithValue(bundle.assetLedger),
          personalFamiliarityStorePortProvider
              .overrideWithValue(bundle.personalFamiliarity),
          cueGlossCachePortProvider.overrideWithValue(bundle.cueGlossCache),
        ],
      );
      addTearDown(missingOne.dispose);

      expect(
        () => verifyCompositionRootPorts(missingOne),
        throwsA(
          isA<UnboundPortError>().having(
            (e) => e.portName,
            'portName',
            'smartDeletePort',
          ),
        ),
      );

      // buildRootProviderOverrides without initialActiveLibraryId must NOT
      // silently default activeStudyLibraryIdProvider.
      final missingActiveId = ProviderContainer(
        overrides: buildRootProviderOverrides(storageBundle: bundle, dictionaryAdaptersByLanguage: testEnDictionaryAdapters()),
      );
      addTearDown(missingActiveId.dispose);
      expect(
        () => verifyCompositionRootPorts(missingActiveId),
        throwsA(
          isA<UnboundPortError>().having(
            (e) => e.portName,
            'portName',
            'activeStudyLibraryId',
          ),
        ),
      );
    });

    test(
        'bootstrapEchoCompositionRoot opens only global.sqlite and active study_<lang>.sqlite, binds all ports, and hydrates startup prefs',
        () async {
      // Seed real global.sqlite + study_es.sqlite on disk before bootstrap.
      final seedBundle = SqliteStorageBundle.open(rootDir: tempDir);
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final setActiveRes =
          await seedBundle.globalStorage.setActiveLibraryId(StudyLibraryId.es);
      expect(
        setActiveRes.isOk,
        isTrue,
        reason: '${setActiveRes.errorOrNull} cause=${setActiveRes.errorOrNull?.cause}',
      );
      expect(
        (await seedBundle.globalStorage.setSetting(
          SettingsRepository.themeModeKey,
          jsonEncode('dark'),
        ))
            .isOk,
        isTrue,
      );
      expect(
        (await seedBundle.globalStorage.setSetting(
          SettingsRepository.localeKey,
          jsonEncode('en'),
        ))
            .isOk,
        isTrue,
      );
      expect(
        (await seedBundle.globalStorage.setSetting(
          SettingsRepository.nativeLanguageKey,
          jsonEncode('en'),
        ))
            .isOk,
        isTrue,
      );
      expect(
        (await seedBundle.globalStorage.setSetting(
          SettingsRepository.onboardingCompletedKey,
          jsonEncode(true),
        ))
            .isOk,
        isTrue,
      );
      expect(
        (await seedBundle.globalStorage.setSetting(
          SettingsRepository.styleIdKey,
          jsonEncode(EchoStyleRegistry.defaultStyleId),
        ))
            .isOk,
        isTrue,
      );
      expect(
        (await seedBundle.lifecycle.saveLanguageProfile(
          StudyLibraryId.es,
          LanguageProfileRecord(
            languageCode: 'es',
            levelLabel: 'B2',
            updatedAt: now,
          ),
        ))
            .isOk,
        isTrue,
      );
      expect(
        (await seedBundle.lifecycle.setLibrarySetting(
          StudyLibraryId.es,
          'vocab.prefs.es',
          jsonEncode(
            const VocabRecognitionPrefs(
              highlightUnfamiliar: false,
              blindRevealUnfamiliarOnly: true,
              autoAddToFlashcards: false,
            ).toJson(),
          ),
        ))
            .isOk,
        isTrue,
      );
      await seedBundle.closeAll();

      final root = await bootstrapEchoCompositionRoot(
          dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        storageRoot: tempDir,
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        animateDictationBreathing: false,
      );
      addTearDown(root.dispose);

      expect(root.activeLibraryId, StudyLibraryId.es);
      expect(root.container.read(activeStudyLibraryIdProvider), StudyLibraryId.es);
      expect(root.container.read(themeModeProvider), ThemeMode.dark);
      expect(root.container.read(localeProvider), const Locale('en'));
      expect(root.container.read(settingsNativeLanguageProvider), 'en');
      expect(root.container.read(onboardingCompletedProvider), isTrue);
      expect(root.container.read(activeCefrLevelProvider), CefrLevel.b2);
      expect(
        root.container.read(vocabRecognitionPrefsProvider).highlightUnfamiliar,
        isFalse,
      );
      expect(root.container.read(seedBundledDemoProvider), isFalse);

      // Every required port resolves cleanly without throwing.
      expect(() => verifyCompositionRootPorts(root.container), returnsNormally);

      // F2-03: non-English active library (es) exposes explicit unsupportedLanguage
      // across ContextGlossPort, player, and settings without pre-creating study_ja.sqlite.
      final avail = await root.container
          .read(activeLanguageResourcePackAvailabilityProvider.future);
      expect(avail.isAvailable, isFalse);
      expect(avail.unavailableReason, ResourceUnavailableReason.unsupportedLanguage);
      expect(
        root.container.read(playerBlindGlossPackAvailabilityProvider),
        equals(avail),
      );
      expect(
        root.container.read(settingsBlindGlossPackAvailabilityProvider),
        equals(avail),
      );
      final req = CueGlossRequest.create(
        subtitleRevision: SubtitleRevision.create(
          studyLanguage: StudyLibraryId.es,
          mediaId: 'm-es',
          primaryTrackBindingId: 'b-es',
          effectiveSubtitleDigest: 'd-es',
          glossLanguage: LanguageTag('zh-CN'),
          activeResourcePackVersion: null,
        ).valueOrNull!,
        cueId: 'cue-0',
        cueText: 'hola',
        userLevel: ObjectiveCefrLevel.a1,
        tokens: <CueTokenInput>[
          CueTokenInput.create(
            tokenIndex: 0,
            occurrenceIndex: 0,
            surface: 'hola',
            utf16Span: Utf16Span.create(start: 0, end: 4).valueOrNull!,
          ).valueOrNull!,
        ],
      ).valueOrNull!;
      final analyzeRes =
          await root.container.read(contextGlossPortProvider).analyzeCue(req);
      expect(analyzeRes.isErr, isTrue);
      expect(analyzeRes.errorOrNull?.code, EchoErrorCode.resourceUnavailable);
      expect(
        analyzeRes.errorOrNull?.cause,
        ResourceUnavailableReason.unsupportedLanguage,
      );

      final jaUninstallRes = await root.container
          .read(languageResourcePackPortProvider)
          .uninstallPack(StudyLibraryId.ja);
      expect(jaUninstallRes.isOk, isTrue);

      // Only global.sqlite and study_es.sqlite exist; unused languages and legacy DB are never created.
      expect(File(p.join(tempDir.path, 'global.sqlite')).existsSync(), isTrue);
      expect(File(p.join(tempDir.path, 'study_es.sqlite')).existsSync(), isTrue);
      expect(File(p.join(tempDir.path, 'study_en.sqlite')).existsSync(), isFalse);
      expect(File(p.join(tempDir.path, 'study_ja.sqlite')).existsSync(), isFalse);
      expect(File(p.join(tempDir.path, 'study_zh.sqlite')).existsSync(), isFalse);
      expect(File(p.join(tempDir.path, 'study_ko.sqlite')).existsSync(), isFalse);
      expect(
        File(p.join(tempDir.path, 'echo_speak.sqlite')).existsSync(),
        isFalse,
      );
    });

    test(
        'bootstrapEchoCompositionRoot rejects corrupt preference JSON instead of falling back silently',
        () async {
      final seedBundle = SqliteStorageBundle.open(rootDir: tempDir);
      final setThemeRes = await seedBundle.globalStorage.setSetting(
        SettingsRepository.themeModeKey,
        '{not-valid-json',
      );
      expect(setThemeRes.isOk, isTrue, reason: '${setThemeRes.errorOrNull}');
      await seedBundle.closeAll();

      await expectLater(
        () => bootstrapEchoCompositionRoot(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
          storageRoot: tempDir,
          mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
          hostOs: HostOperatingSystem.windows,
          hostFormFactor: DeviceFormFactor.desktop,
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test(
        'bootstrapEchoCompositionRoot rejects corrupt active study database without silent fallback',
        () async {
      final seedBundle = SqliteStorageBundle.open(rootDir: tempDir);
      final setRes =
          await seedBundle.globalStorage.setActiveLibraryId(StudyLibraryId.es);
      expect(setRes.isOk, isTrue, reason: '${setRes.errorOrNull}');
      await seedBundle.closeAll();

      final corruptFile = File(p.join(tempDir.path, 'study_es.sqlite'));
      await corruptFile.writeAsString('definitely not a valid sqlite file');

      await expectLater(
        () => bootstrapEchoCompositionRoot(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
          storageRoot: tempDir,
          mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
          hostOs: HostOperatingSystem.windows,
          hostFormFactor: DeviceFormFactor.desktop,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('study_es.sqlite'),
          ),
        ),
      );
    });
  });

  group('Non-blocking cold start & post-frame maintenance (F1-05)', () {
    testWidgets(
      'defers demo cleanup, level mirror backfill, and orphan sweep until after first frame',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        late File orphanFile;
        late EchoCompositionRoot root;
        await tester.runAsync(() async {
          final seedBundle = SqliteStorageBundle.open(rootDir: tempDir);
          final now = DateTime.now().toUtc().millisecondsSinceEpoch;
          await seedBundle.globalStorage.setActiveLibraryId(StudyLibraryId.en);
          await seedBundle.globalStorage.setSetting(
            SettingsRepository.onboardingCompletedKey,
            jsonEncode(true),
          );
          await seedBundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.en);
          final mediaRes = await seedBundle.mediaLibrary.importMediaItem(
            StudyLibraryId.en,
            const NewMediaItemRequest(
              mediaType: 'video',
              title: 'Sprite Fright 2021',
              sourceScheme: MediaSourceScheme.asset,
              sourceUri: DemoSeeder.demoAssetPath,
            ),
          );
          expect(mediaRes.isOk, isTrue);
          // Seed a second existing DB (es) whose mirror is missing in global.sqlite.
          await seedBundle.lifecycle.saveLanguageProfile(
            StudyLibraryId.es,
            LanguageProfileRecord(
              languageCode: 'es',
              levelLabel: 'B2',
              updatedAt: now,
            ),
          );
          expect(
            (await seedBundle.globalStorage.listLevelMirrors()).valueOrNull,
            isEmpty,
          );
          await seedBundle.closeAll();

          // Plant an orphan physical asset strictly inside PersistentAssets/en/.
          orphanFile = File(
            p.join(
              tempDir.path,
              'PersistentAssets',
              'en',
              'aa',
              '${'a' * 64}.m4a',
            ),
          );
          await orphanFile.parent.create(recursive: true);
          await orphanFile.writeAsBytes(const <int>[1, 2, 3, 4]);

          root = await bootstrapEchoCompositionRoot(
              dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            storageRoot: tempDir,
            mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
            hostOs: HostOperatingSystem.windows,
            hostFormFactor: DeviceFormFactor.desktop,
            animateDictationBreathing: false,
          );

          // Before first frame, zero maintenance actions ran.
          expect(root.postFrameMaintenanceFuture, isNull);
          expect(await orphanFile.exists(), isTrue);
          final preMirrors =
              (await root.bundle.globalStorage.listLevelMirrors()).valueOrNull!;
          expect(preMirrors, isEmpty);
        });
        addTearDown(() => tester.runAsync(root.dispose));

        final events = <String>[];
        final progressEvents = <TaskProgress>[];
        final progressSub =
            root.maintenanceProgressStream.listen(progressEvents.add);
        addTearDown(progressSub.cancel);
        var maintenanceStartedAfterFirstFrame = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          events.add('first_frame_callback');
        });
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: root.container,
            child: const EchoApp(),
          ),
        );
        // First frame completed and post-frame callback fired before maintenance.
        expect(events, <String>['first_frame_callback']);
        expect(root.postFrameMaintenanceFuture, isNull);

        // Execute post-frame maintenance on the real event loop (background SQLite
        // isolates + filesystem IO) immediately after frame 1.
        final report = await tester.runAsync(
          () => root.runPostFrameMaintenance(
            orphanMinAge: Duration.zero,
            onPhaseStarted: (phase) {
              if (events.contains('first_frame_callback')) {
                maintenanceStartedAfterFirstFrame = true;
              }
              events.add('phase:${phase.code}');
            },
          ),
        );
        await tester.pump();

        expect(maintenanceStartedAfterFirstFrame, isTrue);
        expect(events.first, 'first_frame_callback');
        expect(progressEvents.isNotEmpty, isTrue);
        expect(progressEvents.last.isDone, isTrue);
        expect(report, isNotNull);
        expect(report!.errors, isEmpty);
        expect(
          report.backfilledMirrorLanguages,
          containsAll(<String>['en', 'es']),
        );
        expect(report.orphanSweepReport?.deletedOrphanFileCount, 1);

        await tester.runAsync(() async {
          expect(await orphanFile.exists(), isFalse);
          final mirrors =
              (await root.bundle.globalStorage.listLevelMirrors()).valueOrNull!;
          final esMirror =
              mirrors.where((m) => m.languageCode == 'es').firstOrNull;
          expect(esMirror?.levelLabel, 'B2');
        });

        // Unused languages must NEVER be pre-created during mirror backfill.
        expect(
          File(p.join(tempDir.path, 'study_ja.sqlite')).existsSync(),
          isFalse,
        );
        expect(
          File(p.join(tempDir.path, 'study_zh.sqlite')).existsSync(),
          isFalse,
        );
        expect(
          File(p.join(tempDir.path, 'study_ko.sqlite')).existsSync(),
          isFalse,
        );
      },
    );

    test(
      'preserves legacy demo row when clips or flashcards reference it and deletes unused demo row when empty',
      () async {
        // Case A: demo row with zero clips & zero flashcards -> deleted.
        final unusedReport = await _runDemoCleanupScenario(
          rootDir: tempDir,
          seedClip: false,
          seedFlashcard: false,
        );
        expect(unusedReport.deletedLegacyDemo, isTrue);
        expect(unusedReport.preservedLegacyDemoWithRecords, isFalse);

        // Case B: demo row with a clip -> preserved untouched.
        final withClipDir =
            Directory.systemTemp.createTempSync('echo_comp_demo_clip_');
        addTearDown(() async {
          if (withClipDir.existsSync()) {
            await withClipDir.delete(recursive: true);
          }
        });
        final clipReport = await _runDemoCleanupScenario(
          rootDir: withClipDir,
          seedClip: true,
          seedFlashcard: false,
        );
        expect(clipReport.deletedLegacyDemo, isFalse);
        expect(clipReport.preservedLegacyDemoWithRecords, isTrue);

        // Case C: demo row with a flashcard -> preserved untouched.
        final withCardDir =
            Directory.systemTemp.createTempSync('echo_comp_demo_card_');
        addTearDown(() async {
          if (withCardDir.existsSync()) {
            await withCardDir.delete(recursive: true);
          }
        });
        final cardReport = await _runDemoCleanupScenario(
          rootDir: withCardDir,
          seedClip: false,
          seedFlashcard: true,
        );
        expect(cardReport.deletedLegacyDemo, isFalse);
        expect(cardReport.preservedLegacyDemoWithRecords, isTrue);
      },
    );
  });

  group('Composition root owned media adapter disposal (#131)', () {
    test('does not instantiate lazy media adapters when never read', () {
      var playbackCreated = 0;
      var thumbCreated = 0;
      final bundle = SqliteStorageBundle.open(rootDir: tempDir);
      addTearDown(bundle.closeAll);

      final container = ProviderContainer(
        overrides: <Override>[
          ...buildRootProviderOverrides(
            storageBundle: bundle,
            storageRoot: tempDir,
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            hostOs: HostOperatingSystem.windows,
            hostFormFactor: DeviceFormFactor.desktop,
            onOwnedPlaybackTransportCreated: (_) => playbackCreated++,
            onOwnedFrameThumbnailPortCreated: (_) => thumbCreated++,
          ),
        ],
      );
      container.dispose();

      expect(playbackCreated, 0);
      expect(thumbCreated, 0);
    });

    test('never claims ownership of externally injected media adapters', () async {
      var playbackCreated = 0;
      var thumbCreated = 0;
      final bundle = SqliteStorageBundle.open(rootDir: tempDir);
      addTearDown(bundle.closeAll);
      final injectedTransport = InMemoryPlaybackTransportPort();
      final injectedThumb = InMemoryFrameThumbnailPort();

      final container = ProviderContainer(
        overrides: <Override>[
          ...buildRootProviderOverrides(
            storageBundle: bundle,
            storageRoot: tempDir,
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            playbackTransport: injectedTransport,
            frameThumbnailPort: injectedThumb,
            hostOs: HostOperatingSystem.windows,
            hostFormFactor: DeviceFormFactor.desktop,
            onOwnedPlaybackTransportCreated: (_) => playbackCreated++,
            onOwnedFrameThumbnailPortCreated: (_) => thumbCreated++,
          ),
        ],
      );
      expect(container.read(playbackTransportPortProvider), same(injectedTransport));
      expect(container.read(frameThumbnailPortProvider), same(injectedThumb));
      container.dispose();

      expect(playbackCreated, 0);
      expect(thumbCreated, 0);
    });

    test('bootstrapEchoCompositionRoot.dispose is idempotent with injected media ports', () async {
      final root = await bootstrapEchoCompositionRoot(
        dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        storageRoot: tempDir,
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
      );
      await root.dispose();
      await root.dispose();
    });
  });
}

Future<PostFrameMaintenanceReport> _runDemoCleanupScenario({
  required Directory rootDir,
  required bool seedClip,
  required bool seedFlashcard,
}) async {
  final seedBundle = SqliteStorageBundle.open(rootDir: rootDir);
  final now = DateTime.now().toUtc().millisecondsSinceEpoch;
  await seedBundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.en);
  // Seed legacy demo media row directly via storage port (using legacy ID check
  // helper via raw test database? Wait: mediaLibrary.importMediaItem assigns UUIDv4,
  // so insert legacy row via CoreDatabase StudyLibraryDatabase in test fixture).
  await seedBundle.closeAll();

  final studyDb =
      await StudyLibraryDatabase.openFile(File(p.join(rootDir.path, 'study_en.sqlite')));
  await studyDb.into(studyDb.studyMediaItems).insert(
        StudyMediaItemsCompanion.insert(
          id: DemoSeeder.demoMediaId,
          mediaType: 'video',
          title: 'Sprite Fright 2021',
          sourceScheme: 'asset',
          sourceUri: DemoSeeder.demoAssetPath,
          createdAt: now,
          updatedAt: now,
        ),
      );
  if (seedClip) {
    final fakeSha = 'b' * 64;
    await studyDb.into(studyDb.studyAssetBlobs).insert(
          StudyAssetBlobsCompanion.insert(
            sha256: fakeSha,
            mimeType: 'audio/mp4',
            byteSize: 10,
            localRelPath: '',
            createdAt: now,
          ),
        );
    await studyDb.into(studyDb.studyClips).insert(
          StudyClipsCompanion.insert(
            id: 'clip-demo-keep',
            mediaId: const Value(DemoSeeder.demoMediaId),
            languageCode: 'en',
            title: 'Demo Clip',
            startMs: 0,
            endMs: 2000,
            transcriptJson: '{}',
            audioBlobHash: fakeSha,
            createdAt: now,
            updatedAt: now,
          ),
        );
  }
  if (seedFlashcard) {
    await studyDb.into(studyDb.studyFlashcards).insert(
          StudyFlashcardsCompanion.insert(
            id: 'card-demo-keep',
            languageCode: 'en',
            cardType: 'word',
            frontText: 'hello',
            mediaId: const Value(DemoSeeder.demoMediaId),
            dueAt: now,
            updatedAt: now,
          ),
        );
  }
  await studyDb.close();

  final root = await bootstrapEchoCompositionRoot(
      dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
    storageRoot: rootDir,
    mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
    hostOs: HostOperatingSystem.windows,
    hostFormFactor: DeviceFormFactor.desktop,
  );
  try {
    final report = await root.runPostFrameMaintenance(orphanMinAge: Duration.zero);
    final remaining = await root.bundle.mediaLibrary
        .getMediaItem(StudyLibraryId.en, DemoSeeder.demoMediaId);
    if (seedClip || seedFlashcard) {
      expect(remaining.valueOrNull, isNotNull);
    } else {
      expect(remaining.valueOrNull, isNull);
    }
    return report;
  } finally {
    await root.dispose();
  }
}
