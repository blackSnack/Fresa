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

  static const double minReliableZScore = 2.0;

  /// Builds a `[0..255]` speech-weighted energy envelope from 16-bit mono PCM.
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

    final raw = Float64List(frameCount);
    var maxEnergy = 0.0;
    for (var f = 0; f < frameCount; f++) {
      final start = f * samplesPerFrame;
      final end = start + samplesPerFrame;
      var sumSq = 0.0;
      var zeroCrossings = 0;
      var prev = samples[start];
      for (var i = start; i < end; i++) {
        final v = samples[i];
        final norm = v / 32768.0;
        sumSq += norm * norm;
        if ((v >= 0 && prev < 0) || (v < 0 && prev >= 0)) {
          zeroCrossings++;
        }
        prev = v;
      }
      final rms = math.sqrt(sumSq / samplesPerFrame);
      final zcr = zeroCrossings / samplesPerFrame;
      // Gently attenuate pure high-frequency hiss/static while keeping speech.
      final voiceWeight = zcr > 0.35 ? 0.35 : (zcr < 0.005 ? 0.5 : 1.0);
      final energy = rms * voiceWeight;
      raw[f] = energy;
      if (energy > maxEnergy) maxEnergy = energy;
    }

    final levels = Uint8List(frameCount);
    if (maxEnergy > 1e-6) {
      for (var f = 0; f < frameCount; f++) {
        final scaled = (raw[f] / maxEnergy * 255.0).round().clamp(0, 255);
        levels[f] = scaled;
      }
    }
    return AudioSpeechEnvelope(frameMs: frameMs, levels: levels);
  }

  /// Estimates the constant millisecond shift `offsetMs` added to [cues] so
  /// they align maximally with speech activity in [envelope].
  static AudioSubtitleAlignResult estimateOffsetMs({
    required AudioSpeechEnvelope envelope,
    required List<ParsedSubtitleCue> cues,
    int maxShiftMs = 30000,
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

    // 1. Adaptive soft-normalized audio speech activity (`P30..P90`).
    final sorted = List<int>.from(envelope.levels)..sort();
    final p30 = sorted[(n * 0.30).floor().clamp(0, n - 1)].toDouble();
    final p90 = sorted[(n * 0.90).floor().clamp(0, n - 1)].toDouble();
    final span = p90 - p30;
    if (span < 8.0) {
      return const AudioSubtitleAlignResult(
        offsetMs: 0,
        confidence: 0,
        isReliable: false,
      );
    }

    final audio = Float64List(n);
    var audioSum = 0.0;
    for (var i = 0; i < n; i++) {
      final norm = ((envelope.levels[i] - p30) / span).clamp(0.0, 1.0);
      audio[i] = norm;
      audioSum += norm;
    }
    final audioMean = audioSum / n;
    for (var i = 0; i < n; i++) {
      audio[i] -= audioMean;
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
    for (var i = 0; i < n; i++) {
      sub[i] -= subMean;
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
    var scoreSum = 0.0;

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
      final score = dot / len;
      scores[idx] = score;
      scoreSum += score;
      if (score > bestScore) {
        bestScore = score;
        bestLag = lag;
      }
    }

    final mean = scoreSum / lagCount;
    var varianceSum = 0.0;
    for (var idx = 0; idx < lagCount; idx++) {
      final d = scores[idx] - mean;
      varianceSum += d * d;
    }
    final stdDev = math.sqrt(varianceSum / lagCount);
    final zScore = stdDev > 1e-9 ? (bestScore - mean) / stdDev : 0.0;
    final reliable = zScore >= minReliableZScore;

    return AudioSubtitleAlignResult(
      offsetMs: bestLag * frameMs,
      confidence: zScore,
      isReliable: reliable,
    );
  }
}
