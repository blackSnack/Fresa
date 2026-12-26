import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';

import 'player_models.dart';

/// Outcome returned after attempting to persist a subtitle cue as a flashcard.
final class SentenceFlashcardSaveResult {
  const SentenceFlashcardSaveResult({
    required this.card,
    required this.alreadyExists,
  });

  final FlashcardRecord card;
  final bool alreadyExists;
}

/// Pure-Dart use case backing Single-Sentence Study's "添加到闪卡" action (#137).
///
/// Persists a `cardType = 'subtitle'` [FlashcardRecord] into the explicitly
/// addressed [StudyLibraryId] with duplicate checking and mismatch protection,
/// returning explicit errors instead of fake success toasts.
final class SentenceFlashcardUseCase {
  const SentenceFlashcardUseCase({
    required this.learningRecords,
    this.eventBus,
    this.nowMs,
  });

  final LearningRecordPort learningRecords;
  final DomainEventBus? eventBus;
  final int Function()? nowMs;

  Future<Result<SentenceFlashcardSaveResult, EchoError>> saveCueToFlashcard({
    required StudyLibraryId libraryId,
    required String mediaId,
    required PlayerCueItem cue,
    required bool isPrimaryLanguageMismatch,
  }) async {
    if (isPrimaryLanguageMismatch) {
      return const Err<SentenceFlashcardSaveResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '主字幕语种与当前学习语库不匹配，已暂停新建闪卡',
        ),
      );
    }
    final trimmedMediaId = mediaId.trim();
    if (trimmedMediaId.isEmpty) {
      return const Err<SentenceFlashcardSaveResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '媒体标识不能为空，无法添加到闪卡',
        ),
      );
    }
    final frontText = cue.text.trim();
    if (frontText.isEmpty) {
      return const Err<SentenceFlashcardSaveResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '当前字幕内容为空，无法添加到闪卡',
        ),
      );
    }
    final translation = cue.translation.trim();

    final existingRes = await learningRecords.listFlashcards(
      libraryId,
      status: 'active',
      cardType: 'subtitle',
      mediaId: trimmedMediaId,
    );
    if (existingRes.isErr) {
      return Err<SentenceFlashcardSaveResult, EchoError>(
        existingRes.errorOrNull!,
      );
    }
    for (final existing in existingRes.valueOrNull!) {
      if (existing.timestampMs == cue.startMs &&
          existing.frontText.trim() == frontText) {
        return Ok<SentenceFlashcardSaveResult, EchoError>(
          SentenceFlashcardSaveResult(card: existing, alreadyExists: true),
        );
      }
    }

    final timestamp =
        nowMs?.call() ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    final card = FlashcardRecord(
      id: UuidV7.generate(),
      languageCode: libraryId.value,
      cardType: 'subtitle',
      frontText: frontText,
      backMeaning: translation,
      contextSentence: frontText,
      contextTrans: translation,
      mediaId: trimmedMediaId,
      timestampMs: cue.startMs,
      dueAt: timestamp,
      updatedAt: timestamp,
    );
    final saveRes = await learningRecords.saveFlashcard(libraryId, card);
    if (saveRes.isErr) {
      return Err<SentenceFlashcardSaveResult, EchoError>(saveRes.errorOrNull!);
    }
    eventBus?.emit(
      FlashcardSavedEvent(
        cardId: card.id,
        libraryId: libraryId,
        cardType: card.cardType,
      ),
    );
    return Ok<SentenceFlashcardSaveResult, EchoError>(
      SentenceFlashcardSaveResult(card: card, alreadyExists: false),
    );
  }
}
