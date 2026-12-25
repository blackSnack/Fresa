import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart'
    show FakePronunciationSpeaker;
import 'package:engine_srs/engine_srs.dart'
    show FixedIntervalReviewScheduler, FsrsReviewScheduler, ReviewSchedulerPort;
import 'package:feature_flashcards/feature_flashcards.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_flashcard_ports.dart';

void main() {
  late InMemoryAppSettingStorePort settingsStore;
  late InMemoryCasAssetStorePort casStore;
  late DomainEventBus eventBus;
  late InMemoryFlashcardRepository repository;

  void initStores({ReviewSchedulerPort? reviewScheduler}) {
    settingsStore = InMemoryAppSettingStorePort();
    casStore = InMemoryCasAssetStorePort();
    eventBus = DomainEventBus();
    repository = InMemoryFlashcardRepository(
      scheduler: reviewScheduler ?? const FsrsReviewScheduler(),
      eventBus: eventBus,
    );
  }

  setUp(() {
    initStores();
  });

  tearDown(() async {
    await eventBus.dispose();
  });

  Widget wrapView({
    JumpToSourceCallback? onJumpToSource,
    PlayAudioBytesCallback? onPlayAudioBytes,
    bool isCardMode = true,
    DeviceClass deviceClass = const DeviceClass(
      os: HostOperatingSystem.windows,
      formFactor: DeviceFormFactor.desktop,
      orientation: ScreenOrientation.landscape,
    ),
  }) {
    return ProviderScope(
      overrides: <Override>[
        flashcardsAppSettingStoreProvider.overrideWithValue(settingsStore),
        flashcardsEventBusProvider.overrideWithValue(eventBus),
        flashcardsCasAssetStoreProvider.overrideWithValue(casStore),
        flashcardsPronunciationProvider
            .overrideWithValue(FakePronunciationSpeaker()),
        flashcardRepositoryProvider.overrideWithValue(repository),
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

    repository.seedCard(
      FlashcardRecord(
        id: 'card-clip',
        languageCode: 'en',
        cardType: 'clip',
        frontText: 'Adrenaline Clip',
        backMeaning: '保持镇定，不要惊慌',
        contextSentence: 'Do not panic now.',
        mediaId: detachedClip ? null : 'm1',
        clipId: 'clip-1',
        timestampMs: 5000,
        audioBlobHash: blob.sha256,
        dueAt: dueAt,
        updatedAt: now,
      ),
      isSourceDetached: detachedClip,
    );

    repository.seedCard(
      FlashcardRecord(
        id: 'card-word',
        languageCode: 'en',
        cardType: 'word',
        frontText: 'eloquent',
        backMeaning: 'adj. 雄辩的；有说服力的',
        cefrLevel: 'C1',
        mediaId: detachedClip ? null : 'm1',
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
      expect(repository.cards.containsKey('card-word'), isTrue);
    });

    testWidgets(
        'settings opens the V6 mobile bottom sheet and persists via AppSettingStorePort',
        (tester) async {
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
        find.descendant(
          of: find.byKey(const ValueKey<String>('fc_setting_sidebar_network')),
          matching: find.byType(Switch),
        ),
      );
      await tester.pumpAndSettle();
      final raw = settingsStore.values[FlashcardSettings.settingsKey];
      expect(raw, isNotNull);
      final decoded = jsonDecode(raw!) as Map<String, dynamic>;
      expect(decoded['sidebarNetwork'], isTrue);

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
      expect(repository.mistakeItems, isNotEmpty);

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
      await eventBus.dispose();
      initStores(reviewScheduler: const FixedIntervalReviewScheduler());
      await seedSampleCards();
      final beforeReview = DateTime.now().toUtc().millisecondsSinceEpoch;

      await tester.pumpWidget(
        wrapView(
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

      final rowAfterEasy = repository.cards['card-word']!;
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
      expect(repository.mistakeItems, hasLength(1));
    });

    test('frozen FlashcardSettings unwired sidebar switches keep defaults', () {
      const defaults = FlashcardSettings();
      expect(defaults.autoPlayAudio, isTrue);
      expect(defaults.sidebarDelete, isTrue);
      expect(defaults.sidebarArchive, isTrue);
      expect(defaults.sidebarDefinition, isTrue);
      expect(defaults.sidebarNetwork, isFalse);
    });

    test('all flashcard port placeholders fail fast with UnboundPortError (Rule #11)', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        () => container.read(flashcardsAppSettingStoreProvider),
        throwsA(isA<UnboundPortError>()),
      );
      expect(
        () => container.read(flashcardsEventBusProvider),
        throwsA(isA<UnboundPortError>()),
      );
      expect(
        () => container.read(flashcardsCasAssetStoreProvider),
        throwsA(isA<UnboundPortError>()),
      );
      expect(
        () => container.read(flashcardsPronunciationProvider),
        throwsA(isA<UnboundPortError>()),
      );
      expect(
        () => container.read(flashcardRepositoryProvider),
        throwsA(isA<UnboundPortError>()),
      );
    });
  });
}
