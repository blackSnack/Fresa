import 'package:core_foundation/core_foundation.dart';
import 'package:meta/meta.dart';

/// Pure-Dart immutable record describing a host-side remote delegation job
/// (replaces leaking Drift's generated `RemoteJob` row class out of storage).
@immutable
final class RemoteJobRecord {
  const RemoteJobRecord({
    required this.jobId,
    required this.requesterDeviceId,
    required this.serviceTypeId,
    required this.manifestId,
    required this.status,
    required this.progressFraction,
    required this.createdAt,
    required this.expiresAt,
    this.resultMediaId,
    this.errorCode,
  });

  final String jobId;
  final String requesterDeviceId;
  final String serviceTypeId;
  final String manifestId;
  final String status;
  final double progressFraction;
  final String? resultMediaId;
  final String? errorCode;
  final int createdAt;
  final int expiresAt;

  RemoteJobRecord copyWith({
    String? status,
    double? progressFraction,
    String? resultMediaId,
    String? errorCode,
  }) {
    return RemoteJobRecord(
      jobId: jobId,
      requesterDeviceId: requesterDeviceId,
      serviceTypeId: serviceTypeId,
      manifestId: manifestId,
      status: status ?? this.status,
      progressFraction: progressFraction ?? this.progressFraction,
      resultMediaId: resultMediaId ?? this.resultMediaId,
      errorCode: errorCode ?? this.errorCode,
      createdAt: createdAt,
      expiresAt: expiresAt,
    );
  }
}

/// Pure-Dart persistence seam for host-side `remote_jobs` state recovery.
/// Concrete SQLite/Drift storage lives strictly in `adapter_storage`.
abstract interface class RemoteJobStore {
  Future<Result<void, EchoError>> insertJob(RemoteJobRecord job);

  Future<Result<void, EchoError>> updateJob(
    String jobId, {
    String? status,
    double? progressFraction,
    String? resultMediaId,
    String? errorCode,
  });

  Future<Result<RemoteJobRecord?, EchoError>> getJob(String jobId);
}

/// Pure in-memory [RemoteJobStore] for tests and non-persistent compositions.
final class InMemoryRemoteJobStore implements RemoteJobStore {
  final Map<String, RemoteJobRecord> _jobs = <String, RemoteJobRecord>{};

  List<RemoteJobRecord> get allJobs =>
      List<RemoteJobRecord>.unmodifiable(_jobs.values);

  @override
  Future<Result<void, EchoError>> insertJob(RemoteJobRecord job) async {
    if (_jobs.containsKey(job.jobId)) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Remote job ID already exists',
        ),
      );
    }
    _jobs[job.jobId] = job;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> updateJob(
    String jobId, {
    String? status,
    double? progressFraction,
    String? resultMediaId,
    String? errorCode,
  }) async {
    final existing = _jobs[jobId];
    if (existing == null) return const Ok<void, EchoError>(null);
    _jobs[jobId] = existing.copyWith(
      status: status,
      progressFraction: progressFraction,
      resultMediaId: resultMediaId,
      errorCode: errorCode,
    );
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<RemoteJobRecord?, EchoError>> getJob(String jobId) async {
    return Ok<RemoteJobRecord?, EchoError>(_jobs[jobId]);
  }
}
