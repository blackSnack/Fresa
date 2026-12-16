import 'package:sqlite3/sqlite3.dart';

import 'language_models.dart';

/// Compact SQLite-backed core English dictionary (`< 10MB`) with an in-memory
/// read-through index so cue lookups stay sub-millisecond (`<< 30ms`).
final class CoreEnDictionary {
  CoreEnDictionary._(this._sqlite) {
    _ensureSchemaAndSeed();
  }

  /// Creates an isolated in-memory core dictionary database for tests and defaults.
  factory CoreEnDictionary.inMemory() =>
      CoreEnDictionary._(sqlite3.openInMemory());

  /// Opens or initializes a persistent SQLite core dictionary pack on disk.
  factory CoreEnDictionary.openFile(String filePath) =>
      CoreEnDictionary._(sqlite3.open(filePath));

  final Database _sqlite;
  final Map<String, DictEntry> _cache = <String, DictEntry>{};

  int get count => _cache.length;

  bool containsLemma(String lemma) => _cache.containsKey(lemma.toLowerCase());

  DictEntry? findExact(String lemma) => _cache[lemma.toLowerCase()];

  void upsertEntries(Iterable<DictEntry> entries) {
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
        final key = e.lemma.toLowerCase();
        stmt.execute(<Object?>[
          key,
          e.cefr.label,
          e.ipaUk,
          e.ipaUs,
          e.pos,
          e.meaningZh,
          e.meaningEn,
          e.example,
        ]);
        _cache[key] = e;
      }
      _sqlite.execute('COMMIT;');
    } catch (_) {
      _sqlite.execute('ROLLBACK;');
      rethrow;
    } finally {
      stmt.close();
    }
  }

  void dispose() {
    _sqlite.close();
  }

  void _ensureSchemaAndSeed() {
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

    final existing = _sqlite.select('SELECT COUNT(*) AS c FROM en_core_dict;');
    if ((existing.first['c'] as int) == 0) {
      upsertEntries(_seedEntries);
      return;
    }

    final rows = _sqlite.select(
      'SELECT lemma, cefr, ipa_uk, ipa_us, pos, meaning_zh, meaning_en, example FROM en_core_dict;',
    );
    for (final row in rows) {
      final entry = DictEntry(
        lemma: row['lemma'] as String,
        cefr: CefrLevel.parse(row['cefr'] as String),
        ipaUk: row['ipa_uk'] as String,
        ipaUs: row['ipa_us'] as String,
        pos: row['pos'] as String,
        meaningZh: row['meaning_zh'] as String,
        meaningEn: row['meaning_en'] as String,
        example: row['example'] as String,
      );
      _cache[entry.lemma] = entry;
    }
  }

  static const List<DictEntry> _seedEntries = <DictEntry>[
    // Function & A1–A2 high-frequency core words (including demo SRT basics)
    DictEntry(lemma: 'a', cefr: CefrLevel.a1, ipaUk: '/ə/', ipaUs: '/ə/', pos: 'art.', meaningZh: '一；一个', meaningEn: 'one single unit or item'),
    DictEntry(lemma: 'an', cefr: CefrLevel.a1, ipaUk: '/æn/', ipaUs: '/æn/', pos: 'art.', meaningZh: '一（元音前）', meaningEn: 'indefinite article before vowel'),
    DictEntry(lemma: 'the', cefr: CefrLevel.a1, ipaUk: '/ðə/', ipaUs: '/ðə/', pos: 'art.', meaningZh: '这；那（定冠词）', meaningEn: 'definite article'),
    DictEntry(lemma: 'at', cefr: CefrLevel.a1, ipaUk: '/æt/', ipaUs: '/æt/', pos: 'prep.', meaningZh: '在（某处/某时）', meaningEn: 'expressing location or time'),
    DictEntry(lemma: 'to', cefr: CefrLevel.a1, ipaUk: '/tuː/', ipaUs: '/tuː/', pos: 'prep.', meaningZh: '向；去；到', meaningEn: 'in the direction of'),
    DictEntry(lemma: 'on', cefr: CefrLevel.a1, ipaUk: '/ɒn/', ipaUs: '/ɑːn/', pos: 'prep.', meaningZh: '在…上', meaningEn: 'supported by or attached to'),
    DictEntry(lemma: 'in', cefr: CefrLevel.a1, ipaUk: '/ɪn/', ipaUs: '/ɪn/', pos: 'prep.', meaningZh: '在…里面', meaningEn: 'inside an area or period'),
    DictEntry(lemma: 'with', cefr: CefrLevel.a1, ipaUk: '/wɪð/', ipaUs: '/wɪð/', pos: 'prep.', meaningZh: '和；带着', meaningEn: 'accompanied by'),
    DictEntry(lemma: 'this', cefr: CefrLevel.a1, ipaUk: '/ðɪs/', ipaUs: '/ðɪs/', pos: 'pron.', meaningZh: '这个', meaningEn: 'referring to something close by'),
    DictEntry(lemma: 'that', cefr: CefrLevel.a1, ipaUk: '/ðæt/', ipaUs: '/ðæt/', pos: 'pron.', meaningZh: '那个', meaningEn: 'referring to something distant'),
    DictEntry(lemma: 'we', cefr: CefrLevel.a1, ipaUk: '/wiː/', ipaUs: '/wiː/', pos: 'pron.', meaningZh: '我们', meaningEn: 'speaker and at least one other'),
    DictEntry(lemma: 'us', cefr: CefrLevel.a1, ipaUk: '/ʌs/', ipaUs: '/ʌs/', pos: 'pron.', meaningZh: '我们（宾格）', meaningEn: 'object form of we'),
    DictEntry(lemma: 'our', cefr: CefrLevel.a1, ipaUk: '/ˈaʊə/', ipaUs: '/ˈaʊər/', pos: 'det.', meaningZh: '我们的', meaningEn: 'belonging to us'),
    DictEntry(lemma: 'be', cefr: CefrLevel.a1, ipaUk: '/biː/', ipaUs: '/biː/', pos: 'v.', meaningZh: '是；存在', meaningEn: 'exist or have a quality'),
    DictEntry(lemma: 'have', cefr: CefrLevel.a1, ipaUk: '/hæv/', ipaUs: '/hæv/', pos: 'v.', meaningZh: '有；持有', meaningEn: 'possess or hold'),
    DictEntry(lemma: 'do', cefr: CefrLevel.a1, ipaUk: '/duː/', ipaUs: '/duː/', pos: 'v.', meaningZh: '做；行动', meaningEn: 'perform an action'),
    DictEntry(lemma: 'can', cefr: CefrLevel.a1, ipaUk: '/kæn/', ipaUs: '/kæn/', pos: 'modal', meaningZh: '能够；可以', meaningEn: 'be able to'),
    DictEntry(lemma: 'not', cefr: CefrLevel.a1, ipaUk: '/nɒt/', ipaUs: '/nɑːt/', pos: 'adv.', meaningZh: '不；没有', meaningEn: 'used to form negatives'),
    DictEntry(lemma: 'let', cefr: CefrLevel.a1, ipaUk: '/let/', ipaUs: '/let/', pos: 'v.', meaningZh: '让；允许', meaningEn: 'allow or permit'),
    DictEntry(lemma: 'hello', cefr: CefrLevel.a1, ipaUk: '/həˈləʊ/', ipaUs: '/həˈloʊ/', pos: 'int.', meaningZh: '你好', meaningEn: 'used as a friendly greeting'),
    DictEntry(lemma: 'mr', cefr: CefrLevel.a1, ipaUk: '/ˈmɪstə/', ipaUs: '/ˈmɪstər/', pos: 'n.', meaningZh: '先生', meaningEn: 'title used before a surname'),
    DictEntry(lemma: 'look', cefr: CefrLevel.a1, ipaUk: '/lʊk/', ipaUs: '/lʊk/', pos: 'v.', meaningZh: '看；注视', meaningEn: 'direct eyes toward something'),
    DictEntry(lemma: 'take', cefr: CefrLevel.a1, ipaUk: '/teɪk/', ipaUs: '/teɪk/', pos: 'v.', meaningZh: '拿；带走', meaningEn: 'lay hold of or carry'),
    DictEntry(lemma: 'get', cefr: CefrLevel.a1, ipaUk: '/ɡet/', ipaUs: '/ɡet/', pos: 'v.', meaningZh: '获得；变成', meaningEn: 'obtain or receive'),
    DictEntry(lemma: 'new', cefr: CefrLevel.a1, ipaUk: '/njuː/', ipaUs: '/nuː/', pos: 'adj.', meaningZh: '新的', meaningEn: 'produced or discovered recently'),
    DictEntry(lemma: 'dark', cefr: CefrLevel.a1, ipaUk: '/dɑːk/', ipaUs: '/dɑːrk/', pos: 'adj.', meaningZh: '黑暗的；深色的', meaningEn: 'with little or no light'),
    DictEntry(lemma: 'tree', cefr: CefrLevel.a1, ipaUk: '/triː/', ipaUs: '/triː/', pos: 'n.', meaningZh: '树；树木', meaningEn: 'woody perennial plant'),
    DictEntry(lemma: 'good', cefr: CefrLevel.a1, ipaUk: '/ɡʊd/', ipaUs: '/ɡʊd/', pos: 'adj.', meaningZh: '好的；优秀的', meaningEn: 'to be desired or approved of'),
    DictEntry(lemma: 'bad', cefr: CefrLevel.a1, ipaUk: '/bæd/', ipaUs: '/bæd/', pos: 'adj.', meaningZh: '坏的；糟糕的', meaningEn: 'of poor quality or low standard'),
    DictEntry(lemma: 'run', cefr: CefrLevel.a1, ipaUk: '/rʌn/', ipaUs: '/rʌn/', pos: 'v.', meaningZh: '跑；运转', meaningEn: 'move at speed faster than a walk'),
    DictEntry(lemma: 'go', cefr: CefrLevel.a1, ipaUk: '/ɡəʊ/', ipaUs: '/ɡoʊ/', pos: 'v.', meaningZh: '去；行进', meaningEn: 'move from one place to another'),
    DictEntry(lemma: 'child', cefr: CefrLevel.a1, ipaUk: '/tʃaɪld/', ipaUs: '/tʃaɪld/', pos: 'n.', meaningZh: '孩子；儿童', meaningEn: 'a young human being'),
    DictEntry(lemma: 'study', cefr: CefrLevel.a1, ipaUk: '/ˈstʌdi/', ipaUs: '/ˈstʌdi/', pos: 'v./n.', meaningZh: '学习；研究', meaningEn: 'devote time to acquiring knowledge'),
    DictEntry(lemma: 'stop', cefr: CefrLevel.a1, ipaUk: '/stɒp/', ipaUs: '/stɑːp/', pos: 'v.', meaningZh: '停止；阻止', meaningEn: 'cease moving or operating'),
    DictEntry(lemma: 'happy', cefr: CefrLevel.a1, ipaUk: '/ˈhæpi/', ipaUs: '/ˈhæpi/', pos: 'adj.', meaningZh: '快乐的；幸福的', meaningEn: 'feeling or showing pleasure'),
    DictEntry(lemma: 'world', cefr: CefrLevel.a1, ipaUk: '/wɜːld/', ipaUs: '/wɜːrld/', pos: 'n.', meaningZh: '世界；地球', meaningEn: 'the earth and all people on it'),
    DictEntry(lemma: 'quick', cefr: CefrLevel.a2, ipaUk: '/kwɪk/', ipaUs: '/kwɪk/', pos: 'adj.', meaningZh: '迅速的；敏捷的', meaningEn: 'moving fast in a short time'),
    DictEntry(lemma: 'believe', cefr: CefrLevel.a2, ipaUk: '/bɪˈliːv/', ipaUs: '/bɪˈliːv/', pos: 'v.', meaningZh: '相信；认为', meaningEn: 'accept something as true'),
    DictEntry(lemma: 'matter', cefr: CefrLevel.a2, ipaUk: '/ˈmætə/', ipaUs: '/ˈmætər/', pos: 'n./v.', meaningZh: '物质；事情；要紧', meaningEn: 'physical substance or issue of importance'),
    DictEntry(lemma: 'careful', cefr: CefrLevel.a2, ipaUk: '/ˈkeəfʊl/', ipaUs: '/ˈkerfəl/', pos: 'adj.', meaningZh: '小心的；谨慎的', meaningEn: 'making sure to avoid danger'),
    DictEntry(lemma: 'forest', cefr: CefrLevel.a2, ipaUk: '/ˈfɒrɪst/', ipaUs: '/ˈfɔːrɪst/', pos: 'n.', meaningZh: '森林', meaningEn: 'large area covered chiefly with trees'),
    DictEntry(lemma: 'hide', cefr: CefrLevel.a2, ipaUk: '/haɪd/', ipaUs: '/haɪd/', pos: 'v.', meaningZh: '隐藏；躲藏', meaningEn: 'keep out of sight'),
    DictEntry(lemma: 'before', cefr: CefrLevel.a1, ipaUk: '/bɪˈfɔː/', ipaUs: '/bɪˈfɔːr/', pos: 'prep.', meaningZh: '在…之前', meaningEn: 'earlier than the time mentioned'),
    DictEntry(lemma: 'welcome', cefr: CefrLevel.a1, ipaUk: '/ˈwelkəm/', ipaUs: '/ˈwelkəm/', pos: 'v./adj.', meaningZh: '欢迎', meaningEn: 'gladly receive a visitor'),
    DictEntry(lemma: 'big', cefr: CefrLevel.a1, ipaUk: '/bɪɡ/', ipaUs: '/bɪɡ/', pos: 'adj.', meaningZh: '大的', meaningEn: 'of considerable size'),
    DictEntry(lemma: 'small', cefr: CefrLevel.a1, ipaUk: '/smɔːl/', ipaUs: '/smɔːl/', pos: 'adj.', meaningZh: '小的', meaningEn: 'of limited size'),
    DictEntry(lemma: 'make', cefr: CefrLevel.a1, ipaUk: '/meɪk/', ipaUs: '/meɪk/', pos: 'v.', meaningZh: '制作；使成为', meaningEn: 'form by putting parts together'),
    DictEntry(lemma: 'say', cefr: CefrLevel.a1, ipaUk: '/seɪ/', ipaUs: '/seɪ/', pos: 'v.', meaningZh: '说；表达', meaningEn: 'utter words'),
    DictEntry(lemma: 'try', cefr: CefrLevel.a2, ipaUk: '/traɪ/', ipaUs: '/traɪ/', pos: 'v.', meaningZh: '尝试；努力', meaningEn: 'make an attempt to do something'),

    // B1–B2 intermediate & upper-intermediate vocabulary
    DictEntry(lemma: 'board', cefr: CefrLevel.b1, ipaUk: '/bɔːd/', ipaUs: '/bɔːrd/', pos: 'n./v.', meaningZh: '木板；登船/登机', meaningEn: 'get on a ship, aircraft, or vehicle'),
    DictEntry(lemma: 'snail', cefr: CefrLevel.b1, ipaUk: '/sneɪl/', ipaUs: '/sneɪl/', pos: 'n.', meaningZh: '蜗牛', meaningEn: 'a slow mollusc with a spiral shell'),
    DictEntry(lemma: 'creature', cefr: CefrLevel.b1, ipaUk: '/ˈkriːtʃə/', ipaUs: '/ˈkriːtʃər/', pos: 'n.', meaningZh: '生物；动物', meaningEn: 'a living animal or being'),
    DictEntry(lemma: 'stick', cefr: CefrLevel.b1, ipaUk: '/stɪk/', ipaUs: '/stɪk/', pos: 'v./n.', meaningZh: '粘贴；卡住；树枝', meaningEn: 'adhere or become fixed'),
    DictEntry(lemma: 'approach', cefr: CefrLevel.b1, ipaUk: '/əˈprəʊtʃ/', ipaUs: '/əˈproʊtʃ/', pos: 'v./n.', meaningZh: '接近；靠近；方法', meaningEn: 'come near in distance or time'),
    DictEntry(lemma: 'sunset', cefr: CefrLevel.b1, ipaUk: '/ˈsʌnset/', ipaUs: '/ˈsʌnset/', pos: 'n.', meaningZh: '日落；傍晚', meaningEn: 'time in evening when sun disappears'),
    DictEntry(lemma: 'explore', cefr: CefrLevel.b1, ipaUk: '/ɪkˈsplɔː/', ipaUs: '/ɪkˈsplɔːr/', pos: 'v.', meaningZh: '探索；勘探', meaningEn: 'travel through an unfamiliar area to learn'),
    DictEntry(lemma: 'explorer', cefr: CefrLevel.b1, ipaUk: '/ɪkˈsplɔːrə/', ipaUs: '/ɪkˈsplɔːrər/', pos: 'n.', meaningZh: '探险家；探索者', meaningEn: 'a person who explores unfamiliar areas'),
    DictEntry(lemma: 'aboard', cefr: CefrLevel.b1, ipaUk: '/əˈbɔːd/', ipaUs: '/əˈbɔːrd/', pos: 'adv./prep.', meaningZh: '在船上；上车', meaningEn: 'on or into a ship, aircraft, or train'),
    DictEntry(lemma: 'compass', cefr: CefrLevel.b2, ipaUk: '/ˈkʌmpəs/', ipaUs: '/ˈkʌmpəs/', pos: 'n.', meaningZh: '指南针；罗盘', meaningEn: 'instrument showing magnetic north'),
    DictEntry(lemma: 'mysterious', cefr: CefrLevel.b2, ipaUk: '/mɪˈstɪəriəs/', ipaUs: '/mɪˈstɪriəs/', pos: 'adj.', meaningZh: '神秘的；难以理解的', meaningEn: 'difficult or impossible to explain'),
    DictEntry(lemma: 'mushroom', cefr: CefrLevel.b2, ipaUk: '/ˈmʌʃruːm/', ipaUs: '/ˈmʌʃrʊm/', pos: 'n.', meaningZh: '蘑菇；菌类', meaningEn: 'fungal fruiting body with stem and cap'),
    DictEntry(lemma: 'hugger', cefr: CefrLevel.b2, ipaUk: '/ˈhʌɡə/', ipaUs: '/ˈhʌɡər/', pos: 'n.', meaningZh: '拥抱者（如护林环保者）', meaningEn: 'one who embraces tightly'),

    // C1–C2 advanced vocabulary
    DictEntry(lemma: 'adorable', cefr: CefrLevel.c1, ipaUk: '/əˈdɔːrəbl/', ipaUs: '/əˈdɔːrəbl/', pos: 'adj.', meaningZh: '可爱的；讨人喜欢的', meaningEn: 'inspiring great affection; charming'),
    DictEntry(lemma: 'enchant', cefr: CefrLevel.c1, ipaUk: '/ɪnˈtʃɑːnt/', ipaUs: '/ɪnˈtʃænt/', pos: 'v.', meaningZh: '使迷醉；施魔法于', meaningEn: 'fill someone with delight or cast a spell'),
    DictEntry(lemma: 'luminous', cefr: CefrLevel.c1, ipaUk: '/ˈluːmɪnəs/', ipaUs: '/ˈluːmɪnəs/', pos: 'adj.', meaningZh: '发光的；夜光的；清晰的', meaningEn: 'full of or shedding steady light'),
    DictEntry(lemma: 'cartographer', cefr: CefrLevel.c2, ipaUk: '/kɑːˈtɒɡrəfə/', ipaUs: '/kɑːrˈtɑːɡrəfər/', pos: 'n.', meaningZh: '地图制图师', meaningEn: 'a person who draws or produces maps'),
    DictEntry(lemma: 'calibrate', cefr: CefrLevel.c2, ipaUk: '/ˈkælɪbreɪt/', ipaUs: '/ˈkælɪbreɪt/', pos: 'v.', meaningZh: '校准；标定刻度', meaningEn: 'correlate readings of an instrument against a standard'),
  ];
}
