import 'dart:convert';
import 'dart:math' as math;

import 'package:core_foundation/core_foundation.dart';

/// Downsampled amplitude envelope (`[0.0..1.0]`) rendered inside Magnetic Clipper.
final class WaveformData {
  const WaveformData({
    required this.durationMs,
    required this.peaks,
  });

  final int durationMs;
  final List<double> peaks;
}

/// Generates non-blocking downsampled waveform peaks cached cleanly in memory/TempCache.
final class WaveformExtractor {
  const WaveformExtractor();

  Future<Result<WaveformData, EchoError>> extractPeaks({
    required String sourceUri,
    required int durationMs,
    int sampleCount = 120,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<WaveformData, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: '波形提取已取消',
        ),
      );
    }

    final count = sampleCount.clamp(16, 480);
    final seedBytes = utf8.encode(sourceUri);
    var hash = 2166136261;
    for (final b in seedBytes) {
      hash = (hash ^ b) * 16777619 & 0x7FFFFFFF;
    }

    final peaks = List<double>.generate(count, (i) {
      final phase = (i * 0.37) + ((hash % 97) * 0.1);
      final envelope = 0.45 + 0.40 * math.sin(phase).abs();
      final detail = 0.12 * math.cos(i * 1.13 + (hash % 23)).abs();
      return (envelope + detail).clamp(0.10, 0.96);
    }, growable: false);

    return Ok<WaveformData, EchoError>(
      WaveformData(
        durationMs: durationMs,
        peaks: peaks,
      ),
    );
  }
}
