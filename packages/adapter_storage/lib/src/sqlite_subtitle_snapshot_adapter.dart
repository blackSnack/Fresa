import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_subtitle/engine_subtitle.dart';

import 'database_connection_pool.dart';
import 'sqlite_asset_ledger_helpers.dart';
import 'sqlite_error_mapper.dart';

/// Concrete [SubtitleSnapshotPort] backed by per-library SQLite/WAL tables
/// (`subtitle_bindings`, `subtitle_payloads`, `subtitle_patches`, and
/// `subtitle_fts`) without ever reading or writing `app_settings` or
/// `library_settings` (ADR-0007, ADR-0008, #153).
final class SqliteSubtitleSnapshotAdapter implements SubtitleSnapshotPort {
  SqliteSubtitleSnapshotAdapter({required this.pool});

  final StorageDatabasePool pool;

  @override
  Future<Result<EffectiveSubtitleSnapshot, EchoError>> loadEffectiveSnapshot(
    StudyLibraryId libraryId,
    String mediaId, {
    String cefrLevel = 'B1',
  }) async {
    try {
      final snapshot = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => loadSnapshotInTx(
          db,
          libraryId,
          mediaId,
          cefrLevel: cefrLevel,
        ),
      );
      return Ok<EffectiveSubtitleSnapshot, EchoError>(snapshot);
    } catch (e) {
      return Err<EffectiveSubtitleSnapshot, EchoError>(
        mapStorageError(e, fallbackMessage: '加载有效字幕快照失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> saveCuePatch(
    StudyLibraryId libraryId, {
    required String bindingId,
    required int cueIndex,
    int? startMs,
    int? endMs,
    String? editedText,
    String? editedTrans,
  }) async {
    try {
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final binding = await (db.select(db.studySubtitleBindings)
                ..where((t) => t.id.equals(bindingId)))
              .getSingleOrNull();
          if (binding == null) {
            throw const EchoError(
              code: EchoErrorCode.invalidInput,
              message: '字幕绑定不存在',
            );
          }

          final rawCues = await _loadCuePayload(db, binding.fileBlobHash);
          ParsedSubtitleCue? rawCue;
          for (final cue in rawCues) {
            if (cue.index == cueIndex) {
              rawCue = cue;
              break;
            }
          }

          final existing = await (db.select(db.studySubtitlePatches)
                ..where(
                  (t) =>
                      t.bindingId.equals(bindingId) &
                      t.cueIndex.equals(cueIndex),
                ))
              .getSingleOrNull();

          final hasTimeUpdate = startMs != null || endMs != null;
          final validation = validateCuePatchInput(
            cueIndex: cueIndex,
            startMs: hasTimeUpdate ? (startMs ?? existing?.startMs) : startMs,
            endMs: hasTimeUpdate ? (endMs ?? existing?.endMs) : endMs,
            rawCue: rawCue,
            requireRawCue: true,
          );
          if (validation.isErr) {
            throw validation.errorOrNull!;
          }

          final now = DateTime.now().toUtc().millisecondsSinceEpoch;
          if (existing != null) {
            await (db.update(db.studySubtitlePatches)
                  ..where((t) => t.id.equals(existing.id)))
                .write(
              StudySubtitlePatchesCompanion(
                startMs:
                    startMs != null ? Value(startMs) : const Value.absent(),
                endMs: endMs != null ? Value(endMs) : const Value.absent(),
                editedText: editedText != null
                    ? Value(editedText)
                    : const Value.absent(),
                editedTrans: editedTrans != null
                    ? Value(editedTrans)
                    : const Value.absent(),
                updatedAt: Value(now),
              ),
            );
          } else {
            await db.into(db.studySubtitlePatches).insert(
                  StudySubtitlePatchesCompanion.insert(
                    id: UuidV7.generate(),
                    bindingId: bindingId,
                    cueIndex: cueIndex,
                    startMs: Value(startMs),
                    endMs: Value(endMs),
                    editedText: Value(editedText),
                    editedTrans: Value(editedTrans),
                    updatedAt: now,
                  ),
                );
          }

          final snapshot = await loadSnapshotInTx(
            db,
            libraryId,
            binding.mediaId,
          );
          await _replaceSubtitleFtsTx(db, binding.mediaId, snapshot);
        }),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '保存字幕补丁失败'),
      );
    }
  }

  /// Loads the canonical 5-step [EffectiveSubtitleSnapshot] inside an active
  /// transaction on [db] so other `adapter_storage` writes (such as D24
  /// `cue_gloss_cache` verification) can reuse the exact same logic atomically.
  static Future<EffectiveSubtitleSnapshot> loadSnapshotInTx(
    StudyLibraryDatabase db,
    StudyLibraryId libraryId,
    String mediaId, {
    String cefrLevel = 'B1',
  }) async {
    final bindings = await (db.select(db.studySubtitleBindings)
          ..where((t) => t.mediaId.equals(mediaId)))
        .get();

    StudySubtitleBindingRow? primary;
    StudySubtitleBindingRow? secondary;
    for (final binding in bindings) {
      if (binding.slot == SubtitleSlot.primaryTarget.dbValue) {
        primary = binding;
      } else if (binding.slot == SubtitleSlot.secondaryNative.dbValue) {
        secondary = binding;
      }
    }

    final primaryData = await _loadRawTrackData(db, primary);
    final secondaryData = await _loadRawTrackData(db, secondary);

    return buildEffectiveSubtitleSnapshot(
      libraryId: libraryId,
      mediaId: mediaId,
      cefrLevel: cefrLevel,
      primary: primaryData,
      secondary: secondaryData,
    );
  }

  static Future<RawSubtitleTrackData?> _loadRawTrackData(
    StudyLibraryDatabase db,
    StudySubtitleBindingRow? binding,
  ) async {
    if (binding == null) return null;
    final rawCues = await _loadCuePayload(db, binding.fileBlobHash);
    final timelineMap = _parseTimelineMapJson(binding.timelineMapJson);
    final patchRows = await (db.select(db.studySubtitlePatches)
          ..where((t) => t.bindingId.equals(binding.id))
          ..orderBy([(t) => OrderingTerm.asc(t.cueIndex)]))
        .get();

    final patches = patchRows
        .map(
          (row) => SubtitleCuePatchRecord(
            cueIndex: row.cueIndex,
            startMs: row.startMs,
            endMs: row.endMs,
            editedText: row.editedText,
            editedTrans: row.editedTrans,
          ),
        )
        .toList(growable: false);

    final languageCode =
        binding.languageCode.trim().isEmpty ? 'und' : binding.languageCode;

    return RawSubtitleTrackData(
      bindingId: binding.id,
      languageCode: languageCode,
      originType: binding.originType,
      offsetMs: binding.offsetMs,
      timelineMap: timelineMap,
      rawCues: rawCues,
      patches: patches,
    );
  }

  static Future<List<ParsedSubtitleCue>> _loadCuePayload(
    StudyLibraryDatabase db,
    String? rawSha256,
  ) async {
    final normalizedSha = AssetLedgerTx.normalizeSha(rawSha256);
    if (normalizedSha == null) {
      return const <ParsedSubtitleCue>[];
    }
    final payloadRow = await (db.select(db.studySubtitlePayloads)
          ..where((t) => t.sha256.equals(normalizedSha)))
        .getSingleOrNull();
    if (payloadRow == null) {
      return const <ParsedSubtitleCue>[];
    }
    return _parseCuePayloadJson(payloadRow.payloadJson);
  }

  static List<ParsedSubtitleCue> _parseCuePayloadJson(String raw) {
    if (raw.trim().isEmpty) {
      throw const EchoError(
        code: EchoErrorCode.storageError,
        message: '字幕载荷 JSON 为空',
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (e) {
      throw EchoError(
        code: EchoErrorCode.storageError,
        message: '字幕载荷 JSON 损坏',
        cause: e,
      );
    }

    final List<dynamic> items;
    if (decoded is List<dynamic>) {
      items = decoded;
    } else if (decoded is Map<String, dynamic>) {
      final rawCues = decoded['cues'];
      if (rawCues is! List<dynamic>) {
        throw const EchoError(
          code: EchoErrorCode.storageError,
          message: '字幕载荷 JSON 缺少有效的 cues 数组',
        );
      }
      items = rawCues;
    } else {
      throw const EchoError(
        code: EchoErrorCode.storageError,
        message: '字幕载荷 JSON 结构无效',
      );
    }

    final cues = <ParsedSubtitleCue>[];
    for (final item in items) {
      if (item is! Map<String, dynamic>) {
        throw const EchoError(
          code: EchoErrorCode.storageError,
          message: '字幕载荷条目必须是 JSON 对象',
        );
      }
      try {
        cues.add(ParsedSubtitleCue.fromJson(item));
      } catch (e) {
        throw EchoError(
          code: EchoErrorCode.storageError,
          message: '字幕载荷条目字段无效',
          cause: e,
        );
      }
    }
    return cues;
  }

  static SubtitleTimelineMap? _parseTimelineMapJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (e) {
      throw EchoError(
        code: EchoErrorCode.storageError,
        message: '字幕时间轴映射 JSON 损坏',
        cause: e,
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const EchoError(
        code: EchoErrorCode.storageError,
        message: '字幕时间轴映射 JSON 结构无效',
      );
    }
    final rawScale = decoded['scale'];
    if (rawScale != null && (rawScale is! num || !rawScale.isFinite)) {
      throw const EchoError(
        code: EchoErrorCode.storageError,
        message: '字幕时间轴映射 scale 字段无效',
      );
    }
    final rawSegs = decoded['segments'];
    if (rawSegs is! List<dynamic>) {
      throw const EchoError(
        code: EchoErrorCode.storageError,
        message: '字幕时间轴映射缺少有效的 segments 数组',
      );
    }
    for (final item in rawSegs) {
      if (item is! Map<String, dynamic>) {
        throw const EchoError(
          code: EchoErrorCode.storageError,
          message: '字幕时间轴映射片段必须是 JSON 对象',
        );
      }
      final start = item['startCueIndex'];
      final end = item['endCueIndex'];
      final offset = item['offsetMs'];
      if ((start != null && start is! num) ||
          (end != null && end is! num) ||
          (offset != null && offset is! num)) {
        throw const EchoError(
          code: EchoErrorCode.storageError,
          message: '字幕时间轴映射片段字段无效',
        );
      }
    }
    final map = SubtitleTimelineMap.fromJson(decoded);
    return map.segments.isEmpty ? null : map;
  }

  Future<void> _replaceSubtitleFtsTx(
    StudyLibraryDatabase db,
    String mediaId,
    EffectiveSubtitleSnapshot snapshot,
  ) async {
    final rawLang = snapshot.isSecondaryOnly
        ? snapshot.secondaryLanguageCode?.trim() ?? ''
        : snapshot.primaryLanguageCode?.trim() ?? '';
    final languageCode = rawLang.isEmpty ? 'und' : rawLang;
    await db.customStatement(
      'DELETE FROM subtitle_fts WHERE media_id = ?;',
      <Object?>[mediaId],
    );
    for (final cue in snapshot.alignedCues) {
      await db.customInsert(
        'INSERT INTO subtitle_fts(media_id, cue_index, language_code, cue_text, cue_trans) '
        'VALUES (?, ?, ?, ?, ?);',
        variables: <Variable<Object>>[
          Variable.withString(mediaId),
          Variable.withInt(cue.index),
          Variable.withString(languageCode),
          Variable.withString(cue.text),
          Variable.withString(cue.translation),
        ],
      );
    }
  }
}
