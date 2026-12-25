import 'package:core_database/core_database.dart';
import 'package:drift/drift.dart';

/// DML write operations on legacy [EchoDatabase] confined exclusively to
/// `adapter_storage` (ADR-0007 Rule #6: Table Write Ownership).
extension EchoDatabaseWriteOps on EchoDatabase {
  /// Indexes a batch of subtitle cues into `subtitle_fts` inside a transaction.
  Future<void> insertSubtitleFtsCues(List<SubtitleFtsEntry> entries) async {
    if (entries.isEmpty) return;
    await transaction(() async {
      for (final entry in entries) {
        await customInsert(
          'INSERT INTO subtitle_fts(media_id, cue_index, language_code, cue_text, cue_trans) '
          'VALUES (?, ?, ?, ?, ?);',
          variables: [
            Variable.withString(entry.mediaId),
            Variable.withInt(entry.cueIndex),
            Variable.withString(entry.languageCode),
            Variable.withString(entry.cueText),
            Variable.withString(entry.cueTrans),
          ],
        );
      }
    });
  }

  /// Removes all indexed FTS5 rows belonging to [mediaId].
  Future<void> deleteSubtitleFtsForMedia(String mediaId) async {
    await customStatement(
      'DELETE FROM subtitle_fts WHERE media_id = ?;',
      [mediaId],
    );
  }

  /// Upserts a JSON-encoded setting by [key] in `app_settings`.
  Future<void> setSetting(
    String key,
    String valueJson, {
    int? updatedAtMs,
  }) async {
    final ts = updatedAtMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    await into(appSettings).insertOnConflictUpdate(
      AppSettingsCompanion.insert(
        key: key,
        valueJson: valueJson,
        updatedAt: ts,
      ),
    );
  }
}
