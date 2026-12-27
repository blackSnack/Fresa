import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/silero_vad_runner.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Silero VAD sharding, merging, caching & cancellation (#230)', () {
    test('planSileroVadShards uses 1 shard for short audio and multiple overlapping shards for long audio', () {
      const sr = 16000;
      // 30s -> 1 shard
      final shortShards = planSileroVadShards(
        totalSamples: 30 * sr,
        sampleRate: sr,
        maxShards: 4,
      );
      expect(shortShards, hasLength(1));
      expect(shortShards.first.readStartSample, 0);
      expect(shortShards.first.readEndSample, 30 * sr);
      expect(shortShards.first.coreStartSample, 0);
      expect(shortShards.first.coreEndSample, 30 * sr);

      // 45m -> 4 shards with warm-up overlap
      final longShards = planSileroVadShards(
        totalSamples: 45 * 60 * sr,
        sampleRate: sr,
        maxShards: 4,
      );
      expect(longShards, hasLength(4));
      expect(longShards.first.coreStartSample, 0);
      expect(longShards.last.coreEndSample, 45 * 60 * sr);
      for (var i = 1; i < longShards.length; i++) {
        expect(
          longShards[i].coreStartSample,
          longShards[i - 1].coreEndSample,
        );
        expect(
          longShards[i].readStartSample,
          lessThan(longShards[i].coreStartSample),
        );
      }
    });

    test('mergeSileroVadShardSpans merges only overlapping or boundary-straddling spans', () {
      final merged = mergeSileroVadShardSpans(
        <AudioSpeechSpan>[
          const AudioSpeechSpan(startMs: 1000, endMs: 3000),
          // Interior 80ms gap (no shard boundary at 3000..3080) must stay separate.
          const AudioSpeechSpan(startMs: 3080, endMs: 4000),
          // Boundary-straddling 80ms gap across 60000ms shard boundary must merge.
          const AudioSpeechSpan(startMs: 59960, endMs: 60000),
          const AudioSpeechSpan(startMs: 60040, endMs: 61500),
          // Overlapping spans always merge.
          const AudioSpeechSpan(startMs: 61400, endMs: 62000),
          const AudioSpeechSpan(startMs: 70000, endMs: 72000),
        ],
        boundaryMs: const <int>[60000],
      );
      expect(merged, hasLength(4));
      expect(merged[0].startMs, 1000);
      expect(merged[0].endMs, 3000);
      expect(merged[1].startMs, 3080);
      expect(merged[1].endMs, 4000);
      expect(merged[2].startMs, 59960);
      expect(merged[2].endMs, 62000);
      expect(merged[3].startMs, 70000);
      expect(merged[3].endMs, 72000);
    });

    test('ensureSileroVadModelFile refreshes truncated file and skips redundant loads once verified', () async {
      final dir = Directory.systemTemp.createTempSync('echo_vad_cache_test_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      // Seed a truncated >0-byte file to verify it is NOT blindly trusted.
      final preSeeded = File('${dir.path}${Platform.pathSeparator}silero_vad.onnx')
        ..writeAsBytesSync(const <int>[1, 2, 3]);

      var loads = 0;
      Future<Uint8List> loader(String _) async {
        loads++;
        return Uint8List.fromList(List<int>.filled(64, 7));
      }

      final f1 = await ensureSileroVadModelFile(
        modelCacheDir: dir,
        assetLoader: loader,
      );
      expect(f1.existsSync(), isTrue);
      expect(f1.lengthSync(), 64);
      expect(preSeeded.lengthSync(), 64);
      expect(loads, 1);

      // Second call hits process-verified length cache without reloading asset.
      final f2 = await ensureSileroVadModelFile(
        modelCacheDir: dir,
        assetLoader: loader,
      );
      expect(f2.path, f1.path);
      expect(loads, 1);
    });

    test('runSileroVadOnPcm16File returns empty envelope immediately when already cancelled', () async {
      final dir = Directory.systemTemp.createTempSync('echo_vad_cancel_test_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final pcm = File('${dir.path}${Platform.pathSeparator}dummy.pcm')
        ..writeAsBytesSync(Uint8List(32000));
      final token = CancelToken()..cancel('cancelled before start');
      final env = await runSileroVadOnPcm16File(
        pcmPath: pcm.path,
        modelPath: '${dir.path}${Platform.pathSeparator}missing.onnx',
        cancelToken: token,
      );
      expect(env.levels, isEmpty);
    });

    test('feedPcm16SamplesInFixedWindows always slices arbitrary streams into exact 512-sample frames (#275)', () {
      const windowSize = kSileroVadWindowSize;
      expect(windowSize, 512);

      // 16384 + 137 samples across uneven chunks -> must emit 32 full windows
      // + 1 zero-padded final window (33 calls total), NEVER exceeding 512!
      const totalSamples = windowSize * 32 + 137;
      final pcmBytes = Uint8List(totalSamples * 2);
      final bd = ByteData.sublistView(pcmBytes);
      for (var i = 0; i < totalSamples; i++) {
        bd.setInt16(i * 2, ((i % 251) - 125) * 100, Endian.little);
      }

      final emittedLengths = <int>[];
      var lastWindowTailNonZero = false;
      final stepper = SileroVadWindowStepper(
        windowSize: windowSize,
        onWindow: (Float32List frame) {
          emittedLengths.add(frame.length);
          if (emittedLengths.length == 33) {
            for (var i = 137; i < frame.length; i++) {
              if (frame[i] != 0.0) lastWindowTailNonZero = true;
            }
          }
        },
      );

      // Feed uneven chunks including a 16384-sample chunk (the old overflow trigger).
      stepper.acceptPcm16Bytes(pcmBytes.sublist(0, windowSize * 32 * 2));
      expect(emittedLengths, hasLength(32));
      stepper.acceptPcm16Bytes(pcmBytes.sublist(windowSize * 32 * 2));
      expect(emittedLengths, hasLength(32));
      stepper.flushRemainder();
      expect(emittedLengths, hasLength(33));
      expect(emittedLengths.every((len) => len == windowSize), isTrue);
      expect(lastWindowTailNonZero, isFalse);
    });
  });
}
