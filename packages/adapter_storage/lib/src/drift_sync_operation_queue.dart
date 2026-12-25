import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_sync/engine_sync.dart';

/// Drift-backed local queue over the `sync_ops` table (owned by `adapter_storage`).
final class DriftSyncOperationQueue implements SyncOperationQueue {
  const DriftSyncOperationQueue(this.db);

  final EchoDatabase db;

  @override
  Future<Result<SyncOperation, EchoError>> append(
    SyncOperation operation,
  ) async {
    try {
      await db.into(db.syncOps).insert(
            SyncOpsCompanion.insert(
              opId: operation.opId,
              deviceId: operation.deviceId,
              entityType: operation.entityType,
              entityId: operation.entityId,
              opType: operation.kind.value,
              payloadJson: operation.payloadJson,
              createdAt: operation.createdAt,
            ),
          );
      return Ok(operation);
    } catch (error) {
      return Err(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to append sync operation',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<List<SyncOperation>, EchoError>> pending({
    int limit = 100,
  }) async {
    try {
      final safeLimit = limit.clamp(1, 1000).toInt();
      final rows = await (db.select(db.syncOps)
            ..where((table) => table.pushedCursor.equals(0))
            ..limit(safeLimit))
          .get();
      return Ok(rows.map(_fromRow).toList(growable: false));
    } catch (error) {
      return Err(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to load pending sync operations',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> markPushed({
    required Iterable<String> operationIds,
    required int cursor,
  }) async {
    try {
      await db.transaction(() async {
        for (final operationId in operationIds) {
          await (db.update(db.syncOps)
                ..where((table) => table.opId.equals(operationId)))
              .write(SyncOpsCompanion(pushedCursor: Value(cursor)));
        }
      });
      return const Ok(null);
    } catch (error) {
      return Err(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to mark sync operations as pushed',
          cause: error,
        ),
      );
    }
  }

  SyncOperation _fromRow(SyncOp row) => SyncOperation(
        localSeq: row.localSeq,
        opId: row.opId,
        deviceId: row.deviceId,
        entityType: row.entityType,
        entityId: row.entityId,
        kind: SyncOperationKind.fromValue(row.opType),
        payloadJson: row.payloadJson,
        pushedCursor: row.pushedCursor,
        createdAt: row.createdAt,
      );
}
