import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';

/// Metadata describing an installed basic offline lexicon for one study
/// language (used to compute cache-isolating composite revision fingerprints).
final class BasicLexiconMetadata {
  const BasicLexiconMetadata({
    required this.lexiconId,
    required this.version,
  });

  final String lexiconId;
  final String version;
}

/// Composition-root one-way bridge exposing [DictionaryPort] as the narrow
/// read-only [BasicLexiconGlossPort] consumed by `BlindGlossPipeline`
/// (ADR-0010, F2-01).
///
/// Guarantees:
/// - Strict per-language routing via [LanguagePackRegistry] (zero English
///   fallback for unregistered or unsupported languages).
/// - Strict `glossLanguage` matching (never substitutes `meaningEn` when
///   Chinese or another non-English gloss language is requested).
/// - Preserves explicit CEFR level without inventing levels for missing/unleveled
///   entries.
final class DictionaryBasicGlossAdapter implements BasicLexiconGlossPort {
  DictionaryBasicGlossAdapter({
    required this.dictionaryPort,
    required this.registry,
    required Map<StudyLibraryId, BasicLexiconMetadata> lexiconMetadataByLanguage,
  }) : _lexiconMetadataByLanguage =
            Map<StudyLibraryId, BasicLexiconMetadata>.unmodifiable(
          lexiconMetadataByLanguage,
        );

  final DictionaryPort dictionaryPort;
  final LanguagePackRegistry registry;
  final Map<StudyLibraryId, BasicLexiconMetadata> _lexiconMetadataByLanguage;

  /// Synchronous readiness inspection backed purely by the in-memory
  /// [LanguagePackRegistry] and lexicon metadata map (used by composition-root
  /// reactive capability resolution to avoid first-frame loading flicker).
  BasicLexiconStatus inspectBasicLexiconSync(StudyLibraryId studyLanguage) {
    if (registry.byCode(studyLanguage.value) == null) {
      return BasicLexiconStatus.unavailable(
        studyLanguage: studyLanguage,
        reason: ResourceUnavailableReason.unsupportedLanguage,
      );
    }
    final meta = _lexiconMetadataByLanguage[studyLanguage];
    if (meta == null) {
      return BasicLexiconStatus.unavailable(
        studyLanguage: studyLanguage,
        reason: ResourceUnavailableReason.unsupportedLanguage,
      );
    }
    return BasicLexiconStatus.available(
      studyLanguage: studyLanguage,
      lexiconId: meta.lexiconId,
      version: meta.version,
    );
  }

  @override
  Future<Result<BasicLexiconStatus, EchoError>> inspectBasicLexicon(
    StudyLibraryId studyLanguage,
  ) async =>
      Ok<BasicLexiconStatus, EchoError>(
        inspectBasicLexiconSync(studyLanguage),
      );

  @override
  Future<Result<BasicLexiconGlossEntry?, EchoError>> lookupBasicGloss({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required String lemma,
    required LanguageTag glossLanguage,
    String? pos,
  }) async {
    final statusRes = await inspectBasicLexicon(studyLanguage);
    if (statusRes.isErr) {
      return Err<BasicLexiconGlossEntry?, EchoError>(statusRes.errorOrNull!);
    }
    final status = statusRes.valueOrNull!;
    if (!status.isAvailable) {
      return Err<BasicLexiconGlossEntry?, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message:
              'Basic lexicon unavailable for "${studyLanguage.value}"',
          cause: status.unavailableReason ??
              ResourceUnavailableReason.unsupportedLanguage,
        ),
      );
    }

    final lookupRes = await dictionaryPort.lookupWord(
      studyLanguage: studyLanguage,
      surfaceWord: surfaceWord,
      glossLanguage: glossLanguage,
    );
    if (lookupRes.isErr) {
      return Err<BasicLexiconGlossEntry?, EchoError>(lookupRes.errorOrNull!);
    }
    final detail = lookupRes.valueOrNull;
    if (detail == null) {
      return const Ok<BasicLexiconGlossEntry?, EchoError>(null);
    }

    final primarySubtag =
        glossLanguage.canonical.split('-').first.toLowerCase();
    final isSupportedGlossLang = primarySubtag == 'en' || primarySubtag == 'zh';
    final String rawFirstMeaning;
    if (primarySubtag == 'en') {
      rawFirstMeaning = detail.meaningEn.trim();
    } else if (primarySubtag == 'zh') {
      rawFirstMeaning =
          detail.meanings.isNotEmpty ? detail.meanings.first.trim() : '';
    } else {
      // Strictly reject unmatched gloss languages instead of leaking Chinese
      // or English meanings under another target language tag (ADR-0010 Q1/Q2).
      rawFirstMeaning = '';
    }

    final cefr = detail.cefrLevel != null
        ? ObjectiveCefrLevel.tryParse(detail.cefrLevel!.label)
        : null;

    // Preserve authoritative CEFR level even when a gloss string is missing
    // (shortGloss stays blank; never fabricate a gloss or reject the level).
    // Unmatched gloss languages still fail closed to null (ADR-0010 P1-1).
    if (rawFirstMeaning.isEmpty && (!isSupportedGlossLang || cefr == null)) {
      return const Ok<BasicLexiconGlossEntry?, EchoError>(null);
    }

    final entryRes = BasicLexiconGlossEntry.create(
      lemma: detail.lemma,
      shortGloss: rawFirstMeaning,
      glossLanguage: glossLanguage,
      cefrLevel: cefr,
      pos: detail.pos,
      sourceId: detail.sourceId.isNotEmpty
          ? detail.sourceId
          : (status.lexiconId ?? 'basic-lexicon'),
    );
    if (entryRes.isErr) {
      return const Ok<BasicLexiconGlossEntry?, EchoError>(null);
    }
    return Ok<BasicLexiconGlossEntry?, EchoError>(entryRes.valueOrNull);
  }
}
