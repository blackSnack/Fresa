import 'package:core_foundation/core_foundation.dart';

/// Two-layer data-driven token filter and uppercase technical acronym guard
/// (ADR-0009).
///
/// Layer 1 handles strictly language-agnostic non-word tokens (punctuation,
/// numbers, Emoji, and subtitle SFX tags). All language-specific interjections,
/// filler words, function POS tags, and colloquial abbreviation exclusions come
/// exclusively from [LanguageFilterPackData] with zero hardcoded English lists.
abstract final class BlindTokenFilter {
  static final RegExp _unicodeLetter = RegExp(r'\p{L}', unicode: true);
  static final RegExp _edgeOuterPunct = RegExp(
    r"^[^\p{L}\p{N}'\u2019]+|[^\p{L}\p{N}'\u2019]+$",
    unicode: true,
  );
  static final RegExp _trailingDots = RegExp(r'\.+$');
  static final RegExp _possessiveTail = RegExp(r"['\u2019].*$");

  /// Layer 1 language-agnostic filter: empty tokens, subtitle SFX tags
  /// (`[...]`, `(...)`, `<...>`, `{...}`, `♪...♪`, `♫...♫`, `*...*`), and
  /// tokens containing zero Unicode letters (punctuation, numbers, Emoji).
  static bool isLanguageAgnosticSkip(String surface) {
    final trimmed = surface.trim();
    if (trimmed.isEmpty) return true;
    if (_isSoundEffectTag(trimmed)) return true;
    if (!_unicodeLetter.hasMatch(trimmed)) return true;
    return false;
  }

  /// Normalizes a surface token for Layer 2 pack-data lookup without applying
  /// language-specific morphology rules.
  static String normalizeTokenSurface(String surface) =>
      surface.trim().replaceAll(_edgeOuterPunct, '').toLowerCase();

  /// Evaluates Layer 1 followed by Layer 2 ([packData]) skip rules.
  static bool shouldSkip({
    required String surface,
    required LanguageFilterPackData packData,
    String? lemma,
    String? pos,
  }) {
    if (isLanguageAgnosticSkip(surface)) return true;

    final normalizedPos = pos?.trim().toLowerCase();
    if (normalizedPos != null &&
        normalizedPos.isNotEmpty &&
        packData.functionPosTags.contains(normalizedPos)) {
      return true;
    }

    final normalizedSurface = normalizeTokenSurface(surface);
    if (normalizedSurface.isEmpty) return true;

    if (!_matchesProtectedUppercaseAcronym(
      surface: surface,
      uppercaseTechnicalAcronyms: packData.uppercaseTechnicalAcronyms,
    )) {
      if (packData.filterWords.contains(normalizedSurface)) return true;

      final normalizedLemma = lemma?.trim().toLowerCase();
      if (normalizedLemma != null &&
          normalizedLemma.isNotEmpty &&
          packData.filterWords.contains(normalizedLemma)) {
        return true;
      }

      final abbrevCandidate = normalizedSurface.replaceAll(_trailingDots, '');
      if (abbrevCandidate.isNotEmpty &&
          packData.abbreviationExclusions.contains(abbrevCandidate)) {
        return true;
      }
      if (normalizedLemma != null &&
          normalizedLemma.isNotEmpty &&
          packData.abbreviationExclusions
              .contains(normalizedLemma.replaceAll(_trailingDots, ''))) {
        return true;
      }
    }

    return false;
  }

  static bool _matchesProtectedUppercaseAcronym({
    required String surface,
    required Set<String> uppercaseTechnicalAcronyms,
  }) {
    if (uppercaseTechnicalAcronyms.isEmpty) return false;
    final stem = _extractAcronymStem(surface);
    if (!_isAllCapsAcronym(stem)) return false;
    return uppercaseTechnicalAcronyms.contains(stem);
  }

  /// Returns `true` when [candidateHeadword] is an ALL-CAPS technical acronym
  /// (at least 2 cased letters, e.g. `HMM`) while [surface] is not ALL-CAPS
  /// (e.g. `Hmm` or `hmm`), blocking false cross-sense matches (ADR-0009).
  static bool isUppercaseAcronymMismatch({
    required String surface,
    required String candidateHeadword,
  }) {
    final candidateCore = _extractAcronymStem(candidateHeadword);
    if (!_isAllCapsAcronym(candidateCore)) return false;
    final surfaceCore = _extractAcronymStem(surface);
    return !_isAllCapsAcronym(surfaceCore);
  }

  /// Returns `true` if [sense] should be rejected because [surface] fails the
  /// uppercase technical acronym case guard against [sense.headwordDisplay] or
  /// [packData.uppercaseTechnicalAcronyms].
  static bool isBlockedByAcronymCaseGuard({
    required String surface,
    required CoarseSense sense,
    required LanguageFilterPackData packData,
  }) {
    final display = sense.headwordDisplay;
    if (display != null &&
        isUppercaseAcronymMismatch(
          surface: surface,
          candidateHeadword: display,
        )) {
      return true;
    }

    for (final acronym in packData.uppercaseTechnicalAcronyms) {
      if (acronym.toLowerCase() == sense.lemma &&
          isUppercaseAcronymMismatch(
            surface: surface,
            candidateHeadword: acronym,
          )) {
        return true;
      }
    }
    return false;
  }

  static bool _isSoundEffectTag(String trimmed) {
    if (trimmed.length < 2) return false;
    final first = trimmed[0];
    final last = trimmed[trimmed.length - 1];
    return (first == '[' && last == ']') ||
        (first == '(' && last == ')') ||
        (first == '<' && last == '>') ||
        (first == '{' && last == '}') ||
        (first == '♪' && last == '♪') ||
        (first == '♫' && last == '♫') ||
        (first == '*' && last == '*');
  }

  static String _extractAcronymStem(String raw) {
    final stripped = raw.trim().replaceAll(_edgeOuterPunct, '');
    return stripped.replaceAll(_possessiveTail, '');
  }

  static bool _isAllCapsAcronym(String value) {
    if (value.length < 2) return false;
    final letters = _unicodeLetter.allMatches(value).length;
    if (letters < 2) return false;
    return value == value.toUpperCase() && value != value.toLowerCase();
  }
}
