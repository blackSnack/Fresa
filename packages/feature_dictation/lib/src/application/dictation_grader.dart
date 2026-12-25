import 'package:engine_language/engine_language.dart';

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

/// UI-safe dictation grading facade hiding `engine_language` types from
/// `lib/src/ui/` (ADR-0007 Rule #1).
final class DictationSessionGrader {
  const DictationSessionGrader(this._languagePack);

  final StudyLanguagePack _languagePack;

  String normalizeLoose(String token) =>
      DictationGrader.normalizeLoose(token, languagePack: _languagePack);

  bool isWordMatchLoose(String typed, String expected) =>
      DictationGrader.isWordMatchLoose(
        typed,
        expected,
        languagePack: _languagePack,
      );

  List<SentenceSlot> tokenizeSentenceForSlots(String sentence) =>
      DictationGrader.tokenizeSentenceForSlots(
        sentence,
        languagePack: _languagePack,
      );

  List<WordDiffSegment> diffFullSentence(
    String typedSentence,
    String expectedSentence,
  ) =>
      DictationGrader.diffFullSentence(
        typedSentence,
        expectedSentence,
        languagePack: _languagePack,
      );
}

/// Loose grading, punctuation-slot tokenizer, progressive hints, and sentence diff
/// backed by [StudyLanguagePack] (`en`/`es`/`ja`/`zh`/`ko`, or dynamically
/// registered packs via `languagePackRegistryProvider`, #124 §5, #154).
final class DictationGrader {
  const DictationGrader._();

  /// Normalizes case and strips punctuation (plus apostrophes for English)
  /// through [languagePack] (defaults to [BaseLanguagePacks.en]).
  static String normalizeLoose(
    String token, {
    StudyLanguagePack? languagePack,
  }) =>
      (languagePack ?? BaseLanguagePacks.en).normalizeForLooseGrading(token);

  /// Loose comparison through [languagePack] (defaults to [BaseLanguagePacks.en]).
  static bool isWordMatchLoose(
    String typed,
    String expected, {
    StudyLanguagePack? languagePack,
  }) =>
      (languagePack ?? BaseLanguagePacks.en)
          .isWordMatchLoose(typed, expected);

  /// Splits [sentence] into word slots through [languagePack] while preserving
  /// leading/trailing punctuation (defaults to [BaseLanguagePacks.en]).
  static List<SentenceSlot> tokenizeSentenceForSlots(
    String sentence, {
    StudyLanguagePack? languagePack,
  }) {
    final pack = languagePack ?? BaseLanguagePacks.en;
    return pack
        .tokenizeSentence(sentence)
        .map(
          (token) => SentenceSlot(
            index: token.index,
            leadingPunctuation: token.leadingPunctuation,
            word: token.word,
            trailingPunctuation: token.trailingPunctuation,
          ),
        )
        .toList(growable: false);
  }

  /// Builds progressive hint (`level 1`: first Unicode code point (rune) +
  /// underscores; `level >= 2`: full word). Uses runes so non-BMP characters
  /// never split across UTF-16 surrogates.
  static String buildHint(String expectedWord, {required int level}) {
    if (expectedWord.isEmpty || level <= 0) return '';
    if (level >= 2) return expectedWord;
    final runes = expectedWord.runes.toList(growable: false);
    if (runes.isEmpty) return '';
    final first = String.fromCharCode(runes.first);
    final rest = List<String>.filled(
      (runes.length - 1).clamp(1, 12),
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

  /// Aligns [typedSentence] against [expectedSentence] using normalized LCS diff
  /// backed by [languagePack] (defaults to [BaseLanguagePacks.en]).
  static List<WordDiffSegment> diffFullSentence(
    String typedSentence,
    String expectedSentence, {
    StudyLanguagePack? languagePack,
  }) {
    final pack = languagePack ?? BaseLanguagePacks.en;
    final expectedSlots =
        tokenizeSentenceForSlots(expectedSentence, languagePack: pack);
    final expectedWords =
        expectedSlots.map((s) => s.word).toList(growable: false);
    final typedTokens =
        tokenizeSentenceForSlots(typedSentence, languagePack: pack)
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
        if (isWordMatchLoose(
          typedTokens[j],
          expectedWords[i],
          languagePack: pack,
        )) {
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
      if (isWordMatchLoose(
        typedTokens[j],
        expectedWords[i],
        languagePack: pack,
      )) {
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
