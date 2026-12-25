import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:flutter/services.dart';

/// Native `MethodChannel('app.echospeak/shadow_recorder')` live 16kHz PCM16
/// microphone recorder backed by Windows WASAPI capture and iOS `AVAudioEngine`.
///
/// Halts polling immediately and emits explicit errors on [errorStream] whenever
/// the native capture endpoint disconnects or fails.
final class PlatformShadowAudioRecorder implements ShadowAudioRecorder {
  PlatformShadowAudioRecorder({
    MethodChannel? channel,
    ShadowAudioRecorder? fallback,
    Duration pollInterval = const Duration(milliseconds: 40),
    bool? isSupportedPlatformOverride,
  })  : _channel =
            channel ?? const MethodChannel('app.echospeak/shadow_recorder'),
        _fallback = fallback,
        _pollInterval = pollInterval,
        _supportsNative =
            isSupportedPlatformOverride ?? (Platform.isWindows || Platform.isIOS) {
    if (_supportsNative) {
      _channel.setMethodCallHandler(_handleNativeCall);
    }
  }

  final MethodChannel _channel;
  final ShadowAudioRecorder? _fallback;
  final Duration _pollInterval;
  final bool _supportsNative;

  final StreamController<Int16List> _chunkController =
      StreamController<Int16List>.broadcast();
  final StreamController<EchoError> _errorController =
      StreamController<EchoError>.broadcast();
  final List<int> _capturedSamples = <int>[];

  Timer? _pollTimer;
  bool _recording = false;
  bool _polling = false;
  bool _disposed = false;
  int _sampleRateHz = 16000;

  @override
  Stream<Int16List> get pcmChunkStream => _chunkController.stream;

  @override
  Stream<EchoError> get errorStream => _errorController.stream;

  @override
  bool get isRecording => _recording;

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method != 'onRecorderEvent' || _disposed) return null;
    final raw = call.arguments;
    final message = raw is Map ? raw['message']?.toString() : null;
    final kind = raw is Map ? raw['kind']?.toString() : null;
    if (kind == 'captureDisconnected' || kind == 'captureError') {
      final err = EchoError(
        code: kind == 'captureDisconnected'
            ? EchoErrorCode.notFound
            : EchoErrorCode.unknown,
        message: message?.trim().isNotEmpty == true
            ? '麦克风输入设备已断开，录音已中止：${message!.trim()}'
            : '麦克风输入设备已断开，录音已中止',
        cause: raw,
      );
      _haltWithError(err);
    }
    return null;
  }

  void _emitError(EchoError error) {
    if (!_errorController.isClosed) {
      _errorController.add(error);
    }
  }

  void _haltWithError(EchoError error) {
    final wasRecording = _recording;
    _recording = false;
    _pollTimer?.cancel();
    _pollTimer = null;
    _capturedSamples.clear();
    if (wasRecording) {
      unawaited(
        _channel.invokeMethod<Uint8List>('stopPcmCapture').then<void>(
          (_) {},
          onError: (Object stopErr) {
            _emitError(
              EchoError(
                code: EchoErrorCode.unknown,
                message: '停止麦克风采集失败：$stopErr',
                cause: stopErr,
              ),
            );
          },
        ),
      );
    }
    _emitError(error);
  }

  void _appendRawPcmBytes(Uint8List? rawBytes) {
    if (rawBytes == null || rawBytes.length < 2) return;
    final samples = PcmWaveformMeter.decodeInt16LittleEndian(rawBytes);
    if (samples.isEmpty) return;
    _capturedSamples.addAll(samples);
    if (!_chunkController.isClosed) {
      _chunkController.add(samples);
    }
  }

  Future<void> _pollOnce() async {
    if (!_recording || _polling || _disposed) return;
    _polling = true;
    try {
      final chunk = await _channel.invokeMethod<Uint8List>('pollPcmCapture');
      if (_recording && !_disposed) {
        _appendRawPcmBytes(chunk);
      }
    } on MissingPluginException catch (e) {
      if (_recording && !_disposed) {
        _haltWithError(
          EchoError(
            code: EchoErrorCode.resourceUnavailable,
            message: '原生麦克风采集通道已中断，录音已中止',
            cause: e,
          ),
        );
      }
    } on PlatformException catch (e) {
      if (_recording && !_disposed) {
        final rawMsg = (e.message ?? '').trim();
        final isDisconnected = e.code == 'AUDIO_DEVICE_DISCONNECTED' ||
            rawMsg.contains('DISCONNECTED') ||
            rawMsg.contains('INVALIDATED');
        _haltWithError(
          EchoError(
            code: isDisconnected
                ? EchoErrorCode.notFound
                : EchoErrorCode.unknown,
            message: isDisconnected
                ? (rawMsg.isNotEmpty
                    ? '麦克风输入设备已断开，录音已中止：$rawMsg'
                    : '麦克风输入设备已断开，录音已中止')
                : (rawMsg.isNotEmpty ? '麦克风采集失败，录音已中止：$rawMsg' : '麦克风采集失败，录音已中止'),
            cause: e,
          ),
        );
      }
    } finally {
      _polling = false;
    }
  }

  @override
  Future<Result<void, EchoError>> startRecording({
    String? inputDeviceId,
    CancelToken? cancelToken,
  }) async {
    if (_disposed) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '录音器已释放'),
      );
    }
    if (cancelToken?.isCancelled ?? false) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '录音已取消'),
      );
    }
    if (!_supportsNative) {
      if (_fallback != null) {
        return _fallback.startRecording(
          inputDeviceId: inputDeviceId,
          cancelToken: cancelToken,
        );
      }
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.unknown, message: '当前平台暂不支持原生麦克风采集'),
      );
    }

    _pollTimer?.cancel();
    _capturedSamples.clear();

    try {
      final meta = await _channel.invokeMapMethod<String, Object?>(
        'startPcmCapture',
        <String, Object?>{
          if (inputDeviceId != null && inputDeviceId.isNotEmpty)
            'inputDeviceId': inputDeviceId,
        },
      );
      if (cancelToken?.isCancelled ?? false) {
        await _channel.invokeMethod<Uint8List>('stopPcmCapture');
        return const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '录音已取消'),
        );
      }
      _sampleRateHz = (meta?['sampleRateHz'] as num?)?.toInt() ?? 16000;
      _recording = true;
      _pollTimer = Timer.periodic(_pollInterval, (_) {
        unawaited(_pollOnce());
      });
      return const Ok<void, EchoError>(null);
    } on MissingPluginException catch (e) {
      if (_fallback != null) {
        return _fallback.startRecording(
          inputDeviceId: inputDeviceId,
          cancelToken: cancelToken,
        );
      }
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '原生麦克风采集通道不可用，请检查平台运行环境',
          cause: e,
        ),
      );
    } on PlatformException catch (e) {
      final rawMsg = e.message ?? '';
      final localized = rawMsg.contains('No active microphone')
          ? '未检测到可用的麦克风输入设备'
          : (rawMsg.isNotEmpty ? '启动麦克风录音失败：$rawMsg' : '启动麦克风录音失败');
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.notFound,
          message: localized,
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<RecordedTake, EchoError>> stopRecording({
    required int cueIndex,
  }) async {
    _pollTimer?.cancel();
    _pollTimer = null;

    if (!_supportsNative && _fallback != null) {
      return _fallback.stopRecording(cueIndex: cueIndex);
    }

    _recording = false;
    try {
      final tailBytes = await _channel.invokeMethod<Uint8List>('stopPcmCapture');
      _appendRawPcmBytes(tailBytes);
    } on MissingPluginException catch (e) {
      if (_fallback != null) {
        return _fallback.stopRecording(cueIndex: cueIndex);
      }
      return Err<RecordedTake, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '原生麦克风采集通道不可用',
          cause: e,
        ),
      );
    } on PlatformException catch (e) {
      return Err<RecordedTake, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: e.message ?? '停止麦克风录音失败',
          cause: e,
        ),
      );
    }

    final samples = Int16List.fromList(_capturedSamples);
    final durationMs =
        samples.isEmpty ? 0 : (samples.length * 1000) ~/ _sampleRateHz;
    final bars = PcmWaveformMeter.downsampleEnvelope(samples, barCount: 32);
    return Ok<RecordedTake, EchoError>(
      RecordedTake(
        cueIndex: cueIndex,
        durationMs: durationMs,
        waveformBars: bars,
        pcm16Samples: samples,
        sampleRateHz: _sampleRateHz,
      ),
    );
  }

  @override
  Future<Result<void, EchoError>> abortRecording() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    _capturedSamples.clear();
    if (!_supportsNative && _fallback != null) {
      return _fallback.abortRecording();
    }
    if (!_recording) {
      return const Ok<void, EchoError>(null);
    }
    _recording = false;
    try {
      await _channel.invokeMethod<Uint8List>('stopPcmCapture');
      return const Ok<void, EchoError>(null);
    } on MissingPluginException catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '原生麦克风采集通道不可用',
          cause: e,
        ),
      );
    } on PlatformException catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: e.message ?? '中止麦克风录音失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _pollTimer?.cancel();
    _pollTimer = null;
    if (_supportsNative) {
      _channel.setMethodCallHandler(null);
    }
    if (_recording) {
      _recording = false;
      try {
        await _channel.invokeMethod<Uint8List>('stopPcmCapture');
      } catch (_) {}
    }
    if (_fallback != null) {
      await _fallback.dispose();
    }
    await _chunkController.close();
    await _errorController.close();
  }
}
