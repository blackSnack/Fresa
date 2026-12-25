import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';

import 'audio_extractor.dart';

/// Orchestrates M4A clip extraction -> SHA-256 CAS deduplication -> atomic DB
/// persistence across `clips`, `flashcards` (`clip`), and `dictation_items`,
/// then broadcasts [ClipCreatedEvent].
final class ClipRepository {
  ClipRepository({
    required this.db,
    required this.casStore,
    required this.extractor,
    this.eventBus,
  });

  final EchoDatabase db;
  final CasAssetStore casStore;
  final AudioExtractor extractor;
  final DomainEventBus? eventBus;

  Future<Result<Clip, EchoError>> createClip({
    required String mediaId,
    required String sourceUri,
    required String languageCode,
    required String title,
    required int startMs,
    required int endMs,
    required String transcriptText,
    String translationText = '',
    Map<String, String>? httpHeaders,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    bool preventClipping = true,
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      return const Err<Clip, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '切片名称不能为空',
        ),
      );
    }
    if (endMs <= startMs) {
      return const Err<Clip, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '结束时间必须大于开始时间',
        ),
      );
    }

    try {
      final extractRes = await extractor.extractClip(
        sourceUri: sourceUri,
        startMs: startMs,
        endMs: endMs,
        httpHeaders: httpHeaders,
        audioTrackId: audioTrackId,
        delayMs: delayMs,
        gainDb: gainDb,
        preventClipping: preventClipping,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
      if (extractRes.isErr) {
        return Err<Clip, EchoError>(extractRes.errorOrNull!);
      }
      final extracted = extractRes.valueOrNull!;

      final blobRes = await casStore.putBytes(
        bytes: extracted.m4aBytes,
        mimeType: extracted.mimeType,
        extension: extracted.extension,
      );
      if (blobRes.isErr) {
        return Err<Clip, EchoError>(blobRes.errorOrNull!);
      }
      final blob = blobRes.valueOrNull!;

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final clipId = UuidV7.generate();
      final cardId = UuidV7.generate();
      final dictationId = UuidV7.generate();

      await db.transaction(() async {
        await db.into(db.clips).insert(
              ClipsCompanion.insert(
                id: clipId,
                mediaId: Value(mediaId),
                languageCode: languageCode,
                title: trimmedTitle,
                startMs: startMs,
                endMs: endMs,
                transcriptJson: jsonEncode(<String, dynamic>{
                  'text': transcriptText,
                  'translation': translationText,
                }),
                audioBlobHash: blob.sha256,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db.into(db.flashcards).insert(
              FlashcardsCompanion.insert(
                id: cardId,
                languageCode: languageCode,
                cardType: 'clip',
                frontText: trimmedTitle,
                backMeaning: Value(
                  translationText.isNotEmpty ? translationText : transcriptText,
                ),
                contextSentence: Value(transcriptText),
                contextTrans: Value(translationText),
                mediaId: Value(mediaId),
                clipId: Value(clipId),
                timestampMs: Value(startMs),
                audioBlobHash: Value(blob.sha256),
                dueAt: now,
                updatedAt: now,
              ),
            );
        await db.into(db.dictationItems).insert(
              DictationItemsCompanion.insert(
                id: dictationId,
                languageCode: languageCode,
                sourceKind: 'intensive',
                mediaId: Value(mediaId),
                clipId: Value(clipId),
                sentenceText: transcriptText.isNotEmpty
                    ? transcriptText
                    : trimmedTitle,
                translationText: Value(translationText),
                audioBlobHash: Value(blob.sha256),
                updatedAt: now,
              ),
            );
      });

      final created = await (db.select(db.clips)
            ..where((t) => t.id.equals(clipId)))
          .getSingle();

      eventBus?.emit(
        ClipCreatedEvent(
          clipId: clipId,
          mediaId: mediaId,
          languageCode: languageCode,
        ),
      );
      return Ok<Clip, EchoError>(created);
    } catch (e) {
      return Err<Clip, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '保存精听切片失败',
          cause: e,
        ),
      );
    }
  }
}
