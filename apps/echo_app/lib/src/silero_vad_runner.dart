import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:flutter/services.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// Bundled asset path for the offline Silero VAD ONNX model (~644 KB).
const String kSileroVadAssetPath = 'assets/models/silero_vad.onnx';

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
  final load = assetLoader ??
      (String path) async {
        final data = await rootBundle.load(path);
        return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      };
  final bytes = await load(kSileroVadAssetPath);
  if (!modelFile.existsSync() || modelFile.lengthSync() != bytes.length) {
    await modelFile.writeAsBytes(bytes, flush: true);
  }
  return modelFile;
}

/// Runs offline Silero VAD over a raw 16-bit signed little-endian mono PCM file
/// inside a background [Isolate], streaming chunks so memory stays tiny even for
/// multi-hour movies.
Future<AudioSpeechEnvelope> runSileroVadOnPcm16File({
  required String pcmPath,
  required String modelPath,
  bool isWindows = false,
  int sampleRate = 16000,
  int frameMs = 100,
  double threshold = 0.50,
}) {
  return Isolate.run<AudioSpeechEnvelope>(() {
    return _executeSileroVadSync(
      pcmPath: pcmPath,
      modelPath: modelPath,
      isWindows: isWindows,
      sampleRate: sampleRate,
      frameMs: frameMs,
      threshold: threshold,
    );
  });
}

AudioSpeechEnvelope _executeSileroVadSync({
  required String pcmPath,
  required String modelPath,
  required bool isWindows,
  required int sampleRate,
  required int frameMs,
  required double threshold,
}) {
  final file = File(pcmPath);
  if (!file.existsSync()) {
    return AudioSpeechEnvelope(frameMs: frameMs, levels: Uint8List(0));
  }
  final totalBytes = file.lengthSync();
  final totalSamples = totalBytes ~/ 2;
  if (totalSamples <= 0) {
    return AudioSpeechEnvelope(frameMs: frameMs, levels: Uint8List(0));
  }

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
  const windowSize = 512;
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
    numThreads: 2,
    provider: 'cpu',
    debug: false,
  );

  final vad = sherpa.VoiceActivityDetector(
    config: config,
    bufferSizeInSeconds: 60.0,
  );
  final spans = <AudioSpeechSpan>[];

  void drainSegments() {
    while (!vad.isEmpty()) {
      final seg = vad.front();
      vad.pop();
      if (seg.samples.isEmpty) continue;
      final startMs = (seg.start * 1000) ~/ sampleRate;
      final endMs = ((seg.start + seg.samples.length) * 1000) ~/ sampleRate;
      if (endMs > startMs) {
        spans.add(AudioSpeechSpan(startMs: startMs, endMs: endMs));
      }
    }
  }

  final raf = file.openSync(mode: FileMode.read);
  try {
    const chunkSamples = windowSize * 32; // 16384 samples (~1.024s)
    const chunkBytes = chunkSamples * 2;
    final rawBuf = Uint8List(chunkBytes);
    final windowBuf = Float32List(windowSize);

    while (true) {
      final bytesRead = raf.readIntoSync(rawBuf, 0, chunkBytes);
      if (bytesRead <= 1) break;
      final usableBytes = bytesRead & ~1;
      final sampleCount = usableBytes ~/ 2;
      final bd = ByteData.sublistView(rawBuf, 0, usableBytes);

      var idx = 0;
      while (idx + windowSize <= sampleCount) {
        for (var i = 0; i < windowSize; i++) {
          final s = bd.getInt16((idx + i) * 2, Endian.little);
          windowBuf[i] = s / 32768.0;
        }
        vad.acceptWaveform(windowBuf);
        drainSegments();
        idx += windowSize;
      }

      if (idx < sampleCount) {
        final rem = sampleCount - idx;
        final tail = Float32List(rem);
        for (var i = 0; i < rem; i++) {
          final s = bd.getInt16((idx + i) * 2, Endian.little);
          tail[i] = s / 32768.0;
        }
        vad.acceptWaveform(tail);
        drainSegments();
      }
    }

    vad.flush();
    drainSegments();
  } finally {
    raf.closeSync();
    vad.free();
  }

  final durationMs = (totalSamples * 1000) ~/ sampleRate;
  return AudioSpeechEnvelope.fromSpeechSpans(
    spans,
    durationMs: durationMs,
    frameMs: frameMs,
    isNeuralVad: true,
  );
}
