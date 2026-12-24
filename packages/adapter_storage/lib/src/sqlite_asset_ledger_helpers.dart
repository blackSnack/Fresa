import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';

/// Shared transactional helpers for `asset_blob_refs`, zero-ref blob/payload
/// reclamation, and D24 stale-write guards inside `adapter_storage`.
abstract final class AssetLedgerTx {
  /// Idempotently records `(blobSha256, ownerKind, ownerId)` inside an active
  /// transaction.
  static Future<void> attachRef(
    StudyLibraryDatabase db, {
    required String blobSha256,
    required AssetOwnerKind ownerKind,
    required String ownerId,
  }) async {
    final normalized = blobSha256.trim().toLowerCase();
    if (normalized.isEmpty) return;
    await db.into(db.studyAssetBlobRefs).insert(
          StudyAssetBlobRefsCompanion.insert(
            blobSha256: normalized,
            ownerKind: ownerKind.dbValue,
            ownerId: ownerId,
          ),
          mode: InsertMode.insertOrIgnore,
        );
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
    MediaTaskExpectation expectation,
  ) async {
    if (expectation.libraryId != libraryId) {
      throw const EchoError(
        code: EchoErrorCode.invalidInput,
        message: '任务目标学习语库与写入库不一致',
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
    if (expectedFp != null && row.contentFingerprint != expectedFp) {
      throw const EchoError(
        code: EchoErrorCode.staleTarget,
        message: '结果已过期：目标媒体内容指纹已变化',
      );
    }
    return row;
  }
}
