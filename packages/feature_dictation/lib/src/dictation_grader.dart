/// Single word token with surrounding pre-filled punctuation for typewriter slots.
final class SentenceSlot {
  const SentenceSlot({
    required this.index,
    required this.leadingPunctuation,
    required this.word,
    required this.trailingPunctuation,
  });

  final int index;
  final String leadingPunctuation;
  final String word;
  final String trailingPunctuation;
}

/// Status of an expected vs typed word in full-sentence blind diff mode.
enum WordDiffStatus {
  correct,
  wrong,
  missing,
  extra,
}

/// Diff segment returned by [DictationGrader.diffFullSentence].
final class WordDiffSegment {
  const WordDiffSegment({
    required this.status,
    required this.expected,
    required this.typed,
  });

  final WordDiffStatus status;
  final String? expected;
  final String? typed;
}

/// Loose grading, punctuation-slot tokenizer, progressive hints, and sentence diff.
final class DictationGrader {
  const DictationGrader._();

  static final RegExp _slotPattern = RegExp(
    r"^([^\p{L}\p{N}]*)([\p{L}\p{N}'’\-]+)([^\p{L}\p{N}]*)$",
    unicode: true,
  );
  static final RegExp _apostrophePattern = RegExp(r"['’‘`]");
  static final RegExp _nonWordChars = RegExp(r'[^\p{L}\p{N}]', unicode: true);

  /// Normalizes case, strips apostrophes (`don't == dont`), and strips punctuation.
  static String normalizeLoose(String token) {
    final lower = token.trim().toLowerCase();
    final noApos = lower.replaceAll(_apostrophePattern, '');
    return noApos.replaceAll(_nonWordChars, '');
  }

  /// Loose comparison returning `true` for matching case/apostrophe variants.
  static bool isWordMatchLoose(String typed, String expected) {
    final normTyped = normalizeLoose(typed);
    final normExpected = normalizeLoose(expected);
    if (normExpected.isEmpty) return false;
    return normTyped == normExpected;
  }

  /// Splits [sentence] into word slots while keeping punctuation pre-filled.
  static List<SentenceSlot> tokenizeSentenceForSlots(String sentence) {
    final rawTokens = sentence
        .trim()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

    final slots = <SentenceSlot>[];
    var idx = 0;
    for (final raw in rawTokens) {
      final m = _slotPattern.firstMatch(raw);
      if (m != null) {
        final core = m.group(2)!;
        if (normalizeLoose(core).isEmpty) continue;
        slots.add(
          SentenceSlot(
            index: idx++,
            leadingPunctuation: m.group(1) ?? '',
            word: core,
            trailingPunctuation: m.group(3) ?? '',
          ),
        );
      } else {
        final cleaned = normalizeLoose(raw);
        if (cleaned.isNotEmpty) {
          slots.add(
            SentenceSlot(
              index: idx++,
              leadingPunctuation: '',
              word: raw,
              trailingPunctuation: '',
            ),
          );
        }
      }
    }
    return slots;
  }

  /// Builds progressive hint (`level 1`: first letter + underscores; `level >= 2`: full word).
  static String buildHint(String expectedWord, {required int level}) {
    if (expectedWord.isEmpty || level <= 0) return '';
    if (level >= 2) return expectedWord;
    final first = expectedWord.substring(0, 1);
    final rest = List<String>.filled(
      (expectedWord.length - 1).clamp(1, 12),
      '_',
    ).join();
    return '$first$rest';
  }

  /// Decides whether transitioning from [previous] to [next] represents a valid
  /// character insertion that should trigger the typing keystroke SFX.
  static bool shouldPlayKeySfx(
    String previous,
    String next, {
    bool allowTrailingSpace = false,
    bool wasError = false,
    bool isHintActive = false,
  }) {
    if (next.isEmpty) return false;
    if (!allowTrailingSpace && next.endsWith(' ')) return false;
    if (isHintActive) {
      final prevBlanks = _countChar(previous, 0x5F); // '_'
      final nextBlanks = _countChar(next, 0x5F);
      if (nextBlanks < prevBlanks) return true;
    }
    if (next.length > previous.length) return true;
    if (wasError) {
      final isPureBackspace =
          next.length < previous.length && previous.startsWith(next);
      return !isPureBackspace && next != previous;
    }
    return false;
  }

  static int _countChar(String text, int codeUnit) {
    var count = 0;
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == codeUnit) count++;
    }
    return count;
  }

  /// Aligns [typedSentence] against [expectedSentence] using normalized LCS diff.
  static List<WordDiffSegment> diffFullSentence(
    String typedSentence,
    String expectedSentence,
  ) {
    final expectedSlots = tokenizeSentenceForSlots(expectedSentence);
    final expectedWords =
        expectedSlots.map((s) => s.word).toList(growable: false);
    final typedTokens = tokenizeSentenceForSlots(typedSentence)
        .map((s) => s.word)
        .toList(growable: false);

    final n = expectedWords.length;
    final m = typedTokens.length;
    final dp = List<List<int>>.generate(
      n + 1,
      (_) => List<int>.filled(m + 1, 0),
    );

    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        if (isWordMatchLoose(typedTokens[j], expectedWords[i])) {
          dp[i][j] = 1 + dp[i + 1][j + 1];
        } else {
          dp[i][j] = dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1];
        }
      }
    }

    final result = <WordDiffSegment>[];
    var i = 0;
    var j = 0;
    while (i < n && j < m) {
      if (isWordMatchLoose(typedTokens[j], expectedWords[i])) {
        result.add(
          WordDiffSegment(
            status: WordDiffStatus.correct,
            expected: expectedWords[i],
            typed: typedTokens[j],
          ),
        );
        i++;
        j++;
      } else if (dp[i + 1][j] == dp[i][j + 1] &&
          i + 1 <= n &&
          j + 1 <= m &&
          dp[i + 1][j + 1] == dp[i][j]) {
        // Direct substitution: expected[i] typed wrong as typedTokens[j]
        result.add(
          WordDiffSegment(
            status: WordDiffStatus.wrong,
            expected: expectedWords[i],
            typed: typedTokens[j],
          ),
        );
        i++;
        j++;
      } else if (dp[i + 1][j] >= dp[i][j + 1]) {
        result.add(
          WordDiffSegment(
            status: WordDiffStatus.missing,
            expected: expectedWords[i],
            typed: null,
          ),
        );
        i++;
      } else {
        result.add(
          WordDiffSegment(
            status: WordDiffStatus.extra,
            expected: null,
            typed: typedTokens[j],
          ),
        );
        j++;
      }
    }
    while (i < n) {
      result.add(
        WordDiffSegment(
          status: WordDiffStatus.missing,
          expected: expectedWords[i],
          typed: null,
        ),
      );
      i++;
    }
    while (j < m) {
      result.add(
        WordDiffSegment(
          status: WordDiffStatus.extra,
          expected: null,
          typed: typedTokens[j],
        ),
      );
      j++;
    }
    return result;
  }
}
