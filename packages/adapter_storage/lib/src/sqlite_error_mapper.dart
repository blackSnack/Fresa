import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:drift/isolate.dart';
import 'package:sqlite3/sqlite3.dart';

/// Unwraps Drift background-isolate and wrapper exceptions to inspect the
/// underlying database error (e.g., [SqliteException]).
Object _unwrapDatabaseError(Object error) {
  var current = error;
  for (var depth = 0; depth < 5; depth++) {
    if (current is DriftRemoteException) {
      current = current.remoteCause;
      continue;
    }
    if (current is DriftWrappedException) {
      final cause = current.cause;
      if (cause == null) break;
      current = cause;
      continue;
    }
    break;
  }
  return current;
}

/// Maps storage and SQLite constraint exceptions (including errors wrapped in
/// [DriftRemoteException] by background isolates) to [EchoError].
EchoError mapStorageError(
  Object error, {
  required String fallbackMessage,
  String? duplicatePathMessage,
  String? duplicateContainerMessage,
}) {
  final root = _unwrapDatabaseError(error);
  if (root is EchoError) return root;
  if (root is SqliteException) {
    final msg = root.message.toLowerCase();
    if (msg.contains('unique constraint failed')) {
      if (msg.contains('media_items.source_scheme') ||
          msg.contains('media_items.source_uri') ||
          msg.contains('idx_media_unique_source')) {
        return EchoError(
          code: EchoErrorCode.duplicatePath,
          message: duplicatePathMessage ?? '该路径已导入当前学习语库，请勿重复导入',
          cause: root,
        );
      }
      if (msg.contains('media_containers.kind') ||
          msg.contains('media_containers.title')) {
        return EchoError(
          code: EchoErrorCode.duplicateSeriesName,
          message: duplicateContainerMessage ?? '当前学习语库已存在同名同类型剧集/播客',
          cause: root,
        );
      }
      return EchoError(
        code: EchoErrorCode.invalidInput,
        message: '数据违反唯一性约束',
        cause: root,
      );
    }
    if (msg.contains('check constraint failed') ||
        msg.contains('foreign key constraint failed')) {
      return EchoError(
        code: EchoErrorCode.invalidInput,
        message: '数据约束校验失败',
        cause: root,
      );
    }
  }
  return EchoError(
    code: EchoErrorCode.storageError,
    message: fallbackMessage,
    cause: error,
  );
}
