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

/// Optional companion seam for [LemmaDifficultyPort] implementations that can
/// return an explicit lemma-level objective difficulty (e.g. lowest CEFR band
/// across attested POS entries) when token POS is unavailable, without ever
/// fabricating a POS tag or inventing a level for unlisted words (ADR-0010).
abstract interface class LemmaBaselineDifficultyPort {
  Future<Result<LemmaDifficultyEntry?, EchoError>> lookupLemmaDifficulty({
    required StudyLibraryId studyLanguage,
    required String lemma,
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
/// Returning `Ok(null)` represents an undetermined contextual sense; per
/// ADR-0010 the pipeline may fall back to [BasicLexiconGlossPort] while
/// preserving unverified provenance. Enhanced resolvers themselves must never
/// import or call `DictionaryPort` or [BasicLexiconGlossPort].
abstract interface class ContextSenseResolverPort {
  Future<Result<CoarseSense?, EchoError>> resolveSense(
    ContextSenseQuery query, {
    CancelToken? cancelToken,
  });
}

/// Narrow read-only port exposing basic lexicon first-sense and explicit
/// lexicon-level difficulty to the universal blind-gloss pipeline (ADR-0010).
///
/// Bridged strictly one-way from `DictionaryPort` at the composition root.
abstract interface class BasicLexiconGlossPort {
  Future<Result<BasicLexiconStatus, EchoError>> inspectBasicLexicon(
    StudyLibraryId studyLanguage,
  );

  Future<Result<BasicLexiconGlossEntry?, EchoError>> lookupBasicGloss({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required String lemma,
    required LanguageTag glossLanguage,
    String? pos,
  });
}

/// Automatic blind-gloss pipeline port physically isolated from manual lookup
/// (`DictionaryPort`) and legacy offline dictionaries (ADR-0009, ADR-0010).
abstract interface class ContextGlossPort {
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
  });
}
