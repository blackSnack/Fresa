import 'dart:math' as math;
import 'dart:typed_data';

import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:test/test.dart';

Int16List _sineWave({
  required double amplitude,
  int sampleRateHz = 16000,
  int durationMs = 1000,
  double freqHz = 440.0,
  double dcOffset = 0.0,
}) {
  final count = (sampleRateHz * durationMs) ~/ 1000;
  final out = Int16List(count);
  for (var i = 0; i < count; i++) {
    final value =
        dcOffset + amplitude * math.sin(2 * math.pi * freqHz * i / sampleRateHz);
    out[i] = value.round().clamp(-32768, 32767);
  }
  return out;
}

void main() {
  group('PcmLoudnessNormalizer', () {
    test('quiet voice signal is boosted without clipping', () {
      final quiet = _sineWave(amplitude: 1600);
      final inputRms = PcmWaveformMeter.computeRms(quiet);

      final result = PcmLoudnessNormalizer.normalizeForPlayback(quiet);
      final outputRms = PcmWaveformMeter.computeRms(result.samples);
      final outputPeak = PcmWaveformMeter.computePeak(result.samples);

      expect(result.wasNormalized, isTrue);
      expect(result.appliedGainLinear, greaterThan(3.0));
      expect(result.appliedGainLinear, lessThanOrEqualTo(10.0));
      expect(outputRms, greaterThan(inputRms));
      expect(outputRms, greaterThanOrEqualTo(0.10));
      expect(outputPeak, lessThanOrEqualTo(0.99));
    });

    test('already loud signal is not over-amplified or clipped', () {
      final loud = _sineWave(amplitude: 29000);

      final result = PcmLoudnessNormalizer.normalizeForPlayback(loud);
      final outputPeak = PcmWaveformMeter.computePeak(result.samples);

      expect(result.appliedGainLinear, lessThanOrEqualTo(1.2));
      expect(outputPeak, lessThanOrEqualTo(0.99));
    });

    test('dead silence or ultra-low noise floor is left untouched', () {
      final hiss = _sineWave(amplitude: 50);

      final result = PcmLoudnessNormalizer.normalizeForPlayback(hiss);

      expect(result.wasNormalized, isFalse);
      expect(result.appliedGainLinear, equals(1.0));
      expect(result.samples, equals(hiss));
    });

    test('DC offset is removed before normalization', () {
      final biased = _sineWave(amplitude: 2000, dcOffset: 4000);

      final result = PcmLoudnessNormalizer.normalizeForPlayback(biased);
      final mean = result.samples.fold<double>(0.0, (sum, s) => sum + s) /
          result.samples.length;

      expect(mean.abs(), lessThan(80.0));
      expect(result.wasNormalized, isTrue);
    });
  });

  group('PcmWavEncoder silence padding', () {
    test('supports leading and trailing silence padding', () {
      final speech = Int16List.fromList(<int>[1000, -2000, 3000, -4000]);

      final wav = PcmWavEncoder.encodePcm16MonoWav(
        speech,
        sampleRateHz: 16000,
        leadingSilenceMs: 180,
        trailingSilenceMs: 120,
      );

      const leadingSamples = 2880;
      const trailingSamples = 1920;
      final expectedDataLength =
          (speech.length + leadingSamples + trailingSamples) * 2;
      expect(wav.length, equals(44 + expectedDataLength));

      final view = ByteData.sublistView(wav);
      expect(view.getUint32(4, Endian.little), equals(36 + expectedDataLength));
      expect(view.getUint32(40, Endian.little), equals(expectedDataLength));

      for (var i = 0; i < leadingSamples; i++) {
        expect(view.getInt16(44 + i * 2, Endian.little), equals(0));
      }
      for (var i = 0; i < speech.length; i++) {
        expect(
          view.getInt16(44 + (leadingSamples + i) * 2, Endian.little),
          equals(speech[i]),
        );
      }
      final trailingStart = leadingSamples + speech.length;
      for (var i = 0; i < trailingSamples; i++) {
        expect(
          view.getInt16(44 + (trailingStart + i) * 2, Endian.little),
          equals(0),
        );
      }
    });

    test('default call without padding args remains exact length', () {
      final speech = Int16List.fromList(<int>[100, 200, 300]);
      final wav = PcmWavEncoder.encodePcm16MonoWav(speech, sampleRateHz: 16000);
      expect(wav.length, equals(44 + speech.length * 2));
    });

    test('encodeTestChimeWav produces valid gentle C5+E5 RIFF/WAVE chime', () {
      final wav = PcmWavEncoder.encodeTestChimeWav(sampleRateHz: 16000);
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
      final sampleCount = (wav.length - 44) ~/ 2;
      final durationMs = sampleCount * 1000 ~/ 16000;
      expect(durationMs, inInclusiveRange(550, 750));

      final view = ByteData.sublistView(wav);
      var peak = 0;
      for (var i = 0; i < sampleCount; i++) {
        final s = view.getInt16(44 + i * 2, Endian.little).abs();
        if (s > peak) peak = s;
      }
      expect(peak, greaterThan(1000));
      expect(peak, lessThanOrEqualTo((32767 * 0.5).round()));
    });
  });
}
