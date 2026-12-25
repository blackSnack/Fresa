import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:engine_language/engine_language.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bundled offline EN-ZH dictionary loads cleanly and covers real dialogue words', () {
    final dictFile = File('assets/dict/en_core_dict.sqlite');
    expect(dictFile.existsSync(), isTrue);
    expect(dictFile.lengthSync(), lessThan(6 * 1024 * 1024));

    final dict = CoreEnDictionary.withBackend(
      SqliteCoreEnDictionaryBackend.openFile(dictFile.path),
    );
    addTearDown(dict.dispose);

    expect(dict.count, greaterThan(25000));

    final analyzer = CefrAnalyzer(dictionary: dict);

    // Seed entries remain exact.
    expect(analyzer.lookup('hello')?.cefr, CefrLevel.a1);
    expect(analyzer.lookup('creature')?.cefr, CefrLevel.b1);
    expect(analyzer.lookup('adorable')?.cefr, CefrLevel.c1);
    expect(analyzer.lookup('cartographers')?.meaningZh, '地图制图师');

    // Real TV/movie dialogue words resolve crisp non-empty Chinese glosses.
    for (final word in <String>[
      'shameless',
      'hilarious',
      'embarrassed',
      'neighborhood',
      'avoids',
      'proud',
      'consequence',
      'awkward',
      'suspicious',
    ]) {
      final entry = analyzer.lookup(word);
      expect(entry, isNotNull, reason: 'missing entry for $word');
      expect(entry!.meaningZh.trim(), isNotEmpty, reason: 'empty gloss for $word');
    }

    // Blind Mode token analysis reveals C1/C2 words above B1 with gloss available.
    final tokens = analyzer.analyzeCue(
      'That shameless hilarious neighborhood!',
      userLevel: CefrLevel.b1,
    );
    final revealed = tokens.where((t) => t.isUnfamiliar).map((t) => t.normalized).toList();
    expect(revealed, contains('shameless'));
    expect(revealed, contains('hilarious'));
    expect(analyzer.lookup('shameless')!.meaningZh, contains('羞耻'));
  });
}
