import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

/// Real-time 16-bit PCM signal level & downsampled waveform envelope meter.
final class PcmWaveformMeter {
  const PcmWaveformMeter._();

  static const double _int16Scale = 32768.0;

  /// Root-mean-square amplitude normalized to `[0.0, 1.0]`.
  static double computeRms(Int16List samples) {
    if (samples.isEmpty) return 0.0;
    var sumSquares = 0.0;
    for (var i = 0; i < samples.length; i++) {
      final norm = samples[i] / _int16Scale;
      sumSquares += norm * norm;
    }
    final rms = math.sqrt(sumSquares / samples.length);
    return rms.clamp(0.0, 1.0);
  }

  /// Peak absolute amplitude normalized to `[0.0, 1.0]`.
  static double computePeak(Int16List samples) {
    if (samples.isEmpty) return 0.0;
    var maxAbs = 0;
    for (var i = 0; i < samples.length; i++) {
      final a = samples[i].abs();
      if (a > maxAbs) maxAbs = a;
    }
    return (maxAbs / _int16Scale).clamp(0.0, 1.0);
  }

  /// Converts a linear normalized amplitude `[0.0, 1.0]` into dBFS (`>= -90.0`).
  static double toDbfs(double normalizedLevel) {
    if (normalizedLevel <= 1e-5) return -90.0;
    final db = 20.0 * (math.log(normalizedLevel) / math.ln10);
    return db.clamp(-90.0, 0.0);
  }

  /// Downsamples [samples] into [barCount] bucket peak envelopes in `[0.0, 1.0]`.
  static List<double> downsampleEnvelope(
    Int16List samples, {
    int barCount = 32,
  }) {
    if (barCount <= 0) return const <double>[];
    if (samples.isEmpty) {
      return List<double>.filled(barCount, 0.0, growable: false);
    }

    final result = List<double>.filled(barCount, 0.0, growable: false);
    final step = samples.length / barCount;
    for (var bar = 0; bar < barCount; bar++) {
      final start = (bar * step).floor().clamp(0, samples.length - 1);
      final rawEnd = ((bar + 1) * step).ceil().clamp(start + 1, samples.length);
      var peak = 0;
      for (var i = start; i < rawEnd; i++) {
        final a = samples[i].abs();
        if (a > peak) peak = a;
      }
      result[bar] = (peak / _int16Scale).clamp(0.0, 1.0);
    }
    return result;
  }

  /// Decodes raw little-endian 16-bit PCM bytes into [Int16List] safely regardless
  /// of [bytes.offsetInBytes] alignment.
  static Int16List decodeInt16LittleEndian(Uint8List bytes) {
    final sampleCount = bytes.length ~/ 2;
    if (sampleCount <= 0) return Int16List(0);
    final out = Int16List(sampleCount);
    final data = ByteData.sublistView(bytes);
    for (var i = 0; i < sampleCount; i++) {
      out[i] = data.getInt16(i * 2, Endian.little);
    }
    return out;
  }
}

/// Fixed-capacity sliding bar ring used for smooth real-time waveform scopes.
final class LiveWaveformBuffer {
  LiveWaveformBuffer({this.capacity = 48}) {
    if (capacity <= 0) {
      throw ArgumentError.value(capacity, 'capacity', 'Must be > 0');
    }
  }

  final int capacity;
  final Queue<double> _bars = Queue<double>();

  List<double> get bars => List<double>.unmodifiable(_bars);

  void pushLevel(double level) {
    final clamped = level.clamp(0.0, 1.0);
    if (_bars.length >= capacity) {
      _bars.removeFirst();
    }
    _bars.addLast(clamped);
  }

  void pushPcmChunk(Int16List samples) {
    pushLevel(PcmWaveformMeter.computeRms(samples));
  }

  void clear() => _bars.clear();
}

/// Non-speech interval suitable for optional fast-forward during shadowing.
final class SilenceInterval {
  const SilenceInterval({
    required this.startMs,
    required this.endMs,
  });

  final int startMs;
  final int endMs;

  int get durationMs => endMs - startMs;
}

/// Computes long non-speech gaps between subtitle cues for "skip silence".
final class SilenceDetector {
  const SilenceDetector._();

  static List<SilenceInterval> findInterCueGaps(
    List<({int startMs, int endMs})> cues, {
    int minGapMs = 1500,
    int leadInMs = 200,
  }) {
    if (cues.isEmpty) return const <SilenceInterval>[];
    final sorted = List<({int startMs, int endMs})>.from(cues)
      ..sort((a, b) => a.startMs.compareTo(b.startMs));

    final gaps = <SilenceInterval>[];
    if (sorted.first.startMs >= minGapMs) {
      gaps.add(SilenceInterval(startMs: 0, endMs: sorted.first.startMs));
    }

    for (var i = 0; i < sorted.length - 1; i++) {
      final curr = sorted[i];
      final next = sorted[i + 1];
      if (next.startMs - curr.endMs >= minGapMs) {
        gaps.add(SilenceInterval(startMs: curr.endMs, endMs: next.startMs));
      }
    }
    return List<SilenceInterval>.unmodifiable(gaps);
  }

  /// Returns a seek target (leaving [leadInMs] before the next speech cue) when
  /// [currentPosMs] sits inside a silent gap `>= minGapMs`.
  static int? nextSkipTargetMs(
    int currentPosMs,
    List<({int startMs, int endMs})> cues, {
    int minGapMs = 1500,
    int leadInMs = 200,
  }) {
    final gaps = findInterCueGaps(
      cues,
      minGapMs: minGapMs,
      leadInMs: leadInMs,
    );
    for (final gap in gaps) {
      if (currentPosMs >= gap.startMs && currentPosMs < gap.endMs) {
        final target = (gap.endMs - leadInMs).clamp(gap.startMs, gap.endMs);
        if (target - currentPosMs >= 250) {
          return target;
        }
      }
    }
    return null;
  }
}
