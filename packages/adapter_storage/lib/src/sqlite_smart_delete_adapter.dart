import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_library/engine_library.dart';

import 'database_connection_pool.dart';
import 'sqlite_asset_ledger_helpers.dart';
import 'sqlite_error_mapper.dart';

final class _SingleMediaTxOutcome {
  const _SingleMediaTxOutcome({
    required this.detachedClipCount,
    required this.deletedClipCount,
    required this.deletedFlashcardCount,
    required this.deletedDictationCount,
    required this.releasedRefCount,
    required this.touchedHashes,
  });

  final int detachedClipCount;
  final int deletedClipCount;
  final int deletedFlashcardCount;
  final int deletedDictationCount;
  final int releasedRefCount;
  final Set<String> touchedHashes;
}

/// Single-transaction Smart Delete adapter (ADR-0008).
///
/// Hard-deletes `media_items` rows in both modes, uses `asset_blob_refs` to
/// protect shared series covers, keeps stripped ~80KB clip audio playable in
/// `keepLearningRecords` mode, deletes zero-ref files asynchronously after
/// transaction commit, and never touches original user files or shared downloads.
final class SqliteSmartDeleteAdapter implements SmartDeletePort {
  SqliteSmartDeleteAdapter({
    required this.pool,
    this.eventBus,
    this.persistFiles = true,
  });

  final StorageDatabasePool pool;
  final DomainEventBus? eventBus;
  final bool persistFiles;

  @override
  Future<Result<LibrarySmartDeleteImpact, EchoError>> inspectMediaImpact(
    StudyLibraryId libraryId,
    String mediaId,
  ) async {
    try {
      final impact = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final media = await (db.select(db.studyMediaItems)
                ..where((t) => t.id.equals(mediaId)))
              .getSingleOrNull();
          if (media == null) {
            throw const EchoError(
              code: EchoErrorCode.notFound,
              message: '媒体不存在或已移除',
            );
          }
          final clips = await (db.select(db.studyClips)
                ..where((t) => t.mediaId.equals(mediaId)))
              .get();
          final clipIds = clips.map((c) => c.id).toList(growable: false);
          final cards = await _findFlashcards(db, mediaId, clipIds);
          final dictations = await _findDictations(db, mediaId, clipIds);
          return LibrarySmartDeleteImpact(
            clipCount: clips.length,
            flashcardCount: cards.length,
            dictationCount: dictations.length,
          );
        },
      );
      return Ok<LibrarySmartDeleteImpact, EchoError>(impact);
    } catch (e) {
      return Err<LibrarySmartDeleteImpact, EchoError>(
        mapStorageError(e, fallbackMessage: '检查关联学习记录失败'),
      );
    }
  }

  @override
  Future<Result<LibrarySmartDeleteImpact, EchoError>> inspectSeriesImpact(
    StudyLibraryId libraryId,
    String containerId,
  ) async {
    try {
      final impact = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final container = await (db.select(db.studyMediaContainers)
                ..where((t) => t.id.equals(containerId)))
              .getSingleOrNull();
          if (container == null) {
            throw const EchoError(
              code: EchoErrorCode.notFound,
              message: '剧集/播客不存在或已移除',
            );
          }
          final episodes = await (db.select(db.studyMediaItems)
                ..where((t) => t.containerId.equals(containerId)))
              .get();
          var totalClips = 0;
          var totalCards = 0;
          var totalDictations = 0;
          for (final ep in episodes) {
            final clips = await (db.select(db.studyClips)
                  ..where((t) => t.mediaId.equals(ep.id)))
                .get();
            final clipIds = clips.map((c) => c.id).toList(growable: false);
            final cards = await _findFlashcards(db, ep.id, clipIds);
            final dictations = await _findDictations(db, ep.id, clipIds);
            totalClips += clips.length;
            totalCards += cards.length;
            totalDictations += dictations.length;
          }
          return LibrarySmartDeleteImpact(
            clipCount: totalClips,
            flashcardCount: totalCards,
            dictationCount: totalDictations,
            episodeCount: episodes.length,
          );
        },
      );
      return Ok<LibrarySmartDeleteImpact, EchoError>(impact);
    } catch (e) {
      return Err<LibrarySmartDeleteImpact, EchoError>(
        mapStorageError(e, fallbackMessage: '检查剧集关联学习记录失败'),
      );
    }
  }

  @override
  Future<Result<LibrarySmartDeleteReport, EchoError>> deleteMedia(
    StudyLibraryId libraryId,
    String mediaId,
    SmartDeleteMode mode,
  ) async {
    try {
      final txOutcome = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) {
          return db.transaction(() async {
            final media = await (db.select(db.studyMediaItems)
                  ..where((t) => t.id.equals(mediaId)))
                .getSingleOrNull();
            if (media == null) {
              throw const EchoError(
                code: EchoErrorCode.notFound,
                message: '媒体不存在或已移除',
              );
            }
            final now = DateTime.now().toUtc().millisecondsSinceEpoch;
            final single = await _deleteSingleMediaTx(
              db,
              mediaId: mediaId,
              mode: mode,
              nowMs: now,
            );
            final reclaimed = await AssetLedgerTx.reclaimZeroRefBlobs(
              db,
              single.touchedHashes,
            );
            return (single: single, reclaimed: reclaimed);
          });
        },
      );

      final cleanup = await AssetLedgerTx.deleteUnreferencedFilesAsync(
        pool,
        libraryId,
        txOutcome.reclaimed.relPathsToDelete,
        persistFiles: persistFiles,
      );

      eventBus?.emit(
        MediaDetachedEvent(
          mediaId: mediaId,
          keptLearningRecords: mode == SmartDeleteMode.keepLearningRecords,
        ),
      );
      eventBus?.emit(
        MediaLibraryChangedEvent(mediaId: mediaId, reason: 'smart_delete'),
      );

      return Ok<LibrarySmartDeleteReport, EchoError>(
        LibrarySmartDeleteReport(
          removedMediaCount: 1,
          detachedClipCount: txOutcome.single.detachedClipCount,
          deletedClipCount: txOutcome.single.deletedClipCount,
          deletedFlashcardCount: txOutcome.single.deletedFlashcardCount,
          deletedDictationCount: txOutcome.single.deletedDictationCount,
          releasedBlobRefCount: txOutcome.single.releasedRefCount,
          deletedBlobCount: txOutcome.reclaimed.deletedBlobCount,
          deletedFileCount: cleanup.deletedCount,
          pendingCleanupErrors: cleanup.errors,
        ),
      );
    } catch (e) {
      return Err<LibrarySmartDeleteReport, EchoError>(
        mapStorageError(e, fallbackMessage: '智能删除媒体失败'),
      );
    }
  }

  @override
  Future<Result<LibrarySmartDeleteReport, EchoError>> deleteSeries(
    StudyLibraryId libraryId,
    String containerId,
    SmartDeleteMode mode,
  ) async {
    try {
      final txOutcome = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) {
          return db.transaction(() async {
            final container = await (db.select(db.studyMediaContainers)
                  ..where((t) => t.id.equals(containerId)))
                .getSingleOrNull();
            if (container == null) {
              throw const EchoError(
                code: EchoErrorCode.notFound,
                message: '剧集/播客不存在或已移除',
              );
            }
            final episodes = await (db.select(db.studyMediaItems)
                  ..where((t) => t.containerId.equals(containerId)))
                .get();
            final now = DateTime.now().toUtc().millisecondsSinceEpoch;
            final touchedHashes = <String>{};
            var detachedClips = 0;
            var deletedClips = 0;
            var deletedCards = 0;
            var deletedDictations = 0;
            var releasedRefs = 0;

            for (final ep in episodes) {
              final sub = await _deleteSingleMediaTx(
                db,
                mediaId: ep.id,
                mode: mode,
                nowMs: now,
              );
              detachedClips += sub.detachedClipCount;
              deletedClips += sub.deletedClipCount;
              deletedCards += sub.deletedFlashcardCount;
              deletedDictations += sub.deletedDictationCount;
              releasedRefs += sub.releasedRefCount;
              touchedHashes.addAll(sub.touchedHashes);
            }

            await (db.delete(db.studyCustomGroupMembers)
                  ..where(
                    (t) =>
                        t.memberKind.equals(GroupMemberKind.container.dbValue) &
                        t.memberId.equals(containerId),
                  ))
                .go();

            final containerRefs = await AssetLedgerTx.releaseOwnerRefs(
              db,
              ownerKind: AssetOwnerKind.container,
              ownerId: containerId,
            );
            releasedRefs += containerRefs.releasedCount;
            touchedHashes.addAll(containerRefs.touchedHashes);

            await (db.delete(db.studyMediaContainers)
                  ..where((t) => t.id.equals(containerId)))
                .go();

            final reclaimed = await AssetLedgerTx.reclaimZeroRefBlobs(
              db,
              touchedHashes,
            );

            return (
              removedMediaCount: episodes.length,
              detachedClips: detachedClips,
              deletedClips: deletedClips,
              deletedCards: deletedCards,
              deletedDictations: deletedDictations,
              releasedRefs: releasedRefs,
              reclaimed: reclaimed,
            );
          });
        },
      );

      final cleanup = await AssetLedgerTx.deleteUnreferencedFilesAsync(
        pool,
        libraryId,
        txOutcome.reclaimed.relPathsToDelete,
        persistFiles: persistFiles,
      );

      eventBus?.emit(
        MediaLibraryChangedEvent(
          containerId: containerId,
          reason: 'smart_delete_series',
        ),
      );

      return Ok<LibrarySmartDeleteReport, EchoError>(
        LibrarySmartDeleteReport(
          removedMediaCount: txOutcome.removedMediaCount,
          detachedClipCount: txOutcome.detachedClips,
          deletedClipCount: txOutcome.deletedClips,
          deletedFlashcardCount: txOutcome.deletedCards,
          deletedDictationCount: txOutcome.deletedDictations,
          releasedBlobRefCount: txOutcome.releasedRefs,
          deletedBlobCount: txOutcome.reclaimed.deletedBlobCount,
          deletedFileCount: cleanup.deletedCount,
          pendingCleanupErrors: cleanup.errors,
        ),
      );
    } catch (e) {
      return Err<LibrarySmartDeleteReport, EchoError>(
        mapStorageError(e, fallbackMessage: '单事务删除剧集失败'),
      );
    }
  }

  Future<_SingleMediaTxOutcome> _deleteSingleMediaTx(
    StudyLibraryDatabase db, {
    required String mediaId,
    required SmartDeleteMode mode,
    required int nowMs,
  }) async {
    final clips = await (db.select(db.studyClips)
          ..where((t) => t.mediaId.equals(mediaId)))
        .get();
    final clipIds = clips.map((c) => c.id).toList(growable: false);
    final cards = await _findFlashcards(db, mediaId, clipIds);
    final cardIds = cards.map((c) => c.id).toList(growable: false);
    final dictations = await _findDictations(db, mediaId, clipIds);
    final dictationIds = dictations.map((d) => d.id).toList(growable: false);
    final bindings = await (db.select(db.studySubtitleBindings)
          ..where((t) => t.mediaId.equals(mediaId)))
        .get();

    final touchedHashes = <String>{};
    var releasedRefCount = 0;

    await db.customStatement(
      'DELETE FROM subtitle_fts WHERE media_id = ?;',
      [mediaId],
    );
    await (db.delete(db.studyCustomGroupMembers)
          ..where(
            (t) =>
                t.memberKind.equals(GroupMemberKind.mediaItem.dbValue) &
                t.memberId.equals(mediaId),
          ))
        .go();

    for (final binding in bindings) {
      final rel = await AssetLedgerTx.releaseOwnerRefs(
        db,
        ownerKind: AssetOwnerKind.subtitleBinding,
        ownerId: binding.id,
      );
      releasedRefCount += rel.releasedCount;
      touchedHashes.addAll(rel.touchedHashes);
    }
    final escapedMediaId = mediaId
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
    final candidateRefRows = await db.customSelect(
      "SELECT blob_sha256, owner_id FROM asset_blob_refs "
      "WHERE owner_kind = ? AND owner_id LIKE ? ESCAPE '\\';",
      variables: <Variable<Object>>[
        Variable.withString(AssetOwnerKind.subtitleCandidate.dbValue),
        Variable.withString('$escapedMediaId|%'),
      ],
    ).get();
    for (final row in candidateRefRows) {
      final sha = row.read<String>('blob_sha256');
      final ownerId = row.read<String>('owner_id');
      await AssetLedgerTx.releaseSpecificRef(
        db,
        blobSha256: sha,
        ownerKind: AssetOwnerKind.subtitleCandidate,
        ownerId: ownerId,
      );
      releasedRefCount++;
      touchedHashes.add(sha);
    }
    await (db.delete(db.studyLibrarySettings)
          ..where(
            (t) => t.key.isIn(<String>[
              'subtitle.candidates.$mediaId.${SubtitleSlot.primaryTarget.dbValue}',
              'subtitle.candidates.$mediaId.${SubtitleSlot.secondaryNative.dbValue}',
            ]),
          ))
        .go();
    await (db.delete(db.studySubtitleBindings)
          ..where((t) => t.mediaId.equals(mediaId)))
        .go();

    final mediaRefs = await AssetLedgerTx.releaseOwnerRefs(
      db,
      ownerKind: AssetOwnerKind.media,
      ownerId: mediaId,
    );
    releasedRefCount += mediaRefs.releasedCount;
    touchedHashes.addAll(mediaRefs.touchedHashes);

    // Hard-delete media_items row (ADR-0008); no is_deleted tombstones.
    await (db.delete(db.studyMediaItems)..where((t) => t.id.equals(mediaId)))
        .go();

    if (mode == SmartDeleteMode.keepLearningRecords) {
      if (clipIds.isNotEmpty) {
        await (db.update(db.studyClips)..where((t) => t.id.isIn(clipIds)))
            .write(
          StudyClipsCompanion(
            isSourceDetached: const Value(true),
            mediaId: const Value(null),
            updatedAt: Value(nowMs),
          ),
        );
      }
      if (cardIds.isNotEmpty) {
        await (db.update(db.studyFlashcards)..where((t) => t.id.isIn(cardIds)))
            .write(
          StudyFlashcardsCompanion(
            mediaId: const Value(null),
            updatedAt: Value(nowMs),
          ),
        );
      }
      if (dictationIds.isNotEmpty) {
        await (db.update(db.studyDictationItems)
              ..where((t) => t.id.isIn(dictationIds)))
            .write(
          StudyDictationItemsCompanion(
            mediaId: const Value(null),
            updatedAt: Value(nowMs),
          ),
        );
      }
      return _SingleMediaTxOutcome(
        detachedClipCount: clips.length,
        deletedClipCount: 0,
        deletedFlashcardCount: 0,
        deletedDictationCount: 0,
        releasedRefCount: releasedRefCount,
        touchedHashes: touchedHashes,
      );
    }

    for (final dictationId in dictationIds) {
      final rel = await AssetLedgerTx.releaseOwnerRefs(
        db,
        ownerKind: AssetOwnerKind.dictation,
        ownerId: dictationId,
      );
      releasedRefCount += rel.releasedCount;
      touchedHashes.addAll(rel.touchedHashes);
    }
    for (final cardId in cardIds) {
      final rel = await AssetLedgerTx.releaseOwnerRefs(
        db,
        ownerKind: AssetOwnerKind.flashcard,
        ownerId: cardId,
      );
      releasedRefCount += rel.releasedCount;
      touchedHashes.addAll(rel.touchedHashes);
    }
    for (final clipId in clipIds) {
      final rel = await AssetLedgerTx.releaseOwnerRefs(
        db,
        ownerKind: AssetOwnerKind.clip,
        ownerId: clipId,
      );
      releasedRefCount += rel.releasedCount;
      touchedHashes.addAll(rel.touchedHashes);
    }

    if (dictationIds.isNotEmpty) {
      await (db.delete(db.studyDictationItems)
            ..where((t) => t.id.isIn(dictationIds)))
          .go();
    }
    if (cardIds.isNotEmpty) {
      await (db.delete(db.studyFlashcards)..where((t) => t.id.isIn(cardIds)))
          .go();
    }
    if (clipIds.isNotEmpty) {
      await (db.delete(db.studyClips)..where((t) => t.id.isIn(clipIds))).go();
    }

    return _SingleMediaTxOutcome(
      detachedClipCount: 0,
      deletedClipCount: clips.length,
      deletedFlashcardCount: cards.length,
      deletedDictationCount: dictations.length,
      releasedRefCount: releasedRefCount,
      touchedHashes: touchedHashes,
    );
  }

  Future<List<StudyFlashcardRow>> _findFlashcards(
    StudyLibraryDatabase db,
    String mediaId,
    List<String> clipIds,
  ) {
    if (clipIds.isEmpty) {
      return (db.select(db.studyFlashcards)
            ..where((t) => t.mediaId.equals(mediaId)))
          .get();
    }
    return (db.select(db.studyFlashcards)
          ..where((t) => t.mediaId.equals(mediaId) | t.clipId.isIn(clipIds)))
        .get();
  }

  Future<List<StudyDictationItemRow>> _findDictations(
    StudyLibraryDatabase db,
    String mediaId,
    List<String> clipIds,
  ) {
    if (clipIds.isEmpty) {
      return (db.select(db.studyDictationItems)
            ..where((t) => t.mediaId.equals(mediaId)))
          .get();
    }
    return (db.select(db.studyDictationItems)
          ..where((t) => t.mediaId.equals(mediaId) | t.clipId.isIn(clipIds)))
        .get();
  }
}
