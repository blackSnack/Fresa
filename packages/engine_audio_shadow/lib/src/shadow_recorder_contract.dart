import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

import 'pcm_waveform_analyzer.dart';

/// Recorded user shadowing take bound to one cue with quantized PCM & waveform envelope.
final class RecordedTake {
  const RecordedTake({
    required this.cueIndex,
    required this.durationMs,
    required this.waveformBars,
    required this.pcm16Samples,
    this.sampleRateHz = 16000,
  });

  final int cueIndex;
  final int durationMs;
  final List<double> waveformBars;
  final Int16List pcm16Samples;
  final int sampleRateHz;
}

/// Abstract live PCM microphone recorder contract for shadowing studio.
abstract interface class ShadowAudioRecorder {
  Stream<Int16List> get pcmChunkStream;

  /// Emits explicit errors when active capture fails or the endpoint disconnects.
  Stream<EchoError> get errorStream;

  bool get isRecording;

  Future<Result<void, EchoError>> startRecording({
    String? inputDeviceId,
    CancelToken? cancelToken,
  });

  Future<Result<RecordedTake, EchoError>> stopRecording({
    required int cueIndex,
  });

  /// Immediately halts capture and clears buffered PCM without returning a take.
  Future<Result<void, EchoError>> abortRecording();

  Future<void> dispose();
}

/// Pure-Dart simulated recorder supporting both synthetic microphone capture and
/// deterministic PCM chunk injection in tests.
final class SimulatedShadowAudioRecorder implements ShadowAudioRecorder {
  SimulatedShadowAudioRecorder({
    this.sampleRateHz = 16000,
    this.emitSyntheticChunks = false,
    this.emitInitialBurst = false,
  });

  final int sampleRateHz;
  final bool emitSyntheticChunks;
  final bool emitInitialBurst;

  final StreamController<Int16List> _chunkController =
      StreamController<Int16List>.broadcast();
  final StreamController<EchoError> _errorController =
      StreamController<EchoError>.broadcast();
  final List<int> _capturedSamples = <int>[];

  Timer? _timer;
  bool _recording = false;
  int _phase = 0;

  @override
  Stream<Int16List> get pcmChunkStream => _chunkController.stream;

  @override
  Stream<EchoError> get errorStream => _errorController.stream;

  @override
  bool get isRecording => _recording;

  /// Injects a simulated capture failure or disconnect event in tests.
  void emitError(EchoError error) {
    _timer?.cancel();
    _timer = null;
    _recording = false;
    if (!_errorController.isClosed) {
      _errorController.add(error);
    }
  }

  /// Injects a real or test 16-bit PCM frame while recording is active.
  void pushTestPcmChunk(Int16List samples) {
    if (!_recording || _chunkController.isClosed) return;
    _capturedSamples.addAll(samples);
    _chunkController.add(samples);
  }

  Int16List _buildSyntheticChunk() {
    final chunk = Int16List(320);
    for (var i = 0; i < chunk.length; i++) {
      final env = 0.4 + 0.5 * math.sin((_phase + i) * 0.02).abs();
      chunk[i] = (math.sin((_phase + i) * 0.18) * 14000 * env).round();
    }
    _phase += chunk.length;
    return chunk;
  }

  Future<void> _emitBurstAsync() async {
    for (var k = 0; k < 8; k++) {
      await Future<void>.delayed(const Duration(milliseconds: 15));
      if (!_recording || _chunkController.isClosed) break;
      pushTestPcmChunk(_buildSyntheticChunk());
    }
  }

  @override
  Future<Result<void, EchoError>> startRecording({
    String? inputDeviceId,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '录音已取消'),
      );
    }
    _timer?.cancel();
    _capturedSamples.clear();
    _recording = true;
    _phase = 0;

    if (emitInitialBurst) {
      unawaited(_emitBurstAsync());
    } else if (emitSyntheticChunks) {
      _timer = Timer.periodic(const Duration(milliseconds: 50), (_) {
        if (!_recording) return;
        pushTestPcmChunk(_buildSyntheticChunk());
      });
    }

    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<RecordedTake, EchoError>> stopRecording({
    required int cueIndex,
  }) async {
    _timer?.cancel();
    _timer = null;
    _recording = false;

    final samples = Int16List.fromList(_capturedSamples);
    final durationMs =
        samples.isEmpty ? 0 : (samples.length * 1000) ~/ sampleRateHz;
    final bars = PcmWaveformMeter.downsampleEnvelope(samples, barCount: 32);

    return Ok<RecordedTake, EchoError>(
      RecordedTake(
        cueIndex: cueIndex,
        durationMs: durationMs,
        waveformBars: bars,
        pcm16Samples: samples,
        sampleRateHz: sampleRateHz,
      ),
    );
  }

  @override
  Future<Result<void, EchoError>> abortRecording() async {
    _timer?.cancel();
    _timer = null;
    _recording = false;
    _capturedSamples.clear();
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<void> dispose() async {
    _timer?.cancel();
    _timer = null;
    _recording = false;
    await _chunkController.close();
    await _errorController.close();
  }
}
