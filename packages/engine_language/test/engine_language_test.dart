import 'package:engine_language/engine_language.dart';
import 'package:test/test.dart';

void main() {
  late CoreEnDictionary dictionary;
  late CefrAnalyzer analyzer;

  setUp(() {
    dictionary = CoreEnDictionary.inMemory();
    analyzer = CefrAnalyzer(dictionary: dictionary);
  });

  tearDown(() {
    dictionary.dispose();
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

  group('CEFR descriptors & pronunciation contract', () {
    test('distinguishes UK/US pronunciation speaker calls', () async {
      final entry = analyzer.lookup('adorable')!;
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
