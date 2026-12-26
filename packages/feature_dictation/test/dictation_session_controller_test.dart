import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_dictation_ports.dart';

final class _FaultyAtomicLearningRecordPort implements LearningRecordPort {
  _FaultyAtomicLearningRecordPort(this._delegate);

  final InMemoryLearningRecordPort _delegate;
  EchoError? nextPostCommitError;
  bool holdAfterCommit = false;
  Completer<void>? enteredPostCommit;
  final List<Completer<void>> postCommitGates = <Completer<void>>[];

  @override
  Future<Result<void, EchoError>> saveDictationAttemptAtomically(
    StudyLibraryId libraryId, {
    DictationItemRecord? dictationItem,
    required ReviewLogRecord reviewLog,
  }) async {
    final res = await _delegate.saveDictationAttemptAtomically(
      libraryId,
      dictationItem: dictationItem,
      reviewLog: reviewLog,
    );
    if (res.isErr) return res;
    if (holdAfterCommit) {
      holdAfterCommit = false;
      final gate = Completer<void>();
      postCommitGates.add(gate);
      enteredPostCommit?.complete();
      await gate.future;
    }
    final err = nextPostCommitError;
    if (err != null) {
      nextPostCommitError = null;
      return Err<void, EchoError>(err);
    }
    return res;
  }

  @override
  Future<Result<void, EchoError>> saveDictationItem(
    StudyLibraryId libraryId,
    DictationItemRecord item,
  ) =>
      _delegate.saveDictationItem(libraryId, item);

  @override
  Future<Result<DictationItemRecord?, EchoError>> getDictationItem(
    StudyLibraryId libraryId,
    String itemId,
  ) =>
      _delegate.getDictationItem(libraryId, itemId);

  @override
  Future<Result<List<DictationItemRecord>, EchoError>> listDictationItems(
    StudyLibraryId libraryId, {
    String? sourceKind,
    String? mediaId,
  }) =>
      _delegate.listDictationItems(
        libraryId,
        sourceKind: sourceKind,
        mediaId: mediaId,
      );

  @override
  Future<Result<FlashcardRecord?, EchoError>> getFlashcard(
    StudyLibraryId libraryId,
    String cardId,
  ) =>
      _delegate.getFlashcard(libraryId, cardId);

  @override
  Future<Result<List<FlashcardRecord>, EchoError>> listFlashcards(
    StudyLibraryId libraryId, {
    String? status,
    String? cardType,
    String? mediaId,
  }) =>
      _delegate.listFlashcards(
        libraryId,
        status: status,
        cardType: cardType,
        mediaId: mediaId,
      );

  @override
  Future<Result<void, EchoError>> saveFlashcard(
    StudyLibraryId libraryId,
    FlashcardRecord card,
  ) =>
      _delegate.saveFlashcard(libraryId, card);

  @override
  Future<Result<void, EchoError>> appendReviewLog(
    StudyLibraryId libraryId,
    ReviewLogRecord log,
  ) =>
      _delegate.appendReviewLog(libraryId, log);

  @override
  Future<Result<List<ReviewLogRecord>, EchoError>> listReviewLogs(
    StudyLibraryId libraryId, {
    ReviewTargetKind? targetKind,
    String? targetId,
  }) =>
      _delegate.listReviewLogs(
        libraryId,
        targetKind: targetKind,
        targetId: targetId,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
        'Unexpected call: ${invocation.memberName}',
      );
}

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

    test(
      'lost-ack retry replays original immutable attempt even when caller flips wasCorrect or elapsedMs',
      () async {
        final faultyEn = _FaultyAtomicLearningRecordPort(enRecords);
        final localController = DictationSessionController(
          readActiveLanguage: () => activeLanguage,
          readScheduler: () => DictationScheduler.forStudyLibrary(
            libraryId: activeLibrary,
            learningRecords:
                activeLibrary == StudyLibraryId.en ? faultyEn : jaRecords,
            snapshotPort: FakeSnapshotPort(),
          ),
          nextAttemptId: () => 'attempt-${++attemptSeq}',
        );
        addTearDown(localController.dispose);

        final now = DateTime.utc(2026, 12, 26, 4, 0).millisecondsSinceEpoch;
        await enRecords.saveDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-immutable-1',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Stay brave.',
            updatedAt: now,
          ),
        );

        expect(await localController.startSession(), isA<DictationStartStarted>());

        faultyEn.nextPostCommitError = const EchoError(
          code: EchoErrorCode.storageError,
          message: 'lost ack after commit',
        );
        final first = await localController.completeCurrentSentence(
          wasCorrect: false,
          elapsedMs: 320,
        );
        expect(first, isA<DictationAttemptFailed>());
        expect(localController.stage, DictationSessionStage.zen);

        // Retry passes flipped wasCorrect=true & different elapsedMs; controller
        // must replay the original immutable wrong attempt (rating=1).
        final retry = await localController.completeCurrentSentence(
          wasCorrect: true,
          elapsedMs: 9999,
        );
        expect(retry, isA<DictationAttemptAdvanced>());
        expect(localController.stage, DictationSessionStage.summary);
        expect(localController.cleanFirstTryCount, 0);
        expect(localController.completedCount, 1);

        final mistakes = enRecords.dictationItems.values
            .where((row) => row.sourceKind == 'mistake')
            .toList();
        expect(mistakes, hasLength(1));
        expect(mistakes.single.mistakeCount, 1);
        expect(enRecords.reviewLogs, hasLength(1));
        expect(enRecords.reviewLogs.single.id, 'attempt-1');
        expect(enRecords.reviewLogs.single.rating, ReviewRating.forgot.value);
        expect(enRecords.reviewLogs.single.elapsedMs, 320);
      },
    );

    test(
      'EN -> JA -> EN round-trip after post-commit in-flight attempt replays original immutable outcome on flipped retry',
      () async {
        final faultyEn = _FaultyAtomicLearningRecordPort(enRecords);
        final localController = DictationSessionController(
          readActiveLanguage: () => activeLanguage,
          readScheduler: () => DictationScheduler.forStudyLibrary(
            libraryId: activeLibrary,
            learningRecords:
                activeLibrary == StudyLibraryId.en ? faultyEn : jaRecords,
            snapshotPort: FakeSnapshotPort(),
          ),
          nextAttemptId: () => 'attempt-${++attemptSeq}',
        );
        addTearDown(localController.dispose);

        final now = DateTime.utc(2026, 12, 26, 4, 0).millisecondsSinceEpoch;
        await enRecords.saveDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-rt-post-commit',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Round trip commit.',
            updatedAt: now,
          ),
        );

        expect(await localController.startSession(), isA<DictationStartStarted>());

        faultyEn.holdAfterCommit = true;
        faultyEn.enteredPostCommit = Completer<void>();
        final inFlight = localController.completeCurrentSentence(
          wasCorrect: false,
          elapsedMs: 410,
        );
        await faultyEn.enteredPostCommit!.future;
        expect(faultyEn.postCommitGates, hasLength(1));

        // Round-trip EN -> JA -> EN after the SQLite write committed but before returning.
        activeLibrary = StudyLibraryId.ja;
        localController.onLibraryChanged();
        activeLanguage = 'ja';
        localController.onActiveLanguageChanged();
        activeLibrary = StudyLibraryId.en;
        localController.onLibraryChanged();
        activeLanguage = 'en';
        localController.onActiveLanguageChanged();

        faultyEn.postCommitGates.single.complete();
        expect(await inFlight, isA<DictationAttemptIgnored>());
        expect(localController.stage, DictationSessionStage.zen);
        expect(enRecords.reviewLogs, hasLength(1));

        // Retry with flipped wasCorrect=true must replay the original wrong attempt cleanly.
        final retry = await localController.completeCurrentSentence(
          wasCorrect: true,
          elapsedMs: 888,
        );
        expect(retry, isA<DictationAttemptAdvanced>());
        expect(localController.stage, DictationSessionStage.summary);
        expect(localController.cleanFirstTryCount, 0);
        expect(localController.completedCount, 1);

        final mistakes = enRecords.dictationItems.values
            .where((row) => row.sourceKind == 'mistake')
            .toList();
        expect(mistakes, hasLength(1));
        expect(mistakes.single.mistakeCount, 1);
        expect(enRecords.reviewLogs, hasLength(1));
        expect(enRecords.reviewLogs.single.id, 'attempt-1');
        expect(enRecords.reviewLogs.single.rating, ReviewRating.forgot.value);
        expect(enRecords.reviewLogs.single.elapsedMs, 410);
      },
    );
  });
}
