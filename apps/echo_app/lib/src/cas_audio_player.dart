import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

/// Abstraction over a `media_kit.Player` instance for temp-file CAS playback.
abstract interface class CasAudioPlaybackBackend {
  Stream<bool> get completedStream;
  Future<void> setPitch(double pitch);
  Future<void> setRate(double rate);
  Future<void> openAndPlay(String filePath);
  Future<void> stop();
  Future<void> dispose();
}

final class _MediaKitCasPlaybackBackend implements CasAudioPlaybackBackend {
  _MediaKitCasPlaybackBackend(this._player);

  final Player _player;

  @override
  Stream<bool> get completedStream => _player.stream.completed;

  @override
  Future<void> setPitch(double pitch) => _player.setPitch(pitch);

  @override
  Future<void> setRate(double rate) => _player.setRate(rate);

  @override
  Future<void> openAndPlay(String filePath) =>
      _player.open(Media(filePath), play: true);

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> dispose() => _player.dispose();
}

/// Dedicated `media_kit`-backed audio player for offline SHA-256 CAS M4A byte
/// buffers (used by Tab 2 Dictation and Tab 3 Flashcards) with speed support
/// and deterministic temporary cache file cleanup.
final class CasAudioBytesPlayer {
  CasAudioBytesPlayer({
    Directory? storageRoot,
    CasAudioPlaybackBackend Function()? backendFactory,
  })  : _storageRoot = storageRoot,
        _backendFactory = backendFactory ?? _defaultBackendFactory;

  final Directory? _storageRoot;
  final CasAudioPlaybackBackend Function() _backendFactory;

  CasAudioPlaybackBackend? _backend;
  StreamSubscription<bool>? _completedSub;
  File? _activeTempFile;
  Timer? _safetyCleanupTimer;
  final ValueNotifier<bool> _playingNotifier = ValueNotifier<bool>(false);
  bool _disposed = false;
  int _counter = 0;

  ValueListenable<bool> get playingListenable => _playingNotifier;

  static CasAudioPlaybackBackend _defaultBackendFactory() =>
      _MediaKitCasPlaybackBackend(Player());

  Directory _resolveCacheDir() {
    final base = _storageRoot != null
        ? Directory('${_storageRoot.path}${Platform.pathSeparator}TempCache')
        : Directory(
            '${Directory.systemTemp.path}${Platform.pathSeparator}echo_cas_cache',
          );
    if (!base.existsSync()) {
      base.createSync(recursive: true);
    }
    return base;
  }

  CasAudioPlaybackBackend? _ensureBackend() {
    if (_backend != null) return _backend;
    try {
      final created = _backendFactory();
      _backend = created;
      _completedSub = created.completedStream.listen((completed) {
        if (completed) {
          _playingNotifier.value = false;
          _deleteActiveTempFile();
        }
      });
      return created;
    } catch (_) {
      // Safe no-op in headless widget test environments where MediaKit.ensureInitialized()
      // has not been called.
      return null;
    }
  }

  void _deleteActiveTempFile() {
    _safetyCleanupTimer?.cancel();
    _safetyCleanupTimer = null;
    final file = _activeTempFile;
    _activeTempFile = null;
    if (file != null) {
      try {
        if (file.existsSync()) {
          file.deleteSync();
        }
      } catch (_) {
        // Ignore transient Windows file lock during player close; cleared on next play/dispose.
      }
    }
  }

  /// Writes [audioBytes] into a temporary M4A cache file, plays at [speed], and
  /// cleans up the temporary file once playback completes or is replaced.
  Future<void> playBytes(Uint8List audioBytes, double speed) async {
    if (_disposed || audioBytes.isEmpty) return;

    final prevFile = _activeTempFile;
    _activeTempFile = null;
    _safetyCleanupTimer?.cancel();
    _safetyCleanupTimer = null;

    final backend = _ensureBackend();
    if (backend == null) {
      if (prevFile != null) {
        try {
          if (prevFile.existsSync()) prevFile.deleteSync();
        } catch (_) {}
      }
      return;
    }

    try {
      await backend.stop();
    } catch (_) {}

    if (prevFile != null) {
      try {
        if (prevFile.existsSync()) prevFile.deleteSync();
      } catch (_) {}
    }

    final cacheDir = _resolveCacheDir();
    final tempFile = File(
      '${cacheDir.path}${Platform.pathSeparator}'
      'cas_play_${DateTime.now().microsecondsSinceEpoch}_${_counter++}.m4a',
    );
    await tempFile.writeAsBytes(audioBytes, flush: true);
    if (_disposed) {
      try {
        if (tempFile.existsSync()) tempFile.deleteSync();
      } catch (_) {}
      return;
    }
    _activeTempFile = tempFile;

    final clampedSpeed = speed.clamp(0.5, 2.0).toDouble();
    try {
      await backend.setRate(clampedSpeed);
      await backend.openAndPlay(tempFile.path);
      _playingNotifier.value = true;
      _safetyCleanupTimer = Timer(const Duration(minutes: 5), () {
        if (identical(_activeTempFile, tempFile)) {
          _deleteActiveTempFile();
        }
      });
    } catch (_) {
      _playingNotifier.value = false;
      _deleteActiveTempFile();
    }
  }

  Future<void> stop() async {
    _playingNotifier.value = false;
    try {
      await _backend?.stop();
    } catch (_) {}
    _deleteActiveTempFile();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _playingNotifier.value = false;
    await _completedSub?.cancel();
    _completedSub = null;
    try {
      await _backend?.stop();
      await _backend?.dispose();
    } catch (_) {}
    _backend = null;
    _deleteActiveTempFile();
    _playingNotifier.dispose();
  }
}
