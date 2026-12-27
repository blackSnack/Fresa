import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';

/// Test-only in-memory [DictionaryPort] adapter backed by [CoreEnDictionary]
/// for `echo_app` widget/integration tests that do not test the production
/// `en_base_lexicon.sqlite` asset directly.
final class TestInMemoryEnDictionaryPort implements DictionaryPort {
  TestInMemoryEnDictionaryPort(this._dictionary)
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
        sourceId: 'test-in-memory-en-dict',
        cefrLevel: entry.cefr,
        meaningEn: entry.meaningEn,
      ),
    );
  }
}

/// Returns a minimal `dictionaryAdaptersByLanguage` map for tests that call
/// `buildRootProviderOverrides` or `bootstrapEchoCompositionRoot` without
/// opening the production `en_base_lexicon.sqlite` asset.
Map<StudyLibraryId, DictionaryPort> testEnDictionaryAdapters([
  CoreEnDictionary? dictionary,
]) =>
    <StudyLibraryId, DictionaryPort>{
      StudyLibraryId.en: TestInMemoryEnDictionaryPort(
        dictionary ?? CoreEnDictionary.inMemory(),
      ),
    };
