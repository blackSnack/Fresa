import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';

/// Current storage usage breakdown across `TempCache/` and `PersistentAssets/`.
final class StorageStats {
  const StorageStats({
    required this.tempCacheBytes,
    required this.persistentAssetBytes,
    required this.orphanBlobCount,
  });

  final int tempCacheBytes;
  final int persistentAssetBytes;
  final int orphanBlobCount;
}

/// Summary returned after [StorageMaintenanceService.cleanCacheAndOrphans].
final class StorageCleanupReport {
  const StorageCleanupReport({
    required this.deletedTempBytes,
    required this.deletedOrphanCount,
    required this.preservedPersistentBytes,
  });

  final int deletedTempBytes;
  final int deletedOrphanCount;
  final int preservedPersistentBytes;
}

/// Inspects and reclaims `TempCache/` and zero-ref `asset_blobs` orphans
/// while strictly preserving 100% of active `PersistentAssets/` clip audio.
final class StorageMaintenanceService {
  StorageMaintenanceService({
    required this.db,
    this.storageRoot,
  });

  final EchoDatabase db;
  final Directory? storageRoot;

  Future<Result<StorageStats, EchoError>> inspectStorage() async {
    try {
      final tempBytes = await _directorySizeBytes(_tempCacheDir());
      final allBlobs = await db.select(db.assetBlobs).get();
      var persistentBytes = 0;
      var orphanCount = 0;
      for (final b in allBlobs) {
        if (b.refCount > 0) {
          persistentBytes += b.byteSize;
        } else {
          orphanCount++;
        }
      }
      return Ok<StorageStats, EchoError>(
        StorageStats(
          tempCacheBytes: tempBytes,
          persistentAssetBytes: persistentBytes,
          orphanBlobCount: orphanCount,
        ),
      );
    } catch (e) {
      return Err<StorageStats, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取存储空间统计失败',
          cause: e,
        ),
      );
    }
  }

  /// Deletes `TempCache/` contents and `asset_blobs` where `ref_count <= 0`.
  /// Active `PersistentAssets/` (`ref_count > 0`) are never touched.
  Future<Result<StorageCleanupReport, EchoError>> cleanCacheAndOrphans() async {
    try {
      var deletedTempBytes = 0;
      final cacheDir = _tempCacheDir();
      if (cacheDir != null && await cacheDir.exists()) {
        await for (final entity in cacheDir.list(recursive: true)) {
          if (entity is File) {
            deletedTempBytes += await entity.length();
            await entity.delete();
          }
        }
      }

      final orphans = await (db.select(db.assetBlobs)
            ..where((t) => t.refCount.isSmallerOrEqualValue(0)))
          .get();

      var deletedOrphans = 0;
      for (final orphan in orphans) {
        if (storageRoot != null) {
          final file = File('${storageRoot!.path}/${orphan.localRelPath}');
          if (await file.exists()) {
            await file.delete();
          }
        }
        await (db.delete(db.assetBlobs)
              ..where((t) => t.sha256.equals(orphan.sha256)))
            .go();
        deletedOrphans++;
      }

      final activeBlobs = await (db.select(db.assetBlobs)
            ..where((t) => t.refCount.isBiggerThanValue(0)))
          .get();
      final preservedBytes = activeBlobs.fold<int>(
        0,
        (sum, b) => sum + b.byteSize,
      );

      return Ok<StorageCleanupReport, EchoError>(
        StorageCleanupReport(
          deletedTempBytes: deletedTempBytes,
          deletedOrphanCount: deletedOrphans,
          preservedPersistentBytes: preservedBytes,
        ),
      );
    } catch (e) {
      return Err<StorageCleanupReport, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '清理缓存失败',
          cause: e,
        ),
      );
    }
  }

  Directory? _tempCacheDir() {
    if (storageRoot == null) return null;
    return Directory('${storageRoot!.path}/TempCache');
  }

  Future<int> _directorySizeBytes(Directory? dir) async {
    if (dir == null || !dir.existsSync()) return 0;
    var total = 0;
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is File) {
        total += entity.lengthSync();
      }
    }
    return total;
  }
}
