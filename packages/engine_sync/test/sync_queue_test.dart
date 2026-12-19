import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_sync/engine_sync.dart';
import 'package:test/test.dart';

void main() {
  late EchoDatabase db;
  late DriftSyncOperationQueue queue;

  setUp(() {
    db = EchoDatabase.inMemory();
    queue = DriftSyncOperationQueue(db);
  });

  tearDown(() => db.close());

  test('appends, reads, and marks local operations by Relay cursor', () async {
    final operation = SyncOperation.create(
      deviceId: 'device-a',
      entityType: 'flashcard',
      entityId: 'card-1',
      kind: SyncOperationKind.upsert,
      payload: <String, Object?>{'status': 'active'},
      createdAt: 1000,
    );

    final append = await queue.append(operation);
    expect(append, isA<Ok<SyncOperation, EchoError>>());

    final pending = await queue.pending();
    expect(pending.valueOrNull, hasLength(1));
    expect(pending.valueOrNull!.single.opId, operation.opId);
    expect(pending.valueOrNull!.single.localSeq, isNotNull);

    final mark = await queue.markPushed(
      operationIds: <String>[operation.opId],
      cursor: 7,
    );
    expect(mark, isA<Ok<void, EchoError>>());
    expect((await queue.pending()).valueOrNull, isEmpty);
  });

  test('keeps duplicate operation ids inside the Result contract', () async {
    final operation = SyncOperation.create(
      deviceId: 'device-a',
      entityType: 'media_progress',
      entityId: 'media-1',
      kind: SyncOperationKind.appendLog,
      payload: <String, Object?>{'positionMs': 100},
      createdAt: 1000,
    );
    expect((await queue.append(operation)).isOk, isTrue);
    final duplicate = await queue.append(operation);
    expect(duplicate, isA<Err<SyncOperation, EchoError>>());
    expect(duplicate.errorOrNull?.code, EchoErrorCode.storageError);
  });
}
