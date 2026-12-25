import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';

import 'echo_database_write_ops.dart';

/// Pure-Dart setting persistence adapter wrapping legacy `EchoDatabase`
/// `app_settings` table inside `adapter_storage` (ADR-0007 Rule #6).
final class DriftAppSettingsStore implements AppSettingStorePort {
  const DriftAppSettingsStore(this.db);

  final EchoDatabase db;

  @override
  Future<Result<String?, EchoError>> getSetting(String key) async {
    try {
      return Ok<String?, EchoError>(await db.getSetting(key));
    } catch (e) {
      return Err<String?, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取设置项失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> setSetting(
    String key,
    String valueJson, {
    int? updatedAtMs,
  }) async {
    try {
      await db.setSetting(key, valueJson, updatedAtMs: updatedAtMs);
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '保存设置项失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> deleteSetting(String key) async {
    try {
      await (db.delete(db.appSettings)..where((t) => t.key.equals(key))).go();
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '删除设置项失败',
          cause: e,
        ),
      );
    }
  }
}
