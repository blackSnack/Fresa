import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/adapters/base_en_lexicon_port_adapter.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_media/engine_media.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const BaseLanguagePack _syntheticFrenchPack = BaseLanguagePack(
  code: 'fr',
  displayNameZh: '法语',
  nativeName: 'Français',
  hasSemanticSupport: false,
  audioTagAliases: <String>{'fr', 'fra'},
  subtitleTagAliases: <String>{'fr', 'fra'},
  levels: <LanguageLevelEntry>[
    LanguageLevelEntry(
      cefrLevel: CefrLevel.a1,
      displayLabel: 'A1',
      descriptorZh: '入门',
    ),
  ],
);

final class _SpyAdapter implements DictionaryPort {
  _SpyAdapter(this.entries);

  final Map<String, DictionaryEntryDetail> entries;
  final List<({StudyLibraryId studyLanguage, String surface, LanguageTag gloss})>
      calls =
      <({StudyLibraryId studyLanguage, String surface, LanguageTag gloss})>[];
  final List<({StudyLibraryId studyLanguage, String surface})> normalizeCalls =
      <({StudyLibraryId studyLanguage, String surface})>[];

  @override
  Result<String, EchoError> normalizeLemma({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
  }) {
    normalizeCalls.add((studyLanguage: studyLanguage, surface: surfaceWord));
    return Ok<String, EchoError>(
      surfaceWord.trim().toLowerCase().replaceAll('!', ''),
    );
  }

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) async {
    calls.add((
      studyLanguage: studyLanguage,
      surface: surfaceWord,
      gloss: glossLanguage,
    ));
    final keyRes = normalizeLemma(
      studyLanguage: studyLanguage,
      surfaceWord: surfaceWord,
    );
    final key = keyRes.valueOrNull ?? surfaceWord.trim().toLowerCase();
    return Ok<DictionaryEntryDetail?, EchoError>(entries[key]);
  }
}

void main() {
  test(
    'BaseEnLexiconPortAdapter preserves normalization, possessive strip, lemmatization, full field mapping, and rejects non-EN explicitly',
    () async {
      final lexicon = openBaseEnLexiconFile('assets/dict/en_base_lexicon.sqlite');
      addTearDown(lexicon.close);

      final adapter = BaseEnLexiconPortAdapter(lexicon);

      expect(
        adapter
            .normalizeLemma(
              studyLanguage: StudyLibraryId.en,
              surfaceWord: "Electrons's,",
            )
            .valueOrNull,
        'electron',
      );
      final nonEnNorm = adapter.normalizeLemma(
        studyLanguage: StudyLibraryId.ja,
        surfaceWord: '  Walking! ',
      );
      expect(nonEnNorm.isErr, isTrue);
      expect(nonEnNorm.errorOrNull!.code, EchoErrorCode.resourceUnavailable);
      expect(
        nonEnNorm.errorOrNull!.cause,
        ResourceUnavailableReason.packMissing,
      );

      final hitRes = await adapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'avoids',
        glossLanguage: LanguageTag('zh-Hans'),
      );
      expect(hitRes.isOk, isTrue);
      final entry = hitRes.valueOrNull!;
      expect(entry.lemma, 'avoid');
      expect(entry.pos, isNotEmpty);
      expect(entry.ipaUk, isNotEmpty);
      expect(entry.ipaUs, isNotEmpty);
      expect(entry.meanings, isNotEmpty);
      expect(entry.meaningEn, isNotEmpty);
      expect(entry.examples, isNotEmpty);
      expect(entry.cefrLevel, CefrLevel.a2);
      expect(entry.sourceId, 'echo-en-base-lexicon-v1');

      final missRes = await adapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'unlistedwordxyz',
        glossLanguage: LanguageTag('zh-Hans'),
      );
      expect(missRes.isOk, isTrue);
      expect(missRes.valueOrNull, isNull);

      final nonEnRes = await adapter.lookupWord(
        studyLanguage: StudyLibraryId.es,
        surfaceWord: 'avoid',
        glossLanguage: LanguageTag('zh-Hans'),
      );
      expect(nonEnRes.isErr, isTrue);
      expect(nonEnRes.errorOrNull!.code, EchoErrorCode.resourceUnavailable);
      expect(
        nonEnRes.errorOrNull!.cause,
        ResourceUnavailableReason.packMissing,
      );
    },
  );

  test(
    'buildRootProviderOverrides routes installed synthetic non-EN dictionaries without calling EN and rejects missing/unregistered packs explicitly',
    () async {
      final spyEn = _SpyAdapter(<String, DictionaryEntryDetail>{
        'book': DictionaryEntryDetail(
          lemma: 'book',
          pos: 'n.',
          ipaUk: '/bʊk/',
          ipaUs: '/bʊk/',
          meanings: const <String>['书'],
          sourceId: 'spy-en',
        ),
      });
      final spyEs = _SpyAdapter(<String, DictionaryEntryDetail>{
        'libro': DictionaryEntryDetail(
          lemma: 'libro',
          pos: 'n.',
          ipaUk: '/ˈliβɾo/',
          ipaUs: '/ˈliβɾo/',
          meanings: const <String>['西班牙语书'],
          sourceId: 'spy-es',
        ),
      });
      final spyFr = _SpyAdapter(<String, DictionaryEntryDetail>{
        'livre': DictionaryEntryDetail(
          lemma: 'livre',
          pos: 'n.',
          ipaUk: '/livʁ/',
          ipaUs: '/livʁ/',
          meanings: const <String>['法语书'],
          sourceId: 'spy-fr',
        ),
      });

      final registry =
          LanguagePackRegistry.defaults().withPack(_syntheticFrenchPack);
      final container = ProviderContainer(
        overrides: buildRootProviderOverrides(
          languagePackRegistry: registry,
          dictionaryAdaptersByLanguage: <StudyLibraryId, DictionaryPort>{
            StudyLibraryId.en: spyEn,
            StudyLibraryId.es: spyEs,
            StudyLibraryId('fr'): spyFr,
          },
          mediaEngine: FakeMediaEngine(),
          seedBundledDemo: false,
          animateDictationBreathing: false,
        ),
      );
      addTearDown(container.dispose);

      final router = container.read(dictionaryPortProvider);

      // 1. Installed ES adapter is actually invoked (0 EN calls).
      final esRes = await router.lookupWord(
        studyLanguage: StudyLibraryId.es,
        surfaceWord: 'Libro!',
        glossLanguage: LanguageTag('zh-Hans'),
      );
      expect(esRes.isOk, isTrue);
      expect(esRes.valueOrNull!.meanings, <String>['西班牙语书']);
      expect(spyEs.calls, hasLength(1));
      expect(spyEs.calls.single.gloss, LanguageTag('zh-Hans'));
      expect(spyEn.calls, isEmpty);

      // 2. Installed synthetic 6th language FR adapter is invoked cleanly (0 EN calls).
      final frId = StudyLibraryId('fr');
      final frRes = await router.lookupWord(
        studyLanguage: frId,
        surfaceWord: 'livre',
        glossLanguage: LanguageTag('en'),
      );
      expect(frRes.isOk, isTrue);
      expect(frRes.valueOrNull!.meanings, <String>['法语书']);
      expect(spyFr.calls, hasLength(1));
      expect(spyFr.calls.single.gloss, LanguageTag('en'));
      expect(spyEn.calls, isEmpty);

      // 3. Registered but missing dictionary (ja) returns explicit packMissing (0 EN calls).
      final jaRes = await router.lookupWord(
        studyLanguage: StudyLibraryId.ja,
        surfaceWord: 'book',
        glossLanguage: LanguageTag('zh-Hans'),
      );
      expect(jaRes.isErr, isTrue);
      expect(jaRes.errorOrNull!.code, EchoErrorCode.resourceUnavailable);
      expect(jaRes.errorOrNull!.cause, ResourceUnavailableReason.packMissing);
      expect(spyEn.calls, isEmpty);
      final jaNorm = router.normalizeLemma(
        studyLanguage: StudyLibraryId.ja,
        surfaceWord: 'Walking',
      );
      expect(jaNorm.isErr, isTrue);
      expect(jaNorm.errorOrNull!.code, EchoErrorCode.resourceUnavailable);
      expect(jaNorm.errorOrNull!.cause, ResourceUnavailableReason.packMissing);

      // 4. Unregistered language pack (xx) returns unsupportedLanguage (0 EN calls).
      final xxRes = await router.lookupWord(
        studyLanguage: StudyLibraryId('xx'),
        surfaceWord: 'book',
        glossLanguage: LanguageTag('zh-Hans'),
      );
      expect(xxRes.isErr, isTrue);
      expect(xxRes.errorOrNull!.code, EchoErrorCode.resourceUnavailable);
      expect(
        xxRes.errorOrNull!.cause,
        ResourceUnavailableReason.unsupportedLanguage,
      );
      expect(spyEn.calls, isEmpty);
    },
  );
}
