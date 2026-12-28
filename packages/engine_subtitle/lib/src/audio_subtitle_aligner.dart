import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

/// Continuous speech interval emitted by a neural Voice Activity Detector (VAD).
final class AudioSpeechSpan {
  const AudioSpeechSpan({
    required this.startMs,
    required this.endMs,
  });

  final int startMs;
  final int endMs;

  int get durationMs => endMs - startMs;

  Map<String, dynamic> toJson() => <String, dynamic>{
        's': startMs,
        'e': endMs,
      };

  factory AudioSpeechSpan.fromJson(Map<String, dynamic> json) =>
      AudioSpeechSpan(
        startMs: (json['s'] as num?)?.toInt() ?? 0,
        endMs: (json['e'] as num?)?.toInt() ?? 0,
      );
}

/// Compact fixed-frame speech energy / VAD probability envelope (`0..255` per
/// [frameMs] window), optionally accompanied by exact millisecond [speechSpans].
final class AudioSpeechEnvelope {
  const AudioSpeechEnvelope({
    required this.frameMs,
    required this.levels,
    this.speechSpans = const <AudioSpeechSpan>[],
    this.isNeuralVad = false,
  });

  final int frameMs;
  final Uint8List levels;
  final List<AudioSpeechSpan> speechSpans;
  final bool isNeuralVad;

  int get durationMs => levels.length * frameMs;

  /// Builds a `[0..255]` binary speech envelope and preserves exact millisecond
  /// [speechSpans] for fine sub-frame segment locking.
  factory AudioSpeechEnvelope.fromSpeechSpans(
    List<AudioSpeechSpan> spans, {
    required int durationMs,
    int frameMs = 100,
    bool isNeuralVad = true,
  }) {
    final safeFrameMs = math.max<int>(10, frameMs);
    var maxEndMs = math.max<int>(0, durationMs);
    final validSpans = <AudioSpeechSpan>[];
    for (final s in spans) {
      if (s.endMs <= s.startMs) continue;
      final clampedStart = math.max<int>(0, s.startMs);
      final clampedEnd = s.endMs;
      if (clampedEnd <= clampedStart) continue;
      validSpans.add(AudioSpeechSpan(startMs: clampedStart, endMs: clampedEnd));
      if (clampedEnd > maxEndMs) maxEndMs = clampedEnd;
    }
    validSpans.sort((a, b) => a.startMs.compareTo(b.startMs));

    // Merge overlapping/touching spans so two-pointer overlap scoring is exact.
    final merged = <AudioSpeechSpan>[];
    for (final s in validSpans) {
      if (merged.isEmpty || s.startMs > merged.last.endMs) {
        merged.add(s);
      } else if (s.endMs > merged.last.endMs) {
        merged[merged.length - 1] = AudioSpeechSpan(
          startMs: merged.last.startMs,
          endMs: s.endMs,
        );
      }
    }

    final frameCount = math.max<int>(0, (maxEndMs / safeFrameMs).ceil());
    final levels = Uint8List(frameCount);
    for (final s in merged) {
      final sf = (s.startMs / safeFrameMs).floor().clamp(0, frameCount);
      final ef = (s.endMs / safeFrameMs).ceil().clamp(0, frameCount);
      for (var f = sf; f < ef; f++) {
        levels[f] = 255;
      }
    }
    return AudioSpeechEnvelope(
      frameMs: safeFrameMs,
      levels: levels,
      speechSpans: merged,
      isNeuralVad: isNeuralVad,
    );
  }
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

/// Piecewise constant shift segment over an inclusive cue-index range.
final class SubtitleTimelineSegment {
  const SubtitleTimelineSegment({
    required this.startCueIndex,
    required this.endCueIndex,
    required this.offsetMs,
  });

  final int startCueIndex;
  final int endCueIndex;
  final int offsetMs;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'startCueIndex': startCueIndex,
        'endCueIndex': endCueIndex,
        'offsetMs': offsetMs,
      };

  factory SubtitleTimelineSegment.fromJson(Map<String, dynamic> json) =>
      SubtitleTimelineSegment(
        startCueIndex: (json['startCueIndex'] as num?)?.toInt() ?? 0,
        endCueIndex: (json['endCueIndex'] as num?)?.toInt() ?? 0,
        offsetMs: (json['offsetMs'] as num?)?.toInt() ?? 0,
      );
}

/// Non-destructive full-timeline transform (optional framerate [scale] +
/// piecewise [segments]) persisted separately from original subtitle payloads
/// and layered underneath manual `±0.1s` user trim (`binding.offsetMs`).
final class SubtitleTimelineMap {
  const SubtitleTimelineMap({
    this.scale = 1.0,
    required this.segments,
  });

  final double scale;
  final List<SubtitleTimelineSegment> segments;

  bool get isSingleConstantShift =>
      segments.length <= 1 && (scale - 1.0).abs() <= 0.0005;

  int get primaryOffsetMs => segments.isEmpty ? 0 : segments.first.offsetMs;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'scale': scale,
        'segments': segments.map((s) => s.toJson()).toList(growable: false),
      };

  factory SubtitleTimelineMap.fromJson(Map<String, dynamic> json) {
    final rawSegs = json['segments'];
    final segs = <SubtitleTimelineSegment>[
      if (rawSegs is List)
        for (final item in rawSegs)
          if (item is Map<String, dynamic>)
            SubtitleTimelineSegment.fromJson(item),
    ];
    return SubtitleTimelineMap(
      scale: (json['scale'] as num?)?.toDouble() ?? 1.0,
      segments: segs,
    );
  }

  /// Applies framerate [scale] and piecewise segment offsets to [cues],
  /// clamping starts `>= 0`, preserving a minimum 200 ms cue duration, and
  /// trimming prior cue ends (never shifting starts late) on segment overlaps.
  List<ParsedSubtitleCue> apply(List<ParsedSubtitleCue> cues) {
    if (cues.isEmpty || segments.isEmpty) return cues;
    final out = <ParsedSubtitleCue>[];
    var segCursor = 0;

    for (final cue in cues) {
      while (segCursor + 1 < segments.length &&
          cue.index > segments[segCursor].endCueIndex) {
        segCursor++;
      }
      var seg = segments[segCursor];
      if (cue.index < seg.startCueIndex && segCursor > 0) {
        final prev = segments[segCursor - 1];
        if (cue.index >= prev.startCueIndex) {
          seg = prev;
        }
      }

      final startMs = math.max<int>(
        0,
        (cue.startMs * scale).round() + seg.offsetMs,
      );
      final rawEnd = (cue.endMs * scale).round() + seg.offsetMs;
      final endMs = math.max<int>(startMs + 200, rawEnd);

      if (out.isNotEmpty) {
        final prev = out.last;
        if (prev.endMs > startMs && startMs - prev.startMs >= 200) {
          out[out.length - 1] = prev.copyWith(endMs: startMs);
        }
      }
      out.add(cue.copyWith(startMs: startMs, endMs: endMs));
    }
    return out;
  }
}

/// Full-timeline alignment outcome (FFT global offset + framerate + ALASS DP).
final class AudioTimelineAlignResult {
  const AudioTimelineAlignResult({
    required this.timelineMap,
    required this.globalOffsetMs,
    required this.scale,
    required this.segmentCount,
    required this.confidence,
    required this.speechOverlapRatio,
    required this.isReliable,
  });

  final SubtitleTimelineMap timelineMap;
  final int globalOffsetMs;
  final double scale;
  final int segmentCount;
  final double confidence;
  final double speechOverlapRatio;
  final bool isReliable;
}

/// Platform seam extracting a full-file speech-activity envelope from media.
abstract interface class MediaAudioEnvelopeExtractor {
  Future<Result<AudioSpeechEnvelope, EchoError>> extractSpeechEnvelope({
    required String sourceUri,
    int frameMs = 100,
    int maxDurationMs = 0,
    Map<String, String>? httpHeaders,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  });
}

typedef _PrecomputedAudioFft = ({
  int n,
  int fftSize,
  Float64List re,
  Float64List im,
});

/// Pure-Dart Voice-Activity & Radix-2 FFT + ALASS dynamic-programming aligner.
///
/// Works language-agnostically across constant offsets, framerate drift
/// (23.976/24/25 fps), and mid-episode cut jumps (HDTV vs Blu-ray).
final class AudioSubtitleAligner {
  const AudioSubtitleAligner._();

  static const double minReliableZScore = 2.8;
  static const double minReliableCorrelation = 0.20;
  static const double _highPassCutoffHz = 250.0;
  static const double _dbFloor = -60.0;
  static const double _silencePenaltyWeight = 0.70;
  static const int _maxCueDpFrames = 80; // cap 8s per cue for DP stability
  static final RegExp _cjkCharRegex =
      RegExp(r'[\u3040-\u30FF\u3400-\u9FFF\uAC00-\uD7AF]');

  /// Script-aware speech duration upper estimate (in ms) used solely during
  /// alignment scoring to trim trailing display hold on rolling auto-captions
  /// without mutating raw subtitle cue timestamps.
  static int estimateSpeechDurationCapMs(String text) {
    var cjkChars = 0;
    var otherChars = 0;
    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      if (ch.trim().isEmpty) continue;
      if (_cjkCharRegex.hasMatch(ch)) {
        cjkChars++;
      } else {
        otherChars++;
      }
    }
    return math.max<int>(500, cjkChars * 220 + otherChars * 75 + 350);
  }

  /// Prepares a non-destructive copy of [cues] for alignment scoring:
  /// 1. De-overlaps rolling cues so double-line screen persistence does not
  ///    inflate cue activity into adjacent silences.
  /// 2. When rolling overlap is present (`>= 25%` of consecutive cue pairs
  ///    overlap), caps each scoring cue's duration to
  ///    [estimateSpeechDurationCapMs] so trailing display hold after speech ends
  ///    cannot bias FFT/refinement lags negatively.
  static List<ParsedSubtitleCue> _prepareCuesForScoring(
    List<ParsedSubtitleCue> cues,
  ) {
    if (cues.length <= 1) return cues;
    final sorted = List<ParsedSubtitleCue>.of(cues)
      ..sort((a, b) {
        final cmp = a.startMs.compareTo(b.startMs);
        return cmp != 0 ? cmp : a.index.compareTo(b.index);
      });

    var overlapCount = 0;
    for (var i = 0; i < sorted.length - 1; i++) {
      if (sorted[i].endMs > sorted[i + 1].startMs) {
        overlapCount++;
      }
    }
    final isRollingTrack = overlapCount * 4 >= (sorted.length - 1);
    if (overlapCount == 0 && !isRollingTrack) {
      return sorted;
    }

    final out = <ParsedSubtitleCue>[];
    for (var i = 0; i < sorted.length; i++) {
      final cur = sorted[i];
      final safeStart = math.max<int>(0, cur.startMs);
      var safeEnd = math.max<int>(safeStart + 80, cur.endMs);
      if (i + 1 < sorted.length) {
        final nextStart = math.max<int>(0, sorted[i + 1].startMs);
        if (safeEnd > nextStart) {
          safeEnd = nextStart > safeStart ? nextStart : safeStart + 80;
        }
      }
      if (isRollingTrack && cur.text.trim().isNotEmpty) {
        final capMs = estimateSpeechDurationCapMs(cur.text);
        if (safeEnd - safeStart > capMs) {
          safeEnd = safeStart + capMs;
        }
      }
      out.add(cur.copyWith(startMs: safeStart, endMs: safeEnd));
    }
    return out;
  }

  static const List<double> _commonFramerateScales = <double>[
    25.0 / 23.976023976,
    23.976023976 / 25.0,
    24.0 / 23.976023976,
    23.976023976 / 24.0,
    25.0 / 24.0,
    24.0 / 25.0,
  ];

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
      final voiceWeight = zcr > 0.35 ? 0.45 : 1.0;
      final energy = rms * voiceWeight;
      final db = 20.0 * math.log(energy + 1e-5) / math.ln10;
      final scaled =
          ((db - _dbFloor) / (-_dbFloor) * 255.0).round().clamp(0, 255);
      levels[f] = scaled;
    }
    return AudioSpeechEnvelope(frameMs: frameMs, levels: levels);
  }

  /// Estimates a single constant millisecond offset (backward-compatible API).
  static AudioSubtitleAlignResult estimateOffsetMs({
    required AudioSpeechEnvelope envelope,
    required List<ParsedSubtitleCue> cues,
    int maxShiftMs = 60000,
  }) {
    final full = alignTimeline(
      envelope: envelope,
      cues: cues,
      maxShiftMs: maxShiftMs,
      allowFramerateScaling: false,
      allowSplits: false,
    );
    return AudioSubtitleAlignResult(
      offsetMs: full.globalOffsetMs,
      confidence: full.confidence,
      isReliable: full.isReliable,
    );
  }

  /// Full 3-phase universal timeline alignment:
  /// 1. Radix-2 FFT `O(N log N)` global cross-correlation + framerate search
  /// 2. Exact `O(M * S)` ALASS split-penalty DP for mid-episode cut jumps
  /// 3. Sub-frame `50 ms` refinement + global reliability verification
  static AudioTimelineAlignResult alignTimeline({
    required AudioSpeechEnvelope envelope,
    required List<ParsedSubtitleCue> cues,
    int maxShiftMs = 120000,
    bool allowFramerateScaling = true,
    bool allowSplits = true,
    double splitPenaltySec = 22.0,
  }) {
    const emptyMap = SubtitleTimelineMap(segments: <SubtitleTimelineSegment>[]);
    final frameMs = envelope.frameMs;
    final n = envelope.levels.length;
    if (n < 10 || cues.isEmpty || frameMs <= 0) {
      return const AudioTimelineAlignResult(
        timelineMap: emptyMap,
        globalOffsetMs: 0,
        scale: 1.0,
        segmentCount: 0,
        confidence: 0,
        speechOverlapRatio: 0,
        isReliable: false,
      );
    }

    final prepared = _prepareAudioSignal(envelope);
    if (prepared == null) {
      return const AudioTimelineAlignResult(
        timelineMap: emptyMap,
        globalOffsetMs: 0,
        scale: 1.0,
        segmentCount: 0,
        confidence: 0,
        speechOverlapRatio: 0,
        isReliable: false,
      );
    }

    final audio = prepared.audio;
    final dpPrefix = prepared.dpPrefix;
    final maxLag = math.min<int>((maxShiftMs / frameMs).round(), n ~/ 3);
    if (maxLag <= 0) {
      return const AudioTimelineAlignResult(
        timelineMap: emptyMap,
        globalOffsetMs: 0,
        scale: 1.0,
        segmentCount: 0,
        confidence: 0,
        speechOverlapRatio: 0,
        isReliable: false,
      );
    }

    // Prepare de-overlapped + rolling-hold-capped scoring cues so YouTube-style
    // overlapping captions do not bias offsets negatively while preserving the
    // caller's original cues intact.
    final scoringCues = _prepareCuesForScoring(cues);

    // Phase 1: FFT global lag search for scale=1.0, then optional common fps ratios.
    // Precompute forward FFT(audio) once and reuse across all candidate scales.
    final precomputedAudioFft = _precomputeAudioFft(audio);
    final baseSearch = _searchScaleWithFft(
      audioFft: precomputedAudioFft,
      cues: scoringCues,
      frameMs: frameMs,
      maxLag: maxLag,
      scale: 1.0,
    );
    var bestSearch = baseSearch;
    var bestScale = 1.0;

    if (allowFramerateScaling && n * frameMs >= 180000 && scoringCues.length >= 20) {
      for (final scale in _commonFramerateScales) {
        final cand = _searchScaleWithFft(
          audioFft: precomputedAudioFft,
          cues: scoringCues,
          frameMs: frameMs,
          maxLag: maxLag,
          scale: scale,
        );
        if (cand != null &&
            cand.zScore >= 3.0 &&
            (baseSearch == null || cand.bestScore >= baseSearch.bestScore * 1.15) &&
            (bestSearch == null || cand.bestScore > bestSearch.bestScore)) {
          bestSearch = cand;
          bestScale = scale;
        }
      }
    }

    if (bestSearch == null) {
      return const AudioTimelineAlignResult(
        timelineMap: emptyMap,
        globalOffsetMs: 0,
        scale: 1.0,
        segmentCount: 0,
        confidence: 0,
        speechOverlapRatio: 0,
        isReliable: false,
      );
    }

    final globalOffsetMs = bestSearch.bestLag * frameMs;
    final orderedCues = List<ParsedSubtitleCue>.of(scoringCues)
      ..sort((a, b) => a.index.compareTo(b.index));

    final singleRefinedOffset = _refineOffsetMs(
      cues: orderedCues,
      scale: bestScale,
      initialOffsetMs: globalOffsetMs,
      envelope: envelope,
      dpPrefix: dpPrefix,
      rangeMs: 1200,
      stepMs: 50,
    );

    var segments = <SubtitleTimelineSegment>[
      SubtitleTimelineSegment(
        startCueIndex: orderedCues.first.index,
        endCueIndex: orderedCues.last.index,
        offsetMs: singleRefinedOffset,
      ),
    ];

    // Phase 2: Exact O(M * S) ALASS split-penalty DP for mid-episode cuts.
    // Require a genuine global anchor first so wrong-episode subtitles cannot
    // be overfitted into many random micro-segments.
    final splitPenalty = splitPenaltySec * (1000.0 / frameMs);
    if (allowSplits &&
        orderedCues.length >= 12 &&
        n * frameMs >= 120000 &&
        bestSearch.bestScore >= 0.18 &&
        bestSearch.zScore >= 2.2) {
      final dpRangeMs = math.min<int>(25000, maxShiftMs);
      final dpSegs = _runAlassDp(
        cues: orderedCues,
        scale: bestScale,
        centerOffsetMs: globalOffsetMs,
        dpRangeMs: dpRangeMs,
        dpStepMs: 200,
        splitPenalty: splitPenalty,
        frameMs: frameMs,
        n: n,
        dpPrefix: dpPrefix,
      );

      if (dpSegs.length > 1) {
        final merged = _mergeAndRefineSegments(
          cues: orderedCues,
          segments: dpSegs,
          scale: bestScale,
          envelope: envelope,
          dpPrefix: dpPrefix,
        );
        if (merged.length > 1) {
          final multiScore = _scoreSegmentsWithDpPrefix(
            cues: orderedCues,
            segments: merged,
            scale: bestScale,
            frameMs: frameMs,
            n: n,
            dpPrefix: dpPrefix,
          );
          final singleScore = _scoreSegmentsWithDpPrefix(
            cues: orderedCues,
            segments: segments,
            scale: bestScale,
            frameMs: frameMs,
            n: n,
            dpPrefix: dpPrefix,
          );
          final requiredGain = (merged.length - 1) * splitPenalty * 0.6;
          if (multiScore - singleScore >= requiredGain) {
            segments = merged;
          }
        }
      }
    }

    final timelineMap = SubtitleTimelineMap(scale: bestScale, segments: segments);
    final alignedCues = timelineMap.apply(orderedCues);

    // Phase 3: Final reliability verification against global background noise.
    final alignedCorr = _correlationWithAudio(
      audio: audio,
      cues: alignedCues,
      frameMs: frameMs,
    );
    final finalZ = bestSearch.bgStdDev > 1e-9
        ? (alignedCorr - bestSearch.bgMean) / bestSearch.bgStdDev
        : 0.0;
    final overlapRatio = _computeSpeechOverlapRatio(alignedCues, envelope);
    // Extreme-value guard across thousands of lags:
    // - high correlations (>= 0.42) remain valid even on short/periodic clips
    // - moderate correlations (>= 0.25) require strong global separation (z >= 5.0)
    // - long noisy/music-heavy TV episodes with massive peak separation (z >= 6.0)
    //   and healthy speech overlap (>= 0.45) remain valid down to corr >= 0.18.
    //   Measured on the #263 BGM-faded VAD + TV trailing-hold fixture:
    //   corr = 0.2459, z = 6.55 / 6.62, overlap = 0.527, offset error = 100ms.
    final reliable = (alignedCorr >= 0.42 && finalZ >= 2.3) ||
        (alignedCorr >= 0.25 && finalZ >= 5.0) ||
        (alignedCorr >= 0.18 && finalZ >= 6.0 && overlapRatio >= 0.45);

    return AudioTimelineAlignResult(
      timelineMap: timelineMap,
      globalOffsetMs: singleRefinedOffset,
      scale: bestScale,
      segmentCount: segments.length,
      confidence: finalZ,
      speechOverlapRatio: overlapRatio,
      isReliable: reliable,
    );
  }

  static ({Float64List audio, Float64List dpPrefix})? _prepareAudioSignal(
    AudioSpeechEnvelope envelope,
  ) {
    final n = envelope.levels.length;
    final base = Float64List(n);
    final dpWeight = Float64List(n);

    if (envelope.isNeuralVad || envelope.speechSpans.isNotEmpty) {
      var activeSum = 0.0;
      for (var i = 0; i < n; i++) {
        final p = envelope.levels[i] / 255.0;
        base[i] = p;
        activeSum += p;
        dpWeight[i] = p - _silencePenaltyWeight * (1.0 - p);
      }
      final activeFrac = activeSum / n;
      if (activeFrac < 0.01 || activeFrac > 0.99) {
        return null;
      }
      final mean = activeFrac;
      var sumSq = 0.0;
      final audio = Float64List(n);
      for (var i = 0; i < n; i++) {
        final c = base[i] - mean;
        audio[i] = c;
        sumSq += c * c;
      }
      final rms = math.sqrt(sumSq / n);
      if (rms < 1e-9) return null;
      for (var i = 0; i < n; i++) {
        audio[i] /= rms;
      }
      return (audio: audio, dpPrefix: _prefixSum(dpWeight));
    }

    // Legacy energy-envelope fallback: P10..P95 + 15s sliding baseline removal.
    final sorted = List<int>.from(envelope.levels)..sort();
    final p10 = sorted[(n * 0.10).floor().clamp(0, n - 1)].toDouble();
    final p95 = sorted[(n * 0.95).floor().clamp(0, n - 1)].toDouble();
    final span = p95 - p10;
    if (span < 4.0) return null;

    var baseSum = 0.0;
    for (var i = 0; i < n; i++) {
      final norm = ((envelope.levels[i] - p10) / span).clamp(0.0, 1.0);
      base[i] = norm;
      baseSum += norm;
    }

    final audio = Float64List(n);
    if (n >= 200) {
      final prefix = _prefixSum(base);
      final halfW = math.min<int>(75, n ~/ 4);
      for (var i = 0; i < n; i++) {
        final lo = math.max<int>(0, i - halfW);
        final hi = math.min<int>(n, i + halfW + 1);
        audio[i] = base[i] - (prefix[hi] - prefix[lo]) / (hi - lo);
      }
    } else {
      final globalMean = baseSum / n;
      for (var i = 0; i < n; i++) {
        audio[i] = base[i] - globalMean;
      }
    }

    var audioMean = 0.0;
    for (var i = 0; i < n; i++) {
      audioMean += audio[i];
    }
    audioMean /= n;
    var audioSumSq = 0.0;
    for (var i = 0; i < n; i++) {
      final c = audio[i] - audioMean;
      audio[i] = c;
      audioSumSq += c * c;
    }
    final audioRms = math.sqrt(audioSumSq / n);
    if (audioRms < 1e-9) return null;
    for (var i = 0; i < n; i++) {
      audio[i] /= audioRms;
      dpWeight[i] = audio[i].clamp(-1.5, 1.5);
    }
    return (audio: audio, dpPrefix: _prefixSum(dpWeight));
  }

  static Float64List _prefixSum(Float64List values) {
    final prefix = Float64List(values.length + 1);
    for (var i = 0; i < values.length; i++) {
      prefix[i + 1] = prefix[i] + values[i];
    }
    return prefix;
  }

  static _PrecomputedAudioFft _precomputeAudioFft(Float64List audio) {
    final n = audio.length;
    var fftSize = 1;
    final minSize = n + n;
    while (fftSize < minSize) {
      fftSize <<= 1;
    }
    final re = Float64List(fftSize);
    final im = Float64List(fftSize);
    for (var i = 0; i < n; i++) {
      re[i] = audio[i];
    }
    _fftInPlace(re, im, false);
    return (n: n, fftSize: fftSize, re: re, im: im);
  }

  static ({
    int bestLag,
    double bestScore,
    double bgMean,
    double bgStdDev,
    double zScore,
  })? _searchScaleWithFft({
    required _PrecomputedAudioFft audioFft,
    required List<ParsedSubtitleCue> cues,
    required int frameMs,
    required int maxLag,
    required double scale,
  }) {
    final n = audioFft.n;
    final sub = _rasterizeNormalizedCues(
      cues: cues,
      n: n,
      frameMs: frameMs,
      scale: scale,
    );
    if (sub == null) return null;

    final scores = _fftCrossCorrelatePrecomputed(audioFft, sub, maxLag);
    final lagCount = scores.length;
    var bestLag = 0;
    var bestScore = -double.infinity;
    for (var idx = 0; idx < lagCount; idx++) {
      if (scores[idx] > bestScore) {
        bestScore = scores[idx];
        bestLag = idx - maxLag;
      }
    }

    final excludeRadius = math.min<int>(
      (2000 / frameMs).round(),
      math.max<int>(1, maxLag ~/ 3),
    );
    var bgSum = 0.0;
    var bgCount = 0;
    for (var idx = 0; idx < lagCount; idx++) {
      if ((idx - maxLag - bestLag).abs() > excludeRadius) {
        bgSum += scores[idx];
        bgCount++;
      }
    }
    final useAll = bgCount < 5;
    if (useAll) {
      bgSum = 0.0;
      for (var idx = 0; idx < lagCount; idx++) {
        bgSum += scores[idx];
      }
      bgCount = lagCount;
    }
    final bgMean = bgSum / bgCount;
    var varSum = 0.0;
    for (var idx = 0; idx < lagCount; idx++) {
      if (useAll || (idx - maxLag - bestLag).abs() > excludeRadius) {
        final d = scores[idx] - bgMean;
        varSum += d * d;
      }
    }
    final bgStdDev = math.sqrt(varSum / bgCount);
    final zScore = bgStdDev > 1e-9 ? (bestScore - bgMean) / bgStdDev : 0.0;
    return (
      bestLag: bestLag,
      bestScore: bestScore,
      bgMean: bgMean,
      bgStdDev: bgStdDev,
      zScore: zScore,
    );
  }

  static Float64List? _rasterizeNormalizedCues({
    required List<ParsedSubtitleCue> cues,
    required int n,
    required int frameMs,
    double scale = 1.0,
  }) {
    final sub = Float64List(n);
    var activeFrames = 0;
    for (final cue in cues) {
      final sf = ((cue.startMs * scale) / frameMs).floor();
      final ef = ((cue.endMs * scale) / frameMs).ceil();
      if (ef <= 0 || sf >= n) continue;
      final cs = sf.clamp(0, n);
      final ce = ef.clamp(0, n);
      for (var i = cs; i < ce; i++) {
        if (sub[i] == 0.0) {
          sub[i] = 1.0;
          activeFrames++;
        }
      }
    }
    if (activeFrames == 0 || activeFrames >= n) return null;
    final subMean = activeFrames / n;
    var sumSq = 0.0;
    for (var i = 0; i < n; i++) {
      final c = sub[i] - subMean;
      sub[i] = c;
      sumSq += c * c;
    }
    final rms = math.sqrt(sumSq / n);
    if (rms < 1e-9) return null;
    for (var i = 0; i < n; i++) {
      sub[i] /= rms;
    }
    return sub;
  }

  static double _correlationWithAudio({
    required Float64List audio,
    required List<ParsedSubtitleCue> cues,
    required int frameMs,
  }) {
    final n = audio.length;
    final sub = _rasterizeNormalizedCues(cues: cues, n: n, frameMs: frameMs);
    if (sub == null) return 0.0;
    var dot = 0.0;
    for (var i = 0; i < n; i++) {
      dot += audio[i] * sub[i];
    }
    return dot / n;
  }

  /// Computes `R(lag) = (1/n) * sum_t audio[t + lag] * sub[t]` for
  /// `lag in [-maxLag, +maxLag]` in `O(N log N)` using a precomputed forward
  /// `FFT(audio)`.
  static Float64List _fftCrossCorrelatePrecomputed(
    _PrecomputedAudioFft audioFft,
    Float64List sub,
    int maxLag,
  ) {
    final n = audioFft.n;
    final fftSize = audioFft.fftSize;
    final aRe = audioFft.re;
    final aIm = audioFft.im;
    final bRe = Float64List(fftSize);
    final bIm = Float64List(fftSize);
    for (var i = 0; i < n; i++) {
      bRe[i] = sub[i];
    }

    _fftInPlace(bRe, bIm, false);

    // Multiply A * conj(B) in-place into (bRe, bIm) to avoid extra allocations.
    for (var i = 0; i < fftSize; i++) {
      final ar = aRe[i];
      final ai = aIm[i];
      final br = bRe[i];
      final bi = -bIm[i];
      bRe[i] = ar * br - ai * bi;
      bIm[i] = ar * bi + ai * br;
    }

    _fftInPlace(bRe, bIm, true);

    final out = Float64List(maxLag * 2 + 1);
    for (var idx = 0; idx < out.length; idx++) {
      final lag = idx - maxLag;
      final fftIdx = lag >= 0 ? lag : (fftSize + lag);
      out[idx] = bRe[fftIdx] / n;
    }
    return out;
  }

  static void _fftInPlace(Float64List re, Float64List im, bool inverse) {
    final n = re.length;
    // Bit-reversal permutation.
    var j = 0;
    for (var i = 1; i < n; i++) {
      var bit = n >> 1;
      while ((j & bit) != 0) {
        j ^= bit;
        bit >>= 1;
      }
      j ^= bit;
      if (i < j) {
        final tr = re[i];
        re[i] = re[j];
        re[j] = tr;
        final ti = im[i];
        im[i] = im[j];
        im[j] = ti;
      }
    }

    final sign = inverse ? 1.0 : -1.0;
    for (var len = 2; len <= n; len <<= 1) {
      final half = len >> 1;
      final angle = sign * (2.0 * math.pi / len);
      final wStepRe = math.cos(angle);
      final wStepIm = math.sin(angle);
      for (var i = 0; i < n; i += len) {
        var wRe = 1.0;
        var wIm = 0.0;
        for (var k = 0; k < half; k++) {
          final even = i + k;
          final odd = even + half;
          final uRe = re[even];
          final uIm = im[even];
          final vRe = re[odd] * wRe - im[odd] * wIm;
          final vIm = re[odd] * wIm + im[odd] * wRe;
          re[even] = uRe + vRe;
          im[even] = uIm + vIm;
          re[odd] = uRe - vRe;
          im[odd] = uIm - vIm;
          final nextRe = wRe * wStepRe - wIm * wStepIm;
          wIm = wRe * wStepIm + wIm * wStepRe;
          wRe = nextRe;
        }
      }
    }

    if (inverse) {
      for (var i = 0; i < n; i++) {
        re[i] /= n;
        im[i] /= n;
      }
    }
  }

  static List<SubtitleTimelineSegment> _runAlassDp({
    required List<ParsedSubtitleCue> cues,
    required double scale,
    required int centerOffsetMs,
    required int dpRangeMs,
    required int dpStepMs,
    required double splitPenalty,
    required int frameMs,
    required int n,
    required Float64List dpPrefix,
  }) {
    final m = cues.length;
    final halfS = dpRangeMs ~/ dpStepMs;
    final stateCount = halfS * 2 + 1;
    final stateOffsetsMs = Int32List(stateCount);
    final stateShiftFrames = Int32List(stateCount);
    for (var s = 0; s < stateCount; s++) {
      final offMs = centerOffsetMs + (s - halfS) * dpStepMs;
      stateOffsetsMs[s] = offMs;
      stateShiftFrames[s] = (offMs / frameMs).round();
    }

    var prev = Float64List(stateCount);
    var curr = Float64List(stateCount);
    final backPtr = Uint16List(m * stateCount);
    final prevBestState = Int32List(m);

    final cueStartFrames = Int32List(m);
    final cueEndFrames = Int32List(m);
    for (var i = 0; i < m; i++) {
      final c = cues[i];
      final sf = ((c.startMs * scale) / frameMs).floor();
      final rawEf = ((c.endMs * scale) / frameMs).ceil();
      cueStartFrames[i] = sf;
      cueEndFrames[i] =
          math.min<int>(math.max<int>(sf + 1, rawEf), sf + _maxCueDpFrames);
    }

    double cueScore(int cueIdx, int stateIdx) {
      final sf = cueStartFrames[cueIdx];
      final ef = cueEndFrames[cueIdx];
      final dur = ef - sf;
      final shift = stateShiftFrames[stateIdx];
      final aStart = sf + shift;
      final aEnd = ef + shift;
      if (aEnd <= 0 || aStart >= n) {
        return -_silencePenaltyWeight * dur;
      }
      final cs = aStart < 0 ? 0 : (aStart > n ? n : aStart);
      final ce = aEnd < 0 ? 0 : (aEnd > n ? n : aEnd);
      final outside = dur - (ce - cs);
      return (dpPrefix[ce] - dpPrefix[cs]) - _silencePenaltyWeight * outside;
    }

    var prevBestVal = -double.infinity;
    var prevBestIdx = halfS;
    for (var s = 0; s < stateCount; s++) {
      final sc = cueScore(0, s);
      prev[s] = sc;
      if (sc > prevBestVal) {
        prevBestVal = sc;
        prevBestIdx = s;
      }
    }
    prevBestState[0] = prevBestIdx;

    for (var i = 1; i < m; i++) {
      final switchBase = prevBestVal - splitPenalty;
      final rowOff = i * stateCount;
      var bestVal = -double.infinity;
      var bestIdx = prevBestIdx;
      for (var s = 0; s < stateCount; s++) {
        final stay = prev[s];
        final double base;
        if (stay >= switchBase) {
          base = stay;
          backPtr[rowOff + s] = s;
        } else {
          base = switchBase;
          backPtr[rowOff + s] = prevBestIdx;
        }
        final val = base + cueScore(i, s);
        curr[s] = val;
        if (val > bestVal) {
          bestVal = val;
          bestIdx = s;
        }
      }
      prevBestVal = bestVal;
      prevBestIdx = bestIdx;
      prevBestState[i] = bestIdx;
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }

    final states = Int32List(m);
    var curState = prevBestState[m - 1];
    states[m - 1] = curState;
    for (var i = m - 1; i >= 1; i--) {
      curState = backPtr[i * stateCount + curState];
      states[i - 1] = curState;
    }

    final segments = <SubtitleTimelineSegment>[];
    var runStart = 0;
    for (var i = 1; i <= m; i++) {
      if (i == m || states[i] != states[runStart]) {
        segments.add(
          SubtitleTimelineSegment(
            startCueIndex: cues[runStart].index,
            endCueIndex: cues[i - 1].index,
            offsetMs: stateOffsetsMs[states[runStart]],
          ),
        );
        runStart = i;
      }
    }
    return segments;
  }

  static List<SubtitleTimelineSegment> _mergeAndRefineSegments({
    required List<ParsedSubtitleCue> cues,
    required List<SubtitleTimelineSegment> segments,
    required double scale,
    required AudioSpeechEnvelope envelope,
    required Float64List dpPrefix,
  }) {
    final cuePosByIndex = <int, int>{
      for (var i = 0; i < cues.length; i++) cues[i].index: i,
    };
    int segCount(SubtitleTimelineSegment seg) {
      final a = cuePosByIndex[seg.startCueIndex] ?? 0;
      final b = cuePosByIndex[seg.endCueIndex] ?? a;
      return math.max<int>(1, b - a + 1);
    }

    final working = List<SubtitleTimelineSegment>.of(segments);

    // 1. Absorb tiny island segments (adaptive: < 15 cues on full episodes,
    //    < 5 on short clips) into neighboring segments.
    final minIslandCues = cues.length >= 40 ? 15 : 5;
    var changed = true;
    while (changed && working.length > 1) {
      changed = false;
      for (var i = 0; i < working.length; i++) {
        if (segCount(working[i]) < minIslandCues) {
          if (i == 0) {
            working[1] = SubtitleTimelineSegment(
              startCueIndex: working[0].startCueIndex,
              endCueIndex: working[1].endCueIndex,
              offsetMs: working[1].offsetMs,
            );
            working.removeAt(0);
          } else if (i == working.length - 1) {
            working[i - 1] = SubtitleTimelineSegment(
              startCueIndex: working[i - 1].startCueIndex,
              endCueIndex: working[i].endCueIndex,
              offsetMs: working[i - 1].offsetMs,
            );
            working.removeAt(i);
          } else {
            final left = working[i - 1];
            final right = working[i + 1];
            final mergeLeft = (working[i].offsetMs - left.offsetMs).abs() <=
                (working[i].offsetMs - right.offsetMs).abs();
            if (mergeLeft) {
              working[i - 1] = SubtitleTimelineSegment(
                startCueIndex: left.startCueIndex,
                endCueIndex: working[i].endCueIndex,
                offsetMs: left.offsetMs,
              );
            } else {
              working[i + 1] = SubtitleTimelineSegment(
                startCueIndex: working[i].startCueIndex,
                endCueIndex: right.endCueIndex,
                offsetMs: right.offsetMs,
              );
            }
            working.removeAt(i);
          }
          changed = true;
          break;
        }
      }
    }

    // 2. Fine-lock each segment offset in ±300 ms at 50 ms step.
    for (var i = 0; i < working.length; i++) {
      final seg = working[i];
      final segCues = cues
          .where((c) => c.index >= seg.startCueIndex && c.index <= seg.endCueIndex)
          .toList(growable: false);
      if (segCues.isEmpty) continue;
      final refined = _refineOffsetMs(
        cues: segCues,
        scale: scale,
        initialOffsetMs: seg.offsetMs,
        envelope: envelope,
        dpPrefix: dpPrefix,
        rangeMs: 1200,
        stepMs: 50,
      );
      working[i] = SubtitleTimelineSegment(
        startCueIndex: seg.startCueIndex,
        endCueIndex: seg.endCueIndex,
        offsetMs: refined,
      );
    }

    // 3. Merge adjacent segments whose refined offsets are within <= 300 ms.
    final merged = <SubtitleTimelineSegment>[];
    for (final seg in working) {
      if (merged.isEmpty) {
        merged.add(seg);
        continue;
      }
      final prev = merged.last;
      if ((prev.offsetMs - seg.offsetMs).abs() <= 300) {
        final w1 = segCount(prev);
        final w2 = segCount(seg);
        final avg = ((prev.offsetMs * w1 + seg.offsetMs * w2) / (w1 + w2)).round();
        merged[merged.length - 1] = SubtitleTimelineSegment(
          startCueIndex: prev.startCueIndex,
          endCueIndex: seg.endCueIndex,
          offsetMs: avg,
        );
      } else {
        merged.add(seg);
      }
    }
    return merged;
  }

  static int _refineOffsetMs({
    required List<ParsedSubtitleCue> cues,
    required double scale,
    required int initialOffsetMs,
    required AudioSpeechEnvelope envelope,
    required Float64List dpPrefix,
    required int rangeMs,
    required int stepMs,
  }) {
    var bestOffset = initialOffsetMs;
    var bestScore = -double.infinity;
    final useSpans = envelope.speechSpans.isNotEmpty;
    final frameMs = envelope.frameMs;
    final n = envelope.levels.length;

    for (var delta = -rangeMs; delta <= rangeMs; delta += stepMs) {
      final off = initialOffsetMs + delta;
      final score = useSpans
          ? _scoreCuesAgainstSpans(cues, scale, off, envelope.speechSpans)
          : _scoreCuesAgainstPrefix(cues, scale, off, frameMs, n, dpPrefix);
      if (score > bestScore ||
          (score == bestScore && off.abs() < bestOffset.abs())) {
        bestScore = score;
        bestOffset = off;
      }
    }
    return bestOffset;
  }

  static double _scoreCuesAgainstSpans(
    List<ParsedSubtitleCue> cues,
    double scale,
    int offsetMs,
    List<AudioSpeechSpan> spans,
  ) {
    // Real TV/film subtitles routinely hold 300..700ms after speech ends, and
    // BGM/ambience causes VAD spans to trail off early. Pure interval overlap
    // therefore forms a 500..1200ms flat plateau biased early. Anchoring each
    // cue's start onto the onset of its overlapping VAD span resolves the
    // plateau sharply onto true speech onset without hurting split or SDH cues.
    const onsetRadiusMs = 450;
    const onsetBonusMs = 450.0;
    var score = 0.0;
    var spIdx = 0;
    for (final c in cues) {
      final cs = (c.startMs * scale).round() + offsetMs;
      final rawEnd = (c.endMs * scale).round() + offsetMs;
      final ce = math.min<int>(math.max<int>(cs + 1, rawEnd), cs + 8000);
      final dur = ce - cs;
      while (spIdx < spans.length && spans[spIdx].endMs <= cs) {
        spIdx++;
      }
      var overlap = 0;
      var bestOnsetDist = onsetRadiusMs + 1;
      var k = spIdx;
      while (k < spans.length && spans[k].startMs < ce) {
        final span = spans[k];
        final lo = math.max<int>(cs, span.startMs);
        final hi = math.min<int>(ce, span.endMs);
        if (hi > lo) {
          overlap += hi - lo;
          final dist = (cs - span.startMs).abs();
          if (dist < bestOnsetDist) {
            bestOnsetDist = dist;
          }
        }
        k++;
      }
      score += overlap - _silencePenaltyWeight * (dur - overlap);
      if (bestOnsetDist < onsetRadiusMs) {
        score += onsetBonusMs * (1.0 - bestOnsetDist / onsetRadiusMs);
      }
    }
    return score;
  }

  static double _scoreCuesAgainstPrefix(
    List<ParsedSubtitleCue> cues,
    double scale,
    int offsetMs,
    int frameMs,
    int n,
    Float64List dpPrefix,
  ) {
    final shift = (offsetMs / frameMs).round();
    var score = 0.0;
    for (final c in cues) {
      final sf = ((c.startMs * scale) / frameMs).floor();
      final rawEf = ((c.endMs * scale) / frameMs).ceil();
      final ef = math.min<int>(math.max<int>(sf + 1, rawEf), sf + _maxCueDpFrames);
      final dur = ef - sf;
      final aStart = sf + shift;
      final aEnd = ef + shift;
      if (aEnd <= 0 || aStart >= n) {
        score -= _silencePenaltyWeight * dur;
        continue;
      }
      final cs = aStart.clamp(0, n);
      final ce = aEnd.clamp(0, n);
      score += (dpPrefix[ce] - dpPrefix[cs]) -
          _silencePenaltyWeight * (dur - (ce - cs));
    }
    return score;
  }

  static double _scoreSegmentsWithDpPrefix({
    required List<ParsedSubtitleCue> cues,
    required List<SubtitleTimelineSegment> segments,
    required double scale,
    required int frameMs,
    required int n,
    required Float64List dpPrefix,
  }) {
    var total = 0.0;
    for (final seg in segments) {
      final segCues = cues
          .where((c) => c.index >= seg.startCueIndex && c.index <= seg.endCueIndex)
          .toList(growable: false);
      total += _scoreCuesAgainstPrefix(
        segCues,
        scale,
        seg.offsetMs,
        frameMs,
        n,
        dpPrefix,
      );
    }
    return total;
  }

  static double _computeSpeechOverlapRatio(
    List<ParsedSubtitleCue> alignedCues,
    AudioSpeechEnvelope envelope,
  ) {
    if (alignedCues.isEmpty) return 0.0;
    final n = envelope.levels.length;
    final frameMs = envelope.frameMs;
    if (envelope.speechSpans.isNotEmpty) {
      var totalDur = 0;
      var overlap = 0;
      var spIdx = 0;
      final spans = envelope.speechSpans;
      for (final c in alignedCues) {
        final cs = math.max<int>(0, c.startMs);
        final ce = math.max<int>(cs, c.endMs);
        totalDur += ce - cs;
        while (spIdx < spans.length && spans[spIdx].endMs <= cs) {
          spIdx++;
        }
        var k = spIdx;
        while (k < spans.length && spans[k].startMs < ce) {
          final lo = math.max<int>(cs, spans[k].startMs);
          final hi = math.min<int>(ce, spans[k].endMs);
          if (hi > lo) overlap += hi - lo;
          k++;
        }
      }
      return totalDur > 0 ? overlap / totalDur : 0.0;
    }

    var totalF = 0;
    var activeF = 0;
    for (final c in alignedCues) {
      final sf = (c.startMs / frameMs).floor().clamp(0, n);
      final ef = (c.endMs / frameMs).ceil().clamp(0, n);
      for (var i = sf; i < ef; i++) {
        totalF++;
        if (envelope.levels[i] >= 128) activeF++;
      }
    }
    return totalF > 0 ? activeF / totalF : 0.0;
  }
}
