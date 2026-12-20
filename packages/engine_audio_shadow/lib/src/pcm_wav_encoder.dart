import 'dart:math' as math;
import 'dart:typed_data';

/// Encodes signed 16-bit mono PCM samples as a RIFF/WAVE byte stream.
///
/// The result is a standard 44-byte PCM header followed by little-endian
/// samples. It deliberately has no platform or Flutter dependencies so callers
/// can hand the bytes to any audio playback seam.
final class PcmWavEncoder {
  PcmWavEncoder._();

  static Uint8List encodePcm16MonoWav(
    Int16List samples, {
    int sampleRateHz = 16000,
    int leadingSilenceMs = 0,
    int trailingSilenceMs = 0,
  }) {
    final safeSampleRate = sampleRateHz <= 0 ? 16000 : sampleRateHz;
    final leadingSamples =
        leadingSilenceMs <= 0 ? 0 : (safeSampleRate * leadingSilenceMs) ~/ 1000;
    final trailingSamples = trailingSilenceMs <= 0
        ? 0
        : (safeSampleRate * trailingSilenceMs) ~/ 1000;
    final totalSamples = leadingSamples + samples.length + trailingSamples;
    final dataLength = totalSamples * 2;
    final bytes = Uint8List(44 + dataLength);
    final view = ByteData.sublistView(bytes);

    _writeAscii(bytes, 0, 'RIFF');
    view.setUint32(4, 36 + dataLength, Endian.little);
    _writeAscii(bytes, 8, 'WAVE');
    _writeAscii(bytes, 12, 'fmt ');
    view.setUint32(16, 16, Endian.little);
    view.setUint16(20, 1, Endian.little); // PCM format.
    view.setUint16(22, 1, Endian.little); // Mono.
    view.setUint32(24, safeSampleRate, Endian.little);
    view.setUint32(28, safeSampleRate * 2, Endian.little); // byte rate.
    view.setUint16(32, 2, Endian.little); // block alignment.
    view.setUint16(34, 16, Endian.little); // bits per sample.
    _writeAscii(bytes, 36, 'data');
    view.setUint32(40, dataLength, Endian.little);

    for (var index = 0; index < samples.length; index++) {
      view.setInt16(44 + (leadingSamples + index) * 2, samples[index], Endian.little);
    }
    return bytes;
  }

  /// Generates a gentle dual-tone (C5 + E5) RIFF/WAVE chime (~640ms) used by
  /// Settings to verify the selected desktop audio output device.
  static Uint8List encodeTestChimeWav({
    int sampleRateHz = 16000,
    double peakAmplitude = 0.32,
  }) {
    final safeRate = sampleRateHz <= 0 ? 16000 : sampleRateHz;
    final safeAmp = peakAmplitude.clamp(0.05, 0.5).toDouble();
    final toneSamples = (safeRate * 260) ~/ 1000;
    final gapSamples = (safeRate * 60) ~/ 1000;
    final tailSamples = (safeRate * 60) ~/ 1000;
    final total = toneSamples + gapSamples + toneSamples + tailSamples;
    final pcm = Int16List(total);

    void writeTone(int startOffset, double freqHz) {
      for (var i = 0; i < toneSamples; i++) {
        final t = i / safeRate;
        final fadeIn = math.min(1.0, i / (safeRate * 0.02));
        final fadeOut = math.exp(-5.0 * (i / toneSamples));
        final env = fadeIn * fadeOut;
        final val = safeAmp * env * math.sin(2.0 * math.pi * freqHz * t);
        pcm[startOffset + i] = (val * 32767.0).round().clamp(-32768, 32767);
      }
    }

    writeTone(0, 523.25); // C5
    writeTone(toneSamples + gapSamples, 659.25); // E5
    return encodePcm16MonoWav(pcm, sampleRateHz: safeRate);
  }

  static void _writeAscii(Uint8List target, int offset, String value) {
    for (var index = 0; index < value.length; index++) {
      target[offset + index] = value.codeUnitAt(index);
    }
  }
}
