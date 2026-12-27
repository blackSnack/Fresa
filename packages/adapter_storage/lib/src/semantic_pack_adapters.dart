import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/context_gloss_ports.dart';
import 'package:path/path.dart' as p;

import 'semantic_pack_gloss_database.dart';
import 'semantic_resource_pack_manager.dart';

const Map<String, String> _kLayer0PosMap = <String, String>{
  'noun': 'n',
  'n': 'n',
  'verb': 'v',
  'v': 'v',
  'be-verb': 'v',
  'do-verb': 'v',
  'have-verb': 'v',
  'vern': 'v', // Known upstream typo in Octanove CSV
  'adjective': 'a',
  'adj': 'a',
  'a': 'a',
  'adverb': 'r',
  'adv': 'r',
  'r': 'r',
  'determiner': 'func',
  'pronoun': 'func',
  'preposition': 'func',
  'conjunction': 'func',
  'modal auxiliary': 'func',
  'infinitive-to': 'func',
  'interjection': 'func',
  'number': 'func',
  'func': 'func',
};

String? _normalizePackPos(String raw) =>
    _kLayer0PosMap[raw.trim().toLowerCase()];

Future<Result<LanguageResourcePackManifest, EchoError>> _inspectVerifiedManifest(
  SemanticResourcePackManager packManager,
  StudyLibraryId studyLanguage,
  String tierLabel,
) async {
  final availRes = await packManager.inspectPack(studyLanguage);
  if (availRes.isErr) {
    return Err<LanguageResourcePackManifest, EchoError>(availRes.errorOrNull!);
  }
  final avail = availRes.valueOrNull!;
  if (!avail.isAvailable || avail.manifest == null) {
    final reason =
        avail.unavailableReason ?? ResourceUnavailableReason.packMissing;
    return Err<LanguageResourcePackManifest, EchoError>(
      EchoError(
        code: EchoErrorCode.resourceUnavailable,
        message:
            '$tierLabel pack unavailable for "${studyLanguage.value}": ${reason.dbValue}',
        cause: reason,
      ),
    );
  }
  return Ok<LanguageResourcePackManifest, EchoError>(avail.manifest!);
}

final class _CachedLayer0Table {
  const _CachedLayer0Table({
    required this.cacheKey,
    required this.entries,
    required this.byLemmaLowest,
  });

  final String cacheKey;
  final Map<(String lemma, String pos), LemmaDifficultyEntry> entries;
  final Map<String, LemmaDifficultyEntry> byLemmaLowest;
}

final class _CachedTier1Index {
  const _CachedTier1Index({
    required this.cacheKey,
    required this.glossLanguage,
    required this.entriesByLemma,
  });

  final String cacheKey;
  final LanguageTag glossLanguage;
  final Map<String, SemanticPackTier1Entry> entriesByLemma;
}

/// Concrete [LemmaDifficultyPort] reading Layer 0 CEFR-J A1-B2 and physically
/// isolated Octanove C1-C2 CSV files from a verified semantic resource pack
/// managed by [SemanticResourcePackManager] (ADR-0007, ADR-0009, #164, #172).
///
/// Never writes sense-level `objectiveLevel` or `PersonalFamiliarity.mastered`,
/// and never falls back to legacy dictionaries when the pack is missing,
/// tampered, or uninstalled.
final class SemanticPackLayer0DifficultyAdapter
    implements LemmaDifficultyPort, LemmaBaselineDifficultyPort {
  SemanticPackLayer0DifficultyAdapter({
    required this.packManager,
  });

  final SemanticResourcePackManager packManager;
  final Map<StudyLibraryId, _CachedLayer0Table> _cache =
      <StudyLibraryId, _CachedLayer0Table>{};

  @override
  Future<Result<LemmaDifficultyEntry?, EchoError>> lookupDifficulty({
    required StudyLibraryId studyLanguage,
    required String lemma,
    required String pos,
  }) async {
    final tableRes = await _loadVerifiedTable(studyLanguage);
    if (tableRes.isErr) {
      return Err<LemmaDifficultyEntry?, EchoError>(tableRes.errorOrNull!);
    }
    final normalizedLemma = lemma.trim().toLowerCase();
    final normalizedPos = _normalizePackPos(pos);
    if (normalizedLemma.isEmpty || normalizedPos == null) {
      return const Ok<LemmaDifficultyEntry?, EchoError>(null);
    }
    return Ok<LemmaDifficultyEntry?, EchoError>(
      tableRes.valueOrNull!.entries[(normalizedLemma, normalizedPos)],
    );
  }

  @override
  Future<Result<LemmaDifficultyEntry?, EchoError>> lookupLemmaDifficulty({
    required StudyLibraryId studyLanguage,
    required String lemma,
  }) async {
    final tableRes = await _loadVerifiedTable(studyLanguage);
    if (tableRes.isErr) {
      return Err<LemmaDifficultyEntry?, EchoError>(tableRes.errorOrNull!);
    }
    final normalizedLemma = lemma.trim().toLowerCase();
    if (normalizedLemma.isEmpty) {
      return const Ok<LemmaDifficultyEntry?, EchoError>(null);
    }
    return Ok<LemmaDifficultyEntry?, EchoError>(
      tableRes.valueOrNull!.byLemmaLowest[normalizedLemma],
    );
  }

  Future<Result<_CachedLayer0Table, EchoError>> _loadVerifiedTable(
    StudyLibraryId studyLanguage,
  ) async {
    final manifestRes = await _inspectVerifiedManifest(
      packManager,
      studyLanguage,
      'Layer 0',
    );
    if (manifestRes.isErr) {
      _cache.remove(studyLanguage);
      return Err<_CachedLayer0Table, EchoError>(manifestRes.errorOrNull!);
    }
    final manifest = manifestRes.valueOrNull!;
    final cefrjSha = manifest.fileSha256s[kSemanticPackLayer0CefrjRelPath];
    final octanoveSha =
        manifest.fileSha256s[kSemanticPackLayer0OctanoveRelPath];
    if (cefrjSha == null || octanoveSha == null) {
      _cache.remove(studyLanguage);
      return Err<_CachedLayer0Table, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message:
              'Semantic pack "${manifest.packId}@${manifest.version}" is missing required Layer 0 CSV declarations',
          cause: ResourceUnavailableReason.tierUnavailable,
        ),
      );
    }

    final cacheKey = '${manifest.version}|$cefrjSha|$octanoveSha';
    final cached = _cache[studyLanguage];
    if (cached != null && cached.cacheKey == cacheKey) {
      return Ok<_CachedLayer0Table, EchoError>(cached);
    }

    final packDir = packManager.packDirFor(studyLanguage);
    final cefrjFile = File(
      p.joinAll(<String>[
        packDir.path,
        ...kSemanticPackLayer0CefrjRelPath.split('/'),
      ]),
    );
    final octanoveFile = File(
      p.joinAll(<String>[
        packDir.path,
        ...kSemanticPackLayer0OctanoveRelPath.split('/'),
      ]),
    );

    final entries = <(String, String), LemmaDifficultyEntry>{};
    final cefrjErr = await _parseLayer0Csv(
      file: cefrjFile,
      sourceId: 'cefrj-1.5',
      out: entries,
    );
    if (cefrjErr != null) {
      return Err<_CachedLayer0Table, EchoError>(cefrjErr);
    }
    final octanoveErr = await _parseLayer0Csv(
      file: octanoveFile,
      sourceId: 'octanove-1.0-cc-by-sa',
      out: entries,
    );
    if (octanoveErr != null) {
      return Err<_CachedLayer0Table, EchoError>(octanoveErr);
    }

    final byLemmaLowest = <String, LemmaDifficultyEntry>{};
    for (final entry in entries.values) {
      final existing = byLemmaLowest[entry.lemma];
      if (existing == null || entry.level.rank < existing.level.rank) {
        byLemmaLowest[entry.lemma] = entry;
      }
    }

    final table = _CachedLayer0Table(
      cacheKey: cacheKey,
      entries: Map<(String, String), LemmaDifficultyEntry>.unmodifiable(
        entries,
      ),
      byLemmaLowest: Map<String, LemmaDifficultyEntry>.unmodifiable(
        byLemmaLowest,
      ),
    );
    _cache[studyLanguage] = table;
    return Ok<_CachedLayer0Table, EchoError>(table);
  }

  static Future<EchoError?> _parseLayer0Csv({
    required File file,
    required String sourceId,
    required Map<(String, String), LemmaDifficultyEntry> out,
  }) async {
    try {
      final raw = await file.readAsString();
      final lines = _splitLines(raw);
      if (lines.isEmpty) {
        return EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: 'Empty Layer 0 CSV: ${file.path}',
          cause: ResourceUnavailableReason.integrityCheckFailed,
        );
      }
      final headers = _parseCsvRow(lines.first)
          .map((h) => h.trim().toLowerCase())
          .toList(growable: false);
      final headwordIdx = headers.indexOf('headword');
      final posIdx = headers.indexOf('pos');
      final cefrIdx = headers.indexOf('cefr');
      if (headwordIdx < 0 || posIdx < 0 || cefrIdx < 0) {
        return EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: 'Invalid Layer 0 CSV header in ${file.path}',
          cause: ResourceUnavailableReason.integrityCheckFailed,
        );
      }

      for (var i = 1; i < lines.length; i++) {
        final line = lines[i];
        if (line.trim().isEmpty) continue;
        final cols = _parseCsvRow(line);
        if (headwordIdx >= cols.length ||
            posIdx >= cols.length ||
            cefrIdx >= cols.length) {
          continue;
        }
        final pos = _normalizePackPos(cols[posIdx]);
        final level = ObjectiveCefrLevel.tryParse(cols[cefrIdx]);
        if (pos == null || level == null) continue;

        final headwords = cols[headwordIdx]
            .split('/')
            .map((part) => part.trim().toLowerCase())
            .where((part) => part.isNotEmpty);
        for (final hw in headwords) {
          final key = (hw, pos);
          final existing = out[key];
          if (existing == null || level.rank < existing.level.rank) {
            final entryRes = LemmaDifficultyEntry.create(
              lemma: hw,
              pos: pos,
              level: level,
              sourceId: sourceId,
            );
            if (entryRes.isOk) {
              out[key] = entryRes.valueOrNull!;
            }
          }
        }
      }
      return null;
    } catch (e) {
      return EchoError(
        code: EchoErrorCode.resourceUnavailable,
        message: 'Failed parsing Layer 0 CSV "${file.path}": $e',
        cause: ResourceUnavailableReason.integrityCheckFailed,
      );
    }
  }

  static List<String> _splitLines(String raw) {
    final cleaned = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
    return cleaned.split(RegExp(r'\r?\n'));
  }

  static List<String> _parseCsvRow(String line) {
    final fields = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < line.length && line[i + 1] == '"') {
            buf.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          buf.write(ch);
        }
      } else if (ch == '"') {
        inQuotes = true;
      } else if (ch == ',') {
        fields.add(buf.toString());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    fields.add(buf.toString());
    return fields;
  }
}

/// Concrete [ContextSenseResolverPort] reading strictly eligible Tier-1 rows
/// from a verified semantic resource pack's `gloss_db.sqlite` (ADR-0007,
/// ADR-0009, #164, #172).
///
/// Fails closed to `Ok(null)` (Tier-3 strict blanking) for any multi-sense,
/// hidden, context-required, or absent lemma. Never calls `DictionaryPort` or
/// legacy offline dictionaries.
final class SemanticPackTier1SenseResolverAdapter
    implements ContextSenseResolverPort {
  SemanticPackTier1SenseResolverAdapter({
    required this.packManager,
  });

  final SemanticResourcePackManager packManager;
  final Map<StudyLibraryId, _CachedTier1Index> _cache =
      <StudyLibraryId, _CachedTier1Index>{};

  @override
  Future<Result<CoarseSense?, EchoError>> resolveSense(
    ContextSenseQuery query, {
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) {
      return const Err<CoarseSense?, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: 'Tier-1 sense resolution cancelled',
        ),
      );
    }

    final rev = query.subtitleRevision;
    final indexRes = await _loadVerifiedIndex(rev);
    if (indexRes.isErr) {
      return Err<CoarseSense?, EchoError>(indexRes.errorOrNull!);
    }
    if (cancelToken?.isCancelled == true) {
      return const Err<CoarseSense?, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: 'Tier-1 sense resolution cancelled after load',
        ),
      );
    }

    final index = indexRes.valueOrNull!;
    final normalizedLemma = query.lemma.trim().toLowerCase();
    if (normalizedLemma.isEmpty) {
      return const Ok<CoarseSense?, EchoError>(null);
    }
    final entry = index.entriesByLemma[normalizedLemma];
    if (entry == null) {
      return const Ok<CoarseSense?, EchoError>(null);
    }
    final rawPos = query.pos?.trim();
    if (rawPos != null && rawPos.isNotEmpty) {
      final normalizedQueryPos = _normalizePackPos(rawPos);
      if (normalizedQueryPos == null || normalizedQueryPos != entry.pos) {
        return const Ok<CoarseSense?, EchoError>(null);
      }
    }

    // Never populate objectiveLevel from Layer 0; strictly null for Tier-1.
    return CoarseSense.create(
      senseId: entry.coarseSenseId,
      lemma: entry.lemma,
      pos: entry.pos,
      shortGloss: entry.shortGloss,
      glossLanguage: index.glossLanguage,
      objectiveLevel: null,
      sourceSynsetIds: entry.synsetIds,
    ).map((sense) => sense);
  }

  Future<Result<_CachedTier1Index, EchoError>> _loadVerifiedIndex(
    SubtitleRevision rev,
  ) async {
    final studyLanguage = rev.studyLanguage;
    final manifestRes = await _inspectVerifiedManifest(
      packManager,
      studyLanguage,
      'Tier-1 semantic',
    );
    if (manifestRes.isErr) {
      _cache.remove(studyLanguage);
      return Err<_CachedTier1Index, EchoError>(manifestRes.errorOrNull!);
    }
    final manifest = manifestRes.valueOrNull!;
    if (!GlossCapabilitySnapshot.matchesEnhancedPackVersion(
          rev.activeResourcePackVersion,
          manifest.version,
        ) ||
        manifest.glossLanguage != rev.glossLanguage) {
      return Err<_CachedTier1Index, EchoError>(
        EchoError(
          code: EchoErrorCode.staleTarget,
          message:
              'Installed pack (${manifest.version}/${manifest.glossLanguage}) does not match SubtitleRevision (${rev.activeResourcePackVersion}/${rev.glossLanguage})',
        ),
      );
    }

    final glossDbSha = manifest.fileSha256s[kSemanticPackGlossDbRelPath];
    if (glossDbSha == null) {
      _cache.remove(studyLanguage);
      return Err<_CachedTier1Index, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message:
              'Semantic pack "${manifest.packId}@${manifest.version}" is missing "$kSemanticPackGlossDbRelPath"',
          cause: ResourceUnavailableReason.tierUnavailable,
        ),
      );
    }

    final cacheKey = '${manifest.version}|$glossDbSha';
    final cached = _cache[studyLanguage];
    if (cached != null && cached.cacheKey == cacheKey) {
      return Ok<_CachedTier1Index, EchoError>(cached);
    }

    final dbFile = File(
      p.join(
        packManager.packDirFor(studyLanguage).path,
        kSemanticPackGlossDbRelPath,
      ),
    );
    final loaded = SemanticPackGlossDatabase.loadTier1Index(dbFile);
    if (loaded.isErr) {
      _cache.remove(studyLanguage);
      return Err<_CachedTier1Index, EchoError>(loaded.errorOrNull!);
    }

    final index = _CachedTier1Index(
      cacheKey: cacheKey,
      glossLanguage: manifest.glossLanguage,
      entriesByLemma: loaded.valueOrNull!,
    );
    _cache[studyLanguage] = index;
    return Ok<_CachedTier1Index, EchoError>(index);
  }
}

/// Wraps a [ContextGlossPort] (such as `BlindGlossPipeline`) so each
/// [analyzeCue] call executes inside [SemanticResourcePackManager.runWithVerifiedPackScope].
///
/// This guarantees one full directory scan + SHA-256 verification per cue
/// analysis job while reusing the verified snapshot across `loadFilterData`,
/// Layer 0 difficulty lookups, and Tier-1 sense resolutions for every token in
/// the cue. Replacement, uninstall, and tampering still trigger full
/// re-verification immediately on the next job or invalidation.
final class ScopedSemanticPackContextGlossPort implements ContextGlossPort {
  const ScopedSemanticPackContextGlossPort({
    required this.packManager,
    required this.delegate,
  });

  final SemanticResourcePackManager packManager;
  final ContextGlossPort delegate;

  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
  }) =>
      packManager.runWithVerifiedPackScope(
        () => delegate.analyzeCue(request, cancelToken: cancelToken),
      );
}
