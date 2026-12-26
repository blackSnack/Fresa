import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_test/flutter_test.dart';

final class _InMemoryFlashcardRecords implements LearningRecordPort {
  final List<FlashcardRecord> cards = <FlashcardRecord>[];
  StudyLibraryId? lastLibraryId;
  bool failList = false;
  bool failSave = false;

  @override
  Future<Result<List<FlashcardRecord>, EchoError>> listFlashcards(
    StudyLibraryId libraryId, {
    String? status,
    String? cardType,
    String? mediaId,
  }) async {
    lastLibraryId = libraryId;
    if (failList) {
      return const Err<List<FlashcardRecord>, EchoError>(
        EchoError(code: EchoErrorCode.storageError, message: '读取闪卡失败'),
      );
    }
    return Ok<List<FlashcardRecord>, EchoError>(
      cards
          .where((c) =>
              c.languageCode == libraryId.value &&
              (status == null || c.status == status) &&
              (cardType == null || c.cardType == cardType) &&
              (mediaId == null || c.mediaId == mediaId))
          .toList(growable: false),
    );
  }

  @override
  Future<Result<void, EchoError>> saveFlashcard(
    StudyLibraryId libraryId,
    FlashcardRecord card,
  ) async {
    lastLibraryId = libraryId;
    if (failSave) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.storageError, message: '写入闪卡失败'),
      );
    }
    cards.add(card);
    return const Ok<void, EchoError>(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected: ${invocation.memberName}');
}

void main() {
  const cue = PlayerCueItem(
    index: 1,
    startMs: 4200,
    endMs: 7600,
    text: '  Hold on, the gate is open.  ',
    translation: '  等一下，门开着。  ',
  );

  test('#137 saves subtitle flashcard into explicit libraryId and deduplicates repeats',
      () async {
    final records = _InMemoryFlashcardRecords();
    final eventBus = DomainEventBus();
    final savedEvents = <FlashcardSavedEvent>[];
    final sub = eventBus.on<FlashcardSavedEvent>().listen(savedEvents.add);
    addTearDown(() async {
      await sub.cancel();
      await eventBus.dispose();
    });
    final useCase = SentenceFlashcardUseCase(
      learningRecords: records,
      eventBus: eventBus,
      nowMs: () => 1700000000000,
    );

    final first = await useCase.saveCueToFlashcard(
      libraryId: StudyLibraryId.en,
      mediaId: 'm-1',
      cue: cue,
      isPrimaryLanguageMismatch: false,
    );
    await Future<void>.delayed(Duration.zero);
    expect(first.isOk, isTrue);
    expect(first.valueOrNull!.alreadyExists, isFalse);
    expect(records.lastLibraryId, StudyLibraryId.en);
    expect(records.cards, hasLength(1));
    final saved = records.cards.single;
    expect(saved.cardType, 'subtitle');
    expect(saved.frontText, 'Hold on, the gate is open.');
    expect(saved.backMeaning, '等一下，门开着。');
    expect(saved.contextSentence, 'Hold on, the gate is open.');
    expect(saved.contextTrans, '等一下，门开着。');
    expect(saved.mediaId, 'm-1');
    expect(saved.timestampMs, 4200);
    expect(savedEvents, hasLength(1));
    expect(savedEvents.single.cardId, saved.id);
    expect(savedEvents.single.libraryId, StudyLibraryId.en);
    expect(savedEvents.single.cardType, 'subtitle');

    final dup = await useCase.saveCueToFlashcard(
      libraryId: StudyLibraryId.en,
      mediaId: 'm-1',
      cue: cue,
      isPrimaryLanguageMismatch: false,
    );
    await Future<void>.delayed(Duration.zero);
    expect(dup.isOk, isTrue);
    expect(dup.valueOrNull!.alreadyExists, isTrue);
    expect(records.cards, hasLength(1));
    expect(savedEvents, hasLength(1));
  });

  test('#137 rejects mismatched subtitle language and surfaces storage errors',
      () async {
    final records = _InMemoryFlashcardRecords();
    final eventBus = DomainEventBus();
    final savedEvents = <FlashcardSavedEvent>[];
    final sub = eventBus.on<FlashcardSavedEvent>().listen(savedEvents.add);
    addTearDown(() async {
      await sub.cancel();
      await eventBus.dispose();
    });
    final useCase = SentenceFlashcardUseCase(
      learningRecords: records,
      eventBus: eventBus,
    );

    final mismatch = await useCase.saveCueToFlashcard(
      libraryId: StudyLibraryId.ja,
      mediaId: 'm-1',
      cue: cue,
      isPrimaryLanguageMismatch: true,
    );
    await Future<void>.delayed(Duration.zero);
    expect(mismatch.isErr, isTrue);
    expect(mismatch.errorOrNull!.message, contains('不匹配'));
    expect(records.cards, isEmpty);
    expect(savedEvents, isEmpty);

    records.failSave = true;
    final saveFail = await useCase.saveCueToFlashcard(
      libraryId: StudyLibraryId.en,
      mediaId: 'm-1',
      cue: cue,
      isPrimaryLanguageMismatch: false,
    );
    await Future<void>.delayed(Duration.zero);
    expect(saveFail.isErr, isTrue);
    expect(saveFail.errorOrNull!.message, '写入闪卡失败');
    expect(records.cards, isEmpty);
    expect(savedEvents, isEmpty);
  });
}
