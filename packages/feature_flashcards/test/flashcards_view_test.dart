import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:engine_srs/engine_srs.dart'
    show
        FixedIntervalReviewScheduler,
        FsrsReviewScheduler,
        ReviewSchedulerPort,
        reviewSchedulerPortProvider;
import 'package:feature_flashcards/feature_flashcards.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late EchoDatabase db;
  late CasAssetStore casStore;
  late DomainEventBus eventBus;

  setUp(() {
    db = EchoDatabase.inMemory();
    casStore = CasAssetStore(db: db);
    eventBus = DomainEventBus();
  });

  tearDown(() async {
    await eventBus.dispose();
    await db.close();
  });

  Widget wrapView({
    JumpToSourceCallback? onJumpToSource,
    PlayAudioBytesCallback? onPlayAudioBytes,
    ReviewSchedulerPort? reviewScheduler,
    bool isCardMode = true,
    DeviceClass deviceClass = const DeviceClass(
      os: HostOperatingSystem.windows,
      formFactor: DeviceFormFactor.desktop,
      orientation: ScreenOrientation.landscape,
    ),
  }) {
    return ProviderScope(
      overrides: <Override>[
        flashcardsDatabaseProvider.overrideWithValue(db),
        flashcardsEventBusProvider.overrideWithValue(eventBus),
        flashcardsCasAssetStoreProvider.overrideWithValue(casStore),
        reviewSchedulerPortProvider.overrideWithValue(
          reviewScheduler ?? const FsrsReviewScheduler(),
        ),
        flashcardCategoryProvider.overrideWith((_) => FlashcardCategory.word),
        flashcardIsCardModeProvider.overrideWith((_) => isCardMode),
      ],
      child: EchoDeviceClassScope(
        deviceClass: deviceClass,
        child: MaterialApp(
          theme: ThemeData.light().copyWith(
            extensions: <ThemeExtension<dynamic>>[EchoStyleRegistry.cobaltLight],
          ),
          home: Scaffold(
            body: FlashcardsView(
              onJumpToSource: onJumpToSource,
              onPlayAudioBytes: onPlayAudioBytes,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> seedSampleCards({
    bool detachedClip = false,
    bool postponed = false,
  }) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final dueAt =
        postponed ? now + const Duration(days: 3650).inMilliseconds : now;
    final blob = (await casStore.putBytes(
      bytes: Uint8List.fromList(<int>[9, 8, 7, 6, 5]),
      mimeType: 'audio/mp4',
      extension: 'm4a',
    ))
        .valueOrNull!;

    if (!detachedClip) {
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm1',
              mediaType: 'video',
              title: 'Attached Movie',
              sourceScheme: 'local',
              sourceUri: '/tmp/attached.mp4',
              updatedAt: now,
            ),
          );
    }

    await db.into(db.clips).insert(
          ClipsCompanion.insert(
            id: 'clip-1',
            mediaId: Value(detachedClip ? null : 'm1'),
            languageCode: 'en',
            title: 'Adrenaline Clip',
            startMs: 5000,
            endMs: 9000,
            transcriptJson: '{"text":"Do not panic now."}',
            audioBlobHash: blob.sha256,
            isSourceDetached: Value(detachedClip),
            createdAt: now,
            updatedAt: now,
          ),
        );

    await db.into(db.flashcards).insert(
          FlashcardsCompanion.insert(
            id: 'card-clip',
            languageCode: 'en',
            cardType: 'clip',
            frontText: 'Adrenaline Clip',
            backMeaning: const Value('保持镇定，不要惊慌'),
            contextSentence: const Value('Do not panic now.'),
            mediaId: Value(detachedClip ? null : 'm1'),
            clipId: const Value('clip-1'),
            timestampMs: const Value(5000),
            audioBlobHash: Value(blob.sha256),
            dueAt: dueAt,
            updatedAt: now,
          ),
        );

    await db.into(db.flashcards).insert(
          FlashcardsCompanion.insert(
            id: 'card-word',
            languageCode: 'en',
            cardType: 'word',
            frontText: 'eloquent',
            backMeaning: const Value('adj. 雄辩的；有说服力的'),
            cefrLevel: const Value('C1'),
            mediaId: Value(detachedClip ? null : 'm1'),
            dueAt: dueAt,
            updatedAt: now,
          ),
        );
  }

  group('FlashcardsView remediation (#37)', () {
    testWidgets('keeps only confirmed review controls on phone and desktop',
        (tester) async {
      await seedSampleCards();

      for (final scenario in const <({Size size, DeviceClass device})>[
        (
          size: Size(390, 844),
          device: DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.phone,
            orientation: ScreenOrientation.portrait,
          ),
        ),
        (
          size: Size(1280, 800),
          device: DeviceClass(
            os: HostOperatingSystem.windows,
            formFactor: DeviceFormFactor.desktop,
            orientation: ScreenOrientation.landscape,
          ),
        ),
      ]) {
        await tester.binding.setSurfaceSize(scenario.size);
        await tester.pumpWidget(wrapView(deviceClass: scenario.device));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey<String>('flashcard_action_more')),
            findsNothing);
        expect(find.byKey(const ValueKey<String>('flashcard_action_easy')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('flashcard_action_flip')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('flashcard_action_forgot')),
            findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('flashcard_action_source_thumb')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey<String>('fc_cat_all')), findsNothing);
        expect(
            find.byKey(const ValueKey<String>('fc_cat_word')), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('fc_cat_subtitle')),
          findsOneWidget,
        );
        expect(
            find.byKey(const ValueKey<String>('fc_cat_clip')), findsOneWidget);
      }
      addTearDown(() => tester.binding.setSurfaceSize(null));
    });

    testWidgets('delete action sits at the card top-right, not in the footer',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await seedSampleCards();
      await tester.pumpWidget(wrapView());
      await tester.pumpAndSettle();

      final card = find.byKey(const ValueKey<String>('flashcard_stage_card'));
      final delete =
          find.byKey(const ValueKey<String>('flashcard_action_delete'));
      final footer = find.byKey(const ValueKey<String>('flashcard_footer_bar'));
      expect(card, findsOneWidget);
      expect(delete, findsOneWidget);
      expect(find.descendant(of: footer, matching: delete), findsNothing);

      final cardRect = tester.getRect(card);
      final deleteRect = tester.getRect(delete);
      final dueBadge = find.byKey(const ValueKey<String>('flashcard_due_badge'));
      expect(find.text('待复习 · 新卡'), findsOneWidget);
      final dueRect = tester.getRect(dueBadge);
      expect(deleteRect.top, lessThan(cardRect.top + 60));
      expect(deleteRect.right, lessThanOrEqualTo(cardRect.right));
      expect(dueRect.right, lessThan(deleteRect.left));
      expect(
        (dueRect.center.dy - deleteRect.center.dy).abs(),
        lessThanOrEqualTo(2.0),
      );

      await tester
          .tap(find.byKey(const ValueKey<String>('flashcard_action_flip')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('flashcard_back_meaning')),
          findsOneWidget);
      expect(delete, findsOneWidget);
      final flippedDeleteRect = tester.getRect(delete);
      expect(flippedDeleteRect.top, lessThan(cardRect.top + 60));
    });

    testWidgets(
        '3650-day postponed cards leave the review queue without a 1 / 1 scorable card',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await seedSampleCards(postponed: true);
      await tester.pumpWidget(
        wrapView(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.phone,
            orientation: ScreenOrientation.portrait,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('flashcard_empty_state')),
          findsOneWidget);
      expect(find.text('1 / 1'), findsNothing);
      expect(
        await (db.select(db.flashcards)
              ..where((table) => table.id.equals('card-word')))
            .get(),
        hasLength(1),
      );
    });

    testWidgets('settings opens the V6 mobile bottom sheet', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await seedSampleCards();
      await tester.pumpWidget(
        wrapView(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.phone,
            orientation: ScreenOrientation.portrait,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('flashcard_settings_btn')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsNothing);
      expect(find.text('闪卡设置'), findsOneWidget);
      expect(find.text('显示模式'), findsOneWidget);
      expect(find.text('卡片'), findsOneWidget);
      expect(find.text('列表'), findsOneWidget);
      expect(find.text('自动播放发音'), findsOneWidget);
      expect(find.text('边栏 · 删除'), findsOneWidget);
      expect(find.text('边栏 · 归档'), findsOneWidget);
      expect(find.text('边栏 · 定义'), findsOneWidget);
      expect(find.text('边栏 · 网络'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('fc_settings_close_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('闪卡设置'), findsNothing);
    });

    testWidgets(
        'Space flips the 3D card, category tabs filter, Easy finishes queue',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await seedSampleCards();

      await tester.pumpWidget(wrapView());
      await tester.pumpAndSettle();

      // Switch to the plain 单词 tab -> shows eloquent
      await tester.tap(find.byKey(const ValueKey<String>('fc_cat_word')));
      await tester.pumpAndSettle();
      expect(find.text('eloquent'), findsWidgets);

      // Flip with Space key on desktop
      expect(find.byKey(const ValueKey<String>('flashcard_back_meaning')),
          findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('flashcard_back_meaning')),
          findsOneWidget);

      // Source jumping is intentionally removed from the review surface; the
      // card keeps only confirmed flip, rating, and pronunciation actions.
      expect(
        find.byKey(const ValueKey<String>('flashcard_action_source_thumb')),
        findsNothing,
      );

      // Rate Forgot once (feeds mistake pool), then Easy clears word queue
      await tester
          .tap(find.byKey(const ValueKey<String>('flashcard_action_forgot')));
      await tester.pumpAndSettle();
      expect(
        await (db.select(db.dictationItems)
              ..where((t) => t.sourceKind.equals('mistake')))
            .get(),
        isNotEmpty,
      );

      await tester
          .tap(find.byKey(const ValueKey<String>('flashcard_action_easy')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('flashcard_empty_state')),
          findsOneWidget);
    });

    testWidgets(
        'detached clip card plays CAS audio and shows the V6 standalone-source notice',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await seedSampleCards(detachedClip: true);

      Uint8List? playedBytes;
      await tester.pumpWidget(
        wrapView(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.phone,
            orientation: ScreenOrientation.portrait,
          ),
          onPlayAudioBytes: (bytes, _) async => playedBytes = bytes,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('fc_cat_clip')));
      await tester.pumpAndSettle();

      await tester
          .tap(find.byKey(const ValueKey<String>('flashcard_play_audio_btn')));
      await tester.pumpAndSettle();
      expect(playedBytes, isNotNull);
      expect(playedBytes!, <int>[9, 8, 7, 6, 5]);

      expect(
        find.byKey(const ValueKey<String>('flashcard_action_source_thumb')),
        findsNothing,
      );
    });

    testWidgets(
        'wide desktop review stage hides right-side queue panel per V7 v6',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await seedSampleCards();

      await tester.pumpWidget(wrapView());
      await tester.pumpAndSettle();

      expect(find.text('今日复习队列'), findsNothing);
      expect(find.text('全部闪卡队列'), findsNothing);
    });

    testWidgets(
        'swapping reviewSchedulerPortProvider updates displayed interval and persisted dueAt without UI changes',
        (tester) async {
      await seedSampleCards();
      final beforeReview = DateTime.now().toUtc().millisecondsSinceEpoch;

      await tester.pumpWidget(
        wrapView(
          reviewScheduler: const FixedIntervalReviewScheduler(),
          isCardMode: false,
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.phone,
            orientation: ScreenOrientation.portrait,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open the single word card from list view.
      await tester.tap(
        find.byKey(const ValueKey<String>('fc_queue_item_card-word')),
      );
      await tester.pumpAndSettle();
      expect(find.text('待复习 · 新卡'), findsOneWidget);

      await tester
          .tap(find.byKey(const ValueKey<String>('flashcard_action_easy')));
      await tester.pumpAndSettle();

      final rowAfterEasy = await (db.select(db.flashcards)
            ..where((t) => t.id.equals('card-word')))
          .getSingle();
      final deltaDays =
          (rowAfterEasy.dueAt - beforeReview) / Duration.millisecondsPerDay;
      // FixedIntervalReviewScheduler first step is 1 day (distinct from FSRS 4 days).
      expect(deltaDays, greaterThanOrEqualTo(0.95));
      expect(deltaDays, lessThan(1.5));

      // Switch filter to 全部 and verify the algorithm-agnostic display badge.
      await tester.tap(find.byKey(const ValueKey<String>('fc_filter_menu')));
      await tester.pumpAndSettle();
      expect(find.text('待复习 · 固定 1 天'), findsOneWidget);

      // Rate Forgot and verify relearning badge + mistake pool entry.
      await tester
          .tap(find.byKey(const ValueKey<String>('flashcard_action_forgot')));
      await tester.pumpAndSettle();
      expect(find.text('待复习 · 重学'), findsOneWidget);
      expect(
        await (db.select(db.dictationItems)
              ..where((t) => t.sourceKind.equals('mistake')))
            .get(),
        hasLength(1),
      );
    });

    test('frozen FlashcardSettings unwired sidebar switches keep defaults', () {
      const defaults = FlashcardSettings();
      expect(defaults.autoPlayAudio, isTrue);
      expect(defaults.sidebarDelete, isTrue);
      expect(defaults.sidebarArchive, isTrue);
      expect(defaults.sidebarDefinition, isTrue);
      expect(defaults.sidebarNetwork, isFalse);
    });
  });
}
