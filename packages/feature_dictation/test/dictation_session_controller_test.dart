import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_dictation_ports.dart';

void main() {
  group('DictationSessionController (pure Dart)', () {
    late String activeLanguage;
    late StudyLibraryId activeLibrary;
    late InMemoryLearningRecordPort enRecords;
    late InMemoryLearningRecordPort jaRecords;
    late int attemptSeq;
    late DictationSessionController controller;

    DictationScheduler buildScheduler() => DictationScheduler.forStudyLibrary(
          libraryId: activeLibrary,
          learningRecords:
              activeLibrary == StudyLibraryId.en ? enRecords : jaRecords,
          snapshotPort: FakeSnapshotPort(),
        );

    setUp(() {
      activeLanguage = 'en';
      activeLibrary = StudyLibraryId.en;
      enRecords = InMemoryLearningRecordPort();
      jaRecords = InMemoryLearningRecordPort();
      attemptSeq = 0;
      controller = DictationSessionController(
        readActiveLanguage: () => activeLanguage,
        readScheduler: buildScheduler,
        nextAttemptId: () => 'attempt-${++attemptSeq}',
      );
    });

    tearDown(() {
      controller.dispose();
    });

    test(
      'rejects empty attemptId and keeps recordAttempt idempotent across retries with stable attemptId',
      () async {
        final now = DateTime.utc(2026, 12, 26, 4, 0).millisecondsSinceEpoch;
        await enRecords.saveDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-item-1',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Keep steady.',
            updatedAt: now,
          ),
        );
        final scheduler = buildScheduler();
        final badRes = await scheduler.recordAttempt(
          item: const DictationQueueItem(
            id: 'en-item-1',
            languageCode: 'en',
            sourceKind: DictationSourceKind.intensiveCue,
            sentenceText: 'Keep steady.',
          ),
          wasCorrect: false,
          attemptId: '   ',
        );
        expect(badRes.errorOrNull?.code, EchoErrorCode.invalidInput);

        final first = await scheduler.recordAttempt(
          item: const DictationQueueItem(
            id: 'en-item-1',
            languageCode: 'en',
            sourceKind: DictationSourceKind.intensiveCue,
            sentenceText: 'Keep steady.',
          ),
          wasCorrect: false,
          elapsedMs: 300,
          attemptId: 'stable-attempt-1',
        );
        final replay = await scheduler.recordAttempt(
          item: const DictationQueueItem(
            id: 'en-item-1',
            languageCode: 'en',
            sourceKind: DictationSourceKind.intensiveCue,
            sentenceText: 'Keep steady.',
          ),
          wasCorrect: false,
          elapsedMs: 300,
          attemptId: 'stable-attempt-1',
        );
        expect(first.isOk, isTrue);
        expect(replay.isOk, isTrue);

        final mistakes = enRecords.dictationItems.values
            .where((row) => row.sourceKind == 'mistake')
            .toList();
        expect(mistakes, hasLength(1));
        expect(mistakes.single.mistakeCount, 1);
        expect(enRecords.reviewLogs, hasLength(1));
        expect(enRecords.reviewLogs.single.id, 'stable-attempt-1');
      },
    );

    test(
      'retains stable attemptId across retry after failure and clears it when moving to the next item',
      () async {
        final now = DateTime.utc(2026, 12, 26, 4, 0).millisecondsSinceEpoch;
        await enRecords.saveDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-1',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'First sentence.',
            updatedAt: now + 10,
          ),
        );
        await enRecords.saveDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-2',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Second sentence.',
            updatedAt: now,
          ),
        );

        final start = await controller.startSession();
        expect(start, isA<DictationStartStarted>());
        expect(controller.stage, DictationSessionStage.zen);

        // Fail beforeRecord / context switch on sentence 1 -> attemptId untouched.
        activeLanguage = 'ja';
        controller.onActiveLanguageChanged();
        final mismatch = await controller.completeCurrentSentence(
          wasCorrect: false,
          elapsedMs: 100,
        );
        expect(mismatch, isA<DictationAttemptFailed>());
        expect(controller.itemIndex, 0);
        expect(controller.completedCount, 0);

        // Restore EN and commit sentence 1 -> uses attempt-1.
        activeLanguage = 'en';
        controller.onActiveLanguageChanged();
        final step1 = await controller.completeCurrentSentence(
          wasCorrect: false,
          elapsedMs: 120,
        );
        expect(step1, isA<DictationAttemptAdvanced>());
        expect((step1 as DictationAttemptAdvanced).enteredSummary, isFalse);
        expect(controller.itemIndex, 1);

        // Commit sentence 2 -> allocates fresh attempt-2 and enters Summary.
        final step2 = await controller.completeCurrentSentence(
          wasCorrect: true,
          elapsedMs: 150,
        );
        expect(step2, isA<DictationAttemptAdvanced>());
        expect((step2 as DictationAttemptAdvanced).enteredSummary, isTrue);
        expect(controller.stage, DictationSessionStage.summary);
        expect(enRecords.reviewLogs.map((l) => l.id).toList(), <String>[
          'attempt-1',
          'attempt-2',
        ]);

        // Switching to JA on EN Summary refuses missed-word save to JA.
        activeLibrary = StudyLibraryId.ja;
        controller.onLibraryChanged();
        activeLanguage = 'ja';
        controller.onActiveLanguageChanged();
        final refused = await controller.saveMissedWord('steady');
        expect(refused, isA<DictationSaveMissedFailed>());
        expect(jaRecords.flashcards, isEmpty);
        expect(enRecords.flashcards, isEmpty);
      },
    );

    test(
      'EN -> JA -> EN round-trip during in-flight wrong attempt ignores stale continuation and retry reuses attemptId idempotently',
      () async {
        final now = DateTime.utc(2026, 12, 26, 4, 0).millisecondsSinceEpoch;
        await enRecords.saveDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-rt',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Round trip.',
            updatedAt: now,
          ),
        );

        final start = await controller.startSession();
        expect(start, isA<DictationStartStarted>());

        final gate = Completer<void>();
        final inFlight = controller.completeCurrentSentence(
          wasCorrect: false,
          elapsedMs: 200,
          beforeRecord: () => gate.future,
        );

        // Switch EN -> JA -> EN while beforeRecord is suspended.
        activeLibrary = StudyLibraryId.ja;
        controller.onLibraryChanged();
        activeLanguage = 'ja';
        controller.onActiveLanguageChanged();
        activeLibrary = StudyLibraryId.en;
        controller.onLibraryChanged();
        activeLanguage = 'en';
        controller.onActiveLanguageChanged();

        gate.complete();
        expect(await inFlight, isA<DictationAttemptIgnored>());
        expect(controller.stage, DictationSessionStage.zen);
        expect(controller.completedCount, 0);
        expect(enRecords.reviewLogs, isEmpty);

        // Subsequent retry on EN succeeds using attempt-1 without double-increment.
        final retry = await controller.completeCurrentSentence(
          wasCorrect: false,
          elapsedMs: 250,
        );
        expect(retry, isA<DictationAttemptAdvanced>());
        expect(controller.stage, DictationSessionStage.summary);
        final mistakes = enRecords.dictationItems.values
            .where((row) => row.sourceKind == 'mistake')
            .toList();
        expect(mistakes, hasLength(1));
        expect(mistakes.single.mistakeCount, 1);
        expect(enRecords.reviewLogs.map((l) => l.id).toList(), <String>[
          'attempt-1',
        ]);
      },
    );
  });
}
