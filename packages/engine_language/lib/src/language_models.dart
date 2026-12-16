import 'package:core_foundation/core_foundation.dart';

/// Supported CEFR proficiency levels ordered from beginner (A1) to mastery (C2).
enum CefrLevel {
  a1(1, 'A1', '入门'),
  a2(2, 'A2', '初级'),
  b1(3, 'B1', '中级'),
  b2(4, 'B2', '中高级'),
  c1(5, 'C1', '高级'),
  c2(6, 'C2', '精通');

  const CefrLevel(this.rank, this.label, this.descriptorZh);

  final int rank;
  final String label;
  final String descriptorZh;

  static CefrLevel parse(String? raw, {CefrLevel fallback = CefrLevel.b1}) {
    final upper = raw?.trim().toUpperCase();
    for (final value in CefrLevel.values) {
      if (value.label == upper) return value;
    }
    return fallback;
  }
}

/// Per-language vocabulary recognition switches stored in `app_settings`.
/// Frozen invariant: [autoAddToFlashcards] defaults to `false`.
final class VocabRecognitionPrefs {
  const VocabRecognitionPrefs({
    this.highlightUnfamiliar = true,
    this.blindRevealUnfamiliarOnly = true,
    this.autoAddToFlashcards = false,
  });

  const VocabRecognitionPrefs.defaults()
      : highlightUnfamiliar = true,
        blindRevealUnfamiliarOnly = true,
        autoAddToFlashcards = false;

  final bool highlightUnfamiliar;
  final bool blindRevealUnfamiliarOnly;
  final bool autoAddToFlashcards;

  VocabRecognitionPrefs copyWith({
    bool? highlightUnfamiliar,
    bool? blindRevealUnfamiliarOnly,
    bool? autoAddToFlashcards,
  }) {
    return VocabRecognitionPrefs(
      highlightUnfamiliar: highlightUnfamiliar ?? this.highlightUnfamiliar,
      blindRevealUnfamiliarOnly:
          blindRevealUnfamiliarOnly ?? this.blindRevealUnfamiliarOnly,
      autoAddToFlashcards: autoAddToFlashcards ?? this.autoAddToFlashcards,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'highlightUnfamiliar': highlightUnfamiliar,
        'blindRevealUnfamiliarOnly': blindRevealUnfamiliarOnly,
        'autoAddToFlashcards': autoAddToFlashcards,
      };

  factory VocabRecognitionPrefs.fromJson(Map<String, dynamic> json) {
    return VocabRecognitionPrefs(
      highlightUnfamiliar: json['highlightUnfamiliar'] as bool? ?? true,
      blindRevealUnfamiliarOnly:
          json['blindRevealUnfamiliarOnly'] as bool? ?? true,
      autoAddToFlashcards: json['autoAddToFlashcards'] as bool? ?? false,
    );
  }
}

/// Offline core dictionary entry returned by [CoreEnDictionary] and [CefrAnalyzer].
final class DictEntry {
  const DictEntry({
    required this.lemma,
    required this.cefr,
    required this.ipaUk,
    required this.ipaUs,
    required this.pos,
    required this.meaningZh,
    required this.meaningEn,
    this.example = '',
  });

  final String lemma;
  final CefrLevel cefr;
  final String ipaUk;
  final String ipaUs;
  final String pos;
  final String meaningZh;
  final String meaningEn;
  final String example;
}

/// Token emitted by [CefrAnalyzer.analyzeCue] preserving raw surface spelling.
final class AnalyzedToken {
  const AnalyzedToken({
    required this.surface,
    required this.normalized,
    required this.lemma,
    required this.isWord,
    required this.isUnfamiliar,
    this.cefr,
  });

  final String surface;
  final String normalized;
  final String lemma;
  final bool isWord;
  final bool isUnfamiliar;
  final CefrLevel? cefr;
}

/// Supported English TTS accent variants (`UK` / `US`).
enum PronunciationAccent {
  uk('en-GB'),
  us('en-US');

  const PronunciationAccent(this.localeTag);

  final String localeTag;
}

/// Platform-agnostic TTS interface invoked for offline `UK`/`US` pronunciation.
abstract interface class PronunciationSpeaker {
  Future<Result<void, EchoError>> speak(
    String text, {
    required PronunciationAccent accent,
  });

  Future<void> stop();
}

/// Deterministic test/stub speaker recording spoken words and requested accents.
final class FakePronunciationSpeaker implements PronunciationSpeaker {
  final List<({String text, PronunciationAccent accent})> spoken =
      <({String text, PronunciationAccent accent})>[];
  bool stopped = false;

  @override
  Future<Result<void, EchoError>> speak(
    String text, {
    required PronunciationAccent accent,
  }) async {
    stopped = false;
    spoken.add((text: text, accent: accent));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<void> stop() async {
    stopped = true;
  }
}
