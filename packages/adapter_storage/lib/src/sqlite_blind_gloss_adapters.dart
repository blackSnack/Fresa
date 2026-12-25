import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';

import 'database_connection_pool.dart';
import 'sqlite_asset_ledger_helpers.dart';
import 'sqlite_error_mapper.dart';
import 'sqlite_subtitle_snapshot_adapter.dart';

/// Concrete [PersonalFamiliarityStorePort] owning each library's
/// `personal_familiarity` table (ADR-0007, ADR-0008, ADR-0009).
final class SqlitePersonalFamiliarityAdapter
    implements PersonalFamiliarityStorePort {
  SqlitePersonalFamiliarityAdapter({required this.pool});

  final StorageDatabasePool pool;

  static Result<PersonalFamiliarityRecord, EchoError> _rowToRecord(
    StudyPersonalFamiliarityRow row,
  ) {
    final libRes = StudyLibraryId.parse(row.languageCode);
    if (libRes.isErr) {
      return Err<PersonalFamiliarityRecord, EchoError>(libRes.errorOrNull!);
    }
    final state = PersonalFamiliarityState.tryParse(row.state);
    if (state == null) {
      return Err<PersonalFamiliarityRecord, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Corrupt personal_familiarity.state: "${row.state}"',
        ),
      );
    }
    final source = FamiliaritySource.tryParse(row.source);
    if (source == null) {
      return Err<PersonalFamiliarityRecord, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Corrupt personal_familiarity.source: "${row.source}"',
        ),
      );
    }
    return PersonalFamiliarityRecord.create(
      libraryId: libRes.valueOrNull!,
      lemma: row.lemma,
      state: state,
      source: source,
      updatedAt: row.updatedAt,
    );
  }

  @override
  Future<Result<PersonalFamiliarityRecord?, EchoError>> getFamiliarity(
    StudyLibraryId libraryId,
    String lemma,
  ) async {
    final normalizedLemma = lemma.trim().toLowerCase();
    if (normalizedLemma.isEmpty) {
      return const Err<PersonalFamiliarityRecord?, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'lemma must not be empty',
        ),
      );
    }
    try {
      final row = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyPersonalFamiliarities)
              ..where(
                (t) =>
                    t.languageCode.equals(libraryId.value) &
                    t.lemma.equals(normalizedLemma),
              ))
            .getSingleOrNull(),
      );
      if (row == null) {
        return const Ok<PersonalFamiliarityRecord?, EchoError>(null);
      }
      return _rowToRecord(row);
    } catch (e) {
      return Err<PersonalFamiliarityRecord?, EchoError>(
        mapStorageError(
          e,
          fallbackMessage: '读取个人熟悉度失败',
        ),
      );
    }
  }

  @override
  Future<Result<Map<String, PersonalFamiliarityState>, EchoError>>
      getFamiliarityMap(
    StudyLibraryId libraryId,
    Iterable<String> lemmas,
  ) async {
    final normalized = lemmas
        .map((l) => l.trim().toLowerCase())
        .where((l) => l.isNotEmpty)
        .toSet();
    if (normalized.isEmpty) {
      return const Ok<Map<String, PersonalFamiliarityState>, EchoError>(
        <String, PersonalFamiliarityState>{},
      );
    }
    try {
      final rows = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyPersonalFamiliarities)
              ..where(
                (t) =>
                    t.languageCode.equals(libraryId.value) &
                    t.lemma.isIn(normalized),
              ))
            .get(),
      );
      final map = <String, PersonalFamiliarityState>{};
      for (final row in rows) {
        final state = PersonalFamiliarityState.tryParse(row.state);
        if (state == null) {
          return Err<Map<String, PersonalFamiliarityState>, EchoError>(
            EchoError(
              code: EchoErrorCode.storageError,
              message: 'Corrupt personal_familiarity.state: "${row.state}"',
            ),
          );
        }
        map[row.lemma] = state;
      }
      return Ok<Map<String, PersonalFamiliarityState>, EchoError>(
        Map<String, PersonalFamiliarityState>.unmodifiable(map),
      );
    } catch (e) {
      return Err<Map<String, PersonalFamiliarityState>, EchoError>(
        mapStorageError(
          e,
          fallbackMessage: '批量读取个人熟悉度失败',
        ),
      );
    }
  }

  @override
  Future<Result<List<PersonalFamiliarityRecord>, EchoError>> listFamiliarities(
    StudyLibraryId libraryId, {
    PersonalFamiliarityState? state,
  }) async {
    try {
      final rows = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) {
          final query = db.select(db.studyPersonalFamiliarities)
            ..where(
              (t) => state == null
                  ? t.languageCode.equals(libraryId.value)
                  : t.languageCode.equals(libraryId.value) &
                      t.state.equals(state.dbValue),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.lemma)]);
          return query.get();
        },
      );
      final records = <PersonalFamiliarityRecord>[];
      for (final row in rows) {
        final parsed = _rowToRecord(row);
        if (parsed.isErr) {
          return Err<List<PersonalFamiliarityRecord>, EchoError>(
            parsed.errorOrNull!,
          );
        }
        records.add(parsed.valueOrNull!);
      }
      return Ok<List<PersonalFamiliarityRecord>, EchoError>(
        List<PersonalFamiliarityRecord>.unmodifiable(records),
      );
    } catch (e) {
      return Err<List<PersonalFamiliarityRecord>, EchoError>(
        mapStorageError(
          e,
          fallbackMessage: '查询个人熟悉度列表失败',
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> upsertFamiliarity(
    StudyLibraryId libraryId,
    PersonalFamiliarityRecord record,
  ) async {
    if (record.libraryId != libraryId) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'PersonalFamiliarityRecord.libraryId (${record.libraryId.value}) '
              'does not match target library (${libraryId.value})',
        ),
      );
    }
    try {
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db
            .into(db.studyPersonalFamiliarities)
            .insertOnConflictUpdate(
              StudyPersonalFamiliaritiesCompanion.insert(
                languageCode: libraryId.value,
                lemma: record.lemma,
                state: record.state.dbValue,
                source: record.source.dbValue,
                updatedAt: record.updatedAt,
              ),
            ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(
          e,
          fallbackMessage: '保存个人熟悉度失败',
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> deleteFamiliarity(
    StudyLibraryId libraryId,
    String lemma,
  ) async {
    final normalizedLemma = lemma.trim().toLowerCase();
    if (normalizedLemma.isEmpty) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'lemma must not be empty',
        ),
      );
    }
    try {
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) =>
            (db.delete(db.studyPersonalFamiliarities)
                  ..where(
                    (t) =>
                        t.languageCode.equals(libraryId.value) &
                        t.lemma.equals(normalizedLemma),
                  ))
                .go(),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(
          e,
          fallbackMessage: '删除个人熟悉度失败',
        ),
      );
    }
  }
}

/// Concrete [CueGlossCachePort] owning each library's `cue_gloss_cache` table
/// (ADR-0007, ADR-0008, ADR-0009).
final class SqliteCueGlossCacheAdapter implements CueGlossCachePort {
  SqliteCueGlossCacheAdapter({required this.pool});

  final StorageDatabasePool pool;

  Result<void, EchoError>? _checkRevisionLibrary(
    StudyLibraryId libraryId,
    SubtitleRevision revision,
  ) {
    if (revision.studyLanguage != libraryId) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'SubtitleRevision studyLanguage (${revision.studyLanguage.value}) '
              'does not match target library (${libraryId.value})',
        ),
      );
    }
    return null;
  }

  @override
  Future<Result<void, EchoError>> putSnapshot(
    StudyLibraryId libraryId,
    CueGlossSnapshot snapshot, {
    MediaTaskExpectation? expectation,
    bool verifyLiveSubtitle = false,
    String subtitleCefrLevel = 'B1',
  }) async {
    final rev = snapshot.subtitleRevision;
    final libErr = _checkRevisionLibrary(libraryId, rev);
    if (libErr != null) {
      return Err<void, EchoError>(libErr.errorOrNull!);
    }
    if (expectation != null && expectation.libraryId != libraryId) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'MediaTaskExpectation.libraryId (${expectation.libraryId.value}) '
              'does not match target library (${libraryId.value})',
        ),
      );
    }
    try {
      final encoded = jsonEncode(snapshot.toJson());
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          if (expectation != null) {
            await AssetLedgerTx.verifyTaskTargetOrThrow(
              db,
              libraryId,
              expectation,
              targetMediaId: rev.mediaId,
              checkTargetMediaId: true,
            );
          }
          if (verifyLiveSubtitle) {
            final live = await SqliteSubtitleSnapshotAdapter.loadSnapshotInTx(
              db,
              libraryId,
              rev.mediaId,
              cefrLevel: subtitleCefrLevel,
            );
            if (live.isStudyAnalysisPaused) {
              throw const EchoError(
                code: EchoErrorCode.staleTarget,
                message: '主字幕语种与学习语库不匹配，拒绝写入语境快照缓存',
              );
            }
            final liveDigest = computeEffectiveSubtitleDigest(live);
            if (live.primaryBindingId != rev.primaryTrackBindingId ||
                liveDigest == null ||
                liveDigest != rev.effectiveSubtitleDigest) {
              throw const EchoError(
                code: EchoErrorCode.staleTarget,
                message: '字幕修订指纹已变更，丢弃迟到的语境快照写入',
              );
            }
          }
          await db.into(db.studyCueGlossCache).insertOnConflictUpdate(
                StudyCueGlossCacheCompanion.insert(
                  revisionKey: rev.canonicalKey,
                  cueId: snapshot.cueId,
                  studyLanguage: rev.studyLanguage.value,
                  mediaId: rev.mediaId,
                  primaryTrackBindingId: rev.primaryTrackBindingId,
                  effectiveSubtitleDigest: rev.effectiveSubtitleDigest,
                  glossLanguage: rev.glossLanguage.canonical,
                  activeResourcePackVersion:
                      Value(rev.activeResourcePackVersion),
                  snapshotJson: encoded,
                  computedAt: snapshot.computedAtMs,
                ),
              );
        }),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(
          e,
          fallbackMessage: '写入字幕语境快照缓存失败',
        ),
      );
    }
  }

  @override
  Future<Result<CueGlossSnapshot?, EchoError>> getSnapshot(
    StudyLibraryId libraryId,
    SubtitleRevision revision,
    String cueId,
  ) async {
    final libErr = _checkRevisionLibrary(libraryId, revision);
    if (libErr != null) {
      return Err<CueGlossSnapshot?, EchoError>(libErr.errorOrNull!);
    }
    final normalizedCueId = cueId.trim();
    if (normalizedCueId.isEmpty) {
      return const Err<CueGlossSnapshot?, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'cueId must not be empty',
        ),
      );
    }
    try {
      final row = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyCueGlossCache)
              ..where(
                (t) =>
                    t.revisionKey.equals(revision.canonicalKey) &
                    t.cueId.equals(normalizedCueId) &
                    t.studyLanguage.equals(libraryId.value),
              ))
            .getSingleOrNull(),
      );
      if (row == null) {
        return const Ok<CueGlossSnapshot?, EchoError>(null);
      }
      final decoded = jsonDecode(row.snapshotJson);
      if (decoded is! Map<String, dynamic>) {
        return const Err<CueGlossSnapshot?, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message: 'Corrupt cue_gloss_cache.snapshot_json payload',
          ),
        );
      }
      final snapshotRes = CueGlossSnapshot.fromJson(decoded);
      if (snapshotRes.isErr) {
        return Err<CueGlossSnapshot?, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message: 'Corrupt cue_gloss_cache snapshot schema',
            cause: snapshotRes.errorOrNull,
          ),
        );
      }
      final snapshot = snapshotRes.valueOrNull!;
      final columnsMatch = row.studyLanguage == revision.studyLanguage.value &&
          row.mediaId == revision.mediaId &&
          row.primaryTrackBindingId == revision.primaryTrackBindingId &&
          row.effectiveSubtitleDigest == revision.effectiveSubtitleDigest &&
          row.glossLanguage == revision.glossLanguage.canonical &&
          row.activeResourcePackVersion == revision.activeResourcePackVersion;
      if (!columnsMatch ||
          snapshot.subtitleRevision != revision ||
          snapshot.cueId != normalizedCueId) {
        return const Err<CueGlossSnapshot?, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message: 'cue_gloss_cache row revision/cueId mismatch',
          ),
        );
      }
      return Ok<CueGlossSnapshot?, EchoError>(snapshot);
    } catch (e) {
      return Err<CueGlossSnapshot?, EchoError>(
        mapStorageError(
          e,
          fallbackMessage: '读取字幕语境快照缓存失败',
        ),
      );
    }
  }

  static Expression<bool> _matchesExactRevision(
    $StudyCueGlossCacheTable t,
    StudyLibraryId libraryId,
    SubtitleRevision revision,
  ) =>
      t.revisionKey.equals(revision.canonicalKey) &
      t.studyLanguage.equals(libraryId.value) &
      t.mediaId.equals(revision.mediaId) &
      t.primaryTrackBindingId.equals(revision.primaryTrackBindingId) &
      t.effectiveSubtitleDigest.equals(revision.effectiveSubtitleDigest) &
      t.glossLanguage.equals(revision.glossLanguage.canonical) &
      (revision.activeResourcePackVersion == null
          ? t.activeResourcePackVersion.isNull()
          : t.activeResourcePackVersion
              .equals(revision.activeResourcePackVersion!));

  @override
  Future<Result<Set<String>, EchoError>> listCachedCueIds(
    StudyLibraryId libraryId,
    SubtitleRevision revision,
  ) async {
    final libErr = _checkRevisionLibrary(libraryId, revision);
    if (libErr != null) {
      return Err<Set<String>, EchoError>(libErr.errorOrNull!);
    }
    try {
      final cueIds = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final col = db.studyCueGlossCache.cueId;
          final rows = await (db.selectOnly(db.studyCueGlossCache)
                ..addColumns([col])
                ..where(
                  _matchesExactRevision(
                    db.studyCueGlossCache,
                    libraryId,
                    revision,
                  ),
                ))
              .get();
          final result = <String>{};
          for (final row in rows) {
            final value = row.read(col);
            if (value != null && value.isNotEmpty) {
              result.add(value);
            }
          }
          return result;
        },
      );
      return Ok<Set<String>, EchoError>(Set<String>.unmodifiable(cueIds));
    } catch (e) {
      return Err<Set<String>, EchoError>(
        mapStorageError(
          e,
          fallbackMessage: '查询已缓存字幕语境快照列表失败',
        ),
      );
    }
  }

  @override
  Future<Result<int, EchoError>> deleteByRevision(
    StudyLibraryId libraryId,
    SubtitleRevision revision,
  ) async {
    final libErr = _checkRevisionLibrary(libraryId, revision);
    if (libErr != null) {
      return Err<int, EchoError>(libErr.errorOrNull!);
    }
    try {
      final count = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.delete(db.studyCueGlossCache)
              ..where(
                (t) =>
                    t.studyLanguage.equals(libraryId.value) &
                    t.revisionKey.equals(revision.canonicalKey),
              ))
            .go(),
      );
      return Ok<int, EchoError>(count);
    } catch (e) {
      return Err<int, EchoError>(
        mapStorageError(
          e,
          fallbackMessage: '按修订清理字幕语境快照缓存失败',
        ),
      );
    }
  }

  @override
  Future<Result<int, EchoError>> deleteByMedia(
    StudyLibraryId libraryId,
    String mediaId,
  ) async {
    final normalizedMediaId = mediaId.trim();
    if (normalizedMediaId.isEmpty) {
      return const Err<int, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'mediaId must not be empty',
        ),
      );
    }
    try {
      final count = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.delete(db.studyCueGlossCache)
              ..where(
                (t) =>
                    t.studyLanguage.equals(libraryId.value) &
                    t.mediaId.equals(normalizedMediaId),
              ))
            .go(),
      );
      return Ok<int, EchoError>(count);
    } catch (e) {
      return Err<int, EchoError>(
        mapStorageError(
          e,
          fallbackMessage: '按媒体清理字幕语境快照缓存失败',
        ),
      );
    }
  }

  @override
  Future<Result<int, EchoError>> deleteByResourcePackVersion(
    StudyLibraryId libraryId,
    String? packVersion,
  ) async {
    final normalized = packVersion?.trim();
    if (packVersion != null && (normalized == null || normalized.isEmpty)) {
      return const Err<int, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'packVersion must not be blank whitespace',
        ),
      );
    }
    try {
      final count = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.delete(db.studyCueGlossCache)
              ..where(
                (t) => normalized == null
                    ? t.studyLanguage.equals(libraryId.value) &
                        t.activeResourcePackVersion.isNull()
                    : t.studyLanguage.equals(libraryId.value) &
                        t.activeResourcePackVersion.equals(normalized),
              ))
            .go(),
      );
      return Ok<int, EchoError>(count);
    } catch (e) {
      return Err<int, EchoError>(
        mapStorageError(
          e,
          fallbackMessage: '按资源包版本清理字幕语境快照缓存失败',
        ),
      );
    }
  }

  @override
  Future<Result<int, EchoError>> deleteAllForLibrary(
    StudyLibraryId libraryId,
  ) async {
    try {
      final count = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.delete(db.studyCueGlossCache)
              ..where((t) => t.studyLanguage.equals(libraryId.value)))
            .go(),
      );
      return Ok<int, EchoError>(count);
    } catch (e) {
      return Err<int, EchoError>(
        mapStorageError(
          e,
          fallbackMessage: '清空学习语库字幕语境快照缓存失败',
        ),
      );
    }
  }
}
