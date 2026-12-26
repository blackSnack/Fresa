import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';

/// Composition-root adapter exposing [CoreEnDictionary] through the stable
/// manual-lookup [DictionaryPort] (ADR-0009, ADR-0007).
final class CoreEnDictionaryPortAdapter implements DictionaryPort {
  CoreEnDictionaryPortAdapter(this._dictionary)
      : _lemmatizer = EnglishLemmatizer(hasHeadword: _dictionary.containsLemma);

  static final RegExp _edgePunct = RegExp(r'^[^\w\x27]+|[^\w\x27]+$');

  final CoreEnDictionary _dictionary;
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
    final direct = _dictionary.findExact(normalized);
    final lemma = direct != null ? normalized : _lemmatizer.lemmatize(normalized);
    final entry = direct ?? _dictionary.findExact(lemma);
    if (entry == null) {
      return const Ok<DictionaryEntryDetail?, EchoError>(null);
    }
    final meaningZh = entry.meaningZh.trim();
    final example = entry.example.trim();
    return Ok<DictionaryEntryDetail?, EchoError>(
      DictionaryEntryDetail(
        lemma: entry.lemma,
        pos: entry.pos,
        ipaUk: entry.ipaUk,
        ipaUs: entry.ipaUs,
        meanings: meaningZh.isEmpty ? const <String>[] : <String>[meaningZh],
        examples: example.isEmpty ? const <String>[] : <String>[example],
        sourceId: 'legacy-en-core-dict',
        cefrLevel: entry.cefr,
        meaningEn: entry.meaningEn,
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
