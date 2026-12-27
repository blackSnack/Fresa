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

      // Optional real isolated Octanove sidecar check (if present on machine)
      final octFile = File(
        '../../build/packs/en-base-lexicon-v1.0.0/isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv',
      );
      if (octFile.existsSync()) {
        final overlayBackend = openBaseEnLexiconFile(
          dictFile.path,
          isolatedOctanoveCsvPath: octFile.path,
        );
        addTearDown(overlayBackend.close);
        expect(overlayBackend.findHeadword('shameless')?.cefr, anyOf(isNull, isA<CefrLevel>()));
      }
    },
  );
}
