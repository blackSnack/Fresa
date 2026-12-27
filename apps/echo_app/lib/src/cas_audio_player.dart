import 'dart:async';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:flutter/foundation.dart';

/// Abstraction over a concrete audio player backend for temp-file CAS playback.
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
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
  Future<void> dispose();
}

/// Dedicated audio player for offline SHA-256 CAS M4A/WAV
/// byte buffers (used by Player shadowing self-playback, Tab 2 Dictation, and
/// Tab 3 Flashcards) with generation-safe temp-file cleanup so stale
/// `completed` events from a prior `stop()` can never delete an active file.
final class CasAudioBytesPlayer {
  CasAudioBytesPlayer({
    Directory? storageRoot,
    required CasAudioPlaybackBackend Function() backendFactory,
    this.onError,
  })  : _storageRoot = storageRoot,
        _backendFactory = backendFactory;

  final Directory? _storageRoot;
  final CasAudioPlaybackBackend Function() _backendFactory;
  final void Function(EchoError error)? onError;

  CasAudioPlaybackBackend? _backend;
  StreamSubscription<bool>? _completedSub;
  File? _activeTempFile;
  Uint8List? _activeBytes;
  double? _lastAppliedVolume;
  double? _lastAppliedRate;
  Timer? _safetyCleanupTimer;
  final ValueNotifier<bool> _playingNotifier = ValueNotifier<bool>(false);
  final StreamController<bool> _completedController =
      StreamController<bool>.broadcast();
  bool _disposed = false;
  bool _acceptingCompletion = false;
  bool _isBackendActive = false;
  bool _isPaused = false;
  int _playGeneration = 0;
  int _counter = 0;
  String? _preferredOutputDeviceId;
  String? _preferredOutputDeviceName;
  bool _deviceApplyPending = false;

  ValueListenable<bool> get playingListenable => _playingNotifier;

  /// Emits `true` strictly when the active isolated audio track reaches its
  /// real end (stale `completed` events emitted after `stop()` are ignored).
  Stream<bool> get completedStream => _completedController.stream;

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
        _isBackendActive = false;
        _isPaused = false;
        _playingNotifier.value = false;
        _deleteActiveTempFile();
        if (!_completedController.isClosed) {
          _completedController.add(true);
        }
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
    _activeBytes = null;
    _lastAppliedVolume = null;
    _lastAppliedRate = null;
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
  ///
  /// Preserves non-throwing `Future<void>` compatibility for existing CAS
  /// consumers (dictation, flashcards, settings self-test). Callers that need
  /// explicit start failure reporting should use [playBytesWithResult].
  Future<void> playBytes(
    Uint8List audioBytes,
    double speed, {
    double volume = 100.0,
  }) async {
    await playBytesWithResult(audioBytes, speed, volume: volume);
  }

  /// Same as [playBytes], returning an explicit [Result] instead of suppressing
  /// missing-backend, unavailable-device, or open/playback errors.
  Future<Result<void, EchoError>> playBytesWithResult(
    Uint8List audioBytes,
    double speed, {
    double volume = 100.0,
  }) async {
    if (_disposed) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '独立音频播放器已释放'),
      );
    }
    if (audioBytes.isEmpty) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '音频数据为空，无法播放'),
      );
    }

    final gen = ++_playGeneration;
    _acceptingCompletion = false;
    _safetyCleanupTimer?.cancel();
    _safetyCleanupTimer = null;

    final existingFile = _activeTempFile;
    final existingBytes = _activeBytes;
    final canReuse = existingFile != null &&
        existingBytes != null &&
        existingFile.existsSync() &&
        listEquals(existingBytes, audioBytes);
    final wasBackendActive = _isBackendActive;

    final backend = _ensureBackend();
    if (backend == null) {
      if (!canReuse) {
        _deleteActiveTempFile();
      }
      const err = EchoError(
        code: EchoErrorCode.resourceUnavailable,
        message: '独立音频引擎尚未就绪',
      );
      onError?.call(err);
      return const Err<void, EchoError>(err);
    }

    // Skip backend.stop() when already idle/completed or when replaying the
    // exact same cached temp file via openAndPlay().
    if (wasBackendActive && !canReuse) {
      try {
        await backend.stop();
      } catch (_) {}
      if (_disposed || gen != _playGeneration) {
        return const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '播放请求已取消'),
        );
      }
      _isBackendActive = false;
    }

    if (_disposed || gen != _playGeneration) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '播放请求已取消'),
      );
    }

    final File tempFile;
    if (canReuse) {
      tempFile = existingFile;
    } else {
      final prevFile = _activeTempFile;
      _activeTempFile = null;
      _activeBytes = null;
      _safeDeleteFile(prevFile);

      final cacheDir = _resolveCacheDir();
      final ext = detectTempExtension(audioBytes);
      final newFile = File(
        '${cacheDir.path}${Platform.pathSeparator}'
        'cas_play_${DateTime.now().microsecondsSinceEpoch}_${_counter++}.$ext',
      );
      try {
        await newFile.writeAsBytes(audioBytes, flush: true);
      } catch (e) {
        _safeDeleteFile(newFile);
        final err = EchoError(
          code: EchoErrorCode.storageError,
          message: '写入临时音频文件失败：$e',
          cause: e,
        );
        onError?.call(err);
        return Err<void, EchoError>(err);
      }
      if (_disposed || gen != _playGeneration) {
        _safeDeleteFile(newFile);
        return const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '播放请求已取消'),
        );
      }
      _activeTempFile = newFile;
      _activeBytes = Uint8List.fromList(audioBytes);
      tempFile = newFile;
    }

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
          final err = devRes.errorOrNull!;
          onError?.call(err);
          if (gen == _playGeneration) {
            _isBackendActive = false;
            _isPaused = false;
            _playingNotifier.value = false;
            _deleteActiveTempFile();
          }
          return Err<void, EchoError>(err);
        }
        _deviceApplyPending = false;
      }
      if (_lastAppliedVolume != clampedVolume) {
        await backend.setVolume(clampedVolume);
        if (_disposed || gen != _playGeneration) {
          if (!canReuse && identical(_activeTempFile, tempFile)) {
            _deleteActiveTempFile();
          }
          return const Err<void, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '播放请求已取消'),
          );
        }
        _lastAppliedVolume = clampedVolume;
      }
      if (_lastAppliedRate != clampedSpeed) {
        await backend.setRate(clampedSpeed);
        if (_disposed || gen != _playGeneration) {
          if (!canReuse && identical(_activeTempFile, tempFile)) {
            _deleteActiveTempFile();
          }
          return const Err<void, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '播放请求已取消'),
          );
        }
        _lastAppliedRate = clampedSpeed;
      }
      // Accept completion events BEFORE awaiting openAndPlay so very short
      // clips or synchronous backends cannot drop early completion events.
      _acceptingCompletion = true;
      await backend.openAndPlay(tempFile.path);
      if (_disposed || gen != _playGeneration) {
        if (!canReuse && identical(_activeTempFile, tempFile)) {
          _deleteActiveTempFile();
        }
        return const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '播放请求已取消'),
        );
      }
      if (_acceptingCompletion) {
        _isBackendActive = true;
        _isPaused = false;
        _playingNotifier.value = true;
        _safetyCleanupTimer = Timer(const Duration(minutes: 5), () {
          if (identical(_activeTempFile, tempFile)) {
            _deleteActiveTempFile();
          }
        });
      }
      return const Ok<void, EchoError>(null);
    } catch (e) {
      if (gen == _playGeneration) {
        _acceptingCompletion = false;
        _isBackendActive = false;
        _isPaused = false;
        _playingNotifier.value = false;
        _deleteActiveTempFile();
      }
      final err = EchoError(
        code: EchoErrorCode.unknown,
        message: '播放音频失败：$e',
        cause: e,
      );
      onError?.call(err);
      return Err<void, EchoError>(err);
    }
  }

  Future<void> pause() async {
    if (_disposed || !_isBackendActive || _isPaused) return;
    final gen = _playGeneration;
    _isPaused = true;
    _acceptingCompletion = false;
    _playingNotifier.value = false;
    try {
      await _backend?.pause();
    } catch (_) {}
    if (_disposed || gen != _playGeneration) return;
  }

  Future<void> resume() async {
    if (_disposed || !_isBackendActive || !_isPaused) return;
    final gen = _playGeneration;
    _isPaused = false;
    _acceptingCompletion = true;
    _playingNotifier.value = true;
    try {
      await _backend?.resume();
    } catch (_) {
      if (!_disposed && gen == _playGeneration) {
        _isPaused = true;
        _acceptingCompletion = false;
        _playingNotifier.value = false;
      }
    }
  }

  Future<void> stop() async {
    final gen = ++_playGeneration;
    _acceptingCompletion = false;
    _isBackendActive = false;
    _isPaused = false;
    _playingNotifier.value = false;
    try {
      await _backend?.stop();
    } catch (_) {}
    if (_disposed || gen != _playGeneration) return;
    _deleteActiveTempFile();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    ++_playGeneration;
    _acceptingCompletion = false;
    _isBackendActive = false;
    _isPaused = false;
    _playingNotifier.value = false;
    await _completedSub?.cancel();
    _completedSub = null;
    try {
      await _backend?.stop();
      await _backend?.dispose();
    } catch (_) {}
    _backend = null;
    _deleteActiveTempFile();
    await _completedController.close();
    _playingNotifier.dispose();
  }
}
