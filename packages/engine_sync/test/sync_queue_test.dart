import 'package:core_foundation/core_foundation.dart';
import 'package:engine_sync/engine_sync.dart';
import 'package:test/test.dart';

final class _FakeRemoteJobStore implements RemoteJobStore {
  final Map<String, RemoteJobRecord> _items = <String, RemoteJobRecord>{};

  @override
  Future<Result<void, EchoError>> insertJob(RemoteJobRecord job) async {
    if (_items.containsKey(job.jobId)) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.storageError, message: 'exists'),
      );
    }
    _items[job.jobId] = job;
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
    final prev = _items[jobId];
    if (prev == null) return const Ok<void, EchoError>(null);
    _items[jobId] = prev.copyWith(
      status: status,
      progressFraction: progressFraction,
      resultMediaId: resultMediaId,
      errorCode: errorCode,
    );
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<RemoteJobRecord?, EchoError>> getJob(String jobId) async =>
      Ok<RemoteJobRecord?, EchoError>(_items[jobId]);
}

void main() {
  test('pure-Dart RemoteJobStore contract stores, updates, and rejects duplicates', () async {
    final store = _FakeRemoteJobStore();
    const job = RemoteJobRecord(
      jobId: 'job-1',
      requesterDeviceId: 'iphone-1',
      serviceTypeId: 'builtin.import.youtube',
      manifestId: 'mf-1',
      status: 'queued',
      progressFraction: 0.0,
      createdAt: 1000,
      expiresAt: 2000,
    );

    expect((await store.insertJob(job)).isOk, isTrue);
    expect(
      (await store.insertJob(job)).errorOrNull?.code,
      EchoErrorCode.storageError,
    );
    await store.updateJob(
      'job-1',
      status: 'completed',
      progressFraction: 1.0,
      resultMediaId: 'media-1',
    );
    final loaded = (await store.getJob('job-1')).valueOrNull;
    expect(loaded?.status, 'completed');
    expect(loaded?.progressFraction, 1.0);
    expect(loaded?.resultMediaId, 'media-1');
  });
}
