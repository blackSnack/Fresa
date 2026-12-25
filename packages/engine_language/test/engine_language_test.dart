import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:test/test.dart';

void main() {
  late CoreEnDictionary dictionary;
  late CefrAnalyzer analyzer;
  late EchoDatabase db;
  late DomainEventBus bus;

  setUp(() {
    dictionary = CoreEnDictionary.inMemory();
    analyzer = CefrAnalyzer(dictionary: dictionary);
    db = EchoDatabase.inMemory();
    bus = DomainEventBus();
  });

  tearDown(() async {
    dictionary.dispose();
    await bus.dispose();
    await db.close();
  });

  group('EnglishLemmatizer', () {
    test('normalizes irregulars and inflected nouns/verbs/adjectives', () {
      expect(analyzer.lemmatize('ran'), 'run');
      expect(analyzer.lemmatize('went'), 'go');
      expect(analyzer.lemmatize('children'), 'child');
      expect(analyzer.lemmatize('better'), 'good');
      expect(analyzer.lemmatize('studies'), 'study');
      expect(analyzer.lemmatize('cartographers'), 'cartographer');
      expect(analyzer.lemmatize('approaches'), 'approach');
      expect(analyzer.lemmatize('hides'), 'hide');
      expect(analyzer.lemmatize('stopped'), 'stop');
      expect(analyzer.lemmatize('running'), 'run');
      expect(analyzer.lemmatize('taking'), 'take');
      expect(analyzer.lemmatize('happier'), 'happy');
      expect(analyzer.lemmatize('mushrooms'), 'mushroom');
      expect(analyzer.lemmatize('Luminous'), 'luminous');
    });
  });

  group('CoreEnDictionary & CefrAnalyzer performance', () {
    test('filters unfamiliar tokens above configured CEFR level in < 5ms and looks up in < 30ms', () {
      const cue =
          'Hello, Mr. Snail! Look at this adorable creature and luminous cartographer.';
      // Warm the regex and lemmatizer paths so this measures steady-state cue analysis,
      // rather than one-time Dart lazy initialization.
      analyzer.analyzeCue(cue, userLevel: CefrLevel.b1);
      final analyzeWatch = Stopwatch()..start();
      final tokensAtB1 = analyzer.analyzeCue(
        cue,
        userLevel: CefrLevel.b1,
      );
      analyzeWatch.stop();

      expect(analyzeWatch.elapsedMicroseconds, lessThan(5000));

      final unfamiliarAtB1 = tokensAtB1
          .where((t) => t.isUnfamiliar)
          .map((t) => t.lemma)
          .toSet();
      expect(unfamiliarAtB1, containsAll(<String>['adorable', 'luminous', 'cartographer']));
      expect(unfamiliarAtB1, isNot(contains('hello')));
      expect(unfamiliarAtB1, isNot(contains('look')));

      // Raising user level to C2 hides B2/C1 words above threshold
      final tokensAtC2 = analyzer.analyzeCue(
        cue,
        userLevel: CefrLevel.c2,
      );
      expect(tokensAtC2.where((t) => t.isUnfamiliar), isEmpty);

      // Highlight toggle OFF returns no unfamiliar flags
      final tokensHidden = analyzer.analyzeCue(
        cue,
        userLevel: CefrLevel.a1,
        prefs: const VocabRecognitionPrefs(highlightUnfamiliar: false),
      );
      expect(tokensHidden.where((t) => t.isUnfamiliar), isEmpty);

      // Lookup latency < 30ms & includes UK/US IPA + Chinese definition
      final lookupWatch = Stopwatch()..start();
      final entry = analyzer.lookup('cartographers');
      lookupWatch.stop();

      expect(lookupWatch.elapsedMilliseconds, lessThan(30));
      expect(entry, isNotNull);
      expect(entry!.lemma, 'cartographer');
      expect(entry.cefr, CefrLevel.c2);
      expect(entry.ipaUk, isNotEmpty);
      expect(entry.ipaUs, isNotEmpty);
      expect(entry.meaningZh, isNotEmpty);
    });
  });

  group('LanguageProfileService, isolation & pronunciation contract', () {
    test('defaults en profile to A1 starting level, auto-add OFF, and isolates prefs by language', () async {
      final service = LanguageProfileService(db: db, eventBus: bus);

      final enProfile = (await service.loadProfile('en')).valueOrNull!;
      expect(enProfile.cefrLevel, 'A1');
      expect(enProfile.packInstalled, isTrue);

      final prefs = (await service.loadRecognitionPrefs('en')).valueOrNull!;
      expect(prefs.highlightUnfamiliar, isTrue);
      expect(prefs.blindRevealUnfamiliarOnly, isTrue);
      expect(prefs.autoAddToFlashcards, isFalse);

      // Updating ja threshold does not leak into en
      final events = <LanguageChangedEvent>[];
      final sub = bus.on<LanguageChangedEvent>().listen(events.add);
      await service.updateCefrLevel('ja', CefrLevel.a2);
      await Future<void>.delayed(Duration.zero);

      expect((await service.loadProfile('en')).valueOrNull!.cefrLevel, 'A1');
      expect((await service.loadProfile('ja')).valueOrNull!.cefrLevel, 'A2');
      expect(events.single.languageCode, 'ja');
      expect(events.single.cefrLevel, 'A2');
      await sub.cancel();
    });

    test('saves word flashcard only on explicit manual invocation & distinguishes UK/US speaker', () async {
      final service = LanguageProfileService(db: db, eventBus: bus);
      final entry = analyzer.lookup('adorable')!;

      expect(await db.select(db.flashcards).get(), isEmpty);

      final savedRes = await service.saveWordToFlashcard(
        languageCode: 'en',
        entry: entry,
        contextSentence: 'Look at this adorable creature.',
        contextTrans: '快看这只可爱的小生物。',
        mediaId: 'demo-sprite-fright',
        timestampMs: 2500,
      );
      expect(savedRes.isOk, isTrue);

      final cards = await db.select(db.flashcards).get();
      expect(cards, hasLength(1));
      expect(cards.single.cardType, 'word');
      expect(cards.single.frontText, 'adorable');
      expect(cards.single.languageCode, 'en');

      final speaker = FakePronunciationSpeaker();
      await speaker.speak(entry.lemma, accent: PronunciationAccent.uk);
      await speaker.speak(entry.lemma, accent: PronunciationAccent.us);
      expect(speaker.spoken, hasLength(2));
      expect(speaker.spoken[0].accent.localeTag, 'en-GB');
      expect(speaker.spoken[1].accent.localeTag, 'en-US');
    });

    test('provides accurate Chinese CEFR level descriptors for all levels', () {
      expect(CefrLevel.a1.descriptorZh, '入门');
      expect(CefrLevel.a2.descriptorZh, '初级');
      expect(CefrLevel.b1.descriptorZh, '中级');
      expect(CefrLevel.b2.descriptorZh, '中高级');
      expect(CefrLevel.c1.descriptorZh, '高级');
      expect(CefrLevel.c2.descriptorZh, '精通');
    });
  });
}
