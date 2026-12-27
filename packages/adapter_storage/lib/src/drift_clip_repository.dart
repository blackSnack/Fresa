import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';

/// Drift-backed implementation of [ClipRepository] confined to `adapter_storage`.
final class DriftClipRepository implements ClipRepository {
  DriftClipRepository({
    required this.db,
    required this.casStore,
    required this.extractor,
    this.eventBus,
  });

  final EchoDatabase db;
  final CasAssetStorePort casStore;
  final AudioExtractor extractor;
  final DomainEventBus? eventBus;

  @override
  Future<Result<ClipRecord, EchoError>> createClip({
    required String mediaId,
    required String sourceUri,
    required String languageCode,
    required String title,
    required int startMs,
    required int endMs,
    required String transcriptText,
    String translationText = '',
    List<ClipTranscriptSegment> segments = const <ClipTranscriptSegment>[],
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
      return const Err<ClipRecord, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '切片名称不能为空',
        ),
      );
    }
    if (endMs <= startMs) {
      return const Err<ClipRecord, EchoError>(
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
        return Err<ClipRecord, EchoError>(extractRes.errorOrNull!);
      }
      final extracted = extractRes.valueOrNull!;

      final blobRes = await casStore.putBytes(
        bytes: extracted.m4aBytes,
        mimeType: extracted.mimeType,
        extension: extracted.extension,
      );
      if (blobRes.isErr) {
        return Err<ClipRecord, EchoError>(blobRes.errorOrNull!);
      }
      final blob = blobRes.valueOrNull!;

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final clipId = UuidV7.generate();
      final cardId = UuidV7.generate();
      final dictationId = UuidV7.generate();

      final resolved = ClipTranscriptCodec.resolve(
        segments: segments,
        fallbackText: transcriptText,
        fallbackTranslation: translationText,
      );
      final effectiveTranscript = resolved.text;
      final effectiveTranslation = resolved.translation;
      final encodedTranscriptJson = resolved.json;

      await db.transaction(() async {
        await db.into(db.clips).insert(
              ClipsCompanion.insert(
                id: clipId,
                mediaId: Value(mediaId),
                languageCode: languageCode,
                title: trimmedTitle,
                startMs: startMs,
                endMs: endMs,
                transcriptJson: encodedTranscriptJson,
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
                  effectiveTranslation.isNotEmpty
                      ? effectiveTranslation
                      : effectiveTranscript,
                ),
                contextSentence: Value(effectiveTranscript),
                contextTrans: Value(effectiveTranslation),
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
                sentenceText: effectiveTranscript.isNotEmpty
                    ? effectiveTranscript
                    : trimmedTitle,
                translationText: Value(effectiveTranslation),
                audioBlobHash: Value(blob.sha256),
                updatedAt: now,
              ),
            );
      });

      final row = await (db.select(db.clips)
            ..where((t) => t.id.equals(clipId)))
          .getSingle();

      eventBus?.emit(
        ClipCreatedEvent(
          clipId: clipId,
          mediaId: mediaId,
          languageCode: languageCode,
        ),
      );
      return Ok<ClipRecord, EchoError>(
        ClipRecord(
          id: row.id,
          mediaId: row.mediaId,
          languageCode: row.languageCode,
          title: row.title,
          startMs: row.startMs,
          endMs: row.endMs,
          transcriptJson: row.transcriptJson,
          audioBlobHash: row.audioBlobHash,
          thumbBlobHash: row.thumbBlobHash,
          isSourceDetached: row.isSourceDetached,
          createdAt: row.createdAt,
          updatedAt: row.updatedAt,
        ),
      );
    } catch (e) {
      return Err<ClipRecord, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '保存精听切片失败',
          cause: e,
        ),
      );
    }
  }
}
