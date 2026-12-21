import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

import 'subtitle_models.dart';

/// Compact fixed-frame speech energy envelope (`0..255` per [frameMs] window).
final class AudioSpeechEnvelope {
  const AudioSpeechEnvelope({
    required this.frameMs,
    required this.levels,
  });

  final int frameMs;
  final Uint8List levels;

  int get durationMs => levels.length * frameMs;
}

/// Result of correlating subtitle cue activity against a speech envelope.
final class AudioSubtitleAlignResult {
  const AudioSubtitleAlignResult({
    required this.offsetMs,
    required this.confidence,
    required this.isReliable,
  });

  /// Milliseconds to ADD to raw cue timestamps so cues align with audio.
  final int offsetMs;

  /// Peak z-score over all searched lags (`(best - mean) / stdDev`).
  final double confidence;

  /// True when the correlation peak stands clearly above the noise floor.
  final bool isReliable;
}

/// Platform seam extracting a downsampled speech-energy envelope from media.
abstract interface class MediaAudioEnvelopeExtractor {
  Future<Result<AudioSpeechEnvelope, EchoError>> extractSpeechEnvelope({
    required String sourceUri,
    int frameMs = 100,
    int maxDurationMs = 600000,
    CancelToken? cancelToken,
  });
}

/// Pure-Dart Voice-Activity cross-correlation aligner (`audio <-> subtitle`).
///
/// Correlates a soft-normalized speech envelope against rasterized subtitle
/// active-time intervals to recover constant timeline offsets (positive or
/// negative) independent of language.
final class AudioSubtitleAligner {
  const AudioSubtitleAligner._();

  static const double minReliableZScore = 2.8;
  static const double minReliableCorrelation = 0.20;
  static const double _highPassCutoffHz = 250.0;
  static const double _dbFloor = -60.0;

  /// Builds a logarithmic dB-scaled `[0..255]` (`[-60 dB, 0 dB]`) speech
  /// envelope from 16-bit mono PCM after a 250 Hz 1-pole high-pass filter.
  static AudioSpeechEnvelope envelopeFromPcm16(
    Int16List samples, {
    required int sampleRateHz,
    int frameMs = 100,
  }) {
    if (samples.isEmpty || sampleRateHz <= 0 || frameMs <= 0) {
      return AudioSpeechEnvelope(frameMs: frameMs, levels: Uint8List(0));
    }
    final samplesPerFrame =
        math.max<int>(1, (sampleRateHz * frameMs) ~/ 1000);
    final frameCount = samples.length ~/ samplesPerFrame;
    if (frameCount == 0) {
      return AudioSpeechEnvelope(frameMs: frameMs, levels: Uint8List(0));
    }

    const rc = 1.0 / (2.0 * math.pi * _highPassCutoffHz);
    final dt = 1.0 / sampleRateHz;
    final alpha = rc / (rc + dt);

    final levels = Uint8List(frameCount);
    var hpY = 0.0;
    var prevX = 0.0;
    var prevHp = 0.0;
    for (var f = 0; f < frameCount; f++) {
      final start = f * samplesPerFrame;
      final end = start + samplesPerFrame;
      var sumSq = 0.0;
      var zeroCrossings = 0;
      for (var i = start; i < end; i++) {
        final norm = samples[i] / 32768.0;
        hpY = alpha * (hpY + norm - prevX);
        prevX = norm;
        sumSq += hpY * hpY;
        if ((hpY >= 0.0 && prevHp < 0.0) || (hpY < 0.0 && prevHp >= 0.0)) {
          zeroCrossings++;
        }
        prevHp = hpY;
      }
      final rms = math.sqrt(sumSq / samplesPerFrame);
      final zcr = zeroCrossings / samplesPerFrame;
      // Gently attenuate pure high-frequency hiss/static while keeping speech.
      final voiceWeight = zcr > 0.35 ? 0.45 : 1.0;
      final energy = rms * voiceWeight;
      final db = 20.0 * math.log(energy + 1e-5) / math.ln10;
      final scaled = ((db - _dbFloor) / (-_dbFloor) * 255.0).round().clamp(0, 255);
      levels[f] = scaled;
    }
    return AudioSpeechEnvelope(frameMs: frameMs, levels: levels);
  }

  /// Estimates the constant millisecond shift `offsetMs` added to [cues] so
  /// they align maximally with speech activity in [envelope].
  static AudioSubtitleAlignResult estimateOffsetMs({
    required AudioSpeechEnvelope envelope,
    required List<ParsedSubtitleCue> cues,
    int maxShiftMs = 60000,
  }) {
    final frameMs = envelope.frameMs;
    final n = envelope.levels.length;
    if (n < 10 || cues.isEmpty || frameMs <= 0) {
      return const AudioSubtitleAlignResult(
        offsetMs: 0,
        confidence: 0,
        isReliable: false,
      );
    }

    // 1. Adaptive soft-normalized audio speech activity (`P10..P95`).
    final sorted = List<int>.from(envelope.levels)..sort();
    final p10 = sorted[(n * 0.10).floor().clamp(0, n - 1)].toDouble();
    final p95 = sorted[(n * 0.95).floor().clamp(0, n - 1)].toDouble();
    final span = p95 - p10;
    if (span < 4.0) {
      return const AudioSubtitleAlignResult(
        offsetMs: 0,
        confidence: 0,
        isReliable: false,
      );
    }

    final base = Float64List(n);
    var baseSum = 0.0;
    for (var i = 0; i < n; i++) {
      final norm = ((envelope.levels[i] - p10) / span).clamp(0.0, 1.0);
      base[i] = norm;
      baseSum += norm;
    }

    // Remove slow scene-to-scene music/volume drift with a 15s sliding window.
    final audio = Float64List(n);
    if (n >= 200) {
      final prefix = Float64List(n + 1);
      for (var i = 0; i < n; i++) {
        prefix[i + 1] = prefix[i] + base[i];
      }
      final halfW = math.min<int>(75, n ~/ 4);
      for (var i = 0; i < n; i++) {
        final lo = math.max<int>(0, i - halfW);
        final hi = math.min<int>(n, i + halfW + 1);
        final localMean = (prefix[hi] - prefix[lo]) / (hi - lo);
        audio[i] = base[i] - localMean;
      }
    } else {
      final globalMean = baseSum / n;
      for (var i = 0; i < n; i++) {
        audio[i] = base[i] - globalMean;
      }
    }

    // Re-center to exact zero-mean and normalize to unit RMS.
    var audioMean = 0.0;
    for (var i = 0; i < n; i++) {
      audioMean += audio[i];
    }
    audioMean /= n;
    var audioSumSq = 0.0;
    for (var i = 0; i < n; i++) {
      final centered = audio[i] - audioMean;
      audio[i] = centered;
      audioSumSq += centered * centered;
    }
    final audioRms = math.sqrt(audioSumSq / n);
    if (audioRms < 1e-9) {
      return const AudioSubtitleAlignResult(
        offsetMs: 0,
        confidence: 0,
        isReliable: false,
      );
    }
    for (var i = 0; i < n; i++) {
      audio[i] /= audioRms;
    }

    // 2. Rasterize subtitle cue active intervals onto the same frame grid.
    final sub = Float64List(n);
    var activeFrames = 0;
    for (final cue in cues) {
      final startF = (cue.startMs / frameMs).floor().clamp(0, n);
      final endF = (cue.endMs / frameMs).ceil().clamp(0, n);
      for (var i = startF; i < endF; i++) {
        if (sub[i] == 0.0) {
          sub[i] = 1.0;
          activeFrames++;
        }
      }
    }
    if (activeFrames == 0 || activeFrames >= n) {
      return const AudioSubtitleAlignResult(
        offsetMs: 0,
        confidence: 0,
        isReliable: false,
      );
    }
    final subMean = activeFrames / n;
    var subSumSq = 0.0;
    for (var i = 0; i < n; i++) {
      final centered = sub[i] - subMean;
      sub[i] = centered;
      subSumSq += centered * centered;
    }
    final subRms = math.sqrt(subSumSq / n);
    if (subRms < 1e-9) {
      return const AudioSubtitleAlignResult(
        offsetMs: 0,
        confidence: 0,
        isReliable: false,
      );
    }
    for (var i = 0; i < n; i++) {
      sub[i] /= subRms;
    }

    // 3. Cross-correlate: R(lag) = avg_{t} audio[t + lag] * sub[t].
    // Positive lag means cues need +lag*frameMs added to align with audio.
    final maxLag = math.min<int>((maxShiftMs / frameMs).round(), n ~/ 3);
    if (maxLag <= 0) {
      return const AudioSubtitleAlignResult(
        offsetMs: 0,
        confidence: 0,
        isReliable: false,
      );
    }

    final lagCount = maxLag * 2 + 1;
    final scores = Float64List(lagCount);
    var bestLag = 0;
    var bestScore = -double.infinity;

    for (var idx = 0; idx < lagCount; idx++) {
      final lag = idx - maxLag;
      final tStart = lag >= 0 ? 0 : -lag;
      final tEnd = lag >= 0 ? (n - lag) : n;
      final len = tEnd - tStart;
      if (len <= 0) continue;

      var dot = 0.0;
      for (var t = tStart; t < tEnd; t++) {
        dot += audio[t + lag] * sub[t];
      }
      // Divide by total length n (not overlap len) so edge-truncated periodic
      // aliases near ±maxLag cannot artificially outscore the full-overlap lag.
      final score = dot / n;
      scores[idx] = score;
      if (score > bestScore) {
        bestScore = score;
        bestLag = lag;
      }
    }

    // Peak-lobe-excluded sidelobe statistics so wide dialogue cues don't
    // inflate noise stdDev and suppress genuine correlation peaks.
    final excludeRadius = math.min<int>(
      (2000 / frameMs).round(),
      math.max<int>(1, maxLag ~/ 3),
    );
    var bgSum = 0.0;
    var bgCount = 0;
    for (var idx = 0; idx < lagCount; idx++) {
      final lag = idx - maxLag;
      if ((lag - bestLag).abs() > excludeRadius) {
        bgSum += scores[idx];
        bgCount++;
      }
    }
    final useAllLags = bgCount < 5;
    if (useAllLags) {
      bgSum = 0.0;
      for (var idx = 0; idx < lagCount; idx++) {
        bgSum += scores[idx];
      }
      bgCount = lagCount;
    }
    final bgMean = bgSum / bgCount;
    var bgVarianceSum = 0.0;
    for (var idx = 0; idx < lagCount; idx++) {
      final lag = idx - maxLag;
      if (useAllLags || (lag - bestLag).abs() > excludeRadius) {
        final d = scores[idx] - bgMean;
        bgVarianceSum += d * d;
      }
    }
    final bgStdDev = math.sqrt(bgVarianceSum / bgCount);
    final zScore = bgStdDev > 1e-9 ? (bestScore - bgMean) / bgStdDev : 0.0;
    final reliable =
        (bestScore >= minReliableCorrelation && zScore >= minReliableZScore) ||
            (bestScore >= 0.50 && zScore >= 2.3);

    return AudioSubtitleAlignResult(
      offsetMs: bestLag * frameMs,
      confidence: zScore,
      isReliable: reliable,
    );
  }
}
