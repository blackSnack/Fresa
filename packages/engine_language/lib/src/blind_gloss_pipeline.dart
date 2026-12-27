import 'package:core_foundation/core_foundation.dart';

import 'blind_token_filter.dart';
import 'context_gloss_ports.dart';
import 'language_blind_adapter.dart';

/// Pure lemmatizer callback supplied to [BlindGlossPipeline].
typedef SurfaceLemmatizer = String Function(String surface, {String? pos});

/// Pure automatic capability resolver probing enhanced semantic resource pack
/// health and basic offline lexicon readiness with zero user strategy switch
/// (ADR-0010).
final class GlossCapabilityResolver {
  GlossCapabilityResolver({
    this.packPort,
    this.basicLexiconPort,
    LanguageBlindAdapterRegistry? adapterRegistry,
    this.isEnhancedRuntimeReady = true,
    this.enhancedModelVersion,
  }) : adapterRegistry =
            adapterRegistry ?? LanguageBlindAdapterRegistry.defaults();

  final LanguageResourcePackPort? packPort;
  final BasicLexiconGlossPort? basicLexiconPort;
  final LanguageBlindAdapterRegistry adapterRegistry;
  final bool isEnhancedRuntimeReady;
  final String? enhancedModelVersion;

  Future<GlossCapabilitySnapshot> resolve({
    required StudyLibraryId studyLanguage,
    LanguageTag? glossLanguage,
  }) async {
    final adapter = adapterRegistry.forLanguage(studyLanguage);
    final adapterVersion = adapter?.adapterVersion ?? 'v1';

    BasicLexiconStatus? basicStatus;
    if (basicLexiconPort != null) {
      final basicRes = await basicLexiconPort!.inspectBasicLexicon(studyLanguage);
      basicStatus = basicRes.fold(
        onOk: (status) => status,
        onErr: (err) => BasicLexiconStatus.unavailable(
          studyLanguage: studyLanguage,
          reason: err.cause is ResourceUnavailableReason
              ? err.cause! as ResourceUnavailableReason
              : ResourceUnavailableReason.integrityCheckFailed,
        ),
      );
    }

    LanguageResourcePackAvailability? packAvail;
    if (packPort != null) {
      final packRes = await packPort!.inspectPack(studyLanguage);
      packAvail = packRes.fold(
        onOk: (avail) => avail,
        onErr: (err) => LanguageResourcePackAvailability.unavailable(
          studyLanguage: studyLanguage,
          reason: err.cause is ResourceUnavailableReason
              ? err.cause! as ResourceUnavailableReason
              : ResourceUnavailableReason.integrityCheckFailed,
        ),
      );
    }

    final enhancedManifest = packAvail?.manifest;
    final enhancedGlossCompatible = glossLanguage == null ||
        glossLanguage.isUndetermined ||
        enhancedManifest == null ||
        enhancedManifest.glossLanguage == glossLanguage;

    final enhancedReady = isEnhancedRuntimeReady &&
        packAvail != null &&
        packAvail.isAvailable &&
        packAvail.studyLanguage == studyLanguage &&
        enhancedManifest != null &&
        enhancedGlossCompatible;

    if (enhancedReady) {
      return GlossCapabilitySnapshot.enhanced(
        studyLanguage: studyLanguage,
        enhancedManifest: enhancedManifest,
        baseLexiconId:
            (basicStatus != null && basicStatus.isAvailable)
                ? basicStatus.lexiconId
                : null,
        baseLexiconVersion:
            (basicStatus != null && basicStatus.isAvailable)
                ? basicStatus.version
                : null,
        enhancedModelVersion: enhancedModelVersion,
        languageAdapterVersion: adapterVersion,
      );
    }

    if (basicStatus != null &&
        basicStatus.isAvailable &&
        basicStatus.lexiconId != null &&
        basicStatus.version != null) {
      final fallbackReason = !isEnhancedRuntimeReady
          ? ResourceUnavailableReason.tierUnavailable
          : (packAvail != null && !packAvail.isAvailable)
              ? (packAvail.unavailableReason ??
                  ResourceUnavailableReason.packMissing)
              : (!enhancedGlossCompatible
                  ? ResourceUnavailableReason.unsupportedLanguage
                  : ResourceUnavailableReason.packMissing);
      return GlossCapabilitySnapshot.basic(
        studyLanguage: studyLanguage,
        baseLexiconId: basicStatus.lexiconId!,
        baseLexiconVersion: basicStatus.version!,
        languageAdapterVersion: adapterVersion,
        enhancedFallbackReason: fallbackReason,
      );
    }

    final reason = basicStatus?.unavailableReason ??
        packAvail?.unavailableReason ??
        ResourceUnavailableReason.packMissing;
    return GlossCapabilitySnapshot.unavailable(
      studyLanguage: studyLanguage,
      reason: reason,
      languageAdapterVersion: adapterVersion,
    );
  }
}

/// Language-agnostic universal blind-gloss pipeline implementing
/// [ContextGlossPort] (ADR-0009, ADR-0010).
///
/// Enforces:
/// 1. Automatic Enhanced vs Basic execution without user strategy toggles.
/// 2. Pack-wide enhanced fault degrades to Basic Mode; per-token undetermined
///    enhanced sense falls back to [BasicLexiconGlossPort] with strict
///    `GlossResolutionSource.basicFirstSense` (`isContextVerified == false`).
/// 3. Strict CEFR level gate (Q2): words without an explicit CEFR level or
///    absent from lexicon are never auto-displayed (`maskedUnleveled`).
/// 4. Data-driven safety filtering + uppercase acronym case guard (`Hmm` != `HMM`).
/// 5. Layer 0 / basic lexicon CEFR never writes `CoarseSense.objectiveLevel`
///    or `PersonalFamiliarity.mastered`.
final class BlindGlossPipeline implements ContextGlossPort {
  BlindGlossPipeline({
    required this.packPort,
    required this.difficultyPort,
    required this.senseResolver,
    required this.lemmatizer,
    this.basicLexiconPort,
    this.adapterRegistry,
    int Function()? clockMs,
  }) : _clockMs =
            clockMs ?? (() => DateTime.now().toUtc().millisecondsSinceEpoch);

  final LanguageResourcePackPort packPort;
  final LemmaDifficultyPort difficultyPort;
  final ContextSenseResolverPort senseResolver;
  final SurfaceLemmatizer lemmatizer;
  final BasicLexiconGlossPort? basicLexiconPort;
  final LanguageBlindAdapterRegistry? adapterRegistry;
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
    final adapter = adapterRegistry?.forLanguage(rev.studyLanguage);
    final requestedMode = GlossCapabilitySnapshot.parseModeFromFingerprint(
      rev.activeResourcePackVersion,
    );

    var enhancedActive = false;
    LanguageFilterPackData filterData = adapter?.baseSafetyFilterData ??
        LanguageFilterPackData.empty(rev.studyLanguage);

    if (requestedMode != GlossExecutionMode.basic) {
      final packRes = await packPort.inspectPack(rev.studyLanguage);
      if (packRes.isErr) {
        if (basicLexiconPort == null ||
            requestedMode == GlossExecutionMode.enhanced) {
          return Err<CueGlossSnapshot, EchoError>(packRes.errorOrNull!);
        }
      } else {
        final availability = packRes.valueOrNull!;
        if (availability.isAvailable) {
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
            if (basicLexiconPort == null ||
                requestedMode == GlossExecutionMode.enhanced) {
              return Err<CueGlossSnapshot, EchoError>(
                EchoError(
                  code: EchoErrorCode.staleTarget,
                  message:
                      'Active resource pack glossLanguage (${manifest.glossLanguage}) '
                      'does not match SubtitleRevision (${rev.glossLanguage})',
                ),
              );
            }
          } else if (!GlossCapabilitySnapshot.matchesEnhancedPackVersion(
            rev.activeResourcePackVersion,
            availability.version,
          )) {
            return Err<CueGlossSnapshot, EchoError>(
              EchoError(
                code: EchoErrorCode.staleTarget,
                message:
                    'SubtitleRevision pack version (${rev.activeResourcePackVersion}) '
                    'does not match active pack (${availability.version})',
              ),
            );
          } else {
            final filterRes = await packPort.loadFilterData(rev.studyLanguage);
            if (filterRes.isErr) {
              if (basicLexiconPort == null ||
                  requestedMode == GlossExecutionMode.enhanced) {
                return Err<CueGlossSnapshot, EchoError>(filterRes.errorOrNull!);
              }
            } else {
              enhancedActive = true;
              filterData = mergeLanguageFilterData(
                studyLanguage: rev.studyLanguage,
                baseData: adapter?.baseSafetyFilterData,
                packData: filterRes.valueOrNull!,
              );
            }
          }
        } else if (basicLexiconPort == null ||
            requestedMode == GlossExecutionMode.enhanced) {
          final reason = availability.unavailableReason ??
              ResourceUnavailableReason.packMissing;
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
      }
    }

    if (!enhancedActive) {
      if (basicLexiconPort == null) {
        return Err<CueGlossSnapshot, EchoError>(
          EchoError(
            code: EchoErrorCode.resourceUnavailable,
            message:
                'No basic lexicon or semantic pack available for "${rev.studyLanguage.value}"',
            cause: ResourceUnavailableReason.packMissing,
          ),
        );
      }
      final basicStatusRes =
          await basicLexiconPort!.inspectBasicLexicon(rev.studyLanguage);
      if (basicStatusRes.isErr) {
        return Err<CueGlossSnapshot, EchoError>(basicStatusRes.errorOrNull!);
      }
      final basicStatus = basicStatusRes.valueOrNull!;
      if (!basicStatus.isAvailable) {
        final reason = basicStatus.unavailableReason ??
            ResourceUnavailableReason.packMissing;
        return Err<CueGlossSnapshot, EchoError>(
          EchoError(
            code: EchoErrorCode.resourceUnavailable,
            message:
                'Basic lexicon unavailable for "${rev.studyLanguage.value}": ${reason.dbValue}',
            cause: reason,
          ),
        );
      }
    }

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
        adapter: adapter,
        filterData: filterData,
        enhancedActive: enhancedActive,
        requestedMode: requestedMode,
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
    required LanguageBlindAdapter? adapter,
    required LanguageFilterPackData filterData,
    required bool enhancedActive,
    required GlossExecutionMode? requestedMode,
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
    final rawLemma = token.lemma ??
        (adapter != null
            ? adapter.lemmatize(token.surface, pos: token.pos)
            : lemmatizer(token.surface, pos: token.pos));
    final lemma = rawLemma.trim().toLowerCase().isEmpty
        ? normalizedSurface
        : rawLemma.trim().toLowerCase();

    // Step 1b: Pack & language-adapter safety filter (interjections,
    // abbreviations, function POS, and cross-mode must-reject lemmas).
    if (BlindTokenFilter.shouldSkip(
          surface: token.surface,
          lemma: lemma,
          pos: token.pos,
          packData: filterData,
        ) ||
        (adapter != null && adapter.mustRejectLemmas.contains(lemma))) {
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

    // Step 2: PersonalFamiliarity.mastered always masks (overrides all levels).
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

    // Step 3: Resolve explicit objective CEFR level (Layer 0 first when
    // enhanced, else lazy basic lexicon lookup).
    ObjectiveCefrLevel? effectiveLevel;
    final pos = token.pos;
    if (enhancedActive) {
      Result<LemmaDifficultyEntry?, EchoError>? diffRes;
      if (pos != null && pos.isNotEmpty) {
        diffRes = await difficultyPort.lookupDifficulty(
          studyLanguage: rev.studyLanguage,
          lemma: lemma,
          pos: pos,
        );
      } else if (difficultyPort is LemmaBaselineDifficultyPort) {
        diffRes = await (difficultyPort as LemmaBaselineDifficultyPort)
            .lookupLemmaDifficulty(
          studyLanguage: rev.studyLanguage,
          lemma: lemma,
        );
      }
      if (diffRes != null) {
        if (diffRes.isErr) {
          final err = diffRes.errorOrNull!;
          if (err.code == EchoErrorCode.resourceUnavailable &&
              requestedMode != GlossExecutionMode.enhanced &&
              basicLexiconPort != null) {
            // Allow seamless fallback when caller did not pin enhanced revision.
          } else {
            return Err<CueGlossTokenSnapshot, EchoError>(err);
          }
        } else {
          effectiveLevel = diffRes.valueOrNull?.level;
        }
      }
    }

    BasicLexiconGlossEntry? cachedBasicEntry;
    var basicLookedUp = false;
    Future<Result<BasicLexiconGlossEntry?, EchoError>> loadBasicEntry() async {
      if (basicLookedUp) {
        return Ok<BasicLexiconGlossEntry?, EchoError>(cachedBasicEntry);
      }
      basicLookedUp = true;
      final port = basicLexiconPort;
      if (port == null) {
        return const Ok<BasicLexiconGlossEntry?, EchoError>(null);
      }
      final res = await port.lookupBasicGloss(
        studyLanguage: rev.studyLanguage,
        surfaceWord: token.surface,
        lemma: lemma,
        glossLanguage: rev.glossLanguage,
        pos: pos,
      );
      if (res.isOk) {
        cachedBasicEntry = res.valueOrNull;
      }
      return res;
    }

    if (effectiveLevel == null && basicLexiconPort != null) {
      final basicRes = await loadBasicEntry();
      if (basicRes.isErr) {
        return Err<CueGlossTokenSnapshot, EchoError>(basicRes.errorOrNull!);
      }
      final basicEntry = basicRes.valueOrNull;
      if (basicEntry != null) {
        if (basicEntry.isMustReject) {
          return CueGlossTokenSnapshot.create(
            key: key,
            surface: token.surface,
            lemma: lemma,
            pos: pos,
            tokenIndices: token.spanTokenIndices,
            decision: BlindRevealDecision.skippedFiltered,
            familiarity: familiarity,
          );
        }
        effectiveLevel = basicEntry.cefrLevel;
      }
    }

    // Step 4 (ADR-0010 Q2): Strict CEFR gate — words without an explicit CEFR
    // level or absent from lexicon are never auto-displayed.
    if (effectiveLevel == null) {
      return CueGlossTokenSnapshot.create(
        key: key,
        surface: token.surface,
        lemma: lemma,
        pos: pos,
        tokenIndices: token.spanTokenIndices,
        decision: BlindRevealDecision.maskedUnleveled,
        familiarity: familiarity,
        layer0Difficulty: null,
        coarseSense: null,
      );
    }

    // Step 5: Familiarity and user-level filtering.
    if (familiarity == PersonalFamiliarityState.unknown &&
        effectiveLevel.rank <= request.userLevel.rank) {
      return CueGlossTokenSnapshot.create(
        key: key,
        surface: token.surface,
        lemma: lemma,
        pos: pos,
        tokenIndices: token.spanTokenIndices,
        decision: BlindRevealDecision.maskedByLayer0,
        familiarity: familiarity,
        layer0Difficulty: effectiveLevel,
      );
    }

    final revealDecision = familiarity == PersonalFamiliarityState.learning
        ? BlindRevealDecision.revealedLearning
        : BlindRevealDecision.revealedByLayer0;

    // Step 6: Resolve short gloss (Enhanced first when active; per-token
    // fallback to basic first sense when undetermined, preserving provenance).
    CoarseSense? resolvedSense;
    if (enhancedActive) {
      final senseRes = await _resolveGuardedEnhancedSense(
        request: request,
        token: token,
        lemma: lemma,
        filterData: filterData,
        cancelToken: cancelToken,
      );
      if (senseRes.isErr) {
        return Err<CueGlossTokenSnapshot, EchoError>(senseRes.errorOrNull!);
      }
      resolvedSense = senseRes.valueOrNull;
    }

    if (resolvedSense == null && basicLexiconPort != null) {
      final basicRes = await loadBasicEntry();
      if (basicRes.isErr) {
        return Err<CueGlossTokenSnapshot, EchoError>(basicRes.errorOrNull!);
      }
      final basicEntry = basicRes.valueOrNull;
      if (basicEntry != null &&
          !basicEntry.isMustReject &&
          basicEntry.glossLanguage == rev.glossLanguage) {
        final cleanedGloss = adapter != null
            ? adapter.cleanBasicShortGloss(
                basicEntry.shortGloss,
                glossLanguage: rev.glossLanguage,
              )
            : defaultCleanBasicShortGloss(
                basicEntry.shortGloss,
                glossLanguage: rev.glossLanguage,
              );
        if (cleanedGloss.isNotEmpty) {
          final candidateRes = CoarseSense.create(
            senseId: 'basic:${basicEntry.sourceId}:${basicEntry.lemma}',
            lemma: basicEntry.lemma,
            pos: basicEntry.pos ?? 'word',
            shortGloss: cleanedGloss,
            glossLanguage: basicEntry.glossLanguage,
            objectiveLevel: null,
            headwordDisplay: basicEntry.headwordDisplay,
            resolutionSource: GlossResolutionSource.basicFirstSense,
          );
          final candidate = candidateRes.valueOrNull;
          if (candidate != null &&
              !BlindTokenFilter.isBlockedByAcronymCaseGuard(
                surface: token.surface,
                sense: candidate,
                packData: filterData,
              )) {
            resolvedSense = candidate;
          }
        }
      }
    }

    return CueGlossTokenSnapshot.create(
      key: key,
      surface: token.surface,
      lemma: lemma,
      pos: pos,
      tokenIndices: token.spanTokenIndices,
      decision: revealDecision,
      familiarity: familiarity,
      layer0Difficulty: effectiveLevel,
      coarseSense: resolvedSense,
    );
  }

  Future<Result<CoarseSense?, EchoError>> _resolveGuardedEnhancedSense({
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
    if (sense.glossLanguage != request.subtitleRevision.glossLanguage) {
      return const Ok<CoarseSense?, EchoError>(null);
    }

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
