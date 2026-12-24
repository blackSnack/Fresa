import 'package:core_foundation/core_foundation.dart';
import 'package:meta/meta.dart';

/// Layer 0 lemma+POS difficulty filter port (ADR-0009).
///
/// Implementations must never write sense-level [CoarseSense.objectiveLevel] or
/// [PersonalFamiliarityState.mastered].
abstract interface class LemmaDifficultyPort {
  Future<Result<LemmaDifficultyEntry?, EchoError>> lookupDifficulty({
    required StudyLibraryId studyLanguage,
    required String lemma,
    required String pos,
  });
}

/// Port managing on-demand per-language semantic resource packs and their
/// data-driven filter tables (ADR-0009).
abstract interface class LanguageResourcePackPort {
  Future<Result<LanguageResourcePackAvailability, EchoError>> inspectPack(
    StudyLibraryId studyLanguage,
  );

  Future<Result<LanguageFilterPackData, EchoError>> loadFilterData(
    StudyLibraryId studyLanguage,
  );

  Future<Result<void, EchoError>> uninstallPack(
    StudyLibraryId studyLanguage,
  );
}

/// Query passed to Tier-1 / Tier-2 sense resolvers for a revealed cue token.
@immutable
final class ContextSenseQuery {
  const ContextSenseQuery({
    required this.subtitleRevision,
    required this.cueId,
    required this.cueText,
    required this.token,
    required this.lemma,
    required this.pos,
  });

  final SubtitleRevision subtitleRevision;
  final String cueId;
  final String cueText;
  final CueTokenInput token;
  final String lemma;
  final String? pos;
}

/// Pure sense-resolution seam plugged into the blind-gloss pipeline.
///
/// Returning `Ok(null)` represents Tier-3 strict blanking when no reliable
/// contextual gloss exists. Never fall back to manual dictionary lookup.
abstract interface class ContextSenseResolverPort {
  Future<Result<CoarseSense?, EchoError>> resolveSense(
    ContextSenseQuery query, {
    CancelToken? cancelToken,
  });
}

/// Automatic blind-gloss pipeline port physically isolated from manual lookup
/// (`DictionaryPort`) and legacy offline dictionaries (ADR-0009).
abstract interface class ContextGlossPort {
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
  });
}
