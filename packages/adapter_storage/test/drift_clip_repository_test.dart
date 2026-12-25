import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:test/test.dart';

void main() {
  group('DriftClipRepository orchestration & CAS deduplication', () {
    late EchoDatabase db;
    late DomainEventBus bus;

    setUp(() {
      db = EchoDatabase.inMemory();
      bus = DomainEventBus();
    });

    tearDown(() async {
      await bus.dispose();
      await db.close();
    });

    test(
        'persists clip, CAS blob ref_count, clip flashcard, dictation entry & emits ClipCreatedEvent',
        () async {
      final store = CasAssetStore(db: db);
      final repo = DriftClipRepository(
        db: db,
        casStore: store,
        extractor: StubM4aAudioExtractor(),
        eventBus: bus,
      );
      final events = <ClipCreatedEvent>[];
      final sub = bus.on<ClipCreatedEvent>().listen(events.add);

      final firstRes = await repo.createClip(
        mediaId: 'm-1',
        sourceUri: '/tmp/clip_src.mp4',
        languageCode: 'en',
        title: 'Dark matter clip',
        startMs: 1000,
        endMs: 11000,
        transcriptText: 'To take on board our new dark matter cartographer.',
        translationText: '欢迎新来的暗物质制图师登船。',
      );
      expect(firstRes.isOk, isTrue);
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(1));
      expect(await db.select(db.clips).get(), hasLength(1));
      expect(await db.select(db.assetBlobs).get(), hasLength(1));
      expect((await db.select(db.assetBlobs).get()).single.refCount, 1);
      final cards = await db.select(db.flashcards).get();
      expect(cards, hasLength(1));
      expect(cards.single.cardType, 'clip');
      final dicts = await db.select(db.dictationItems).get();
      expect(dicts, hasLength(1));
      expect(dicts.single.sourceKind, 'intensive');

      final secondRes = await repo.createClip(
        mediaId: 'm-1',
        sourceUri: '/tmp/clip_src.mp4',
        languageCode: 'en',
        title: 'Dark matter clip copy',
        startMs: 1000,
        endMs: 11000,
        transcriptText: 'To take on board our new dark matter cartographer.',
      );
      expect(secondRes.isOk, isTrue);
      final blobs = await db.select(db.assetBlobs).get();
      expect(blobs, hasLength(1));
      expect(blobs.single.refCount, 2);

      await sub.cancel();
    });
  });
}
