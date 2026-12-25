import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';

/// Composition-root adapter exposing [CoreEnDictionary] through the stable
/// manual-lookup [DictionaryPort] (ADR-0009, ADR-0007).
final class CoreEnDictionaryPortAdapter implements DictionaryPort {
  const CoreEnDictionaryPortAdapter(this._dictionary);

  final CoreEnDictionary _dictionary;

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) async {
    if (studyLanguage != StudyLibraryId.en) {
      return const Ok<DictionaryEntryDetail?, EchoError>(null);
    }
    final entry = _dictionary.findExact(surfaceWord.trim().toLowerCase());
    if (entry == null) {
      return const Ok<DictionaryEntryDetail?, EchoError>(null);
    }
    return Ok<DictionaryEntryDetail?, EchoError>(
      DictionaryEntryDetail(
        lemma: entry.lemma,
        pos: entry.pos,
        ipaUk: entry.ipaUk,
        ipaUs: entry.ipaUs,
        meanings: <String>[entry.meaningZh],
      ),
    );
  }
}
