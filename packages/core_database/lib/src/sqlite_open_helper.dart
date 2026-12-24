import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart';

/// Applies the required Stage 2.95 SQLite pragmas (ADR-0008).
///
/// WAL mode is enabled for persistent file-backed databases; in-memory SQLite
/// databases cannot use WAL and only apply durability/timeout/FK pragmas.
void configureSqlitePragmas(
  Database rawDb, {
  required bool enableWal,
}) {
  if (enableWal) {
    rawDb.execute('PRAGMA journal_mode = WAL;');
  }
  rawDb.execute('PRAGMA synchronous = NORMAL;');
  rawDb.execute('PRAGMA busy_timeout = 5000;');
  rawDb.execute('PRAGMA foreign_keys = ON;');
}

/// Opens a persistent SQLite database on a dedicated background isolate with
/// `WAL`, `synchronous = NORMAL`, `busy_timeout = 5000`, and `foreign_keys = ON`.
Future<QueryExecutor> openSqliteInBackground(File file) async {
  await file.parent.create(recursive: true);
  return NativeDatabase.createInBackground(
    file,
    setup: (Database rawDb) {
      configureSqlitePragmas(rawDb, enableWal: true);
    },
  );
}

/// Creates an isolated in-memory SQLite executor for fast unit tests.
QueryExecutor openSqliteInMemory() {
  return NativeDatabase.memory(
    setup: (Database rawDb) {
      configureSqlitePragmas(rawDb, enableWal: false);
    },
  );
}
