import 'package:meta/meta.dart';

import 'result.dart';
import 'study_library.dart';
import 'subtitle_vocabulary.dart';

bool _stringSetEqual(Set<String> a, Set<String> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  return a.containsAll(b);
}

bool _stringMapEqual(Map<String, String> a, Map<String, String> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (b[entry.key] != entry.value) return false;
  }
  return true;
}

bool _listEqual<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _encodeNullableField(String? value) =>
    value == null ? '-' : '${value.length}:$value';

/// Objective CEFR band (`A1`–`C2`) shared across F2 blind-gloss ports.
///
/// Unlike legacy fallback parsers, [tryParse] returns `null` for unknown
/// strings instead of substituting a default proficiency level.
enum ObjectiveCefrLevel {
  a1(1, 'A1'),
  a2(2, 'A2'),
  b1(3, 'B1'),
  b2(4, 'B2'),
  c1(5, 'C1'),
  c2(6, 'C2');

  const ObjectiveCefrLevel(this.rank, this.label);

  final int rank;
  final String label;

  static ObjectiveCefrLevel? tryParse(String? raw) {
    final upper = raw?.trim().toUpperCase();
    if (upper == null || upper.isEmpty) return null;
    for (final level in values) {
      if (level.label == upper) return level;
    }
    return null;
  }
}

/// Explicit cause when an on-demand semantic resource pack or tier is unavailable.
enum ResourceUnavailableReason {
  packMissing('pack_missing'),
  packUninstalled('pack_uninstalled'),
  integrityCheckFailed('integrity_check_failed'),
  unsupportedLanguage('unsupported_language'),
  tierUnavailable('tier_unavailable');

  const ResourceUnavailableReason(this.dbValue);

  final String dbValue;

  static ResourceUnavailableReason? tryParse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return null;
  }
}

/// Per-library personal familiarity state for a lemma (ADR-0009).
enum PersonalFamiliarityState {
  unknown('unknown'),
  learning('learning'),
  mastered('mastered');

  const PersonalFamiliarityState(this.dbValue);

  final String dbValue;

  static PersonalFamiliarityState? tryParse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return null;
  }
}

/// Allowed learning-behavior triggers for writing [PersonalFamiliarityRecord].
///
/// Intentionally omits any Layer 0 / CEFR auto-write source so objective
/// difficulty can never write [PersonalFamiliarityState.mastered] (ADR-0009).
enum FamiliaritySource {
  userExplicit('user_explicit'),
  cardCreated('card_created'),
  fsrsReview('fsrs_review'),
  dictation('dictation');

  const FamiliaritySource(this.dbValue);

  final String dbValue;

  static FamiliaritySource? tryParse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return null;
  }
}

/// Deterministic decision emitted by the blind-mode reveal evaluator
/// (ADR-0009, ADR-0010).
enum BlindRevealDecision {
  skippedFiltered('skipped_filtered'),
  maskedMastered('masked_mastered'),
  revealedLearning('revealed_learning'),
  maskedByLayer0('masked_by_layer0'),
  maskedUnleveled('masked_unleveled'),
  revealedByLayer0('revealed_by_layer0');

  const BlindRevealDecision(this.dbValue);

  final String dbValue;

  bool get isRevealed =>
      this == BlindRevealDecision.revealedLearning ||
      this == BlindRevealDecision.revealedByLayer0;

  bool get isMasked =>
      this == BlindRevealDecision.maskedMastered ||
      this == BlindRevealDecision.maskedByLayer0 ||
      this == BlindRevealDecision.maskedUnleveled;

  bool get isSkipped => this == BlindRevealDecision.skippedFiltered;

  static BlindRevealDecision? tryParse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return null;
  }
}

/// Internal provenance of a resolved short gloss (ADR-0010).
///
/// Basic dictionary first-sense fallbacks strictly preserve
/// [isContextVerified] == `false` and are never masqueraded as verified
/// contextual disambiguation results.
enum GlossResolutionSource {
  enhancedTier1('enhanced_tier1', isContextVerified: true),
  enhancedTier2('enhanced_tier2', isContextVerified: true),
  basicFirstSense('basic_first_sense', isContextVerified: false);

  const GlossResolutionSource(
    this.dbValue, {
    required this.isContextVerified,
  });

  final String dbValue;
  final bool isContextVerified;

  static GlossResolutionSource? tryParse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return null;
  }
}

/// Automatically detected execution mode of the universal blind-gloss module
/// (ADR-0010). Determined purely internally from resource capability state with
/// zero user strategy switch.
enum GlossExecutionMode {
  enhanced('enhanced'),
  basic('basic'),
  unavailable('unavailable');

  const GlossExecutionMode(this.dbValue);

  final String dbValue;

  bool get isAvailable => this != GlossExecutionMode.unavailable;

  static GlossExecutionMode? tryParse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return null;
  }
}

/// Readiness metadata for a language's basic offline lexicon used by
/// `BasicLexiconGlossPort` (ADR-0010).
@immutable
final class BasicLexiconStatus {
  const BasicLexiconStatus._({
    required this.studyLanguage,
    required this.isAvailable,
    required this.lexiconId,
    required this.version,
    required this.unavailableReason,
  });

  factory BasicLexiconStatus.available({
    required StudyLibraryId studyLanguage,
    required String lexiconId,
    required String version,
  }) =>
      BasicLexiconStatus._(
        studyLanguage: studyLanguage,
        isAvailable: true,
        lexiconId: lexiconId.trim(),
        version: version.trim(),
        unavailableReason: null,
      );

  const BasicLexiconStatus.unavailable({
    required StudyLibraryId studyLanguage,
    required ResourceUnavailableReason reason,
  }) : this._(
          studyLanguage: studyLanguage,
          isAvailable: false,
          lexiconId: null,
          version: null,
          unavailableReason: reason,
        );

  final StudyLibraryId studyLanguage;
  final bool isAvailable;
  final String? lexiconId;
  final String? version;
  final ResourceUnavailableReason? unavailableReason;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BasicLexiconStatus &&
          runtimeType == other.runtimeType &&
          studyLanguage == other.studyLanguage &&
          isAvailable == other.isAvailable &&
          lexiconId == other.lexiconId &&
          version == other.version &&
          unavailableReason == other.unavailableReason;

  @override
  int get hashCode => Object.hash(
        studyLanguage,
        isAvailable,
        lexiconId,
        version,
        unavailableReason,
      );
}

/// Narrow, immutable basic lexicon lookup payload used for basic blind-gloss
/// and single-token fallback (ADR-0010).
@immutable
final class BasicLexiconGlossEntry {
  const BasicLexiconGlossEntry._({
    required this.lemma,
    required this.shortGloss,
    required this.glossLanguage,
    required this.cefrLevel,
    required this.pos,
    required this.headwordDisplay,
    required this.sourceId,
    required this.isMustReject,
  });

  final String lemma;
  final String shortGloss;
  final LanguageTag glossLanguage;
  final ObjectiveCefrLevel? cefrLevel;
  final String? pos;
  final String? headwordDisplay;
  final String sourceId;
  final bool isMustReject;

  static Result<BasicLexiconGlossEntry, EchoError> create({
    required String lemma,
    required String shortGloss,
    required LanguageTag glossLanguage,
    ObjectiveCefrLevel? cefrLevel,
    String? pos,
    String? headwordDisplay,
    String sourceId = 'basic-lexicon',
    bool isMustReject = false,
  }) {
    final normalizedLemma = lemma.trim().toLowerCase();
    if (normalizedLemma.isEmpty) {
      return const Err<BasicLexiconGlossEntry, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'BasicLexiconGlossEntry.lemma must not be empty',
        ),
      );
    }
    final normalizedPos = pos?.trim().toLowerCase();
    final normalizedHeadword = headwordDisplay?.trim();
    return Ok<BasicLexiconGlossEntry, EchoError>(
      BasicLexiconGlossEntry._(
        lemma: normalizedLemma,
        shortGloss: shortGloss.trim(),
        glossLanguage: glossLanguage,
        cefrLevel: cefrLevel,
        pos: (normalizedPos == null || normalizedPos.isEmpty)
            ? null
            : normalizedPos,
        headwordDisplay:
            (normalizedHeadword == null || normalizedHeadword.isEmpty)
                ? null
                : normalizedHeadword,
        sourceId: sourceId.trim().isEmpty ? 'basic-lexicon' : sourceId.trim(),
        isMustReject: isMustReject,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BasicLexiconGlossEntry &&
          runtimeType == other.runtimeType &&
          lemma == other.lemma &&
          shortGloss == other.shortGloss &&
          glossLanguage == other.glossLanguage &&
          cefrLevel == other.cefrLevel &&
          pos == other.pos &&
          headwordDisplay == other.headwordDisplay &&
          sourceId == other.sourceId &&
          isMustReject == other.isMustReject;

  @override
  int get hashCode => Object.hash(
        lemma,
        shortGloss,
        glossLanguage,
        cefrLevel,
        pos,
        headwordDisplay,
        sourceId,
        isMustReject,
      );
}

/// Automatically resolved capability state for the active study language,
/// producing deterministic composite revision fingerprints for cache isolation
/// across basic/enhanced/level/familiarity/resource updates (ADR-0010).
@immutable
final class GlossCapabilitySnapshot {
  const GlossCapabilitySnapshot._({
    required this.studyLanguage,
    required this.mode,
    required this.languageAdapterVersion,
    required this.baseLexiconId,
    required this.baseLexiconVersion,
    required this.enhancedPackVersion,
    required this.enhancedModelVersion,
    required this.enhancedManifest,
    required this.unavailableReason,
    required this.enhancedFallbackReason,
  });

  static const String compositeFingerprintPrefix = 'v2|';

  factory GlossCapabilitySnapshot.enhanced({
    required StudyLibraryId studyLanguage,
    required LanguageResourcePackManifest enhancedManifest,
    String? baseLexiconId,
    String? baseLexiconVersion,
    String? enhancedModelVersion,
    String languageAdapterVersion = 'v1',
  }) =>
      GlossCapabilitySnapshot._(
        studyLanguage: studyLanguage,
        mode: GlossExecutionMode.enhanced,
        languageAdapterVersion: languageAdapterVersion.trim().isEmpty
            ? 'v1'
            : languageAdapterVersion.trim(),
        baseLexiconId: baseLexiconId?.trim(),
        baseLexiconVersion: baseLexiconVersion?.trim(),
        enhancedPackVersion: enhancedManifest.version,
        enhancedModelVersion: enhancedModelVersion?.trim(),
        enhancedManifest: enhancedManifest,
        unavailableReason: null,
        enhancedFallbackReason: null,
      );

  factory GlossCapabilitySnapshot.basic({
    required StudyLibraryId studyLanguage,
    required String baseLexiconId,
    required String baseLexiconVersion,
    String languageAdapterVersion = 'v1',
    ResourceUnavailableReason? enhancedFallbackReason,
  }) =>
      GlossCapabilitySnapshot._(
        studyLanguage: studyLanguage,
        mode: GlossExecutionMode.basic,
        languageAdapterVersion: languageAdapterVersion.trim().isEmpty
            ? 'v1'
            : languageAdapterVersion.trim(),
        baseLexiconId: baseLexiconId.trim(),
        baseLexiconVersion: baseLexiconVersion.trim(),
        enhancedPackVersion: null,
        enhancedModelVersion: null,
        enhancedManifest: null,
        unavailableReason: null,
        enhancedFallbackReason: enhancedFallbackReason,
      );

  const GlossCapabilitySnapshot.unavailable({
    required StudyLibraryId studyLanguage,
    required ResourceUnavailableReason reason,
    String languageAdapterVersion = 'v1',
  }) : this._(
          studyLanguage: studyLanguage,
          mode: GlossExecutionMode.unavailable,
          languageAdapterVersion: languageAdapterVersion,
          baseLexiconId: null,
          baseLexiconVersion: null,
          enhancedPackVersion: null,
          enhancedModelVersion: null,
          enhancedManifest: null,
          unavailableReason: reason,
          enhancedFallbackReason: null,
        );

  final StudyLibraryId studyLanguage;
  final GlossExecutionMode mode;
  final String languageAdapterVersion;
  final String? baseLexiconId;
  final String? baseLexiconVersion;
  final String? enhancedPackVersion;
  final String? enhancedModelVersion;
  final LanguageResourcePackManifest? enhancedManifest;
  final ResourceUnavailableReason? unavailableReason;
  final ResourceUnavailableReason? enhancedFallbackReason;

  bool get isAvailable => mode.isAvailable;
  bool get isEnhanced => mode == GlossExecutionMode.enhanced;
  bool get isBasic => mode == GlossExecutionMode.basic;

  /// Deterministic composite version string stored in
  /// `SubtitleRevision.activeResourcePackVersion` so basic/enhanced modes,
  /// base lexicon upgrades, enhanced pack/model updates, level changes, and
  /// personal familiarity edits never collide in `cue_gloss_cache`.
  String? buildVersionFingerprint({
    required ObjectiveCefrLevel userLevel,
    int familiarityRevision = 0,
  }) {
    if (!isAvailable) return null;
    final parts = <String>[
      'v2',
      'mode=${mode.dbValue}',
      'base=${baseLexiconId ?? '-'}:${baseLexiconVersion ?? '-'}',
      'pack=${enhancedPackVersion ?? '-'}',
      'model=${enhancedModelVersion ?? '-'}',
      'adapter=$languageAdapterVersion',
      'lvl=${userLevel.label}',
      'fam=$familiarityRevision',
    ];
    return parts.join('|');
  }

  /// Checks whether [revisionPackVersion] (either a legacy plain pack version
  /// or a v2 composite fingerprint) is compatible with an active enhanced pack
  /// [installedPackVersion].
  static bool matchesEnhancedPackVersion(
    String? revisionPackVersion,
    String? installedPackVersion,
  ) {
    if (revisionPackVersion == null || installedPackVersion == null) {
      return false;
    }
    if (!revisionPackVersion.startsWith(compositeFingerprintPrefix)) {
      return revisionPackVersion == installedPackVersion;
    }
    for (final segment in revisionPackVersion.split('|')) {
      if (segment.startsWith('pack=')) {
        return segment.substring('pack='.length) == installedPackVersion;
      }
    }
    return false;
  }

  /// Extracts the declared execution mode from a composite fingerprint, or
  /// `null` for legacy plain pack versions.
  static GlossExecutionMode? parseModeFromFingerprint(
    String? revisionPackVersion,
  ) {
    if (revisionPackVersion == null ||
        !revisionPackVersion.startsWith(compositeFingerprintPrefix)) {
      return null;
    }
    for (final segment in revisionPackVersion.split('|')) {
      if (segment.startsWith('mode=')) {
        return GlossExecutionMode.tryParse(segment.substring('mode='.length));
      }
    }
    return null;
  }

  /// Extracts the raw enhanced semantic pack version from a composite
  /// fingerprint (or returns the plain version for legacy fingerprints), or
  /// `null` when no enhanced pack version is encoded.
  static String? parseEnhancedPackVersion(String? revisionPackVersion) {
    if (revisionPackVersion == null || revisionPackVersion.isEmpty) {
      return null;
    }
    if (!revisionPackVersion.startsWith(compositeFingerprintPrefix)) {
      return revisionPackVersion;
    }
    for (final segment in revisionPackVersion.split('|')) {
      if (segment.startsWith('pack=')) {
        final raw = segment.substring('pack='.length).trim();
        if (raw.isEmpty || raw == 'none') return null;
        return raw;
      }
    }
    return null;
  }

  /// Bridges capability availability into [LanguageResourcePackAvailability]
  /// for existing consumers without adding UI mode strings or toggles (Q3).
  LanguageResourcePackAvailability toResourceAvailability({
    LanguageTag? glossLanguage,
    ObjectiveCefrLevel userLevel = ObjectiveCefrLevel.b1,
    int familiarityRevision = 0,
  }) {
    if (mode == GlossExecutionMode.unavailable) {
      return LanguageResourcePackAvailability.unavailable(
        studyLanguage: studyLanguage,
        reason: unavailableReason ?? ResourceUnavailableReason.packMissing,
      );
    }
    final fingerprint = buildVersionFingerprint(
      userLevel: userLevel,
      familiarityRevision: familiarityRevision,
    );
    if (mode == GlossExecutionMode.enhanced && enhancedManifest != null) {
      return LanguageResourcePackAvailability.availableWithVersion(
        studyLanguage: studyLanguage,
        version: fingerprint ?? enhancedManifest!.version,
        manifest: enhancedManifest,
      );
    }
    return LanguageResourcePackAvailability.availableWithVersion(
      studyLanguage: studyLanguage,
      version: fingerprint ??
          '${baseLexiconId ?? 'basic'}@${baseLexiconVersion ?? '1'}',
      manifest: null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GlossCapabilitySnapshot &&
          runtimeType == other.runtimeType &&
          studyLanguage == other.studyLanguage &&
          mode == other.mode &&
          languageAdapterVersion == other.languageAdapterVersion &&
          baseLexiconId == other.baseLexiconId &&
          baseLexiconVersion == other.baseLexiconVersion &&
          enhancedPackVersion == other.enhancedPackVersion &&
          enhancedModelVersion == other.enhancedModelVersion &&
          enhancedManifest == other.enhancedManifest &&
          unavailableReason == other.unavailableReason &&
          enhancedFallbackReason == other.enhancedFallbackReason;

  @override
  int get hashCode => Object.hash(
        studyLanguage,
        mode,
        languageAdapterVersion,
        baseLexiconId,
        baseLexiconVersion,
        enhancedPackVersion,
        enhancedModelVersion,
        enhancedManifest,
        unavailableReason,
        enhancedFallbackReason,
      );
}

/// Immutable learner-facing coarse-grained word sense (ADR-0009, F3 cs-v1).
///
/// [objectiveLevel] stays `null` unless backed by a verified sense-level
/// source; Layer 0 lemma+POS CEFR filters must never be written into it.
@immutable
final class CoarseSense {
  const CoarseSense._({
    required this.senseId,
    required this.lemma,
    required this.pos,
    required this.shortGloss,
    required this.glossLanguage,
    required this.objectiveLevel,
    required this.headwordDisplay,
    required this.sourceSynsetIds,
    required this.resolutionSource,
  });

  final String senseId;
  final String lemma;
  final String pos;
  final String shortGloss;
  final LanguageTag glossLanguage;

  /// Verified sense-level objective difficulty, strictly `null` when unknown.
  final ObjectiveCefrLevel? objectiveLevel;

  /// Original headword casing (for example `'HMM'`) preserved for acronym
  /// case-guard validation even though [lemma] is lowercase canonical.
  final String? headwordDisplay;

  final List<String> sourceSynsetIds;

  /// True provenance of this gloss (`enhancedTier1` / `enhancedTier2` vs
  /// unverified `basicFirstSense`, ADR-0010).
  final GlossResolutionSource resolutionSource;

  bool get isContextVerified => resolutionSource.isContextVerified;

  /// Validates and creates an immutable [CoarseSense].
  static Result<CoarseSense, EchoError> create({
    required String senseId,
    required String lemma,
    required String pos,
    required String shortGloss,
    required LanguageTag glossLanguage,
    ObjectiveCefrLevel? objectiveLevel,
    String? headwordDisplay,
    List<String> sourceSynsetIds = const <String>[],
    GlossResolutionSource resolutionSource =
        GlossResolutionSource.enhancedTier1,
  }) {
    final normalizedId = senseId.trim();
    final normalizedLemma = lemma.trim().toLowerCase();
    final normalizedPos = pos.trim().toLowerCase();
    final normalizedGloss = shortGloss.trim();
    final normalizedHeadword = headwordDisplay?.trim();

    if (normalizedId.isEmpty) {
      return const Err<CoarseSense, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'CoarseSense.senseId must not be empty',
        ),
      );
    }
    if (normalizedLemma.isEmpty) {
      return const Err<CoarseSense, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'CoarseSense.lemma must not be empty',
        ),
      );
    }
    if (normalizedPos.isEmpty) {
      return const Err<CoarseSense, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'CoarseSense.pos must not be empty',
        ),
      );
    }
    if (normalizedGloss.isEmpty) {
      return const Err<CoarseSense, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'CoarseSense.shortGloss must not be empty',
        ),
      );
    }
    if (headwordDisplay != null &&
        (normalizedHeadword == null || normalizedHeadword.isEmpty)) {
      return const Err<CoarseSense, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'CoarseSense.headwordDisplay must not be whitespace-only',
        ),
      );
    }

    final frozenSynsets = List<String>.unmodifiable(
      sourceSynsetIds.map((id) => id.trim()).where((id) => id.isNotEmpty),
    );
    return Ok<CoarseSense, EchoError>(
      CoarseSense._(
        senseId: normalizedId,
        lemma: normalizedLemma,
        pos: normalizedPos,
        shortGloss: normalizedGloss,
        glossLanguage: glossLanguage,
        objectiveLevel: objectiveLevel,
        headwordDisplay: normalizedHeadword,
        sourceSynsetIds: frozenSynsets,
        resolutionSource: resolutionSource,
      ),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'senseId': senseId,
        'lemma': lemma,
        'pos': pos,
        'shortGloss': shortGloss,
        'glossLanguage': glossLanguage.canonical,
        'objectiveLevel': objectiveLevel?.label,
        'headwordDisplay': headwordDisplay,
        'sourceSynsetIds': sourceSynsetIds,
        'resolutionSource': resolutionSource.dbValue,
      };

  static Result<CoarseSense, EchoError> fromJson(Map<String, dynamic> json) {
    final senseId = json['senseId'];
    final lemma = json['lemma'];
    final pos = json['pos'];
    final shortGloss = json['shortGloss'];
    final glossLanguageRaw = json['glossLanguage'];
    final objectiveRaw = json['objectiveLevel'];
    final headwordRaw = json['headwordDisplay'];
    final synsetsRaw = json['sourceSynsetIds'];
    final sourceRaw = json['resolutionSource'];

    if (senseId is! String ||
        lemma is! String ||
        pos is! String ||
        shortGloss is! String ||
        glossLanguageRaw is! String) {
      return const Err<CoarseSense, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Malformed CoarseSense JSON payload',
        ),
      );
    }
    ObjectiveCefrLevel? objectiveLevel;
    if (objectiveRaw != null) {
      if (objectiveRaw is! String) {
        return const Err<CoarseSense, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'CoarseSense.objectiveLevel must be a string or null',
          ),
        );
      }
      objectiveLevel = ObjectiveCefrLevel.tryParse(objectiveRaw);
      if (objectiveLevel == null) {
        return Err<CoarseSense, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'Unknown CoarseSense.objectiveLevel: "$objectiveRaw"',
          ),
        );
      }
    }
    if (headwordRaw != null && headwordRaw is! String) {
      return const Err<CoarseSense, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'CoarseSense.headwordDisplay must be a string or null',
        ),
      );
    }
    GlossResolutionSource resolutionSource =
        GlossResolutionSource.enhancedTier1;
    if (sourceRaw != null) {
      if (sourceRaw is! String) {
        return const Err<CoarseSense, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'CoarseSense.resolutionSource must be a string or null',
          ),
        );
      }
      final parsedSource = GlossResolutionSource.tryParse(sourceRaw);
      if (parsedSource == null) {
        return Err<CoarseSense, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'Unknown CoarseSense.resolutionSource: "$sourceRaw"',
          ),
        );
      }
      resolutionSource = parsedSource;
    }
    final synsets = <String>[];
    if (synsetsRaw != null) {
      if (synsetsRaw is! List) {
        return const Err<CoarseSense, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'CoarseSense.sourceSynsetIds must be a list of strings',
          ),
        );
      }
      for (final item in synsetsRaw) {
        if (item is! String) {
          return const Err<CoarseSense, EchoError>(
            EchoError(
              code: EchoErrorCode.invalidInput,
              message: 'CoarseSense.sourceSynsetIds entries must be strings',
            ),
          );
        }
        synsets.add(item);
      }
    }

    final glossTag = LanguageTag.parse(glossLanguageRaw);
    return glossTag.fold(
      onOk: (tag) => create(
        senseId: senseId,
        lemma: lemma,
        pos: pos,
        shortGloss: shortGloss,
        glossLanguage: tag,
        objectiveLevel: objectiveLevel,
        headwordDisplay: headwordRaw as String?,
        sourceSynsetIds: synsets,
        resolutionSource: resolutionSource,
      ),
      onErr: Err<CoarseSense, EchoError>.new,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CoarseSense &&
          runtimeType == other.runtimeType &&
          senseId == other.senseId &&
          lemma == other.lemma &&
          pos == other.pos &&
          shortGloss == other.shortGloss &&
          glossLanguage == other.glossLanguage &&
          objectiveLevel == other.objectiveLevel &&
          headwordDisplay == other.headwordDisplay &&
          resolutionSource == other.resolutionSource &&
          _listEqual(sourceSynsetIds, other.sourceSynsetIds);

  @override
  int get hashCode => Object.hash(
        senseId,
        lemma,
        pos,
        shortGloss,
        glossLanguage,
        objectiveLevel,
        headwordDisplay,
        resolutionSource,
        Object.hashAll(sourceSynsetIds),
      );
}

/// Per-library record of a learner's familiarity with a canonical [lemma].
@immutable
final class PersonalFamiliarityRecord {
  const PersonalFamiliarityRecord._({
    required this.libraryId,
    required this.lemma,
    required this.state,
    required this.source,
    required this.updatedAt,
  });

  final StudyLibraryId libraryId;
  final String lemma;
  final PersonalFamiliarityState state;
  final FamiliaritySource source;
  final int updatedAt;

  static Result<PersonalFamiliarityRecord, EchoError> create({
    required StudyLibraryId libraryId,
    required String lemma,
    required PersonalFamiliarityState state,
    required FamiliaritySource source,
    required int updatedAt,
  }) {
    final normalizedLemma = lemma.trim().toLowerCase();
    if (normalizedLemma.isEmpty) {
      return const Err<PersonalFamiliarityRecord, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'PersonalFamiliarityRecord.lemma must not be empty',
        ),
      );
    }
    return Ok<PersonalFamiliarityRecord, EchoError>(
      PersonalFamiliarityRecord._(
        libraryId: libraryId,
        lemma: normalizedLemma,
        state: state,
        source: source,
        updatedAt: updatedAt,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PersonalFamiliarityRecord &&
          runtimeType == other.runtimeType &&
          libraryId == other.libraryId &&
          lemma == other.lemma &&
          state == other.state &&
          source == other.source &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(libraryId, lemma, state, source, updatedAt);
}

/// Layer 0 lemma+POS reference difficulty row (never writes sense-level CEFR).
@immutable
final class LemmaDifficultyEntry {
  const LemmaDifficultyEntry._({
    required this.lemma,
    required this.pos,
    required this.level,
    required this.sourceId,
  });

  final String lemma;
  final String pos;
  final ObjectiveCefrLevel level;
  final String sourceId;

  static Result<LemmaDifficultyEntry, EchoError> create({
    required String lemma,
    required String pos,
    required ObjectiveCefrLevel level,
    String sourceId = '',
  }) {
    final normalizedLemma = lemma.trim().toLowerCase();
    final normalizedPos = pos.trim().toLowerCase();
    if (normalizedLemma.isEmpty || normalizedPos.isEmpty) {
      return const Err<LemmaDifficultyEntry, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'LemmaDifficultyEntry requires non-empty lemma and pos',
        ),
      );
    }
    return Ok<LemmaDifficultyEntry, EchoError>(
      LemmaDifficultyEntry._(
        lemma: normalizedLemma,
        pos: normalizedPos,
        level: level,
        sourceId: sourceId.trim(),
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LemmaDifficultyEntry &&
          runtimeType == other.runtimeType &&
          lemma == other.lemma &&
          pos == other.pos &&
          level == other.level &&
          sourceId == other.sourceId;

  @override
  int get hashCode => Object.hash(lemma, pos, level, sourceId);
}

/// Immutable 6-tuple revision fingerprint invalidating cached snapshots on any
/// change to language, media, track binding, effective subtitle, gloss language,
/// or active resource pack version (ADR-0009).
@immutable
final class SubtitleRevision {
  const SubtitleRevision._({
    required this.studyLanguage,
    required this.mediaId,
    required this.primaryTrackBindingId,
    required this.effectiveSubtitleDigest,
    required this.glossLanguage,
    required this.activeResourcePackVersion,
  });

  final StudyLibraryId studyLanguage;
  final String mediaId;
  final String primaryTrackBindingId;
  final String effectiveSubtitleDigest;
  final LanguageTag glossLanguage;
  final String? activeResourcePackVersion;

  /// Length-prefixed collision-free encoding of all 6 fields.
  String get canonicalKey => <String>[
        _encodeNullableField(studyLanguage.value),
        _encodeNullableField(mediaId),
        _encodeNullableField(primaryTrackBindingId),
        _encodeNullableField(effectiveSubtitleDigest),
        _encodeNullableField(glossLanguage.canonical),
        _encodeNullableField(activeResourcePackVersion),
      ].join('|');

  static Result<SubtitleRevision, EchoError> create({
    required StudyLibraryId studyLanguage,
    required String mediaId,
    required String primaryTrackBindingId,
    required String effectiveSubtitleDigest,
    required LanguageTag glossLanguage,
    required String? activeResourcePackVersion,
  }) {
    final normalizedMediaId = mediaId.trim();
    final normalizedBindingId = primaryTrackBindingId.trim();
    final normalizedDigest = effectiveSubtitleDigest.trim();
    final normalizedPackVersion = activeResourcePackVersion?.trim();

    if (normalizedMediaId.isEmpty) {
      return const Err<SubtitleRevision, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'SubtitleRevision.mediaId must not be empty',
        ),
      );
    }
    if (normalizedBindingId.isEmpty) {
      return const Err<SubtitleRevision, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'SubtitleRevision.primaryTrackBindingId must not be empty',
        ),
      );
    }
    if (normalizedDigest.isEmpty) {
      return const Err<SubtitleRevision, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'SubtitleRevision.effectiveSubtitleDigest must not be empty',
        ),
      );
    }
    if (activeResourcePackVersion != null &&
        (normalizedPackVersion == null || normalizedPackVersion.isEmpty)) {
      return const Err<SubtitleRevision, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'SubtitleRevision.activeResourcePackVersion must not be blank',
        ),
      );
    }

    return Ok<SubtitleRevision, EchoError>(
      SubtitleRevision._(
        studyLanguage: studyLanguage,
        mediaId: normalizedMediaId,
        primaryTrackBindingId: normalizedBindingId,
        effectiveSubtitleDigest: normalizedDigest,
        glossLanguage: glossLanguage,
        activeResourcePackVersion: normalizedPackVersion,
      ),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'studyLanguage': studyLanguage.value,
        'mediaId': mediaId,
        'primaryTrackBindingId': primaryTrackBindingId,
        'effectiveSubtitleDigest': effectiveSubtitleDigest,
        'glossLanguage': glossLanguage.canonical,
        'activeResourcePackVersion': activeResourcePackVersion,
      };

  static Result<SubtitleRevision, EchoError> fromJson(
    Map<String, dynamic> json,
  ) {
    final studyRaw = json['studyLanguage'];
    final mediaId = json['mediaId'];
    final bindingId = json['primaryTrackBindingId'];
    final digest = json['effectiveSubtitleDigest'];
    final glossRaw = json['glossLanguage'];
    final packVersionRaw = json['activeResourcePackVersion'];

    if (studyRaw is! String ||
        mediaId is! String ||
        bindingId is! String ||
        digest is! String ||
        glossRaw is! String ||
        (packVersionRaw != null && packVersionRaw is! String)) {
      return const Err<SubtitleRevision, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Malformed SubtitleRevision JSON payload',
        ),
      );
    }

    final studyRes = StudyLibraryId.parse(studyRaw);
    if (studyRes.isErr) {
      return Err<SubtitleRevision, EchoError>(studyRes.errorOrNull!);
    }
    final glossRes = LanguageTag.parse(glossRaw);
    if (glossRes.isErr) {
      return Err<SubtitleRevision, EchoError>(glossRes.errorOrNull!);
    }

    return create(
      studyLanguage: studyRes.valueOrNull!,
      mediaId: mediaId,
      primaryTrackBindingId: bindingId,
      effectiveSubtitleDigest: digest,
      glossLanguage: glossRes.valueOrNull!,
      activeResourcePackVersion: packVersionRaw as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SubtitleRevision &&
          runtimeType == other.runtimeType &&
          studyLanguage == other.studyLanguage &&
          mediaId == other.mediaId &&
          primaryTrackBindingId == other.primaryTrackBindingId &&
          effectiveSubtitleDigest == other.effectiveSubtitleDigest &&
          glossLanguage == other.glossLanguage &&
          activeResourcePackVersion == other.activeResourcePackVersion;

  @override
  int get hashCode => Object.hash(
        studyLanguage,
        mediaId,
        primaryTrackBindingId,
        effectiveSubtitleDigest,
        glossLanguage,
        activeResourcePackVersion,
      );
}

/// UTF-16 code-unit half-open span `[start, end)` within a subtitle cue string.
@immutable
final class Utf16Span {
  const Utf16Span._({
    required this.start,
    required this.end,
  });

  final int start;
  final int end;

  int get length => end - start;

  static Result<Utf16Span, EchoError> create({
    required int start,
    required int end,
  }) {
    if (start < 0 || end < start) {
      return Err<Utf16Span, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Invalid Utf16Span bounds: [$start, $end)',
        ),
      );
    }
    return Ok<Utf16Span, EchoError>(Utf16Span._(start: start, end: end));
  }

  String? sliceFrom(String text) {
    if (end > text.length) return null;
    return text.substring(start, end);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'start': start,
        'end': end,
      };

  static Result<Utf16Span, EchoError> fromJson(Map<String, dynamic> json) {
    final start = json['start'];
    final end = json['end'];
    if (start is! int || end is! int) {
      return const Err<Utf16Span, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Malformed Utf16Span JSON payload',
        ),
      );
    }
    return create(start: start, end: end);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Utf16Span &&
          runtimeType == other.runtimeType &&
          start == other.start &&
          end == other.end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// Exact occurrence index key `(subtitleRevision, cueId, occurrenceIndex, utf16Span)`.
@immutable
final class CueGlossEntryKey {
  const CueGlossEntryKey._({
    required this.subtitleRevision,
    required this.cueId,
    required this.occurrenceIndex,
    required this.utf16Span,
  });

  final SubtitleRevision subtitleRevision;
  final String cueId;
  final int occurrenceIndex;
  final Utf16Span utf16Span;

  static Result<CueGlossEntryKey, EchoError> create({
    required SubtitleRevision subtitleRevision,
    required String cueId,
    required int occurrenceIndex,
    required Utf16Span utf16Span,
  }) {
    final normalizedCueId = cueId.trim();
    if (normalizedCueId.isEmpty) {
      return const Err<CueGlossEntryKey, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'CueGlossEntryKey.cueId must not be empty',
        ),
      );
    }
    if (occurrenceIndex < 0) {
      return const Err<CueGlossEntryKey, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'CueGlossEntryKey.occurrenceIndex must be >= 0',
        ),
      );
    }
    return Ok<CueGlossEntryKey, EchoError>(
      CueGlossEntryKey._(
        subtitleRevision: subtitleRevision,
        cueId: normalizedCueId,
        occurrenceIndex: occurrenceIndex,
        utf16Span: utf16Span,
      ),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'subtitleRevision': subtitleRevision.toJson(),
        'cueId': cueId,
        'occurrenceIndex': occurrenceIndex,
        'utf16Span': utf16Span.toJson(),
      };

  static Result<CueGlossEntryKey, EchoError> fromJson(
    Map<String, dynamic> json,
  ) {
    final revRaw = json['subtitleRevision'];
    final cueId = json['cueId'];
    final occurrenceIndex = json['occurrenceIndex'];
    final spanRaw = json['utf16Span'];

    if (revRaw is! Map<String, dynamic> ||
        cueId is! String ||
        occurrenceIndex is! int ||
        spanRaw is! Map<String, dynamic>) {
      return const Err<CueGlossEntryKey, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Malformed CueGlossEntryKey JSON payload',
        ),
      );
    }

    final revRes = SubtitleRevision.fromJson(revRaw);
    if (revRes.isErr) {
      return Err<CueGlossEntryKey, EchoError>(revRes.errorOrNull!);
    }
    final spanRes = Utf16Span.fromJson(spanRaw);
    if (spanRes.isErr) {
      return Err<CueGlossEntryKey, EchoError>(spanRes.errorOrNull!);
    }

    return create(
      subtitleRevision: revRes.valueOrNull!,
      cueId: cueId,
      occurrenceIndex: occurrenceIndex,
      utf16Span: spanRes.valueOrNull!,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CueGlossEntryKey &&
          runtimeType == other.runtimeType &&
          subtitleRevision == other.subtitleRevision &&
          cueId == other.cueId &&
          occurrenceIndex == other.occurrenceIndex &&
          utf16Span == other.utf16Span;

  @override
  int get hashCode =>
      Object.hash(subtitleRevision, cueId, occurrenceIndex, utf16Span);
}

/// Immutable per-occurrence blind gloss snapshot entry (supports multi-token spans).
@immutable
final class CueGlossTokenSnapshot {
  const CueGlossTokenSnapshot._({
    required this.key,
    required this.surface,
    required this.lemma,
    required this.pos,
    required this.tokenIndices,
    required this.decision,
    required this.familiarity,
    required this.layer0Difficulty,
    required this.coarseSense,
  });

  final CueGlossEntryKey key;
  final String surface;
  final String lemma;
  final String? pos;

  /// Ordered token positions covered by this entry (length > 1 for phrase spans).
  final List<int> tokenIndices;
  final BlindRevealDecision decision;
  final PersonalFamiliarityState familiarity;

  /// Layer 0 lemma+POS difficulty filter value, strictly separate from
  /// [CoarseSense.objectiveLevel].
  final ObjectiveCefrLevel? layer0Difficulty;

  /// Contextual coarse sense (`null` whenever masked, skipped, or Tier-3 blank).
  final CoarseSense? coarseSense;

  bool get isMultiTokenSpan => tokenIndices.length > 1;
  bool get isRevealed => decision.isRevealed;
  bool get isMasked => decision.isMasked;
  bool get isSkipped => decision.isSkipped;
  String? get shortGloss => coarseSense?.shortGloss;
  GlossResolutionSource? get glossSource => coarseSense?.resolutionSource;
  bool get isContextVerified => coarseSense?.isContextVerified ?? false;

  static Result<CueGlossTokenSnapshot, EchoError> create({
    required CueGlossEntryKey key,
    required String surface,
    required String lemma,
    String? pos,
    required List<int> tokenIndices,
    required BlindRevealDecision decision,
    required PersonalFamiliarityState familiarity,
    ObjectiveCefrLevel? layer0Difficulty,
    CoarseSense? coarseSense,
  }) {
    if (tokenIndices.isEmpty) {
      return const Err<CueGlossTokenSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'CueGlossTokenSnapshot.tokenIndices must not be empty',
        ),
      );
    }
    final sortedIndices = List<int>.from(tokenIndices)..sort();
    for (var i = 0; i < sortedIndices.length; i++) {
      if (sortedIndices[i] < 0 ||
          (i > 0 && sortedIndices[i] == sortedIndices[i - 1])) {
        return const Err<CueGlossTokenSnapshot, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message:
                'CueGlossTokenSnapshot.tokenIndices must contain unique non-negative indices',
          ),
        );
      }
    }
    if (!decision.isRevealed && coarseSense != null) {
      return const Err<CueGlossTokenSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'Masked or skipped CueGlossTokenSnapshot entries must not attach a CoarseSense',
        ),
      );
    }
    if (coarseSense != null &&
        coarseSense.glossLanguage != key.subtitleRevision.glossLanguage) {
      return Err<CueGlossTokenSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'CoarseSense.glossLanguage (${coarseSense.glossLanguage}) must match '
              'SubtitleRevision.glossLanguage (${key.subtitleRevision.glossLanguage})',
        ),
      );
    }
    switch (decision) {
      case BlindRevealDecision.skippedFiltered:
        break;
      case BlindRevealDecision.maskedMastered:
        if (familiarity != PersonalFamiliarityState.mastered) {
          return const Err<CueGlossTokenSnapshot, EchoError>(
            EchoError(
              code: EchoErrorCode.invalidInput,
              message:
                  'maskedMastered requires PersonalFamiliarityState.mastered',
            ),
          );
        }
      case BlindRevealDecision.revealedLearning:
        if (familiarity != PersonalFamiliarityState.learning) {
          return const Err<CueGlossTokenSnapshot, EchoError>(
            EchoError(
              code: EchoErrorCode.invalidInput,
              message:
                  'revealedLearning requires PersonalFamiliarityState.learning',
            ),
          );
        }
      case BlindRevealDecision.maskedByLayer0:
        if (familiarity != PersonalFamiliarityState.unknown ||
            layer0Difficulty == null) {
          return const Err<CueGlossTokenSnapshot, EchoError>(
            EchoError(
              code: EchoErrorCode.invalidInput,
              message:
                  'maskedByLayer0 requires PersonalFamiliarityState.unknown and non-null layer0Difficulty',
            ),
          );
        }
      case BlindRevealDecision.maskedUnleveled:
        if (layer0Difficulty != null) {
          return const Err<CueGlossTokenSnapshot, EchoError>(
            EchoError(
              code: EchoErrorCode.invalidInput,
              message: 'maskedUnleveled requires null layer0Difficulty',
            ),
          );
        }
      case BlindRevealDecision.revealedByLayer0:
        if (familiarity != PersonalFamiliarityState.unknown) {
          return const Err<CueGlossTokenSnapshot, EchoError>(
            EchoError(
              code: EchoErrorCode.invalidInput,
              message:
                  'revealedByLayer0 requires PersonalFamiliarityState.unknown',
            ),
          );
        }
    }
    final normalizedPos = pos?.trim().toLowerCase();
    return Ok<CueGlossTokenSnapshot, EchoError>(
      CueGlossTokenSnapshot._(
        key: key,
        surface: surface,
        lemma: lemma.trim().toLowerCase(),
        pos: (normalizedPos == null || normalizedPos.isEmpty)
            ? null
            : normalizedPos,
        tokenIndices: List<int>.unmodifiable(sortedIndices),
        decision: decision,
        familiarity: familiarity,
        layer0Difficulty: layer0Difficulty,
        coarseSense: coarseSense,
      ),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'key': key.toJson(),
        'surface': surface,
        'lemma': lemma,
        'pos': pos,
        'tokenIndices': tokenIndices,
        'decision': decision.dbValue,
        'familiarity': familiarity.dbValue,
        'layer0Difficulty': layer0Difficulty?.label,
        'coarseSense': coarseSense?.toJson(),
      };

  static Result<CueGlossTokenSnapshot, EchoError> fromJson(
    Map<String, dynamic> json,
  ) {
    final keyRaw = json['key'];
    final surface = json['surface'];
    final lemma = json['lemma'];
    final posRaw = json['pos'];
    final indicesRaw = json['tokenIndices'];
    final decisionRaw = json['decision'];
    final familiarityRaw = json['familiarity'];
    final layer0Raw = json['layer0Difficulty'];
    final senseRaw = json['coarseSense'];

    if (keyRaw is! Map<String, dynamic> ||
        surface is! String ||
        lemma is! String ||
        (posRaw != null && posRaw is! String) ||
        indicesRaw is! List ||
        decisionRaw is! String ||
        familiarityRaw is! String ||
        (layer0Raw != null && layer0Raw is! String) ||
        (senseRaw != null && senseRaw is! Map<String, dynamic>)) {
      return const Err<CueGlossTokenSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Malformed CueGlossTokenSnapshot JSON payload',
        ),
      );
    }

    final keyRes = CueGlossEntryKey.fromJson(keyRaw);
    if (keyRes.isErr) {
      return Err<CueGlossTokenSnapshot, EchoError>(keyRes.errorOrNull!);
    }

    final decision = BlindRevealDecision.tryParse(decisionRaw);
    if (decision == null) {
      return Err<CueGlossTokenSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Unknown BlindRevealDecision: "$decisionRaw"',
        ),
      );
    }

    final familiarity = PersonalFamiliarityState.tryParse(familiarityRaw);
    if (familiarity == null) {
      return Err<CueGlossTokenSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Unknown PersonalFamiliarityState: "$familiarityRaw"',
        ),
      );
    }

    ObjectiveCefrLevel? layer0;
    if (layer0Raw != null) {
      layer0 = ObjectiveCefrLevel.tryParse(layer0Raw as String);
      if (layer0 == null) {
        return Err<CueGlossTokenSnapshot, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'Unknown layer0Difficulty: "$layer0Raw"',
          ),
        );
      }
    }

    final indices = <int>[];
    for (final raw in indicesRaw) {
      if (raw is! int) {
        return const Err<CueGlossTokenSnapshot, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'tokenIndices entries must be integers',
          ),
        );
      }
      indices.add(raw);
    }

    CoarseSense? sense;
    if (senseRaw != null) {
      final senseRes = CoarseSense.fromJson(senseRaw as Map<String, dynamic>);
      if (senseRes.isErr) {
        return Err<CueGlossTokenSnapshot, EchoError>(senseRes.errorOrNull!);
      }
      sense = senseRes.valueOrNull;
    }

    return create(
      key: keyRes.valueOrNull!,
      surface: surface,
      lemma: lemma,
      pos: posRaw as String?,
      tokenIndices: indices,
      decision: decision,
      familiarity: familiarity,
      layer0Difficulty: layer0,
      coarseSense: sense,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CueGlossTokenSnapshot &&
          runtimeType == other.runtimeType &&
          key == other.key &&
          surface == other.surface &&
          lemma == other.lemma &&
          pos == other.pos &&
          _listEqual(tokenIndices, other.tokenIndices) &&
          decision == other.decision &&
          familiarity == other.familiarity &&
          layer0Difficulty == other.layer0Difficulty &&
          coarseSense == other.coarseSense;

  @override
  int get hashCode => Object.hash(
        key,
        surface,
        lemma,
        pos,
        Object.hashAll(tokenIndices),
        decision,
        familiarity,
        layer0Difficulty,
        coarseSense,
      );
}

/// Immutable per-cue snapshot shared by normal playback, fullscreen playback,
/// and single-sentence study (ADR-0009).
@immutable
final class CueGlossSnapshot {
  const CueGlossSnapshot._({
    required this.subtitleRevision,
    required this.cueId,
    required this.entries,
    required this.computedAtMs,
  });

  final SubtitleRevision subtitleRevision;
  final String cueId;
  final List<CueGlossTokenSnapshot> entries;
  final int computedAtMs;

  static Result<CueGlossSnapshot, EchoError> create({
    required SubtitleRevision subtitleRevision,
    required String cueId,
    required List<CueGlossTokenSnapshot> entries,
    required int computedAtMs,
  }) {
    final normalizedCueId = cueId.trim();
    if (normalizedCueId.isEmpty) {
      return const Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'CueGlossSnapshot.cueId must not be empty',
        ),
      );
    }

    final seenKeys = <CueGlossEntryKey>{};
    for (final entry in entries) {
      if (entry.key.subtitleRevision != subtitleRevision) {
        return const Err<CueGlossSnapshot, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message:
                'Every entry subtitleRevision must match CueGlossSnapshot.subtitleRevision',
          ),
        );
      }
      if (entry.key.cueId != normalizedCueId) {
        return const Err<CueGlossSnapshot, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'Every entry cueId must match CueGlossSnapshot.cueId',
          ),
        );
      }
      if (!seenKeys.add(entry.key)) {
        return Err<CueGlossSnapshot, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'Duplicate CueGlossEntryKey in cue "$normalizedCueId": '
                'occ=${entry.key.occurrenceIndex}, span=[${entry.key.utf16Span.start},${entry.key.utf16Span.end})',
          ),
        );
      }
    }

    return Ok<CueGlossSnapshot, EchoError>(
      CueGlossSnapshot._(
        subtitleRevision: subtitleRevision,
        cueId: normalizedCueId,
        entries: List<CueGlossTokenSnapshot>.unmodifiable(entries),
        computedAtMs: computedAtMs,
      ),
    );
  }

  /// Looks up the exact entry at `(occurrenceIndex, utf16Span)`.
  CueGlossTokenSnapshot? entryAt({
    required int occurrenceIndex,
    required Utf16Span utf16Span,
  }) {
    for (final entry in entries) {
      if (entry.key.occurrenceIndex == occurrenceIndex &&
          entry.key.utf16Span == utf16Span) {
        return entry;
      }
    }
    return null;
  }

  /// Returns revealed entries deduplicated by `(lemma, coarseSenseId)`.
  ///
  /// Same lemma with distinct coarse senses are preserved separately; repeated
  /// occurrences of the same sense merge; un-glossed entries fall back to lemma.
  List<CueGlossTokenSnapshot> deduplicatedStudyEntries() {
    final seen = <(String, String?)>{};
    final result = <CueGlossTokenSnapshot>[];
    for (final entry in entries) {
      if (!entry.isRevealed) continue;
      final dedupKey = (entry.lemma, entry.coarseSense?.senseId);
      if (seen.add(dedupKey)) {
        result.add(entry);
      }
    }
    return List<CueGlossTokenSnapshot>.unmodifiable(result);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'subtitleRevision': subtitleRevision.toJson(),
        'cueId': cueId,
        'entries': entries.map((e) => e.toJson()).toList(growable: false),
        'computedAtMs': computedAtMs,
      };

  static Result<CueGlossSnapshot, EchoError> fromJson(
    Map<String, dynamic> json,
  ) {
    final revRaw = json['subtitleRevision'];
    final cueId = json['cueId'];
    final entriesRaw = json['entries'];
    final computedAtMs = json['computedAtMs'];

    if (revRaw is! Map<String, dynamic> ||
        cueId is! String ||
        entriesRaw is! List ||
        computedAtMs is! int) {
      return const Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Malformed CueGlossSnapshot JSON payload',
        ),
      );
    }

    final revRes = SubtitleRevision.fromJson(revRaw);
    if (revRes.isErr) {
      return Err<CueGlossSnapshot, EchoError>(revRes.errorOrNull!);
    }

    final entries = <CueGlossTokenSnapshot>[];
    for (final item in entriesRaw) {
      if (item is! Map<String, dynamic>) {
        return const Err<CueGlossSnapshot, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'CueGlossSnapshot.entries items must be JSON objects',
          ),
        );
      }
      final parsed = CueGlossTokenSnapshot.fromJson(item);
      if (parsed.isErr) {
        return Err<CueGlossSnapshot, EchoError>(parsed.errorOrNull!);
      }
      entries.add(parsed.valueOrNull!);
    }

    return create(
      subtitleRevision: revRes.valueOrNull!,
      cueId: cueId,
      entries: entries,
      computedAtMs: computedAtMs,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CueGlossSnapshot &&
          runtimeType == other.runtimeType &&
          subtitleRevision == other.subtitleRevision &&
          cueId == other.cueId &&
          computedAtMs == other.computedAtMs &&
          _listEqual(entries, other.entries);

  @override
  int get hashCode => Object.hash(
        subtitleRevision,
        cueId,
        computedAtMs,
        Object.hashAll(entries),
      );
}

/// Tokenized cue unit passed to `ContextGlossPort.analyzeCue`.
@immutable
final class CueTokenInput {
  const CueTokenInput._({
    required this.tokenIndex,
    required this.occurrenceIndex,
    required this.surface,
    required this.utf16Span,
    required this.lemma,
    required this.pos,
    required this.spanTokenIndices,
  });

  final int tokenIndex;
  final int occurrenceIndex;
  final String surface;
  final Utf16Span utf16Span;
  final String? lemma;
  final String? pos;
  final List<int> spanTokenIndices;

  static Result<CueTokenInput, EchoError> create({
    required int tokenIndex,
    required int occurrenceIndex,
    required String surface,
    required Utf16Span utf16Span,
    String? lemma,
    String? pos,
    List<int>? spanTokenIndices,
  }) {
    if (tokenIndex < 0 || occurrenceIndex < 0) {
      return const Err<CueTokenInput, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'CueTokenInput indices must be >= 0',
        ),
      );
    }
    final resolvedIndices = spanTokenIndices ?? <int>[tokenIndex];
    if (resolvedIndices.isEmpty || resolvedIndices.any((i) => i < 0)) {
      return const Err<CueTokenInput, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'CueTokenInput.spanTokenIndices must be non-empty non-negative',
        ),
      );
    }
    final normalizedLemma = lemma?.trim().toLowerCase();
    final normalizedPos = pos?.trim().toLowerCase();
    return Ok<CueTokenInput, EchoError>(
      CueTokenInput._(
        tokenIndex: tokenIndex,
        occurrenceIndex: occurrenceIndex,
        surface: surface,
        utf16Span: utf16Span,
        lemma: (normalizedLemma == null || normalizedLemma.isEmpty)
            ? null
            : normalizedLemma,
        pos: (normalizedPos == null || normalizedPos.isEmpty)
            ? null
            : normalizedPos,
        spanTokenIndices: List<int>.unmodifiable(resolvedIndices),
      ),
    );
  }
}

/// Request payload evaluated by `ContextGlossPort.analyzeCue`.
@immutable
final class CueGlossRequest {
  const CueGlossRequest._({
    required this.subtitleRevision,
    required this.cueId,
    required this.cueText,
    required this.userLevel,
    required this.tokens,
    required this.familiarityByLemma,
  });

  final SubtitleRevision subtitleRevision;
  final String cueId;
  final String cueText;
  final ObjectiveCefrLevel userLevel;
  final List<CueTokenInput> tokens;
  final Map<String, PersonalFamiliarityState> familiarityByLemma;

  static Result<CueGlossRequest, EchoError> create({
    required SubtitleRevision subtitleRevision,
    required String cueId,
    required String cueText,
    required ObjectiveCefrLevel userLevel,
    required List<CueTokenInput> tokens,
    Map<String, PersonalFamiliarityState> familiarityByLemma =
        const <String, PersonalFamiliarityState>{},
  }) {
    final normalizedCueId = cueId.trim();
    if (normalizedCueId.isEmpty) {
      return const Err<CueGlossRequest, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'CueGlossRequest.cueId must not be empty',
        ),
      );
    }
    for (final token in tokens) {
      if (token.utf16Span.end > cueText.length) {
        return Err<CueGlossRequest, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message:
                'CueTokenInput span [${token.utf16Span.start}, ${token.utf16Span.end}) '
                'exceeds cueText length (${cueText.length})',
          ),
        );
      }
    }
    final normalizedMap = <String, PersonalFamiliarityState>{};
    for (final entry in familiarityByLemma.entries) {
      final key = entry.key.trim().toLowerCase();
      if (key.isNotEmpty) {
        normalizedMap[key] = entry.value;
      }
    }
    return Ok<CueGlossRequest, EchoError>(
      CueGlossRequest._(
        subtitleRevision: subtitleRevision,
        cueId: normalizedCueId,
        cueText: cueText,
        userLevel: userLevel,
        tokens: List<CueTokenInput>.unmodifiable(tokens),
        familiarityByLemma:
            Map<String, PersonalFamiliarityState>.unmodifiable(normalizedMap),
      ),
    );
  }
}

/// Per-language data-driven filter lists loaded from a semantic resource pack.
///
/// Common filter code never hardcodes language-specific interjections or
/// abbreviation lists (ADR-0009).
@immutable
final class LanguageFilterPackData {
  const LanguageFilterPackData._({
    required this.studyLanguage,
    required this.filterWords,
    required this.abbreviationExclusions,
    required this.uppercaseTechnicalAcronyms,
    required this.functionPosTags,
  });

  const LanguageFilterPackData.empty(this.studyLanguage)
      : filterWords = const <String>{},
        abbreviationExclusions = const <String>{},
        uppercaseTechnicalAcronyms = const <String>{},
        functionPosTags = const <String>{};

  final StudyLibraryId studyLanguage;

  /// Lowercase interjections, fillers, and non-content words from pack data.
  final Set<String> filterWords;

  /// Lowercase colloquial/non-target abbreviations (without trailing dot).
  final Set<String> abbreviationExclusions;

  /// Case-sensitive technical acronyms (for example `'HMM'`, `'CPU'`) that must
  /// never match lowercase or title-case colloquial spellings (`'hmm'`, `'Hmm'`).
  final Set<String> uppercaseTechnicalAcronyms;

  /// Lowercase POS tags treated as non-content/function words by this pack.
  final Set<String> functionPosTags;

  factory LanguageFilterPackData.create({
    required StudyLibraryId studyLanguage,
    Iterable<String> filterWords = const <String>[],
    Iterable<String> abbreviationExclusions = const <String>[],
    Iterable<String> uppercaseTechnicalAcronyms = const <String>[],
    Iterable<String> functionPosTags = const <String>[],
  }) {
    return LanguageFilterPackData._(
      studyLanguage: studyLanguage,
      filterWords: Set<String>.unmodifiable(
        filterWords
            .map((w) => w.trim().toLowerCase())
            .where((w) => w.isNotEmpty),
      ),
      abbreviationExclusions: Set<String>.unmodifiable(
        abbreviationExclusions
            .map((w) => w.trim().toLowerCase().replaceAll(RegExp(r'\.+$'), ''))
            .where((w) => w.isNotEmpty),
      ),
      uppercaseTechnicalAcronyms: Set<String>.unmodifiable(
        uppercaseTechnicalAcronyms
            .map((w) => w.trim())
            .where((w) => w.isNotEmpty),
      ),
      functionPosTags: Set<String>.unmodifiable(
        functionPosTags
            .map((t) => t.trim().toLowerCase())
            .where((t) => t.isNotEmpty),
      ),
    );
  }

  static Result<List<String>, EchoError> _parseStringListField(
    Map<String, dynamic> json,
    String key,
  ) {
    final raw = json[key];
    if (raw is! List) {
      return Err<List<String>, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'LanguageFilterPackData.$key must be a list of strings',
        ),
      );
    }
    final result = <String>[];
    for (final item in raw) {
      if (item is! String) {
        return Err<List<String>, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'LanguageFilterPackData.$key entries must be strings',
          ),
        );
      }
      result.add(item);
    }
    return Ok<List<String>, EchoError>(result);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'studyLanguage': studyLanguage.value,
        'filterWords': filterWords.toList(growable: false)..sort(),
        'abbreviationExclusions': abbreviationExclusions.toList(growable: false)
          ..sort(),
        'uppercaseTechnicalAcronyms':
            uppercaseTechnicalAcronyms.toList(growable: false)..sort(),
        'functionPosTags': functionPosTags.toList(growable: false)..sort(),
      };

  static Result<LanguageFilterPackData, EchoError> fromJson(
    Map<String, dynamic> json, {
    StudyLibraryId? expectedStudyLanguage,
  }) {
    final langRaw = json['studyLanguage'];
    if (langRaw is! String) {
      return const Err<LanguageFilterPackData, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'LanguageFilterPackData.studyLanguage must be a string',
        ),
      );
    }
    final langRes = StudyLibraryId.parse(langRaw);
    if (langRes.isErr) {
      return Err<LanguageFilterPackData, EchoError>(langRes.errorOrNull!);
    }
    final lang = langRes.valueOrNull!;
    if (expectedStudyLanguage != null && lang != expectedStudyLanguage) {
      return Err<LanguageFilterPackData, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'LanguageFilterPackData.studyLanguage (${lang.value}) does not match expected (${expectedStudyLanguage.value})',
        ),
      );
    }

    final filterWords = _parseStringListField(json, 'filterWords');
    if (filterWords.isErr) {
      return Err<LanguageFilterPackData, EchoError>(filterWords.errorOrNull!);
    }
    final abbreviations = _parseStringListField(json, 'abbreviationExclusions');
    if (abbreviations.isErr) {
      return Err<LanguageFilterPackData, EchoError>(abbreviations.errorOrNull!);
    }
    final acronyms = _parseStringListField(json, 'uppercaseTechnicalAcronyms');
    if (acronyms.isErr) {
      return Err<LanguageFilterPackData, EchoError>(acronyms.errorOrNull!);
    }
    final functionPos = _parseStringListField(json, 'functionPosTags');
    if (functionPos.isErr) {
      return Err<LanguageFilterPackData, EchoError>(functionPos.errorOrNull!);
    }

    return Ok<LanguageFilterPackData, EchoError>(
      LanguageFilterPackData.create(
        studyLanguage: lang,
        filterWords: filterWords.valueOrNull!,
        abbreviationExclusions: abbreviations.valueOrNull!,
        uppercaseTechnicalAcronyms: acronyms.valueOrNull!,
        functionPosTags: functionPos.valueOrNull!,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LanguageFilterPackData &&
          runtimeType == other.runtimeType &&
          studyLanguage == other.studyLanguage &&
          _stringSetEqual(filterWords, other.filterWords) &&
          _stringSetEqual(
            abbreviationExclusions,
            other.abbreviationExclusions,
          ) &&
          _stringSetEqual(
            uppercaseTechnicalAcronyms,
            other.uppercaseTechnicalAcronyms,
          ) &&
          _stringSetEqual(functionPosTags, other.functionPosTags);

  @override
  int get hashCode => Object.hash(
        studyLanguage,
        Object.hashAllUnordered(filterWords),
        Object.hashAllUnordered(abbreviationExclusions),
        Object.hashAllUnordered(uppercaseTechnicalAcronyms),
        Object.hashAllUnordered(functionPosTags),
      );
}

/// Integrity metadata for an on-demand per-language semantic resource pack.
@immutable
final class LanguageResourcePackManifest {
  const LanguageResourcePackManifest._({
    required this.studyLanguage,
    required this.packId,
    required this.version,
    required this.glossLanguage,
    required this.noticeSha256,
    required this.fileSha256s,
    required this.expandedBytes,
  });

  static const int currentSchemaVersion = 1;
  static const String manifestFileName = 'manifest.json';
  static const String noticeFileName = 'NOTICE';
  static const String filterDataFileName = 'filter_data.json';
  static final RegExp _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');
  static final RegExp _win32InvalidChars = RegExp(r'[*?"<>|]');
  static final RegExp _win32ReservedNames = RegExp(
    r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])$',
    caseSensitive: false,
  );
  static const Set<String> _reservedRootNamesLower = <String>{
    manifestFileName,
    'notice',
  };

  /// Validates that [rawPath] is a safe, canonical POSIX relative path inside
  /// a semantic resource pack directory (cross-platform Windows + iOS safe:
  /// rejects traversal, backslashes, drive prefixes, Win32 reserved device
  /// names, invalid Win32 characters, trailing dots/spaces, NUL bytes, and
  /// reserved manifest/NOTICE names).
  static bool isSafeRelativePackPath(String rawPath) {
    if (rawPath.isEmpty || rawPath != rawPath.trim()) return false;
    if (rawPath.contains('\x00') ||
        rawPath.contains(r'\') ||
        rawPath.contains(':') ||
        _win32InvalidChars.hasMatch(rawPath)) {
      return false;
    }
    if (rawPath.startsWith('/') || rawPath.endsWith('/')) return false;
    final segments = rawPath.split('/');
    for (final segment in segments) {
      if (segment.isEmpty || segment == '.' || segment == '..') return false;
      if (segment.endsWith('.') || segment.endsWith(' ')) return false;
      final dotIndex = segment.indexOf('.');
      final baseName = dotIndex >= 0 ? segment.substring(0, dotIndex) : segment;
      if (_win32ReservedNames.hasMatch(baseName)) return false;
    }
    if (segments.length == 1 &&
        _reservedRootNamesLower.contains(segments.first.toLowerCase())) {
      return false;
    }
    return true;
  }

  final StudyLibraryId studyLanguage;
  final String packId;
  final String version;
  final LanguageTag glossLanguage;
  final String noticeSha256;
  final Map<String, String> fileSha256s;
  final int expandedBytes;

  static Result<LanguageResourcePackManifest, EchoError> create({
    required StudyLibraryId studyLanguage,
    required String packId,
    required String version,
    required LanguageTag glossLanguage,
    required String noticeSha256,
    required Map<String, String> fileSha256s,
    required int expandedBytes,
  }) {
    final normalizedPackId = packId.trim();
    final normalizedVersion = version.trim();
    final normalizedNotice = noticeSha256.trim().toLowerCase();
    if (normalizedPackId.isEmpty || normalizedVersion.isEmpty) {
      return const Err<LanguageResourcePackManifest, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Pack manifest requires non-empty packId and version',
        ),
      );
    }
    if (!_sha256Pattern.hasMatch(normalizedNotice)) {
      return const Err<LanguageResourcePackManifest, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Pack manifest noticeSha256 must be 64-char hex SHA-256',
        ),
      );
    }
    if (expandedBytes < 0) {
      return const Err<LanguageResourcePackManifest, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Pack manifest expandedBytes must be >= 0',
        ),
      );
    }
    final normalizedFiles = <String, String>{};
    final seenLowerPaths = <String>{};
    for (final entry in fileSha256s.entries) {
      final path = entry.key;
      final sha = entry.value.trim().toLowerCase();
      if (!isSafeRelativePackPath(path)) {
        return Err<LanguageResourcePackManifest, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'Unsafe or reserved pack file path: "$path"',
          ),
        );
      }
      if (!seenLowerPaths.add(path.toLowerCase())) {
        return Err<LanguageResourcePackManifest, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'Duplicate case-folded pack file path: "$path"',
          ),
        );
      }
      if (!_sha256Pattern.hasMatch(sha)) {
        return Err<LanguageResourcePackManifest, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'Invalid file checksum entry for "$path"',
          ),
        );
      }
      normalizedFiles[path] = sha;
    }

    return Ok<LanguageResourcePackManifest, EchoError>(
      LanguageResourcePackManifest._(
        studyLanguage: studyLanguage,
        packId: normalizedPackId,
        version: normalizedVersion,
        glossLanguage: glossLanguage,
        noticeSha256: normalizedNotice,
        fileSha256s: Map<String, String>.unmodifiable(normalizedFiles),
        expandedBytes: expandedBytes,
      ),
    );
  }

  Map<String, dynamic> toJson() {
    final sortedPaths = fileSha256s.keys.toList(growable: false)..sort();
    return <String, dynamic>{
      'schemaVersion': currentSchemaVersion,
      'studyLanguage': studyLanguage.value,
      'packId': packId,
      'version': version,
      'glossLanguage': glossLanguage.canonical,
      'noticeSha256': noticeSha256,
      'fileSha256s': <String, String>{
        for (final path in sortedPaths) path: fileSha256s[path]!,
      },
      'expandedBytes': expandedBytes,
    };
  }

  static Result<LanguageResourcePackManifest, EchoError> fromJson(
    Map<String, dynamic> json,
  ) {
    final schemaVersion = json['schemaVersion'];
    if (schemaVersion is! int || schemaVersion != currentSchemaVersion) {
      return Err<LanguageResourcePackManifest, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'Unsupported or missing pack manifest schemaVersion: $schemaVersion',
        ),
      );
    }

    final studyRaw = json['studyLanguage'];
    final packId = json['packId'];
    final version = json['version'];
    final glossRaw = json['glossLanguage'];
    final noticeSha = json['noticeSha256'];
    final filesRaw = json['fileSha256s'];
    final expandedBytes = json['expandedBytes'];

    if (studyRaw is! String ||
        packId is! String ||
        version is! String ||
        glossRaw is! String ||
        noticeSha is! String ||
        filesRaw is! Map ||
        expandedBytes is! int) {
      return const Err<LanguageResourcePackManifest, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Malformed LanguageResourcePackManifest JSON payload',
        ),
      );
    }

    final studyRes = StudyLibraryId.parse(studyRaw);
    if (studyRes.isErr) {
      return Err<LanguageResourcePackManifest, EchoError>(
        studyRes.errorOrNull!,
      );
    }
    final glossRes = LanguageTag.parse(glossRaw);
    if (glossRes.isErr) {
      return Err<LanguageResourcePackManifest, EchoError>(
        glossRes.errorOrNull!,
      );
    }

    final fileSha256s = <String, String>{};
    for (final entry in filesRaw.entries) {
      if (entry.key is! String || entry.value is! String) {
        return const Err<LanguageResourcePackManifest, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message:
                'LanguageResourcePackManifest.fileSha256s must map strings to strings',
          ),
        );
      }
      fileSha256s[entry.key as String] = entry.value as String;
    }

    return create(
      studyLanguage: studyRes.valueOrNull!,
      packId: packId,
      version: version,
      glossLanguage: glossRes.valueOrNull!,
      noticeSha256: noticeSha,
      fileSha256s: fileSha256s,
      expandedBytes: expandedBytes,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LanguageResourcePackManifest &&
          runtimeType == other.runtimeType &&
          studyLanguage == other.studyLanguage &&
          packId == other.packId &&
          version == other.version &&
          glossLanguage == other.glossLanguage &&
          noticeSha256 == other.noticeSha256 &&
          expandedBytes == other.expandedBytes &&
          _stringMapEqual(fileSha256s, other.fileSha256s);

  @override
  int get hashCode => Object.hash(
        studyLanguage,
        packId,
        version,
        glossLanguage,
        noticeSha256,
        expandedBytes,
        Object.hashAllUnordered(
          fileSha256s.entries.map((e) => '${e.key}:${e.value}'),
        ),
      );
}

/// Availability status returned by `LanguageResourcePackPort.inspectPack`.
@immutable
final class LanguageResourcePackAvailability {
  const LanguageResourcePackAvailability._({
    required this.studyLanguage,
    required this.isAvailable,
    required this.version,
    required this.unavailableReason,
    required this.manifest,
  });

  factory LanguageResourcePackAvailability.available({
    required LanguageResourcePackManifest manifest,
  }) =>
      LanguageResourcePackAvailability._(
        studyLanguage: manifest.studyLanguage,
        isAvailable: true,
        version: manifest.version,
        unavailableReason: null,
        manifest: manifest,
      );

  /// Creates an available capability view backed by either a verified enhanced
  /// pack or a basic lexicon composite version fingerprint (ADR-0010).
  const LanguageResourcePackAvailability.availableWithVersion({
    required StudyLibraryId studyLanguage,
    required String version,
    LanguageResourcePackManifest? manifest,
  }) : this._(
          studyLanguage: studyLanguage,
          isAvailable: true,
          version: version,
          unavailableReason: null,
          manifest: manifest,
        );

  const LanguageResourcePackAvailability.unavailable({
    required StudyLibraryId studyLanguage,
    required ResourceUnavailableReason reason,
  }) : this._(
          studyLanguage: studyLanguage,
          isAvailable: false,
          version: null,
          unavailableReason: reason,
          manifest: null,
        );

  final StudyLibraryId studyLanguage;
  final bool isAvailable;
  final String? version;
  final ResourceUnavailableReason? unavailableReason;
  final LanguageResourcePackManifest? manifest;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LanguageResourcePackAvailability &&
          runtimeType == other.runtimeType &&
          studyLanguage == other.studyLanguage &&
          isAvailable == other.isAvailable &&
          version == other.version &&
          unavailableReason == other.unavailableReason &&
          manifest == other.manifest;

  @override
  int get hashCode => Object.hash(
        studyLanguage,
        isAvailable,
        version,
        unavailableReason,
        manifest,
      );
}

/// Lifecycle status of blind-gloss background pre-analysis exported in
/// sanitized diagnostic logs without exposing any UI switches (Ref #315).
enum BlindGlossRunStatus {
  idle('idle'),
  running('running'),
  completed('completed'),
  cancelled('cancelled'),
  failed('failed');

  const BlindGlossRunStatus(this.label);

  final String label;
}

/// Lightweight, read-only runtime counters for blind-gloss pre-analysis
/// appended to existing diagnostic log exports (zero UI toggles, Ref #315).
@immutable
final class BlindGlossDiagnosticSummary {
  const BlindGlossDiagnosticSummary({
    this.glossRevision,
    this.status = BlindGlossRunStatus.idle,
    this.hydrated = 0,
    this.recomputed = 0,
    this.failed = 0,
    this.lastErrorCode,
  });

  const BlindGlossDiagnosticSummary.idle() : this();

  /// Active or most recent gloss revision fingerprint (`activeResourcePackVersion`
  /// when present, otherwise `SubtitleRevision.canonicalKey`), or `null` when idle.
  final String? glossRevision;

  /// Current or most recent pre-analysis run status.
  final BlindGlossRunStatus status;

  /// Count of cues hydrated from persisted cache into memory for this revision.
  final int hydrated;

  /// Count of cues freshly computed (or recomputed after stale/corrupt cache)
  /// for this revision.
  final int recomputed;

  /// Count of failed pre-analysis runs or cache reads for this revision.
  final int failed;

  /// Optional error code from the most recent failure (no paths or secrets).
  final EchoErrorCode? lastErrorCode;

  /// Formats a concise structured single-line diagnostic record.
  String toDiagnosticLine() {
    final rev = (glossRevision == null || glossRevision!.trim().isEmpty)
        ? 'none'
        : glossRevision!.trim();
    final errSuffix =
        lastErrorCode == null ? '' : ' lastError=${lastErrorCode!.name}';
    return 'blind_gloss '
        'glossRevision=$rev '
        'status=${status.label} '
        'hydrated=$hydrated '
        'recomputed=$recomputed '
        'failed=$failed'
        '$errSuffix';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BlindGlossDiagnosticSummary &&
          runtimeType == other.runtimeType &&
          glossRevision == other.glossRevision &&
          status == other.status &&
          hydrated == other.hydrated &&
          recomputed == other.recomputed &&
          failed == other.failed &&
          lastErrorCode == other.lastErrorCode;

  @override
  int get hashCode => Object.hash(
        glossRevision,
        status,
        hydrated,
        recomputed,
        failed,
        lastErrorCode,
      );

  @override
  String toString() => toDiagnosticLine();
}
