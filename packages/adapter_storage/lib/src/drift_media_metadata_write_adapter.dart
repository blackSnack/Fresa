import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';

/// Drift-backed adapter executing narrow metadata, cover, and playback position
/// updates on behalf of the composition root (ADR-0007 Rule #6).
final class DriftMediaMetadataWriteAdapter implements MediaMetadataWritePort {
  const DriftMediaMetadataWriteAdapter(this.db);

  final EchoDatabase db;

  @override
  Future<Result<void, EchoError>> updateMediaMetadata({
    required String mediaId,
    int? durationMs,
    String? coverBlobHash,
  }) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await (db.update(db.mediaItems)..where((t) => t.id.equals(mediaId))).write(
        MediaItemsCompanion(
          durationMs:
              durationMs != null ? Value(durationMs) : const Value.absent(),
          coverBlobHash: coverBlobHash != null
              ? Value(coverBlobHash)
              : const Value.absent(),
          updatedAt: Value(now),
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '更新媒体元数据失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> updateContainerCover({
    required String containerId,
    required String coverBlobHash,
  }) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await (db.update(db.mediaContainers)
            ..where((t) => t.id.equals(containerId)))
          .write(
        MediaContainersCompanion(
          coverBlobHash: Value(coverBlobHash),
          updatedAt: Value(now),
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '更新剧集封面失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> updatePlaybackPosition({
    required String mediaId,
    required int positionMs,
    int? durationMs,
  }) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await (db.update(db.mediaItems)..where((t) => t.id.equals(mediaId))).write(
        MediaItemsCompanion(
          lastPositionMs: Value(positionMs),
          durationMs: durationMs != null && durationMs > 0
              ? Value(durationMs)
              : const Value.absent(),
          updatedAt: Value(now),
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '保存播放进度失败',
          cause: e,
        ),
      );
    }
  }
}
