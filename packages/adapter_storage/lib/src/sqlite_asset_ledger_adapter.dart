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

/// Concrete [AssetLedgerPort] owning per-library CAS files and explicit
/// `asset_blob_refs` rows (ADR-0005, ADR-0008).
final class SqliteAssetLedgerAdapter implements AssetLedgerPort {
  SqliteAssetLedgerAdapter({
    required this.pool,
    this.persistFiles = true,
  });

  final StorageDatabasePool pool;
  final bool persistFiles;

  @override
  Future<Result<AssetBlobRecord, EchoError>> putAssetBytes(
    StudyLibraryId libraryId, {
    required Uint8List bytes,
    required String mimeType,
    required String extension,
    required AssetOwnerKind ownerKind,
    required String ownerId,
    bool syncedRemote = false,
  }) async {
    final normalizedOwnerId = ownerId.trim();
    if (normalizedOwnerId.isEmpty) {
      return const Err<AssetBlobRecord, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'ownerId 不能为空',
        ),
      );
    }

    final hash = sha256.convert(bytes).toString();
    final relPath = persistFiles
        ? StoragePaths.buildLibraryAssetRelPath(
            libraryId: libraryId,
            sha256: hash,
            extension: extension,
          )
        : '';

    return pool.runWithLibraryAssetLock(libraryId, () async {
      final targetFile =
          persistFiles ? pool.paths.resolveRelativeFile(relPath) : null;
      File? tempFile;
      var wroteNewFile = false;

      try {
        if (targetFile != null && !await targetFile.exists()) {
          await targetFile.parent.create(recursive: true);
          tempFile = File(
            '${targetFile.path}.${UuidV4.generate()}.tmp',
          );
          await tempFile.writeAsBytes(bytes, flush: true);
          await tempFile.rename(targetFile.path);
          tempFile = null;
          wroteNewFile = true;
        }

        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        final row =
            await pool.withLibraryDb(libraryId, (StudyLibraryDatabase db) {
          return db.transaction(() async {
            await db.into(db.studyAssetBlobs).insert(
                  StudyAssetBlobsCompanion.insert(
                    sha256: hash,
                    mimeType: mimeType,
                    byteSize: bytes.length,
                    localRelPath: relPath,
                    syncedRemote: Value(syncedRemote),
                    createdAt: now,
                  ),
                  mode: InsertMode.insertOrIgnore,
                );
            await AssetLedgerTx.attachRef(
              db,
              blobSha256: hash,
              ownerKind: ownerKind,
              ownerId: normalizedOwnerId,
            );
            return (db.select(db.studyAssetBlobs)
                  ..where((t) => t.sha256.equals(hash)))
                .getSingle();
          });
        });

        return Ok<AssetBlobRecord, EchoError>(
          StorageMappers.assetBlobFromRow(row),
        );
      } catch (e) {
        if (tempFile != null) {
          try {
            await StoragePaths.deleteFileAsync(tempFile);
          } catch (_) {
            // Best-effort temp file cleanup.
          }
        }
        if (wroteNewFile && targetFile != null) {
          try {
            final refsRemaining = await pool.withLibraryDb(
              libraryId,
              (StudyLibraryDatabase db) => AssetLedgerTx.countRefs(db, hash),
            );
            if (refsRemaining == 0) {
              await StoragePaths.deleteFileAsync(targetFile);
            }
          } catch (_) {
            // Orphan sweep recovers any residual unreferenced file.
          }
        }
        return Err<AssetBlobRecord, EchoError>(
          mapStorageError(e, fallbackMessage: '写入库内 CAS 资产失败'),
        );
      }
    });
  }

  @override
  Future<Result<void, EchoError>> attachAssetRef(
    StudyLibraryId libraryId,
    AssetBlobRef ref,
  ) async {
    if (ref.libraryId != libraryId) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '资产引用所属学习语库与目标库不一致',
        ),
      );
    }
    try {
      await pool.withLibraryDb(libraryId, (StudyLibraryDatabase db) async {
        await AssetLedgerTx.attachRef(
          db,
          blobSha256: ref.blobSha256,
          ownerKind: ref.ownerKind,
          ownerId: ref.ownerId,
        );
      });
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '登记资产引用失败'),
      );
    }
  }

  @override
  Future<Result<int, EchoError>> releaseAssetRef(
    StudyLibraryId libraryId,
    AssetBlobRef ref,
  ) async {
    if (ref.libraryId != libraryId) {
      return const Err<int, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '资产引用所属学习语库与目标库不一致',
        ),
      );
    }
    try {
      final outcome = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          return db.transaction(() async {
            final remaining = await AssetLedgerTx.releaseSpecificRef(
              db,
              blobSha256: ref.blobSha256,
              ownerKind: ref.ownerKind,
              ownerId: ref.ownerId,
            );
            final reclaimed = remaining == 0
                ? await AssetLedgerTx.reclaimZeroRefBlobs(
                    db,
                    <String>[ref.blobSha256],
                  )
                : (deletedBlobCount: 0, relPathsToDelete: const <String>[]);
            return (
              remaining: remaining,
              relPathsToDelete: reclaimed.relPathsToDelete,
            );
          });
        },
      );
      await AssetLedgerTx.deleteUnreferencedFilesAsync(
        pool,
        libraryId,
        outcome.relPathsToDelete,
        persistFiles: persistFiles,
      );
      return Ok<int, EchoError>(outcome.remaining);
    } catch (e) {
      return Err<int, EchoError>(
        mapStorageError(e, fallbackMessage: '释放资产引用失败'),
      );
    }
  }

  @override
  Future<Result<List<AssetBlobRef>, EchoError>> listAssetRefs(
    StudyLibraryId libraryId,
    String blobSha256,
  ) async {
    try {
      final normalized = blobSha256.trim().toLowerCase();
      final rows = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyAssetBlobRefs)
              ..where((t) => t.blobSha256.equals(normalized)))
            .get(),
      );
      return Ok<List<AssetBlobRef>, EchoError>(
        rows
            .map((r) => StorageMappers.assetBlobRefFromRow(libraryId, r))
            .toList(growable: false),
      );
    } catch (e) {
      return Err<List<AssetBlobRef>, EchoError>(
        mapStorageError(e, fallbackMessage: '读取资产引用账本失败'),
      );
    }
  }

  @override
  Future<Result<List<AssetBlobRef>, EchoError>> listAssetRefsByOwner(
    StudyLibraryId libraryId,
    AssetOwnerKind ownerKind,
    String ownerId,
  ) async {
    try {
      final rows = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyAssetBlobRefs)
              ..where(
                (t) =>
                    t.ownerKind.equals(ownerKind.dbValue) &
                    t.ownerId.equals(ownerId.trim()),
              ))
            .get(),
      );
      return Ok<List<AssetBlobRef>, EchoError>(
        rows
            .map((r) => StorageMappers.assetBlobRefFromRow(libraryId, r))
            .toList(growable: false),
      );
    } catch (e) {
      return Err<List<AssetBlobRef>, EchoError>(
        mapStorageError(e, fallbackMessage: '按实体查询资产引用失败'),
      );
    }
  }

  @override
  Future<Result<AssetBlobRecord?, EchoError>> getAssetBlob(
    StudyLibraryId libraryId,
    String blobSha256,
  ) async {
    try {
      final normalized = blobSha256.trim().toLowerCase();
      final row = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyAssetBlobs)
              ..where((t) => t.sha256.equals(normalized)))
            .getSingleOrNull(),
      );
      return Ok<AssetBlobRecord?, EchoError>(
        row == null ? null : StorageMappers.assetBlobFromRow(row),
      );
    } catch (e) {
      return Err<AssetBlobRecord?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取资产元数据失败'),
      );
    }
  }

  @override
  Future<Result<Uint8List?, EchoError>> readAssetBytes(
    StudyLibraryId libraryId,
    String blobSha256,
  ) async {
    try {
      final blobRes = await getAssetBlob(libraryId, blobSha256);
      if (blobRes.isErr) {
        return Err<Uint8List?, EchoError>(blobRes.errorOrNull!);
      }
      final blob = blobRes.valueOrNull;
      if (blob == null || blob.localRelPath.isEmpty || !persistFiles) {
        return const Ok<Uint8List?, EchoError>(null);
      }
      final file = pool.paths.resolveRelativeFile(blob.localRelPath);
      if (!StoragePaths.isStrictlyInside(
        pool.paths.libraryAssetsDir(libraryId),
        file,
      )) {
        return const Err<Uint8List?, EchoError>(
          EchoError(
            code: EchoErrorCode.permissionDenied,
            message: '资产路径越界，已拒绝读取',
          ),
        );
      }
      if (!await file.exists()) {
        return const Ok<Uint8List?, EchoError>(null);
      }
      return Ok<Uint8List?, EchoError>(await file.readAsBytes());
    } catch (e) {
      return Err<Uint8List?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取资产文件失败'),
      );
    }
  }

  @override
  Future<Result<OrphanAssetSweepReport, EchoError>> sweepOrphanAssetFiles(
    StudyLibraryId libraryId, {
    Duration minAge = const Duration(minutes: 5),
    CancelToken? cancelToken,
  }) async {
    return pool.runWithLibraryAssetLock(libraryId, () async {
      try {
        if (cancelToken?.isCancelled ?? false) {
          return const Err<OrphanAssetSweepReport, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '孤儿资产清扫已取消'),
          );
        }

        final dbSweep = await pool.withLibraryDb(
          libraryId,
          (StudyLibraryDatabase db) async {
            return db.transaction(() async {
              final allBlobs = await db.select(db.studyAssetBlobs).get();
              final allRefs = await db.select(db.studyAssetBlobRefs).get();
              final activeHashes = allRefs.map((r) => r.blobSha256).toSet();

              var deletedZeroRefBlobCount = 0;
              final activeNormalizedPaths = <String>{};
              for (final blob in allBlobs) {
                if (activeHashes.contains(blob.sha256)) {
                  if (blob.localRelPath.isNotEmpty) {
                    final abs =
                        pool.paths.resolveRelativeFile(blob.localRelPath);
                    activeNormalizedPaths.add(
                      StoragePaths.normalizePathForSet(abs),
                    );
                  }
                } else {
                  await (db.delete(db.studySubtitlePayloads)
                        ..where((t) => t.sha256.equals(blob.sha256)))
                      .go();
                  await (db.delete(db.studyAssetBlobs)
                        ..where((t) => t.sha256.equals(blob.sha256)))
                      .go();
                  deletedZeroRefBlobCount++;
                }
              }

              final allPayloads =
                  await db.select(db.studySubtitlePayloads).get();
              var deletedOrphanPayloadCount = 0;
              for (final payload in allPayloads) {
                if (!activeHashes.contains(payload.sha256)) {
                  await (db.delete(db.studySubtitlePayloads)
                        ..where((t) => t.sha256.equals(payload.sha256)))
                      .go();
                  deletedOrphanPayloadCount++;
                }
              }

              return (
                activeNormalizedPaths: activeNormalizedPaths,
                preservedActiveBlobCount: activeHashes.length,
                deletedZeroRefBlobCount: deletedZeroRefBlobCount,
                deletedOrphanPayloadCount: deletedOrphanPayloadCount,
              );
            });
          },
        );

        var scannedFileCount = 0;
        var deletedOrphanFileCount = 0;
        var skippedRecentFileCount = 0;
        var deletedBytes = 0;

        final assetsDir = pool.paths.libraryAssetsDir(libraryId);
        if (persistFiles && await assetsDir.exists()) {
          final now = DateTime.now();
          await for (final entity in assetsDir.list(recursive: true)) {
            if (cancelToken?.isCancelled ?? false) {
              return const Err<OrphanAssetSweepReport, EchoError>(
                EchoError(
                  code: EchoErrorCode.cancelled,
                  message: '孤儿资产清扫已取消',
                ),
              );
            }
            if (entity is! File) continue;
            if (!StoragePaths.isStrictlyInside(assetsDir, entity)) continue;
            scannedFileCount++;
            final normalized = StoragePaths.normalizePathForSet(entity);
            if (dbSweep.activeNormalizedPaths.contains(normalized)) continue;

            if (minAge > Duration.zero) {
              final stat = await entity.stat();
              if (now.difference(stat.modified) < minAge) {
                skippedRecentFileCount++;
                continue;
              }
            }

            final size = await entity.length();
            if (await StoragePaths.deleteFileAsync(entity)) {
              deletedOrphanFileCount++;
              deletedBytes += size;
            }
          }
        }

        return Ok<OrphanAssetSweepReport, EchoError>(
          OrphanAssetSweepReport(
            scannedFileCount: scannedFileCount,
            deletedOrphanFileCount: deletedOrphanFileCount,
            deletedZeroRefBlobCount: dbSweep.deletedZeroRefBlobCount,
            deletedOrphanPayloadCount: dbSweep.deletedOrphanPayloadCount,
            preservedActiveBlobCount: dbSweep.preservedActiveBlobCount,
            skippedRecentFileCount: skippedRecentFileCount,
            deletedBytes: deletedBytes,
          ),
        );
      } catch (e) {
        return Err<OrphanAssetSweepReport, EchoError>(
          mapStorageError(e, fallbackMessage: '清扫库内孤儿资产文件失败'),
        );
      }
    });
  }
}
