import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:feature_library/feature_library.dart';
import 'package:flutter/foundation.dart';

/// Test seam for simulating atomic file replacement failures deterministically.
typedef QuarantineFileWriter = Future<void> Function(
  File target,
  String payload,
);

/// Serialized, atomic, fail-closed file-backed [LibraryBackfillQuarantineStore]
/// persisting in-flight and quarantined backfill keys under the app storage root
/// so a hard crash, Jetsam kill, or I/O error cannot trap startup in an endless
/// loop (#334).
///
/// Guarantees:
/// - All mutations serialize on a single queue so concurrent writes never race.
/// - Atomic write-to-unique-temp + rename preserves the previous file until
///   replacement succeeds (with `.bak` rollback fallback on platforms where
///   `rename` cannot overwrite an existing file).
/// - Corrupt or unreadable state marks [isHealthy] `false` without overwriting
///   the file, causing the controller to fail closed (skip auto-probes) while
///   still allowing the user to open the Library and delete bad entries.
final class FileLibraryBackfillQuarantineStore
    implements LibraryBackfillQuarantineStore {
  FileLibraryBackfillQuarantineStore({
    required Directory storageRoot,
    String fileName = 'backfill_quarantine.json',
    @visibleForTesting QuarantineFileWriter? fileWriterOverride,
  })  : _file = File('${storageRoot.path}${Platform.pathSeparator}$fileName'),
        _fileWriterOverride = fileWriterOverride;

  final File _file;
  final QuarantineFileWriter? _fileWriterOverride;

  bool _loaded = false;
  bool _isHealthy = true;
  int _writeSeq = 0;
  Future<void> _writeQueue = Future<void>.value();

  final Map<String, Set<String>> _inFlight = <String, Set<String>>{};
  final Map<String, Set<String>> _quarantined = <String, Set<String>>{};

  File get _backupFile => File('${_file.path}.bak');

  @override
  bool get isHealthy {
    _ensureLoaded();
    return _isHealthy;
  }

  void _ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    try {
      final source = _file.existsSync()
          ? _file
          : (_backupFile.existsSync() ? _backupFile : null);
      if (source == null) return;
      final raw = source.readAsStringSync();
      if (raw.trim().isEmpty) {
        _isHealthy = false;
        return;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic> ||
          !decoded.containsKey('inFlight') ||
          !decoded.containsKey('quarantined')) {
        _isHealthy = false;
        return;
      }
      final loadedInFlight = _parseSection(decoded['inFlight']);
      final loadedQuarantined = _parseSection(decoded['quarantined']);
      if (loadedInFlight == null || loadedQuarantined == null) {
        _isHealthy = false;
        return;
      }
      _inFlight.addAll(loadedInFlight);
      _quarantined.addAll(loadedQuarantined);
    } catch (_) {
      _inFlight.clear();
      _quarantined.clear();
      _isHealthy = false;
    }
  }

  /// Strictly validates a persisted section map: every library key must be
  /// non-empty, its value must be a List, and every element must be a non-empty
  /// String. Returns `null` on any schema violation (fail-closed).
  static Map<String, Set<String>>? _parseSection(Object? rawSection) {
    if (rawSection is! Map<String, dynamic>) return null;
    final parsed = <String, Set<String>>{};
    for (final entry in rawSection.entries) {
      if (entry.key.trim().isEmpty) return null;
      final value = entry.value;
      if (value is! List<dynamic>) return null;
      final keys = <String>{};
      for (final item in value) {
        if (item is! String || item.isEmpty) return null;
        keys.add(item);
      }
      if (keys.isNotEmpty) {
        parsed[entry.key] = keys;
      }
    }
    return parsed;
  }

  static Map<String, List<String>> _serializeSection(
    Map<String, Set<String>> source,
  ) {
    final out = <String, List<String>>{};
    for (final entry in source.entries) {
      if (entry.value.isNotEmpty) {
        out[entry.key] = entry.value.toList(growable: false)..sort();
      }
    }
    return out;
  }

  String _encodeState() => jsonEncode(<String, Object>{
        'inFlight': _serializeSection(_inFlight),
        'quarantined': _serializeSection(_quarantined),
      });

  Future<void> _atomicWriteDefault(File target, String payload) async {
    final parent = target.parent;
    if (!parent.existsSync()) {
      await parent.create(recursive: true);
    }
    final seq = ++_writeSeq;
    final tmp = File(
      '${target.path}.$seq.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    await tmp.writeAsString(payload, flush: true);
    try {
      // POSIX rename atomically replaces target while keeping the old file
      // intact until the exact swap point.
      await tmp.rename(target.path);
    } on FileSystemException {
      // Windows fallback: move old target to .bak (never delete before swap),
      // rename tmp into place, and restore .bak if the swap fails.
      final bak = _backupFile;
      var movedOldToBak = false;
      try {
        if (target.existsSync()) {
          if (bak.existsSync()) {
            await bak.delete();
          }
          await target.rename(bak.path);
          movedOldToBak = true;
        }
        await tmp.rename(target.path);
        if (movedOldToBak && bak.existsSync()) {
          try {
            await bak.delete();
          } catch (_) {}
        }
      } catch (_) {
        if (movedOldToBak && !target.existsSync() && bak.existsSync()) {
          try {
            await bak.rename(target.path);
          } catch (_) {}
        }
        if (tmp.existsSync()) {
          try {
            await tmp.delete();
          } catch (_) {}
        }
        rethrow;
      }
    }
  }

  Future<T> _runSerialized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _writeQueue = _writeQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<bool> _persistLocked() async {
    final payload = _encodeState();
    try {
      final writer = _fileWriterOverride ?? _atomicWriteDefault;
      await writer(_file, payload);
      return true;
    } catch (_) {
      return false;
    }
  }

  static void _rollbackMap(
    Map<String, Set<String>> target,
    Map<String, Set<String>> snapshot,
  ) {
    target
      ..clear()
      ..addAll(snapshot);
  }

  static Map<String, Set<String>> _cloneMap(Map<String, Set<String>> source) =>
      <String, Set<String>>{
        for (final e in source.entries) e.key: Set<String>.from(e.value),
      };

  @override
  Set<String> readInFlightKeys(String libraryCode) {
    _ensureLoaded();
    return Set<String>.unmodifiable(_inFlight[libraryCode] ?? const <String>{});
  }

  @override
  Set<String> readQuarantinedKeys(String libraryCode) {
    _ensureLoaded();
    return Set<String>.unmodifiable(
      _quarantined[libraryCode] ?? const <String>{},
    );
  }

  @override
  Future<Set<String>?> promoteInFlightToQuarantine(String libraryCode) {
    return _runSerialized<Set<String>?>(() async {
      _ensureLoaded();
      if (!_isHealthy) return null;
      final stale = _inFlight[libraryCode];
      if (stale == null || stale.isEmpty) return const <String>{};
      final promoted = Set<String>.unmodifiable(stale);
      final prevInFlight = _cloneMap(_inFlight);
      final prevQuarantined = _cloneMap(_quarantined);
      _quarantined.putIfAbsent(libraryCode, () => <String>{}).addAll(promoted);
      _inFlight.remove(libraryCode);
      if (await _persistLocked()) {
        return promoted;
      }
      _rollbackMap(_inFlight, prevInFlight);
      _rollbackMap(_quarantined, prevQuarantined);
      return null;
    });
  }

  @override
  Future<bool> markInFlight(String libraryCode, String key) {
    return _runSerialized<bool>(() async {
      _ensureLoaded();
      if (!_isHealthy) return false;
      final prevInFlight = _cloneMap(_inFlight);
      final set = _inFlight.putIfAbsent(libraryCode, () => <String>{});
      if (!set.add(key)) return true;
      if (await _persistLocked()) return true;
      _rollbackMap(_inFlight, prevInFlight);
      return false;
    });
  }

  @override
  Future<void> clearInFlight(String libraryCode, String key) {
    return _runSerialized<void>(() async {
      _ensureLoaded();
      if (!_isHealthy) return;
      final prevInFlight = _cloneMap(_inFlight);
      final set = _inFlight[libraryCode];
      if (set == null || !set.remove(key)) return;
      if (set.isEmpty) _inFlight.remove(libraryCode);
      if (!await _persistLocked()) {
        _rollbackMap(_inFlight, prevInFlight);
      }
    });
  }

  @override
  Future<void> quarantine(String libraryCode, String key) {
    return _runSerialized<void>(() async {
      _ensureLoaded();
      if (!_isHealthy) return;
      final prevQuarantined = _cloneMap(_quarantined);
      final set = _quarantined.putIfAbsent(libraryCode, () => <String>{});
      if (!set.add(key)) return;
      if (!await _persistLocked()) {
        _rollbackMap(_quarantined, prevQuarantined);
      }
    });
  }

  @override
  Future<void> remove(String libraryCode, String key) {
    return _runSerialized<void>(() async {
      _ensureLoaded();
      if (!_isHealthy) return;
      final prevInFlight = _cloneMap(_inFlight);
      final prevQuarantined = _cloneMap(_quarantined);
      var changed = false;
      final inFlightSet = _inFlight[libraryCode];
      if (inFlightSet != null && inFlightSet.remove(key)) {
        if (inFlightSet.isEmpty) _inFlight.remove(libraryCode);
        changed = true;
      }
      final qSet = _quarantined[libraryCode];
      if (qSet != null && qSet.remove(key)) {
        if (qSet.isEmpty) _quarantined.remove(libraryCode);
        changed = true;
      }
      if (changed && !await _persistLocked()) {
        _rollbackMap(_inFlight, prevInFlight);
        _rollbackMap(_quarantined, prevQuarantined);
      }
    });
  }
}
