import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:echo_app/src/dictation_sfx_player.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _WaveOutGetNumDevsNative = Uint32 Function();
typedef _WaveOutGetNumDevsDart = int Function();

/// Hosted CI runners expose no audio endpoint, so `waveOutOpen` returns rc=2.
/// Probe the mapper before asserting real-device behavior instead of failing.
bool _hasWaveOutAudioDevice() {
  if (!Platform.isWindows) return false;
  try {
    final winmm = DynamicLibrary.open('winmm.dll');
    final getNumDevs =
        winmm.lookupFunction<_WaveOutGetNumDevsNative, _WaveOutGetNumDevsDart>(
            'waveOutGetNumDevs');
    return getNumDevs() > 0;
  } catch (_) {
    return false;
  }
}

Uint8List _buildTestWav({
  required List<int> samples,
  int channels = 1,
  int sampleRate = 48000,
  int bitsPerSample = 16,
  int audioFormat = 1,
  bool includeJunkChunk = false,
}) {
  final bytesPerSample = bitsPerSample ~/ 8;
  final pcmByteLength = samples.length * bytesPerSample;
  final junkPayload = includeJunkChunk ? <int>[1, 2, 3, 4] : <int>[];
  final junkSize = includeJunkChunk ? 8 + junkPayload.length : 0;
  final totalSize = 12 + 24 + junkSize + 8 + pcmByteLength;
  final data = ByteData(totalSize);
  var offset = 0;

  void writeAscii(String s) {
    for (var i = 0; i < s.length; i++) {
      data.setUint8(offset++, s.codeUnitAt(i));
    }
  }

  writeAscii('RIFF');
  data.setUint32(offset, totalSize - 8, Endian.little);
  offset += 4;
  writeAscii('WAVE');

  writeAscii('fmt ');
  data.setUint32(offset, 16, Endian.little);
  offset += 4;
  data.setUint16(offset, audioFormat, Endian.little);
  offset += 2;
  data.setUint16(offset, channels, Endian.little);
  offset += 2;
  data.setUint32(offset, sampleRate, Endian.little);
  offset += 4;
  data.setUint32(
    offset,
    sampleRate * channels * bytesPerSample,
    Endian.little,
  );
  offset += 4;
  data.setUint16(offset, channels * bytesPerSample, Endian.little);
  offset += 2;
  data.setUint16(offset, bitsPerSample, Endian.little);
  offset += 2;

  if (includeJunkChunk) {
    writeAscii('JUNK');
    data.setUint32(offset, junkPayload.length, Endian.little);
    offset += 4;
    for (final b in junkPayload) {
      data.setUint8(offset++, b);
    }
  }

  writeAscii('data');
  data.setUint32(offset, pcmByteLength, Endian.little);
  offset += 4;
  for (final sample in samples) {
    if (bytesPerSample == 2) {
      data.setInt16(offset, sample, Endian.little);
      offset += 2;
    } else {
      data.setUint8(offset++, sample & 0xFF);
    }
  }

  return data.buffer.asUint8List();
}

final class _FakeLowLatencyBackend implements DictationSfxBackend {
  final List<({Pcm16WavData wav, Uint8List scaledPcm})> plays =
      <({Pcm16WavData wav, Uint8List scaledPcm})>[];
  bool shouldSucceed = true;
  bool shouldThrow = false;
  int disposeCalls = 0;

  @override
  bool playPcm16(Pcm16WavData wav, Uint8List scaledPcm) {
    if (shouldThrow) {
      throw StateError('device busy');
    }
    plays.add((wav: wav, scaledPcm: scaledPcm));
    return shouldSucceed;
  }

  @override
  void stop() {}

  @override
  void dispose() {
    disposeCalls++;
  }
}

void main() {
  group('Pcm16WavData.tryParse', () {
    test('parses standard 48kHz 16-bit mono PCM WAV', () {
      final wavBytes =
          _buildTestWav(samples: const <int>[0, 1000, -1000, 3276]);
      final parsed = Pcm16WavData.tryParse(wavBytes);
      expect(parsed, isNotNull);
      expect(parsed!.channels, 1);
      expect(parsed.sampleRate, 48000);
      expect(parsed.bitsPerSample, 16);
      expect(parsed.pcmBytes.length, 8);
    });

    test('skips extra JUNK chunk before data chunk', () {
      final wavBytes = _buildTestWav(
        samples: const <int>[500, -500],
        includeJunkChunk: true,
      );
      final parsed = Pcm16WavData.tryParse(wavBytes);
      expect(parsed, isNotNull);
      expect(parsed!.pcmBytes.length, 4);
      final bd = ByteData.sublistView(parsed.pcmBytes);
      expect(bd.getInt16(0, Endian.little), 500);
      expect(bd.getInt16(2, Endian.little), -500);
    });

    test('rejects invalid, compressed, or non-16-bit WAV buffers', () {
      expect(Pcm16WavData.tryParse(Uint8List(8)), isNull);
      expect(
        Pcm16WavData.tryParse(
          _buildTestWav(samples: const <int>[10, 20], audioFormat: 3),
        ),
        isNull,
      );
      expect(
        Pcm16WavData.tryParse(
          _buildTestWav(samples: const <int>[10, 20], bitsPerSample: 8),
        ),
        isNull,
      );
    });
  });

  group('scalePcm16Bytes', () {
    test('scales signed 16-bit samples accurately for 0%, 50%, and 100%', () {
      final wav = Pcm16WavData.tryParse(
        _buildTestWav(samples: const <int>[1000, -1000, 32767, -32768]),
      )!;

      final zero = ByteData.sublistView(scalePcm16Bytes(wav.pcmBytes, 0));
      expect(zero.getInt16(0, Endian.little), 0);
      expect(zero.getInt16(2, Endian.little), 0);

      final half = ByteData.sublistView(scalePcm16Bytes(wav.pcmBytes, 50));
      expect(half.getInt16(0, Endian.little), 500);
      expect(half.getInt16(2, Endian.little), -500);
      expect(half.getInt16(4, Endian.little), 16384);
      expect(half.getInt16(6, Endian.little), -16384);

      final full = ByteData.sublistView(scalePcm16Bytes(wav.pcmBytes, 100));
      expect(full.getInt16(0, Endian.little), 1000);
      expect(full.getInt16(2, Endian.little), -1000);
      expect(full.getInt16(4, Endian.little), 32767);
      expect(full.getInt16(6, Endian.little), -32768);
    });
  });

  group('DictationSfxPlayer', () {
    test('uses low-latency backend and caches parsed WAV without fallback',
        () async {
      final backend = _FakeLowLatencyBackend();
      var fallbackCalls = 0;
      final player = DictationSfxPlayer(
        backend: backend,
        fallbackPlayBytes: (bytes, volume) async {
          fallbackCalls++;
        },
      );
      addTearDown(player.dispose);

      final wav = _buildTestWav(samples: const <int>[1000, -2000]);
      await player.playWavBytes(wav, 50,
          cacheKey: 'assets/sfx/01/Key_01_Soft.wav');
      await player.playWavBytes(wav, 100,
          cacheKey: 'assets/sfx/01/Key_01_Soft.wav');

      expect(backend.plays, hasLength(2));
      expect(fallbackCalls, 0);
      expect(
        ByteData.sublistView(backend.plays[0].scaledPcm)
            .getInt16(0, Endian.little),
        500,
      );
      expect(
        ByteData.sublistView(backend.plays[1].scaledPcm)
            .getInt16(0, Endian.little),
        1000,
      );
    });

    test('falls back and logs error when native backend fails or throws',
        () async {
      final backend = _FakeLowLatencyBackend()..shouldSucceed = false;
      final fallbackVolumes = <int>[];
      final errors = <Object>[];
      final player = DictationSfxPlayer(
        backend: backend,
        fallbackPlayBytes: (bytes, volume) async {
          fallbackVolumes.add(volume);
        },
        onError: (err, _) => errors.add(err),
      );
      addTearDown(player.dispose);

      final wav = _buildTestWav(samples: const <int>[1000, -1000]);
      await player.playWavBytes(wav, 75);
      expect(fallbackVolumes, <int>[75]);

      backend.shouldThrow = true;
      await player.playWavBytes(wav, 60);
      expect(fallbackVolumes, <int>[75, 60]);
      expect(errors, hasLength(1));
    });

    test('ignores muted volume or empty buffers', () async {
      final backend = _FakeLowLatencyBackend();
      var fallbackCalls = 0;
      final player = DictationSfxPlayer(
        backend: backend,
        fallbackPlayBytes: (_, __) async => fallbackCalls++,
      );
      addTearDown(player.dispose);

      await player.playWavBytes(_buildTestWav(samples: const <int>[1000]), 0);
      await player.playWavBytes(Uint8List(0), 80);

      expect(backend.plays, isEmpty);
      expect(fallbackCalls, 0);
    });

    test(
        'real Windows winmm waveOut pool handles rapid silent writes and voice stealing',
        () async {
      if (!Platform.isWindows) return;
      if (!_hasWaveOutAudioDevice()) {
        markTestSkipped(
          'No Windows waveOut audio device on this runner; '
          'real-device pool coverage requires an audio endpoint.',
        );
        return;
      }
      var fallbackCalls = 0;
      final errors = <Object>[];
      final player = DictationSfxPlayer(
        isWindows: Platform.isWindows,
        fallbackPlayBytes: (_, __) async => fallbackCalls++,
        onError: (err, _) => errors.add(err),
      );
      addTearDown(player.dispose);

      // 48 kHz 16-bit mono silence (~30ms) to exercise real Win64 waveOut ABI without noise.
      final silentWav = _buildTestWav(samples: List<int>.filled(1440, 0));
      for (var i = 0; i < 6; i++) {
        await player.playWavBytes(
          silentWav,
          80,
          cacheKey: 'silent_probe.wav',
        );
      }
      expect(errors, isEmpty);
      expect(fallbackCalls, 0);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await player.playWavBytes(silentWav, 80, cacheKey: 'silent_probe.wav');
      expect(fallbackCalls, 0);
    });
  });
}
