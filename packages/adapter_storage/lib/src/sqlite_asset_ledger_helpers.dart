import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';

import 'database_connection_pool.dart';

/// Shared transactional helpers for `asset_blob_refs`, zero-ref blob/payload
/// reclamation, safe locked file cleanup, and D24 stale-write guards inside
/// `adapter_storage`.
abstract final class AssetLedgerTx {
  /// Normalizes a SHA-256 digest (trimmed lowercase), or `null` if blank.
  static String? normalizeSha(String? raw) {
    final normalized = raw?.trim().toLowerCase() ?? '';
    return normalized.isEmpty ? null : normalized;
  }

  /// Quotes whitespace-separated terms safely for SQLite FTS5 `MATCH`.
  static String sanitizeFts5Query(String raw) {
    final tokens = raw
        .trim()
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .map((token) => '"${token.replaceAll('"', '""')}"');
    return tokens.join(' ');
  }

  /// Idempotently records `(blobSha256, ownerKind, ownerId)` inside an active
  /// transaction.
  static Future<void> attachRef(
    StudyLibraryDatabase db, {
    required String blobSha256,
    required AssetOwnerKind ownerKind,
    required String ownerId,
  }) async {
    final normalized = normalizeSha(blobSha256);
    if (normalized == null) return;
    await db.into(db.studyAssetBlobRefs).insert(
          StudyAssetBlobRefsCompanion.insert(
            blobSha256: normalized,
            ownerKind: ownerKind.dbValue,
            ownerId: ownerId,
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  /// Swaps an owner's cover reference in place, inserting any new ref before
  /// releasing the old ref inside the same transaction.
  static Future<Set<String>> swapSingleOwnerRef(
    StudyLibraryDatabase db, {
    required AssetOwnerKind ownerKind,
    required String ownerId,
    required String? previousSha,
    required String? nextSha,
  }) async {
    final prev = normalizeSha(previousSha);
    final next = normalizeSha(nextSha);
    if (prev == next) return <String>{};
    if (next != null) {
      await attachRef(
        db,
        blobSha256: next,
        ownerKind: ownerKind,
        ownerId: ownerId,
      );
    }
    if (prev != null) {
      await releaseSpecificRef(
        db,
        blobSha256: prev,
        ownerKind: ownerKind,
        ownerId: ownerId,
      );
      return <String>{prev};
    }
    return <String>{};
  }

  /// Post-commit helper that re-verifies each candidate `localRelPath` is no
  /// longer referenced by any live `asset_blobs` + `asset_blob_refs` row under
  /// the library's asset lock before asynchronously deleting the file.
  static Future<({int deletedCount, List<String> errors})>
      deleteUnreferencedFilesAsync(
    StorageDatabasePool pool,
    StudyLibraryId libraryId,
    Iterable<String> candidateRelPaths, {
    required bool persistFiles,
  }) async {
    final unique = candidateRelPaths
        .map((r) => r.trim())
        .where((r) => r.isNotEmpty)
        .toSet();
    if (!persistFiles || unique.isEmpty) {
      return (deletedCount: 0, errors: const <String>[]);
    }
    return pool.runWithLibraryAssetLock(libraryId, () async {
      final stillReferenced = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final livePaths = <String>{};
          for (final relPath in unique) {
            final blobRows = await (db.select(db.studyAssetBlobs)
                  ..where((t) => t.localRelPath.equals(relPath)))
                .get();
            for (final blob in blobRows) {
              if (await countRefs(db, blob.sha256) > 0) {
                livePaths.add(relPath);
                break;
              }
            }
          }
          return livePaths;
        },
      );
      final toDelete = unique.where((p) => !stillReferenced.contains(p));
      return pool.paths.deleteLibraryAssetsAsync(libraryId, toDelete);
    });
  }

  /// Removes all asset references owned by `(ownerKind, ownerId)` and returns
  /// the affected `blob_sha256` digests plus deleted row count.
  static Future<({Set<String> touchedHashes, int releasedCount})>
      releaseOwnerRefs(
    StudyLibraryDatabase db, {
    required AssetOwnerKind ownerKind,
    required String ownerId,
  }) async {
    final rows = await (db.select(db.studyAssetBlobRefs)
          ..where(
            (t) =>
                t.ownerKind.equals(ownerKind.dbValue) &
                t.ownerId.equals(ownerId),
          ))
        .get();
    if (rows.isEmpty) {
      return (touchedHashes: <String>{}, releasedCount: 0);
    }
    final deleted = await (db.delete(db.studyAssetBlobRefs)
          ..where(
            (t) =>
                t.ownerKind.equals(ownerKind.dbValue) &
                t.ownerId.equals(ownerId),
          ))
        .go();
    return (
      touchedHashes: rows.map((r) => r.blobSha256).toSet(),
      releasedCount: deleted,
    );
  }

  /// Removes a single specific reference row `(blobSha256, ownerKind, ownerId)`
  /// and returns remaining reference count for `blobSha256`.
  static Future<int> releaseSpecificRef(
    StudyLibraryDatabase db, {
    required String blobSha256,
    required AssetOwnerKind ownerKind,
    required String ownerId,
  }) async {
    final normalized = blobSha256.trim().toLowerCase();
    await (db.delete(db.studyAssetBlobRefs)
          ..where(
            (t) =>
                t.blobSha256.equals(normalized) &
                t.ownerKind.equals(ownerKind.dbValue) &
                t.ownerId.equals(ownerId),
          ))
        .go();
    return countRefs(db, normalized);
  }

  static Future<int> countRefs(
    StudyLibraryDatabase db,
    String blobSha256,
  ) async {
    final countExp = db.studyAssetBlobRefs.blobSha256.count();
    final row = await (db.selectOnly(db.studyAssetBlobRefs)
          ..addColumns([countExp])
          ..where(db.studyAssetBlobRefs.blobSha256.equals(blobSha256)))
        .getSingle();
    return row.read(countExp) ?? 0;
  }

  /// Deletes `subtitle_payloads` and `asset_blobs` rows whose reference count
  /// in `asset_blob_refs` has reached zero inside the current transaction.
  ///
  /// Returns the relative disk paths (`local_rel_path`) to delete
  /// asynchronously **after** the transaction commits.
  static Future<({int deletedBlobCount, List<String> relPathsToDelete})>
      reclaimZeroRefBlobs(
    StudyLibraryDatabase db,
    Iterable<String> candidateHashes,
  ) async {
    var deletedBlobCount = 0;
    final relPathsToDelete = <String>[];
    final uniqueHashes = candidateHashes
        .map((h) => h.trim().toLowerCase())
        .where((h) => h.isNotEmpty)
        .toSet();

    for (final sha in uniqueHashes) {
      final remaining = await countRefs(db, sha);
      if (remaining > 0) continue;

      final blobRow = await (db.select(db.studyAssetBlobs)
            ..where((t) => t.sha256.equals(sha)))
          .getSingleOrNull();
      await (db.delete(db.studySubtitlePayloads)
            ..where((t) => t.sha256.equals(sha)))
          .go();
      await (db.delete(db.studyLibrarySettings)
            ..where(
              (t) =>
                  t.key.like('subtitle.smart_trans.%') &
                  t.valueJson.equals(sha),
            ))
          .go();
      if (blobRow != null) {
        await (db.delete(db.studyAssetBlobs)
              ..where((t) => t.sha256.equals(sha)))
            .go();
        deletedBlobCount++;
        if (blobRow.localRelPath.isNotEmpty) {
          relPathsToDelete.add(blobRow.localRelPath);
        }
      }
    }
    return (
      deletedBlobCount: deletedBlobCount,
      relPathsToDelete: relPathsToDelete,
    );
  }

  /// Verifies a D24 background task expectation inside the write transaction.
  ///
  /// Returns the live [StudyMediaItemRow] on match, or throws an [EchoError]
  /// (`notFound` when deleted, `staleTarget` when source identity changed) so
  /// the surrounding transaction rolls back cleanly.
  static Future<StudyMediaItemRow> verifyTaskTargetOrThrow(
    StudyLibraryDatabase db,
    StudyLibraryId libraryId,
    MediaTaskExpectation expectation, {
    String? targetMediaId,
    bool checkTargetMediaId = false,
  }) async {
    if (expectation.libraryId != libraryId) {
      throw const EchoError(
        code: EchoErrorCode.invalidInput,
        message: '任务目标学习语库与写入库不一致',
      );
    }
    if (checkTargetMediaId && targetMediaId != expectation.mediaId) {
      throw const EchoError(
        code: EchoErrorCode.invalidInput,
        message: '任务目标媒体与写入条目不一致',
      );
    }
    final row = await (db.select(db.studyMediaItems)
          ..where((t) => t.id.equals(expectation.mediaId)))
        .getSingleOrNull();
    if (row == null) {
      throw const EchoError(
        code: EchoErrorCode.notFound,
        message: '结果已过期：目标媒体已移除',
      );
    }
    if (row.sourceScheme != expectation.sourceScheme.dbValue ||
        row.sourceUri != expectation.sourceUri) {
      throw const EchoError(
        code: EchoErrorCode.staleTarget,
        message: '结果已过期：目标媒体来源已变化',
      );
    }
    final expectedFp = expectation.expectedContentFingerprint;
    final checkFp = expectation.enforceContentFingerprint || expectedFp != null;
    if (checkFp && row.contentFingerprint != expectedFp) {
      throw const EchoError(
        code: EchoErrorCode.staleTarget,
        message: '结果已过期：目标媒体内容指纹已变化',
      );
    }
    if (expectation.enforceSourceConnId &&
        row.sourceConnId != expectation.expectedSourceConnId) {
      throw const EchoError(
        code: EchoErrorCode.staleTarget,
        message: '结果已过期：目标媒体来源连接已变化',
      );
    }
    return row;
  }
}
