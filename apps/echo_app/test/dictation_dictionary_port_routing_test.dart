import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_dictation/feature_dictation.dart';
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

final class _RecordedLookup {
  const _RecordedLookup({
    required this.studyLanguage,
    required this.surfaceWord,
    required this.glossLanguage,
  });

  final StudyLibraryId studyLanguage;
  final String surfaceWord;
  final LanguageTag glossLanguage;
}

final class _SpyDictionaryPort implements DictionaryPort {
  _SpyDictionaryPort({
    required this.entriesByLemma,
    this.lemmaBySurface = const <String, String>{},
  });

  final Map<String, DictionaryEntryDetail> entriesByLemma;
  final Map<String, String> lemmaBySurface;
  final List<_RecordedLookup> lookupCalls = <_RecordedLookup>[];
  final List<({StudyLibraryId studyLanguage, String surfaceWord})>
      normalizeCalls =
      <({StudyLibraryId studyLanguage, String surfaceWord})>[];

  static String _strip(String raw) {
    var clean = raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'^[^\w\x27]+|[^\w\x27]+$'), '');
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
    normalizeCalls
        .add((studyLanguage: studyLanguage, surfaceWord: surfaceWord));
    final stripped = _strip(surfaceWord);
    return Ok<String, EchoError>(lemmaBySurface[stripped] ?? stripped);
  }

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) async {
    lookupCalls.add(
      _RecordedLookup(
        studyLanguage: studyLanguage,
        surfaceWord: surfaceWord,
        glossLanguage: glossLanguage,
      ),
    );
    final stripped = _strip(surfaceWord);
    final lemma = lemmaBySurface[stripped] ?? stripped;
    return Ok<DictionaryEntryDetail?, EchoError>(
      entriesByLemma[stripped] ?? entriesByLemma[lemma],
    );
  }
}

final class _InMemoryLearningRecords implements LearningRecordPort {
  final List<FlashcardRecord> saved = <FlashcardRecord>[];

  @override
  Future<Result<List<FlashcardRecord>, EchoError>> listFlashcards(
    StudyLibraryId libraryId, {
    String? status,
    String? cardType,
    String? mediaId,
  }) async =>
      Ok<List<FlashcardRecord>, EchoError>(
        saved
            .where((c) =>
                c.languageCode == libraryId.value &&
                (status == null || c.status == status) &&
                (cardType == null || c.cardType == cardType) &&
                (mediaId == null || c.mediaId == mediaId))
            .toList(),
      );

  @override
  Future<Result<String, EchoError>> saveFlashcard(
    StudyLibraryId libraryId,
    FlashcardRecord card,
  ) async {
    saved.add(card);
    return Ok<String, EchoError>(card.id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _UnusedMediaLibrary implements MediaLibraryPort {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _UnusedContainerPort implements ContainerAndGroupPort {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _UnusedLifecyclePort implements StudyLibraryLifecyclePort {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _UnusedSnapshotPort implements SubtitleSnapshotPort {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'buildRootProviderOverrides routes dictation missed words through DictionaryPort (EN hit/inflection/miss, synthetic ES/FR with glossLanguage, missing ja, unregistered xx)',
    () async {
      final spyEn = _SpyDictionaryPort(
        entriesByLemma: <String, DictionaryEntryDetail>{
          'resilient': DictionaryEntryDetail(
            lemma: 'resilient',
            pos: 'adj.',
            ipaUk: '/rɪˈzɪl.jənt/',
            ipaUs: '/rɪˈzɪl.jənt/',
            meanings: const <String>['有韧性的（SPY-EN）'],
            cefrLevel: CefrLevel.b2,
            sourceId: 'spy-en',
          ),
        },
        lemmaBySurface: const <String, String>{
          'resilients': 'resilient',
          'unknownings': 'unknown',
        },
      );
      final spyEs = _SpyDictionaryPort(
        entriesByLemma: <String, DictionaryEntryDetail>{
          'hablar': DictionaryEntryDetail(
            lemma: 'hablar',
            pos: 'v.',
            ipaUk: '/aˈβlaɾ/',
            ipaUs: '/aˈβlaɾ/',
            meanings: const <String>['说话（SPY-ES）'],
            cefrLevel: CefrLevel.a2,
            sourceId: 'spy-es',
          ),
        },
        lemmaBySurface: const <String, String>{'hablando': 'hablar'},
      );
      final spyFr = _SpyDictionaryPort(
        entriesByLemma: <String, DictionaryEntryDetail>{
          'parler': DictionaryEntryDetail(
            lemma: 'parler',
            pos: 'v.',
            ipaUk: '/paʁ.le/',
            ipaUs: '/paʁ.le/',
            meanings: const <String>['交谈（SPY-FR）'],
            cefrLevel: CefrLevel.b1,
            sourceId: 'spy-fr',
          ),
        },
        lemmaBySurface: const <String, String>{'parlant': 'parler'},
      );

      final learningRecords = _InMemoryLearningRecords();
      final registry =
          LanguagePackRegistry.defaults().withPack(_syntheticFrenchPack);

      ProviderContainer makeContainer(
        StudyLibraryId libId, {
        String nativeLang = 'zh-Hans',
      }) {
        final c = ProviderContainer(
          overrides: <Override>[
            ...buildRootProviderOverrides(
              languagePackRegistry: registry,
              dictionaryAdaptersByLanguage: <StudyLibraryId, DictionaryPort>{
                StudyLibraryId.en: spyEn,
                StudyLibraryId.es: spyEs,
                StudyLibraryId('fr'): spyFr,
              },
              initialActiveLibraryId: libId,
              initialNativeLanguageCode: nativeLang,
              mediaEngine: FakeMediaEngine(),
              seedBundledDemo: false,
              animateDictationBreathing: false,
            ),
            dictationLearningRecordPortProvider
                .overrideWith((_) => learningRecords),
            dictationMediaLibraryPortProvider
                .overrideWith((_) => _UnusedMediaLibrary()),
            dictationContainerAndGroupPortProvider
                .overrideWith((_) => _UnusedContainerPort()),
            dictationStudyLibraryLifecyclePortProvider
                .overrideWith((_) => _UnusedLifecyclePort()),
            dictationSubtitleSnapshotPortProvider
                .overrideWith((_) => _UnusedSnapshotPort()),
            dictationEventBusProvider.overrideWith((_) => DomainEventBus()),
          ],
        );
        addTearDown(c.dispose);
        return c;
      }

      // 1. EN routes through spyEn (lemmatization, meaning, cefr, unknown).
      final enContainer = makeContainer(StudyLibraryId.en);
      final enScheduler = enContainer.read(dictationSchedulerProvider);
      final enRes = await enScheduler.saveMissedWordsToFlashcards(
        languageCode: 'en',
        words: const <String>['Resilients,', 'resilient', 'unknownings'],
        contextSentence: 'Stay resilient.',
      );
      expect(enRes.isOk, isTrue);
      expect(enRes.valueOrNull, 2);
      expect(spyEn.lookupCalls, isNotEmpty);
      expect(spyEn.lookupCalls.first.studyLanguage, StudyLibraryId.en);
      expect(spyEn.lookupCalls.first.glossLanguage, LanguageTag('zh-Hans'));
      expect(spyEs.lookupCalls, isEmpty);
      final enCards =
          learningRecords.saved.where((c) => c.languageCode == 'en').toList();
      expect(enCards, hasLength(2));
      expect(enCards[0].frontText, 'resilient');
      expect(enCards[0].backMeaning, 'adj. 有韧性的（SPY-EN）');
      expect(enCards[0].cefrLevel, 'B2');
      expect(enCards[1].frontText, 'unknown');
      expect(enCards[1].backMeaning, '听写错词收集');
      expect(enCards[1].cefrLevel, isNull);

      // 2. Synthetic ES routes strictly to spyEs with forwarded glossLanguage (0 EN calls).
      spyEn.lookupCalls.clear();
      final esContainer =
          makeContainer(StudyLibraryId.es, nativeLang: 'zh-Hant');
      final esScheduler = esContainer.read(dictationSchedulerProvider);
      final esRes = await esScheduler.saveMissedWordsToFlashcards(
        languageCode: 'es',
        words: const <String>['hablando', 'desconocido', ',,,'],
        contextSentence: 'Estoy hablando.',
      );
      expect(esRes.isOk, isTrue);
      expect(esRes.valueOrNull, 2);
      expect(spyEn.lookupCalls, isEmpty);
      expect(spyEs.lookupCalls, hasLength(3));
      expect(spyEs.lookupCalls.first.glossLanguage, LanguageTag('zh-Hant'));
      final esCards =
          learningRecords.saved.where((c) => c.languageCode == 'es').toList();
      expect(esCards, hasLength(2));
      expect(esCards[0].frontText, 'hablar');
      expect(esCards[0].backMeaning, 'v. 说话（SPY-ES）');
      expect(esCards[1].frontText, 'desconocido');
      expect(esCards[1].backMeaning, '听写错词收集');
      expect(esCards[1].cefrLevel, isNull);

      // 3. Synthetic 6th language FR works via LanguagePackRegistry alone (0 EN calls).
      spyEn.lookupCalls.clear();
      final frId = StudyLibraryId('fr');
      final frContainer = makeContainer(frId, nativeLang: 'en');
      final frRes = await frContainer
          .read(dictationSchedulerProvider)
          .saveMissedWordsToFlashcards(
            languageCode: 'fr',
            words: const <String>['parlant'],
            contextSentence: 'En parlant.',
          );
      expect(frRes.isOk, isTrue);
      expect(spyEn.lookupCalls, isEmpty);
      expect(spyFr.lookupCalls.single.glossLanguage, LanguageTag('en'));
      expect(learningRecords.saved.last.frontText, 'parler');
      expect(learningRecords.saved.last.backMeaning, 'v. 交谈（SPY-FR）');

      // 4. Registered but missing dictionary (ja) fails explicitly with packMissing and writes nothing.
      spyEn.lookupCalls.clear();
      final jaContainer = makeContainer(StudyLibraryId.ja);
      final jaRes = await jaContainer
          .read(dictationSchedulerProvider)
          .saveMissedWordsToFlashcards(
            languageCode: 'ja',
            words: const <String>['resilient'],
          );
      expect(jaRes.isErr, isTrue);
      expect(jaRes.errorOrNull!.code, EchoErrorCode.resourceUnavailable);
      expect(jaRes.errorOrNull!.cause, ResourceUnavailableReason.packMissing);
      expect(spyEn.lookupCalls, isEmpty);
      expect(
        learningRecords.saved.where((c) => c.languageCode == 'ja'),
        isEmpty,
      );

      // 5. Unregistered pack (xx) fails explicitly with unsupportedLanguage and writes nothing.
      spyEn.lookupCalls.clear();
      final xxContainer = makeContainer(StudyLibraryId('xx'));
      final xxRes = await xxContainer
          .read(dictationSchedulerProvider)
          .saveMissedWordsToFlashcards(
            languageCode: 'xx',
            words: const <String>['resilient'],
          );
      expect(xxRes.isErr, isTrue);
      expect(xxRes.errorOrNull!.code, EchoErrorCode.resourceUnavailable);
      expect(
        xxRes.errorOrNull!.cause,
        ResourceUnavailableReason.unsupportedLanguage,
      );
      expect(spyEn.lookupCalls, isEmpty);
      expect(
        learningRecords.saved.where((c) => c.languageCode == 'xx'),
        isEmpty,
      );

      // 6. Cross-library mismatch short-circuits with zero port calls.
      spyEn.lookupCalls.clear();
      spyEs.lookupCalls.clear();
      final mismatchRes = await enContainer
          .read(dictationSchedulerProvider)
          .saveMissedWordsToFlashcards(
            languageCode: 'es',
            words: const <String>['hablando'],
          );
      expect(mismatchRes.isErr, isTrue);
      expect(spyEn.lookupCalls, isEmpty);
      expect(spyEs.lookupCalls, isEmpty);
    },
  );
}
