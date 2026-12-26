import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_srs/engine_srs.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_dictation_ports.dart';

void main() {
  test(
      'forStudyLibrary schedules 3 sources, never inserts fake dictation-anchor-* flashcards, and satisfies review_logs targetKind contracts',
      () async {
    final now = DateTime.utc(2026, 6, 1, 10, 0).millisecondsSinceEpoch;
    final learningRecords = InMemoryLearningRecordPort();
    final lifecycle = InMemoryLifecyclePort();

    await learningRecords.saveFlashcard(
      StudyLibraryId.en,
      FlashcardRecord(
        id: 'card-clip-1',
        languageCode: 'en',
        cardType: 'clip',
        frontText: 'Detached Clip',
        contextSentence: 'Keep going forward.',
        dueAt: now,
        updatedAt: now + 30,
      ),
    );
    await learningRecords.saveDictationItem(
      StudyLibraryId.en,
      DictationItemRecord(
        id: 'int-1',
        languageCode: 'en',
        sourceKind: 'intensive',
        sentenceText: 'Brave hearts endure storms.',
        updatedAt: now + 20,
      ),
    );
    await learningRecords.saveDictationItem(
      StudyLibraryId.en,
      DictationItemRecord(
        id: 'mis-1',
        languageCode: 'en',
        sourceKind: 'mistake',
        sentenceText: 'Practice makes steady progress.',
        mistakeCount: 2,
        updatedAt: now + 10,
      ),
    );

    final snapshot = buildEffectiveSubtitleSnapshot(
      libraryId: StudyLibraryId.en,
      mediaId: 'ep-1',
      cefrLevel: 'B1',
      primary: const RawSubtitleTrackData(
        bindingId: 'pb-ep-1',
        languageCode: 'en',
        originType: 'local_file',
        offsetMs: 0,
        timelineMap: SubtitleTimelineMap(
          scale: 1.0,
          segments: <SubtitleTimelineSegment>[],
        ),
        rawCues: <ParsedSubtitleCue>[
          ParsedSubtitleCue(
            index: 0,
            startMs: 0,
            endMs: 2500,
            text: 'Snapshot cue arrives safely.',
          ),
        ],
        patches: <SubtitleCuePatchRecord>[],
      ),
      secondary: null,
    );

    final mediaLib = InMemoryMediaLibraryPort(
      entries: <LibraryEntrySummary>[
        LibraryEntrySummary(
          id: 'series-1',
          isContainer: true,
          mediaType: 'series',
          title: 'Show',
          sourceScheme: MediaSourceScheme.local,
          durationMs: 0,
          lastPositionMs: 0,
          updatedAt: now,
          sourceAvailability: MediaSourceAvailability.available,
        ),
      ],
      bindingsByMedia: <String, List<SubtitleBindingRecord>>{
        'ep-1': <SubtitleBindingRecord>[
          SubtitleBindingRecord(
            id: 'pb-ep-1',
            mediaId: 'ep-1',
            slot: SubtitleSlot.primaryTarget,
            originType: SubtitleOriginType.localFile.dbValue,
            languageCode: 'en',
            updatedAt: now + 5,
          ),
        ],
      },
    );
    final containerPort = InMemoryContainerPort(<String, LibrarySeriesDetail>{
      'series-1': LibrarySeriesDetail(
        container: MediaContainerRecord(
          id: 'series-1',
          kind: MediaContainerKind.series,
          title: 'Show',
          createdAt: now,
          updatedAt: now,
        ),
        resumeEpisodeIndex: 0,
        words: const <FlashcardRecord>[],
        clips: const <ClipRecord>[],
        episodes: <LibrarySeriesEpisode>[
          LibrarySeriesEpisode(
            item: MediaItemRecord(
              id: 'ep-1',
              mediaType: 'video',
              title: 'Ep 1',
              sourceScheme: MediaSourceScheme.local,
              sourceUri: '/tmp/ep1.mp4',
              createdAt: now,
              updatedAt: now,
            ),
            sourceAvailability: MediaSourceAvailability.available,
            primaryLanguageCode: 'en',
          ),
        ],
      ),
    });

    final scheduler = DictationScheduler.forStudyLibrary(
      libraryId: StudyLibraryId.en,
      learningRecords: learningRecords,
      mediaLibrary: mediaLib,
      containerAndGroup: containerPort,
      libraryLifecycle: lifecycle,
      dictionaryPort:
          TestCoreEnDictionaryPortAdapter(CoreEnDictionary.inMemory()),
      snapshotPort: FakeSnapshotPort(<String, EffectiveSubtitleSnapshot>{
        'ep-1': snapshot,
      }),
    );

    final batchRes = await scheduler.scheduleBatch('en');
    expect(batchRes.isOk, isTrue);
    final batch = batchRes.valueOrNull!;
    expect(
      batch.map((e) => e.sentenceText),
      containsAll(<String>[
        'Keep going forward.',
        'Brave hearts endure storms.',
        'Practice makes steady progress.',
        'Snapshot cue arrives safely.',
      ]),
    );

    // 1. Snapshot cue correct -> creates real intensive dictation item, logs dictation targetKind.
    final snapItem = batch
        .singleWhere((e) => e.sentenceText == 'Snapshot cue arrives safely.');
    expect(
      (await scheduler.recordAttempt(
        item: snapItem,
        wasCorrect: true,
        elapsedMs: 1100,
      ))
          .isOk,
      isTrue,
    );

    // 2. Snapshot cue wrong -> upserts mistake row, logs dictation targetKind.
    expect(
      (await scheduler.recordAttempt(
        item: snapItem,
        wasCorrect: false,
        elapsedMs: 1400,
      ))
          .isOk,
      isTrue,
    );

    // 3. Existing mistake item wrong -> increments mistakeCount, logs dictation targetKind.
    final mistakeItem = batch
        .singleWhere((e) => e.sentenceText == 'Practice makes steady progress.');
    expect(
      (await scheduler.recordAttempt(
        item: mistakeItem,
        wasCorrect: false,
        elapsedMs: 900,
      ))
          .isOk,
      isTrue,
    );
    expect(learningRecords.dictationItems['mis-1']!.mistakeCount, 3);

    // 4. Real clip flashcard wrong -> logs flashcard targetKind without mutating dueAt, adds mistake row.
    final clipItem =
        batch.singleWhere((e) => e.sentenceText == 'Keep going forward.');
    expect(
      (await scheduler.recordAttempt(
        item: clipItem,
        wasCorrect: false,
        elapsedMs: 1600,
      ))
          .isOk,
      isTrue,
    );
    expect(learningRecords.flashcards['card-clip-1']!.dueAt, now);

    // Assert zero fake dictation-anchor-* or system_dictation rows anywhere.
    expect(
      learningRecords.flashcards.values.any(
        (c) =>
            c.id.startsWith('dictation-anchor-') ||
            c.status == 'system_dictation',
      ),
      isFalse,
    );
    expect(learningRecords.reviewLogs, hasLength(4));
    expect(
      learningRecords.reviewLogs
          .where((l) => l.targetKind == ReviewTargetKind.dictation),
      hasLength(3),
    );
    expect(
      learningRecords.reviewLogs
          .where((l) => l.targetKind == ReviewTargetKind.flashcard),
      hasLength(1),
    );
    for (final log in learningRecords.reviewLogs) {
      expect(log.sourceModule, 'dictation');
      expect(log.cardId?.startsWith('dictation-anchor-') ?? false, isFalse);
    }

    // Missed words persist via LearningRecordPort with deduplication.
    final saved1 = await scheduler.saveMissedWordsToFlashcards(
      languageCode: 'en',
      words: const <String>['Resilient', 'resilient', 'brave'],
      contextSentence: 'Stay resilient and brave.',
    );
    expect(saved1.valueOrNull, 2);
    expect(
      learningRecords.flashcards.values
          .where((c) => c.cardType == 'word')
          .map((c) => c.frontText),
      containsAll(<String>['resilient', 'brave']),
    );
  });

  test(
      'forStudyLibrary rejects cross-library language codes and fails closed without lifecycle port on saveConfig',
      () async {
    final learningRecords = InMemoryLearningRecordPort();
    final scheduler = DictationScheduler.forStudyLibrary(
      libraryId: StudyLibraryId.en,
      learningRecords: learningRecords,
      snapshotPort: FakeSnapshotPort(const <String, EffectiveSubtitleSnapshot>{}),
    );

    expect((await scheduler.scheduleBatch('ja')).isErr, isTrue);
    expect(
      (await scheduler.saveConfig('en', const DictationDeckConfig())).isErr,
      isTrue,
    );
    expect(
      (await scheduler.saveMissedWordsToFlashcards(
        languageCode: 'ja',
        words: const <String>['学生'],
      ))
          .isErr,
      isTrue,
    );
  });

  test(
      'recordAttempt validates negative elapsedMs before mutating mistake pool and resolves clipId cards cleanly',
      () async {
    final now = DateTime.utc(2026, 6, 1, 12, 0).millisecondsSinceEpoch;
    final learningRecords = InMemoryLearningRecordPort();
    await learningRecords.saveFlashcard(
      StudyLibraryId.en,
      FlashcardRecord(
        id: 'card-by-clip',
        languageCode: 'en',
        cardType: 'clip',
        frontText: 'Clip Only',
        clipId: 'clip-42',
        dueAt: now,
        updatedAt: now,
      ),
    );
    final scheduler = DictationScheduler.forStudyLibrary(
      libraryId: StudyLibraryId.en,
      learningRecords: learningRecords,
      snapshotPort: FakeSnapshotPort(const <String, EffectiveSubtitleSnapshot>{}),
    );

    final negRes = await scheduler.recordAttempt(
      item: const DictationQueueItem(
        id: 'ephemeral-neg',
        languageCode: 'en',
        sourceKind: DictationSourceKind.intensiveCue,
        sentenceText: 'Must not write dirty mistake row.',
      ),
      wasCorrect: false,
      elapsedMs: -5,
    );
    expect(negRes.isErr, isTrue);
    expect(negRes.errorOrNull!.code, EchoErrorCode.invalidInput);
    expect(learningRecords.dictationItems, isEmpty);
    expect(learningRecords.reviewLogs, isEmpty);

    final clipOnlyRes = await scheduler.recordAttempt(
      item: const DictationQueueItem(
        id: 'clip-only-item',
        languageCode: 'en',
        sourceKind: DictationSourceKind.intensiveCue,
        clipId: 'clip-42',
        sentenceText: 'Matched via clipId.',
      ),
      wasCorrect: true,
      elapsedMs: 400,
    );
    expect(clipOnlyRes.isOk, isTrue);
    expect(learningRecords.reviewLogs, hasLength(1));
    expect(
      learningRecords.reviewLogs.single.targetKind,
      ReviewTargetKind.flashcard,
    );
    expect(learningRecords.reviewLogs.single.cardId, 'card-by-clip');
  });

  test(
      'dictationSchedulerProvider works seamlessly when reviewSchedulerPortProvider switches implementations',
      () async {
    for (final impl in const <ReviewSchedulerPort>[
      FsrsReviewScheduler(),
      FixedIntervalReviewScheduler(),
    ]) {
      final learningRecords = InMemoryLearningRecordPort();
      final container = ProviderContainer(
        overrides: <Override>[
          ...buildFakeDictationOverrides(learningRecords: learningRecords),
          reviewSchedulerPortProvider.overrideWithValue(impl),
        ],
      );
      addTearDown(container.dispose);

      final scheduler = container.read(dictationSchedulerProvider);
      final res = await scheduler.recordAttempt(
        item: const DictationQueueItem(
          id: 'ephemeral-cue-1',
          languageCode: 'en',
          sourceKind: DictationSourceKind.intensiveCue,
          sentenceText: 'Zero anchor rows.',
        ),
        wasCorrect: true,
        elapsedMs: 500,
      );
      expect(res.isOk, isTrue);
      expect(learningRecords.flashcards, isEmpty);
      expect(learningRecords.reviewLogs, hasLength(1));
      expect(
        learningRecords.reviewLogs.single.targetKind,
        ReviewTargetKind.dictation,
      );
    }
  });

  test('all dictation port placeholders fail fast with UnboundPortError (Rule #11)', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      () => container.read(dictationLibraryIdProvider),
      throwsA(isA<UnboundPortError>()),
    );
    expect(
      () => container.read(dictationLearningRecordPortProvider),
      throwsA(isA<UnboundPortError>()),
    );
    expect(
      () => container.read(dictationMediaLibraryPortProvider),
      throwsA(isA<UnboundPortError>()),
    );
    expect(
      () => container.read(dictationContainerAndGroupPortProvider),
      throwsA(isA<UnboundPortError>()),
    );
    expect(
      () => container.read(dictationStudyLibraryLifecyclePortProvider),
      throwsA(isA<UnboundPortError>()),
    );
    expect(
      () => container.read(dictationEventBusProvider),
      throwsA(isA<UnboundPortError>()),
    );
    expect(
      () => container.read(dictationCasAssetStoreProvider),
      throwsA(isA<UnboundPortError>()),
    );
    expect(
      () => container.read(dictationPronunciationProvider),
      throwsA(isA<UnboundPortError>()),
    );
    expect(
      () => container.read(dictationDictionaryPortProvider),
      throwsA(isA<UnboundPortError>()),
    );
    expect(
      () => container.read(dictationSubtitleSnapshotPortProvider),
      throwsA(isA<UnboundPortError>()),
    );
  });
}
