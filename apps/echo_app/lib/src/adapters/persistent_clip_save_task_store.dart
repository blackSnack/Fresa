import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_player/feature_player.dart';

/// Composition-root [ClipSaveTaskStore] persisting pending/extracted clip save
/// tasks in `global.sqlite` (`app_settings` key [storageKey]) and staging
/// extracted `.m4a` bytes atomically via temp-write + rename inside
/// `<storageRoot>/TempCache/clip_save_staging/` (#131).
final class PersistentClipSaveTaskStore implements ClipSaveTaskStore {
  PersistentClipSaveTaskStore({
    required GlobalStoragePort globalStorage,
    required Directory? storageRoot,
  })  : _globalStorage = globalStorage,
        _stagingDir = Directory(
          '${(storageRoot ?? Directory.systemTemp).path}'
          '${Platform.pathSeparator}TempCache'
          '${Platform.pathSeparator}clip_save_staging',
        );

  static const String storageKey = 'clip_save.pending_tasks.v1';

  final GlobalStoragePort _globalStorage;
  final Directory _stagingDir;
  Future<void> _writeTail = Future<void>.value();

  Future<T> _serialize<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _writeTail = _writeTail.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  static String _sanitizeTaskId(String raw) {
    final clean = raw.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return clean.isEmpty ? 'task' : clean;
  }

  Future<Result<List<PersistedClipSaveTask>, EchoError>> _readAllLocked() async {
    final rawRes = await _globalStorage.getSetting(storageKey);
    if (rawRes.isErr) {
      return Err<List<PersistedClipSaveTask>, EchoError>(rawRes.errorOrNull!);
    }
    final raw = rawRes.valueOrNull;
    if (raw == null || raw.trim().isEmpty) {
      return const Ok<List<PersistedClipSaveTask>, EchoError>(
        <PersistedClipSaveTask>[],
      );
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const Ok<List<PersistedClipSaveTask>, EchoError>(
          <PersistedClipSaveTask>[],
        );
      }
      final tasks = <PersistedClipSaveTask>[];
      for (final item in decoded) {
        if (item is Map) {
          final parsed = PersistedClipSaveTask.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (parsed != null) tasks.add(parsed);
        }
      }
      return Ok<List<PersistedClipSaveTask>, EchoError>(tasks);
    } catch (e) {
      return Err<List<PersistedClipSaveTask>, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取待恢复切片任务失败',
          cause: e,
        ),
      );
    }
  }

  Future<Result<void, EchoError>> _writeAllLocked(
    List<PersistedClipSaveTask> tasks,
  ) {
    if (tasks.isEmpty) {
      return _globalStorage.deleteSetting(storageKey);
    }
    final encoded = jsonEncode(
      tasks.map((t) => t.toJson()).toList(growable: false),
    );
    return _globalStorage.setSetting(storageKey, encoded);
  }

  @override
  Future<Result<List<PersistedClipSaveTask>, EchoError>> loadAll() =>
      _serialize(_readAllLocked);

  @override
  Future<Result<void, EchoError>> upsert(PersistedClipSaveTask task) =>
      _serialize(() async {
        final existingRes = await _readAllLocked();
        if (existingRes.isErr) {
          return Err<void, EchoError>(existingRes.errorOrNull!);
        }
        final list = List<PersistedClipSaveTask>.from(
          existingRes.valueOrNull ?? const <PersistedClipSaveTask>[],
        );
        final idx = list.indexWhere((t) => t.taskId == task.taskId);
        if (idx >= 0) {
          list[idx] = task;
        } else {
          list.add(task);
        }
        return _writeAllLocked(list);
      });

  @override
  Future<Result<void, EchoError>> remove(String taskId) => _serialize(() async {
        final existingRes = await _readAllLocked();
        if (existingRes.isErr) {
          return Err<void, EchoError>(existingRes.errorOrNull!);
        }
        final list = List<PersistedClipSaveTask>.from(
          existingRes.valueOrNull ?? const <PersistedClipSaveTask>[],
        )..removeWhere((t) => t.taskId == taskId);
        return _writeAllLocked(list);
      });

  @override
  Future<Result<String, EchoError>> stageExtractedAudio(
    String taskId,
    Uint8List m4aBytes,
  ) async {
    try {
      if (!await _stagingDir.exists()) {
        await _stagingDir.create(recursive: true);
      }
      final fileName = '${_sanitizeTaskId(taskId)}.m4a';
      final finalFile =
          File('${_stagingDir.path}${Platform.pathSeparator}$fileName');
      final tmpFile = File('${finalFile.path}.tmp');
      await tmpFile.writeAsBytes(m4aBytes, flush: true);
      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await tmpFile.rename(finalFile.path);
      return Ok<String, EchoError>(finalFile.path);
    } catch (e) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '暂存已提取的切片音频失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<Uint8List?, EchoError>> readStagedAudio(
    String stagedRef,
  ) async {
    try {
      final file = File(stagedRef);
      if (!await file.exists()) {
        return const Ok<Uint8List?, EchoError>(null);
      }
      final bytes = await file.readAsBytes();
      return Ok<Uint8List?, EchoError>(bytes.isEmpty ? null : bytes);
    } catch (e) {
      return Err<Uint8List?, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取暂存切片音频失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<void> deleteStagedAudio(String stagedRef) async {
    try {
      final file = File(stagedRef);
      if (await file.exists()) {
        await file.delete();
      }
      final tmp = File('$stagedRef.tmp');
      if (await tmp.exists()) {
        await tmp.delete();
      }
    } catch (_) {
      // Best-effort staging cleanup; orphan sweep handles leftovers.
    }
  }
}
