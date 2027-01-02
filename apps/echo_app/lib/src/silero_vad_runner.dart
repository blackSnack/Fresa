import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:flutter/services.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// Bundled asset path for the offline Silero VAD ONNX model (~644 KB).
const String kSileroVadAssetPath = 'assets/models/silero_vad.onnx';

/// Required frame window size (512 samples = 32 ms at 16 kHz) for Silero VAD.
/// Feeding oversized chunks directly into `sherpa_onnx` overflows its internal
/// circular buffer and collapses fine speech spans into multi-minute blobs.
const int kSileroVadWindowSize = 512;

/// Pure-Dart PCM16 little-endian stream adapter that guarantees every call to
/// [onWindow] receives an exact [windowSize]-sample normalized `Float32List`.
final class SileroVadWindowStepper {
  SileroVadWindowStepper({
    this.windowSize = kSileroVadWindowSize,
    required void Function(Float32List window) onWindow,
  })  : _onWindow = onWindow,
        _windowBuf = Float32List(windowSize);

  final int windowSize;
  final void Function(Float32List window) _onWindow;
  final Float32List _windowBuf;
  int _filled = 0;

  /// Accepts an arbitrary little-endian PCM16 byte slice and emits one
  /// [windowSize]-sample frame each time the window fills.
  void acceptPcm16Bytes(Uint8List rawBytes, [int? byteLength]) {
    final len = math.min<int>(rawBytes.length, byteLength ?? rawBytes.length);
    final usableBytes = len & ~1;
    if (usableBytes <= 0) return;
    final sampleCount = usableBytes ~/ 2;
    final bd = ByteData.sublistView(rawBytes, 0, usableBytes);

    for (var i = 0; i < sampleCount; i++) {
      _windowBuf[_filled++] = bd.getInt16(i * 2, Endian.little) / 32768.0;
      if (_filled == windowSize) {
        _onWindow(_windowBuf);
        _filled = 0;
      }
    }
  }

  /// Zero-pads and flushes any remaining partial tail (`< windowSize` samples)
  /// at end-of-stream so boundary speech is not dropped.
  void flushRemainder() {
    if (_filled <= 0) return;
    for (var i = _filled; i < windowSize; i++) {
      _windowBuf[i] = 0.0;
    }
    _onWindow(_windowBuf);
    _filled = 0;
  }
}

/// Minimum audio duration (in seconds) before parallel time-sharded Silero VAD
/// activates. Short clips run in a single isolate to avoid spawn overhead.
const int _kMinShardDurationSeconds = 90;

/// Lead-in overlap (in seconds) fed before each non-first shard's core window so
/// Silero VAD's recurrent state warms up cleanly across shard boundaries.
const double _kShardLeadOverlapSeconds = 2.0;

/// Tail overlap (in seconds) fed after each non-last shard's core window so
/// boundary speech segments are not prematurely flushed.
const double _kShardTailOverlapSeconds = 0.5;

/// Process-local verified byte lengths for materialized `silero_vad.onnx` files
/// so repeated alignments skip `rootBundle.load` without ever trusting a
/// truncated or stale on-disk file.
final Map<String, int> _verifiedModelLengths = <String, int>{};

/// Immutable sample-range descriptor for one Silero VAD worker shard.
final class SileroVadShard {
  const SileroVadShard({
    required this.readStartSample,
    required this.readEndSample,
    required this.coreStartSample,
    required this.coreEndSample,
  });

  final int readStartSample;
  final int readEndSample;
  final int coreStartSample;
  final int coreEndSample;
}

/// Plans non-overlapping core sample ranges with warm-up overlaps for parallel
/// Silero VAD execution over a PCM16 mono stream.
List<SileroVadShard> planSileroVadShards({
  required int totalSamples,
  required int sampleRate,
  int? maxShards,
}) {
  if (totalSamples <= 0 || sampleRate <= 0) {
    return const <SileroVadShard>[];
  }
  final totalSeconds = totalSamples / sampleRate;
  final defaultMax = math.min<int>(
    6,
    math.max<int>(1, Platform.numberOfProcessors ~/ 2),
  );
  final cappedMax = math.max<int>(1, maxShards ?? defaultMax);
  if (cappedMax <= 1 || totalSeconds < _kMinShardDurationSeconds) {
    return <SileroVadShard>[
      SileroVadShard(
        readStartSample: 0,
        readEndSample: totalSamples,
        coreStartSample: 0,
        coreEndSample: totalSamples,
      ),
    ];
  }

  final shardCount = math.min<int>(
    cappedMax,
    math.max<int>(2, totalSeconds ~/ 45),
  );
  final leadSamples = (sampleRate * _kShardLeadOverlapSeconds).round();
  final tailSamples = (sampleRate * _kShardTailOverlapSeconds).round();
  final shards = <SileroVadShard>[];

  for (var i = 0; i < shardCount; i++) {
    final coreStart = (totalSamples * i) ~/ shardCount;
    final coreEnd = (totalSamples * (i + 1)) ~/ shardCount;
    final readStart = i == 0 ? 0 : math.max<int>(0, coreStart - leadSamples);
    final readEnd = i == shardCount - 1
        ? totalSamples
        : math.min<int>(totalSamples, coreEnd + tailSamples);
    shards.add(
      SileroVadShard(
        readStartSample: readStart,
        readEndSample: readEnd,
        coreStartSample: coreStart,
        coreEndSample: coreEnd,
      ),
    );
  }
  return shards;
}

/// Sorts and merges speech spans produced by parallel Silero VAD shards.
///
/// Overlapping spans are always coalesced. Small gaps (<= [boundaryMergeGapMs])
/// are merged ONLY when they straddle one of [boundaryMs] so interior VAD
/// silence semantics remain identical to single-shard execution.
List<AudioSpeechSpan> mergeSileroVadShardSpans(
  List<AudioSpeechSpan> spans, {
  List<int> boundaryMs = const <int>[],
  int boundaryMergeGapMs = 100,
}) {
  if (spans.length <= 1) return List<AudioSpeechSpan>.of(spans);
  final sorted = List<AudioSpeechSpan>.of(spans)
    ..sort((a, b) {
      final c = a.startMs.compareTo(b.startMs);
      return c != 0 ? c : a.endMs.compareTo(b.endMs);
    });
  final merged = <AudioSpeechSpan>[sorted.first];
  for (var i = 1; i < sorted.length; i++) {
    final next = sorted[i];
    final prev = merged.last;
    final overlaps = next.startMs <= prev.endMs;
    final straddlesBoundary = !overlaps &&
        (next.startMs - prev.endMs) <= boundaryMergeGapMs &&
        boundaryMs.any((b) => prev.endMs <= b && next.startMs >= b);
    if (overlaps || straddlesBoundary) {
      merged[merged.length - 1] = AudioSpeechSpan(
        startMs: prev.startMs,
        endMs: math.max<int>(prev.endMs, next.endMs),
      );
    } else {
      merged.add(next);
    }
  }
  return merged;
}

/// Materializes the bundled offline `silero_vad.onnx` model into
/// [modelCacheDir] once so native `sherpa_onnx` FFI can load it by path with
/// zero network access.
Future<File> ensureSileroVadModelFile({
  required Directory modelCacheDir,
  Future<Uint8List> Function(String assetPath)? assetLoader,
}) async {
  if (!modelCacheDir.existsSync()) {
    modelCacheDir.createSync(recursive: true);
  }
  final modelFile = File(
    '${modelCacheDir.path}${Platform.pathSeparator}silero_vad.onnx',
  );
  final verifiedLen = _verifiedModelLengths[modelFile.path];
  if (verifiedLen != null &&
      modelFile.existsSync() &&
      modelFile.lengthSync() == verifiedLen) {
    return modelFile;
  }

  final load = assetLoader ??
      (String path) async {
        final data = await rootBundle.load(path);
        return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      };
  final bytes = await load(kSileroVadAssetPath);
  if (!modelFile.existsSync() || modelFile.lengthSync() != bytes.length) {
    final tmpFile = File(
      '${modelFile.path}.tmp_${DateTime.now().microsecondsSinceEpoch}',
    );
    await tmpFile.writeAsBytes(bytes, flush: true);
    if (modelFile.existsSync()) {
      modelFile.deleteSync();
    }
    tmpFile.renameSync(modelFile.path);
  }
  _verifiedModelLengths[modelFile.path] = bytes.length;
  return modelFile;
}

/// Per-shard Silero VAD native stage breakdown (ms) for diagnostics.
typedef SileroVadStageTimings = ({
  int initMs,
  int createMs,
  int inferMs,
  int freeMs,
});

/// Runs offline Silero VAD over a raw 16-bit signed little-endian mono PCM file
/// inside one or more background [Isolate]s, streaming chunks so memory stays
/// tiny even for multi-hour movies while supporting cooperative cancellation.
Future<AudioSpeechEnvelope> runSileroVadOnPcm16File({
  required String pcmPath,
  required String modelPath,
  bool isWindows = false,
  int sampleRate = 16000,
  int frameMs = 100,
  double threshold = 0.50,
  CancelToken? cancelToken,
  int? maxShards,
  int? numThreadsOverride,
  void Function(SileroVadStageTimings timings)? onStageTimings,
}) async {
  if (cancelToken?.isCancelled ?? false) {
    return AudioSpeechEnvelope(frameMs: frameMs, levels: Uint8List(0));
  }
  final file = File(pcmPath);
  if (!file.existsSync()) {
    return AudioSpeechEnvelope(frameMs: frameMs, levels: Uint8List(0));
  }
  final totalBytes = file.lengthSync();
  final totalSamples = totalBytes ~/ 2;
  if (totalSamples <= 0) {
    return AudioSpeechEnvelope(frameMs: frameMs, levels: Uint8List(0));
  }

  final shards = planSileroVadShards(
    totalSamples: totalSamples,
    sampleRate: sampleRate,
    maxShards: maxShards,
  );
  if (shards.isEmpty) {
    return AudioSpeechEnvelope(frameMs: frameMs, levels: Uint8List(0));
  }

  final cancelSentinel = cancelToken == null
      ? null
      : File('$pcmPath.cancel_${DateTime.now().microsecondsSinceEpoch}');
  void onCancel() {
    if (cancelSentinel == null) return;
    try {
      if (!cancelSentinel.existsSync()) {
        cancelSentinel.createSync();
      }
    } catch (_) {}
  }

  if (cancelToken != null) {
    cancelToken.addListener(onCancel);
  }

  // Silero VAD runs on tiny 512-sample (32 ms) frames where extra ORT threads
  // add barrier overhead and contend with pipelined libmpv decoding; benchmarked
  // exact span equivalence with numThreads = 1 (#263).
  final numThreads = numThreadsOverride ?? 1;
  try {
    final shardResults =
        await Future.wait<({List<AudioSpeechSpan> spans, SileroVadStageTimings timings})>(
      shards.map(
        (shard) =>
            Isolate.run<({List<AudioSpeechSpan> spans, SileroVadStageTimings timings})>(
          () => _executeSileroVadShardSync(
            pcmPath: pcmPath,
            modelPath: modelPath,
            isWindows: isWindows,
            sampleRate: sampleRate,
            threshold: threshold,
            numThreads: numThreads,
            shard: shard,
            cancelSentinelPath: cancelSentinel?.path,
          ),
        ),
      ),
    );
    if (onStageTimings != null && shardResults.isNotEmpty) {
      var initMax = 0;
      var createMax = 0;
      var inferMax = 0;
      var freeMax = 0;
      for (final r in shardResults) {
        if (r.timings.initMs > initMax) initMax = r.timings.initMs;
        if (r.timings.createMs > createMax) createMax = r.timings.createMs;
        if (r.timings.inferMs > inferMax) inferMax = r.timings.inferMs;
        if (r.timings.freeMs > freeMax) freeMax = r.timings.freeMs;
      }
      onStageTimings((
        initMs: initMax,
        createMs: createMax,
        inferMs: inferMax,
        freeMs: freeMax,
      ));
    }
    final shardSpanLists = shardResults.map((r) => r.spans).toList(growable: false);
    if (cancelToken?.isCancelled ?? false) {
      return AudioSpeechEnvelope(frameMs: frameMs, levels: Uint8List(0));
    }

    final List<AudioSpeechSpan> mergedSpans;
    if (shards.length == 1) {
      mergedSpans = shardSpanLists.first;
    } else {
      final boundaryMs = <int>[
        for (var i = 1; i < shards.length; i++)
          (shards[i].coreStartSample * 1000) ~/ sampleRate,
      ];
      final allSpans = <AudioSpeechSpan>[
        for (final list in shardSpanLists) ...list,
      ];
      mergedSpans = mergeSileroVadShardSpans(
        allSpans,
        boundaryMs: boundaryMs,
      );
    }
    final durationMs = (totalSamples * 1000) ~/ sampleRate;
    return AudioSpeechEnvelope.fromSpeechSpans(
      mergedSpans,
      durationMs: durationMs,
      frameMs: frameMs,
      isNeuralVad: true,
    );
  } finally {
    if (cancelToken != null) {
      cancelToken.removeListener(onCancel);
    }
    if (cancelSentinel != null) {
      try {
        if (cancelSentinel.existsSync()) {
          cancelSentinel.deleteSync();
        }
      } catch (_) {}
    }
  }
}

({List<AudioSpeechSpan> spans, SileroVadStageTimings timings}) _executeSileroVadShardSync({
  required String pcmPath,
  required String modelPath,
  required bool isWindows,
  required int sampleRate,
  required double threshold,
  required int numThreads,
  required SileroVadShard shard,
  String? cancelSentinelPath,
}) {
  const zeroTimings = (initMs: 0, createMs: 0, inferMs: 0, freeMs: 0);
  final file = File(pcmPath);
  if (!file.existsSync() || shard.readEndSample <= shard.readStartSample) {
    return (spans: const <AudioSpeechSpan>[], timings: zeroTimings);
  }
  final cancelFile =
      cancelSentinelPath == null ? null : File(cancelSentinelPath);
  if (cancelFile != null && cancelFile.existsSync()) {
    return (spans: const <AudioSpeechSpan>[], timings: zeroTimings);
  }

  final initSw = Stopwatch()..start();
  if (isWindows) {
    // Preload the bundled onnxruntime.dll (1.28.2) from the executable folder
    // before sherpa-onnx-c-api.dll loads so Windows 11's older
    // System32\onnxruntime.dll (1.17.x) cannot hijack DLL resolution.
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final ortDll = File('$exeDir${Platform.pathSeparator}onnxruntime.dll');
    if (ortDll.existsSync()) {
      DynamicLibrary.open(ortDll.path);
    }
  }
  sherpa.initBindings();
  initSw.stop();
  const windowSize = kSileroVadWindowSize;
  final createSw = Stopwatch()..start();
  final config = sherpa.VadModelConfig(
    sileroVad: sherpa.SileroVadModelConfig(
      model: modelPath,
      threshold: threshold,
      minSilenceDuration: 0.15,
      minSpeechDuration: 0.12,
      windowSize: windowSize,
      maxSpeechDuration: 8.0,
    ),
    sampleRate: sampleRate,
    numThreads: numThreads,
    provider: 'cpu',
    debug: false,
  );

  final vad = sherpa.VoiceActivityDetector(
    config: config,
    bufferSizeInSeconds: 60.0,
  );
  createSw.stop();
  final spans = <AudioSpeechSpan>[];
  final coreStartMs = (shard.coreStartSample * 1000) ~/ sampleRate;
  final coreEndMs = (shard.coreEndSample * 1000) ~/ sampleRate;

  void drainSegments() {
    while (!vad.isEmpty()) {
      final seg = vad.front();
      vad.pop();
      if (seg.samples.isEmpty) continue;
      final globalStartSample = shard.readStartSample + seg.start;
      final globalEndSample = globalStartSample + seg.samples.length;
      final rawStartMs = (globalStartSample * 1000) ~/ sampleRate;
      final rawEndMs = (globalEndSample * 1000) ~/ sampleRate;
      final clippedStart = math.max<int>(rawStartMs, coreStartMs);
      final clippedEnd = math.min<int>(rawEndMs, coreEndMs);
      if (clippedEnd > clippedStart) {
        spans.add(AudioSpeechSpan(startMs: clippedStart, endMs: clippedEnd));
      }
    }
  }

  final inferSw = Stopwatch()..start();
  var freeMs = 0;
  final raf = file.openSync(mode: FileMode.read);
  try {
    raf.setPositionSync(shard.readStartSample * 2);
    const readChunkSamples = windowSize * 32; // 16384 samples (~1.024s I/O read)
    final rawBuf = Uint8List(readChunkSamples * 2);
    final stepper = SileroVadWindowStepper(
      windowSize: windowSize,
      onWindow: (Float32List frame) {
        vad.acceptWaveform(frame);
        drainSegments();
      },
    );
    var remainingSamples = shard.readEndSample - shard.readStartSample;

    while (remainingSamples > 0) {
      if (cancelFile != null && cancelFile.existsSync()) {
        return (
          spans: const <AudioSpeechSpan>[],
          timings: (
            initMs: initSw.elapsedMilliseconds,
            createMs: createSw.elapsedMilliseconds,
            inferMs: inferSw.elapsedMilliseconds,
            freeMs: freeMs,
          ),
        );
      }
      final toReadSamples = math.min<int>(readChunkSamples, remainingSamples);
      final bytesRead = raf.readIntoSync(rawBuf, 0, toReadSamples * 2);
      if (bytesRead <= 1) break;
      final usableBytes = bytesRead & ~1;
      remainingSamples -= usableBytes ~/ 2;
      stepper.acceptPcm16Bytes(rawBuf, usableBytes);
    }

    stepper.flushRemainder();
    vad.flush();
    drainSegments();
    inferSw.stop();
  } finally {
    raf.closeSync();
    final freeSw = Stopwatch()..start();
    vad.free();
    freeSw.stop();
    freeMs = freeSw.elapsedMilliseconds;
  }

  return (
    spans: spans,
    timings: (
      initMs: initSw.elapsedMilliseconds,
      createMs: createSw.elapsedMilliseconds,
      inferMs: inferSw.elapsedMilliseconds,
      freeMs: freeMs,
    ),
  );
}

/// Process-wide one-time cold-initialization gate so concurrent sparse workers
/// never collide on first-load `dyld` / ONNX Runtime `Ort::Env` setup (#263).
Future<void>? _coldSherpaInitInFlight;
bool _sherpaRuntimeWarmed = false;

/// Long-lived background-Isolate Silero VAD worker that initializes
/// `sherpa_onnx` and builds `VoiceActivityDetector` once, then reuses it via
/// `vad.clear()` + `vad.reset()` across sparse probe windows (#263).
final class SileroVadWorkerSession {
  SileroVadWorkerSession._({
    required Isolate isolate,
    required SendPort commandPort,
    required int sampleRate,
    required int openInitMs,
    required int openCreateMs,
  })  : _isolate = isolate,
        _commandPort = commandPort,
        _sampleRate = sampleRate,
        _openInitMs = openInitMs,
        _openCreateMs = openCreateMs;

  final Isolate _isolate;
  final SendPort _commandPort;
  final int _sampleRate;
  final int _openInitMs;
  final int _openCreateMs;
  bool _reportedOpenTimings = false;
  bool _closed = false;

  static Future<SileroVadWorkerSession> open({
    required String modelPath,
    bool isWindows = false,
    int sampleRate = 16000,
    double threshold = 0.50,
    int? numThreadsOverride,
  }) async {
    while (!_sherpaRuntimeWarmed && _coldSherpaInitInFlight != null) {
      try {
        await _coldSherpaInitInFlight;
      } catch (_) {}
    }

    Completer<void>? coldGate;
    if (!_sherpaRuntimeWarmed) {
      coldGate = Completer<void>();
      _coldSherpaInitInFlight = coldGate.future;
    }

    try {
      final session = await _spawnWorker(
        modelPath: modelPath,
        isWindows: isWindows,
        sampleRate: sampleRate,
        threshold: threshold,
        numThreads: numThreadsOverride ?? 1,
      );
      _sherpaRuntimeWarmed = true;
      return session;
    } finally {
      if (coldGate != null) {
        if (!coldGate.isCompleted) {
          coldGate.complete();
        }
        if (identical(_coldSherpaInitInFlight, coldGate.future)) {
          _coldSherpaInitInFlight = null;
        }
      }
    }
  }

  static Future<SileroVadWorkerSession> _spawnWorker({
    required String modelPath,
    required bool isWindows,
    required int sampleRate,
    required double threshold,
    required int numThreads,
  }) async {
    final handshake = ReceivePort();
    Isolate? isolate;
    try {
      isolate = await Isolate.spawn<Map<String, Object?>>(
        _sileroVadWorkerMain,
        <String, Object?>{
          'replyPort': handshake.sendPort,
          'modelPath': modelPath,
          'isWindows': isWindows,
          'sampleRate': sampleRate,
          'threshold': threshold,
          'numThreads': numThreads,
        },
        debugName: 'echo_silero_vad_worker',
      );
      final first = await handshake.first;
      handshake.close();
      final msg = first as Map<Object?, Object?>;
      final error = msg['error'] as String?;
      if (error != null) {
        isolate.kill(priority: Isolate.immediate);
        throw StateError(error);
      }
      return SileroVadWorkerSession._(
        isolate: isolate,
        commandPort: msg['commandPort']! as SendPort,
        sampleRate: sampleRate,
        openInitMs: (msg['initMs'] as num?)?.toInt() ?? 0,
        openCreateMs: (msg['createMs'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      handshake.close();
      isolate?.kill(priority: Isolate.immediate);
      rethrow;
    }
  }

  Future<AudioSpeechEnvelope> runOnPcm16File({
    required String pcmPath,
    int frameMs = 100,
    CancelToken? cancelToken,
    void Function(SileroVadStageTimings timings)? onStageTimings,
  }) async {
    if (_closed) {
      throw StateError('SileroVadWorkerSession is closed');
    }
    if (cancelToken?.isCancelled ?? false) {
      return AudioSpeechEnvelope(frameMs: frameMs, levels: Uint8List(0));
    }
    final file = File(pcmPath);
    if (!file.existsSync()) {
      return AudioSpeechEnvelope(frameMs: frameMs, levels: Uint8List(0));
    }
    final totalBytes = file.lengthSync();
    final totalSamples = totalBytes ~/ 2;
    if (totalSamples <= 0) {
      return AudioSpeechEnvelope(frameMs: frameMs, levels: Uint8List(0));
    }

    final cancelSentinel = cancelToken == null
        ? null
        : File('$pcmPath.cancel_${DateTime.now().microsecondsSinceEpoch}');
    void onCancel() {
      if (cancelSentinel == null) return;
      try {
        if (!cancelSentinel.existsSync()) {
          cancelSentinel.createSync();
        }
      } catch (_) {}
    }

    if (cancelToken != null) {
      cancelToken.addListener(onCancel);
    }

    final replyPort = ReceivePort();
    try {
      _commandPort.send(<String, Object?>{
        'cmd': 'run',
        'replyPort': replyPort.sendPort,
        'pcmPath': pcmPath,
        'totalSamples': totalSamples,
        'cancelSentinelPath': cancelSentinel?.path,
      });
      final raw = await replyPort.first;
      final msg = raw as Map<Object?, Object?>;
      final err = msg['error'] as String?;
      if (err != null) {
        throw StateError(err);
      }
      final inferMs = (msg['inferMs'] as num?)?.toInt() ?? 0;
      final reportedInitMs = _reportedOpenTimings ? 0 : _openInitMs;
      final reportedCreateMs = _reportedOpenTimings ? 0 : _openCreateMs;
      _reportedOpenTimings = true;
      onStageTimings?.call((
        initMs: reportedInitMs,
        createMs: reportedCreateMs,
        inferMs: inferMs,
        freeMs: 0,
      ));
      if (cancelToken?.isCancelled ?? false) {
        return AudioSpeechEnvelope(frameMs: frameMs, levels: Uint8List(0));
      }
      final flatSpans = (msg['spans'] as List<Object?>?) ?? const <Object?>[];
      final spans = <AudioSpeechSpan>[
        for (var i = 0; i + 1 < flatSpans.length; i += 2)
          AudioSpeechSpan(
            startMs: (flatSpans[i]! as num).toInt(),
            endMs: (flatSpans[i + 1]! as num).toInt(),
          ),
      ];
      final durationMs = (totalSamples * 1000) ~/ _sampleRate;
      return AudioSpeechEnvelope.fromSpeechSpans(
        spans,
        durationMs: durationMs,
        frameMs: frameMs,
        isNeuralVad: true,
      );
    } finally {
      replyPort.close();
      if (cancelToken != null) {
        cancelToken.removeListener(onCancel);
      }
      if (cancelSentinel != null) {
        try {
          if (cancelSentinel.existsSync()) {
            cancelSentinel.deleteSync();
          }
        } catch (_) {}
      }
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final replyPort = ReceivePort();
    try {
      _commandPort.send(<String, Object?>{
        'cmd': 'close',
        'replyPort': replyPort.sendPort,
      });
      await replyPort.first.timeout(const Duration(seconds: 3));
    } catch (_) {
      _isolate.kill(priority: Isolate.immediate);
    } finally {
      replyPort.close();
    }
  }
}

void _sileroVadWorkerMain(Map<String, Object?> initArgs) {
  final replyPort = initArgs['replyPort']! as SendPort;
  final modelPath = initArgs['modelPath']! as String;
  final isWindows = (initArgs['isWindows'] as bool?) ?? false;
  final sampleRate = (initArgs['sampleRate'] as num?)?.toInt() ?? 16000;
  final threshold = (initArgs['threshold'] as num?)?.toDouble() ?? 0.50;
  final numThreads = (initArgs['numThreads'] as num?)?.toInt() ?? 1;

  sherpa.VoiceActivityDetector? vad;
  final commandPort = ReceivePort();
  try {
    final initSw = Stopwatch()..start();
    if (isWindows) {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final ortDll = File('$exeDir${Platform.pathSeparator}onnxruntime.dll');
      if (ortDll.existsSync()) {
        DynamicLibrary.open(ortDll.path);
      }
    }
    sherpa.initBindings();
    initSw.stop();

    const windowSize = kSileroVadWindowSize;
    final createSw = Stopwatch()..start();
    final config = sherpa.VadModelConfig(
      sileroVad: sherpa.SileroVadModelConfig(
        model: modelPath,
        threshold: threshold,
        minSilenceDuration: 0.15,
        minSpeechDuration: 0.12,
        windowSize: windowSize,
        maxSpeechDuration: 8.0,
      ),
      sampleRate: sampleRate,
      numThreads: numThreads,
      provider: 'cpu',
      debug: false,
    );
    vad = sherpa.VoiceActivityDetector(
      config: config,
      bufferSizeInSeconds: 60.0,
    );
    createSw.stop();

    replyPort.send(<String, Object?>{
      'commandPort': commandPort.sendPort,
      'initMs': initSw.elapsedMilliseconds,
      'createMs': createSw.elapsedMilliseconds,
    });

    var runCount = 0;
    commandPort.listen((Object? raw) {
      final msg = raw as Map<Object?, Object?>;
      final cmd = msg['cmd'] as String?;
      final reqReply = msg['replyPort']! as SendPort;
      if (cmd == 'close') {
        try {
          vad?.free();
          vad = null;
        } finally {
          commandPort.close();
          reqReply.send(true);
        }
        return;
      }
      if (cmd != 'run') {
        reqReply.send(<String, Object?>{'error': 'Unknown command: $cmd'});
        return;
      }
      try {
        final activeVad = vad!;
        if (runCount > 0) {
          activeVad.clear();
          activeVad.reset();
        }
        runCount++;

        final pcmPath = msg['pcmPath']! as String;
        final totalSamples = (msg['totalSamples'] as num).toInt();
        final cancelSentinelPath = msg['cancelSentinelPath'] as String?;
        final file = File(pcmPath);
        if (!file.existsSync() || totalSamples <= 0) {
          reqReply.send(<String, Object?>{
            'spans': const <int>[],
            'inferMs': 0,
          });
          return;
        }
        final cancelFile =
            cancelSentinelPath == null ? null : File(cancelSentinelPath);
        if (cancelFile != null && cancelFile.existsSync()) {
          reqReply.send(<String, Object?>{
            'spans': const <int>[],
            'inferMs': 0,
          });
          return;
        }

        final flatSpans = <int>[];
        void drainSegments() {
          while (!activeVad.isEmpty()) {
            final seg = activeVad.front();
            activeVad.pop();
            if (seg.samples.isEmpty) continue;
            final startMs = (seg.start * 1000) ~/ sampleRate;
            final endMs = ((seg.start + seg.samples.length) * 1000) ~/ sampleRate;
            if (endMs > startMs) {
              flatSpans
                ..add(startMs)
                ..add(endMs);
            }
          }
        }

        final inferSw = Stopwatch()..start();
        final raf = file.openSync(mode: FileMode.read);
        try {
          const readChunkSamples = kSileroVadWindowSize * 32;
          final rawBuf = Uint8List(readChunkSamples * 2);
          final stepper = SileroVadWindowStepper(
            windowSize: kSileroVadWindowSize,
            onWindow: (Float32List frame) {
              activeVad.acceptWaveform(frame);
              drainSegments();
            },
          );
          var remainingSamples = totalSamples;
          while (remainingSamples > 0) {
            if (cancelFile != null && cancelFile.existsSync()) {
              reqReply.send(<String, Object?>{
                'spans': const <int>[],
                'inferMs': inferSw.elapsedMilliseconds,
              });
              return;
            }
            final toReadSamples = math.min<int>(readChunkSamples, remainingSamples);
            final bytesRead = raf.readIntoSync(rawBuf, 0, toReadSamples * 2);
            if (bytesRead <= 1) break;
            final usableBytes = bytesRead & ~1;
            remainingSamples -= usableBytes ~/ 2;
            stepper.acceptPcm16Bytes(rawBuf, usableBytes);
          }
          stepper.flushRemainder();
          activeVad.flush();
          drainSegments();
          inferSw.stop();
        } finally {
          raf.closeSync();
        }

        reqReply.send(<String, Object?>{
          'spans': flatSpans,
          'inferMs': inferSw.elapsedMilliseconds,
        });
      } catch (e) {
        reqReply.send(<String, Object?>{'error': '$e'});
      }
    });
  } catch (e) {
    commandPort.close();
    vad?.free();
    replyPort.send(<String, Object?>{'error': '$e'});
  }
}
