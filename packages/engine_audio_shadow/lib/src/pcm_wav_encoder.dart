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
  }) {
    final safeSampleRate = sampleRateHz <= 0 ? 16000 : sampleRateHz;
    final dataLength = samples.length * 2;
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
      view.setInt16(44 + index * 2, samples[index], Endian.little);
    }
    return bytes;
  }

  static void _writeAscii(Uint8List target, int offset, String value) {
    for (var index = 0; index < value.length; index++) {
      target[offset + index] = value.codeUnitAt(index);
    }
  }
}
