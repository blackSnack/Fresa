import 'dart:async';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

/// Abstraction over a `media_kit.Player` instance for temp-file CAS playback.
abstract interface class CasAudioPlaybackBackend {
  Stream<bool> get completedStream;
  Future<void> setPitch(double pitch);
  Future<void> setRate(double rate);
  Future<void> setVolume(double volume);
  Future<Result<void, EchoError>> setPreferredOutputDevice(
    String? deviceId, {
    String? deviceName,
  });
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
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<Result<void, EchoError>> setPreferredOutputDevice(
    String? deviceId, {
    String? deviceName,
  }) async {
    try {
      if ((deviceId == null || deviceId.isEmpty) &&
          (deviceName == null || deviceName.isEmpty)) {
        await _player.setAudioDevice(AudioDevice.auto());
        return const Ok<void, EchoError>(null);
      }
      final devices = _player.state.audioDevices;
      AudioDevice? match;
      if (deviceId != null && deviceId.isNotEmpty) {
        for (final d in devices) {
          if (d.name == deviceId || d.name.contains(deviceId)) {
            match = d;
            break;
          }
        }
      }
      if (match == null && deviceName != null && deviceName.isNotEmpty) {
        final lowerTarget = deviceName.toLowerCase();
        for (final d in devices) {
          final lowerDesc = d.description.toLowerCase();
          if (lowerDesc == lowerTarget ||
              lowerDesc.contains(lowerTarget) ||
              lowerTarget.contains(lowerDesc)) {
            match = d;
            break;
          }
        }
      }
      if (match == null) {
        return Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.notFound,
            message: 'CAS 回放输出设备不可用：${deviceName ?? deviceId}',
          ),
        );
      }
      await _player.setAudioDevice(match);
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: '切换 CAS 回放输出设备失败：$e',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<void> openAndPlay(String filePath) =>
      _player.open(Media(filePath), play: true);

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> dispose() => _player.dispose();
}

/// Dedicated `media_kit`-backed audio player for offline SHA-256 CAS M4A/WAV
/// byte buffers (used by Player shadowing self-playback, Tab 2 Dictation, and
/// Tab 3 Flashcards) with generation-safe temp-file cleanup so stale
/// `completed` events from a prior `stop()` can never delete an active file.
final class CasAudioBytesPlayer {
  CasAudioBytesPlayer({
    Directory? storageRoot,
    CasAudioPlaybackBackend Function()? backendFactory,
    this.onError,
  })  : _storageRoot = storageRoot,
        _backendFactory = backendFactory ?? _defaultBackendFactory;

  final Directory? _storageRoot;
  final CasAudioPlaybackBackend Function() _backendFactory;
  final void Function(EchoError error)? onError;

  CasAudioPlaybackBackend? _backend;
  StreamSubscription<bool>? _completedSub;
  File? _activeTempFile;
  Timer? _safetyCleanupTimer;
  final ValueNotifier<bool> _playingNotifier = ValueNotifier<bool>(false);
  bool _disposed = false;
  bool _acceptingCompletion = false;
  int _playGeneration = 0;
  int _counter = 0;
  String? _preferredOutputDeviceId;
  String? _preferredOutputDeviceName;
  bool _deviceApplyPending = false;

  ValueListenable<bool> get playingListenable => _playingNotifier;

  static CasAudioPlaybackBackend _defaultBackendFactory() =>
      _MediaKitCasPlaybackBackend(Player());

  /// Detects whether [bytes] carry a RIFF/WAVE header so temporary playback
  /// files use `.wav` instead of mislabeling uncompressed PCM as `.m4a`.
  @visibleForTesting
  static String detectTempExtension(Uint8List bytes) {
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 && // R
        bytes[1] == 0x49 && // I
        bytes[2] == 0x46 && // F
        bytes[3] == 0x46 && // F
        bytes[8] == 0x57 && // W
        bytes[9] == 0x41 && // A
        bytes[10] == 0x56 && // V
        bytes[11] == 0x45) {
      return 'wav';
    }
    return 'm4a';
  }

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
        if (!completed || !_acceptingCompletion || _disposed) return;
        _acceptingCompletion = false;
        _playingNotifier.value = false;
        _deleteActiveTempFile();
      });
      return created;
    } catch (_) {
      // Safe no-op in headless widget test environments where
      // MediaKit.ensureInitialized() has not been called.
      return null;
    }
  }

  void _safeDeleteFile(File? file) {
    if (file == null) return;
    try {
      if (file.existsSync()) {
        file.deleteSync();
      }
    } catch (_) {
      // Ignore transient Windows file lock during player close; cleared on next
      // play/stop/dispose.
    }
  }

  void _deleteActiveTempFile() {
    _safetyCleanupTimer?.cancel();
    _safetyCleanupTimer = null;
    final file = _activeTempFile;
    _activeTempFile = null;
    _safeDeleteFile(file);
  }

  /// Updates the preferred output device for subsequent WAV/M4A playback.
  ///
  /// Returns explicit [Err] when the backend is unavailable, throws, or cannot
  /// match the requested device ID/name (never silently no-ops).
  Future<Result<void, EchoError>> setPreferredOutputDevice(
    String? deviceId, {
    String? deviceName,
  }) async {
    _preferredOutputDeviceId =
        (deviceId != null && deviceId.isNotEmpty) ? deviceId : null;
    _preferredOutputDeviceName =
        (deviceName != null && deviceName.isNotEmpty) ? deviceName : null;
    final hasExplicitDevice =
        _preferredOutputDeviceId != null || _preferredOutputDeviceName != null;
    if (!hasExplicitDevice && _backend == null) {
      _deviceApplyPending = false;
      return const Ok<void, EchoError>(null);
    }
    final backend = _ensureBackend();
    if (backend == null) {
      _deviceApplyPending = hasExplicitDevice;
      if (!hasExplicitDevice) {
        return const Ok<void, EchoError>(null);
      }
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: 'CAS 回放引擎尚未就绪，无法切换输出设备',
        ),
      );
    }
    try {
      final res = await backend.setPreferredOutputDevice(
        _preferredOutputDeviceId,
        deviceName: _preferredOutputDeviceName,
      );
      _deviceApplyPending = res.isErr && hasExplicitDevice;
      return res;
    } catch (e) {
      _deviceApplyPending = hasExplicitDevice;
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: '切换 CAS 回放输出设备失败：$e',
          cause: e,
        ),
      );
    }
  }

  /// Writes [audioBytes] into a temporary cache file (`.wav` for RIFF/WAVE or
  /// `.m4a` otherwise), plays at [speed] with [volume] (`0..100`), and cleans
  /// up the previous temp file safely without racing stale `completed` events.
  Future<void> playBytes(
    Uint8List audioBytes,
    double speed, {
    double volume = 100.0,
  }) async {
    if (_disposed || audioBytes.isEmpty) return;

    final gen = ++_playGeneration;
    _acceptingCompletion = false;
    _safetyCleanupTimer?.cancel();
    _safetyCleanupTimer = null;

    final prevFile = _activeTempFile;
    _activeTempFile = null;

    final backend = _ensureBackend();
    if (backend == null) {
      _safeDeleteFile(prevFile);
      return;
    }

    try {
      await backend.stop();
    } catch (_) {}

    if (_disposed || gen != _playGeneration) {
      _safeDeleteFile(prevFile);
      return;
    }

    _safeDeleteFile(prevFile);

    final cacheDir = _resolveCacheDir();
    final ext = detectTempExtension(audioBytes);
    final tempFile = File(
      '${cacheDir.path}${Platform.pathSeparator}'
      'cas_play_${DateTime.now().microsecondsSinceEpoch}_${_counter++}.$ext',
    );
    await tempFile.writeAsBytes(audioBytes, flush: true);
    if (_disposed || gen != _playGeneration) {
      _safeDeleteFile(tempFile);
      return;
    }
    _activeTempFile = tempFile;

    final clampedSpeed = speed.clamp(0.5, 2.0).toDouble();
    final clampedVolume = volume.clamp(0.0, 100.0).toDouble();
    try {
      if (_deviceApplyPending &&
          (_preferredOutputDeviceId != null ||
              _preferredOutputDeviceName != null)) {
        final devRes = await backend.setPreferredOutputDevice(
          _preferredOutputDeviceId,
          deviceName: _preferredOutputDeviceName,
        );
        if (devRes.isErr) {
          onError?.call(devRes.errorOrNull!);
          if (gen == _playGeneration) {
            _playingNotifier.value = false;
            _deleteActiveTempFile();
          }
          return;
        }
        _deviceApplyPending = false;
      }
      await backend.setVolume(clampedVolume);
      await backend.setRate(clampedSpeed);
      if (_disposed || gen != _playGeneration) {
        if (identical(_activeTempFile, tempFile)) _deleteActiveTempFile();
        return;
      }
      await backend.openAndPlay(tempFile.path);
      if (_disposed || gen != _playGeneration) {
        if (identical(_activeTempFile, tempFile)) _deleteActiveTempFile();
        return;
      }
      _playingNotifier.value = true;
      _acceptingCompletion = true;
      _safetyCleanupTimer = Timer(const Duration(minutes: 5), () {
        if (identical(_activeTempFile, tempFile)) {
          _deleteActiveTempFile();
        }
      });
    } catch (_) {
      if (gen == _playGeneration) {
        _playingNotifier.value = false;
        _deleteActiveTempFile();
      }
    }
  }

  Future<void> stop() async {
    ++_playGeneration;
    _acceptingCompletion = false;
    _playingNotifier.value = false;
    try {
      await _backend?.stop();
    } catch (_) {}
    _deleteActiveTempFile();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    ++_playGeneration;
    _acceptingCompletion = false;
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
