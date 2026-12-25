import 'dart:async';
import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;

import 'storage_paths.dart';

typedef GlobalDatabaseFactory = Future<GlobalDatabase> Function(File file);
typedef StudyDatabaseFactory = Future<StudyLibraryDatabase> Function(
  StudyLibraryId libraryId,
  File file,
);

final class _LibraryPoolEntry {
  _LibraryPoolEntry(this.db);

  final StudyLibraryDatabase db;
  int activeLeases = 0;
  bool pinned = false;
  bool closing = false;
}

/// Manages `global.sqlite` and per-[StudyLibraryId] background-isolate SQLite
/// connections with reference-counted lease reuse and automatic reclamation of
/// unpinned temporary connections (ADR-0008).
final class StorageDatabasePool {
  StorageDatabasePool({
    required Directory rootDir,
    GlobalDatabaseFactory? globalDbFactory,
    StudyDatabaseFactory? studyDbFactory,
  })  : paths = StoragePaths(rootDir),
        _globalDbFactory = globalDbFactory ?? GlobalDatabase.openFile,
        _studyDbFactory = studyDbFactory ??
            ((StudyLibraryId _, File file) =>
                StudyLibraryDatabase.openFile(file)),
        _keepEntriesOpen = false {
    // Multiple distinct physical files (`study_en.sqlite`, `study_es.sqlite`,
    // etc.) intentionally share the `StudyLibraryDatabase` schema class.
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  }

  /// Creates an in-memory database pool keeping entries open until [closeAll]
  /// so widget tests running under `FakeAsync` never lose unpinned schema state.
  StorageDatabasePool.inMemory({
    required Directory rootDir,
    required GlobalDatabaseFactory globalDbFactory,
    required StudyDatabaseFactory studyDbFactory,
  })  : paths = StoragePaths(rootDir),
        _globalDbFactory = globalDbFactory,
        _studyDbFactory = studyDbFactory,
        _keepEntriesOpen = true {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  }

  final StoragePaths paths;
  final GlobalDatabaseFactory _globalDbFactory;
  final StudyDatabaseFactory _studyDbFactory;
  final bool _keepEntriesOpen;

  GlobalDatabase? _globalDb;
  Future<GlobalDatabase>? _openingGlobal;

  final Map<StudyLibraryId, _LibraryPoolEntry> _entries =
      <StudyLibraryId, _LibraryPoolEntry>{};
  final Map<StudyLibraryId, Future<_LibraryPoolEntry>> _openingLibraries =
      <StudyLibraryId, Future<_LibraryPoolEntry>>{};
  final Set<StudyLibraryId> _pendingPins = <StudyLibraryId>{};
  final Map<StudyLibraryId, Future<void>> _closingByLibrary =
      <StudyLibraryId, Future<void>>{};
  final Set<Future<void>> _closingFutures = <Future<void>>{};
  final Map<StudyLibraryId, Future<void>> _libraryAssetLocks =
      <StudyLibraryId, Future<void>>{};
  Future<void> _sharedDownloadLock = Future<void>.value();
  bool _disposed = false;

  /// Serializes all CAS filesystem reads/writes/deletes for [libraryId] so
  /// concurrent `putAssetBytes`, post-commit unlinks, and orphan sweeps never
  /// race on the same content-addressed path.
  Future<T> runWithLibraryAssetLock<T>(
    StudyLibraryId libraryId,
    Future<T> Function() action,
  ) {
    final previous = _libraryAssetLocks[libraryId] ?? Future<void>.value();
    final completer = Completer<void>();
    final chained = previous.then((_) => completer.future);
    _libraryAssetLocks[libraryId] = chained;
    return previous.then((_) async {
      try {
        return await action();
      } finally {
        completer.complete();
        if (identical(_libraryAssetLocks[libraryId], chained)) {
          unawaited(_libraryAssetLocks.remove(libraryId));
        }
      }
    });
  }

  /// Serializes shared-download cleanup checks and file unlinks in `global.sqlite`.
  Future<T> runWithSharedDownloadLock<T>(Future<T> Function() action) {
    final previous = _sharedDownloadLock;
    final completer = Completer<void>();
    _sharedDownloadLock = previous.then((_) => completer.future);
    return previous.then((_) async {
      try {
        return await action();
      } finally {
        completer.complete();
      }
    });
  }

  /// Returns the singleton `global.sqlite` database, opening it lazily on a
  /// background isolate with WAL enabled.
  Future<GlobalDatabase> acquireGlobalDb() async {
    if (_disposed) {
      throw StateError('StorageDatabasePool has been closed');
    }
    final existing = _globalDb;
    if (existing != null) return existing;

    final inflight = _openingGlobal;
    if (inflight != null) return inflight;

    final future = _globalDbFactory(paths.globalDbFile);
    _openingGlobal = future;
    try {
      final opened = await future;
      if (_disposed) {
        await opened.close();
        throw StateError('StorageDatabasePool was closed while opening global.sqlite');
      }
      _globalDb = opened;
      return opened;
    } finally {
      if (identical(_openingGlobal, future)) {
        _openingGlobal = null;
      }
    }
  }

  /// Opens (or reuses) [libraryId]'s connection inside a reference-counted lease.
  ///
  /// When the last lease completes on an unpinned library, the temporary
  /// connection is closed and removed automatically.
  Future<T> withLibraryDb<T>(
    StudyLibraryId libraryId,
    Future<T> Function(StudyLibraryDatabase db) action,
  ) async {
    final entry = await _acquireEntry(libraryId);
    entry.activeLeases++;
    try {
      return await action(entry.db);
    } finally {
      entry.activeLeases--;
      await _maybeReclaim(libraryId, entry);
    }
  }

  /// Opens and validates [libraryId]'s database schema before switching foreground
  /// state ("先验后切", ADR-0008).
  Future<Result<void, EchoError>> openAndVerifyLibrary(
    StudyLibraryId libraryId,
  ) async {
    try {
      await withLibraryDb<void>(libraryId, (StudyLibraryDatabase db) async {
        await db.customSelect('SELECT 1 AS ok;').getSingle();
        await db
            .customSelect(
              "SELECT name FROM sqlite_master WHERE type = 'table' "
              "AND name IN ('media_items', 'asset_blob_refs', 'subtitle_fts');",
            )
            .get()
            .then((rows) {
          if (rows.length < 3) {
            throw StateError(
              'study_${libraryId.value}.sqlite is missing required tables',
            );
          }
        });
      });
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '打开或校验学习语库 ${libraryId.value} 失败',
          cause: e,
        ),
      );
    }
  }

  /// Pins [libraryId] as a persistent foreground connection so it stays open
  /// across operations until [unpinForegroundLibrary] is called.
  Future<Result<void, EchoError>> pinForegroundLibrary(
    StudyLibraryId libraryId,
  ) async {
    _pendingPins.add(libraryId);
    try {
      final entry = await _acquireEntry(libraryId);
      // Respect a concurrent unpinForegroundLibrary() that arrived during open.
      entry.pinned = _pendingPins.contains(libraryId);
      if (!entry.pinned) {
        await _maybeReclaim(libraryId, entry);
      }
      return const Ok<void, EchoError>(null);
    } catch (e) {
      _pendingPins.remove(libraryId);
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '固定前台学习语库 ${libraryId.value} 失败',
          cause: e,
        ),
      );
    }
  }

  /// Unpins [libraryId]; closes it immediately if no active background leases
  /// remain, otherwise defers close until the final lease exits.
  Future<Result<void, EchoError>> unpinForegroundLibrary(
    StudyLibraryId libraryId,
  ) async {
    _pendingPins.remove(libraryId);
    final entry = _entries[libraryId];
    if (entry == null) return const Ok<void, EchoError>(null);
    entry.pinned = false;
    await _maybeReclaim(libraryId, entry);
    return const Ok<void, EchoError>(null);
  }

  bool isLibraryOpen(StudyLibraryId libraryId) {
    final entry = _entries[libraryId];
    return entry != null && !entry.closing;
  }

  int activeLeaseCount(StudyLibraryId libraryId) =>
      _entries[libraryId]?.activeLeases ?? 0;

  List<StudyLibraryId> openLibraryIds() => _entries.entries
      .where((e) => !e.value.closing)
      .map((e) => e.key)
      .toList(growable: false);

  /// Closes all open connections and awaits any in-flight teardown.
  Future<Result<void, EchoError>> closeAll() async {
    if (_disposed) return const Ok<void, EchoError>(null);
    _disposed = true;
    _pendingPins.clear();
    try {
      final entries = _entries.entries.toList(growable: false);
      _entries.clear();
      for (final pair in entries) {
        pair.value.pinned = false;
        pair.value.closing = true;
        _closingFutures.add(pair.value.db.close());
      }
      final global = _globalDb;
      _globalDb = null;
      if (global != null) {
        _closingFutures.add(global.close());
      }
      await Future.wait(_closingFutures.toList(growable: false));
      _closingFutures.clear();
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '关闭数据库连接池失败',
          cause: e,
        ),
      );
    }
  }

  Future<_LibraryPoolEntry> _acquireEntry(StudyLibraryId libraryId) async {
    if (_disposed) {
      throw StateError('StorageDatabasePool has been closed');
    }

    while (true) {
      final closingForLib = _closingByLibrary[libraryId];
      if (closingForLib != null) {
        await closingForLib;
        continue;
      }

      final existing = _entries[libraryId];
      if (existing != null && !existing.closing) {
        return existing;
      }

      final inflight = _openingLibraries[libraryId];
      if (inflight != null) {
        final opened = await inflight;
        if (!opened.closing && !_disposed) {
          return opened;
        }
        continue;
      }

      final future = _openEntry(libraryId);
      _openingLibraries[libraryId] = future;
      try {
        final opened = await future;
        if (_disposed) {
          await opened.db.close();
          throw StateError(
            'StorageDatabasePool was closed while opening study_${libraryId.value}.sqlite',
          );
        }
        _entries[libraryId] = opened;
        return opened;
      } finally {
        if (identical(_openingLibraries[libraryId], future)) {
          unawaited(_openingLibraries.remove(libraryId));
        }
      }
    }
  }

  Future<_LibraryPoolEntry> _openEntry(StudyLibraryId libraryId) async {
    final db = await _studyDbFactory(libraryId, paths.studyDbFile(libraryId));
    final entry = _LibraryPoolEntry(db)
      ..pinned = _pendingPins.contains(libraryId);
    return entry;
  }

  Future<void> _maybeReclaim(
    StudyLibraryId libraryId,
    _LibraryPoolEntry entry,
  ) async {
    if (_keepEntriesOpen ||
        entry.closing ||
        entry.pinned ||
        entry.activeLeases > 0) {
      return;
    }
    entry.closing = true;
    if (identical(_entries[libraryId], entry)) {
      _entries.remove(libraryId);
    }
    final closeFuture = entry.db.close();
    _closingByLibrary[libraryId] = closeFuture;
    _closingFutures.add(closeFuture);
    try {
      await closeFuture;
    } finally {
      if (identical(_closingByLibrary[libraryId], closeFuture)) {
        unawaited(_closingByLibrary.remove(libraryId));
      }
      _closingFutures.remove(closeFuture);
    }
  }
}
