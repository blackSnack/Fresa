import 'dart:math' as math;

import 'subtitle_models.dart';
import 'subtitle_snapshot_port.dart';

/// CEFR-aware segmentation budget for non-destructive subtitle regrouping.
final class SubtitleSegmentConfig {
  const SubtitleSegmentConfig({
    required this.maxDurationMs,
    required this.maxWords,
    required this.minClauseWords,
    this.mergeGapThresholdMs = 1400,
    this.tinyMergeGapMs = 400,
    this.tinyMaxWords = 2,
    this.tinyMaxDurationMs = 1200,
  });

  final int maxDurationMs;
  final int maxWords;
  final int minClauseWords;
  final int mergeGapThresholdMs;
  final int tinyMergeGapMs;
  final int tinyMaxWords;
  final int tinyMaxDurationMs;

  factory SubtitleSegmentConfig.forCefr(String cefrLevel) {
    return switch (cefrLevel.trim().toUpperCase()) {
      'A1' => const SubtitleSegmentConfig(
          maxDurationMs: 5500,
          maxWords: 12,
          minClauseWords: 4,
        ),
      'A2' => const SubtitleSegmentConfig(
          maxDurationMs: 7000,
          maxWords: 16,
          minClauseWords: 4,
        ),
      'B1' => const SubtitleSegmentConfig(
          maxDurationMs: 8500,
          maxWords: 20,
          minClauseWords: 5,
        ),
      'B2' => const SubtitleSegmentConfig(
          maxDurationMs: 10000,
          maxWords: 24,
          minClauseWords: 5,
        ),
      'C1' => const SubtitleSegmentConfig(
          maxDurationMs: 12000,
          maxWords: 30,
          minClauseWords: 6,
        ),
      'C2' => const SubtitleSegmentConfig(
          maxDurationMs: 14000,
          maxWords: 35,
          minClauseWords: 6,
        ),
      _ => const SubtitleSegmentConfig(
          maxDurationMs: 8500,
          maxWords: 20,
          minClauseWords: 5,
        ),
    };
  }
}

final class _TimedToken {
  const _TimedToken({
    required this.text,
    required this.startMs,
    required this.endMs,
    required this.sourceCueIndex,
    required this.rawSourceCueIndices,
    required this.sourceTranslation,
    required this.isCueFirst,
    required this.isSpeakerBreak,
  });

  final String text;
  final int startMs;
  final int endMs;
  final int sourceCueIndex;
  final List<int> rawSourceCueIndices;
  final String sourceTranslation;
  final bool isCueFirst;
  final bool isSpeakerBreak;
}

/// Non-destructive subtitle presentation pipeline:
/// 1. De-overlaps rolling/overlapping cues (e.g. YouTube auto-captions).
/// 2. Merges fragmented lines into complete sentences via token-level time projection.
/// 3. Splits overly long run-on sentences at natural clause boundaries scaled by CEFR level.
///
/// Original SRT files and persisted `SubtitleRepository` cue payloads are never mutated.
final class SubtitleSegmenter {
  SubtitleSegmenter._();

  static const Set<String> _abbreviations = <String>{
    'mr.',
    'mrs.',
    'ms.',
    'dr.',
    'prof.',
    'st.',
    'jr.',
    'sr.',
    'vs.',
    'etc.',
    'e.g.',
    'i.e.',
    'a.m.',
    'p.m.',
    'u.s.',
    'u.k.',
    'no.',
    'fig.',
    'inc.',
    'ltd.',
    'co.',
  };

  static const Set<String> _strongConjunctions = <String>{
    'because',
    'although',
    'though',
    'however',
    'while',
    'whereas',
    'unless',
    'until',
    'before',
    'after',
    'when',
    'whenever',
    'where',
    'which',
    'who',
    'whom',
    'whose',
    'but',
    'yet',
    'so',
  };

  static const Set<String> _weakConjunctions = <String>{
    'and',
    'or',
    'then',
    'that',
    'if',
  };

  static final RegExp _terminalPunctRegex = RegExp(r'[.!?。！？…]["”’\)\]]*$');
  static final RegExp _decimalRegex = RegExp(r'\d+\.\d+');
  static final RegExp _urlLikeRegex = RegExp(
    r'^(?:https?://)?[a-z0-9-]+(?:\.[a-z0-9-]+)+(?:/\S*)?$',
    caseSensitive: false,
  );
  static final RegExp _multiInitialRegex = RegExp(r'^(?:[A-Za-z]\.){2,}$');
  static final RegExp _commaEndRegex = RegExp(r'[,，、;；:：]["”’\)\]]*$');
  static final RegExp _semiColonEndRegex = RegExp(r'[;；:：]["”’\)\]]*$');
  static final RegExp _speakerPrefixRegex = RegExp(r'^(?:[-—–]\s+)');
  static final RegExp _leadingQuotePunctRegex = RegExp(r'^["“‘\(\[]+');
  static final RegExp _trailingCloseRegex = RegExp(r'["”’\)\]]+$');
  static final RegExp _whitespaceRegex = RegExp(r'\s+');

  /// Returns a non-overlapping copy of [cues] sorted stably by `startMs`.
  /// Does not mutate [cues] or any element inside it.
  static List<ParsedSubtitleCue> deoverlap(List<ParsedSubtitleCue> cues) =>
      _deoverlapWithSources(cues).cues;

  static ({List<ParsedSubtitleCue> cues, List<List<int>> sourceCueIndices})
      _deoverlapWithSources(
    List<ParsedSubtitleCue> cues, {
    List<List<int>>? sourceCueIndicesByCue,
  }) {
    if (cues.isEmpty) {
      return (
        cues: const <ParsedSubtitleCue>[],
        sourceCueIndices: const <List<int>>[],
      );
    }

    final indexed = List<
        ({
          int origIdx,
          ParsedSubtitleCue cue,
          List<int> rawSources,
        })>.generate(
      cues.length,
      (i) => (
        origIdx: i,
        cue: cues[i],
        rawSources: (sourceCueIndicesByCue != null &&
                i < sourceCueIndicesByCue.length &&
                sourceCueIndicesByCue[i].isNotEmpty)
            ? List<int>.unmodifiable(sourceCueIndicesByCue[i])
            : List<int>.unmodifiable(<int>[cues[i].index]),
      ),
      growable: false,
    )..sort((a, b) {
        final cmp = a.cue.startMs.compareTo(b.cue.startMs);
        return cmp != 0 ? cmp : a.origIdx.compareTo(b.origIdx);
      });

    final out = <ParsedSubtitleCue>[];
    final outSources = <List<int>>[];
    for (var i = 0; i < indexed.length; i++) {
      final cur = indexed[i].cue;
      final safeStart = math.max(0, cur.startMs);
      var safeEnd = math.max(safeStart + 80, cur.endMs);
      if (i + 1 < indexed.length) {
        final nextStart = math.max(0, indexed[i + 1].cue.startMs);
        if (safeEnd > nextStart) {
          safeEnd = nextStart > safeStart ? nextStart : safeStart;
        }
      }
      out.add(
        cur.copyWith(
          index: i,
          startMs: safeStart,
          endMs: safeEnd,
        ),
      );
      outSources.add(indexed[i].rawSources);
    }
    return (
      cues: List<ParsedSubtitleCue>.unmodifiable(out),
      sourceCueIndices: List<List<int>>.unmodifiable(outSources),
    );
  }

  /// De-overlaps, merges fragmented cues into complete sentences, and splits
  /// oversized run-on sentences at clause boundaries calibrated for [cefrLevel].
  static List<ParsedSubtitleCue> segment(
    List<ParsedSubtitleCue> cues, {
    String cefrLevel = 'B1',
    SubtitleSegmentConfig? config,
  }) =>
      segmentWithSources(
        cues,
        cefrLevel: cefrLevel,
        config: config,
      ).map((e) => e.toParsedCue()).toList(growable: false);

  /// Segments [cues] into display cues while carrying sorted unique
  /// [EffectiveSubtitleCue.sourceCueIndices] back to the original raw cue indices.
  static List<EffectiveSubtitleCue> segmentWithSources(
    List<ParsedSubtitleCue> cues, {
    String cefrLevel = 'B1',
    SubtitleSegmentConfig? config,
    List<List<int>>? sourceCueIndicesByCue,
  }) {
    if (cues.isEmpty) return const <EffectiveSubtitleCue>[];

    final cfg = config ?? SubtitleSegmentConfig.forCefr(cefrLevel);
    final deoverlapped = _deoverlapWithSources(
      cues,
      sourceCueIndicesByCue: sourceCueIndicesByCue,
    );
    final nonOverlapping = deoverlapped.cues;
    final nonOverlappingSources = deoverlapped.sourceCueIndices;

    // Fast path: if every cue already ends cleanly with terminal punctuation,
    // stays within budget, has no mid-cue sentence boundary, and has no speaker
    // turn change, keep cues 1-to-1 so clean SRTs stay completely unaltered.
    if (_areCleanCues(nonOverlapping, cfg)) {
      return List<EffectiveSubtitleCue>.unmodifiable(
        List<EffectiveSubtitleCue>.generate(
          nonOverlapping.length,
          (i) {
            final c = nonOverlapping[i];
            final sources = nonOverlappingSources[i].toList()..sort();
            return EffectiveSubtitleCue(
              index: c.index,
              startMs: c.startMs,
              endMs: c.endMs,
              text: c.text,
              translation: c.translation,
              sourceCueIndices: sources,
            );
          },
          growable: false,
        ),
      );
    }

    final tokens = _projectTokens(nonOverlapping, nonOverlappingSources);
    if (tokens.isEmpty) {
      return List<EffectiveSubtitleCue>.unmodifiable(
        List<EffectiveSubtitleCue>.generate(
          nonOverlapping.length,
          (i) {
            final c = nonOverlapping[i];
            final sources = nonOverlappingSources[i].toList()..sort();
            return EffectiveSubtitleCue(
              index: c.index,
              startMs: c.startMs,
              endMs: c.endMs,
              text: c.text,
              translation: c.translation,
              sourceCueIndices: sources,
            );
          },
          growable: false,
        ),
      );
    }

    final sentences = _groupIntoSentences(tokens, cfg);
    final mergedTinies = _mergeTinySentences(sentences, cfg);

    final finalGroups = <List<_TimedToken>>[];
    for (final sentence in mergedTinies) {
      finalGroups.addAll(_splitLongSentence(sentence, cfg));
    }

    final result = <EffectiveSubtitleCue>[];
    for (var i = 0; i < finalGroups.length; i++) {
      final group = finalGroups[i];
      if (group.isEmpty) continue;
      final startMs = group.first.startMs;
      var endMs = math.max(startMs, group.last.endMs);
      if (i + 1 < finalGroups.length && finalGroups[i + 1].isNotEmpty) {
        final nextStart = finalGroups[i + 1].first.startMs;
        if (endMs > nextStart) {
          endMs = nextStart > startMs ? nextStart : startMs;
        }
      }
      final text = group.map((t) => t.text).join(' ').trim();
      if (text.isEmpty) continue;
      final translation = _joinTranslations(group);
      final rawSet = <int>{
        for (final tok in group) ...tok.rawSourceCueIndices,
      };
      final rawList = rawSet.toList()..sort();
      result.add(
        EffectiveSubtitleCue(
          index: result.length,
          startMs: startMs,
          endMs: endMs,
          text: text,
          translation: translation,
          sourceCueIndices: rawList,
        ),
      );
    }

    // Final guarantee: strict monotonic non-overlapping timestamps.
    for (var i = 0; i < result.length - 1; i++) {
      if (result[i].endMs > result[i + 1].startMs) {
        final clampedEnd = result[i + 1].startMs > result[i].startMs
            ? result[i + 1].startMs
            : result[i].startMs;
        result[i] = result[i].copyWith(endMs: clampedEnd);
      }
    }
    return List<EffectiveSubtitleCue>.unmodifiable(result);
  }

  static bool _areCleanCues(
    List<ParsedSubtitleCue> cues,
    SubtitleSegmentConfig cfg,
  ) {
    for (final cue in cues) {
      final text = cue.text.replaceAll(_whitespaceRegex, ' ').trim();
      if (text.isEmpty) return false;
      final duration = cue.endMs - cue.startMs;
      final words = text.split(' ').where((w) => w.isNotEmpty).toList();
      if (duration > cfg.maxDurationMs || words.length > cfg.maxWords) {
        return false;
      }
      if (!_isSentenceTerminator(words.last)) {
        return false;
      }
      for (var i = 0; i < words.length - 1; i++) {
        if (_isSentenceTerminator(words[i])) {
          return false;
        }
      }
    }
    return true;
  }

  static List<_TimedToken> _projectTokens(
    List<ParsedSubtitleCue> cues,
    List<List<int>> rawSourcesByCue,
  ) {
    final out = <_TimedToken>[];
    for (var cueIdx = 0; cueIdx < cues.length; cueIdx++) {
      final cue = cues[cueIdx];
      final rawSources = cueIdx < rawSourcesByCue.length
          ? rawSourcesByCue[cueIdx]
          : List<int>.unmodifiable(<int>[cue.index]);
      final normalizedText = cue.text.replaceAll('\n', ' ').trim();
      if (normalizedText.isEmpty) continue;
      final hasSpeakerPrefix = _speakerPrefixRegex.hasMatch(normalizedText);
      final rawWords = normalizedText
          .split(_whitespaceRegex)
          .where((w) => w.isNotEmpty)
          .toList(growable: false);
      if (rawWords.isEmpty) continue;

      final startMs = cue.startMs;
      final endMs = math.max(startMs, cue.endMs);
      final totalSpan = endMs - startMs;

      final weights = List<double>.generate(rawWords.length, (i) {
        final w = rawWords[i];
        var weight = math.max(1, w.length).toDouble();
        if (_commaEndRegex.hasMatch(w)) weight += 2.0;
        if (_isSentenceTerminator(w)) weight += 3.0;
        return weight;
      }, growable: false);
      final weightSum = weights.fold<double>(0, (a, b) => a + b);

      var cursor = startMs.toDouble();
      for (var i = 0; i < rawWords.length; i++) {
        final slice =
            weightSum > 0 ? totalSpan * (weights[i] / weightSum) : 0.0;
        final tokStart = cursor.round();
        final nextCursor = i == rawWords.length - 1
            ? endMs.toDouble()
            : math.min(endMs.toDouble(), cursor + slice);
        final tokEnd = math.max(tokStart, nextCursor.round());
        out.add(
          _TimedToken(
            text: rawWords[i],
            startMs: tokStart,
            endMs: tokEnd,
            sourceCueIndex: cue.index,
            rawSourceCueIndices: rawSources,
            sourceTranslation: cue.translation.trim(),
            isCueFirst: i == 0,
            isSpeakerBreak: i == 0 && hasSpeakerPrefix,
          ),
        );
        cursor = nextCursor;
      }
    }
    return out;
  }

  static List<List<_TimedToken>> _groupIntoSentences(
    List<_TimedToken> tokens,
    SubtitleSegmentConfig cfg,
  ) {
    final sentences = <List<_TimedToken>>[];
    var current = <_TimedToken>[];

    for (var i = 0; i < tokens.length; i++) {
      final tok = tokens[i];
      if (current.isNotEmpty) {
        final prev = current.last;
        final gap = tok.startMs - prev.endMs;
        if (tok.isSpeakerBreak || gap > cfg.mergeGapThresholdMs) {
          sentences.add(current);
          current = <_TimedToken>[];
        }
      }

      current.add(tok);
      if (_isSentenceTerminator(tok.text)) {
        sentences.add(current);
        current = <_TimedToken>[];
      }
    }

    if (current.isNotEmpty) {
      sentences.add(current);
    }
    return sentences;
  }

  static List<List<_TimedToken>> _mergeTinySentences(
    List<List<_TimedToken>> sentences,
    SubtitleSegmentConfig cfg,
  ) {
    if (sentences.length < 2) return sentences;
    final out = <List<_TimedToken>>[];
    var i = 0;
    while (i < sentences.length) {
      final cur = sentences[i];
      final curDur = cur.last.endMs - cur.first.startMs;
      if (i + 1 < sentences.length &&
          cur.length <= cfg.tinyMaxWords &&
          curDur < cfg.tinyMaxDurationMs) {
        final next = sentences[i + 1];
        final gap = next.first.startMs - cur.last.endMs;
        final combinedDur = next.last.endMs - cur.first.startMs;
        final combinedWords = cur.length + next.length;
        if (!next.first.isSpeakerBreak &&
            gap <= cfg.tinyMergeGapMs &&
            combinedDur <= cfg.maxDurationMs &&
            combinedWords <= cfg.maxWords) {
          out.add(<_TimedToken>[...cur, ...next]);
          i += 2;
          continue;
        }
      }
      out.add(cur);
      i++;
    }
    return out;
  }

  static List<List<_TimedToken>> _splitLongSentence(
    List<_TimedToken> sentence,
    SubtitleSegmentConfig cfg,
  ) {
    if (sentence.isEmpty) return const <List<_TimedToken>>[];
    final duration = sentence.last.endMs - sentence.first.startMs;
    if (duration <= cfg.maxDurationMs && sentence.length <= cfg.maxWords) {
      return <List<_TimedToken>>[sentence];
    }

    final minSide = math.max(1, cfg.minClauseWords);
    if (sentence.length < minSide * 2) {
      return <List<_TimedToken>>[sentence];
    }

    // Score candidate split positions (index of the FIRST token in the right half).
    final midpoint = sentence.length / 2.0;
    var bestSplit = -1;
    var bestScore = -1e9;

    for (var split = minSide; split <= sentence.length - minSide; split++) {
      final leftLast = sentence[split - 1];
      final rightFirst = sentence[split];
      final rightWord = _stripPunctuation(rightFirst.text).toLowerCase();
      final gap = math.max(0, rightFirst.startMs - leftLast.endMs);

      var boundaryBonus = 0.0;
      if (_semiColonEndRegex.hasMatch(leftLast.text)) {
        boundaryBonus = 100.0;
      } else if (_commaEndRegex.hasMatch(leftLast.text) &&
          (_strongConjunctions.contains(rightWord) ||
              _weakConjunctions.contains(rightWord))) {
        boundaryBonus = 95.0;
      } else if (_commaEndRegex.hasMatch(leftLast.text)) {
        boundaryBonus = 80.0;
      } else if (rightWord == 'so' &&
          split + 1 < sentence.length &&
          _stripPunctuation(sentence[split + 1].text).toLowerCase() == 'that') {
        boundaryBonus = 72.0;
      } else if (_strongConjunctions.contains(rightWord)) {
        boundaryBonus = 62.0;
      } else if (_weakConjunctions.contains(rightWord)) {
        boundaryBonus = 44.0;
      }

      final pauseBonus = math.min(30.0, gap / 25.0);
      final balancePenalty = ((split - midpoint).abs() / sentence.length) * 35.0;
      final score = boundaryBonus + pauseBonus - balancePenalty;

      if (score > bestScore) {
        bestScore = score;
        bestSplit = split;
      }
    }

    if (bestSplit <= 0 || bestSplit >= sentence.length) {
      return <List<_TimedToken>>[sentence];
    }

    final left = sentence.sublist(0, bestSplit);
    final right = sentence.sublist(bestSplit);
    return <List<_TimedToken>>[
      ..._splitLongSentence(left, cfg),
      ..._splitLongSentence(right, cfg),
    ];
  }

  static bool _isSentenceTerminator(String token) {
    final trimmed = token.trim();
    if (trimmed.isEmpty) return false;
    if (!_terminalPunctRegex.hasMatch(trimmed)) return false;

    final cleaned = trimmed
        .replaceAll(_leadingQuotePunctRegex, '')
        .replaceAll(_trailingCloseRegex, '');
    final lower = cleaned.toLowerCase();

    // Protect decimals (`3.5`), URLs/domains (`site.com`), ellipses? No, ellipsis ends phrase.
    if (_decimalRegex.hasMatch(cleaned)) return false;
    if (cleaned.contains('.') &&
        !cleaned.endsWith('.') &&
        !cleaned.endsWith('?') &&
        !cleaned.endsWith('!')) {
      return false;
    }
    if (_abbreviations.contains(lower)) return false;
    if (_multiInitialRegex.hasMatch(cleaned)) return false;

    // Protect single-letter initials like `J.` or bare domains like `example.com.`
    if (cleaned.endsWith('.')) {
      final withoutTrailingDot = cleaned.substring(0, cleaned.length - 1);
      if (withoutTrailingDot.length == 1 &&
          RegExp(r'^[A-Za-z]$').hasMatch(withoutTrailingDot)) {
        return false;
      }
      if (_urlLikeRegex.hasMatch(withoutTrailingDot) &&
          withoutTrailingDot.contains('.')) {
        return false;
      }
    }
    return true;
  }

  static String _stripPunctuation(String token) {
    return token.replaceAll(RegExp(r'''^["“‘\(\[\s]+|["”’\)\],.;:!?\s]+$'''), '');
  }

  static String _joinTranslations(List<_TimedToken> tokens) {
    final seenCue = <int>{};
    final parts = <String>[];
    final seenText = <String>{};
    for (final tok in tokens) {
      if (!seenCue.add(tok.sourceCueIndex)) continue;
      final t = tok.sourceTranslation;
      if (t.isEmpty) continue;
      if (seenText.add(t)) {
        parts.add(t);
      }
    }
    return parts.join(' ');
  }
}
