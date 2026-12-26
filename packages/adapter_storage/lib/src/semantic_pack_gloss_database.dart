import 'dart:convert';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:sqlite3/sqlite3.dart';

/// Strict 25 MiB on-disk footprint ceiling for F3 Layer 0 + Tier-1 packs (#164).
const int kSemanticPackTier1MaxExpandedBytes = 25 * 1024 * 1024;

/// Canonical relative payload paths inside a v1 Layer 0 + Tier-1 semantic pack.
const String kSemanticPackGlossDbRelPath = 'gloss_db.sqlite';
const String kSemanticPackLayer0CefrjRelPath =
    'layer0/cefrj-vocabulary-profile-1.5.csv';
const String kSemanticPackLayer0OctanoveRelPath =
    'isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv';

/// Immutable Tier-1 eligible coarse sense record loaded from `gloss_db.sqlite`.
///
/// Never carries a sense-level `objectiveLevel` (enforced `NULL` in SQLite).
final class SemanticPackTier1Entry {
  const SemanticPackTier1Entry({
    required this.coarseSenseId,
    required this.lemma,
    required this.pos,
    required this.shortGloss,
    required this.synsetIds,
  });

  final String coarseSenseId;
  final String lemma;
  final String pos;
  final String shortGloss;
  final List<String> synsetIds;
}

/// Read-only snapshot loader for a verified semantic pack's `gloss_db.sqlite`.
///
/// Opens the SQLite file in [OpenMode.readOnly], verifies integrity and the
/// `objective_level IS NULL` invariant, loads strictly eligible Tier-1 rows
/// into an immutable in-memory map, and immediately disposes the native handle
/// so Windows file locks never block atomic pack upgrade or uninstall.
abstract final class SemanticPackGlossDatabase {
  static Result<Map<String, SemanticPackTier1Entry>, EchoError> loadTier1Index(
    File dbFile,
  ) {
    if (!dbFile.existsSync()) {
      return Err<Map<String, SemanticPackTier1Entry>, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: 'Missing semantic pack gloss database: ${dbFile.path}',
          cause: ResourceUnavailableReason.integrityCheckFailed,
        ),
      );
    }

    Database? db;
    try {
      db = sqlite3.open(dbFile.path, mode: OpenMode.readOnly);

      final integrity = db.select('PRAGMA integrity_check;');
      if (integrity.length != 1 || integrity.first.values.first != 'ok') {
        return const Err<Map<String, SemanticPackTier1Entry>, EchoError>(
          EchoError(
            code: EchoErrorCode.resourceUnavailable,
            message: 'Semantic pack gloss_db.sqlite failed PRAGMA integrity_check',
            cause: ResourceUnavailableReason.integrityCheckFailed,
          ),
        );
      }

      // Enforce ADR-0009 / #164 invariant: Layer 0 CEFR never writes sense-level objective_level.
      final nonNullObjective = db.select(
        'SELECT COUNT(*) AS cnt FROM coarse_senses WHERE objective_level IS NOT NULL;',
      );
      final nonNullCount = (nonNullObjective.first['cnt'] as num?)?.toInt() ?? 0;
      if (nonNullCount != 0) {
        return Err<Map<String, SemanticPackTier1Entry>, EchoError>(
          EchoError(
            code: EchoErrorCode.resourceUnavailable,
            message:
                'Semantic pack gloss_db.sqlite violated objective_level IS NULL ($nonNullCount rows)',
            cause: ResourceUnavailableReason.integrityCheckFailed,
          ),
        );
      }

      // Query strictly eligible Tier-1 rows; group by lowercase lemma and fail
      // closed if any lemma has >1 eligible row.
      final rows = db.select(
        '''
        SELECT coarse_sense_id, lemma, pos, primary_zh, synset_ids_json
        FROM coarse_senses
        WHERE show_in_ui = 1
          AND tier1_eligible = 1
          AND requires_context = 0
          AND objective_level IS NULL
        ORDER BY coarse_sense_id;
        ''',
      );

      final byLemma = <String, List<SemanticPackTier1Entry>>{};
      for (final row in rows) {
        final senseId = (row['coarse_sense_id'] as String? ?? '').trim();
        final lemma = (row['lemma'] as String? ?? '').trim().toLowerCase();
        final pos = (row['pos'] as String? ?? '').trim().toLowerCase();
        final primaryZh = (row['primary_zh'] as String? ?? '').trim();
        final synsetsRaw = row['synset_ids_json'] as String? ?? '[]';
        if (senseId.isEmpty ||
            lemma.isEmpty ||
            pos.isEmpty ||
            primaryZh.isEmpty) {
          continue;
        }
        final decodedSynsets = jsonDecode(synsetsRaw);
        if (decodedSynsets is! List) {
          return Err<Map<String, SemanticPackTier1Entry>, EchoError>(
            EchoError(
              code: EchoErrorCode.resourceUnavailable,
              message:
                  'Corrupt synset_ids_json in gloss_db.sqlite for "$senseId"',
              cause: ResourceUnavailableReason.integrityCheckFailed,
            ),
          );
        }
        final synsetIds = List<String>.unmodifiable(
          decodedSynsets
              .whereType<String>()
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty),
        );
        byLemma.putIfAbsent(lemma, () => <SemanticPackTier1Entry>[]).add(
              SemanticPackTier1Entry(
                coarseSenseId: senseId,
                lemma: lemma,
                pos: pos,
                shortGloss: primaryZh,
                synsetIds: synsetIds,
              ),
            );
      }

      final uniqueIndex = <String, SemanticPackTier1Entry>{};
      for (final entry in byLemma.entries) {
        if (entry.value.length == 1) {
          uniqueIndex[entry.key] = entry.value.single;
        }
      }
      return Ok<Map<String, SemanticPackTier1Entry>, EchoError>(
        Map<String, SemanticPackTier1Entry>.unmodifiable(uniqueIndex),
      );
    } catch (e) {
      return Err<Map<String, SemanticPackTier1Entry>, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: 'Failed reading semantic pack gloss_db.sqlite: $e',
          cause: ResourceUnavailableReason.integrityCheckFailed,
        ),
      );
    } finally {
      db?.close();
    }
  }
}
