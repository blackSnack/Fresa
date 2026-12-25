import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_library/engine_library.dart';

import 'database_connection_pool.dart';
import 'sqlite_asset_ledger_helpers.dart';
import 'sqlite_error_mapper.dart';
import 'storage_mappers.dart';

/// Concrete [LearningRecordPort] maintaining independent `asset_blob_refs` rows
/// for clips, flashcards, and dictation items, and decoupled `review_logs`.
final class SqliteLearningRecordAdapter implements LearningRecordPort {
  SqliteLearningRecordAdapter({
    required this.pool,
    this.persistFiles = true,
  });

  final StorageDatabasePool pool;
  final bool persistFiles;

  Future<void> _attachLearningRefs(
    StudyLibraryDatabase db, {
    required AssetOwnerKind ownerKind,
    required String ownerId,
    required Iterable<String?> hashes,
  }) async {
    for (final raw in hashes) {
      final normalized = AssetLedgerTx.normalizeSha(raw);
      if (normalized != null) {
        await AssetLedgerTx.attachRef(
          db,
          blobSha256: normalized,
          ownerKind: ownerKind,
          ownerId: ownerId,
        );
      }
    }
  }

  Future<List<String>> _replaceOwnerRefsTx(
    StudyLibraryDatabase db, {
    required AssetOwnerKind ownerKind,
    required String ownerId,
    required Iterable<String?> previousHashes,
    required Iterable<String?> nextHashes,
  }) async {
    final prevSet = previousHashes
        .map(AssetLedgerTx.normalizeSha)
        .whereType<String>()
        .toSet();
    final nextSet = nextHashes
        .map(AssetLedgerTx.normalizeSha)
        .whereType<String>()
        .toSet();

    // Always attach new refs before releasing removed refs in the same tx.
    await _attachLearningRefs(
      db,
      ownerKind: ownerKind,
      ownerId: ownerId,
      hashes: nextSet,
    );
    final removed = prevSet.difference(nextSet);
    for (final sha in removed) {
      await AssetLedgerTx.releaseSpecificRef(
        db,
        blobSha256: sha,
        ownerKind: ownerKind,
        ownerId: ownerId,
      );
    }
    final reclaimed = await AssetLedgerTx.reclaimZeroRefBlobs(db, removed);
    return reclaimed.relPathsToDelete;
  }

  @override
  Future<Result<void, EchoError>> saveClip(
    StudyLibraryId libraryId,
    ClipRecord clip, {
    MediaTaskExpectation? expectation,
  }) async {
    final normalizedAudio = AssetLedgerTx.normalizeSha(clip.audioBlobHash)!;
    final normalizedThumb = AssetLedgerTx.normalizeSha(clip.thumbBlobHash);
    final normalized = ClipRecord(
      id: clip.id,
      mediaId: clip.mediaId,
      languageCode: clip.languageCode,
      title: clip.title,
      startMs: clip.startMs,
      endMs: clip.endMs,
      transcriptJson: clip.transcriptJson,
      audioBlobHash: normalizedAudio,
      thumbBlobHash: normalizedThumb,
      isSourceDetached: clip.isSourceDetached,
      createdAt: clip.createdAt,
      updatedAt: clip.updatedAt,
    );
    try {
      final relPaths = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          if (expectation != null) {
            await AssetLedgerTx.verifyTaskTargetOrThrow(
              db,
              libraryId,
              expectation,
              targetMediaId: normalized.mediaId,
              checkTargetMediaId: true,
            );
          }
          final prev = await (db.select(db.studyClips)
                ..where((t) => t.id.equals(normalized.id)))
              .getSingleOrNull();
          await db
              .into(db.studyClips)
              .insertOnConflictUpdate(StorageMappers.clipToCompanion(normalized));
          return _replaceOwnerRefsTx(
            db,
            ownerKind: AssetOwnerKind.clip,
            ownerId: normalized.id,
            previousHashes: prev == null
                ? const <String?>[]
                : <String?>[prev.audioBlobHash, prev.thumbBlobHash],
            nextHashes: <String?>[normalizedAudio, normalizedThumb],
          );
        }),
      );
      await AssetLedgerTx.deleteUnreferencedFilesAsync(
        pool,
        libraryId,
        relPaths,
        persistFiles: persistFiles,
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '保存切片失败'),
      );
    }
  }

  @override
  Future<Result<ClipRecord?, EchoError>> getClip(
    StudyLibraryId libraryId,
    String clipId,
  ) async {
    try {
      final row = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyClips)
              ..where((t) => t.id.equals(clipId)))
            .getSingleOrNull(),
      );
      return Ok<ClipRecord?, EchoError>(
        row == null ? null : StorageMappers.clipFromRow(row),
      );
    } catch (e) {
      return Err<ClipRecord?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取切片失败'),
      );
    }
  }

  @override
  Future<Result<List<ClipRecord>, EchoError>> listClips(
    StudyLibraryId libraryId, {
    String? mediaId,
  }) async {
    try {
      final rows = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) {
          final query = db.select(db.studyClips)
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]);
          if (mediaId != null) {
            query.where((t) => t.mediaId.equals(mediaId));
          }
          return query.get();
        },
      );
      return Ok<List<ClipRecord>, EchoError>(
        rows.map(StorageMappers.clipFromRow).toList(growable: false),
      );
    } catch (e) {
      return Err<List<ClipRecord>, EchoError>(
        mapStorageError(e, fallbackMessage: '读取切片列表失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> saveFlashcard(
    StudyLibraryId libraryId,
    FlashcardRecord card,
  ) async {
    final normalizedAudio = AssetLedgerTx.normalizeSha(card.audioBlobHash);
    final normalizedThumb = AssetLedgerTx.normalizeSha(card.thumbBlobHash);
    final normalized = FlashcardRecord(
      id: card.id,
      languageCode: card.languageCode,
      cardType: card.cardType,
      frontText: card.frontText,
      backMeaning: card.backMeaning,
      contextSentence: card.contextSentence,
      contextTrans: card.contextTrans,
      mediaId: card.mediaId,
      clipId: card.clipId,
      timestampMs: card.timestampMs,
      audioBlobHash: normalizedAudio,
      thumbBlobHash: normalizedThumb,
      cefrLevel: card.cefrLevel,
      status: card.status,
      fsrsStability: card.fsrsStability,
      fsrsDifficulty: card.fsrsDifficulty,
      dueAt: card.dueAt,
      reps: card.reps,
      lapses: card.lapses,
      updatedAt: card.updatedAt,
    );
    try {
      final relPaths = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final prev = await (db.select(db.studyFlashcards)
                ..where((t) => t.id.equals(normalized.id)))
              .getSingleOrNull();
          await db.into(db.studyFlashcards).insertOnConflictUpdate(
                StorageMappers.flashcardToCompanion(normalized),
              );
          return _replaceOwnerRefsTx(
            db,
            ownerKind: AssetOwnerKind.flashcard,
            ownerId: normalized.id,
            previousHashes: prev == null
                ? const <String?>[]
                : <String?>[prev.audioBlobHash, prev.thumbBlobHash],
            nextHashes: <String?>[normalizedAudio, normalizedThumb],
          );
        }),
      );
      await AssetLedgerTx.deleteUnreferencedFilesAsync(
        pool,
        libraryId,
        relPaths,
        persistFiles: persistFiles,
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '保存闪卡失败'),
      );
    }
  }

  @override
  Future<Result<FlashcardRecord?, EchoError>> getFlashcard(
    StudyLibraryId libraryId,
    String cardId,
  ) async {
    try {
      final row = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyFlashcards)
              ..where((t) => t.id.equals(cardId)))
            .getSingleOrNull(),
      );
      return Ok<FlashcardRecord?, EchoError>(
        row == null ? null : StorageMappers.flashcardFromRow(row),
      );
    } catch (e) {
      return Err<FlashcardRecord?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取闪卡失败'),
      );
    }
  }

  @override
  Future<Result<List<FlashcardRecord>, EchoError>> listFlashcards(
    StudyLibraryId libraryId, {
    String? status,
    String? cardType,
    String? mediaId,
  }) async {
    try {
      final rows = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) {
          final query = db.select(db.studyFlashcards)
            ..orderBy([(t) => OrderingTerm.asc(t.dueAt)]);
          if (status != null) query.where((t) => t.status.equals(status));
          if (cardType != null) query.where((t) => t.cardType.equals(cardType));
          if (mediaId != null) query.where((t) => t.mediaId.equals(mediaId));
          return query.get();
        },
      );
      return Ok<List<FlashcardRecord>, EchoError>(
        rows.map(StorageMappers.flashcardFromRow).toList(growable: false),
      );
    } catch (e) {
      return Err<List<FlashcardRecord>, EchoError>(
        mapStorageError(e, fallbackMessage: '读取闪卡列表失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> saveDictationItem(
    StudyLibraryId libraryId,
    DictationItemRecord item,
  ) async {
    final normalizedAudio = AssetLedgerTx.normalizeSha(item.audioBlobHash);
    final normalized = DictationItemRecord(
      id: item.id,
      languageCode: item.languageCode,
      sourceKind: item.sourceKind,
      mediaId: item.mediaId,
      clipId: item.clipId,
      cueIndex: item.cueIndex,
      sentenceText: item.sentenceText,
      translationText: item.translationText,
      audioBlobHash: normalizedAudio,
      mistakeCount: item.mistakeCount,
      lastPracticedAt: item.lastPracticedAt,
      updatedAt: item.updatedAt,
    );
    try {
      final relPaths = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final prev = await (db.select(db.studyDictationItems)
                ..where((t) => t.id.equals(normalized.id)))
              .getSingleOrNull();
          await db.into(db.studyDictationItems).insertOnConflictUpdate(
                StorageMappers.dictationItemToCompanion(normalized),
              );
          return _replaceOwnerRefsTx(
            db,
            ownerKind: AssetOwnerKind.dictation,
            ownerId: normalized.id,
            previousHashes:
                prev == null ? const <String?>[] : <String?>[prev.audioBlobHash],
            nextHashes: <String?>[normalizedAudio],
          );
        }),
      );
      await AssetLedgerTx.deleteUnreferencedFilesAsync(
        pool,
        libraryId,
        relPaths,
        persistFiles: persistFiles,
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '保存听写条目失败'),
      );
    }
  }

  @override
  Future<Result<DictationItemRecord?, EchoError>> getDictationItem(
    StudyLibraryId libraryId,
    String itemId,
  ) async {
    try {
      final row = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyDictationItems)
              ..where((t) => t.id.equals(itemId)))
            .getSingleOrNull(),
      );
      return Ok<DictationItemRecord?, EchoError>(
        row == null ? null : StorageMappers.dictationItemFromRow(row),
      );
    } catch (e) {
      return Err<DictationItemRecord?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取听写条目失败'),
      );
    }
  }

  @override
  Future<Result<List<DictationItemRecord>, EchoError>> listDictationItems(
    StudyLibraryId libraryId, {
    String? sourceKind,
    String? mediaId,
  }) async {
    try {
      final rows = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) {
          final query = db.select(db.studyDictationItems)
            ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);
          if (sourceKind != null) {
            query.where((t) => t.sourceKind.equals(sourceKind));
          }
          if (mediaId != null) {
            query.where((t) => t.mediaId.equals(mediaId));
          }
          return query.get();
        },
      );
      return Ok<List<DictationItemRecord>, EchoError>(
        rows.map(StorageMappers.dictationItemFromRow).toList(growable: false),
      );
    } catch (e) {
      return Err<List<DictationItemRecord>, EchoError>(
        mapStorageError(e, fallbackMessage: '读取听写条目列表失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> appendReviewLog(
    StudyLibraryId libraryId,
    ReviewLogRecord log,
  ) async {
    try {
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db
            .into(db.studyReviewLogs)
            .insert(StorageMappers.reviewLogToCompanion(log)),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '写入复习日志失败'),
      );
    }
  }

  @override
  Future<Result<List<ReviewLogRecord>, EchoError>> listReviewLogs(
    StudyLibraryId libraryId, {
    ReviewTargetKind? targetKind,
    String? targetId,
  }) async {
    try {
      final rows = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) {
          final query = db.select(db.studyReviewLogs)
            ..orderBy([(t) => OrderingTerm.desc(t.reviewedAt)]);
          if (targetKind != null) {
            query.where((t) => t.targetKind.equals(targetKind.dbValue));
          }
          if (targetId != null) {
            if (targetKind == ReviewTargetKind.dictation) {
              query.where((t) => t.dictationItemId.equals(targetId));
            } else if (targetKind == ReviewTargetKind.flashcard) {
              query.where((t) => t.cardId.equals(targetId));
            } else {
              query.where(
                (t) =>
                    t.cardId.equals(targetId) |
                    t.dictationItemId.equals(targetId),
              );
            }
          }
          return query.get();
        },
      );
      return Ok<List<ReviewLogRecord>, EchoError>(
        rows.map(StorageMappers.reviewLogFromRow).toList(growable: false),
      );
    } catch (e) {
      return Err<List<ReviewLogRecord>, EchoError>(
        mapStorageError(e, fallbackMessage: '读取复习日志失败'),
      );
    }
  }
}
