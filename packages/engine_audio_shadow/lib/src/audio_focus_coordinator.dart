import 'dart:async';

import 'package:core_foundation/core_foundation.dart';

import 'audio_route_models.dart';

/// The 5 audio channels arbitrated across Echo Speak (ADR-0007, #124 §2, #151).
enum AudioFocusChannel {
  mainPlayback,
  casPlayback,
  shadowRecording,
  dictationSfx,
  dictionaryTts,
}

/// Callback stopping or pausing one non-recording channel.
typedef AudioChannelStopCallback = Future<Result<void, EchoError>> Function();

/// Callback aborting active shadowing microphone capture with an explicit reason.
typedef AudioRecordingAbortCallback = Future<Result<void, EchoError>> Function(
  String reason, {
  EchoError? error,
});

/// Pure-Dart 5-channel audio focus coordinator governing mutual exclusion,
/// navigation/background lifecycle teardown, anti-HFP/permission failure
/// rollback, and native interruption/route/WASAPI-disconnect aborts.
final class AudioFocusCoordinator {
  AudioFocusCoordinator({
    required AudioSessionPlatformBridge sessionBridge,
    AudioChannelStopCallback? onPauseMainPlayback,
    AudioChannelStopCallback? onStopCasPlayback,
    AudioRecordingAbortCallback? onAbortShadowRecording,
    AudioChannelStopCallback? onStopDictationSfx,
    AudioChannelStopCallback? onStopDictionaryTts,
  })  : _sessionBridge = sessionBridge,
        _onPauseMainPlayback = onPauseMainPlayback,
        _onStopCasPlayback = onStopCasPlayback,
        _onAbortShadowRecording = onAbortShadowRecording,
        _onStopDictationSfx = onStopDictationSfx,
        _onStopDictionaryTts = onStopDictionaryTts {
    _sessionSub = _sessionBridge.sessionEvents.listen(_onSessionEvent);
  }

  final AudioSessionPlatformBridge _sessionBridge;
  AudioChannelStopCallback? _onPauseMainPlayback;
  AudioChannelStopCallback? _onStopCasPlayback;
  AudioRecordingAbortCallback? _onAbortShadowRecording;
  AudioChannelStopCallback? _onStopDictationSfx;
  AudioChannelStopCallback? _onStopDictionaryTts;

  final Set<AudioFocusChannel> _activeChannels = <AudioFocusChannel>{};
  final StreamController<AudioSessionEvent> _eventController =
      StreamController<AudioSessionEvent>.broadcast();
  final StreamController<EchoError> _errorController =
      StreamController<EchoError>.broadcast();
  final StreamController<({String reason, EchoError? error})> _abortController =
      StreamController<({String reason, EchoError? error})>.broadcast();

  StreamSubscription<AudioSessionEvent>? _sessionSub;
  Future<void> _serialTail = Future<void>.value();
  bool _queueBusy = false;
  bool _isInterrupted = false;
  bool _shadowSessionEntered = false;
  bool _disposed = false;
  AudioRouteState _routeState = AudioRouteState.defaultPlayback;

  Set<AudioFocusChannel> get activeChannels =>
      Set<AudioFocusChannel>.unmodifiable(_activeChannels);

  bool get isInterrupted => _isInterrupted;

  AudioRouteState get routeState => _routeState;

  Stream<AudioSessionEvent> get eventStream => _eventController.stream;

  Stream<EchoError> get errorStream => _errorController.stream;

  /// Emits whenever active recording focus is aborted (tab switch, background,
  /// interruption, route unplug, or WASAPI capture disconnect).
  Stream<({String reason, EchoError? error})> get recordingAbortStream =>
      _abortController.stream;

  /// Binds or replaces channel callbacks (used by the composition root once
  /// lazily-constructed providers such as `ShadowingEngine` initialize).
  void bindHandlers({
    AudioChannelStopCallback? onPauseMainPlayback,
    AudioChannelStopCallback? onStopCasPlayback,
    AudioRecordingAbortCallback? onAbortShadowRecording,
    AudioChannelStopCallback? onStopDictationSfx,
    AudioChannelStopCallback? onStopDictionaryTts,
  }) {
    if (onPauseMainPlayback != null) {
      _onPauseMainPlayback = onPauseMainPlayback;
    }
    if (onStopCasPlayback != null) {
      _onStopCasPlayback = onStopCasPlayback;
    }
    if (onAbortShadowRecording != null) {
      _onAbortShadowRecording = onAbortShadowRecording;
    }
    if (onStopDictationSfx != null) {
      _onStopDictationSfx = onStopDictationSfx;
    }
    if (onStopDictionaryTts != null) {
      _onStopDictionaryTts = onStopDictionaryTts;
    }
  }

  Future<Result<T, EchoError>> _runIfAlive<T>(
    Future<Result<T, EchoError>> Function() action, {
    EchoErrorCode disposedCode = EchoErrorCode.cancelled,
  }) {
    if (_disposed) {
      return Future<Result<T, EchoError>>.value(
        Err<T, EchoError>(
          EchoError(code: disposedCode, message: '音频协调器已释放'),
        ),
      );
    }
    final completer = Completer<Result<T, EchoError>>();
    Future<void> execute() async {
      if (_disposed) {
        completer.complete(
          Err<T, EchoError>(
            EchoError(code: disposedCode, message: '音频协调器已释放'),
          ),
        );
        return;
      }
      try {
        completer.complete(await action());
      } catch (err, st) {
        completer.completeError(err, st);
      }
    }

    if (!_queueBusy) {
      _queueBusy = true;
      late final Future<void> runFuture;
      runFuture = execute().whenComplete(() {
        if (identical(_serialTail, runFuture)) {
          _queueBusy = false;
        }
      });
      _serialTail = runFuture;
      return completer.future;
    }

    late final Future<void> chained;
    chained = _serialTail.then((_) => execute()).whenComplete(() {
      if (identical(_serialTail, chained)) {
        _queueBusy = false;
      }
    });
    _serialTail = chained;
    return completer.future;
  }

  void _emitError(EchoError error) {
    if (!_errorController.isClosed) {
      _errorController.add(error);
    }
  }

  void _emitEvent(AudioSessionEvent event) {
    if (!_eventController.isClosed) {
      _eventController.add(event);
    }
  }

  Future<Result<void, EchoError>> _stopCallback(
    AudioChannelStopCallback? callback,
  ) async {
    if (callback == null) return const Ok<void, EchoError>(null);
    try {
      final res = await callback();
      if (res.isErr) _emitError(res.errorOrNull!);
      return res;
    } catch (e) {
      final err = EchoError(
        code: EchoErrorCode.unknown,
        message: 'Failed to stop audio channel: $e',
        cause: e,
      );
      _emitError(err);
      return Err<void, EchoError>(err);
    }
  }

  Future<Result<void, EchoError>> _abortRecordingAndRestore({
    required String reason,
    EchoError? error,
    required bool forceAbortCallback,
  }) async {
    EchoError? firstError;
    final wasRecording =
        _activeChannels.remove(AudioFocusChannel.shadowRecording);
    if (wasRecording || forceAbortCallback || _shadowSessionEntered) {
      if (!_abortController.isClosed) {
        _abortController.add((reason: reason, error: error));
      }
      final abortCb = _onAbortShadowRecording;
      if (abortCb != null) {
        try {
          final abortRes = await abortCb(reason, error: error);
          if (abortRes.isErr) {
            firstError ??= abortRes.errorOrNull;
            _emitError(abortRes.errorOrNull!);
          }
        } catch (e) {
          final err = EchoError(
            code: EchoErrorCode.unknown,
            message: 'Failed to abort shadowing recording: $e',
            cause: e,
          );
          firstError ??= err;
          _emitError(err);
        }
      }
    }

    if (_shadowSessionEntered) {
      _shadowSessionEntered = false;
      final exitRes = await _sessionBridge.exitShadowingToPlayback();
      if (exitRes.isOk) {
        _routeState = exitRes.valueOrNull!;
      } else {
        firstError ??= exitRes.errorOrNull;
        _emitError(exitRes.errorOrNull!);
      }
    }

    if (firstError != null) {
      return Err<void, EchoError>(firstError);
    }
    return const Ok<void, EchoError>(null);
  }

  Future<EchoError?> _stopChannels({
    required Set<AudioFocusChannel> targets,
    required String reason,
    EchoError? abortError,
    bool alwaysInvoke = false,
  }) async {
    EchoError? firstError;

    void record(Result<void, EchoError> res) {
      if (res.isErr) {
        firstError ??= res.errorOrNull;
      }
    }

    final nonRecording = <(AudioFocusChannel, AudioChannelStopCallback?)>[
      (AudioFocusChannel.mainPlayback, _onPauseMainPlayback),
      (AudioFocusChannel.casPlayback, _onStopCasPlayback),
      (AudioFocusChannel.dictionaryTts, _onStopDictionaryTts),
      (AudioFocusChannel.dictationSfx, _onStopDictationSfx),
    ];
    for (final (channel, callback) in nonRecording) {
      if (!targets.contains(channel)) continue;
      final wasActive = _activeChannels.remove(channel);
      if (alwaysInvoke || wasActive) {
        record(await _stopCallback(callback));
      }
    }

    if (targets.contains(AudioFocusChannel.shadowRecording) &&
        (alwaysInvoke ||
            _activeChannels.contains(AudioFocusChannel.shadowRecording) ||
            _shadowSessionEntered)) {
      record(
        await _abortRecordingAndRestore(
          reason: reason,
          error: abortError,
          forceAbortCallback: alwaysInvoke,
        ),
      );
    }

    return firstError;
  }

  /// Acquires exclusive focus for main video/audio playback.
  Future<Result<void, EchoError>> requestMainPlayback() {
    return _runIfAlive(() async {
      final err = await _stopChannels(
        targets: const <AudioFocusChannel>{
          AudioFocusChannel.casPlayback,
          AudioFocusChannel.shadowRecording,
          AudioFocusChannel.dictionaryTts,
          AudioFocusChannel.dictationSfx,
        },
        reason: 'preempted_by_main_playback',
      );
      _isInterrupted = false;
      _activeChannels.add(AudioFocusChannel.mainPlayback);
      if (err != null) return Err<void, EchoError>(err);
      return const Ok<void, EchoError>(null);
    });
  }

  /// Acquires focus for CAS clip/review/self-recording playback.
  ///
  /// Intentionally coexists with [AudioFocusChannel.dictationSfx] to preserve
  /// rapid dictation typing clicks while sentence replay is active.
  Future<Result<void, EchoError>> requestCasPlayback() {
    return _runIfAlive(() async {
      final err = await _stopChannels(
        targets: const <AudioFocusChannel>{
          AudioFocusChannel.mainPlayback,
          AudioFocusChannel.shadowRecording,
          AudioFocusChannel.dictionaryTts,
        },
        reason: 'preempted_by_cas_playback',
      );
      _isInterrupted = false;
      _activeChannels.add(AudioFocusChannel.casPlayback);
      if (err != null) return Err<void, EchoError>(err);
      return const Ok<void, EchoError>(null);
    });
  }

  /// Acquires focus for dictation keystroke/error SFX (serialized through the
  /// same queue as all other channels; coexists with CAS sentence replay).
  Future<Result<void, EchoError>> requestDictationSfx() {
    return _runIfAlive(() async {
      final err = await _stopChannels(
        targets: const <AudioFocusChannel>{
          AudioFocusChannel.mainPlayback,
          AudioFocusChannel.shadowRecording,
          AudioFocusChannel.dictionaryTts,
        },
        reason: 'preempted_by_dictation_sfx',
      );
      _activeChannels.add(AudioFocusChannel.dictationSfx);
      if (err != null) return Err<void, EchoError>(err);
      return const Ok<void, EchoError>(null);
    });
  }

  /// Acquires exclusive focus for offline dictionary TTS playback.
  Future<Result<void, EchoError>> requestDictionaryTts() {
    return _runIfAlive(() async {
      final err = await _stopChannels(
        targets: const <AudioFocusChannel>{
          AudioFocusChannel.mainPlayback,
          AudioFocusChannel.casPlayback,
          AudioFocusChannel.shadowRecording,
          AudioFocusChannel.dictationSfx,
        },
        reason: 'preempted_by_dictionary_tts',
      );
      _isInterrupted = false;
      _activeChannels.add(AudioFocusChannel.dictionaryTts);
      if (err != null) return Err<void, EchoError>(err);
      return const Ok<void, EchoError>(null);
    });
  }

  /// Acquires exclusive focus for shadowing microphone recording, checks
  /// permission, negotiates anti-HFP (or playback) audio session, and rolls
  /// back to the prior playback session explicitly on any failure.
  Future<Result<AudioRouteState, EchoError>> requestShadowRecording({
    bool antiHfpEnabled = true,
    String? preferredInputId,
    String? preferredInputName,
    String? preferredOutputId,
    String? preferredOutputName,
  }) {
    return _runIfAlive(() async {
      final preemptErr = await _stopChannels(
        targets: const <AudioFocusChannel>{
          AudioFocusChannel.mainPlayback,
          AudioFocusChannel.casPlayback,
          AudioFocusChannel.dictionaryTts,
          AudioFocusChannel.dictationSfx,
        },
        reason: 'preempted_by_shadow_recording',
      );
      if (preemptErr != null) {
        return Err<AudioRouteState, EchoError>(preemptErr);
      }

      final permRes = await _sessionBridge.ensureMicrophonePermission();
      if (permRes.isErr) {
        final err = permRes.errorOrNull!;
        _emitError(err);
        final rollbackErr = await _rollbackToPlayback();
        return Err<AudioRouteState, EchoError>(
          _withRollbackDetail(err, rollbackErr),
        );
      }
      if (permRes.valueOrNull != true) {
        const err = EchoError(
          code: EchoErrorCode.permissionDenied,
          message: '请在系统设置中授权麦克风权限以使用跟读录音',
        );
        _emitError(err);
        final rollbackErr = await _rollbackToPlayback();
        return Err<AudioRouteState, EchoError>(
          _withRollbackDetail(err, rollbackErr),
        );
      }

      final routeRes = antiHfpEnabled
          ? await _sessionBridge.enterShadowingAntiHfp(
              preferredInputId: preferredInputId,
              preferredInputName: preferredInputName,
              preferredOutputId: preferredOutputId,
              preferredOutputName: preferredOutputName,
            )
          : await _sessionBridge.configurePlaybackA2dp();
      if (routeRes.isErr) {
        final primaryErr = routeRes.errorOrNull!;
        _emitError(primaryErr);
        final rollbackRes = await _sessionBridge.exitShadowingToPlayback();
        EchoError? rollbackErr;
        if (rollbackRes.isOk) {
          _routeState = rollbackRes.valueOrNull!;
        } else {
          rollbackErr = rollbackRes.errorOrNull;
          _emitError(rollbackErr!);
        }
        _shadowSessionEntered = false;
        _activeChannels.remove(AudioFocusChannel.shadowRecording);
        return Err<AudioRouteState, EchoError>(
          _withRollbackDetail(primaryErr, rollbackErr),
        );
      }

      _routeState = routeRes.valueOrNull!;
      _shadowSessionEntered = antiHfpEnabled;
      _isInterrupted = false;
      _activeChannels.add(AudioFocusChannel.shadowRecording);
      return Ok<AudioRouteState, EchoError>(_routeState);
    });
  }

  static EchoError _withRollbackDetail(
    EchoError primary,
    EchoError? rollbackErr,
  ) {
    if (rollbackErr == null) return primary;
    return EchoError(
      code: primary.code,
      message: '${primary.message}（回滚失败：${rollbackErr.message}）',
      cause: primary.cause ?? rollbackErr.cause,
    );
  }

  Future<EchoError?> _rollbackToPlayback() async {
    _activeChannels.remove(AudioFocusChannel.shadowRecording);
    if (!_shadowSessionEntered) return null;
    _shadowSessionEntered = false;
    final rollbackRes = await _sessionBridge.exitShadowingToPlayback();
    if (rollbackRes.isOk) {
      _routeState = rollbackRes.valueOrNull!;
      return null;
    }
    final err = rollbackRes.errorOrNull!;
    _emitError(err);
    return err;
  }

  /// Releases shadowing focus and restores playback session routing.
  Future<Result<AudioRouteState, EchoError>> releaseShadowRecording() {
    return _runIfAlive(() async {
      _activeChannels.remove(AudioFocusChannel.shadowRecording);
      if (!_shadowSessionEntered) {
        return Ok<AudioRouteState, EchoError>(_routeState);
      }
      _shadowSessionEntered = false;
      final exitRes = await _sessionBridge.exitShadowingToPlayback();
      if (exitRes.isErr) {
        _emitError(exitRes.errorOrNull!);
        return Err<AudioRouteState, EchoError>(exitRes.errorOrNull!);
      }
      _routeState = exitRes.valueOrNull!;
      return Ok<AudioRouteState, EchoError>(_routeState);
    });
  }

  /// Aborts active shadowing recording cleanly with an explicit [reason]
  /// without misclassifying non-disconnect aborts as device disconnects.
  Future<Result<void, EchoError>> abortActiveRecording({
    required String reason,
    EchoError? error,
  }) {
    return _runIfAlive(
      () => _abortRecordingAndRestore(
        reason: reason,
        error: error,
        forceAbortCallback: true,
      ),
    );
  }

  /// Marks a non-recording channel inactive after natural completion or stop.
  void releaseChannel(AudioFocusChannel channel) {
    if (_disposed || channel == AudioFocusChannel.shadowRecording) return;
    if (!_queueBusy) {
      _activeChannels.remove(channel);
      return;
    }
    late final Future<void> chained;
    chained = _serialTail.then((_) {
      _activeChannels.remove(channel);
    }).whenComplete(() {
      if (identical(_serialTail, chained)) {
        _queueBusy = false;
      }
    });
    _serialTail = chained;
  }

  /// Stops all 5 channels cleanly and aborts any active shadowing capture.
  Future<Result<void, EchoError>> stopAllChannels({
    required String reason,
    EchoError? abortError,
  }) {
    if (_disposed) {
      return Future<Result<void, EchoError>>.value(
        const Ok<void, EchoError>(null),
      );
    }
    return _runIfAlive(() async {
      final err = await _stopChannels(
        targets: AudioFocusChannel.values.toSet(),
        reason: reason,
        abortError: abortError,
        alwaysInvoke: true,
      );
      if (err != null) return Err<void, EchoError>(err);
      return const Ok<void, EchoError>(null);
    });
  }

  /// Enforces navigation rule: leaving the active top-level tab pauses main
  /// playback, stops CAS/TTS/SFX, and aborts active shadowing recording.
  Future<Result<void, EchoError>> handleNavigationTabChanged({
    required Object previousTab,
    required Object nextTab,
  }) {
    if (previousTab == nextTab) {
      return Future<Result<void, EchoError>>.value(
        const Ok<void, EchoError>(null),
      );
    }
    return stopAllChannels(reason: 'navigation_tab_changed');
  }

  /// Enforces background rule: when entering background without background
  /// playback enabled, stop all 5 channels and abort active recording.
  Future<Result<void, EchoError>> handleAppLifecycleChanged({
    required bool isBackground,
    required bool backgroundPlaybackEnabled,
  }) {
    if (!isBackground || backgroundPlaybackEnabled) {
      return Future<Result<void, EchoError>>.value(
        const Ok<void, EchoError>(null),
      );
    }
    return stopAllChannels(reason: 'app_background');
  }

  /// Handles native session interruption, route change, or capture disconnect.
  Future<Result<void, EchoError>> handleAudioSessionEvent(
    AudioSessionEvent event,
  ) {
    if (_disposed) {
      return Future<Result<void, EchoError>>.value(
        const Ok<void, EchoError>(null),
      );
    }
    _emitEvent(event);
    switch (event.kind) {
      case AudioSessionEventKind.interruptionBegan:
        _isInterrupted = true;
        return stopAllChannels(
          reason: 'interruption_began',
          abortError: event.error,
        );
      case AudioSessionEventKind.interruptionEnded:
        _isInterrupted = false;
        // Never auto-resume playback or recording after an interruption.
        return Future<Result<void, EchoError>>.value(
          const Ok<void, EchoError>(null),
        );
      case AudioSessionEventKind.routeChanged:
        if (event.routeState != null) {
          _routeState = event.routeState!;
        }
        if (event.routeReason == AudioRouteChangeReason.oldDeviceUnavailable ||
            event.routeReason == AudioRouteChangeReason.configurationChanged) {
          return stopAllChannels(
            reason: 'route_changed',
            abortError: event.error,
          );
        }
        return Future<Result<void, EchoError>>.value(
          const Ok<void, EchoError>(null),
        );
      case AudioSessionEventKind.captureDeviceDisconnected:
        final err = event.error ??
            EchoError(
              code: EchoErrorCode.notFound,
              message: event.message ?? '麦克风输入设备已断开，录音已中止',
            );
        _emitError(err);
        return abortActiveRecording(
          reason: 'capture_device_disconnected',
          error: err,
        );
      case AudioSessionEventKind.nativeError:
        final err = event.error ??
            EchoError(
              code: EchoErrorCode.unknown,
              message: event.message ?? '原生音频会话错误',
            );
        _emitError(err);
        return Future<Result<void, EchoError>>.value(
          Err<void, EchoError>(err),
        );
    }
  }

  void _onSessionEvent(AudioSessionEvent event) {
    unawaited(handleAudioSessionEvent(event));
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _sessionSub?.cancel();
    _sessionSub = null;
    await _serialTail.catchError((_) {});
    await _eventController.close();
    await _errorController.close();
    await _abortController.close();
  }
}
