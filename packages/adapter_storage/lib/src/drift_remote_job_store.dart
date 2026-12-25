import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_sync/engine_sync.dart';

/// Drift-backed implementation of [RemoteJobStore] confined to `adapter_storage`.
final class DriftRemoteJobStore implements RemoteJobStore {
  const DriftRemoteJobStore(this.db);

  final EchoDatabase db;

  @override
  Future<Result<void, EchoError>> insertJob(RemoteJobRecord job) async {
    try {
      await db.into(db.remoteJobs).insert(
            RemoteJobsCompanion.insert(
              jobId: job.jobId,
              requesterDeviceId: job.requesterDeviceId,
              serviceTypeId: job.serviceTypeId,
              manifestId: job.manifestId,
              status: job.status,
              progressFraction: Value(job.progressFraction),
              resultMediaId: Value(job.resultMediaId),
              errorCode: Value(job.errorCode),
              createdAt: job.createdAt,
              expiresAt: job.expiresAt,
            ),
          );
      return const Ok<void, EchoError>(null);
    } catch (error) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '保存远程任务状态失败',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> updateJob(
    String jobId, {
    String? status,
    double? progressFraction,
    String? resultMediaId,
    String? errorCode,
  }) async {
    try {
      await (db.update(db.remoteJobs)
            ..where((table) => table.jobId.equals(jobId)))
          .write(
        RemoteJobsCompanion(
          status: status != null ? Value(status) : const Value.absent(),
          progressFraction: progressFraction != null
              ? Value(progressFraction)
              : const Value.absent(),
          resultMediaId: resultMediaId != null
              ? Value(resultMediaId)
              : const Value.absent(),
          errorCode:
              errorCode != null ? Value(errorCode) : const Value.absent(),
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (error) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '更新远程任务状态失败',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<RemoteJobRecord?, EchoError>> getJob(String jobId) async {
    try {
      final row = await (db.select(db.remoteJobs)
            ..where((table) => table.jobId.equals(jobId)))
          .getSingleOrNull();
      return Ok<RemoteJobRecord?, EchoError>(row == null ? null : _fromRow(row));
    } catch (error) {
      return Err<RemoteJobRecord?, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '查询远程任务状态失败',
          cause: error,
        ),
      );
    }
  }

  RemoteJobRecord _fromRow(RemoteJob row) => RemoteJobRecord(
        jobId: row.jobId,
        requesterDeviceId: row.requesterDeviceId,
        serviceTypeId: row.serviceTypeId,
        manifestId: row.manifestId,
        status: row.status,
        progressFraction: row.progressFraction,
        resultMediaId: row.resultMediaId,
        errorCode: row.errorCode,
        createdAt: row.createdAt,
        expiresAt: row.expiresAt,
      );
}
