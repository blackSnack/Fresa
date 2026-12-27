import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'standalone permissive Base English Lexicon loads cleanly via DictionaryPort with multi-senses, IPA, examples, and honest null CEFR',
    () async {
      final dictFile = File('assets/dict/en_base_lexicon.sqlite');
      expect(dictFile.existsSync(), isTrue);

      final noticeFile = File('assets/dict/NOTICE');
      expect(noticeFile.existsSync(), isTrue);
      final noticeText = noticeFile.readAsStringSync();
      expect(noticeText, contains('WordNet 3.0'));
      expect(noticeText, contains('Chinese Open Wordnet'));
      expect(noticeText, contains('CEFR-J'));
      expect(noticeText, contains('CMU'));
      expect(noticeText, contains('Britfone'));

      final manifestFile = File('assets/dict/en_base_lexicon_manifest.json');
      expect(manifestFile.existsSync(), isTrue);

      final backend = openBaseEnLexiconFile(dictFile.path);
      final dict = CoreEnDictionary.withBackend(backend);
      addTearDown(dict.dispose);

      expect(backend.packId, 'echo-en-base-lexicon-v1');
      expect(backend.packVersion, '1.0.0');
      expect(dict.count, greaterThan(50000));

      final adapter = BaseEnLexiconPortAdapter(backend);

      // Basic greeting & contraction fixes vs legacy en_core_dict.sqlite
      final helloRes = await adapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'Hello!',
        glossLanguage: LanguageTag('zh-Hans'),
      );
      expect(helloRes.isOk, isTrue);
      final hello = helloRes.valueOrNull!;
      expect(hello.lemma, 'hello');
      expect(hello.cefrLevel, CefrLevel.a1);
      expect(hello.ipaUs, '/həˈloʊ/');
      expect(hello.meanings, isNotEmpty);
      expect(hello.sourceId, 'echo-en-base-lexicon-v1');

      // Onset stress placement on multi-syllable words
      final computerRes = await adapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'computer',
        glossLanguage: LanguageTag('zh-Hans'),
      );
      expect(computerRes.valueOrNull?.ipaUs, '/kəmˈpjutɚ/');

      // Copula & auxiliary grammatical meanings (not unrelated PWN nouns)
      final amRes = await adapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'am',
        glossLanguage: LanguageTag('zh-Hans'),
      );
      expect(amRes.valueOrNull?.pos, 'v.');
      expect(amRes.valueOrNull?.meanings.first, contains('be'));

      final areRes = await adapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'are',
        glossLanguage: LanguageTag('zh-Hans'),
      );
      expect(areRes.valueOrNull?.pos, 'v.');
      expect(areRes.valueOrNull?.meanings.first, contains('be'));

      // Frequency-ranked multi-POS senses preserve core verb meanings
      final runRes = await adapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'run',
        glossLanguage: LanguageTag('zh-Hans'),
      );
      expect(runRes.valueOrNull?.pos, contains('v.'));
      expect(runRes.valueOrNull?.meanings.first, contains('跑'));

      final leadRes = await adapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'lead',
        glossLanguage: LanguageTag('zh-Hans'),
      );
      expect(leadRes.valueOrNull?.pos, contains('v.'));
      expect(leadRes.valueOrNull?.meanings.first, contains('引'));

      final dontRes = await adapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: "don't",
        glossLanguage: LanguageTag('zh-Hans'),
      );
      expect(dontRes.isOk, isTrue);
      final dont = dontRes.valueOrNull!;
      expect(dont.cefrLevel, CefrLevel.a1);
      expect(dont.pos, 'contr.');
      expect(dont.ipaUk, isNotEmpty);
      expect(dont.ipaUs, isNotEmpty);

      // Multi-sense + examples + UK/US IPA
      final avoidRes = await adapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'avoids',
        glossLanguage: LanguageTag('zh-Hans'),
      );
      expect(avoidRes.isOk, isTrue);
      final avoid = avoidRes.valueOrNull!;
      expect(avoid.lemma, 'avoid');
      expect(avoid.meanings.length, greaterThan(1));
      expect(avoid.examples, isNotEmpty);
      expect(avoid.ipaUk, isNotEmpty);
      expect(avoid.ipaUs, isNotEmpty);

      // Possessive stripping
      final normRes = adapter.normalizeLemma(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: "electron's",
      );
      expect(normRes.valueOrNull, 'electron');

      // Honest null CEFR when unrated (no Octanove merged into SQLite)
      final shamelessRes = await adapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'shameless',
        glossLanguage: LanguageTag('zh-Hans'),
      );
      expect(shamelessRes.isOk, isTrue);
      final shameless = shamelessRes.valueOrNull!;
      expect(shameless.cefrLevel, isNull);
      expect(shameless.meaningEn, isNotEmpty);
      expect(shameless.ipaUs, isNotEmpty);
      expect(dict.findExact('shameless')?.hasAuthoritativeCefr, isFalse);
      final analyzed = CefrAnalyzer(dictionary: dict).analyzeCue(
        'shameless',
        userLevel: CefrLevel.c1,
      );
      expect(analyzed.single.cefr, isNull);

      // Non-English study languages must fail explicitly with zero fallback to EN
      for (final lang in <StudyLibraryId>[
        StudyLibraryId.es,
        StudyLibraryId.ja,
        StudyLibraryId.zh,
        StudyLibraryId.ko,
      ]) {
        final res = await adapter.lookupWord(
          studyLanguage: lang,
          surfaceWord: 'hello',
          glossLanguage: LanguageTag('zh-Hans'),
        );
        expect(res.isErr, isTrue);
        expect(res.errorOrNull?.code, EchoErrorCode.resourceUnavailable);
      }

      // Bundled physically isolated Octanove C1/C2 CSV sidecar (CC BY-SA 4.0)
      final octFile = File(
        'assets/dict/isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv',
      );
      expect(
        octFile.existsSync(),
        isTrue,
        reason: 'Bundled isolated Octanove C1/C2 CSV must ship separately from SQLite',
      );
      final overlayBackend = openBaseEnLexiconFile(
        dictFile.path,
        isolatedOctanoveCsvPath: octFile.path,
      );
      addTearDown(overlayBackend.close);
      final overlayAdapter = BaseEnLexiconPortAdapter(overlayBackend);

      // Without overlay, C1/C2 words are unrated (SQLite is permissive A1-B2 only)
      expect(
        (await adapter.lookupWord(
          studyLanguage: StudyLibraryId.en,
          surfaceWord: 'adversary',
          glossLanguage: LanguageTag('zh-Hans'),
        ))
            .valueOrNull
            ?.cefrLevel,
        isNull,
      );
      expect(
        (await adapter.lookupWord(
          studyLanguage: StudyLibraryId.en,
          surfaceWord: 'abhor',
          glossLanguage: LanguageTag('zh-Hans'),
        ))
            .valueOrNull
            ?.cefrLevel,
        isNull,
      );

      // With isolated overlay, C1/C2 words resolve real levels via DictionaryPort
      final c1Detail = (await overlayAdapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'adversary',
        glossLanguage: LanguageTag('zh-Hans'),
      ))
          .valueOrNull;
      expect(c1Detail?.cefrLevel, CefrLevel.c1);
      expect(c1Detail?.meanings, isNotEmpty);

      final c2Detail = (await overlayAdapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'abhor',
        glossLanguage: LanguageTag('zh-Hans'),
      ))
          .valueOrNull;
      expect(c2Detail?.cefrLevel, CefrLevel.c2);
      expect(c2Detail?.meanings, isNotEmpty);

      // Verify full A1-C2 6-level distribution with real overlay loaded
      final dist = <String, int>{};
      for (final hw in overlayBackend.loadHeadwords().values) {
        final key = hw.cefr?.label ?? 'UNRATED';
        dist[key] = (dist[key] ?? 0) + 1;
      }
      expect(dist['A1'], 1087);
      expect(dist['A2'], 1221);
      expect(dist['B1'], 2086);
      expect(dist['B2'], 2401);
      expect(dist['C1'], 837);
      expect(dist['C2'], 755);
      expect(dist['UNRATED'], 47676);

      // Missing / invalid-header / non-UTF-8 CSV degrades cleanly to empty map
      final tempDir = Directory.systemTemp.createTempSync('echo_octanove_deg_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final missingPath = '${tempDir.path}${Platform.pathSeparator}missing.csv';
      expect(
        SqliteBaseEnLexiconBackend.loadIsolatedOctanoveOverlay(missingPath),
        isEmpty,
      );
      final badHeaderFile = File(
        '${tempDir.path}${Platform.pathSeparator}bad_header.csv',
      )..writeAsStringSync('foo,bar,baz\nadversary,noun,C1\n');
      expect(
        SqliteBaseEnLexiconBackend.loadIsolatedOctanoveOverlay(badHeaderFile.path),
        isEmpty,
      );
      final badUtf8File = File(
        '${tempDir.path}${Platform.pathSeparator}bad_utf8.csv',
      )..writeAsBytesSync(<int>[0xFF, 0xFE, 0x80, 0x81]);
      expect(
        SqliteBaseEnLexiconBackend.loadIsolatedOctanoveOverlay(badUtf8File.path),
        isEmpty,
      );
    },
  );
}
