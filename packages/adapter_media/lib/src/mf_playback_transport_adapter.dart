import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'mf_render_surface.dart';

/// Disposable Windows Media Foundation (`IMFMediaEngine`) implementation of
/// [PlaybackTransportPort] for Issue #156 Spike verification.
///
/// Zero `media_kit` or `libmpv` imports. Communicates with the native Win32
/// runner plugin registered on `app.echospeak/mf_media_engine`.
///
/// **SPIKE ONLY — MUST NOT BE MERGED TO `master`.**
final class MfPlaybackTransportAdapter implements PlaybackTransportPort {
  MfPlaybackTransportAdapter({
    MethodChannel? channel,
    this.onTelemetry,
  })  : _channel = channel ?? const MethodChannel(channelName),
        _renderSurface = MfVideoRenderSurface(
          textureIdListenable: ValueNotifier<int?>(null),
          aspectRatioListenable: ValueNotifier<double>(16 / 9),
        ) {
    _channel.setMethodCallHandler(_handleNativeEvent);
  }

  static const String channelName = 'app.echospeak/mf_media_engine';

  final MethodChannel _channel;
  final MfVideoRenderSurface _renderSurface;
  final void Function(Map<String, Object?> snapshot)? onTelemetry;

  final StreamController<PlaybackTransportState> _stateController =
      StreamController<PlaybackTransportState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();

  PlaybackTransportState _state = const PlaybackTransportState();
  Timer? _pollTimer;
  int? _textureId;
  int _videoWidth = 0;
  int _videoHeight = 0;
  int _framesTransferred = 0;
  Map<String, Object?> _diag = const <String, Object?>{};
  bool _initialized = false;
  bool _disposed = false;

  int? get textureId => _textureId;
  int get videoWidth => _videoWidth;
  int get videoHeight => _videoHeight;
  int get framesTransferred => _framesTransferred;

  @override
  VideoRenderSurface get renderSurface => _renderSurface;

  @override
  PlaybackTransportState get currentState => _state;

  @override
  Stream<PlaybackTransportState> get stateStream => _stateController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  Map<String, Object?> telemetrySnapshot() => <String, Object?>{
        'kernel': 'Windows Media Foundation (IMFMediaEngine)',
        'textureId': _textureId,
        'videoWidth': _videoWidth,
        'videoHeight': _videoHeight,
        'framesTransferred': _framesTransferred,
        'isPlaying': _state.isPlaying,
        'positionMs': _state.position.inMilliseconds,
        'durationMs': _state.duration.inMilliseconds,
        'rate': _state.rate,
        'errorMessage': _state.errorMessage,
        ..._diag,
      };

  void _emitState(PlaybackTransportState next) {
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
    onTelemetry?.call(telemetrySnapshot());
  }

  void _emitPosition(Duration pos) {
    if (!_positionController.isClosed) {
      _positionController.add(pos);
    }
  }

  Future<Result<void, EchoError>> _ensureInitialized() async {
    if (_disposed) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'MF playback adapter has been disposed',
        ),
      );
    }
    if (_initialized) return const Ok<void, EchoError>(null);
    try {
      final res =
          await _channel.invokeMapMethod<Object?, Object?>('initialize');
      final tid = (res?['textureId'] as num?)?.toInt();
      if (tid == null || tid < 0) {
        return const Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.resourceUnavailable,
            message: 'Media Foundation plugin returned invalid textureId',
          ),
        );
      }
      _textureId = tid;
      _renderSurface.textureIdListenable.value = tid;
      _initialized = true;
      _pollTimer ??= Timer.periodic(
        const Duration(milliseconds: 100),
        (_) => unawaited(_pollState()),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: 'Failed to initialize Media Foundation kernel: $e',
          cause: e,
        ),
      );
    }
  }

  Future<void> _handleNativeEvent(MethodCall call) async {
    if (_disposed || call.method != 'onEvent') return;
    final raw = call.arguments;
    if (raw is! Map) return;
    _applyNativeSnapshot(raw);
  }

  Future<void> _pollState() async {
    if (_disposed || !_initialized) return;
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>('getState');
      if (raw != null) {
        _applyNativeSnapshot(raw);
      }
    } catch (_) {
      // Ignore transient shutdown errors.
    }
  }

  void _applyNativeSnapshot(Map<dynamic, dynamic> map) {
    final posMs = (map['positionMs'] as num?)?.toInt();
    final durMs = (map['durationMs'] as num?)?.toInt();
    final isPlaying = map['isPlaying'] as bool?;
    final rate = (map['rate'] as num?)?.toDouble();
    final w = (map['videoWidth'] as num?)?.toInt();
    final h = (map['videoHeight'] as num?)?.toInt();
    final frames = (map['framesTransferred'] as num?)?.toInt();
    final errText = map['errorMessage'] as String?;

    if (w != null && h != null && w > 0 && h > 0) {
      _videoWidth = w;
      _videoHeight = h;
      _renderSurface.aspectRatioListenable.value = w / h;
    }
    if (frames != null) {
      _framesTransferred = frames;
    }
    _diag = <String, Object?>{
      if (map.containsKey('nativePosMs')) 'nativePosMs': map['nativePosMs'],
      if (map.containsKey('isSeeking')) 'isSeeking': map['isSeeking'],
      if (map.containsKey('readyState')) 'readyState': map['readyState'],
      if (map.containsKey('lastEvent')) 'lastEvent': map['lastEvent'],
      if (map.containsKey('seekEventCount'))
        'seekEventCount': map['seekEventCount'],
      if (map.containsKey('recentEvents')) 'recentEvents': map['recentEvents'],
      if (map.containsKey('lastTickHr')) 'lastTickHr': map['lastTickHr'],
      if (map.containsKey('lastXferHr')) 'lastXferHr': map['lastXferHr'],
    };

    final nextPos = posMs != null
        ? Duration(milliseconds: posMs < 0 ? 0 : posMs)
        : _state.position;
    final nextDur = durMs != null && durMs >= 0
        ? Duration(milliseconds: durMs)
        : _state.duration;
    final positionChanged = nextPos != _state.position;

    final nextState = _state.copyWith(
      isPlaying: isPlaying ?? _state.isPlaying,
      position: nextPos,
      duration: nextDur,
      rate: rate ?? _state.rate,
      errorMessage: (errText != null && errText.isNotEmpty) ? errText : null,
      clearErrorMessage: errText != null && errText.isEmpty,
    );
    _emitState(nextState);
    if (positionChanged) {
      _emitPosition(nextPos);
    }
  }

  @override
  Future<Result<void, EchoError>> open(
    MediaSourceHandle source, {
    Duration initialPosition = Duration.zero,
  }) async {
    final initRes = await _ensureInitialized();
    if (initRes.isErr) return initRes;

    try {
      await _channel.invokeMethod<void>('open', <String, Object?>{
        'uri': source.uri,
        'initialPositionMs': initialPosition.inMilliseconds,
      });
      _emitState(
        _state.copyWith(
          source: source,
          position: initialPosition,
          isPlaying: false,
          clearErrorMessage: true,
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      final msg = 'MF open failed: $e';
      _emitState(_state.copyWith(errorMessage: msg));
      return Err<void, EchoError>(
        EchoError(code: EchoErrorCode.unknown, message: msg, cause: e),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> play() async {
    final initRes = await _ensureInitialized();
    if (initRes.isErr) return initRes;
    try {
      await _channel.invokeMethod<void>('play');
      _emitState(_state.copyWith(isPlaying: true));
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(code: EchoErrorCode.unknown, message: 'MF play failed: $e', cause: e),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> pause() async {
    if (!_initialized) return const Ok<void, EchoError>(null);
    try {
      await _channel.invokeMethod<void>('pause');
      _emitState(_state.copyWith(isPlaying: false));
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(code: EchoErrorCode.unknown, message: 'MF pause failed: $e', cause: e),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> seek(Duration position) async {
    final initRes = await _ensureInitialized();
    if (initRes.isErr) return initRes;
    final safeMs = position.inMilliseconds < 0 ? 0 : position.inMilliseconds;
    try {
      await _channel.invokeMethod<void>('seek', <String, Object?>{
        'positionMs': safeMs,
      });
      final target = Duration(milliseconds: safeMs);
      _emitState(_state.copyWith(position: target));
      _emitPosition(target);
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(code: EchoErrorCode.unknown, message: 'MF seek failed: $e', cause: e),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> setRate(double rate) async {
    if (rate < PlaybackTransportPort.minRate ||
        rate > PlaybackTransportPort.maxRate) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Playback rate out of supported range [0.5, 2.0]',
        ),
      );
    }
    final initRes = await _ensureInitialized();
    if (initRes.isErr) return initRes;
    try {
      await _channel.invokeMethod<void>('setRate', <String, Object?>{
        'rate': rate,
      });
      _emitState(_state.copyWith(rate: rate));
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(code: EchoErrorCode.unknown, message: 'MF setRate failed: $e', cause: e),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> selectAudioTrack(
    String trackId, {
    AudioTrackConfig? config,
  }) async {
    return const Err<void, EchoError>(
      EchoError(
        code: EchoErrorCode.resourceUnavailable,
        message: 'Audio track switching not implemented in MF Spike',
      ),
    );
  }

  @override
  Future<Result<void, EchoError>> applyAudioTrackConfig(
    AudioTrackConfig config, {
    bool preventClipping = true,
  }) async {
    return const Err<void, EchoError>(
      EchoError(
        code: EchoErrorCode.resourceUnavailable,
        message: 'Per-track delay/gain DSP not implemented in MF Spike',
      ),
    );
  }

  @override
  Future<Result<void, EchoError>> setPreferredOutputDevice(
    String? deviceId, {
    String? deviceName,
  }) async {
    return const Err<void, EchoError>(
      EchoError(
        code: EchoErrorCode.resourceUnavailable,
        message: 'Custom output routing not implemented in MF Spike',
      ),
    );
  }

  @override
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end) async {
    if (start < Duration.zero || end <= start) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'Invalid AB loop'),
      );
    }
    _emitState(_state.copyWith(abLoop: PlaybackAbLoop(start: start, end: end)));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> clearAbLoop() async {
    _emitState(_state.copyWith(clearAbLoop: true));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<CapturedVideoFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) async {
    return const Err<CapturedVideoFrame, EchoError>(
      EchoError(
        code: EchoErrorCode.resourceUnavailable,
        message: 'Frame capture not implemented in MF Spike',
      ),
    );
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _pollTimer?.cancel();
    _pollTimer = null;
    _channel.setMethodCallHandler(null);
    if (_initialized) {
      try {
        await _channel.invokeMethod<void>('dispose');
      } catch (_) {}
    }
    _renderSurface.textureIdListenable.dispose();
    _renderSurface.aspectRatioListenable.dispose();
    await _stateController.close();
    await _positionController.close();
  }
}
