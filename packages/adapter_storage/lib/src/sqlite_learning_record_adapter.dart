import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:engine_library/engine_library.dart';

import 'database_connection_pool.dart';
import 'sqlite_asset_ledger_helpers.dart';
import 'sqlite_error_mapper.dart';
import 'storage_mappers.dart';
import 'storage_paths.dart';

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

  static final RegExp _safeExtensionPattern = RegExp(r'^[a-zA-Z0-9]+$');

  @override
  Future<Result<AtomicClipCommitResult, EchoError>> saveClipBundleAtomically(
    StudyLibraryId libraryId,
    AtomicClipCommitRequest request, {
    MediaTaskExpectation? expectation,
  }) async {
    final audioBytes = Uint8List.fromList(request.audioBytes);
    if (audioBytes.isEmpty) {
      return const Err<AtomicClipCommitResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '切片音频数据不能为空',
        ),
      );
    }
    final normalizedMimeType = request.mimeType.trim();
    if (normalizedMimeType.isEmpty) {
      return const Err<AtomicClipCommitResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '切片 MIME 类型不能为空',
        ),
      );
    }
    final cleanExt = request.extension.startsWith('.')
        ? request.extension.substring(1).trim().toLowerCase()
        : request.extension.trim().toLowerCase();
    if (cleanExt.isEmpty || !_safeExtensionPattern.hasMatch(cleanExt)) {
      return Err<AtomicClipCommitResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '非法切片文件扩展名：${request.extension}',
        ),
      );
    }
    final clip = request.clip;
    final card = request.flashcard;
    final dictation = request.dictationItem;
    if (clip.id.trim().isEmpty ||
        card.id.trim().isEmpty ||
        dictation.id.trim().isEmpty) {
      return const Err<AtomicClipCommitResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '切片、闪卡与听写条目 ID 不能为空',
        ),
      );
    }
    if (clip.endMs <= clip.startMs) {
      return const Err<AtomicClipCommitResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '结束时间必须大于开始时间',
        ),
      );
    }
    if (card.clipId != clip.id || dictation.clipId != clip.id) {
      return const Err<AtomicClipCommitResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '闪卡与听写条目的 clipId 必须与切片 ID 一致',
        ),
      );
    }
    if (card.mediaId != clip.mediaId || dictation.mediaId != clip.mediaId) {
      return const Err<AtomicClipCommitResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '切片、闪卡与听写条目的 mediaId 必须一致',
        ),
      );
    }
    if (expectation != null) {
      if (expectation.libraryId != libraryId) {
        return const Err<AtomicClipCommitResult, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '任务目标学习语库与写入库不一致',
          ),
        );
      }
      if (expectation.mediaId != clip.mediaId) {
        return const Err<AtomicClipCommitResult, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '任务目标媒体与写入条目不一致',
          ),
        );
      }
    }
    if (clip.languageCode.trim().toLowerCase() != libraryId.value ||
        card.languageCode.trim().toLowerCase() != libraryId.value ||
        dictation.languageCode.trim().toLowerCase() != libraryId.value) {
      return const Err<AtomicClipCommitResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '切片关联记录语言与目标学习语库不一致',
        ),
      );
    }

    final hash = sha256.convert(audioBytes).toString();
    final callerHashes = <String?>[
      AssetLedgerTx.normalizeSha(clip.audioBlobHash),
      AssetLedgerTx.normalizeSha(card.audioBlobHash),
      AssetLedgerTx.normalizeSha(dictation.audioBlobHash),
    ];
    for (final callerHash in callerHashes) {
      if (callerHash != null && callerHash != hash) {
        return const Err<AtomicClipCommitResult, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '传入的音频哈希与实际音频字节不一致',
          ),
        );
      }
    }

    final normalizedClipThumb = AssetLedgerTx.normalizeSha(clip.thumbBlobHash);
    final normalizedCardThumb = AssetLedgerTx.normalizeSha(card.thumbBlobHash);
    final normalizedClip = ClipRecord(
      id: clip.id,
      mediaId: clip.mediaId,
      languageCode: libraryId.value,
      title: clip.title,
      startMs: clip.startMs,
      endMs: clip.endMs,
      transcriptJson: clip.transcriptJson,
      audioBlobHash: hash,
      thumbBlobHash: normalizedClipThumb,
      isSourceDetached: clip.isSourceDetached,
      createdAt: clip.createdAt,
      updatedAt: clip.updatedAt,
    );
    final normalizedCard = FlashcardRecord(
      id: card.id,
      languageCode: libraryId.value,
      cardType: card.cardType,
      frontText: card.frontText,
      backMeaning: card.backMeaning,
      contextSentence: card.contextSentence,
      contextTrans: card.contextTrans,
      mediaId: card.mediaId,
      clipId: card.clipId,
      timestampMs: card.timestampMs,
      audioBlobHash: hash,
      thumbBlobHash: normalizedCardThumb,
      cefrLevel: card.cefrLevel,
      status: card.status,
      fsrsStability: card.fsrsStability,
      fsrsDifficulty: card.fsrsDifficulty,
      dueAt: card.dueAt,
      reps: card.reps,
      lapses: card.lapses,
      updatedAt: card.updatedAt,
    );
    final normalizedDictation = DictationItemRecord(
      id: dictation.id,
      languageCode: libraryId.value,
      sourceKind: dictation.sourceKind,
      mediaId: dictation.mediaId,
      clipId: dictation.clipId,
      cueIndex: dictation.cueIndex,
      sentenceText: dictation.sentenceText,
      translationText: dictation.translationText,
      audioBlobHash: hash,
      mistakeCount: dictation.mistakeCount,
      lastPracticedAt: dictation.lastPracticedAt,
      updatedAt: dictation.updatedAt,
    );

    final relPath = persistFiles
        ? StoragePaths.buildLibraryAssetRelPath(
            libraryId: libraryId,
            sha256: hash,
            extension: cleanExt,
          )
        : '';

    return pool.runWithLibraryAssetLock(libraryId, () async {
      final targetFile =
          persistFiles ? pool.paths.resolveRelativeFile(relPath) : null;
      if (targetFile != null &&
          !StoragePaths.isStrictlyInside(
            pool.paths.libraryAssetsDir(libraryId),
            targetFile,
          )) {
        return const Err<AtomicClipCommitResult, EchoError>(
          EchoError(
            code: EchoErrorCode.permissionDenied,
            message: '切片资产路径越界，已拒绝写入',
          ),
        );
      }

      File? tempFile;
      var wroteNewFile = false;

      try {
        if (targetFile != null && !await targetFile.exists()) {
          await targetFile.parent.create(recursive: true);
          tempFile = File('${targetFile.path}.${UuidV4.generate()}.tmp');
          await tempFile.writeAsBytes(audioBytes, flush: true);
          await tempFile.rename(targetFile.path);
          tempFile = null;
          wroteNewFile = true;
        }

        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        final committed = await pool.withLibraryDb(
          libraryId,
          (StudyLibraryDatabase db) => db.transaction(() async {
            if (expectation != null) {
              await AssetLedgerTx.verifyTaskTargetOrThrow(
                db,
                libraryId,
                expectation,
                targetMediaId: normalizedClip.mediaId,
                checkTargetMediaId: true,
              );
            }

            await db.into(db.studyAssetBlobs).insert(
                  StudyAssetBlobsCompanion.insert(
                    sha256: hash,
                    mimeType: normalizedMimeType,
                    byteSize: audioBytes.length,
                    localRelPath: relPath,
                    syncedRemote: Value(request.syncedRemote),
                    createdAt: now,
                  ),
                  mode: InsertMode.insertOrIgnore,
                );
            final blobRow = await (db.select(db.studyAssetBlobs)
                  ..where((t) => t.sha256.equals(hash)))
                .getSingle();

            await db
                .into(db.studyClips)
                .insert(StorageMappers.clipToCompanion(normalizedClip));
            await db.into(db.studyFlashcards).insert(
                  StorageMappers.flashcardToCompanion(normalizedCard),
                );
            await db.into(db.studyDictationItems).insert(
                  StorageMappers.dictationItemToCompanion(normalizedDictation),
                );

            await _attachLearningRefs(
              db,
              ownerKind: AssetOwnerKind.clip,
              ownerId: normalizedClip.id,
              hashes: <String?>[hash, normalizedClipThumb],
            );
            await _attachLearningRefs(
              db,
              ownerKind: AssetOwnerKind.flashcard,
              ownerId: normalizedCard.id,
              hashes: <String?>[hash, normalizedCardThumb],
            );
            await _attachLearningRefs(
              db,
              ownerKind: AssetOwnerKind.dictation,
              ownerId: normalizedDictation.id,
              hashes: <String?>[hash],
            );

            return AtomicClipCommitResult(
              assetBlob: StorageMappers.assetBlobFromRow(blobRow),
              clip: normalizedClip,
              flashcard: normalizedCard,
              dictationItem: normalizedDictation,
            );
          }),
        );

        return Ok<AtomicClipCommitResult, EchoError>(committed);
      } catch (e) {
        if (tempFile != null) {
          try {
            await StoragePaths.deleteFileAsync(tempFile);
          } catch (_) {
            // Preserve the primary failure error.
          }
        }
        if (wroteNewFile && targetFile != null) {
          var shouldDelete = true;
          try {
            final refsRemaining = await pool.withLibraryDb(
              libraryId,
              (StudyLibraryDatabase db) => AssetLedgerTx.countRefs(db, hash),
            );
            shouldDelete = refsRemaining == 0;
          } catch (_) {
            // Because we hold the library asset lock and created this file
            // exclusively for this failed call, clean it up even if DB failed.
            shouldDelete = true;
          }
          if (shouldDelete) {
            try {
              await StoragePaths.deleteFileAsync(targetFile);
            } catch (_) {
              // Orphan sweep provides secondary recovery if unlink fails.
            }
          }
        }
        return Err<AtomicClipCommitResult, EchoError>(
          mapStorageError(e, fallbackMessage: '原子保存精听切片失败'),
        );
      }
    });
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

  static DictationItemRecord _normalizeDictationItem(
    DictationItemRecord item,
    String? normalizedAudio,
  ) {
    return DictationItemRecord(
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
  }

  @override
  Future<Result<void, EchoError>> saveDictationItem(
    StudyLibraryId libraryId,
    DictationItemRecord item,
  ) async {
    final normalizedAudio = AssetLedgerTx.normalizeSha(item.audioBlobHash);
    final normalized = _normalizeDictationItem(item, normalizedAudio);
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
  Future<Result<void, EchoError>> saveDictationAttemptAtomically(
    StudyLibraryId libraryId, {
    DictationItemRecord? dictationItem,
    required ReviewLogRecord reviewLog,
  }) async {
    final trimmedLogId = reviewLog.id.trim();
    if (trimmedLogId.isEmpty || reviewLog.id != trimmedLogId) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '复习日志 ID 不能为空或包含首尾空白',
        ),
      );
    }
    if (dictationItem != null &&
        dictationItem.languageCode.trim().toLowerCase() != libraryId.value) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '听写条目语言与目标学习语库不一致',
        ),
      );
    }
    if (reviewLog.targetKind == ReviewTargetKind.dictation &&
        dictationItem != null &&
        reviewLog.dictationItemId != dictationItem.id) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '听写复习日志目标 ID 与听写条目不一致',
        ),
      );
    }
    final normalizedAudio = dictationItem == null
        ? null
        : AssetLedgerTx.normalizeSha(dictationItem.audioBlobHash);
    final normalized = dictationItem == null
        ? null
        : _normalizeDictationItem(dictationItem, normalizedAudio);
    try {
      final txOutcome = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final existingLog = await (db.select(db.studyReviewLogs)
                ..where((t) => t.id.equals(trimmedLogId)))
              .getSingleOrNull();
          if (existingLog != null) {
            final matchesExisting =
                existingLog.targetKind == reviewLog.targetKind.dbValue &&
                    existingLog.cardId == reviewLog.cardId &&
                    existingLog.dictationItemId == reviewLog.dictationItemId &&
                    existingLog.sourceModule == reviewLog.sourceModule &&
                    existingLog.rating == reviewLog.rating;
            return (
              conflict: !matchesExisting,
              reclaimed: const <String>[],
            );
          }
          var reclaimed = const <String>[];
          if (normalized != null) {
            final prev = await (db.select(db.studyDictationItems)
                  ..where((t) => t.id.equals(normalized.id)))
                .getSingleOrNull();
            await db.into(db.studyDictationItems).insertOnConflictUpdate(
                  StorageMappers.dictationItemToCompanion(normalized),
                );
            reclaimed = await _replaceOwnerRefsTx(
              db,
              ownerKind: AssetOwnerKind.dictation,
              ownerId: normalized.id,
              previousHashes: prev == null
                  ? const <String?>[]
                  : <String?>[prev.audioBlobHash],
              nextHashes: <String?>[normalizedAudio],
            );
          }
          await db
              .into(db.studyReviewLogs)
              .insert(StorageMappers.reviewLogToCompanion(reviewLog));
          return (conflict: false, reclaimed: reclaimed);
        }),
      );
      if (txOutcome.conflict) {
        return const Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '复习日志 ID 已存在但内容不一致',
          ),
        );
      }
      await AssetLedgerTx.deleteUnreferencedFilesAsync(
        pool,
        libraryId,
        txOutcome.reclaimed,
        persistFiles: persistFiles,
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '原子保存听写练习记录失败'),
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
