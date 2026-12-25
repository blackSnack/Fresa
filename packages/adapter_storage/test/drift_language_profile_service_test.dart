import 'package:adapter_storage/adapter_storage.dart';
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

  group('DriftLanguageProfileService', () {
    test('defaults en profile to A1 starting level, auto-add OFF, and isolates prefs by language', () async {
      final service = DriftLanguageProfileService(db: db, eventBus: bus);

      final enProfile = (await service.loadProfile('en')).valueOrNull!;
      expect(enProfile.levelLabel, 'A1');
      expect(enProfile.packInstalled, isTrue);

      final prefs = (await service.loadRecognitionPrefs('en')).valueOrNull!;
      expect(prefs.highlightUnfamiliar, isTrue);
      expect(prefs.blindRevealUnfamiliarOnly, isTrue);
      expect(prefs.autoAddToFlashcards, isFalse);

      final events = <LanguageChangedEvent>[];
      final sub = bus.on<LanguageChangedEvent>().listen(events.add);
      await service.updateCefrLevel('ja', CefrLevel.a2);
      await Future<void>.delayed(Duration.zero);

      expect((await service.loadProfile('en')).valueOrNull!.levelLabel, 'A1');
      expect((await service.loadProfile('ja')).valueOrNull!.levelLabel, 'A2');
      expect(events.single.languageCode, 'ja');
      expect(events.single.cefrLevel, 'A2');
      await sub.cancel();
    });

    test('saves word flashcard only on explicit manual invocation', () async {
      final service = DriftLanguageProfileService(db: db, eventBus: bus);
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
    });

    test('initializes new profiles at each language starting level and keeps existing levels', () async {
      final service = DriftLanguageProfileService(db: db, eventBus: bus);
      for (final pack in BaseLanguagePacks.all) {
        final created = (await service.loadProfile(pack.code)).valueOrNull!;
        expect(created.levelLabel, pack.startingLevel.cefrLevel.label);
      }

      await service.updateCefrLevel('en', CefrLevel.c1);
      final reloaded = (await service.loadProfile('en')).valueOrNull!;
      expect(reloaded.levelLabel, 'C1');
    });
  });
}
