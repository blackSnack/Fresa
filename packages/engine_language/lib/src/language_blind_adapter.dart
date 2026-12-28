import 'package:core_foundation/core_foundation.dart';
import 'package:meta/meta.dart';

import 'blind_token_filter.dart';
import 'english_lemmatizer.dart';
import 'study_language_pack.dart';

/// Language-specific blind-gloss tokenization, lemmatization, base safety
/// filter rules, and compact short-gloss normalization (ADR-0010).
///
/// Core blind-gloss algorithms live once in [BlindGlossPipeline] and
/// [BlindGlossPreAnalyzer]; adding or upgrading a language (`en`/`es`/`ja`/
/// `zh`/`ko` or synthetic packs) registers a [LanguageBlindAdapter] without
/// duplicating core logic or hardcoding English lists in shared code.
abstract interface class LanguageBlindAdapter {
  StudyLibraryId get studyLanguage;
  String get adapterVersion;

  /// Tokenizes [cueText] into exact UTF-16 span [CueTokenInput]s for this
  /// language.
  List<CueTokenInput> tokenizeCue(String cueText);

  /// Normalizes/lemmatizes [surface] under this language's morphology rules.
  String lemmatize(String surface, {String? pos});

  /// Built-in base safety filter rules owned by this language (interjections,
  /// colloquial abbreviations, uppercase technical acronyms, function POS).
  LanguageFilterPackData get baseSafetyFilterData;

  /// Cross-mode must-reject canonical lowercase lemmas that must never be
  /// auto-displayed as blind glosses.
  Set<String> get mustRejectLemmas;

  /// Normalizes a raw basic-lexicon first meaning into a concise single-line
  /// short gloss for [glossLanguage]. Returns `''` when no valid short gloss
  /// remains.
  String cleanBasicShortGloss(
    String rawMeaning, {
    required LanguageTag glossLanguage,
  });
}

final RegExp _latinCueTokenPattern = RegExp(
  r"\[[^\]]+\]|\([^)]+\)|<[^>]+>|\{[^}]+\}|♪[^♪]+♪|♫[^♫]+♫|\*[^*]+\*|[\p{L}\p{N}]+(?:['\u2019][\p{L}\p{N}]+)*",
  unicode: true,
);

/// Pure-Dart whitespace/Latin cue tokenizer preserving SFX tags, contractions,
/// original casing, exact UTF-16 spans, and per-normalized-surface occurrence
/// indices.
List<CueTokenInput> tokenizeCueLatinWithSpans(String cueText) {
  if (cueText.trim().isEmpty) return const <CueTokenInput>[];

  final tokens = <CueTokenInput>[];
  final occurrenceCounts = <String, int>{};
  var tokenIndex = 0;

  for (final match in _latinCueTokenPattern.allMatches(cueText)) {
    final surface = match.group(0);
    if (surface == null || surface.isEmpty) continue;
    final spanRes = Utf16Span.create(start: match.start, end: match.end);
    if (spanRes.isErr) continue;

    final normalizedKey = BlindTokenFilter.normalizeTokenSurface(surface);
    final occKey = normalizedKey.isEmpty ? surface : normalizedKey;
    final occIndex = occurrenceCounts[occKey] ?? 0;
    occurrenceCounts[occKey] = occIndex + 1;

    final tokenRes = CueTokenInput.create(
      tokenIndex: tokenIndex,
      occurrenceIndex: occIndex,
      surface: surface,
      utf16Span: spanRes.valueOrNull!,
    );
    if (tokenRes.isOk) {
      tokens.add(tokenRes.valueOrNull!);
      tokenIndex++;
    }
  }
  return List<CueTokenInput>.unmodifiable(tokens);
}

/// Pure-Dart script-aware cue tokenizer deriving exact UTF-16 spans from
/// [DictationTokenizerEngine] for non-space-delimited or multi-script
/// languages (`es`/`ja`/`zh`/`ko`) without falling back to English rules.
List<CueTokenInput> tokenizeCueByModeWithSpans(
  String cueText, {
  required DictationTokenizerMode mode,
}) {
  if (cueText.trim().isEmpty) return const <CueTokenInput>[];
  final rawTokens = DictationTokenizerEngine.tokenizeSentence(
    cueText,
    mode: mode,
  );
  if (rawTokens.isEmpty) {
    return tokenizeCueLatinWithSpans(cueText);
  }

  final tokens = <CueTokenInput>[];
  final occurrenceCounts = <String, int>{};
  var cursor = 0;
  var tokenIndex = 0;

  for (final tok in rawTokens) {
    final word = tok.word;
    if (word.isEmpty) continue;
    final foundStart = cueText.indexOf(word, cursor);
    if (foundStart < 0) continue;
    final foundEnd = foundStart + word.length;
    cursor = foundEnd;

    final spanRes = Utf16Span.create(start: foundStart, end: foundEnd);
    if (spanRes.isErr) continue;

    final normalizedKey = BlindTokenFilter.normalizeTokenSurface(word);
    final occKey = normalizedKey.isEmpty ? word : normalizedKey;
    final occIndex = occurrenceCounts[occKey] ?? 0;
    occurrenceCounts[occKey] = occIndex + 1;

    final tokenRes = CueTokenInput.create(
      tokenIndex: tokenIndex,
      occurrenceIndex: occIndex,
      surface: word,
      utf16Span: spanRes.valueOrNull!,
    );
    if (tokenRes.isOk) {
      tokens.add(tokenRes.valueOrNull!);
      tokenIndex++;
    }
  }
  return List<CueTokenInput>.unmodifiable(tokens);
}

final RegExp _parenNotePattern = RegExp(r'（[^）]*）|\([^)]*\)');
final RegExp _leadingBracketTagPattern = RegExp(r'^\[[^\]]+\]\s*');
final RegExp _leadingPosPattern = RegExp(
  r'^(?:vt|vi|v|n|adj|adv|ad|a|r|s|prep|conj|pron|art|int|interj|num|aux|det)\.\s*',
  caseSensitive: false,
);
final RegExp _clauseSplitPattern = RegExp(r'[；;，,/|]');

/// Default compact basic short-gloss cleaner shared by language adapters.
String defaultCleanBasicShortGloss(
  String rawMeaning, {
  required LanguageTag glossLanguage,
}) {
  final stripped = rawMeaning
      .trim()
      .replaceAll(_parenNotePattern, '')
      .replaceAll(_leadingBracketTagPattern, '')
      .trim();
  if (stripped.isEmpty) return '';

  for (final clause in stripped.split(_clauseSplitPattern)) {
    final cleaned = clause.replaceFirst(_leadingPosPattern, '').trim();
    if (cleaned.isEmpty) continue;
    final primarySubtag = glossLanguage.canonical.split('-').first.toLowerCase();
    final isCjkTarget = primarySubtag == 'zh' ||
        primarySubtag == 'ja' ||
        primarySubtag == 'ko';
    final maxLen = isCjkTarget ? 10 : 20;
    return cleaned.length > maxLen
        ? '${cleaned.substring(0, maxLen)}…'
        : cleaned;
  }
  return '';
}

/// Default English [LanguageBlindAdapter] carrying English morphology and base
/// safety filter lists so common pipeline code stays 100% language-agnostic.
final class EnglishLanguageBlindAdapter implements LanguageBlindAdapter {
  EnglishLanguageBlindAdapter({
    EnglishLemmatizer? lemmatizer,
    Set<String>? extraMustRejectLemmas,
  })  : _lemmatizer = lemmatizer ?? EnglishLemmatizer(),
        mustRejectLemmas = Set<String>.unmodifiable(
          <String>{
            ..._defaultEnglishMustReject,
            if (extraMustRejectLemmas != null)
              ...extraMustRejectLemmas
                  .map((w) => w.trim().toLowerCase())
                  .where((w) => w.isNotEmpty),
          },
        );

  static const Set<String> _defaultEnglishInterjections = <String>{
    'ah',
    'aha',
    'ahh',
    'aw',
    'aww',
    'eh',
    'er',
    'erm',
    'ha',
    'haha',
    'hehe',
    'hey',
    'hi',
    'hm',
    'hmm',
    'hmmm',
    'huh',
    'meh',
    'mhm',
    'mm',
    'mmm',
    'oh',
    'ohh',
    'ooh',
    'oops',
    'ouch',
    'phew',
    'shh',
    'ugh',
    'uh',
    'uh-huh',
    'um',
    'umm',
    'whoa',
    'wow',
    'yay',
    'yeah',
    'yep',
    'nope',
  };

  static const Set<String> _defaultEnglishAbbreviations = <String>{
    'etc',
    'eg',
    'ie',
    'vs',
    'mr',
    'mrs',
    'ms',
    'dr',
    'prof',
    'st',
    'jr',
    'sr',
  };

  static const Set<String> _defaultEnglishUppercaseAcronyms = <String>{
    'AI',
    'API',
    'AR',
    'ATM',
    'CEO',
    'CFO',
    'CPU',
    'CTO',
    'DIY',
    'DNA',
    'EU',
    'FAQ',
    'GPS',
    'GPU',
    'HIV',
    'HMM',
    'ID',
    'IP',
    'LCD',
    'LED',
    'MRI',
    'NASA',
    'NATO',
    'OS',
    'PC',
    'PDF',
    'RNA',
    'SQL',
    'TV',
    'UI',
    'UK',
    'UN',
    'URL',
    'US',
    'USA',
    'USB',
    'UX',
    'VIP',
    'VR',
  };

  static const Set<String> _defaultEnglishFunctionPosTags = <String>{
    'art',
    'aux',
    'conj',
    'det',
    'func',
    'int',
    'interj',
    'modal',
    'prep',
    'pron',
  };

  static const Set<String> _defaultEnglishMustReject = <String>{};

  static final LanguageFilterPackData _baseSafetyData =
      LanguageFilterPackData.create(
    studyLanguage: StudyLibraryId.en,
    filterWords: _defaultEnglishInterjections,
    abbreviationExclusions: _defaultEnglishAbbreviations,
    uppercaseTechnicalAcronyms: _defaultEnglishUppercaseAcronyms,
    functionPosTags: _defaultEnglishFunctionPosTags,
  );

  final EnglishLemmatizer _lemmatizer;

  @override
  StudyLibraryId get studyLanguage => StudyLibraryId.en;

  @override
  String get adapterVersion => 'en-blind-v2';

  @override
  List<CueTokenInput> tokenizeCue(String cueText) =>
      tokenizeCueLatinWithSpans(cueText);

  @override
  String lemmatize(String surface, {String? pos}) =>
      _lemmatizer.lemmatize(surface);

  @override
  LanguageFilterPackData get baseSafetyFilterData => _baseSafetyData;

  @override
  final Set<String> mustRejectLemmas;

  @override
  String cleanBasicShortGloss(
    String rawMeaning, {
    required LanguageTag glossLanguage,
  }) =>
      defaultCleanBasicShortGloss(rawMeaning, glossLanguage: glossLanguage);
}

/// Pure, configurable [LanguageBlindAdapter] for non-English or synthetic
/// language packs (zero fallback to English morphology or filter lists).
final class GenericLanguageBlindAdapter implements LanguageBlindAdapter {
  GenericLanguageBlindAdapter({
    required this.studyLanguage,
    required this.adapterVersion,
    required this.tokenizerMode,
    LanguageFilterPackData? baseSafetyFilterData,
    Iterable<String> mustRejectLemmas = const <String>[],
    String Function(String surface, {String? pos})? lemmatizer,
  })  : baseSafetyFilterData =
            baseSafetyFilterData ?? LanguageFilterPackData.empty(studyLanguage),
        mustRejectLemmas = Set<String>.unmodifiable(
          mustRejectLemmas
              .map((w) => w.trim().toLowerCase())
              .where((w) => w.isNotEmpty),
        ),
        _lemmatizer = lemmatizer;

  @override
  final StudyLibraryId studyLanguage;

  @override
  final String adapterVersion;

  final DictationTokenizerMode tokenizerMode;

  @override
  final LanguageFilterPackData baseSafetyFilterData;

  @override
  final Set<String> mustRejectLemmas;

  final String Function(String surface, {String? pos})? _lemmatizer;

  @override
  List<CueTokenInput> tokenizeCue(String cueText) {
    if (tokenizerMode == DictationTokenizerMode.english ||
        tokenizerMode == DictationTokenizerMode.whitespace) {
      return tokenizeCueLatinWithSpans(cueText);
    }
    return tokenizeCueByModeWithSpans(cueText, mode: tokenizerMode);
  }

  @override
  String lemmatize(String surface, {String? pos}) {
    final custom = _lemmatizer;
    if (custom != null) return custom(surface, pos: pos);
    return BlindTokenFilter.normalizeTokenSurface(surface);
  }

  @override
  String cleanBasicShortGloss(
    String rawMeaning, {
    required LanguageTag glossLanguage,
  }) =>
      defaultCleanBasicShortGloss(rawMeaning, glossLanguage: glossLanguage);
}

/// Immutable registry mapping each [StudyLibraryId] to its own
/// [LanguageBlindAdapter] with zero fallback to English (ADR-0010).
@immutable
final class LanguageBlindAdapterRegistry {
  LanguageBlindAdapterRegistry(Iterable<LanguageBlindAdapter> adapters)
      : _byLanguage = Map<StudyLibraryId, LanguageBlindAdapter>.unmodifiable(
          <StudyLibraryId, LanguageBlindAdapter>{
            for (final adapter in adapters) adapter.studyLanguage: adapter,
          },
        );

  factory LanguageBlindAdapterRegistry.defaults() =>
      LanguageBlindAdapterRegistry(<LanguageBlindAdapter>[
        EnglishLanguageBlindAdapter(),
        GenericLanguageBlindAdapter(
          studyLanguage: StudyLibraryId.es,
          adapterVersion: 'es-blind-v1',
          tokenizerMode: DictationTokenizerMode.spanish,
        ),
        GenericLanguageBlindAdapter(
          studyLanguage: StudyLibraryId.ja,
          adapterVersion: 'ja-blind-v1',
          tokenizerMode: DictationTokenizerMode.japanese,
        ),
        GenericLanguageBlindAdapter(
          studyLanguage: StudyLibraryId.zh,
          adapterVersion: 'zh-blind-v1',
          tokenizerMode: DictationTokenizerMode.chinese,
        ),
        GenericLanguageBlindAdapter(
          studyLanguage: StudyLibraryId.ko,
          adapterVersion: 'ko-blind-v1',
          tokenizerMode: DictationTokenizerMode.korean,
        ),
      ]);

  final Map<StudyLibraryId, LanguageBlindAdapter> _byLanguage;

  LanguageBlindAdapter? forLanguage(StudyLibraryId studyLanguage) =>
      _byLanguage[studyLanguage];

  LanguageBlindAdapterRegistry withAdapter(LanguageBlindAdapter adapter) {
    final next = Map<StudyLibraryId, LanguageBlindAdapter>.from(_byLanguage)
      ..[adapter.studyLanguage] = adapter;
    return LanguageBlindAdapterRegistry(next.values);
  }
}

/// Merges a language adapter's built-in base safety filter with optional
/// enhanced pack filter data (strictly additive — enhanced packs can add
/// exclusions but never weaken base safety exclusions).
LanguageFilterPackData mergeLanguageFilterData({
  required StudyLibraryId studyLanguage,
  LanguageFilterPackData? baseData,
  LanguageFilterPackData? packData,
}) {
  if (baseData == null && packData == null) {
    return LanguageFilterPackData.empty(studyLanguage);
  }
  if (baseData == null) return packData!;
  if (packData == null) return baseData;
  return LanguageFilterPackData.create(
    studyLanguage: studyLanguage,
    filterWords: <String>{...baseData.filterWords, ...packData.filterWords},
    abbreviationExclusions: <String>{
      ...baseData.abbreviationExclusions,
      ...packData.abbreviationExclusions,
    },
    uppercaseTechnicalAcronyms: <String>{
      ...baseData.uppercaseTechnicalAcronyms,
      ...packData.uppercaseTechnicalAcronyms,
    },
    functionPosTags: <String>{
      ...baseData.functionPosTags,
      ...packData.functionPosTags,
    },
  );
}
