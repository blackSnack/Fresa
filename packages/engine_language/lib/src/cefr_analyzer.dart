import 'core_en_dictionary.dart';
import 'english_lemmatizer.dart';
import 'language_models.dart';

/// Analyzes cue tokens against active [CefrLevel] and [VocabRecognitionPrefs]
/// in `< 5ms`, and resolves dictionary lookups via [EnglishLemmatizer].
final class CefrAnalyzer {
  CefrAnalyzer({
    required this.dictionary,
  }) : lemmatizer = EnglishLemmatizer(hasHeadword: dictionary.containsLemma);

  final CoreEnDictionary dictionary;
  final EnglishLemmatizer lemmatizer;

  static final RegExp _wsSplit = RegExp(r'\s+');
  static final RegExp _edgePunct = RegExp(r'^[^\w\x27]+|[^\w\x27]+$');
  static const Set<String> _commonStopWords = <String>{
    'about',
    'above',
    'after',
    'again',
    'could',
    'from',
    'here',
    'just',
    'like',
    'more',
    'must',
    'need',
    'only',
    'over',
    'said',
    'should',
    'some',
    'such',
    'than',
    'them',
    'then',
    'there',
    'these',
    'they',
    'very',
    'want',
    'were',
    'what',
    'when',
    'where',
    'which',
    'while',
    'will',
    'would',
    'your',
  };

  /// Returns canonical lowercase lemma for any inflected surface word.
  String lemmatize(String surfaceWord) => lemmatizer.lemmatize(surfaceWord);

  /// Looks up a dictionary entry by inflected or base English token.
  DictEntry? lookup(String surfaceWord) {
    final normalized = _normalizeSurface(surfaceWord);
    if (normalized.isEmpty) return null;
    final direct = dictionary.findExact(normalized);
    final lemma = direct != null ? normalized : lemmatizer.lemmatize(normalized);
    return dictionary.findExact(lemma);
  }

  /// Splits [cueText] on whitespace (preserving raw surfaces for tap handlers)
  /// and computes CEFR unfamiliarity above [userLevel].
  List<AnalyzedToken> analyzeCue(
    String cueText, {
    required CefrLevel userLevel,
    VocabRecognitionPrefs prefs = const VocabRecognitionPrefs.defaults(),
  }) {
    final rawParts =
        cueText.split(_wsSplit).where((s) => s.isNotEmpty).toList(growable: false);
    final result = <AnalyzedToken>[];

    for (final raw in rawParts) {
      final normalized = _normalizeSurface(raw);
      if (normalized.isEmpty || !RegExp(r'[a-z]').hasMatch(normalized)) {
        result.add(
          AnalyzedToken(
            surface: raw,
            normalized: normalized,
            lemma: normalized,
            isWord: false,
            isUnfamiliar: false,
          ),
        );
        continue;
      }

      final lemma = lemmatizer.lemmatize(normalized);
      final entry = dictionary.findExact(lemma);
      final cefr =
          (entry != null && entry.hasAuthoritativeCefr) ? entry.cefr : null;

      var isUnfamiliar = false;
      if (prefs.highlightUnfamiliar) {
        if (cefr != null) {
          isUnfamiliar = cefr.rank > userLevel.rank;
        } else if (normalized.length >= 4 &&
            userLevel.rank <= CefrLevel.b2.rank &&
            !_commonStopWords.contains(normalized)) {
          isUnfamiliar = true;
        }
      }

      result.add(
        AnalyzedToken(
          surface: raw,
          normalized: normalized,
          lemma: lemma,
          isWord: true,
          isUnfamiliar: isUnfamiliar,
          cefr: cefr,
        ),
      );
    }
    return result;
  }

  static String _normalizeSurface(String raw) {
    var clean = raw.trim().toLowerCase().replaceAll(_edgePunct, '');
    if (clean.endsWith("'s") && clean.length > 2) {
      clean = clean.substring(0, clean.length - 2);
    }
    return clean;
  }
}
