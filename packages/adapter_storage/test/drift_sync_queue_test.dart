import 'dart:convert';
import 'dart:typed_data';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_sync/engine_sync.dart';
import 'package:test/test.dart';

void main() {
  late EchoDatabase db;
  late DriftSyncOperationQueue queue;
  late DriftRemoteJobStore jobStore;

  setUp(() {
    db = EchoDatabase.inMemory();
    queue = DriftSyncOperationQueue(db);
    jobStore = DriftRemoteJobStore(db);
  });

  tearDown(() => db.close());

  test('DriftSyncOperationQueue appends, reads, marks pushed, and handles duplicates', () async {
    final op = SyncOperation.create(
      deviceId: 'device-a',
      entityType: 'flashcard',
      entityId: 'card-1',
      kind: SyncOperationKind.upsert,
      payload: const <String, Object?>{'status': 'active'},
      createdAt: 1000,
    );

    expect((await queue.append(op)).isOk, isTrue);
    expect(
      (await queue.append(op)).errorOrNull?.code,
      EchoErrorCode.storageError,
    );

    final pending = await queue.pending();
    expect(pending.valueOrNull, hasLength(1));
    expect(pending.valueOrNull!.single.opId, op.opId);
    expect(pending.valueOrNull!.single.localSeq, isNotNull);

    expect(
      (await queue.markPushed(operationIds: <String>[op.opId], cursor: 7)).isOk,
      isTrue,
    );
    expect((await queue.pending()).valueOrNull, isEmpty);
  });

  test('DriftRemoteJobStore persists and updates remote_jobs rows cleanly', () async {
    const job = RemoteJobRecord(
      jobId: 'job_sqlite_1',
      requesterDeviceId: 'iphone-1',
      serviceTypeId: 'builtin.import.youtube',
      manifestId: 'mf_1',
      status: 'running',
      progressFraction: 0.62,
      createdAt: 1000,
      expiresAt: 2000,
    );
    expect((await jobStore.insertJob(job)).isOk, isTrue);
    expect(
      (await jobStore.updateJob(
        'job_sqlite_1',
        status: 'completed',
        progressFraction: 1.0,
        resultMediaId: 'media_1',
      ))
          .isOk,
      isTrue,
    );

    final loaded = (await jobStore.getJob('job_sqlite_1')).valueOrNull;
    expect(loaded?.status, 'completed');
    expect(loaded?.progressFraction, 1.0);
    expect(loaded?.resultMediaId, 'media_1');

    // Sanity check ChaCha20HmacCredentialCipher round-trip in adapter_storage
    final cipher = ChaCha20HmacCredentialCipher();
    final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
    final aad = Uint8List.fromList(utf8.encode('sess|rpc|req|request'));
    final sealed = cipher.seal(Uint8List.fromList(<int>[1, 2, 3]), key: key, aad: aad);
    expect(cipher.open(sealed, key: key, aad: aad).valueOrNull, <int>[1, 2, 3]);
  });
}
