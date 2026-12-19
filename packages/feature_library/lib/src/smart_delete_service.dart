import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';

/// User selection when removing media that has associated learning records.
enum SmartDeleteMode {
  /// Default safe option: soft-delete original source reference while keeping
  /// clips (`is_source_detached = 1`), flashcards, dictation items, and ~80KB CAS M4A assets.
  keepLearningRecords,

  /// Destructive option: purge clips, flashcards, review logs, dictation items,
  /// and release CAS blob references (disk source media file is STILL never deleted).
  deleteWithRecords,
}

/// Counts of learning records attached to a target media item or series.
final class SmartDeleteImpact {
  const SmartDeleteImpact({
    required this.clipCount,
    required this.flashcardCount,
    required this.dictationCount,
    this.episodeCount = 1,
  });

  final int clipCount;
  final int flashcardCount;
  final int dictationCount;
  final int episodeCount;

  bool get hasLearningRecords =>
      clipCount > 0 || flashcardCount > 0 || dictationCount > 0;
}

/// Summary returned after Smart Delete completes.
final class SmartDeleteReport {
  const SmartDeleteReport({
    required this.removedMediaCount,
    required this.detachedClipCount,
    required this.deletedClipCount,
    required this.deletedFlashcardCount,
    required this.releasedBlobCount,
  });

  final int removedMediaCount;
  final int detachedClipCount;
  final int deletedClipCount;
  final int deletedFlashcardCount;
  final int releasedBlobCount;
}

/// Non-destructive media & series removal state machine.
///
/// Guarantees frozen invariant DEC-08: NEVER deletes the user's original
/// local video or audio files on disk.
final class SmartDeleteService {
  SmartDeleteService({
    required this.db,
    required this.casStore,
    this.eventBus,
  });

  final EchoDatabase db;
  final CasAssetStore casStore;
  final DomainEventBus? eventBus;

  /// Inspects clips, flashcards, and dictation items tied to [mediaId].
  Future<Result<SmartDeleteImpact, EchoError>> inspectMediaReferences(
    String mediaId,
  ) async {
    try {
      final media = await (db.select(db.mediaItems)
            ..where((t) => t.id.equals(mediaId) & t.isDeleted.equals(false)))
          .getSingleOrNull();
      if (media == null) {
        return const Err<SmartDeleteImpact, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '媒体不存在或已移除',
          ),
        );
      }

      final clipIds = await _findMediaClipIds(mediaId);
      final cards = await _findMediaFlashcards(mediaId, clipIds);
      final dictations = await _findMediaDictations(mediaId, clipIds);

      return Ok<SmartDeleteImpact, EchoError>(
        SmartDeleteImpact(
          clipCount: clipIds.length,
          flashcardCount: cards.length,
          dictationCount: dictations.length,
        ),
      );
    } catch (e) {
      return Err<SmartDeleteImpact, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '检查关联学习记录失败',
          cause: e,
        ),
      );
    }
  }

  /// Inspects all active episodes belonging to series [containerId].
  Future<Result<SmartDeleteImpact, EchoError>> inspectSeriesReferences(
    String containerId,
  ) async {
    try {
      final container = await (db.select(db.mediaContainers)
            ..where((t) => t.id.equals(containerId)))
          .getSingleOrNull();
      if (container == null) {
        return const Err<SmartDeleteImpact, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '剧集不存在或已被删除',
          ),
        );
      }

      final episodes = await (db.select(db.mediaItems)
            ..where(
              (t) =>
                  t.containerId.equals(containerId) & t.isDeleted.equals(false),
            ))
          .get();

      var totalClips = 0;
      var totalCards = 0;
      var totalDictations = 0;
      for (final ep in episodes) {
        final clipIds = await _findMediaClipIds(ep.id);
        final cards = await _findMediaFlashcards(ep.id, clipIds);
        final dictations = await _findMediaDictations(ep.id, clipIds);
        totalClips += clipIds.length;
        totalCards += cards.length;
        totalDictations += dictations.length;
      }

      return Ok<SmartDeleteImpact, EchoError>(
        SmartDeleteImpact(
          clipCount: totalClips,
          flashcardCount: totalCards,
          dictationCount: totalDictations,
          episodeCount: episodes.length,
        ),
      );
    } catch (e) {
      return Err<SmartDeleteImpact, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '检查剧集关联学习记录失败',
          cause: e,
        ),
      );
    }
  }

  /// Soft-deletes [mediaId] according to [mode] without touching disk files.
  Future<Result<SmartDeleteReport, EchoError>> deleteMedia({
    required String mediaId,
    required SmartDeleteMode mode,
  }) async {
    try {
      final media = await (db.select(db.mediaItems)
            ..where((t) => t.id.equals(mediaId) & t.isDeleted.equals(false)))
          .getSingleOrNull();
      if (media == null) {
        return const Err<SmartDeleteReport, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '媒体不存在或已移除',
          ),
        );
      }

      final report = await _deleteSingleMedia(media: media, mode: mode);
      eventBus?.emit(
        MediaLibraryChangedEvent(mediaId: mediaId, reason: 'smart_delete'),
      );
      return Ok<SmartDeleteReport, EchoError>(report);
    } catch (e) {
      return Err<SmartDeleteReport, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '移除媒体失败',
          cause: e,
        ),
      );
    }
  }

  /// Removes virtual series [containerId] and processes all active episodes.
  Future<Result<SmartDeleteReport, EchoError>> deleteSeries({
    required String containerId,
    required SmartDeleteMode mode,
  }) async {
    try {
      final container = await (db.select(db.mediaContainers)
            ..where((t) => t.id.equals(containerId)))
          .getSingleOrNull();
      if (container == null) {
        return const Err<SmartDeleteReport, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '剧集不存在或已被删除',
          ),
        );
      }

      final episodes = await (db.select(db.mediaItems)
            ..where(
              (t) =>
                  t.containerId.equals(containerId) & t.isDeleted.equals(false),
            ))
          .get();

      var removedMedia = 0;
      var detachedClips = 0;
      var deletedClips = 0;
      var deletedCards = 0;
      var releasedBlobs = 0;

      for (final ep in episodes) {
        final subReport = await _deleteSingleMedia(media: ep, mode: mode);
        removedMedia += subReport.removedMediaCount;
        detachedClips += subReport.detachedClipCount;
        deletedClips += subReport.deletedClipCount;
        deletedCards += subReport.deletedFlashcardCount;
        releasedBlobs += subReport.releasedBlobCount;
      }

      await db.transaction(() async {
        await (db.delete(db.customGroupMembers)
              ..where(
                (t) =>
                    t.memberKind.equals('container') &
                    t.memberId.equals(containerId),
              ))
            .go();
        await (db.delete(db.mediaContainers)
              ..where((t) => t.id.equals(containerId)))
            .go();
      });

      if (mode == SmartDeleteMode.deleteWithRecords &&
          container.coverBlobHash != null) {
        final relRes = await casStore.releaseRef(container.coverBlobHash!);
        if (relRes.isOk) releasedBlobs++;
      }

      eventBus?.emit(
        MediaLibraryChangedEvent(
          containerId: containerId,
          reason: 'smart_delete_series',
        ),
      );

      return Ok<SmartDeleteReport, EchoError>(
        SmartDeleteReport(
          removedMediaCount: removedMedia,
          detachedClipCount: detachedClips,
          deletedClipCount: deletedClips,
          deletedFlashcardCount: deletedCards,
          releasedBlobCount: releasedBlobs,
        ),
      );
    } catch (e) {
      return Err<SmartDeleteReport, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '移除剧集失败',
          cause: e,
        ),
      );
    }
  }

  Future<SmartDeleteReport> _deleteSingleMedia({
    required MediaItem media,
    required SmartDeleteMode mode,
  }) async {
    final mediaId = media.id;
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;

    final clips = await (db.select(db.clips)
          ..where((t) => t.mediaId.equals(mediaId)))
        .get();
    final clipIds = clips.map((c) => c.id).toList(growable: false);
    final cards = await _findMediaFlashcards(mediaId, clipIds);
    final cardIds = cards.map((c) => c.id).toList(growable: false);
    final dictations = await _findMediaDictations(mediaId, clipIds);
    final dictationIds = dictations.map((d) => d.id).toList(growable: false);

    final bindings = await (db.select(db.subtitleBindings)
          ..where((t) => t.mediaId.equals(mediaId)))
        .get();
    final subtitleHashes = bindings
        .map((b) => b.fileBlobHash)
        .whereType<String>()
        .where((h) => h.isNotEmpty)
        .toSet();

    await db.transaction(() async {
      await db.deleteSubtitleFtsForMedia(mediaId);
      await (db.delete(db.customGroupMembers)
            ..where(
              (t) =>
                  t.memberKind.equals('media_item') &
                  t.memberId.equals(mediaId),
            ))
          .go();
      await (db.delete(db.subtitleBindings)
            ..where((t) => t.mediaId.equals(mediaId)))
          .go();
      await (db.update(db.mediaItems)..where((t) => t.id.equals(mediaId)))
          .write(
        MediaItemsCompanion(
          isDeleted: const Value(true),
          containerId: const Value(null),
          updatedAt: Value(now),
        ),
      );

      if (mode == SmartDeleteMode.keepLearningRecords) {
        if (clipIds.isNotEmpty) {
          await (db.update(db.clips)..where((t) => t.id.isIn(clipIds))).write(
            ClipsCompanion(
              isSourceDetached: const Value(true),
              mediaId: const Value(null),
              updatedAt: Value(now),
            ),
          );
        }
        if (cardIds.isNotEmpty) {
          await (db.update(db.flashcards)..where((t) => t.id.isIn(cardIds)))
              .write(
            FlashcardsCompanion(
              mediaId: const Value(null),
              updatedAt: Value(now),
            ),
          );
        }
        if (dictationIds.isNotEmpty) {
          await (db.update(db.dictationItems)
                ..where((t) => t.id.isIn(dictationIds)))
              .write(
            DictationItemsCompanion(
              mediaId: const Value(null),
              updatedAt: Value(now),
            ),
          );
        }
      } else {
        if (dictationIds.isNotEmpty) {
          await (db.delete(db.dictationItems)
                ..where((t) => t.id.isIn(dictationIds)))
              .go();
        }
        if (cardIds.isNotEmpty) {
          await (db.delete(db.flashcards)..where((t) => t.id.isIn(cardIds)))
              .go();
        }
        if (clipIds.isNotEmpty) {
          await (db.delete(db.clips)..where((t) => t.id.isIn(clipIds))).go();
        }
      }

      for (final hash in subtitleHashes) {
        final remaining = await (db.select(db.subtitleBindings)
              ..where((t) => t.fileBlobHash.equals(hash)))
            .get();
        if (remaining.isEmpty) {
          await (db.delete(db.appSettings)
                ..where((t) => t.key.equals('subtitle.blob.$hash')))
              .go();
        }
      }
    });

    var releasedBlobs = 0;
    if (mode == SmartDeleteMode.deleteWithRecords) {
      for (final clip in clips) {
        final audioRes = await casStore.releaseRef(clip.audioBlobHash);
        if (audioRes.isOk) releasedBlobs++;
        if (clip.thumbBlobHash != null && clip.thumbBlobHash!.isNotEmpty) {
          final thumbRes = await casStore.releaseRef(clip.thumbBlobHash!);
          if (thumbRes.isOk) releasedBlobs++;
        }
      }
      if (media.coverBlobHash != null && media.coverBlobHash!.isNotEmpty) {
        final coverRes = await casStore.releaseRef(media.coverBlobHash!);
        if (coverRes.isOk) releasedBlobs++;
      }
    }

    eventBus?.emit(
      MediaDetachedEvent(
        mediaId: mediaId,
        keptLearningRecords: mode == SmartDeleteMode.keepLearningRecords,
      ),
    );

    return SmartDeleteReport(
      removedMediaCount: 1,
      detachedClipCount:
          mode == SmartDeleteMode.keepLearningRecords ? clips.length : 0,
      deletedClipCount:
          mode == SmartDeleteMode.deleteWithRecords ? clips.length : 0,
      deletedFlashcardCount:
          mode == SmartDeleteMode.deleteWithRecords ? cards.length : 0,
      releasedBlobCount: releasedBlobs,
    );
  }

  Future<List<String>> _findMediaClipIds(String mediaId) async {
    final rows = await (db.select(db.clips)
          ..where((t) => t.mediaId.equals(mediaId)))
        .get();
    return rows.map((c) => c.id).toList(growable: false);
  }

  Future<List<Flashcard>> _findMediaFlashcards(
    String mediaId,
    List<String> clipIds,
  ) {
    if (clipIds.isEmpty) {
      return (db.select(db.flashcards)
            ..where((t) => t.mediaId.equals(mediaId)))
          .get();
    }
    return (db.select(db.flashcards)
          ..where((t) => t.mediaId.equals(mediaId) | t.clipId.isIn(clipIds)))
        .get();
  }

  Future<List<DictationItem>> _findMediaDictations(
    String mediaId,
    List<String> clipIds,
  ) {
    if (clipIds.isEmpty) {
      return (db.select(db.dictationItems)
            ..where((t) => t.mediaId.equals(mediaId)))
          .get();
    }
    return (db.select(db.dictationItems)
          ..where((t) => t.mediaId.equals(mediaId) | t.clipId.isIn(clipIds)))
        .get();
  }
}
