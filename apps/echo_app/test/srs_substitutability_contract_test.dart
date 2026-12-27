import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:engine_srs/engine_srs.dart'
    hide FlashcardCategory, FlashcardSettings;
import 'package:feature_dictation/feature_dictation.dart';
import 'package:feature_flashcards/feature_flashcards.dart'
    hide FlashcardStatusFilter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'support/test_dictionary_port.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_app_155_srs_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'composition root defaults to FsrsReviewScheduler and passes port verification',
    () async {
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

      expect(() => verifyCompositionRootPorts(root.container), returnsNormally);
      expect(
        root.container.read(reviewSchedulerPortProvider),
        isA<FsrsReviewScheduler>(),
      );
      expect(
        root.container.read(reviewSchedulerPortProvider).algorithmId,
        'fsrs',
      );
    },
  );

  test(
    'swapping ReviewSchedulerPort switches flashcards & dictation over real SqliteStorageBundle with zero feature changes and zero fake anchor rows',
    () async {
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

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final bundle = root.bundle;

      // Seed real study_en.sqlite media + subtitle + intensive + clip card.
      final mediaRes = await bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        const NewMediaItemRequest(
          mediaType: 'video',
          title: 'Contract Show',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: '/tmp/contract_show.mp4',
        ),
      );
      expect(mediaRes.isOk, isTrue);
      final media = mediaRes.valueOrNull!;

      const rawPayloadJson =
          '[{"index":0,"startMs":0,"endMs":2200,"text":"Stay calm and listen."}]';
      final subPayload = SubtitlePayloadRecord(
        sha256: 'a' * 64,
        payloadJson: rawPayloadJson,
        byteSize: rawPayloadJson.length,
        createdAt: now,
        updatedAt: now,
      );
      expect(
        (await bundle.mediaLibrary.saveSubtitleBinding(
          StudyLibraryId.en,
          SubtitleBindingRecord(
            id: 'sb-155-primary',
            mediaId: media.id,
            slot: SubtitleSlot.primaryTarget,
            originType: 'local_file',
            languageCode: 'en',
            fileBlobHash: subPayload.sha256,
            updatedAt: now,
          ),
          payload: subPayload,
        ))
            .isOk,
        isTrue,
      );

      expect(
        (await bundle.learningRecords.saveFlashcard(
          StudyLibraryId.en,
          FlashcardRecord(
            id: 'study-clip-card',
            languageCode: 'en',
            cardType: 'clip',
            frontText: 'Clip Front',
            contextSentence: 'Focus on the sound.',
            mediaId: media.id,
            dueAt: now,
            updatedAt: now + 50,
          ),
        ))
            .isOk,
        isTrue,
      );

      for (final scenario in const <({
        ReviewSchedulerPort scheduler,
        String expectedAlgoId,
        double minExpectedDays,
        double maxExpectedDays,
        String expectedEasyBadge,
      })>[
        (
          scheduler: FsrsReviewScheduler(),
          expectedAlgoId: 'fsrs',
          minExpectedDays: 3.9,
          maxExpectedDays: 4.1,
          expectedEasyBadge: '待复习 · 4 天',
        ),
        (
          scheduler: FixedIntervalReviewScheduler(),
          expectedAlgoId: 'fixed_interval',
          minExpectedDays: 0.95,
          maxExpectedDays: 1.5,
          expectedEasyBadge: '待复习 · 固定 1 天',
        ),
      ]) {
        final legacyDb = EchoDatabase.inMemory();
        addTearDown(legacyDb.close);

        await legacyDb.into(legacyDb.flashcards).insert(
              FlashcardsCompanion.insert(
                id: 'card-contract',
                languageCode: 'en',
                cardType: 'word',
                frontText: 'eloquent',
                backMeaning: const Value('雄辩的'),
                contextSentence: const Value('An eloquent speech.'),
                dueAt: now,
                updatedAt: now,
              ),
            );

        final overrides = <Override>[
          ...buildRootProviderOverrides(
              dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            database: legacyDb,
            storageBundle: bundle,
            initialActiveLibraryId: StudyLibraryId.en,
            reviewScheduler: scenario.scheduler,
            mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
            hostOs: HostOperatingSystem.windows,
            hostFormFactor: DeviceFormFactor.desktop,
            animateDictationBreathing: false,
          ),
          // Bind dictation directly to real StudyLibraryDatabase via ports.
          dictationLibraryIdProvider.overrideWithValue(StudyLibraryId.en),
          dictationLearningRecordPortProvider
              .overrideWithValue(bundle.learningRecords),
          dictationMediaLibraryPortProvider
              .overrideWithValue(bundle.mediaLibrary),
          dictationContainerAndGroupPortProvider
              .overrideWithValue(bundle.containerAndGroup),
          dictationStudyLibraryLifecyclePortProvider
              .overrideWithValue(bundle.lifecycle),
          dictationSubtitleSnapshotPortProvider
              .overrideWithValue(bundle.subtitleSnapshot),
        ];

        final container = ProviderContainer(overrides: overrides);
        addTearDown(container.dispose);

        // 1. Flashcard repository honors swapped ReviewSchedulerPort.
        final repo = container.read(flashcardRepositoryProvider);
        final postponedDue = now + const Duration(days: 3650).inMilliseconds;
        final postponedRes = await repo.postponeCard(
          cardId: 'card-contract',
          dueAtMs: postponedDue,
          nowMs: now,
        );
        expect(postponedRes.isOk, isTrue);
        expect(postponedRes.valueOrNull!.reps, 0);
        expect(postponedRes.valueOrNull!.lapses, 0);
        expect(await legacyDb.select(legacyDb.reviewLogs).get(), isEmpty);

        // Easy rating follows the swapped scheduler's interval & display badge.
        final easyRes = await repo.reviewCard(
          cardId: 'card-contract',
          rating: ReviewRating.easy,
          nowMs: now,
        );
        expect(easyRes.isOk, isTrue);
        final deltaDays =
            (easyRes.valueOrNull!.dueAt - now) / Duration.millisecondsPerDay;
        expect(deltaDays, greaterThanOrEqualTo(scenario.minExpectedDays));
        expect(deltaDays, lessThanOrEqualTo(scenario.maxExpectedDays));

        final loaded = (await repo.loadCards(
          languageCode: 'en',
          statusFilter: FlashcardStatusFilter.all,
          nowMs: now,
        ))
            .valueOrNull!;
        expect(
          '待复习 · ${loaded.single.scheduleDisplay.badgeLabel}',
          scenario.expectedEasyBadge,
        );

        // 2. Dictation scheduler over real StudyLibraryDatabase writes zero fake anchors.
        expect(
          container.read(reviewSchedulerPortProvider).algorithmId,
          scenario.expectedAlgoId,
        );
        final dictationScheduler = container.read(dictationSchedulerProvider);
        final batchRes = await dictationScheduler.scheduleBatch('en');
        expect(batchRes.isOk, isTrue);
        final snapCue = batchRes.valueOrNull!
            .singleWhere((e) => e.sentenceText == 'Stay calm and listen.');
        final clipCue = batchRes.valueOrNull!
            .singleWhere((e) => e.sentenceText == 'Focus on the sound.');

        expect(
          (await dictationScheduler.recordAttempt(
            item: snapCue,
            wasCorrect: false,
            elapsedMs: 1200,
          ))
              .isOk,
          isTrue,
        );
        expect(
          (await dictationScheduler.recordAttempt(
            item: clipCue,
            wasCorrect: true,
            elapsedMs: 900,
          ))
              .isOk,
          isTrue,
        );

        final allStudyCards =
            (await bundle.learningRecords.listFlashcards(StudyLibraryId.en))
                .valueOrNull!;
        expect(
          allStudyCards.any(
            (c) =>
                c.id.startsWith('dictation-anchor-') ||
                c.status == 'system_dictation',
          ),
          isFalse,
        );
        final studyLogs =
            (await bundle.learningRecords.listReviewLogs(StudyLibraryId.en))
                .valueOrNull!;
        expect(
          studyLogs.any(
            (l) =>
                l.targetKind == ReviewTargetKind.dictation &&
                l.cardId == null &&
                l.dictationItemId != null,
          ),
          isTrue,
        );
        expect(
          studyLogs.any(
            (l) =>
                l.targetKind == ReviewTargetKind.flashcard &&
                l.cardId == 'study-clip-card' &&
                l.sourceModule == 'dictation',
          ),
          isTrue,
        );
      }
    },
  );

  testWidgets(
    'frozen UI invariants stay intact (3-button footer, settings button, autoAddToFlashcards OFF)',
    (tester) async {
      final legacyDb = EchoDatabase.inMemory();
      addTearDown(legacyDb.close);
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await legacyDb.into(legacyDb.flashcards).insert(
            FlashcardsCompanion.insert(
              id: 'frozen-card',
              languageCode: 'en',
              cardType: 'word',
              frontText: 'steady',
              dueAt: now,
              updatedAt: now,
            ),
          );

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            ...buildRootProviderOverrides(
                dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
              database: legacyDb,
              reviewScheduler: const FixedIntervalReviewScheduler(),
              hostOs: HostOperatingSystem.windows,
              hostFormFactor: DeviceFormFactor.desktop,
            ),
            flashcardCategoryProvider.overrideWith((_) => FlashcardCategory.word),
          ],
          child: EchoDeviceClassScope(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.windows,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
            child: MaterialApp(
              theme: ThemeData.light().copyWith(
                extensions: <ThemeExtension<dynamic>>[
                  EchoStyleRegistry.cobaltLight,
                ],
              ),
              home: const Scaffold(body: FlashcardsView()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Frozen 3-button bottom bar + top-right settings button.
      expect(find.byKey(const ValueKey<String>('flashcard_action_easy')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('flashcard_action_flip')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('flashcard_action_forgot')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('flashcard_settings_btn')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('flashcard_action_more')),
          findsNothing);
      expect(
        find.byKey(const ValueKey<String>('flashcard_action_source_thumb')),
        findsNothing,
      );

      // Frozen preference defaults.
      expect(const VocabRecognitionPrefs().autoAddToFlashcards, isFalse);
      const fcDefaults = FlashcardSettings();
      expect(fcDefaults.autoPlayAudio, isTrue);
      expect(fcDefaults.sidebarDelete, isTrue);
      expect(fcDefaults.sidebarArchive, isTrue);
      expect(fcDefaults.sidebarDefinition, isTrue);
      expect(fcDefaults.sidebarNetwork, isFalse);
    },
  );
}
