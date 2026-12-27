import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';

/// Composition-root adapter exposing the standalone permissive Base English
/// Lexicon pack (`en_base_lexicon.sqlite`) through the stable manual-lookup
/// [DictionaryPort] (ADR-0007, ADR-0009, #174).
///
/// Preserves multi-sense Chinese glosses, English definitions, UK/US IPA, POS,
/// WordNet examples, lemmatization, and honest nullable CEFR levels. Rejects
/// non-English libraries explicitly with zero fallback to English.
final class BaseEnLexiconPortAdapter implements DictionaryPort {
  BaseEnLexiconPortAdapter(this._lexicon)
      : _lemmatizer = EnglishLemmatizer(hasHeadword: _lexicon.containsLemma);

  static final RegExp _edgePunct = RegExp(r'^[^\w\x27]+|[^\w\x27]+$');

  final SqliteBaseEnLexiconBackend _lexicon;
  final EnglishLemmatizer _lemmatizer;

  static String _normalizeSurface(String raw) {
    var clean = raw.trim().toLowerCase().replaceAll(_edgePunct, '');
    if (clean.endsWith("'s") && clean.length > 2) {
      clean = clean.substring(0, clean.length - 2);
    }
    return clean;
  }

  @override
  Result<String, EchoError> normalizeLemma({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
  }) {
    if (studyLanguage != StudyLibraryId.en) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前学习语种 "${studyLanguage.value}" 离线词典暂不可用',
          cause: ResourceUnavailableReason.packMissing,
        ),
      );
    }
    final normalized = _normalizeSurface(surfaceWord);
    if (normalized.isEmpty) return const Ok<String, EchoError>('');
    return Ok<String, EchoError>(_lemmatizer.lemmatize(normalized));
  }

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) async {
    if (studyLanguage != StudyLibraryId.en) {
      return Err<DictionaryEntryDetail?, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前学习语种 "${studyLanguage.value}" 离线词典暂不可用',
          cause: ResourceUnavailableReason.packMissing,
        ),
      );
    }
    final normalized = _normalizeSurface(surfaceWord);
    if (normalized.isEmpty) {
      return const Ok<DictionaryEntryDetail?, EchoError>(null);
    }
    final direct = _lexicon.findHeadword(normalized);
    final lemma = direct != null ? normalized : _lemmatizer.lemmatize(normalized);
    final headword = direct ?? _lexicon.findHeadword(lemma);
    if (headword == null) {
      return const Ok<DictionaryEntryDetail?, EchoError>(null);
    }

    final senses = _lexicon.lookupSenses(headword.lemma);
    final meanings = <String>[];
    final seenMeanings = <String>{};
    final primaryZh = headword.meaningZh.trim();
    if (primaryZh.isNotEmpty && seenMeanings.add(primaryZh)) {
      meanings.add(primaryZh);
    }
    for (final s in senses) {
      final zh = s.meaningZh.trim();
      if (zh.isNotEmpty && seenMeanings.add(zh)) {
        meanings.add(zh);
      }
    }

    final examples = <String>[];
    final seenExamples = <String>{};
    final primaryEx = headword.example.trim();
    if (primaryEx.isNotEmpty && seenExamples.add(primaryEx)) {
      examples.add(primaryEx);
    }
    for (final s in senses) {
      final ex = s.example.trim();
      if (ex.isNotEmpty && seenExamples.add(ex)) {
        examples.add(ex);
      }
    }

    return Ok<DictionaryEntryDetail?, EchoError>(
      DictionaryEntryDetail(
        lemma: headword.lemma,
        pos: headword.pos,
        ipaUk: headword.ipaUk,
        ipaUs: headword.ipaUs,
        meanings: meanings,
        examples: examples,
        sourceId: _lexicon.packId.isNotEmpty
            ? _lexicon.packId
            : 'echo-en-base-lexicon-v1',
        cefrLevel: headword.cefr,
        meaningEn: headword.meaningEn,
      ),
    );
  }
}

/// Composition-root router dispatching manual dictionary lookups strictly to
/// the adapter bound for `studyLanguage` when registered in
/// [LanguagePackRegistry], failing explicitly with
/// [EchoErrorCode.resourceUnavailable] and zero fallback to English.
final class LanguageRoutingDictionaryPort implements DictionaryPort {
  LanguageRoutingDictionaryPort({
    required this.registry,
    required Map<StudyLibraryId, DictionaryPort> adaptersByLanguage,
  }) : _adaptersByLanguage =
            Map<StudyLibraryId, DictionaryPort>.unmodifiable(
          adaptersByLanguage,
        );

  final LanguagePackRegistry registry;
  final Map<StudyLibraryId, DictionaryPort> _adaptersByLanguage;

  DictionaryPort? _resolveAdapter(StudyLibraryId studyLanguage) {
    if (registry.byCode(studyLanguage.value) == null) {
      return null;
    }
    return _adaptersByLanguage[studyLanguage];
  }

  @override
  Result<String, EchoError> normalizeLemma({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
  }) {
    if (registry.byCode(studyLanguage.value) == null) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '语言包 "${studyLanguage.value}" 未注册，离线词典不可用',
          cause: ResourceUnavailableReason.unsupportedLanguage,
        ),
      );
    }
    final adapter = _resolveAdapter(studyLanguage);
    if (adapter == null) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前学习语种 "${studyLanguage.value}" 离线词典暂不可用',
          cause: ResourceUnavailableReason.packMissing,
        ),
      );
    }
    return adapter.normalizeLemma(
      studyLanguage: studyLanguage,
      surfaceWord: surfaceWord,
    );
  }

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) async {
    if (registry.byCode(studyLanguage.value) == null) {
      return Err<DictionaryEntryDetail?, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '语言包 "${studyLanguage.value}" 未注册，离线词典不可用',
          cause: ResourceUnavailableReason.unsupportedLanguage,
        ),
      );
    }
    final adapter = _adaptersByLanguage[studyLanguage];
    if (adapter == null) {
      return Err<DictionaryEntryDetail?, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前学习语种 "${studyLanguage.value}" 离线词典暂不可用',
          cause: ResourceUnavailableReason.packMissing,
        ),
      );
    }
    return adapter.lookupWord(
      studyLanguage: studyLanguage,
      surfaceWord: surfaceWord,
      glossLanguage: glossLanguage,
    );
  }
}
