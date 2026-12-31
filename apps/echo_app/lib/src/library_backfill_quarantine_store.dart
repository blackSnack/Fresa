import 'dart:convert';
import 'dart:io';

import 'package:feature_library/feature_library.dart';

/// File-backed [LibraryBackfillQuarantineStore] persisting in-flight and
/// quarantined backfill keys as JSON under the app storage root so a hard crash
/// or Jetsam kill mid-probe cannot trap startup in an endless loop (#334).
///
/// Corrupt or unreadable state files degrade safely to empty sets so startup
/// recovery never crashes itself.
final class FileLibraryBackfillQuarantineStore
    implements LibraryBackfillQuarantineStore {
  FileLibraryBackfillQuarantineStore({
    required Directory storageRoot,
    String fileName = 'backfill_quarantine.json',
  }) : _file = File('${storageRoot.path}${Platform.pathSeparator}$fileName');

  final File _file;
  bool _loaded = false;
  final Map<String, Set<String>> _inFlight = <String, Set<String>>{};
  final Map<String, Set<String>> _quarantined = <String, Set<String>>{};

  void _ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    try {
      if (!_file.existsSync()) return;
      final raw = _file.readAsStringSync();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      _loadSection(decoded['inFlight'], _inFlight);
      _loadSection(decoded['quarantined'], _quarantined);
    } catch (_) {
      _inFlight.clear();
      _quarantined.clear();
    }
  }

  static void _loadSection(
    Object? rawSection,
    Map<String, Set<String>> target,
  ) {
    if (rawSection is! Map<String, dynamic>) return;
    for (final entry in rawSection.entries) {
      final value = entry.value;
      if (value is List<dynamic>) {
        final keys = value.whereType<String>().where((s) => s.isNotEmpty).toSet();
        if (keys.isNotEmpty) {
          target[entry.key] = keys;
        }
      }
    }
  }

  Future<void> _persist() async {
    try {
      final parent = _file.parent;
      if (!parent.existsSync()) {
        await parent.create(recursive: true);
      }
      final payload = jsonEncode(<String, Object>{
        'inFlight': _serializeSection(_inFlight),
        'quarantined': _serializeSection(_quarantined),
      });
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(payload, flush: true);
      if (_file.existsSync()) {
        try {
          await _file.delete();
        } catch (_) {}
      }
      await tmp.rename(_file.path);
    } catch (_) {
      // Best-effort persistence must never throw into startup/backfill flows.
    }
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
  Future<void> markInFlight(String libraryCode, String key) async {
    _ensureLoaded();
    final set = _inFlight.putIfAbsent(libraryCode, () => <String>{});
    if (set.add(key)) {
      await _persist();
    }
  }

  @override
  Future<void> clearInFlight(String libraryCode, String key) async {
    _ensureLoaded();
    final set = _inFlight[libraryCode];
    if (set == null || !set.remove(key)) return;
    if (set.isEmpty) _inFlight.remove(libraryCode);
    await _persist();
  }

  @override
  Future<void> quarantine(String libraryCode, String key) async {
    _ensureLoaded();
    final set = _quarantined.putIfAbsent(libraryCode, () => <String>{});
    if (set.add(key)) {
      await _persist();
    }
  }

  @override
  Future<void> remove(String libraryCode, String key) async {
    _ensureLoaded();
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
    if (changed) {
      await _persist();
    }
  }
}
