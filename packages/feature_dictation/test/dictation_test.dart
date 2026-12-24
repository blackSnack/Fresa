import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:engine_language/engine_language.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('DictationGrader loose grading & diff (#15)', () {
    test('ignores case, punctuation, and missing apostrophes', () {
      expect(DictationGrader.isWordMatchLoose('dont', "don't"), isTrue);
      expect(DictationGrader.isWordMatchLoose('its', "It's"), isTrue);
      expect(DictationGrader.isWordMatchLoose('HELLO!', 'hello'), isTrue);
      expect(DictationGrader.isWordMatchLoose('wont', 'won’t'), isTrue);
      expect(DictationGrader.isWordMatchLoose('walk', 'run'), isFalse);
      expect(DictationGrader.isWordMatchLoose('', 'hello'), isFalse);
    });

    test('tokenizes sentence preserving pre-filled punctuation slots', () {
      final slots =
          DictationGrader.tokenizeSentenceForSlots("Wait, don't run!");
      expect(slots, hasLength(3));
      expect(slots[0].word, 'Wait');
      expect(slots[0].trailingPunctuation, ',');
      expect(slots[1].word, "don't");
      expect(slots[1].trailingPunctuation, '');
      expect(slots[2].word, 'run');
      expect(slots[2].trailingPunctuation, '!');
    });

    test('computes word-level diff for full-sentence blind mode', () {
      final diff = DictationGrader.diffFullSentence(
        'wait dont walk',
        "Wait, don't run!",
      );
      expect(diff, hasLength(3));
      expect(diff[0].status, WordDiffStatus.correct);
      expect(diff[1].status, WordDiffStatus.correct);
      expect(diff[2].status, WordDiffStatus.wrong);
      expect(diff[2].expected, 'run');
      expect(diff[2].typed, 'walk');
    });
  });

  group('DictationScheduler 3-source filtering & persistence (#15)', () {
    late EchoDatabase db;
    late CasAssetStore casStore;
    late DictationScheduler scheduler;

    setUp(() {
      db = EchoDatabase.inMemory();
      casStore = CasAssetStore(db: db);
      scheduler = DictationScheduler(db: db);
    });

    tearDown(() async {
      await db.close();
    });

    Future<String> seedBlob() async {
      final res = await casStore.putBytes(
        bytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
        mimeType: 'audio/mp4',
        extension: 'm4a',
      );
      return res.valueOrNull!.sha256;
    }

    test(
        'respects language isolation, 3 source toggles, media exclusions, detached clips, and batchSize',
        () async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final hash = await seedBlob();

      // Media m1 (included) & m2 (will exclude)
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm1',
              mediaType: 'video',
              title: 'Included Media',
              sourceScheme: 'local',
              sourceUri: '/tmp/m1.mp4',
              updatedAt: now,
            ),
          );
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm2',
              mediaType: 'video',
              title: 'Excluded Media',
              sourceScheme: 'local',
              sourceUri: '/tmp/m2.mp4',
              updatedAt: now,
            ),
          );

      // Source 1: clip card (attached m2 - excluded) + detached clip card (mediaId null - KEPT)
      await db.into(db.flashcards).insert(
            FlashcardsCompanion.insert(
              id: 'fc-m2',
              languageCode: 'en',
              cardType: 'clip',
              frontText: 'Excluded Clip',
              contextSentence: const Value('Do not pick me.'),
              mediaId: const Value('m2'),
              dueAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.flashcards).insert(
            FlashcardsCompanion.insert(
              id: 'fc-detached',
              languageCode: 'en',
              cardType: 'clip',
              frontText: 'Detached Clip',
              contextSentence: const Value("Hold on, don't fall."),
              mediaId: const Value(null),
              audioBlobHash: Value(hash),
              dueAt: now,
              updatedAt: now,
            ),
          );

      // Source 2: intensive cue in EN (m1) and JA (should stay isolated)
      await db.into(db.dictationItems).insert(
            DictationItemsCompanion.insert(
              id: 'int-en',
              languageCode: 'en',
              sourceKind: 'intensive',
              mediaId: const Value('m1'),
              sentenceText: 'We welcome aboard the navigator.',
              updatedAt: now,
            ),
          );
      await db.into(db.dictationItems).insert(
            DictationItemsCompanion.insert(
              id: 'int-ja',
              languageCode: 'ja',
              sourceKind: 'intensive',
              sentenceText: 'おはようございます。',
              updatedAt: now,
            ),
          );

      // Source 3: mistake pool item
      await db.into(db.dictationItems).insert(
            DictationItemsCompanion.insert(
              id: 'mis-en',
              languageCode: 'en',
              sourceKind: 'mistake',
              mediaId: const Value('m1'),
              sentenceText: 'Look at this adorable creature.',
              mistakeCount: const Value(2),
              updatedAt: now,
            ),
          );

      await scheduler.saveConfig(
        'en',
        const DictationDeckConfig(
          batchSize: 5,
          enableClipsAndFavorites: true,
          enableIntensiveCues: true,
          enableMistakePool: true,
          excludedMediaIds: <String>['m2'],
        ),
      );

      final batchRes = await scheduler.scheduleBatch('en');
      expect(batchRes.isOk, isTrue);
      final sentences =
          batchRes.valueOrNull!.map((e) => e.sentenceText).toList();
      expect(sentences, contains("Hold on, don't fall."));
      expect(sentences, contains('We welcome aboard the navigator.'));
      expect(sentences, contains('Look at this adorable creature.'));
      expect(sentences, isNot(contains('Do not pick me.')));
      expect(sentences, isNot(contains('おはようございます。')));

      // Toggle off mistake & clips -> only intensive
      await scheduler.saveConfig(
        'en',
        const DictationDeckConfig(
          batchSize: 5,
          enableClipsAndFavorites: false,
          enableIntensiveCues: true,
          enableMistakePool: false,
          excludedMediaIds: <String>['m2'],
        ),
      );
      final intOnly = (await scheduler.scheduleBatch('en')).valueOrNull!;
      expect(intOnly.map((e) => e.sentenceText),
          <String>['We welcome aboard the navigator.']);
    });

    test(
        'recordAttempt writes dictation review_logs, populates mistake pool, and saves missed words',
        () async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.dictationItems).insert(
            DictationItemsCompanion.insert(
              id: 'd-item-1',
              languageCode: 'en',
              sourceKind: 'intensive',
              sentenceText: 'Eloquent speakers inspire courage.',
              translationText: const Value('雄辩的演讲者鼓舞勇气。'),
              updatedAt: now,
            ),
          );

      final batch = (await scheduler.scheduleBatch('en')).valueOrNull!;
      expect(batch, hasLength(1));

      final logRes = await scheduler.recordAttempt(
        item: batch.single,
        wasCorrect: false,
        elapsedMs: 4200,
      );
      expect(logRes.isOk, isTrue);

      final logs = await db.select(db.reviewLogs).get();
      expect(logs, hasLength(1));
      expect(logs.single.sourceModule, 'dictation');
      expect(logs.single.rating, 1);

      final mistakes = await (db.select(db.dictationItems)
            ..where((t) => t.sourceKind.equals('mistake')))
          .get();
      expect(mistakes, hasLength(1));
      expect(
          mistakes.single.sentenceText, 'Eloquent speakers inspire courage.');

      final savedRes = await scheduler.saveMissedWordsToFlashcards(
        languageCode: 'en',
        words: const <String>['eloquent', 'courage'],
        contextSentence: 'Eloquent speakers inspire courage.',
      );
      expect(savedRes.isOk, isTrue);
      expect(savedRes.valueOrNull, 2);

      final wordCards = await (db.select(db.flashcards)
            ..where(
                (t) => t.cardType.equals('word') & t.status.equals('active')))
          .get();
      expect(wordCards.map((c) => c.frontText),
          containsAll(<String>['eloquent', 'courage']));
    });
  });

  group('DictationTabView minimalist entry & Zen typewriter (#15)', () {
    late EchoDatabase db;

    setUp(() {
      db = EchoDatabase.inMemory();
    });

    tearDown(() async {
      await db.close();
    });

    Widget wrapDictation({
      CefrLevel level = CefrLevel.b1,
      VoidCallback? onOpenLibrary,
      VoidCallback? onOpenSettings,
      DeviceClass deviceClass = const DeviceClass(
        os: HostOperatingSystem.windows,
        formFactor: DeviceFormFactor.desktop,
        orientation: ScreenOrientation.landscape,
      ),
    }) {
      return ProviderScope(
        overrides: <Override>[
          dictationDatabaseProvider.overrideWithValue(db),
          dictationCefrLevelProvider.overrideWith((_) => level),
        ],
        child: EchoDeviceClassScope(
          deviceClass: deviceClass,
          child: MaterialApp(
            theme: ThemeData.light().copyWith(
              extensions: <ThemeExtension<dynamic>>[
                EchoStyleRegistry.cobaltLight
              ],
            ),
            home: Scaffold(
              body: DictationTabView(
                animateBreathing: false,
                onOpenLibrary: onOpenLibrary,
                onOpenSettings: onOpenSettings,
              ),
            ),
          ),
        ),
      );
    }

    testWidgets(
        'entry shows ONLY language+level and centered breathing Start button (no lists or checkboxes)',
        (tester) async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.dictationItems).insert(
            DictationItemsCompanion.insert(
              id: 'd1',
              languageCode: 'en',
              sourceKind: 'intensive',
              sentenceText: "Don't stop now.",
              updatedAt: now,
            ),
          );

      await tester.pumpWidget(wrapDictation());
      await tester.pumpAndSettle();

      expect(find.text('英语 · B1 中级'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('dictation_start_btn')),
          findsOneWidget);
      // Frozen invariant: NO deck preview list or checkboxes on entry page
      expect(find.byType(Checkbox), findsNothing);
      expect(find.byType(ListView), findsNothing);

      // Verify non-B1 CEFR descriptors do not hardcode "中级"
      final container = ProviderScope.containerOf(
        tester
            .element(find.byKey(const ValueKey<String>('dictation_start_btn'))),
      );
      container.read(dictationCefrLevelProvider.notifier).state = CefrLevel.a2;
      await tester.pumpAndSettle();
      expect(find.text('英语 · A2 初级'), findsOneWidget);

      container.read(dictationCefrLevelProvider.notifier).state = CefrLevel.c1;
      await tester.pumpAndSettle();
      expect(find.text('英语 · C1 高级'), findsOneWidget);
    });

    testWidgets('empty pool shows the muted pre-tap hint in the minimal entry',
        (tester) async {
      await tester.pumpWidget(wrapDictation());
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('dictation_empty_hint')),
          findsOneWidget);
      await tester
          .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('dictation_empty_hint')),
          findsOneWidget);
    });

    testWidgets(
        'Zen word-by-word slots, full-sentence diff, V6 summary and per-word flashcards',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.dictationItems).insert(
            DictationItemsCompanion.insert(
              id: 'd-good',
              languageCode: 'en',
              sourceKind: 'intensive',
              sentenceText: "Don't go!",
              updatedAt: now + 10,
            ),
          );
      await db.into(db.dictationItems).insert(
            DictationItemsCompanion.insert(
              id: 'd-wrong',
              languageCode: 'en',
              sourceKind: 'intensive',
              sentenceText: 'Stay brave.',
              updatedAt: now,
            ),
          );

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            dictationDatabaseProvider.overrideWithValue(db),
            dictationCefrLevelProvider.overrideWith((_) => CefrLevel.b1),
          ],
          child: Builder(
            builder: (ctx) {
              container = ProviderScope.containerOf(ctx);
              return EchoDeviceClassScope(
                deviceClass: const DeviceClass(
                  os: HostOperatingSystem.windows,
                  formFactor: DeviceFormFactor.desktop,
                  orientation: ScreenOrientation.landscape,
                ),
                child: MaterialApp(
                  theme: ThemeData.light().copyWith(
                    extensions: <ThemeExtension<dynamic>>[
                      EchoStyleRegistry.cobaltLight,
                    ],
                  ),
                  home: const Scaffold(
                    body: DictationTabView(animateBreathing: false),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter Zen Mode
      await tester
          .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
      await tester.pumpAndSettle();
      expect(container.read(dictationZenModeProvider), isTrue);
      final zenBodyRect = tester.getRect(
        find.byKey(const ValueKey<String>('dictation_zen_body_scroll')),
      );
      final audioRect = tester.getRect(
        find.byKey(const ValueKey<String>('dictation_replay_pill')),
      );
      expect(audioRect.top, greaterThan(zenBodyRect.top + 100));

      // V6 Zen controls: replay pill, hint, and next sentence.
      expect(find.byKey(const ValueKey<String>('dictation_replay_pill')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('dictation_tb_hint')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('dictation_tb_next')),
          findsOneWidget);
      expect(find.text('Tab 重播 · Ctrl+H 提示 · Enter 提交'), findsOneWidget);

      // Sentence 1 (d-good: "Don't go!"): type "dont " (loose apostrophe + Space), then "go "
      final wordField =
          find.byKey(const ValueKey<String>('dictation_word_input_field'));
      await tester.enterText(wordField, 'dont ');
      await tester.pumpAndSettle();
      await tester.enterText(wordField, 'go ');
      await tester.pumpAndSettle();

      // Now on Sentence 2 ("Stay brave."): switch to full-sentence blind mode via `...`
      await tester
          .tap(find.byKey(const ValueKey<String>('dictation_zen_more_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('整句盲打'));
      await tester.pumpAndSettle();

      // Type partially wrong sentence ("Stay quiet") and submit diff
      await tester.enterText(
        find.byKey(const ValueKey<String>('dictation_full_sentence_field')),
        'Stay quiet',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('dictation_diff_result')),
          findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('dictation_tb_next')));
      await tester.pumpAndSettle();

      // Summary screen shown with missed word `brave`
      expect(find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsOneWidget);
      expect(find.textContaining('brave'), findsWidgets);

      // Each missed word owns its own flashcard action.
      await tester.tap(
        find.byKey(
          const ValueKey<String>('dictation_save_missed_btn_brave'),
        ),
      );
      await tester.pumpAndSettle();
      final wordCards = await (db.select(db.flashcards)
            ..where((t) => t.cardType.equals('word')))
          .get();
      expect(wordCards.map((e) => e.frontText), contains('brave'));

      // Exit Zen Mode resets provider cleanly.
      await tester
          .tap(find.byKey(const ValueKey<String>('dictation_finish_btn')));
      await tester.pumpAndSettle();
      expect(container.read(dictationZenModeProvider), isFalse);
    });

    testWidgets(
        'wrong word followed by Space restores the active keyboard connection',
        (tester) async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.dictationItems).insert(
            DictationItemsCompanion.insert(
              id: 'd-focus-recovery',
              languageCode: 'en',
              sourceKind: 'intensive',
              sentenceText: 'Stay brave.',
              updatedAt: now,
            ),
          );

      await tester.pumpWidget(wrapDictation());
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('dictation_start_btn')),
      );
      await tester.pumpAndSettle();

      final field =
          find.byKey(const ValueKey<String>('dictation_word_input_field'));
      await tester.enterText(field, 'wron ');
      await tester.pump();
      await tester.pump();

      final textField = tester.widget<TextField>(field);
      expect(textField.focusNode?.hasFocus, isTrue);
      expect(textField.controller?.text, 'wron');

      // Send the next edit through the existing text-input connection without
      // tapping the field again. This is the exact user interaction that used
      // to be swallowed on Windows.
      tester.testTextInput.enterText('wrong');
      await tester.pump();
      expect(tester.widget<TextField>(field).controller?.text, 'wrong');

      // Clearing the whole word is another real desktop path; the next
      // character must still arrive without a second mouse click.
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(text: ''),
      );
      await tester.pump();
      await tester.pump();
      expect(tester.widget<TextField>(field).focusNode?.hasFocus, isTrue);
      tester.testTextInput.enterText('b');
      await tester.pump();
      expect(tester.widget<TextField>(field).controller?.text, 'b');
    });

    testWidgets(
        'hint placeholders are replaced from the first underscore, not appended after it',
        (tester) async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.dictationItems).insert(
            DictationItemsCompanion.insert(
              id: 'd-hint-cursor',
              languageCode: 'en',
              sourceKind: 'intensive',
              sentenceText: 'bright.',
              updatedAt: now,
            ),
          );

      await tester.pumpWidget(wrapDictation());
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('dictation_start_btn')),
      );
      await tester.pumpAndSettle();
      final field =
          find.byKey(const ValueKey<String>('dictation_word_input_field'));

      await tester.tap(find.byKey(const ValueKey<String>('dictation_tb_hint')));
      await tester.pump();
      var textField = tester.widget<TextField>(field);
      expect(textField.controller?.text, 'b_____');
      expect(textField.controller?.selection,
          const TextSelection(baseOffset: 1, extentOffset: 2));

      // Simulate typing r and a into successive selected underscores.
      tester.testTextInput.enterText('br____');
      await tester.pump();
      textField = tester.widget<TextField>(field);
      expect(textField.controller?.selection,
          const TextSelection(baseOffset: 2, extentOffset: 3));
      tester.testTextInput.enterText('bra___');
      await tester.pump();
      textField = tester.widget<TextField>(field);
      expect(textField.controller?.selection,
          const TextSelection(baseOffset: 3, extentOffset: 4));
    });

    testWidgets(
        'word slot width fits the measured glyphs so long words are never clipped',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.dictationItems).insert(
            DictationItemsCompanion.insert(
              id: 'd-slot-width',
              languageCode: 'en',
              sourceKind: 'intensive',
              sentenceText: 'home extraordinary',
              updatedAt: now,
            ),
          );

      await tester.pumpWidget(wrapDictation());
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('dictation_start_btn')),
      );
      await tester.pumpAndSettle();

      final activeField =
          find.byKey(const ValueKey<String>('dictation_word_input_field'));
      // 4-char "home" in 18px monospace needs more than 48px once caret room
      // and padding are accounted for.
      final slotWidth = tester.getSize(activeField).width;
      expect(slotWidth, greaterThanOrEqualTo(62.0));

      // Accept "home" and advance to the 13-char current active slot.
      await tester.enterText(activeField, 'home ');
      await tester.pumpAndSettle();
      final nextWidth = tester.getSize(activeField).width;
      expect(nextWidth, greaterThanOrEqualTo(150.0));
    });

    testWidgets(
        'entry view never overflows on short windows or during dynamic resize',
        (tester) async {
      final errors = <FlutterErrorDetails>[];
      final previousOnError = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = previousOnError);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpWidget(wrapDictation());
      await tester.pumpAndSettle();
      for (final size in const <Size>[
        Size(1024, 600),
        Size(768, 420),
        Size(600, 300),
        Size(390, 220),
        Size(390, 844),
        Size(1280, 800),
      ]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(tester.takeException(), isNull, reason: 'resize $size');
      }
      // The start button remains reachable by scrolling when short.
      await tester.binding.setSurfaceSize(const Size(390, 240));
      await tester.pump();
      await tester.drag(
          find.byType(SingleChildScrollView).first, const Offset(0, -160));
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('dictation_start_btn')),
        findsOneWidget,
      );
      expect(errors, isEmpty);
    });
  });
}
