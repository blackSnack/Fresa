import 'package:engine_language/engine_language.dart';
import 'package:sqlite3/sqlite3.dart';

/// SQLite-backed implementation of [CoreEnDictionaryBackend] confined to
/// `adapter_storage` (ADR-0007).
final class SqliteCoreEnDictionaryBackend implements CoreEnDictionaryBackend {
  SqliteCoreEnDictionaryBackend._(this._sqlite) {
    _sqlite.execute('''
CREATE TABLE IF NOT EXISTS en_core_dict (
  lemma TEXT PRIMARY KEY NOT NULL,
  cefr TEXT NOT NULL,
  ipa_uk TEXT NOT NULL,
  ipa_us TEXT NOT NULL,
  pos TEXT NOT NULL,
  meaning_zh TEXT NOT NULL,
  meaning_en TEXT NOT NULL,
  example TEXT NOT NULL
);
''');
  }

  factory SqliteCoreEnDictionaryBackend.openFile(String filePath) =>
      SqliteCoreEnDictionaryBackend._(sqlite3.open(filePath));

  factory SqliteCoreEnDictionaryBackend.inMemory() =>
      SqliteCoreEnDictionaryBackend._(sqlite3.openInMemory());

  final Database _sqlite;

  @override
  List<DictEntry> loadAll() {
    final rows = _sqlite.select(
      'SELECT lemma, cefr, ipa_uk, ipa_us, pos, meaning_zh, meaning_en, example FROM en_core_dict;',
    );
    return rows
        .map(
          (row) => DictEntry(
            lemma: row['lemma'] as String,
            cefr: CefrLevel.parse(row['cefr'] as String),
            ipaUk: row['ipa_uk'] as String,
            ipaUs: row['ipa_us'] as String,
            pos: row['pos'] as String,
            meaningZh: row['meaning_zh'] as String,
            meaningEn: row['meaning_en'] as String,
            example: row['example'] as String,
          ),
        )
        .toList(growable: false);
  }

  @override
  void upsertAll(Iterable<DictEntry> entries) {
    final stmt = _sqlite.prepare('''
INSERT INTO en_core_dict (
  lemma, cefr, ipa_uk, ipa_us, pos, meaning_zh, meaning_en, example
) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
ON CONFLICT(lemma) DO UPDATE SET
  cefr = excluded.cefr,
  ipa_uk = excluded.ipa_uk,
  ipa_us = excluded.ipa_us,
  pos = excluded.pos,
  meaning_zh = excluded.meaning_zh,
  meaning_en = excluded.meaning_en,
  example = excluded.example;
''');
    _sqlite.execute('BEGIN TRANSACTION;');
    try {
      for (final e in entries) {
        stmt.execute(<Object?>[
          e.lemma.toLowerCase(),
          e.cefr.label,
          e.ipaUk,
          e.ipaUs,
          e.pos,
          e.meaningZh,
          e.meaningEn,
          e.example,
        ]);
      }
      _sqlite.execute('COMMIT;');
    } catch (_) {
      _sqlite.execute('ROLLBACK;');
      rethrow;
    } finally {
      stmt.close();
    }
  }

  @override
  void close() {
    _sqlite.close();
  }
}

/// Opens or initializes a persistent SQLite-backed [CoreEnDictionary] on disk.
CoreEnDictionary openCoreEnDictionaryFile(String filePath) =>
    CoreEnDictionary.withBackend(
      SqliteCoreEnDictionaryBackend.openFile(filePath),
    );
