import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:sqlite3/sqlite3.dart';

/// Immutable sense record read from the standalone permissive Base English
/// Lexicon pack (`en_base_lexicon.sqlite`).
final class BaseEnLexiconSense {
  const BaseEnLexiconSense({
    required this.senseOrder,
    required this.synsetId,
    required this.pos,
    required this.meaningZh,
    required this.meaningEn,
    required this.example,
    required this.sourceId,
  });

  final int senseOrder;
  final String synsetId;
  final String pos;
  final String meaningZh;
  final String meaningEn;
  final String example;
  final String sourceId;
}

/// Immutable headword summary read from `en_base_lexicon.sqlite`.
///
/// [cefr] is strictly `null` when no authoritative reference level is present
/// (never fabricated).
final class BaseEnLexiconHeadword {
  const BaseEnLexiconHeadword({
    required this.lemma,
    required this.cefr,
    required this.pos,
    required this.ipaUk,
    required this.ipaUs,
    required this.meaningZh,
    required this.meaningEn,
    required this.example,
    required this.senseCount,
    required this.sourceId,
  });

  final String lemma;
  final CefrLevel? cefr;
  final String pos;
  final String ipaUk;
  final String ipaUs;
  final String meaningZh;
  final String meaningEn;
  final String example;
  final int senseCount;
  final String sourceId;
}

/// Read-only SQLite backend for the standalone versioned Base English Lexicon
/// pack (`en_base_lexicon.sqlite`), confined strictly to `adapter_storage`
/// (ADR-0007).
///
/// Implements [CoreEnDictionaryBackend] so existing `CoreEnDictionary` /
/// `CefrAnalyzer` consumers keep sub-millisecond cue analysis with zero new
/// duplicate abstractions, while also exposing multi-sense lookup and honest
/// nullable CEFR metadata for `DictionaryPort`.
final class SqliteBaseEnLexiconBackend implements CoreEnDictionaryBackend {
  SqliteBaseEnLexiconBackend._(
    this._sqlite, {
    required this.sourceFilePath,
    required this.isolatedOctanoveCsvPath,
    Map<String, CefrLevel> isolatedOctanoveOverlay = const <String, CefrLevel>{},
    Map<String, BaseEnLexiconHeadword>? preloadedHeadwords,
    String? cachedPackId,
    String? cachedPackVersion,
  })  : _isolatedOctanoveOverlay = isolatedOctanoveOverlay,
        _headwordCache = preloadedHeadwords,
        _cachedPackId = cachedPackId,
        _cachedPackVersion = cachedPackVersion;

  factory SqliteBaseEnLexiconBackend.openFile(
    String filePath, {
    String? isolatedOctanoveCsvPath,
  }) {
    final db = sqlite3.open(filePath, mode: OpenMode.readOnly);
    db.execute('PRAGMA busy_timeout = 3000;');
    final overlay = isolatedOctanoveCsvPath == null
        ? const <String, CefrLevel>{}
        : loadIsolatedOctanoveOverlay(isolatedOctanoveCsvPath);
    return SqliteBaseEnLexiconBackend._(
      db,
      sourceFilePath: filePath,
      isolatedOctanoveCsvPath: isolatedOctanoveCsvPath,
      isolatedOctanoveOverlay: overlay,
    );
  }

  /// Opens `en_base_lexicon.sqlite` read-only, loads `pack_meta` and all
  /// `headwords` into memory, and closes the SQLite handle immediately before
  /// returning so background Isolate workers hold zero open OS file handles on
  /// Windows (ADR-0010).
  factory SqliteBaseEnLexiconBackend.openDetachedHeadwordSnapshot(
    String filePath, {
    String? isolatedOctanoveCsvPath,
  }) {
    final live = SqliteBaseEnLexiconBackend.openFile(
      filePath,
      isolatedOctanoveCsvPath: isolatedOctanoveCsvPath,
    );
    final String loadedPackId;
    final String loadedPackVersion;
    final Map<String, BaseEnLexiconHeadword> loadedHeadwords;
    try {
      loadedPackId = live.packId;
      loadedPackVersion = live.packVersion;
      loadedHeadwords = Map<String, BaseEnLexiconHeadword>.unmodifiable(
        live.loadHeadwords(),
      );
    } finally {
      live.close();
    }
    return SqliteBaseEnLexiconBackend._(
      null,
      sourceFilePath: filePath,
      isolatedOctanoveCsvPath: isolatedOctanoveCsvPath,
      preloadedHeadwords: loadedHeadwords,
      cachedPackId: loadedPackId,
      cachedPackVersion: loadedPackVersion,
    );
  }

  final Database? _sqlite;
  final String? sourceFilePath;
  final String? isolatedOctanoveCsvPath;
  final Map<String, CefrLevel> _isolatedOctanoveOverlay;
  Map<String, BaseEnLexiconHeadword>? _headwordCache;
  final String? _cachedPackId;
  final String? _cachedPackVersion;

  /// Pack identifier recorded in `pack_meta` (empty if absent).
  String get packId => _cachedPackId ?? _meta('pack_id');

  /// Semantic version recorded in `pack_meta` (empty if absent).
  String get packVersion => _cachedPackVersion ?? _meta('version');

  String _meta(String key) {
    final db = _sqlite;
    if (db == null) return '';
    final rows = db.select(
      'SELECT value FROM pack_meta WHERE key = ? LIMIT 1;',
      <Object?>[key],
    );
    if (rows.isEmpty) return '';
    return (rows.first['value'] as String?) ?? '';
  }

  /// Loads all headwords from the permissive SQLite file into memory once.
  Map<String, BaseEnLexiconHeadword> loadHeadwords() {
    final cached = _headwordCache;
    if (cached != null) return cached;
    final db = _sqlite;
    if (db == null) return const <String, BaseEnLexiconHeadword>{};
    final rows = db.select(
      'SELECT lemma, cefr, pos, ipa_uk, ipa_us, meaning_zh, meaning_en, example, sense_count, source_id FROM headwords;',
    );
    final map = <String, BaseEnLexiconHeadword>{};
    for (final row in rows) {
      final lemma = (row['lemma'] as String).toLowerCase();
      final rawCefr = row['cefr'] as String?;
      final dbCefr =
          (rawCefr != null && rawCefr.trim().isNotEmpty)
              ? CefrLevel.parse(rawCefr)
              : null;
      final effectiveCefr = dbCefr ?? _isolatedOctanoveOverlay[lemma];
      map[lemma] = BaseEnLexiconHeadword(
        lemma: lemma,
        cefr: effectiveCefr,
        pos: (row['pos'] as String?) ?? '',
        ipaUk: (row['ipa_uk'] as String?) ?? '',
        ipaUs: (row['ipa_us'] as String?) ?? '',
        meaningZh: (row['meaning_zh'] as String?) ?? '',
        meaningEn: (row['meaning_en'] as String?) ?? '',
        example: (row['example'] as String?) ?? '',
        senseCount: (row['sense_count'] as int?) ?? 1,
        sourceId: (row['source_id'] as String?) ?? 'echo-en-base-lexicon-v1',
      );
    }
    _headwordCache = map;
    return map;
  }

  bool containsLemma(String lemma) =>
      loadHeadwords().containsKey(lemma.toLowerCase());

  BaseEnLexiconHeadword? findHeadword(String lemma) =>
      loadHeadwords()[lemma.toLowerCase()];

  /// Returns all ordered senses for [lemma] from the indexed `senses` table.
  List<BaseEnLexiconSense> lookupSenses(String lemma) {
    final db = _sqlite;
    if (db == null) return const <BaseEnLexiconSense>[];
    final key = lemma.trim().toLowerCase();
    if (key.isEmpty) return const <BaseEnLexiconSense>[];
    final rows = db.select(
      'SELECT sense_order, synset_id, pos, meaning_zh, meaning_en, example, source_id '
      'FROM senses WHERE lemma = ? ORDER BY sense_order ASC;',
      <Object?>[key],
    );
    return rows
        .map(
          (row) => BaseEnLexiconSense(
            senseOrder: (row['sense_order'] as int?) ?? 0,
            synsetId: (row['synset_id'] as String?) ?? '',
            pos: (row['pos'] as String?) ?? '',
            meaningZh: (row['meaning_zh'] as String?) ?? '',
            meaningEn: (row['meaning_en'] as String?) ?? '',
            example: (row['example'] as String?) ?? '',
            sourceId: (row['source_id'] as String?) ?? '',
          ),
        )
        .toList(growable: false);
  }

  @override
  List<DictEntry> loadAll() {
    return loadHeadwords()
        .values
        .map(
          (hw) => DictEntry(
            lemma: hw.lemma,
            // Preserve unrated status honestly via `hasAuthoritativeCefr`.
            cefr: hw.cefr ?? CefrLevel.c1,
            hasAuthoritativeCefr: hw.cefr != null,
            ipaUk: hw.ipaUk,
            ipaUs: hw.ipaUs,
            pos: hw.pos,
            meaningZh: hw.meaningZh,
            meaningEn: hw.meaningEn,
            example: hw.example,
          ),
        )
        .toList(growable: false);
  }

  @override
  void upsertAll(Iterable<DictEntry> entries) {
    // Base English lexicon pack is strictly immutable & read-only.
  }

  @override
  void close() {
    if (_sqlite != null) {
      _headwordCache = null;
      _sqlite.close();
    }
  }

  /// Optional read-only in-memory overlay loader for the physically isolated
  /// CC BY-SA 4.0 Octanove C1/C2 CSV sidecar. Never writes or merges into
  /// `en_base_lexicon.sqlite`. Degrades cleanly to an empty map if the file is
  /// missing, unreadable, malformed, or uses an unexpected header.
  static Map<String, CefrLevel> loadIsolatedOctanoveOverlay(String csvPath) {
    final file = File(csvPath);
    if (!file.existsSync()) return const <String, CefrLevel>{};
    final List<String> lines;
    try {
      lines = file.readAsLinesSync();
    } on FileSystemException {
      return const <String, CefrLevel>{};
    } on FormatException {
      return const <String, CefrLevel>{};
    }
    if (lines.length < 2) return const <String, CefrLevel>{};
    final header = lines.first.trim().toLowerCase().replaceAll('"', '');
    if (!header.startsWith('headword,') || !header.contains('cefr')) {
      return const <String, CefrLevel>{};
    }
    final out = <String, CefrLevel>{};
    for (var i = 1; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;
      final parts = line.split(',');
      if (parts.length < 3) continue;
      final headword = parts[0].trim().toLowerCase().replaceAll('"', '');
      final rawLevel = parts[2].trim().toUpperCase().replaceAll('"', '');
      if (rawLevel != 'C1' && rawLevel != 'C2') continue;
      final level = rawLevel == 'C1' ? CefrLevel.c1 : CefrLevel.c2;
      for (final seg in headword.split('/')) {
        final w = seg.trim();
        if (w.isEmpty) continue;
        final existing = out[w];
        if (existing == null || level.rank < existing.rank) {
          out[w] = level;
        }
      }
    }
    return Map<String, CefrLevel>.unmodifiable(out);
  }
}

/// Opens the standalone read-only Base English Lexicon SQLite file.
SqliteBaseEnLexiconBackend openBaseEnLexiconFile(
  String filePath, {
  String? isolatedOctanoveCsvPath,
}) =>
    SqliteBaseEnLexiconBackend.openFile(
      filePath,
      isolatedOctanoveCsvPath: isolatedOctanoveCsvPath,
    );

/// Opens the standalone Base English Lexicon SQLite file in strict read-only
/// mode, loads headwords & metadata into memory, and immediately closes the
/// SQLite handle (for background Isolate workers, ADR-0010).
SqliteBaseEnLexiconBackend openBaseEnLexiconHeadwordSnapshotReadOnly(
  String filePath, {
  String? isolatedOctanoveCsvPath,
}) =>
    SqliteBaseEnLexiconBackend.openDetachedHeadwordSnapshot(
      filePath,
      isolatedOctanoveCsvPath: isolatedOctanoveCsvPath,
    );

final RegExp _glossWhitespace = RegExp(r'\s+');
final RegExp _glossEdgePunct = RegExp(
  r'''^[\s。；;，,、.!?！？:：'"“”‘’]+|[\s。；;，,、.!?！？:：'"“”‘’]+$''',
);

String _normalizeGlossTerm(String raw) {
  final stripped = raw.trim().replaceAll(_glossEdgePunct, '');
  if (stripped.isEmpty) return '';
  return stripped.replaceAll(_glossWhitespace, ' ').toLowerCase();
}

List<String> _splitTopLevelGlossTerms(String raw) {
  final terms = <String>[];
  final buf = StringBuffer();
  var parenDepth = 0;
  for (final rune in raw.runes) {
    final ch = String.fromCharCode(rune);
    if (ch == '(' || ch == '（') {
      parenDepth++;
      buf.write(ch);
      continue;
    }
    if ((ch == ')' || ch == '）') && parenDepth > 0) {
      parenDepth--;
      buf.write(ch);
      continue;
    }
    if (parenDepth == 0 &&
        (ch == '；' || ch == ';' || ch == '，' || ch == ',' || ch == '、')) {
      final token = buf.toString().trim();
      if (token.isNotEmpty) terms.add(token);
      buf.clear();
      continue;
    }
    buf.write(ch);
  }
  final tail = buf.toString().trim();
  if (tail.isNotEmpty) terms.add(tail);
  return terms;
}

/// Normalizes and deduplicates ordered dictionary gloss strings while
/// preserving first-sense order, genuinely distinct meanings, and verbatim
/// formatting for non-overlapping senses.
List<String> dedupeDictionaryMeanings(Iterable<String> rawMeanings) {
  final result = <String>[];
  final seenTerms = <String>{};

  for (final raw in rawMeanings) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;

    final rawTerms = _splitTopLevelGlossTerms(trimmed);
    if (rawTerms.isEmpty) continue;

    final novelTerms = <String>[];
    var removedAny = false;
    var hasValidTerm = false;

    for (final term in rawTerms) {
      final key = _normalizeGlossTerm(term);
      if (key.isEmpty) {
        removedAny = true;
        continue;
      }
      hasValidTerm = true;
      if (seenTerms.add(key)) {
        novelTerms.add(term);
      } else {
        removedAny = true;
      }
    }

    if (!hasValidTerm || novelTerms.isEmpty) continue;
    result.add(removedAny ? novelTerms.join('；') : trimmed);
  }

  return result;
}

/// `adapter_storage`-owned implementation of [DictionaryPort] backed by the
/// standalone permissive Base English Lexicon pack (`en_base_lexicon.sqlite`).
///
/// Placed inside `adapter_storage` so `apps/echo_app/lib/src/adapters/` never
/// imports another `adapter_*` package (AGENTS.md §2.1, ADR-0007, ADR-0009).
final class BaseEnLexiconPortAdapter implements DictionaryPort {
  BaseEnLexiconPortAdapter(this._lexicon)
      : _lemmatizer = EnglishLemmatizer(hasHeadword: _lexicon.containsLemma);

  static final RegExp _edgePunct = RegExp(r'^[^\w\x27]+|[^\w\x27]+$');

  final SqliteBaseEnLexiconBackend _lexicon;
  final EnglishLemmatizer _lemmatizer;

  static String _normalizeSurface(String raw) {
    var clean = raw.trim().toLowerCase().replaceAll(_edgePunct, '');
    if (clean.endsWith("'s") && clean.length > 2) {
      clean = clean.substring(0, clean.length - 2);
    }
    return clean;
  }

  @override
  Result<String, EchoError> normalizeLemma({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
  }) {
    if (studyLanguage != StudyLibraryId.en) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前学习语种 "${studyLanguage.value}" 离线词典暂不可用',
          cause: ResourceUnavailableReason.packMissing,
        ),
      );
    }
    final normalized = _normalizeSurface(surfaceWord);
    if (normalized.isEmpty) return const Ok<String, EchoError>('');
    return Ok<String, EchoError>(_lemmatizer.lemmatize(normalized));
  }

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) async {
    if (studyLanguage != StudyLibraryId.en) {
      return Err<DictionaryEntryDetail?, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前学习语种 "${studyLanguage.value}" 离线词典暂不可用',
          cause: ResourceUnavailableReason.packMissing,
        ),
      );
    }
    final normalized = _normalizeSurface(surfaceWord);
    if (normalized.isEmpty) {
      return const Ok<DictionaryEntryDetail?, EchoError>(null);
    }
    final direct = _lexicon.findHeadword(normalized);
    final lemma = direct != null ? normalized : _lemmatizer.lemmatize(normalized);
    final headword = direct ?? _lexicon.findHeadword(lemma);
    if (headword == null) {
      return const Ok<DictionaryEntryDetail?, EchoError>(null);
    }

    final senses = _lexicon.lookupSenses(headword.lemma);
    final meanings = dedupeDictionaryMeanings(<String>[
      headword.meaningZh,
      for (final s in senses) s.meaningZh,
    ]);

    final examples = <String>[];
    final seenExamples = <String>{};
    final primaryEx = headword.example.trim();
    if (primaryEx.isNotEmpty && seenExamples.add(primaryEx)) {
      examples.add(primaryEx);
    }
    for (final s in senses) {
      final ex = s.example.trim();
      if (ex.isNotEmpty && seenExamples.add(ex)) {
        examples.add(ex);
      }
    }

    return Ok<DictionaryEntryDetail?, EchoError>(
      DictionaryEntryDetail(
        lemma: headword.lemma,
        pos: headword.pos,
        ipaUk: headword.ipaUk,
        ipaUs: headword.ipaUs,
        meanings: meanings,
        examples: examples,
        sourceId: _lexicon.packId.isNotEmpty
            ? _lexicon.packId
            : 'echo-en-base-lexicon-v1',
        cefrLevel: headword.cefr,
        meaningEn: headword.meaningEn,
      ),
    );
  }
}
