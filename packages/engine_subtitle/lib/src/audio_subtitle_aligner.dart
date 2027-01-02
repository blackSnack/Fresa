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

/// Target short-window descriptor for subtitle-driven sparse multi-anchor
/// audio extraction (#263).
final class AudioProbeWindow {
  const AudioProbeWindow({
    required this.targetStartMs,
    required this.durationMs,
  });

  final int targetStartMs;
  final int durationMs;

  int get targetEndMs => targetStartMs + durationMs;

  Map<String, dynamic> toJson() => <String, dynamic>{
        't': targetStartMs,
        'd': durationMs,
      };

  factory AudioProbeWindow.fromJson(Map<String, dynamic> json) =>
      AudioProbeWindow(
        targetStartMs: (json['t'] as num?)?.toInt() ?? 0,
        durationMs: (json['d'] as num?)?.toInt() ?? 0,
      );
}

/// Primary + adaptive fallback sparse probe window schedule.
final class AudioProbePlan {
  const AudioProbePlan({
    required this.primary,
    required this.fallback,
  });

  static const AudioProbePlan empty = AudioProbePlan(
    primary: <AudioProbeWindow>[],
    fallback: <AudioProbeWindow>[],
  );

  final List<AudioProbeWindow> primary;
  final List<AudioProbeWindow> fallback;

  bool get isEmpty => primary.isEmpty;
}

/// Extracted speech-activity spans for a single sparse audio window, anchored
/// at its actual decoded timeline origin [startMs] (milliseconds).
final class AudioSpeechWindow {
  const AudioSpeechWindow({
    required this.startMs,
    required this.durationMs,
    required this.speechSpans,
    this.isNeuralVad = true,
  });

  final int startMs;
  final int durationMs;

  /// Absolute media-timeline speech spans inside `[startMs, startMs + durationMs]`.
  final List<AudioSpeechSpan> speechSpans;
  final bool isNeuralVad;

  int get endMs => startMs + durationMs;

  double get speechCoverageRatio {
    if (durationMs <= 0 || speechSpans.isEmpty) return 0.0;
    var sum = 0;
    for (final s in speechSpans) {
      final lo = math.max<int>(startMs, s.startMs);
      final hi = math.min<int>(endMs, s.endMs);
      if (hi > lo) sum += hi - lo;
    }
    return (sum / durationMs).clamp(0.0, 1.0);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'startMs': startMs,
        'durationMs': durationMs,
        'isNeuralVad': isNeuralVad,
        'spans': speechSpans.map((s) => s.toJson()).toList(growable: false),
      };

  factory AudioSpeechWindow.fromJson(Map<String, dynamic> json) {
    final rawSpans = json['spans'];
    return AudioSpeechWindow(
      startMs: (json['startMs'] as num?)?.toInt() ?? 0,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      isNeuralVad: (json['isNeuralVad'] as bool?) ?? true,
      speechSpans: rawSpans is List
          ? rawSpans
              .whereType<Map<String, dynamic>>()
              .map(AudioSpeechSpan.fromJson)
              .toList(growable: false)
          : const <AudioSpeechSpan>[],
    );
  }
}

/// Compact fixed-frame speech energy / VAD probability envelope (`0..255` per
/// [frameMs] window), optionally accompanied by exact millisecond [speechSpans]
/// or sparse [probeWindows].
final class AudioSpeechEnvelope {
  const AudioSpeechEnvelope({
    required this.frameMs,
    required this.levels,
    this.speechSpans = const <AudioSpeechSpan>[],
    this.isNeuralVad = false,
    this.probeWindows = const <AudioSpeechWindow>[],
  });

  final int frameMs;
  final Uint8List levels;
  final List<AudioSpeechSpan> speechSpans;
  final bool isNeuralVad;
  final List<AudioSpeechWindow> probeWindows;

  bool get isSparse => probeWindows.isNotEmpty;

  int get durationMs {
    if (probeWindows.isNotEmpty) {
      var maxEnd = 0;
      for (final w in probeWindows) {
        if (w.endMs > maxEnd) maxEnd = w.endMs;
      }
      return maxEnd;
    }
    return levels.length * frameMs;
  }

  /// Builds a sparse multi-window envelope from independently decoded short
  /// anchor windows without allocating a dense full-episode frame buffer.
  factory AudioSpeechEnvelope.fromProbeWindows(
    List<AudioSpeechWindow> windows, {
    int frameMs = 100,
  }) {
    final safeFrameMs = math.max<int>(10, frameMs);
    final normalized = <AudioSpeechWindow>[];
    final allSpans = <AudioSpeechSpan>[];
    for (final w in windows) {
      if (w.durationMs <= 0) continue;
      final wStart = math.max<int>(0, w.startMs);
      final wEnd = wStart + w.durationMs;
      final valid = <AudioSpeechSpan>[];
      for (final s in w.speechSpans) {
        final lo = math.max<int>(wStart, s.startMs);
        final hi = math.min<int>(wEnd, s.endMs);
        if (hi > lo) {
          valid.add(AudioSpeechSpan(startMs: lo, endMs: hi));
        }
      }
      valid.sort((a, b) => a.startMs.compareTo(b.startMs));
      final merged = <AudioSpeechSpan>[];
      for (final s in valid) {
        if (merged.isEmpty || s.startMs > merged.last.endMs) {
          merged.add(s);
        } else if (s.endMs > merged.last.endMs) {
          merged[merged.length - 1] = AudioSpeechSpan(
            startMs: merged.last.startMs,
            endMs: s.endMs,
          );
        }
      }
      normalized.add(
        AudioSpeechWindow(
          startMs: wStart,
          durationMs: w.durationMs,
          speechSpans: merged,
          isNeuralVad: w.isNeuralVad,
        ),
      );
      allSpans.addAll(merged);
    }
    normalized.sort((a, b) => a.startMs.compareTo(b.startMs));
    allSpans.sort((a, b) => a.startMs.compareTo(b.startMs));
    return AudioSpeechEnvelope(
      frameMs: safeFrameMs,
      levels: Uint8List(0),
      speechSpans: allSpans,
      isNeuralVad: normalized.any((w) => w.isNeuralVad),
      probeWindows: normalized,
    );
  }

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
    this.diagnosticSummary = '',
  });

  final SubtitleTimelineMap timelineMap;
  final int globalOffsetMs;
  final double scale;
  final int segmentCount;
  final double confidence;
  final double speechOverlapRatio;
  final bool isReliable;

  /// Non-PII numeric diagnostics (`mode`, `score`, `z`, `overlap`, per-window
  /// lags/z-scores) for cross-platform parity verification.
  final String diagnosticSummary;
}

/// Platform seam extracting a full-file or sparse multi-anchor speech-activity
/// envelope from media.
abstract interface class MediaAudioEnvelopeExtractor {
  Future<Result<AudioSpeechEnvelope, EchoError>> extractSpeechEnvelope({
    required String sourceUri,
    int frameMs = 100,
    int maxDurationMs = 0,
    Map<String, String>? httpHeaders,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    List<AudioProbeWindow> probeWindows = const <AudioProbeWindow>[],
    List<AudioProbeWindow> fallbackProbeWindows = const <AudioProbeWindow>[],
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
  static const int sparseMinMediaDurationMs = 180000; // 3 minutes
  static const int sparseDefaultWindowDurationMs = 40000; // 40 seconds
  static const List<double> _onsetKernel = <double>[
    0.18,
    0.50,
    0.85,
    1.0,
    0.85,
    0.50,
    0.18,
  ];
  static const int _onsetKernelHalf = 3;
  static final RegExp _cjkCharRegex =
      RegExp(r'[\u3040-\u30FF\u3400-\u9FFF\uAC00-\uD7AF]');
  static final RegExp _sdhOnlyCueRegex =
      RegExp(r'^[\s\[\]\(\)♪♫★☆\-\.,!\?:;…]+$');

  static bool _isSdhOnlyCue(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return true;
    final stripped = trimmed
        .replaceAll(RegExp(r'\[[^\]]*\]'), '')
        .replaceAll(RegExp(r'\([^\)]*\)'), '')
        .replaceAll(RegExp(r'[♪♫]'), '')
        .trim();
    return stripped.isEmpty || _sdhOnlyCueRegex.hasMatch(stripped);
  }

  static List<ParsedSubtitleCue> _filterDialogueCues(
    List<ParsedSubtitleCue> cues,
  ) {
    final dialogue = cues
        .where((c) => !_isSdhOnlyCue(c.text))
        .toList(growable: false);
    return dialogue.length >= 12 ? dialogue : cues;
  }

  /// Plans subtitle-driven sparse multi-anchor probe windows for long media
  /// (`>= 3 minutes`).
  ///
  /// Returns [AudioProbePlan.empty] for short clips so callers keep the fast
  /// single-pass full decode path.
  static AudioProbePlan planProbeWindows({
    required List<ParsedSubtitleCue> cues,
    int? mediaDurationMs,
    int windowDurationMs = sparseDefaultWindowDurationMs,
  }) {
    if (cues.length < 15 || windowDurationMs < 5000) {
      return AudioProbePlan.empty;
    }
    final scoring = _prepareCuesForScoring(cues);
    if (scoring.isEmpty) return AudioProbePlan.empty;
    final lastCueEnd = scoring.last.endMs;
    final effectiveDurationMs = (mediaDurationMs != null && mediaDurationMs > 0)
        ? math.min<int>(mediaDurationMs, math.max<int>(lastCueEnd, mediaDurationMs))
        : lastCueEnd;
    final anchorSpanMs = (mediaDurationMs != null && mediaDurationMs > 0)
        ? math.min<int>(mediaDurationMs, lastCueEnd)
        : lastCueEnd;
    if (effectiveDurationMs < sparseMinMediaDurationMs ||
        anchorSpanMs < sparseMinMediaDurationMs) {
      return AudioProbePlan.empty;
    }

    final dialogueCues = scoring
        .where((c) => !_isSdhOnlyCue(c.text))
        .toList(growable: false);
    final activeCues = dialogueCues.length >= 12 ? dialogueCues : scoring;

    final safeMinStart = math.max<int>(
      15000,
      (anchorSpanMs * 0.08).round(),
    );
    final safeMaxStart = math.min<int>(
      anchorSpanMs - windowDurationMs - 10000,
      (anchorSpanMs * 0.92).round() - windowDurationMs,
    );
    if (safeMaxStart <= safeMinStart) {
      return AudioProbePlan.empty;
    }

    AudioProbeWindow pickBestInZone(
      double zoneStartFrac,
      double zoneEndFrac,
      List<AudioProbeWindow> alreadyPicked,
    ) {
      final rawLo = (anchorSpanMs * zoneStartFrac).round();
      final rawHi = (anchorSpanMs * zoneEndFrac).round() - windowDurationMs;
      final lo = rawLo.clamp(safeMinStart, safeMaxStart);
      final hi = rawHi.clamp(lo, safeMaxStart);
      const step = 5000;
      var bestStart = ((lo + hi) ~/ 2).clamp(safeMinStart, safeMaxStart);
      var bestScore = -double.infinity;

      for (var start = lo; start <= hi; start += step) {
        final end = start + windowDurationMs;
        var overlapsExisting = false;
        for (final prev in alreadyPicked) {
          if ((start - prev.targetStartMs).abs() < windowDurationMs + 15000) {
            overlapsExisting = true;
            break;
          }
        }
        if (overlapsExisting) continue;

        var activeMs = 0;
        var cueCount = 0;
        final gaps = <int>[];
        var prevEnd = -1;
        for (final c in activeCues) {
          if (c.endMs <= start) continue;
          if (c.startMs >= end) break;
          final cs = math.max<int>(start, c.startMs);
          final ce = math.min<int>(end, c.endMs);
          if (ce <= cs) continue;
          activeMs += ce - cs;
          cueCount++;
          if (prevEnd >= 0 && cs > prevEnd) {
            gaps.add(cs - prevEnd);
          }
          if (ce > prevEnd) prevEnd = ce;
        }
        final ratio = activeMs / windowDurationMs;
        // Ideal speech ratio ~0.50: maximizes autocorrelation contrast.
        final ratioScore = ratio < 0.15
            ? -2.0 + ratio
            : (1.0 - (ratio - 0.50).abs() * 1.8);
        final transitionScore = math.min<double>(cueCount / 8.0, 1.5);
        var gapVarietyScore = 0.0;
        if (gaps.length >= 2) {
          final meanGap =
              gaps.reduce((a, b) => a + b) / gaps.length;
          var variance = 0.0;
          for (final g in gaps) {
            final d = g - meanGap;
            variance += d * d;
          }
          gapVarietyScore = math.min<double>(
            math.sqrt(variance / gaps.length) / 1500.0,
            1.0,
          );
        }
        final score = ratioScore * 2.0 + transitionScore + gapVarietyScore;
        if (score > bestScore) {
          bestScore = score;
          bestStart = start;
        }
      }
      return AudioProbeWindow(
        targetStartMs: bestStart,
        durationMs: windowDurationMs,
      );
    }

    final primary = <AudioProbeWindow>[];
    primary.add(pickBestInZone(0.12, 0.28, primary));
    primary.add(pickBestInZone(0.42, 0.58, primary));
    primary.add(pickBestInZone(0.72, 0.88, primary));
    primary.sort((a, b) => a.targetStartMs.compareTo(b.targetStartMs));

    final fallback = <AudioProbeWindow>[];
    fallback.add(pickBestInZone(0.28, 0.42, <AudioProbeWindow>[...primary, ...fallback]));
    fallback.add(pickBestInZone(0.58, 0.72, <AudioProbeWindow>[...primary, ...fallback]));
    fallback.sort((a, b) => a.targetStartMs.compareTo(b.targetStartMs));

    return AudioProbePlan(primary: primary, fallback: fallback);
  }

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

  /// Trims excessive trailing reading-hold durations on non-overlapping SRT
  /// cues (e.g. short 1–3 word lines held 2.5–3.5 s on screen) using
  /// [estimateSpeechDurationCapMs]. Returns `null` when no cue is shortened.
  static List<ParsedSubtitleCue>? _capExcessiveReadingHoldForScoring(
    List<ParsedSubtitleCue> cues,
  ) {
    var trimmedCount = 0;
    final out = <ParsedSubtitleCue>[];
    for (final cur in cues) {
      final safeStart = math.max<int>(0, cur.startMs);
      var safeEnd = math.max<int>(safeStart + 80, cur.endMs);
      if (cur.text.trim().isNotEmpty) {
        final capMs = math.max<int>(1000, estimateSpeechDurationCapMs(cur.text));
        if (safeEnd - safeStart > capMs) {
          safeEnd = safeStart + capMs;
          trimmedCount++;
        }
      }
      out.add(cur.copyWith(startMs: safeStart, endMs: safeEnd));
    }
    return trimmedCount > 0 ? out : null;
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
    if (envelope.probeWindows.isNotEmpty) {
      return _alignSparseWindows(
        envelope: envelope,
        cues: cues,
        maxShiftMs: maxShiftMs,
        allowFramerateScaling: allowFramerateScaling,
      );
    }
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

    // Prepare de-overlapped + rolling-hold-capped scoring cues and strip
    // SDH-only non-speech annotations ([Music], etc.) during scoring while
    // keeping full cue index span intact for timeline segments.
    final preparedCues = _prepareCuesForScoring(cues);
    final scoringCues = _filterDialogueCues(preparedCues);

    // Phase 1: FFT global lag search for scale=1.0, then optional common fps ratios.
    // Precompute forward FFT(audio) once and reuse across all candidate scales.
    final precomputedAudioFft = _precomputeAudioFft(audio);
    final primaryResult = _alignFullWithScoringCues(
      envelope: envelope,
      audio: audio,
      dpPrefix: dpPrefix,
      precomputedAudioFft: precomputedAudioFft,
      scoringCues: scoringCues,
      frameMs: frameMs,
      n: n,
      maxLag: maxLag,
      maxShiftMs: maxShiftMs,
      allowFramerateScaling: allowFramerateScaling,
      allowSplits: allowSplits,
      splitPenaltySec: splitPenaltySec,
    );
    if (primaryResult.isReliable ||
        (!envelope.isNeuralVad && envelope.speechSpans.isEmpty)) {
      return primaryResult;
    }

    // Fallback for non-overlapping SRTs with heavy reading hold on short
    // utterances (e.g. 0.7s spoken "Wait." held 2.8s on screen), reusing the
    // already-computed FFT(audio) without mutating raw cue timestamps.
    final cappedCues = _capExcessiveReadingHoldForScoring(scoringCues);
    if (cappedCues == null) return primaryResult;
    final cappedResult = _alignFullWithScoringCues(
      envelope: envelope,
      audio: audio,
      dpPrefix: dpPrefix,
      precomputedAudioFft: precomputedAudioFft,
      scoringCues: cappedCues,
      frameMs: frameMs,
      n: n,
      maxLag: maxLag,
      maxShiftMs: maxShiftMs,
      allowFramerateScaling: allowFramerateScaling,
      allowSplits: allowSplits,
      splitPenaltySec: splitPenaltySec,
    );
    return cappedResult.isReliable ? cappedResult : primaryResult;
  }

  static AudioTimelineAlignResult _alignFullWithScoringCues({
    required AudioSpeechEnvelope envelope,
    required Float64List audio,
    required Float64List dpPrefix,
    required _PrecomputedAudioFft precomputedAudioFft,
    required List<ParsedSubtitleCue> scoringCues,
    required int frameMs,
    required int n,
    required int maxLag,
    required int maxShiftMs,
    required bool allowFramerateScaling,
    required bool allowSplits,
    required double splitPenaltySec,
  }) {
    const emptyMap = SubtitleTimelineMap(segments: <SubtitleTimelineSegment>[]);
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
      diagnosticSummary:
          'mode=full corr=${alignedCorr.toStringAsFixed(3)} '
          'z=${finalZ.toStringAsFixed(2)} overlap=${overlapRatio.toStringAsFixed(2)} '
          'lagMs=$globalOffsetMs refinedMs=$singleRefinedOffset '
          'segs=${segments.length} reliable=$reliable',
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

  /// Sparse multi-anchor alignment (Audio-Fixed, Subtitle-Sliding + Joint FFT
  /// Cross-Correlation + Multi-Window Consensus + Onset-Anchored Refinement).
  static AudioTimelineAlignResult _alignSparseWindows({
    required AudioSpeechEnvelope envelope,
    required List<ParsedSubtitleCue> cues,
    required int maxShiftMs,
    required bool allowFramerateScaling,
  }) {
    const emptyMap = SubtitleTimelineMap(segments: <SubtitleTimelineSegment>[]);
    const unreliable = AudioTimelineAlignResult(
      timelineMap: emptyMap,
      globalOffsetMs: 0,
      scale: 1.0,
      segmentCount: 0,
      confidence: 0,
      speechOverlapRatio: 0,
      isReliable: false,
    );

    final frameMs = math.max<int>(10, envelope.frameMs);
    final maxLag = (maxShiftMs / frameMs).round();
    if (cues.isEmpty || maxLag <= 0) return unreliable;

    final scoringCues = _prepareCuesForScoring(cues);
    if (scoringCues.isEmpty) return unreliable;
    final allOrderedCues = List<ParsedSubtitleCue>.of(scoringCues)
      ..sort((a, b) => a.index.compareTo(b.index));
    final orderedCues = _filterDialogueCues(allOrderedCues);

    // Prepare informative audio probe windows (skip silent/pure-music windows).
    final preparedWindows = <_PreparedSparseWindow>[];
    for (final w in envelope.probeWindows) {
      final prep = _prepareSparseWindow(w, frameMs: frameMs, maxLag: maxLag);
      if (prep != null) preparedWindows.add(prep);
    }
    if (preparedWindows.isEmpty) return unreliable;

    final baseEval = _evaluateSparseScale(
      windows: preparedWindows,
      cues: orderedCues,
      frameMs: frameMs,
      maxLag: maxLag,
      scale: 1.0,
    );
    var bestEval = baseEval;
    var bestScale = 1.0;

    final spanMs = preparedWindows.last.window.endMs -
        preparedWindows.first.window.startMs;
    final shouldTestFramerate = allowFramerateScaling &&
        preparedWindows.length >= 2 &&
        spanMs >= 180000 &&
        orderedCues.length >= 20 &&
        (baseEval == null ||
            baseEval.hasStrongDisagreement ||
            !baseEval.hasConsensus ||
            baseEval.jointZ < 5.5);

    if (shouldTestFramerate) {
      for (final scale in _commonFramerateScales) {
        final cand = _evaluateSparseScale(
          windows: preparedWindows,
          cues: orderedCues,
          frameMs: frameMs,
          maxLag: maxLag,
          scale: scale,
        );
        if (cand == null || !cand.hasConsensus || cand.hasStrongDisagreement) {
          continue;
        }
        final beatsBase = bestEval == null ||
            bestEval.hasStrongDisagreement ||
            !bestEval.hasConsensus ||
            (cand.jointScore > bestEval.jointScore * 1.15 &&
                cand.jointZ > bestEval.jointZ + 0.8);
        if (beatsBase) {
          bestEval = cand;
          bestScale = scale;
        }
      }
    }

    if (bestEval == null) return unreliable;
    // Fail-closed on mid-episode cut jumps / non-linear drifts when no standard
    // framerate scale resolves strong per-window disagreement.
    if (bestEval.hasStrongDisagreement || !bestEval.hasConsensus) {
      return AudioTimelineAlignResult(
        timelineMap: emptyMap,
        globalOffsetMs: 0,
        scale: 1.0,
        segmentCount: 0,
        confidence: bestEval.jointZ,
        speechOverlapRatio: 0,
        isReliable: false,
        diagnosticSummary:
            'mode=sparse reason=${bestEval.hasStrongDisagreement ? "disagree" : "no_consensus"} '
            'wins=${preparedWindows.length}/${envelope.probeWindows.length} '
            'score=${bestEval.jointScore.toStringAsFixed(3)} '
            'z=${bestEval.jointZ.toStringAsFixed(2)} '
            'cons=${bestEval.consensusIndices.length}/${preparedWindows.length} '
            'perWin=[${bestEval.perWindowSummary}]',
      );
    }

    final roughOffsetMs = bestEval.bestLag * frameMs;
    final consensusWindows = bestEval.consensusIndices
        .map((i) => preparedWindows[i].window)
        .toList(growable: false);
    final allConsensusSpans = <AudioSpeechSpan>[
      for (final w in consensusWindows) ...w.speechSpans,
    ]..sort((a, b) => a.startMs.compareTo(b.startMs));

    // Collect only cues relevant to the consensus probe windows (within ±2.5s
    // of the rough aligned window bounds) for onset-anchored fine refinement.
    final windowCues = <ParsedSubtitleCue>[];
    final seenCueIdx = <int>{};
    for (final w in consensusWindows) {
      final loAudio = w.startMs - 2500;
      final hiAudio = w.endMs + 2500;
      for (final c in orderedCues) {
        final cs = (c.startMs * bestScale).round() + roughOffsetMs;
        final ce = (c.endMs * bestScale).round() + roughOffsetMs;
        if (ce < loAudio || cs > hiAudio) continue;
        if (seenCueIdx.add(c.index)) {
          windowCues.add(c);
        }
      }
    }
    if (windowCues.isEmpty) return unreliable;

    var bestRefinedOffset = roughOffsetMs;
    var bestRefinedScore = -double.infinity;
    for (var delta = -1200; delta <= 1200; delta += 25) {
      final candOffset = roughOffsetMs + delta;
      final score = _scoreCuesAgainstSpans(
        windowCues,
        bestScale,
        candOffset,
        allConsensusSpans,
      );
      if (score > bestRefinedScore ||
          (score == bestRefinedScore &&
              candOffset.abs() < bestRefinedOffset.abs())) {
        bestRefinedScore = score;
        bestRefinedOffset = candOffset;
      }
    }

    // Verify majority of consensus windows refine closely around
    // bestRefinedOffset (tolerating an isolated noisy/BGM window while still
    // rejecting true structural cut splits).
    if (consensusWindows.length >= 2) {
      final perWinRefined = <int>[];
      for (final w in consensusWindows) {
        final localCues = <ParsedSubtitleCue>[];
        for (final c in orderedCues) {
          final cs = (c.startMs * bestScale).round() + bestRefinedOffset;
          final ce = (c.endMs * bestScale).round() + bestRefinedOffset;
          if (ce >= w.startMs - 1500 && cs <= w.endMs + 1500) {
            localCues.add(c);
          }
        }
        if (localCues.length < 2) continue;
        var localBestOff = bestRefinedOffset;
        var localBestScore = -double.infinity;
        for (var delta = -600; delta <= 600; delta += 25) {
          final off = bestRefinedOffset + delta;
          final sc = _scoreCuesAgainstSpans(
            localCues,
            bestScale,
            off,
            w.speechSpans,
          );
          if (sc > localBestScore) {
            localBestScore = sc;
            localBestOff = off;
          }
        }
        perWinRefined.add(localBestOff);
      }
      if (perWinRefined.length >= 2) {
        final agreeing = perWinRefined
            .where((off) => (off - bestRefinedOffset).abs() <= 400)
            .length;
        final requiredAgreeing =
            math.max<int>(2, (perWinRefined.length + 1) ~/ 2);
        if (agreeing < requiredAgreeing) {
          return AudioTimelineAlignResult(
            timelineMap: emptyMap,
            globalOffsetMs: 0,
            scale: 1.0,
            segmentCount: 0,
            confidence: bestEval.jointZ,
            speechOverlapRatio: 0,
            isReliable: false,
            diagnosticSummary:
                'mode=sparse reason=refine_spread '
                'wins=${preparedWindows.length}/${envelope.probeWindows.length} '
                'score=${bestEval.jointScore.toStringAsFixed(3)} '
                'z=${bestEval.jointZ.toStringAsFixed(2)} '
                'refinedMs=$bestRefinedOffset perWinRefined=$perWinRefined',
          );
        }
      }
    }

    // Compute speech overlap ratio restricted to cues inside consensus windows.
    var totalCueDur = 0;
    var totalOverlap = 0;
    for (final w in consensusWindows) {
      for (final c in orderedCues) {
        final cs = (c.startMs * bestScale).round() + bestRefinedOffset;
        final rawCe = math.max<int>(
          cs + 1,
          (c.endMs * bestScale).round() + bestRefinedOffset,
        );
        final capMs = estimateSpeechDurationCapMs(c.text);
        final ce = (rawCe - cs > capMs) ? (cs + capMs) : rawCe;
        final clippedS = math.max<int>(w.startMs, cs);
        final clippedE = math.min<int>(w.endMs, ce);
        if (clippedE <= clippedS) continue;
        totalCueDur += clippedE - clippedS;
        for (final sp in w.speechSpans) {
          if (sp.endMs <= clippedS) continue;
          if (sp.startMs >= clippedE) break;
          final lo = math.max<int>(clippedS, sp.startMs);
          final hi = math.min<int>(clippedE, sp.endMs);
          if (hi > lo) totalOverlap += hi - lo;
        }
      }
    }
    final overlapRatio = totalCueDur > 0 ? totalOverlap / totalCueDur : 0.0;

    // Require genuine multi-cue evidence inside consensus windows so isolated
    // single-cue-per-window wrong-episode coincidences cannot pass (#263).
    var multiCueConsensusWindows = 0;
    for (final w in consensusWindows) {
      var localCount = 0;
      for (final c in orderedCues) {
        final cs = (c.startMs * bestScale).round() + bestRefinedOffset;
        final ce = (c.endMs * bestScale).round() + bestRefinedOffset;
        if (ce >= w.startMs - 1500 && cs <= w.endMs + 1500) {
          localCount++;
        }
      }
      if (localCount >= 2) multiCueConsensusWindows++;
    }

    final peakRatioOk = bestEval.secondBestScore <= 0.0 ||
        bestEval.jointScore >= bestEval.secondBestScore * 1.20 ||
        (bestEval.jointScore - bestEval.secondBestScore) >= 0.08;
    final bool reliable;
    if (preparedWindows.length == 1) {
      reliable = peakRatioOk &&
          windowCues.length >= 2 &&
          bestEval.jointZ >= 6.0 &&
          bestEval.jointScore >= 0.35 &&
          overlapRatio >= 0.35;
    } else {
      reliable = peakRatioOk &&
          bestEval.strongConsensusCount >= 2 &&
          multiCueConsensusWindows >= 2 &&
          windowCues.length >= 4 &&
          overlapRatio >= 0.25 &&
          ((bestEval.jointZ >= 5.5 && bestEval.jointScore >= 0.18) ||
              (bestEval.jointZ >= 4.8 && bestEval.jointScore >= 0.28));
    }

    final segment = SubtitleTimelineSegment(
      startCueIndex: allOrderedCues.first.index,
      endCueIndex: allOrderedCues.last.index,
      offsetMs: bestRefinedOffset,
    );
    final timelineMap = SubtitleTimelineMap(
      scale: bestScale,
      segments: <SubtitleTimelineSegment>[segment],
    );

    return AudioTimelineAlignResult(
      timelineMap: timelineMap,
      globalOffsetMs: bestRefinedOffset,
      scale: bestScale,
      segmentCount: 1,
      confidence: bestEval.jointZ,
      speechOverlapRatio: overlapRatio,
      isReliable: reliable,
      diagnosticSummary:
          'mode=sparse wins=${preparedWindows.length}/${envelope.probeWindows.length} '
          'score=${bestEval.jointScore.toStringAsFixed(3)} '
          'second=${bestEval.secondBestScore.toStringAsFixed(3)} '
          'z=${bestEval.jointZ.toStringAsFixed(2)} '
          'overlap=${overlapRatio.toStringAsFixed(2)} '
          'cons=${bestEval.consensusIndices.length}/${preparedWindows.length} '
          'strong=${bestEval.strongConsensusCount} '
          'mcWins=$multiCueConsensusWindows cues=${windowCues.length} '
          'lagMs=$roughOffsetMs refinedMs=$bestRefinedOffset '
          'reliable=$reliable perWin=[${bestEval.perWindowSummary}]',
    );
  }

  static _PreparedSparseWindow? _prepareSparseWindow(
    AudioSpeechWindow window, {
    required int frameMs,
    required int maxLag,
  }) {
    final len = (window.durationMs / frameMs).ceil();
    if (len < 20 || window.speechSpans.isEmpty) return null;

    final rawAct = Float64List(len);
    var activeFrames = 0;
    for (final s in window.speechSpans) {
      final relStart = s.startMs - window.startMs;
      final relEnd = s.endMs - window.startMs;
      if (relEnd <= 0 || relStart >= window.durationMs) continue;
      final sf = (relStart / frameMs).floor().clamp(0, len);
      final ef = (relEnd / frameMs).ceil().clamp(0, len);
      for (var i = sf; i < ef; i++) {
        if (rawAct[i] == 0.0) {
          rawAct[i] = 1.0;
          activeFrames++;
        }
      }
    }
    final activeFrac = activeFrames / len;
    if (activeFrac < 0.06 || activeFrac > 0.95) return null;

    final mean = activeFrac;
    var sumSq = 0.0;
    final normAct = Float64List(len);
    for (var i = 0; i < len; i++) {
      final c = rawAct[i] - mean;
      normAct[i] = c;
      sumSq += c * c;
    }
    final rms = math.sqrt(sumSq / len);
    if (rms < 1e-9) return null;
    for (var i = 0; i < len; i++) {
      normAct[i] /= rms;
    }

    // Build smooth onset-pulse channel (±300ms kernel around each VAD speech
    // start) so BGM tail truncation & subtitle reading holds cannot bury the
    // true alignment peak under random-lag noise (#263).
    final rawOn = Float64List(len);
    for (final s in window.speechSpans) {
      final center = ((s.startMs - window.startMs) / frameMs).round();
      if (center < -_onsetKernelHalf || center >= len + _onsetKernelHalf) {
        continue;
      }
      for (var d = -_onsetKernelHalf; d <= _onsetKernelHalf; d++) {
        final idx = center + d;
        if (idx >= 0 && idx < len) {
          final v = _onsetKernel[d + _onsetKernelHalf];
          if (v > rawOn[idx]) rawOn[idx] = v;
        }
      }
    }
    var meanOn = 0.0;
    for (var i = 0; i < len; i++) {
      meanOn += rawOn[i];
    }
    meanOn /= len;
    var sumSqOn = 0.0;
    final normOn = Float64List(len);
    for (var i = 0; i < len; i++) {
      final c = rawOn[i] - meanOn;
      normOn[i] = c;
      sumSqOn += c * c;
    }
    final rmsOn = math.sqrt(sumSqOn / len);
    final hasOnset = rmsOn > 1e-6;
    if (hasOnset) {
      for (var i = 0; i < len; i++) {
        normOn[i] /= rmsOn;
      }
    }

    final sliceLen = len + 2 * maxLag;
    var fftSize = 1;
    while (fftSize < sliceLen + len) {
      fftSize <<= 1;
    }
    final aRe = Float64List(fftSize);
    final aIm = Float64List(fftSize);
    for (var i = 0; i < len; i++) {
      aRe[i] = normAct[i];
    }
    _fftInPlace(aRe, aIm, false);

    Float64List? oRe;
    Float64List? oIm;
    if (hasOnset) {
      oRe = Float64List(fftSize);
      oIm = Float64List(fftSize);
      for (var i = 0; i < len; i++) {
        oRe[i] = normOn[i];
      }
      _fftInPlace(oRe, oIm, false);
    }

    // Weight informative windows by sqrt(active * inactive) so sparse/quiet
    // windows contribute less than rich dialogue windows.
    final weight = math.sqrt(activeFrac * (1.0 - activeFrac)) * len;
    return _PreparedSparseWindow(
      window: window,
      frameCount: len,
      fftSize: fftSize,
      audioFftRe: aRe,
      audioFftIm: aIm,
      onsetFftRe: oRe,
      onsetFftIm: oIm,
      weight: weight,
      onsetWeight: hasOnset ? len.toDouble() : 0.0,
    );
  }

  static _SparseScaleEval? _evaluateSparseScale({
    required List<_PreparedSparseWindow> windows,
    required List<ParsedSubtitleCue> cues,
    required int frameMs,
    required int maxLag,
    required double scale,
  }) {
    final lagCount = maxLag * 2 + 1;
    final jointAct = Float64List(lagCount);
    final jointOnset = Float64List(lagCount);
    final jointCurve = Float64List(lagCount);
    final perWindowCurves = <Float64List>[];
    final perWindowBestLag = <int>[];
    final perWindowBestScore = <double>[];
    final perWindowZ = <double>[];
    var totalActWeight = 0.0;
    var totalOnsetWeight = 0.0;

    for (final w in windows) {
      final len = w.frameCount;
      final sliceLen = len + 2 * maxLag;
      final subOriginMs = w.window.startMs - maxLag * frameMs;
      final subEndMs = subOriginMs + sliceLen * frameMs;

      final subAct = Float64List(sliceLen);
      final subOn = Float64List(sliceLen);
      var subActiveTotal = 0;
      for (final cue in cues) {
        final cs = (cue.startMs * scale).round();
        final rawCe = (cue.endMs * scale).round();
        final capMs = estimateSpeechDurationCapMs(cue.text);
        final ce = (rawCe - cs > capMs) ? (cs + capMs) : rawCe;
        if (ce <= subOriginMs || cs >= subEndMs) continue;
        final sf = ((cs - subOriginMs) / frameMs).floor().clamp(0, sliceLen);
        final ef = ((ce - subOriginMs) / frameMs).ceil().clamp(0, sliceLen);
        for (var i = sf; i < ef; i++) {
          if (subAct[i] == 0.0) {
            subAct[i] = 1.0;
            subActiveTotal++;
          }
        }
        final onsetCenter = ((cs - subOriginMs) / frameMs).round();
        for (var d = -_onsetKernelHalf; d <= _onsetKernelHalf; d++) {
          final idx = onsetCenter + d;
          if (idx >= 0 && idx < sliceLen) {
            final v = _onsetKernel[d + _onsetKernelHalf];
            if (v > subOn[idx]) subOn[idx] = v;
          }
        }
      }
      if (subActiveTotal == 0) {
        perWindowCurves.add(Float64List(lagCount));
        perWindowBestLag.add(0);
        perWindowBestScore.add(0.0);
        perWindowZ.add(0.0);
        continue;
      }

      // 1. Activity cross-correlation via FFT.
      final prefixS = _prefixSum(subAct);
      final sRe = Float64List(w.fftSize);
      final sIm = Float64List(w.fftSize);
      for (var i = 0; i < sliceLen; i++) {
        sRe[i] = subAct[i];
      }
      _fftInPlace(sRe, sIm, false);
      for (var i = 0; i < w.fftSize; i++) {
        final sr = sRe[i];
        final si = sIm[i];
        final ar = w.audioFftRe[i];
        final ai = -w.audioFftIm[i];
        sRe[i] = sr * ar - si * ai;
        sIm[i] = sr * ai + si * ar;
      }
      _fftInPlace(sRe, sIm, true);

      // 2. Onset-pulse cross-correlation via FFT.
      final hasOnset = w.onsetFftRe != null && w.onsetFftIm != null;
      Float64List? soRe;
      Float64List? prefixOn;
      Float64List? prefixOnSq;
      if (hasOnset) {
        final subOnSq = Float64List(sliceLen);
        for (var i = 0; i < sliceLen; i++) {
          subOnSq[i] = subOn[i] * subOn[i];
        }
        prefixOn = _prefixSum(subOn);
        prefixOnSq = _prefixSum(subOnSq);
        soRe = Float64List(w.fftSize);
        final soIm = Float64List(w.fftSize);
        for (var i = 0; i < sliceLen; i++) {
          soRe[i] = subOn[i];
        }
        _fftInPlace(soRe, soIm, false);
        final oRe = w.onsetFftRe!;
        final oIm = w.onsetFftIm!;
        for (var i = 0; i < w.fftSize; i++) {
          final sr = soRe[i];
          final si = soIm[i];
          final ar = oRe[i];
          final ai = -oIm[i];
          soRe[i] = sr * ar - si * ai;
          soIm[i] = sr * ai + si * ar;
        }
        _fftInPlace(soRe, soIm, true);
      }

      final curve = Float64List(lagCount);
      var winBestIdx = 0;
      var winBestScore = -double.infinity;
      for (var lagIdx = 0; lagIdx < lagCount; lagIdx++) {
        final lag = lagIdx - maxLag;
        final k = maxLag - lag; // k in [0 .. 2*maxLag]
        final subSum = prefixS[k + len] - prefixS[k];
        var corrAct = 0.0;
        if (subSum > 0.0 && subSum < len) {
          final mu = subSum / len;
          final varS = math.max<double>(mu * (1.0 - mu), 0.04);
          corrAct = (sRe[k] / (len * math.sqrt(varS))).clamp(-1.0, 1.0);
        }
        var corrOn = 0.0;
        if (hasOnset && soRe != null && prefixOn != null && prefixOnSq != null) {
          final oSum = prefixOn[k + len] - prefixOn[k];
          final oSumSq = prefixOnSq[k + len] - prefixOnSq[k];
          if (oSum > 0.1) {
            final muO = oSum / len;
            final varO = math.max<double>(oSumSq / len - muO * muO, 0.015);
            corrOn = (soRe[k] / (len * math.sqrt(varO))).clamp(-1.0, 1.0);
          }
        }
        final comb = hasOnset ? (0.50 * corrAct + 0.50 * corrOn) : corrAct;
        curve[lagIdx] = comb;
        if (comb > winBestScore) {
          winBestScore = comb;
          winBestIdx = lagIdx;
        }
        jointAct[lagIdx] += corrAct * w.weight;
        if (hasOnset) {
          jointOnset[lagIdx] += corrOn * w.onsetWeight;
        }
      }

      // Per-window z-score excluding ±2s around peak.
      final excludeR = math.max<int>(1, (2000 / frameMs).round());
      var sum = 0.0;
      var sumSq = 0.0;
      var cnt = 0;
      for (var i = 0; i < lagCount; i++) {
        if ((i - winBestIdx).abs() <= excludeR) continue;
        final v = curve[i];
        sum += v;
        sumSq += v * v;
        cnt++;
      }
      final mean = cnt > 0 ? sum / cnt : 0.0;
      final variance = cnt > 1
          ? math.max<double>(0.0, sumSq / cnt - mean * mean)
          : 0.0;
      final std = math.sqrt(variance);
      final z = std > 1e-9 ? (winBestScore - mean) / std : 0.0;

      perWindowCurves.add(curve);
      perWindowBestLag.add(winBestIdx - maxLag);
      perWindowBestScore.add(winBestScore);
      perWindowZ.add(z);
      totalActWeight += w.weight;
      totalOnsetWeight += w.onsetWeight;
    }

    if (totalActWeight <= 0.0) return null;
    var bestIdx = 0;
    var bestScore = -double.infinity;
    for (var i = 0; i < lagCount; i++) {
      final a = jointAct[i] / totalActWeight;
      final o = totalOnsetWeight > 0.0 ? jointOnset[i] / totalOnsetWeight : 0.0;
      final comb = totalOnsetWeight > 0.0 ? (0.50 * a + 0.50 * o) : a;
      jointCurve[i] = comb;
      if (comb > bestScore) {
        bestScore = comb;
        bestIdx = i;
      }
    }

    final excludeR = math.max<int>(1, (2000 / frameMs).round());
    var bgSum = 0.0;
    var bgSumSq = 0.0;
    var bgCount = 0;
    var secondBest = -double.infinity;
    for (var i = 0; i < lagCount; i++) {
      if ((i - bestIdx).abs() <= excludeR) continue;
      final v = jointCurve[i];
      if (v > secondBest) secondBest = v;
      bgSum += v;
      bgSumSq += v * v;
      bgCount++;
    }
    final bgMean = bgCount > 0 ? bgSum / bgCount : 0.0;
    final bgVar = bgCount > 1
        ? math.max<double>(0.0, bgSumSq / bgCount - bgMean * bgMean)
        : 0.0;
    final bgStd = math.sqrt(bgVar);
    final jointZ = bgStd > 1e-9 ? (bestScore - bgMean) / bgStd : 0.0;

    // Multi-window consensus (requiring each consenting window to independently
    // stand out above its own background noise floor at bestIdx) + strict
    // cut-jump disagreement detection.
    final consensusTolFrames = math.max<int>(2, (450 / frameMs).round());
    final consensusIndices = <int>[];
    var strongConsensusCount = 0;
    var dissentingStrongWindows = 0;
    final strongIndependentLags = <int>[];
    for (var i = 0; i < windows.length; i++) {
      final curve = perWindowCurves[i];
      final lo = math.max<int>(0, bestIdx - consensusTolFrames);
      final hi = math.min<int>(lagCount - 1, bestIdx + consensusTolFrames);
      var localMax = -double.infinity;
      for (var k = lo; k <= hi; k++) {
        if (curve[k] > localMax) localMax = curve[k];
      }
      var wSum = 0.0;
      var wSumSq = 0.0;
      var wCnt = 0;
      for (var k = 0; k < lagCount; k++) {
        if ((k - bestIdx).abs() <= excludeR) continue;
        final v = curve[k];
        wSum += v;
        wSumSq += v * v;
        wCnt++;
      }
      final wMean = wCnt > 0 ? wSum / wCnt : 0.0;
      final wStd = math.sqrt(
        wCnt > 1 ? math.max<double>(0.0, wSumSq / wCnt - wMean * wMean) : 0.0,
      );
      final localZ = wStd > 1e-9 ? (localMax - wMean) / wStd : 0.0;

      final winMax = perWindowBestScore[i];
      final inConsensus =
          localMax >= 0.14 && localZ >= 2.2 && localMax >= winMax * 0.55;
      if (inConsensus) {
        consensusIndices.add(i);
        if (localZ >= 2.6 && localMax >= 0.17) {
          strongConsensusCount++;
        }
      }
      if (perWindowZ[i] >= 4.2 && winMax >= 0.25) {
        strongIndependentLags.add(perWindowBestLag[i]);
        if (!inConsensus && localZ < 2.0) {
          dissentingStrongWindows++;
        }
      }
    }

    var hasStrongDisagreement = false;
    if (dissentingStrongWindows >= 1 && strongIndependentLags.length >= 2) {
      strongIndependentLags.sort();
      final spreadMs =
          (strongIndependentLags.last - strongIndependentLags.first) * frameMs;
      if (spreadMs > 600) {
        hasStrongDisagreement = true;
      }
    }
    final requiredConsensus =
        windows.length >= 4 ? 3 : (windows.length >= 2 ? 2 : 1);
    final hasConsensus = consensusIndices.length >= requiredConsensus;

    final perWinSummary = <String>[
      for (var i = 0; i < windows.length; i++)
        '${perWindowBestLag[i] * frameMs}ms:s=${perWindowBestScore[i].toStringAsFixed(2)}:z=${perWindowZ[i].toStringAsFixed(1)}',
    ].join(',');

    return _SparseScaleEval(
      bestLag: bestIdx - maxLag,
      jointScore: bestScore,
      secondBestScore: secondBest.isFinite ? secondBest : 0.0,
      jointZ: jointZ,
      consensusIndices: consensusIndices,
      strongConsensusCount: strongConsensusCount,
      hasConsensus: hasConsensus,
      hasStrongDisagreement: hasStrongDisagreement,
      perWindowSummary: perWinSummary,
    );
  }
}

final class _PreparedSparseWindow {
  const _PreparedSparseWindow({
    required this.window,
    required this.frameCount,
    required this.fftSize,
    required this.audioFftRe,
    required this.audioFftIm,
    required this.onsetFftRe,
    required this.onsetFftIm,
    required this.weight,
    required this.onsetWeight,
  });

  final AudioSpeechWindow window;
  final int frameCount;
  final int fftSize;
  final Float64List audioFftRe;
  final Float64List audioFftIm;
  final Float64List? onsetFftRe;
  final Float64List? onsetFftIm;
  final double weight;
  final double onsetWeight;
}

final class _SparseScaleEval {
  const _SparseScaleEval({
    required this.bestLag,
    required this.jointScore,
    required this.secondBestScore,
    required this.jointZ,
    required this.consensusIndices,
    required this.strongConsensusCount,
    required this.hasConsensus,
    required this.hasStrongDisagreement,
    required this.perWindowSummary,
  });

  final int bestLag;
  final double jointScore;
  final double secondBestScore;
  final double jointZ;
  final List<int> consensusIndices;
  final int strongConsensusCount;
  final bool hasConsensus;
  final bool hasStrongDisagreement;
  final String perWindowSummary;
}
