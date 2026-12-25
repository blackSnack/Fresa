import 'package:meta/meta.dart';

/// Pure-Dart word/clause dictation slot preserving surrounding punctuation
/// produced by a [StudyLanguagePack] (#124 §5, #154).
@immutable
final class DictationToken {
  const DictationToken({
    required this.index,
    required this.leadingPunctuation,
    required this.word,
    required this.trailingPunctuation,
  });

  final int index;
  final String leadingPunctuation;
  final String word;
  final String trailingPunctuation;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DictationToken &&
          runtimeType == other.runtimeType &&
          index == other.index &&
          leadingPunctuation == other.leadingPunctuation &&
          word == other.word &&
          trailingPunctuation == other.trailingPunctuation;

  @override
  int get hashCode =>
      Object.hash(index, leadingPunctuation, word, trailingPunctuation);

  @override
  String toString() =>
      'DictationToken($index, lead: "$leadingPunctuation", word: "$word", trail: "$trailingPunctuation")';
}

/// Tokenization and loose-grading strategy selector owned by each language pack.
enum DictationTokenizerMode {
  english,
  spanish,
  japanese,
  chinese,
  korean,
  whitespace,
}

/// Pure-Dart language pack port consumed by dictation tokenization and loose
/// grading (#124 §5, ADR-0007).
///
/// English preserves the full legacy loose-grading rules (case-insensitive,
/// strips punctuation and apostrophes so `dont == don't`). Spanish, Japanese,
/// Chinese, and Korean provide safe basic tokenization without crashing or
/// going out of bounds.
abstract interface class StudyLanguagePack {
  String get code;
  String get displayNameZh;
  String get nativeName;

  /// Normalizes a single token for loose dictation comparison.
  String normalizeForLooseGrading(String token);

  /// Compares [typed] against [expected] under this language's loose rules.
  bool isWordMatchLoose(String typed, String expected);

  /// Splits [sentence] into dictation slots preserving surrounding punctuation.
  List<DictationToken> tokenizeSentence(String sentence);
}

enum _RuneScript {
  kanji,
  hiragana,
  katakana,
  hangul,
  latin,
  digit,
  otherWord,
}

/// Pure-Dart, rune-safe basic tokenization and loose-grading helpers backing
/// [StudyLanguagePack] implementations across `en`/`es`/`ja`/`zh`/`ko`.
abstract final class DictationTokenizerEngine {
  static final RegExp _englishSlotPattern = RegExp(
    r"^([^\p{L}\p{N}\p{M}]*)([\p{L}\p{N}\p{M}'’\-]+)([^\p{L}\p{N}\p{M}]*)$",
    unicode: true,
  );
  static final RegExp _apostrophePattern = RegExp(r"['’‘`]");
  static final RegExp _nonWordChars =
      RegExp(r'[^\p{L}\p{N}\p{M}]', unicode: true);
  static final RegExp _wordRunePattern =
      RegExp(r'[\p{L}\p{N}\p{M}]', unicode: true);
  static final RegExp _combiningMarkPattern = RegExp(r'\p{M}', unicode: true);
  static final RegExp _whitespacePattern = RegExp(r'\s+');

  static const Set<int> _openingPunctRunes = <int>{
    0x0028, // (
    0x005B, // [
    0x007B, // {
    0x00AB, // «
    0x00A1, // ¡
    0x00BF, // ¿
    0x2018, // ‘
    0x201C, // “
    0x3008, // 〈
    0x300A, // 《
    0x300C, // 「
    0x300E, // 『
    0x3010, // 【
    0x3014, // 〔
    0xFF08, // （
    0xFF3B, // ［
    0xFF5B, // ｛
  };

  /// Normalizes [token] according to [mode]'s loose grading rules.
  ///
  /// Strips whitespace, lowercases, and removes non-word characters (including
  /// apostrophes for English `dont == don't` and surrounding punctuation).
  static String normalizeForLooseGrading(
    String token, {
    required DictationTokenizerMode mode,
  }) {
    final lower = token.trim().toLowerCase();
    if (lower.isEmpty) return '';
    return lower
        .replaceAll(_apostrophePattern, '')
        .replaceAll(_nonWordChars, '');
  }

  /// Loose comparison returning `true` when normalized non-empty tokens match.
  static bool isWordMatchLoose(
    String typed,
    String expected, {
    required DictationTokenizerMode mode,
  }) {
    final normExpected = normalizeForLooseGrading(expected, mode: mode);
    if (normExpected.isEmpty) return false;
    final normTyped = normalizeForLooseGrading(typed, mode: mode);
    return normTyped == normExpected;
  }

  /// Splits [sentence] safely into [DictationToken]s without ever slicing
  /// UTF-16 surrogate pairs or throwing on empty / punctuation-only input.
  static List<DictationToken> tokenizeSentence(
    String sentence, {
    required DictationTokenizerMode mode,
  }) {
    final trimmed = sentence.trim();
    if (trimmed.isEmpty) return const <DictationToken>[];
    return switch (mode) {
      DictationTokenizerMode.english => _tokenizeEnglish(trimmed),
      DictationTokenizerMode.spanish ||
      DictationTokenizerMode.korean ||
      DictationTokenizerMode.whitespace =>
        _tokenizeWhitespaceWithPunctSplit(trimmed, mode: mode),
      DictationTokenizerMode.chinese =>
        _tokenizeByScript(trimmed, splitKanaKanji: false, mode: mode),
      DictationTokenizerMode.japanese =>
        _tokenizeByScript(trimmed, splitKanaKanji: true, mode: mode),
    };
  }

  static List<DictationToken> _tokenizeEnglish(String sentence) {
    final rawTokens = sentence
        .split(_whitespacePattern)
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

    final tokens = <DictationToken>[];
    var idx = 0;
    for (final raw in rawTokens) {
      final match = _englishSlotPattern.firstMatch(raw);
      if (match != null) {
        final core = match.group(2)!;
        if (normalizeForLooseGrading(
          core,
          mode: DictationTokenizerMode.english,
        ).isEmpty) {
          continue;
        }
        tokens.add(
          DictationToken(
            index: idx++,
            leadingPunctuation: match.group(1) ?? '',
            word: core,
            trailingPunctuation: match.group(3) ?? '',
          ),
        );
      } else if (normalizeForLooseGrading(
        raw,
        mode: DictationTokenizerMode.english,
      ).isNotEmpty) {
        tokens.add(
          DictationToken(
            index: idx++,
            leadingPunctuation: '',
            word: raw,
            trailingPunctuation: '',
          ),
        );
      }
    }
    return tokens;
  }

  static List<DictationToken> _tokenizeWhitespaceWithPunctSplit(
    String sentence, {
    required DictationTokenizerMode mode,
  }) {
    final rawTokens = sentence
        .split(_whitespacePattern)
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

    final tokens = <DictationToken>[];
    var idx = 0;
    for (final raw in rawTokens) {
      final runes = raw.runes.toList(growable: false);
      final leading = StringBuffer();
      final wordBuf = StringBuffer();
      final trailing = StringBuffer();
      var sawWord = false;
      var inTrailing = false;

      void flush() {
        final word = wordBuf.toString();
        if (word.isNotEmpty &&
            normalizeForLooseGrading(word, mode: mode).isNotEmpty) {
          tokens.add(
            DictationToken(
              index: idx++,
              leadingPunctuation: leading.toString(),
              word: word,
              trailingPunctuation: trailing.toString(),
            ),
          );
        }
        leading.clear();
        wordBuf.clear();
        trailing.clear();
        sawWord = false;
        inTrailing = false;
      }

      for (var i = 0; i < runes.length; i++) {
        final rune = runes[i];
        final ch = String.fromCharCode(rune);
        final isWord = _isWordRune(rune, ch);
        final isInternalConnector = sawWord &&
            !inTrailing &&
            (rune == 0x0027 || // '
                rune == 0x2019 || // ’
                rune == 0x002D) && // -
            i + 1 < runes.length &&
            _isWordRune(runes[i + 1], String.fromCharCode(runes[i + 1]));

        if (isWord || isInternalConnector) {
          if (inTrailing) {
            flush();
          }
          wordBuf.write(ch);
          sawWord = true;
        } else if (!sawWord) {
          leading.write(ch);
        } else if (_openingPunctRunes.contains(rune)) {
          flush();
          leading.write(ch);
        } else {
          trailing.write(ch);
          inTrailing = true;
        }
      }
      flush();
    }
    return tokens;
  }

  static List<DictationToken> _tokenizeByScript(
    String sentence, {
    required bool splitKanaKanji,
    required DictationTokenizerMode mode,
  }) {
    final runes = sentence.runes.toList(growable: false);
    final tokens = <DictationToken>[];
    final pendingLeading = StringBuffer();
    final currentWord = StringBuffer();
    final currentTrailing = StringBuffer();
    String currentLeading = '';
    _RuneScript? currentScript;

    void flushCurrent() {
      final word = currentWord.toString();
      if (word.isNotEmpty &&
          normalizeForLooseGrading(word, mode: mode).isNotEmpty) {
        tokens.add(
          DictationToken(
            index: tokens.length,
            leadingPunctuation: currentLeading,
            word: word,
            trailingPunctuation: currentTrailing.toString(),
          ),
        );
      }
      currentLeading = '';
      currentWord.clear();
      currentTrailing.clear();
      currentScript = null;
    }

    for (var i = 0; i < runes.length; i++) {
      final rune = runes[i];
      final ch = String.fromCharCode(rune);

      if (_whitespacePattern.hasMatch(ch)) {
        if (currentWord.isNotEmpty) {
          flushCurrent();
        }
        continue;
      }

      final isCombining = _combiningMarkPattern.hasMatch(ch);
      if (isCombining && currentWord.isNotEmpty && currentTrailing.isEmpty) {
        currentWord.write(ch);
        continue;
      }

      final isChoonpu = rune == 0x30FC; // ー (Unicode Lm, matched by \p{L})
      final isInterpunct = rune == 0x30FB; // ・
      final isWord = !isInterpunct &&
          (isChoonpu ? splitKanaKanji : _isWordRune(rune, ch));

      if (!isWord) {
        if (_openingPunctRunes.contains(rune)) {
          if (currentWord.isNotEmpty) {
            flushCurrent();
          }
          pendingLeading.write(ch);
        } else if (currentWord.isNotEmpty) {
          currentTrailing.write(ch);
        } else if (tokens.isNotEmpty) {
          final last = tokens.removeLast();
          tokens.add(
            DictationToken(
              index: last.index,
              leadingPunctuation: last.leadingPunctuation,
              word: last.word,
              trailingPunctuation: '${last.trailingPunctuation}$ch',
            ),
          );
        } else {
          pendingLeading.write(ch);
        }
        continue;
      }

      final nextScript = _classifyScript(
        rune,
        splitKanaKanji: splitKanaKanji,
        previousScript: currentScript,
      );

      final shouldBreak = currentWord.isNotEmpty &&
          (currentTrailing.isNotEmpty || currentScript != nextScript);
      if (shouldBreak) {
        flushCurrent();
      }
      if (currentWord.isEmpty) {
        currentLeading = pendingLeading.toString();
        pendingLeading.clear();
      }
      currentWord.write(ch);
      currentScript = nextScript;
    }

    flushCurrent();
    return tokens;
  }

  static bool _isWordRune(int rune, String ch) {
    if (rune == 0x3005 || // 々
        rune == 0x3006 || // 〆
        rune == 0x3007 || // 〇
        rune == 0x30F6) { // ヶ
      return true;
    }
    return _wordRunePattern.hasMatch(ch);
  }

  static _RuneScript _classifyScript(
    int rune, {
    required bool splitKanaKanji,
    required _RuneScript? previousScript,
  }) {
    if (rune == 0x30FC &&
        (previousScript == _RuneScript.katakana ||
            previousScript == _RuneScript.hiragana)) {
      return previousScript!;
    }
    if (rune >= 0x30 && rune <= 0x39) return _RuneScript.digit;
    if ((rune >= 0x41 && rune <= 0x5A) ||
        (rune >= 0x61 && rune <= 0x7A) ||
        (rune >= 0x00C0 && rune <= 0x024F)) {
      return _RuneScript.latin;
    }
    if (_isHanRune(rune)) return _RuneScript.kanji;
    if (splitKanaKanji) {
      if ((rune >= 0x3041 && rune <= 0x3096) ||
          (rune >= 0x309D && rune <= 0x309F)) {
        return _RuneScript.hiragana;
      }
      if ((rune >= 0x30A1 && rune <= 0x30FA) ||
          (rune >= 0x30FC && rune <= 0x30FF) ||
          (rune >= 0xFF66 && rune <= 0xFF9F)) {
        return _RuneScript.katakana;
      }
    }
    if ((rune >= 0xAC00 && rune <= 0xD7A3) ||
        (rune >= 0x1100 && rune <= 0x11FF) ||
        (rune >= 0x3130 && rune <= 0x318F)) {
      return _RuneScript.hangul;
    }
    return _RuneScript.otherWord;
  }

  static bool _isHanRune(int rune) {
    return (rune >= 0x4E00 && rune <= 0x9FFF) ||
        (rune >= 0x3400 && rune <= 0x4DBF) ||
        (rune >= 0xF900 && rune <= 0xFAFF) ||
        (rune >= 0x20000 && rune <= 0x323AF) ||
        rune == 0x3005 || // 々
        rune == 0x3006 || // 〆
        rune == 0x3007 || // 〇
        rune == 0x30F6; // ヶ
  }
}
