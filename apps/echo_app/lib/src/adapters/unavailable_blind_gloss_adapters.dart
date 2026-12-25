import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/context_gloss_ports.dart';

/// Composition-root placeholder adapter used until F3 Layer 0 data is wired.
///
/// Always fails loudly with [EchoErrorCode.resourceUnavailable] rather than
/// pretending a word has no CEFR level or falling back to legacy dictionaries.
final class UnavailableLemmaDifficultyPort implements LemmaDifficultyPort {
  const UnavailableLemmaDifficultyPort();

  @override
  Future<Result<LemmaDifficultyEntry?, EchoError>> lookupDifficulty({
    required StudyLibraryId studyLanguage,
    required String lemma,
    required String pos,
  }) async =>
      Err<LemmaDifficultyEntry?, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message:
              'Layer 0 difficulty data is not installed for "${studyLanguage.value}"',
          cause: ResourceUnavailableReason.tierUnavailable,
        ),
      );
}

/// Composition-root placeholder adapter used until F3 Tier-1/Tier-2 sense
/// resolution is wired.
///
/// Always returns [EchoErrorCode.resourceUnavailable] and never calls
/// `DictionaryPort` or any legacy offline dictionary (ADR-0009).
final class UnavailableContextSenseResolverPort
    implements ContextSenseResolverPort {
  const UnavailableContextSenseResolverPort();

  @override
  Future<Result<CoarseSense?, EchoError>> resolveSense(
    ContextSenseQuery query, {
    CancelToken? cancelToken,
  }) async =>
      Err<CoarseSense?, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message:
              'Context sense resolver is not installed for "${query.subtitleRevision.studyLanguage.value}"',
          cause: ResourceUnavailableReason.tierUnavailable,
        ),
      );
}
