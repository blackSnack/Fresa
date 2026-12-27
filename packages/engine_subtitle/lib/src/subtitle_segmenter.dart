import 'dart:math' as math;

import 'audio_subtitle_aligner.dart';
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
    this.shortOpenerGapMs = 650,
    this.shortSameCueMaxDurationMs = 1800,
    this.shortTailMaxDurationMs = 650,
    this.shortTailPrevMaxWords = 6,
    this.shortTailPrevMaxDurationMs = 2500,
    this.ellipsisContinuationGapMs = 900,
    this.speechSnapRadiusMs = 300,
  });

  final int maxDurationMs;
  final int maxWords;
  final int minClauseWords;
  final int mergeGapThresholdMs;
  final int tinyMergeGapMs;
  final int tinyMaxWords;
  final int tinyMaxDurationMs;
  final int shortOpenerGapMs;
  final int shortSameCueMaxDurationMs;
  final int shortTailMaxDurationMs;
  final int shortTailPrevMaxWords;
  final int shortTailPrevMaxDurationMs;
  final int ellipsisContinuationGapMs;
  final int speechSnapRadiusMs;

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
    required this.rawStartMs,
    required this.rawEndMs,
    required this.rawSourceCueIndices,
    required this.sourceTranslation,
    required this.isCueFirst,
    required this.isSpeakerBreak,
  });

  final String text;
  final int startMs;
  final int endMs;
  final int sourceCueIndex;
  final int rawStartMs;
  final int rawEndMs;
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

  static final RegExp _terminalPunctRegex = RegExp(r'[.!?。！？]["”’\)\]]*$');
  static final RegExp _ellipsisEndRegex = RegExp(r'(?:\.{2,}|…)["”’\)\]]*$');
  static final RegExp _interruptedEndRegex = RegExp(r'(?:--|—)["”’\)\]]*$');
  static final RegExp _questionEndRegex = RegExp(r'[?？]["”’\)\]]*$');
  static final RegExp _decimalRegex = RegExp(r'\d+\.\d+');
  static final RegExp _urlLikeRegex = RegExp(
    r'^(?:https?://)?[a-z0-9-]+(?:\.[a-z0-9-]+)+(?:/\S*)?$',
    caseSensitive: false,
  );
  static final RegExp _multiInitialRegex = RegExp(r'^(?:[A-Za-z]\.){2,}$');
  static final RegExp _commaEndRegex = RegExp(r'[,，、;；:：]["”’\)\]]*$');
  static final RegExp _semiColonEndRegex = RegExp(r'[;；:：]["”’\)\]]*$');
  static final RegExp _speakerTokenRegex = RegExp(r'^[-—–]$');
  static final RegExp _speakerAttachedRegex =
      RegExp(r'^[-—–][A-Za-z\u3040-\u30FF\u3400-\u9FFF\uAC00-\uD7AF]');
  static final RegExp _leadingQuotePunctRegex = RegExp(r'^["“‘\(\[\-—–]+');
  static final RegExp _trailingCloseRegex = RegExp(r'["”’\)\]]+$');
  static final RegExp _whitespaceRegex = RegExp(r'\s+');
  static final RegExp _startsLowerRegex = RegExp(r'^["“‘\(\[]*[a-z]');
  static final RegExp _cjkCharRegex =
      RegExp(r'[\u3040-\u30FF\u3400-\u9FFF\uAC00-\uD7AF]');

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
  ///
  /// When [speechSpans] are provided (e.g. from offline Silero VAD), synthetic
  /// mid-cue split boundaries are optionally snapped to nearby real silence
  /// gaps within `±config.speechSnapRadiusMs` while preserving speech on both
  /// sides.
  static List<ParsedSubtitleCue> segment(
    List<ParsedSubtitleCue> cues, {
    String cefrLevel = 'B1',
    SubtitleSegmentConfig? config,
    List<AudioSpeechSpan>? speechSpans,
  }) =>
      segmentWithSources(
        cues,
        cefrLevel: cefrLevel,
        config: config,
        speechSpans: speechSpans,
      ).map((e) => e.toParsedCue()).toList(growable: false);

  /// Segments [cues] into display cues while carrying sorted unique
  /// [EffectiveSubtitleCue.sourceCueIndices] back to the original raw cue indices.
  static List<EffectiveSubtitleCue> segmentWithSources(
    List<ParsedSubtitleCue> cues, {
    String cefrLevel = 'B1',
    SubtitleSegmentConfig? config,
    List<List<int>>? sourceCueIndicesByCue,
    List<AudioSpeechSpan>? speechSpans,
  }) {
    if (cues.isEmpty) return const <EffectiveSubtitleCue>[];

    final cfg = config ?? SubtitleSegmentConfig.forCefr(cefrLevel);
    final deoverlapped = _deoverlapWithSources(
      cues,
      sourceCueIndicesByCue: sourceCueIndicesByCue,
    );
    final nonOverlapping = deoverlapped.cues;
    final nonOverlappingSources = deoverlapped.sourceCueIndices;

    // Fast path: if every cue already ends cleanly with strict terminal
    // punctuation, stays within budget, has no mid-cue sentence or speaker
    // boundary, and has no tiny declarative opener waiting to consolidate with
    // the next cue across a short pause, keep cues 1-to-1 unaltered.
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

    // 1. Group tokens into sentences (context-aware ellipsis & inline speaker turns).
    final sentences = _groupIntoSentences(tokens, cfg);

    // 2. Split oversized sentences BEFORE consolidating short fragments so a
    //    short opener before a 25-word run-on merges cleanly into the leading
    //    clause instead of being stranded as a tiny single-word cue.
    final splitGroups = <List<_TimedToken>>[];
    for (final sentence in sentences) {
      splitGroups.addAll(_splitLongSentence(sentence, cfg));
    }

    // 3. Consolidate stranded short openers and ultra-short same-cue tails.
    final finalGroups = _consolidateShortFragments(splitGroups, cfg);

    // 4. Compute cue bounds and optionally snap ONLY synthetic mid-cue split
    //    boundaries to nearby real VAD pauses with speech-preservation guard.
    final starts = <int>[for (final g in finalGroups) g.first.startMs];
    final ends = <int>[
      for (final g in finalGroups) math.max(g.first.startMs, g.last.endMs),
    ];

    if (speechSpans != null && speechSpans.isNotEmpty) {
      final sortedSpans = _normalizeSpeechSpans(speechSpans);
      if (sortedSpans.isNotEmpty) {
        _snapSyntheticBoundariesToSpeechGaps(
          groups: finalGroups,
          starts: starts,
          ends: ends,
          speechSpans: sortedSpans,
          snapRadiusMs: cfg.speechSnapRadiusMs,
        );
      }
    }

    final result = <EffectiveSubtitleCue>[];
    for (var i = 0; i < finalGroups.length; i++) {
      final group = finalGroups[i];
      if (group.isEmpty) continue;
      final startMs = starts[i];
      var endMs = math.max(startMs, ends[i]);
      if (i + 1 < finalGroups.length && finalGroups[i + 1].isNotEmpty) {
        final nextStart = starts[i + 1];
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

  static int _effectiveTokenWordWeight(String token) {
    final cjkCount = _cjkCharRegex.allMatches(token).length;
    if (cjkCount == 0) return 1;
    // Unspaced CJK/Kana/Hangul strings carry ~2 characters per lexical word;
    // prevent full CJK sentences from looking like 1-word tiny cues.
    return math.max(1, (cjkCount + 1) ~/ 2);
  }

  static int _effectiveWordCount(List<_TimedToken> tokens) {
    var total = 0;
    for (final tok in tokens) {
      total += _effectiveTokenWordWeight(tok.text);
    }
    return total;
  }

  static bool _areCleanCues(
    List<ParsedSubtitleCue> cues,
    SubtitleSegmentConfig cfg,
  ) {
    for (var idx = 0; idx < cues.length; idx++) {
      final cue = cues[idx];
      final text = cue.text.replaceAll(_whitespaceRegex, ' ').trim();
      if (text.isEmpty) return false;
      final duration = cue.endMs - cue.startMs;
      final words = text.split(' ').where((w) => w.isNotEmpty).toList();
      if (words.isEmpty) return false;

      var effWords = 0;
      for (final w in words) {
        effWords += _effectiveTokenWordWeight(w);
      }
      if (duration > cfg.maxDurationMs || effWords > cfg.maxWords) {
        return false;
      }
      if (!_isSentenceTerminator(words.last)) {
        return false;
      }
      for (var i = 0; i < words.length - 1; i++) {
        if (_isSentenceTerminator(words[i]) ||
            _ellipsisEndRegex.hasMatch(words[i])) {
          return false;
        }
        if (_interruptedEndRegex.hasMatch(words[i]) &&
            _isSpeakerDashStart(words, i + 1)) {
          return false;
        }
      }
      // If a short declarative opener precedes a nearby next cue, let the
      // consolidation pass evaluate whether it belongs with the next phrase.
      if (idx + 1 < cues.length) {
        final next = cues[idx + 1];
        final gap = next.startMs - cue.endMs;
        final isQuestion = _questionEndRegex.hasMatch(words.last);
        final startsWithSpeakerDash = _speakerTokenRegex.hasMatch(words.first) ||
            _speakerAttachedRegex.hasMatch(words.first);
        if (!isQuestion &&
            !startsWithSpeakerDash &&
            effWords <= cfg.tinyMaxWords &&
            duration < cfg.tinyMaxDurationMs &&
            gap <= cfg.shortOpenerGapMs) {
          return false;
        }
      }
    }
    return true;
  }

  static bool _isSpeakerDashStart(List<String> words, int index) {
    if (index < 0 || index >= words.length) return false;
    final w = words[index];
    if (_speakerTokenRegex.hasMatch(w) && index + 1 < words.length) {
      return true;
    }
    return _speakerAttachedRegex.hasMatch(w);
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
      final rawWords = normalizedText
          .split(_whitespaceRegex)
          .where((w) => w.isNotEmpty)
          .toList(growable: false);
      if (rawWords.isEmpty) continue;

      // Preserve inline multi-speaker turns (`- Okay. - Arms up.`) without
      // misclassifying mid-clause dashes (`wait — what?`) or hyphenated words.
      final mergedWords = <({String text, bool isSpeaker})>[];
      var wIdx = 0;
      while (wIdx < rawWords.length) {
        final w = rawWords[wIdx];
        final canStartSpeakerTurn = wIdx == 0 ||
            _isSentenceTerminator(rawWords[wIdx - 1]) ||
            _ellipsisEndRegex.hasMatch(rawWords[wIdx - 1]) ||
            _interruptedEndRegex.hasMatch(rawWords[wIdx - 1]);
        if (canStartSpeakerTurn &&
            _speakerTokenRegex.hasMatch(w) &&
            wIdx + 1 < rawWords.length) {
          mergedWords.add((text: '$w ${rawWords[wIdx + 1]}', isSpeaker: true));
          wIdx += 2;
        } else if (canStartSpeakerTurn && _speakerAttachedRegex.hasMatch(w)) {
          mergedWords.add((text: w, isSpeaker: true));
          wIdx++;
        } else {
          mergedWords.add((text: w, isSpeaker: false));
          wIdx++;
        }
      }

      final startMs = cue.startMs;
      final endMs = math.max(startMs, cue.endMs);
      final totalSpan = endMs - startMs;

      final weights = List<double>.generate(mergedWords.length, (i) {
        final w = mergedWords[i].text;
        var weight = math.max(1, w.length).toDouble();
        if (_commaEndRegex.hasMatch(w)) weight += 2.0;
        if (_isSentenceTerminator(w) || _ellipsisEndRegex.hasMatch(w)) {
          weight += 3.0;
        }
        return weight;
      }, growable: false);
      final weightSum = weights.fold<double>(0, (a, b) => a + b);

      var cursor = startMs.toDouble();
      for (var i = 0; i < mergedWords.length; i++) {
        final slice =
            weightSum > 0 ? totalSpan * (weights[i] / weightSum) : 0.0;
        final tokStart = cursor.round();
        final nextCursor = i == mergedWords.length - 1
            ? endMs.toDouble()
            : math.min(endMs.toDouble(), cursor + slice);
        final tokEnd = math.max(tokStart, nextCursor.round());
        out.add(
          _TimedToken(
            text: mergedWords[i].text,
            startMs: tokStart,
            endMs: tokEnd,
            sourceCueIndex: cue.index,
            rawStartMs: startMs,
            rawEndMs: endMs,
            rawSourceCueIndices: rawSources,
            sourceTranslation: cue.translation.trim(),
            isCueFirst: i == 0,
            isSpeakerBreak: mergedWords[i].isSpeaker,
          ),
        );
        cursor = nextCursor;
      }
    }
    return out;
  }

  static bool _isEllipsisBreak({
    required List<_TimedToken> current,
    required _TimedToken tok,
    required _TimedToken? next,
    required SubtitleSegmentConfig cfg,
  }) {
    if (!_ellipsisEndRegex.hasMatch(tok.text.trim())) return false;
    if (next == null) return true;
    if (next.isSpeakerBreak) return true;
    final gap = next.startMs - tok.endMs;
    if (gap > cfg.ellipsisContinuationGapMs) return true;
    // Lowercase continuation (`um... if you remember`, `let's... let's go`)
    // indicates an intra-sentence hesitation pause rather than a sentence end.
    if (_startsLowerRegex.hasMatch(next.text.trim())) return false;
    // Keep short hesitation prefixes intact when continuing immediately inside
    // the same raw cue or across a brief <=400ms pause (covers caseless CJK).
    final curEffWords = _effectiveWordCount(current);
    if (curEffWords <= 3 &&
        (tok.sourceCueIndex == next.sourceCueIndex || gap <= cfg.tinyMergeGapMs)) {
      return false;
    }
    return true;
  }

  static List<List<_TimedToken>> _groupIntoSentences(
    List<_TimedToken> tokens,
    SubtitleSegmentConfig cfg,
  ) {
    final sentences = <List<_TimedToken>>[];
    var current = <_TimedToken>[];

    for (var i = 0; i < tokens.length; i++) {
      final tok = tokens[i];
      final next = i + 1 < tokens.length ? tokens[i + 1] : null;
      if (current.isNotEmpty) {
        final prev = current.last;
        final gap = tok.startMs - prev.endMs;
        if (tok.isSpeakerBreak || gap > cfg.mergeGapThresholdMs) {
          sentences.add(current);
          current = <_TimedToken>[];
        }
      }

      current.add(tok);
      if (_isSentenceTerminator(tok.text) ||
          _isEllipsisBreak(current: current, tok: tok, next: next, cfg: cfg)) {
        sentences.add(current);
        current = <_TimedToken>[];
      }
    }

    if (current.isNotEmpty) {
      sentences.add(current);
    }
    return sentences;
  }

  static List<List<_TimedToken>> _consolidateShortFragments(
    List<List<_TimedToken>> groups,
    SubtitleSegmentConfig cfg,
  ) {
    if (groups.length < 2) return groups;
    final work = groups.map((g) => List<_TimedToken>.of(g)).toList();

    bool canMerge(
      List<_TimedToken> a,
      List<_TimedToken> b, {
      required int maxGapMs,
      required bool allowTinyOpenerSlack,
    }) {
      if (b.first.isSpeakerBreak) return false;
      // Never merge out of a speaker-prefixed cue into a different raw cue.
      if (a.first.isSpeakerBreak &&
          a.last.sourceCueIndex != b.first.sourceCueIndex) {
        return false;
      }
      final gap = b.first.startMs - a.last.endMs;
      if (gap > maxGapMs) return false;
      final combinedDur = b.last.endMs - a.first.startMs;
      final combinedWords = _effectiveWordCount(a) + _effectiveWordCount(b);
      final wordLimit = allowTinyOpenerSlack ? cfg.maxWords + 2 : cfg.maxWords;
      final durLimit =
          allowTinyOpenerSlack ? cfg.maxDurationMs + 800 : cfg.maxDurationMs;
      return combinedDur <= durLimit && combinedWords <= wordLimit;
    }

    // Pass 1: Forward-merge stranded short openers (`Okay.`, `Oh.`, `Yes.`)
    // into the immediately following clause while respecting speaker turns and
    // Q&A boundaries.
    var i = 0;
    while (i < work.length - 1) {
      final cur = work[i];
      final next = work[i + 1];
      final curDur = cur.last.endMs - cur.first.startMs;
      final curWords = _effectiveWordCount(cur);
      final nextWords = _effectiveWordCount(next);
      final sameRawCue = cur.last.sourceCueIndex == next.first.sourceCueIndex;
      final curEndsQuestion = _questionEndRegex.hasMatch(cur.last.text.trim());
      final nextEndsQuestion =
          _questionEndRegex.hasMatch(next.last.text.trim());

      final blockQuestionTurn = curEndsQuestion &&
          !nextEndsQuestion &&
          (nextWords <= cfg.tinyMaxWords || !sameRawCue);

      final maxTinyDur =
          sameRawCue ? cfg.shortSameCueMaxDurationMs : cfg.tinyMaxDurationMs;
      final isNearZeroGapTiny = (next.first.startMs - cur.last.endMs) <= 250 &&
          curWords <= cfg.tinyMaxWords;

      if (!blockQuestionTurn &&
          curWords <= cfg.tinyMaxWords &&
          curDur < maxTinyDur &&
          canMerge(
            cur,
            next,
            maxGapMs: cfg.shortOpenerGapMs,
            allowTinyOpenerSlack: isNearZeroGapTiny,
          )) {
        work[i] = <_TimedToken>[...cur, ...next];
        work.removeAt(i + 1);
        continue;
      }
      i++;
    }

    // Pass 2: Backward-merge stranded ultra-short tails (<650ms) originating
    // from the SAME raw cue ONLY when the preceding clause is itself short,
    // preventing a completed long sentence from absorbing a new short sentence
    // and preserving question-and-answer boundaries (`Are you ready? Yes.`).
    var j = 1;
    while (j < work.length) {
      final prev = work[j - 1];
      final cur = work[j];
      final prevDur = prev.last.endMs - prev.first.startMs;
      final curDur = cur.last.endMs - cur.first.startMs;
      final prevWords = _effectiveWordCount(prev);
      final curWords = _effectiveWordCount(cur);
      final sameRawCue = prev.last.sourceCueIndex == cur.first.sourceCueIndex;
      final prevEndsQuestion = _questionEndRegex.hasMatch(prev.last.text.trim());
      final curEndsQuestion = _questionEndRegex.hasMatch(cur.last.text.trim());
      final blockQuestionTurn = prevEndsQuestion && !curEndsQuestion;
      if (!blockQuestionTurn &&
          sameRawCue &&
          curWords <= cfg.tinyMaxWords &&
          curDur < cfg.shortTailMaxDurationMs &&
          prevWords <= cfg.shortTailPrevMaxWords &&
          prevDur <= cfg.shortTailPrevMaxDurationMs &&
          canMerge(
            prev,
            cur,
            maxGapMs: cfg.tinyMergeGapMs,
            allowTinyOpenerSlack: false,
          )) {
        work[j - 1] = <_TimedToken>[...prev, ...cur];
        work.removeAt(j);
        continue;
      }
      j++;
    }

    return work;
  }

  static List<AudioSpeechSpan> _normalizeSpeechSpans(
    List<AudioSpeechSpan> spans,
  ) {
    final valid = <AudioSpeechSpan>[
      for (final s in spans)
        if (s.endMs > s.startMs)
          AudioSpeechSpan(
            startMs: math.max(0, s.startMs),
            endMs: s.endMs,
          ),
    ];
    if (valid.length <= 1) return valid;
    valid.sort((a, b) => a.startMs.compareTo(b.startMs));
    final merged = <AudioSpeechSpan>[valid.first];
    for (var i = 1; i < valid.length; i++) {
      final next = valid[i];
      final prev = merged.last;
      if (next.startMs <= prev.endMs) {
        if (next.endMs > prev.endMs) {
          merged[merged.length - 1] = AudioSpeechSpan(
            startMs: prev.startMs,
            endMs: next.endMs,
          );
        }
      } else {
        merged.add(next);
      }
    }
    return merged;
  }

  static int _speechOverlapMs(List<AudioSpeechSpan> spans, int cs, int ce) {
    if (ce <= cs) return 0;
    var ov = 0;
    for (final s in spans) {
      if (s.endMs <= cs) continue;
      if (s.startMs >= ce) break;
      final lo = math.max(cs, s.startMs);
      final hi = math.min(ce, s.endMs);
      if (hi > lo) ov += hi - lo;
    }
    return ov;
  }

  static int? _findNearestVadGapMidpoint(
    List<AudioSpeechSpan> spans, {
    required int targetMs,
    required int minMs,
    required int maxMs,
    required int radiusMs,
  }) {
    final lo = math.max(minMs, targetMs - radiusMs);
    final hi = math.min(maxMs, targetMs + radiusMs);
    if (hi < lo) return null;
    int? bestMid;
    var bestDist = 1 << 30;
    for (var i = 0; i < spans.length - 1; i++) {
      final gs = spans[i].endMs;
      final ge = spans[i + 1].startMs;
      if (ge < lo) continue;
      if (gs > hi) break;
      if (ge - gs < 120) continue;
      final mid = ((gs + ge) ~/ 2).clamp(lo, hi);
      final dist = (mid - targetMs).abs();
      if (dist < bestDist) {
        bestDist = dist;
        bestMid = mid;
      }
    }
    return bestMid;
  }

  static void _snapSyntheticBoundariesToSpeechGaps({
    required List<List<_TimedToken>> groups,
    required List<int> starts,
    required List<int> ends,
    required List<AudioSpeechSpan> speechSpans,
    required int snapRadiusMs,
  }) {
    if (snapRadiusMs <= 0) return;
    for (var i = 0; i < groups.length - 1; i++) {
      final left = groups[i];
      final right = groups[i + 1];
      if (left.isEmpty || right.isEmpty) continue;
      // Only snap synthetic mid-cue boundaries where both sides came from the
      // exact same raw cue; never shift authoritative inter-cue boundaries.
      if (left.last.sourceCueIndex != right.first.sourceCueIndex) continue;

      final targetMs = right.first.startMs;
      final minBound = math.max(starts[i] + 250, right.first.rawStartMs + 150);
      final maxBound =
          math.min(ends[i + 1] - 250, right.first.rawEndMs - 150);
      if (maxBound <= minBound) continue;

      final candidate = _findNearestVadGapMidpoint(
        speechSpans,
        targetMs: targetMs,
        minMs: minBound,
        maxMs: maxBound,
        radiusMs: snapRadiusMs,
      );
      if (candidate == null) continue;

      // Speech-preservation guard: never starve either side's active speech.
      final preLeftSpeech = _speechOverlapMs(speechSpans, starts[i], ends[i]);
      final preRightSpeech =
          _speechOverlapMs(speechSpans, starts[i + 1], ends[i + 1]);
      final postLeftSpeech =
          _speechOverlapMs(speechSpans, starts[i], candidate);
      final postRightSpeech =
          _speechOverlapMs(speechSpans, candidate, ends[i + 1]);
      if ((preLeftSpeech > 0 &&
              postLeftSpeech < math.max(120, preLeftSpeech ~/ 2)) ||
          (preRightSpeech > 0 &&
              postRightSpeech < math.max(120, preRightSpeech ~/ 2))) {
        continue;
      }

      ends[i] = candidate;
      starts[i + 1] = candidate;
    }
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
    if (_ellipsisEndRegex.hasMatch(trimmed)) return false;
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
