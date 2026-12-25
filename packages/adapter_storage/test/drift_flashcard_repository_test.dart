import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:engine_srs/engine_srs.dart';
import 'package:test/test.dart';

void _registerSchedulerDbSuite(
  String name,
  ReviewSchedulerPort Function() createScheduler,
) {
  final baseNow = DateTime.utc(2026, 6, 1, 8, 0).millisecondsSinceEpoch;

  test('$name via DriftFlashcardRepository preserves mistake pool and non-scoring postponeCard', () async {
    final db = EchoDatabase.inMemory();
    final bus = DomainEventBus();
    final repo = DriftFlashcardRepository(
      db: db,
      eventBus: bus,
      scheduler: createScheduler(),
    );
    addTearDown(() async {
      await bus.dispose();
      await db.close();
    });

    await db.into(db.flashcards).insert(
          FlashcardsCompanion.insert(
            id: 'c1',
            languageCode: 'en',
            cardType: 'word',
            frontText: 'resilient',
            contextSentence: const Value('Stay resilient under pressure.'),
            dueAt: baseNow,
            updatedAt: baseNow,
          ),
        );

    final postponedDue = baseNow + const Duration(days: 3650).inMilliseconds;
    final postponeRes = await repo.postponeCard(
      cardId: 'c1',
      dueAtMs: postponedDue,
      nowMs: baseNow,
    );
    expect(postponeRes.isOk, isTrue);
    expect(postponeRes.valueOrNull!.dueAt, postponedDue);
    expect(postponeRes.valueOrNull!.reps, 0);
    expect(postponeRes.valueOrNull!.lapses, 0);
    expect(postponeRes.valueOrNull!.fsrsStability, 0.0);
    expect(postponeRes.valueOrNull!.fsrsDifficulty, 0.0);
    expect(await db.select(db.reviewLogs).get(), isEmpty);

    final forgotRes = await repo.reviewCard(
      cardId: 'c1',
      rating: ReviewRating.forgot,
      elapsedMs: 1200,
      nowMs: baseNow,
    );
    expect(forgotRes.isOk, isTrue);
    expect(forgotRes.valueOrNull!.lapses, 1);

    final mistakes = await (db.select(db.dictationItems)
          ..where((t) => t.sourceKind.equals('mistake')))
        .get();
    expect(mistakes, hasLength(1));
    expect(mistakes.single.sentenceText, 'Stay resilient under pressure.');

    final easyRes = await repo.reviewCard(
      cardId: 'c1',
      rating: ReviewRating.easy,
      elapsedMs: 800,
      nowMs: baseNow,
    );
    expect(easyRes.isOk, isTrue);

    final loaded = (await repo.loadCards(
      languageCode: 'en',
      statusFilter: FlashcardStatusFilter.all,
      nowMs: baseNow,
    ))
        .valueOrNull!;
    expect(loaded, hasLength(1));
    expect(loaded.single.scheduleDisplay.isNew, isFalse);
    expect(loaded.single.scheduleDisplay.dueAtMs, easyRes.valueOrNull!.dueAt);
  });
}

void main() {
  _registerSchedulerDbSuite(
    'FsrsReviewScheduler',
    () => const FsrsReviewScheduler(),
  );
  _registerSchedulerDbSuite(
    'FixedIntervalReviewScheduler',
    () => const FixedIntervalReviewScheduler(),
  );

  group('DriftFlashcardRepository (#14)', () {
    late EchoDatabase db;
    late CasAssetStore casStore;
    late DomainEventBus eventBus;
    late DriftFlashcardRepository repo;

    setUp(() {
      db = EchoDatabase.inMemory();
      casStore = CasAssetStore(db: db);
      eventBus = DomainEventBus();
      repo = DriftFlashcardRepository(
        db: db,
        casStore: casStore,
        eventBus: eventBus,
      );
    });

    tearDown(() async {
      await eventBus.dispose();
      await db.close();
    });

    Future<void> seedCard({
      required String id,
      required String lang,
      required String cardType,
      required String frontText,
      String status = 'active',
      String? mediaId,
      String? clipId,
      String? contextSentence,
      String? audioBlobHash,
      int? dueAtMs,
    }) async {
      final now = DateTime.utc(2026, 5, 1, 9, 0).millisecondsSinceEpoch;
      await db.into(db.flashcards).insert(
            FlashcardsCompanion.insert(
              id: id,
              languageCode: lang,
              cardType: cardType,
              frontText: frontText,
              backMeaning: Value('$frontText meaning'),
              contextSentence: Value(contextSentence),
              mediaId: Value(mediaId),
              clipId: Value(clipId),
              audioBlobHash: Value(audioBlobHash),
              status: Value(status),
              dueAt: dueAtMs ?? now,
              updatedAt: now,
            ),
          );
    }

    test('strictly isolates flashcards by language_code and category',
        () async {
      final now = DateTime.utc(2026, 5, 1, 9, 0).millisecondsSinceEpoch;
      await seedCard(
        id: 'en-word',
        lang: 'en',
        cardType: 'word',
        frontText: 'cartographer',
        dueAtMs: now,
      );
      await seedCard(
        id: 'en-sub',
        lang: 'en',
        cardType: 'subtitle',
        frontText: 'Welcome aboard.',
        dueAtMs: now,
      );
      await seedCard(
        id: 'en-clip',
        lang: 'en',
        cardType: 'clip',
        frontText: 'Intro Clip',
        contextSentence: 'Look at this adorable creature.',
        dueAtMs: now,
      );
      await seedCard(
        id: 'ja-word',
        lang: 'ja',
        cardType: 'word',
        frontText: 'かたつむり',
        dueAtMs: now,
      );

      final enAll = await repo.loadCards(
        languageCode: 'en',
        statusFilter: FlashcardStatusFilter.all,
        nowMs: now,
      );
      expect(enAll.isOk, isTrue);
      expect(
        enAll.valueOrNull!.map((e) => e.card.id),
        containsAll(<String>['en-word', 'en-sub', 'en-clip']),
      );
      expect(
        enAll.valueOrNull!.any((e) => e.card.languageCode == 'ja'),
        isFalse,
      );

      final jaOnly = await repo.loadCards(
        languageCode: 'ja',
        statusFilter: FlashcardStatusFilter.all,
        nowMs: now,
      );
      expect(jaOnly.valueOrNull, hasLength(1));
      expect(jaOnly.valueOrNull!.single.card.id, 'ja-word');

      final clipOnly = await repo.loadCards(
        languageCode: 'en',
        category: FlashcardCategory.clip,
        statusFilter: FlashcardStatusFilter.dueToday,
        nowMs: now,
      );
      expect(clipOnly.valueOrNull, hasLength(1));
      expect(clipOnly.valueOrNull!.single.card.id, 'en-clip');
    });

    test('postpone keeps the card and removes a 3650-day card from today queue',
        () async {
      final now = DateTime.utc(2026, 5, 1, 9, 0).millisecondsSinceEpoch;
      await seedCard(
        id: 'postponed-card',
        lang: 'en',
        cardType: 'word',
        frontText: 'postponed',
        dueAtMs: now,
      );
      final postponedUntil = now + const Duration(days: 3650).inMilliseconds;

      final result = await repo.postponeCard(
        cardId: 'postponed-card',
        dueAtMs: postponedUntil,
        nowMs: now,
      );

      expect(result.isOk, isTrue);
      expect(result.valueOrNull!.dueAt, postponedUntil);
      expect(result.valueOrNull!.reps, 0);
      expect(result.valueOrNull!.lapses, 0);
      expect(await db.select(db.reviewLogs).get(), isEmpty);

      final due = await repo.loadCards(
        languageCode: 'en',
        statusFilter: FlashcardStatusFilter.dueToday,
        nowMs: now,
      );
      expect(due.valueOrNull, isEmpty);

      final all = await repo.loadCards(
        languageCode: 'en',
        statusFilter: FlashcardStatusFilter.all,
        nowMs: now,
      );
      expect(all.valueOrNull, hasLength(1));
      expect(all.valueOrNull!.single.card.id, 'postponed-card');
    });

    test(
        'reviewCard records review_logs, emits event, and feeds Dictation mistake pool on Forgot',
        () async {
      final now = DateTime.utc(2026, 5, 1, 9, 0).millisecondsSinceEpoch;
      final blob = (await casStore.putBytes(
        bytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
        mimeType: 'audio/mp4',
        extension: 'm4a',
      ))
          .valueOrNull!;
      await db.into(db.clips).insert(
            ClipsCompanion.insert(
              id: 'clip-detached',
              mediaId: const Value(null),
              languageCode: 'en',
              title: 'Detached Clip',
              startMs: 1000,
              endMs: 3500,
              transcriptJson: '{"text":"Hold on tight!"}',
              audioBlobHash: blob.sha256,
              isSourceDetached: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await seedCard(
        id: 'card-1',
        lang: 'en',
        cardType: 'clip',
        frontText: 'Detached Clip',
        clipId: 'clip-detached',
        contextSentence: 'Hold on tight!',
        audioBlobHash: blob.sha256,
        dueAtMs: now,
      );

      final loadedBefore = await repo.loadCards(
        languageCode: 'en',
        statusFilter: FlashcardStatusFilter.dueToday,
        nowMs: now,
      );
      expect(loadedBefore.valueOrNull!.single.isSourceDetached, isTrue);

      final events = <FlashcardReviewedEvent>[];
      final sub = eventBus.on<FlashcardReviewedEvent>().listen(events.add);

      final forgotRes = await repo.reviewCard(
        cardId: 'card-1',
        rating: FsrsRating.forgot,
        elapsedMs: 1500,
        nowMs: now,
      );
      await pumpEventQueue();
      await sub.cancel();

      expect(forgotRes.isOk, isTrue);
      expect(forgotRes.valueOrNull!.lapses, 1);
      expect(events, hasLength(1));
      expect(events.single.rating, 1);

      final logs = await db.select(db.reviewLogs).get();
      expect(logs, hasLength(1));
      expect(logs.single.sourceModule, 'flashcard');
      expect(logs.single.rating, 1);

      final mistakes = await (db.select(db.dictationItems)
            ..where((t) => t.sourceKind.equals('mistake')))
          .get();
      expect(mistakes, hasLength(1));
      expect(mistakes.single.sentenceText, 'Hold on tight!');
      expect(mistakes.single.audioBlobHash, blob.sha256);
      expect(mistakes.single.mistakeCount, 1);

      final easyRes = await repo.reviewCard(
        cardId: 'card-1',
        rating: FsrsRating.easy,
        nowMs: now,
      );
      expect(easyRes.isOk, isTrue);

      final dueAfterEasy = await repo.loadCards(
        languageCode: 'en',
        statusFilter: FlashcardStatusFilter.dueToday,
        nowMs: now,
      );
      expect(dueAfterEasy.valueOrNull, isEmpty);
    });

    test('persists settings, supports archive, edit note, and delete',
        () async {
      final now = DateTime.utc(2026, 5, 1, 9, 0).millisecondsSinceEpoch;
      await seedCard(
        id: 'c-edit',
        lang: 'en',
        cardType: 'word',
        frontText: 'eloquent',
        dueAtMs: now,
      );

      await repo.editCardNote('c-edit', 'able to express clearly');
      await repo.setArchived('c-edit', archived: true);

      final archivedList = await repo.loadCards(
        languageCode: 'en',
        statusFilter: FlashcardStatusFilter.archived,
        nowMs: now,
      );
      expect(archivedList.valueOrNull, hasLength(1));
      expect(
        archivedList.valueOrNull!.single.card.backMeaning,
        'able to express clearly',
      );

      final del = await repo.deleteCard('c-edit');
      expect(del.isOk, isTrue);
      expect(
        (await repo.loadCards(
          languageCode: 'en',
          statusFilter: FlashcardStatusFilter.all,
          nowMs: now,
        ))
            .valueOrNull,
        isEmpty,
      );

      const settings = FlashcardSettings(
        defaultViewMode: FlashcardViewMode.list,
        autoPlayAudio: false,
        englishAccentTag: 'en-US',
        audioSpeed: 0.75,
      );
      await repo.saveSettings(settings);
      final restored = (await repo.loadSettings()).valueOrNull!;
      expect(restored.defaultViewMode, FlashcardViewMode.list);
      expect(restored.autoPlayAudio, isFalse);
      expect(restored.englishAccentTag, 'en-US');
      expect(restored.audioSpeed, 0.75);
    });
  });
}
