import 'package:core_foundation/core_foundation.dart';
import 'package:meta/meta.dart';

/// Immutable dictionary entry payload returned by the manual tap-lookup channel
/// ([DictionaryPort], ADR-0009).
@immutable
final class DictionaryEntryDetail {
  DictionaryEntryDetail({
    required this.lemma,
    required this.pos,
    required this.ipaUk,
    required this.ipaUs,
    required List<String> meanings,
    List<String> examples = const <String>[],
    this.sourceId = '',
    this.cefrLevel,
    this.meaningEn = '',
  })  : meanings = List<String>.unmodifiable(meanings),
        examples = List<String>.unmodifiable(examples);

  final String lemma;
  final String pos;
  final String ipaUk;
  final String ipaUs;
  final List<String> meanings;
  final List<String> examples;
  final String sourceId;
  final CefrLevel? cefrLevel;
  final String meaningEn;
}

/// Stable manual tap-to-lookup dictionary port physically isolated from the
/// automatic blind-gloss pipeline (`ContextGlossPort`, ADR-0009).
abstract interface class DictionaryPort {
  /// Returns the normalized base lemma for [surfaceWord] under [studyLanguage]
  /// (used for unknown-word labels, pronunciation targets, and flashcard keys).
  Result<String, EchoError> normalizeLemma({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
  });

  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  });
}
