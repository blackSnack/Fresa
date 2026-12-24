import 'package:core_foundation/core_foundation.dart';

import 'blind_token_filter.dart';
import 'context_gloss_ports.dart';

/// Pure lemmatizer callback supplied to [BlindGlossPipeline].
typedef SurfaceLemmatizer = String Function(String surface, {String? pos});

/// Pure 4-step blind-gloss pipeline implementing [ContextGlossPort] (ADR-0009).
///
/// Enforces:
/// 1. Physical isolation from manual lookup and legacy offline dictionaries.
/// 2. Explicit `EchoErrorCode.resourceUnavailable` when pack is absent/invalid.
/// 3. Strict 4-step reveal priority: filter -> mastered -> learning -> lemmatized Layer 0.
/// 4. Layer 0 never writes `CoarseSense.objectiveLevel` or `PersonalFamiliarity.mastered`.
/// 5. Uppercase technical acronym case guard blocking `Hmm`/`hmm` -> `HMM`.
final class BlindGlossPipeline implements ContextGlossPort {
  BlindGlossPipeline({
    required this.packPort,
    required this.difficultyPort,
    required this.senseResolver,
    required this.lemmatizer,
    int Function()? clockMs,
  }) : _clockMs = clockMs ?? (() => DateTime.now().toUtc().millisecondsSinceEpoch);

  final LanguageResourcePackPort packPort;
  final LemmaDifficultyPort difficultyPort;
  final ContextSenseResolverPort senseResolver;
  final SurfaceLemmatizer lemmatizer;
  final int Function() _clockMs;

  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) {
      return const Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: 'Blind gloss analysis cancelled before start',
        ),
      );
    }

    final rev = request.subtitleRevision;
    final packRes = await packPort.inspectPack(rev.studyLanguage);
    if (packRes.isErr) {
      return Err<CueGlossSnapshot, EchoError>(packRes.errorOrNull!);
    }
    final availability = packRes.valueOrNull!;
    if (!availability.isAvailable) {
      final reason =
          availability.unavailableReason ?? ResourceUnavailableReason.packMissing;
      return Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message:
              'Semantic resource pack unavailable for "${rev.studyLanguage.value}": '
              '${reason.dbValue}',
          cause: reason,
        ),
      );
    }

    if (availability.studyLanguage != rev.studyLanguage) {
      return Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.staleTarget,
          message:
              'Active resource pack studyLanguage (${availability.studyLanguage.value}) '
              'does not match SubtitleRevision (${rev.studyLanguage.value})',
        ),
      );
    }

    final manifest = availability.manifest;
    if (manifest != null && manifest.glossLanguage != rev.glossLanguage) {
      return Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.staleTarget,
          message:
              'Active resource pack glossLanguage (${manifest.glossLanguage}) '
              'does not match SubtitleRevision (${rev.glossLanguage})',
        ),
      );
    }

    if (availability.version != rev.activeResourcePackVersion) {
      return Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.staleTarget,
          message:
              'SubtitleRevision pack version (${rev.activeResourcePackVersion}) '
              'does not match active pack (${availability.version})',
        ),
      );
    }

    final filterRes = await packPort.loadFilterData(rev.studyLanguage);
    if (filterRes.isErr) {
      return Err<CueGlossSnapshot, EchoError>(filterRes.errorOrNull!);
    }
    final filterData = filterRes.valueOrNull!;

    final entries = <CueGlossTokenSnapshot>[];
    for (final token in request.tokens) {
      if (cancelToken?.isCancelled == true) {
        return const Err<CueGlossSnapshot, EchoError>(
          EchoError(
            code: EchoErrorCode.cancelled,
            message: 'Blind gloss analysis cancelled mid-cue',
          ),
        );
      }

      final tokenRes = await _evaluateToken(
        request: request,
        token: token,
        filterData: filterData,
        cancelToken: cancelToken,
      );
      if (tokenRes.isErr) {
        return Err<CueGlossSnapshot, EchoError>(tokenRes.errorOrNull!);
      }
      entries.add(tokenRes.valueOrNull!);
    }

    if (cancelToken?.isCancelled == true) {
      return const Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: 'Blind gloss analysis cancelled before commit',
        ),
      );
    }

    return CueGlossSnapshot.create(
      subtitleRevision: rev,
      cueId: request.cueId,
      entries: entries,
      computedAtMs: _clockMs(),
    );
  }

  Future<Result<CueGlossTokenSnapshot, EchoError>> _evaluateToken({
    required CueGlossRequest request,
    required CueTokenInput token,
    required LanguageFilterPackData filterData,
    required CancelToken? cancelToken,
  }) async {
    final rev = request.subtitleRevision;
    final keyRes = CueGlossEntryKey.create(
      subtitleRevision: rev,
      cueId: request.cueId,
      occurrenceIndex: token.occurrenceIndex,
      utf16Span: token.utf16Span,
    );
    if (keyRes.isErr) {
      return Err<CueGlossTokenSnapshot, EchoError>(keyRes.errorOrNull!);
    }
    final key = keyRes.valueOrNull!;

    // Step 1a: Language-agnostic common filter (no lemmatization needed).
    if (BlindTokenFilter.isLanguageAgnosticSkip(token.surface)) {
      return CueGlossTokenSnapshot.create(
        key: key,
        surface: token.surface,
        lemma: '',
        pos: token.pos,
        tokenIndices: token.spanTokenIndices,
        decision: BlindRevealDecision.skippedFiltered,
        familiarity: PersonalFamiliarityState.unknown,
      );
    }

    final normalizedSurface =
        BlindTokenFilter.normalizeTokenSurface(token.surface);
    final rawLemma =
        token.lemma ?? lemmatizer(token.surface, pos: token.pos);
    final lemma = rawLemma.trim().toLowerCase().isEmpty
        ? normalizedSurface
        : rawLemma.trim().toLowerCase();

    // Step 1b: Pack-data-driven interjection / abbreviation / function-POS filter.
    if (BlindTokenFilter.shouldSkip(
      surface: token.surface,
      lemma: lemma,
      pos: token.pos,
      packData: filterData,
    )) {
      return CueGlossTokenSnapshot.create(
        key: key,
        surface: token.surface,
        lemma: lemma,
        pos: token.pos,
        tokenIndices: token.spanTokenIndices,
        decision: BlindRevealDecision.skippedFiltered,
        familiarity:
            request.familiarityByLemma[lemma] ?? PersonalFamiliarityState.unknown,
      );
    }

    final familiarity =
        request.familiarityByLemma[lemma] ?? PersonalFamiliarityState.unknown;

    // Step 2: PersonalFamiliarity.mastered always masks (overrides Layer 0).
    if (familiarity == PersonalFamiliarityState.mastered) {
      return CueGlossTokenSnapshot.create(
        key: key,
        surface: token.surface,
        lemma: lemma,
        pos: token.pos,
        tokenIndices: token.spanTokenIndices,
        decision: BlindRevealDecision.maskedMastered,
        familiarity: familiarity,
      );
    }

    // Step 3: PersonalFamiliarity.learning always reveals (overrides Layer 0).
    if (familiarity == PersonalFamiliarityState.learning) {
      final senseRes = await _resolveGuardedSense(
        request: request,
        token: token,
        lemma: lemma,
        filterData: filterData,
        cancelToken: cancelToken,
      );
      if (senseRes.isErr) {
        return Err<CueGlossTokenSnapshot, EchoError>(senseRes.errorOrNull!);
      }
      return CueGlossTokenSnapshot.create(
        key: key,
        surface: token.surface,
        lemma: lemma,
        pos: token.pos,
        tokenIndices: token.spanTokenIndices,
        decision: BlindRevealDecision.revealedLearning,
        familiarity: familiarity,
        coarseSense: senseRes.valueOrNull,
      );
    }

    // Step 4: PersonalFamiliarity.unknown -> lemmatized Layer 0 lemma+POS filter.
    // Never guess POS when omitted, and never copy Layer 0 level into CoarseSense.
    ObjectiveCefrLevel? layer0Difficulty;
    final pos = token.pos;
    if (pos != null && pos.isNotEmpty) {
      final diffRes = await difficultyPort.lookupDifficulty(
        studyLanguage: rev.studyLanguage,
        lemma: lemma,
        pos: pos,
      );
      if (diffRes.isErr) {
        return Err<CueGlossTokenSnapshot, EchoError>(diffRes.errorOrNull!);
      }
      layer0Difficulty = diffRes.valueOrNull?.level;
    }

    if (layer0Difficulty != null &&
        layer0Difficulty.rank <= request.userLevel.rank) {
      return CueGlossTokenSnapshot.create(
        key: key,
        surface: token.surface,
        lemma: lemma,
        pos: pos,
        tokenIndices: token.spanTokenIndices,
        decision: BlindRevealDecision.maskedByLayer0,
        familiarity: familiarity,
        layer0Difficulty: layer0Difficulty,
      );
    }

    final senseRes = await _resolveGuardedSense(
      request: request,
      token: token,
      lemma: lemma,
      filterData: filterData,
      cancelToken: cancelToken,
    );
    if (senseRes.isErr) {
      return Err<CueGlossTokenSnapshot, EchoError>(senseRes.errorOrNull!);
    }

    return CueGlossTokenSnapshot.create(
      key: key,
      surface: token.surface,
      lemma: lemma,
      pos: pos,
      tokenIndices: token.spanTokenIndices,
      decision: BlindRevealDecision.revealedByLayer0,
      familiarity: familiarity,
      layer0Difficulty: layer0Difficulty,
      coarseSense: senseRes.valueOrNull,
    );
  }

  Future<Result<CoarseSense?, EchoError>> _resolveGuardedSense({
    required CueGlossRequest request,
    required CueTokenInput token,
    required String lemma,
    required LanguageFilterPackData filterData,
    required CancelToken? cancelToken,
  }) async {
    final res = await senseResolver.resolveSense(
      ContextSenseQuery(
        subtitleRevision: request.subtitleRevision,
        cueId: request.cueId,
        cueText: request.cueText,
        token: token,
        lemma: lemma,
        pos: token.pos,
      ),
      cancelToken: cancelToken,
    );
    if (res.isErr) return res;

    final sense = res.valueOrNull;
    if (sense == null) return const Ok<CoarseSense?, EchoError>(null);

    if (BlindTokenFilter.isBlockedByAcronymCaseGuard(
      surface: token.surface,
      sense: sense,
      packData: filterData,
    )) {
      return const Ok<CoarseSense?, EchoError>(null);
    }

    return Ok<CoarseSense?, EchoError>(sense);
  }
}
