import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:flutter/services.dart';

/// Native `MethodChannel('app.echospeak/shadow_recorder')` live 16kHz PCM16
/// microphone recorder backed by Windows WASAPI capture and iOS `AVAudioEngine`.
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
            isSupportedPlatformOverride ?? (Platform.isWindows || Platform.isIOS);

  final MethodChannel _channel;
  final ShadowAudioRecorder? _fallback;
  final Duration _pollInterval;
  final bool _supportsNative;

  final StreamController<Int16List> _chunkController =
      StreamController<Int16List>.broadcast();
  final List<int> _capturedSamples = <int>[];

  Timer? _pollTimer;
  bool _recording = false;
  bool _polling = false;
  bool _disposed = false;
  int _sampleRateHz = 16000;

  @override
  Stream<Int16List> get pcmChunkStream => _chunkController.stream;

  @override
  bool get isRecording => _recording;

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
    } on MissingPluginException {
      // Ignore transient teardown errors.
    } on PlatformException {
      // Ignore transient poll errors while stopping.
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
          code: EchoErrorCode.unknown,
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
          code: EchoErrorCode.unknown,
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
  Future<void> dispose() async {
    _disposed = true;
    _pollTimer?.cancel();
    _pollTimer = null;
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
  }
}
