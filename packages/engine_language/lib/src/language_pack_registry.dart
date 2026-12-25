import 'package:core_foundation/core_foundation.dart';
import 'package:meta/meta.dart';
import 'package:riverpod/riverpod.dart';

import 'language_pack.dart';

/// Immutable catalog of registered [BaseLanguagePack] definitions.
///
/// Production builds inject [LanguagePackRegistry.defaults], which wraps the
/// five canonical Stage 2.95 packs (`en`, `es`, `ja`, `zh`, `ko`). Tests may
/// construct an extended registry (e.g. adding a synthetic `fr` pack) via
/// [withPack] and override [languagePackRegistryProvider] without touching
/// player, dictation, flashcard, or UI core code.
@immutable
final class LanguagePackRegistry {
  LanguagePackRegistry(Iterable<BaseLanguagePack> packs)
      : packs = List<BaseLanguagePack>.unmodifiable(packs);

  /// Default Stage 2.95 catalog containing strictly the five base languages.
  factory LanguagePackRegistry.defaults() =>
      LanguagePackRegistry(BaseLanguagePacks.all);

  final List<BaseLanguagePack> packs;

  /// Returns a new registry with [pack] added (replacing any existing entry
  /// with the same canonical lowercase language code).
  LanguagePackRegistry withPack(BaseLanguagePack pack) {
    final code = pack.code.trim().toLowerCase().replaceAll('_', '-');
    final next = <BaseLanguagePack>[
      for (final existing in packs)
        if (existing.code.trim().toLowerCase().replaceAll('_', '-') != code)
          existing,
      pack,
    ];
    return LanguagePackRegistry(next);
  }

  /// Ordered list of canonical [StudyLibraryId]s registered in this catalog.
  List<StudyLibraryId> get libraryIds => <StudyLibraryId>[
        for (final pack in packs)
          if (StudyLibraryId.parse(pack.code).isOk)
            StudyLibraryId.parse(pack.code).valueOrNull!,
      ];

  /// Looks up a registered pack by canonical language code (exact then primary
  /// subtag). Returns `null` when unregistered — never guesses `'en'`.
  BaseLanguagePack? byCode(String? code) {
    final normalized = code?.trim().toLowerCase().replaceAll('_', '-');
    if (normalized == null || normalized.isEmpty) return null;
    for (final pack in packs) {
      if (pack.code.toLowerCase() == normalized) return pack;
    }
    final primary = normalized.split('-').first;
    for (final pack in packs) {
      if (pack.code.toLowerCase() == primary) return pack;
    }
    return null;
  }

  /// Looks up a pack by [code], falling back to [BaseLanguagePacks.en] only
  /// when no pack matches (callers rendering explicit unknown states should
  /// prefer [byCode]).
  BaseLanguagePack requireByCode(String? code) =>
      byCode(code) ?? BaseLanguagePacks.en;

  /// UI-safe summaries for all registered packs without exposing `engine_language`
  /// types to presentation widgets.
  List<LanguagePackSummary> get summaries =>
      packs.map(_toSummary).toList(growable: false);

  /// Looks up a UI-safe summary by [code], returning `null` when unregistered.
  LanguagePackSummary? summaryByCode(String? code) {
    final pack = byCode(code);
    return pack == null ? null : _toSummary(pack);
  }

  /// Looks up a UI-safe summary by [code], falling back to the first pack
  /// (`en` in default catalog) only when unregistered.
  LanguagePackSummary requireSummaryByCode(String? code) =>
      _toSummary(requireByCode(code));

  static LanguagePackSummary _toSummary(BaseLanguagePack pack) =>
      LanguagePackSummary(
        code: pack.code,
        displayNameZh: pack.displayNameZh,
        nativeName: pack.nativeName,
        levels: pack.levels
            .map(
              (l) => LanguageLevelSummary(
                cefrLevel: l.cefrLevel,
                displayLabel: l.displayLabel,
                descriptorZh: l.descriptorZh,
              ),
            )
            .toList(growable: false),
        hasSemanticSupport: pack.hasSemanticSupport,
        semanticUnavailableNoticeZh: pack.semanticUnavailableNoticeZh,
      );

  /// Chinese display name for [code] from registered packs, returning `null`
  /// when unregistered so callers never mislabel a language as `英语`.
  String? displayNameOrNull(String? code) => byCode(code)?.displayNameZh;

  /// Infers a canonical language tag strictly from filename suffix evidence
  /// across the registered packs (e.g. `Film.fr.srt` -> `'fr'` when `fr` is
  /// registered, otherwise `'und'`).
  String inferKnownLanguageTagFromFileName(String fileName) {
    final baseName = fileName.split(RegExp(r'[\\/]')).last;
    final lastDot = baseName.lastIndexOf('.');
    if (lastDot <= 0) return 'und';
    final stem = baseName.substring(0, lastDot);
    final suffixDot = stem.lastIndexOf('.');
    if (suffixDot < 0 || suffixDot + 1 >= stem.length) return 'und';
    final candidate = stem.substring(suffixDot + 1).trim();
    if (candidate.isEmpty) return 'und';
    for (final pack in packs) {
      if (pack.matchesSubtitleTag(candidate)) {
        return pack.code;
      }
    }
    return 'und';
  }
}

/// Fail-fast port placeholder for the registered language-pack catalog.
///
/// Must be overridden in `apps/echo_app` (or test `ProviderScope`s) per
/// ADR-0007 Rule #11.
final languagePackRegistryProvider = Provider<LanguagePackRegistry>(
  (ref) => requirePortOverride(
    'languagePackRegistryProvider',
    moduleName: 'engine_language',
  ),
);
