import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_dictation_ports.dart';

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
    late InMemoryLearningRecordPort learningRecords;
    late InMemoryLifecyclePort lifecycle;
    late InMemoryCasAssetStorePort casStore;
    late DictationScheduler scheduler;

    setUp(() {
      learningRecords = InMemoryLearningRecordPort();
      lifecycle = InMemoryLifecyclePort();
      casStore = InMemoryCasAssetStorePort();
      scheduler = DictationScheduler.forStudyLibrary(
        libraryId: StudyLibraryId.en,
        learningRecords: learningRecords,
        libraryLifecycle: lifecycle,
        dictionaryPort:
            TestCoreEnDictionaryPortAdapter(CoreEnDictionary.inMemory()),
        snapshotPort: FakeSnapshotPort(),
      );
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

      // Source 1: clip card (attached m2 - excluded) + detached clip card (mediaId null - KEPT)
      await learningRecords.saveFlashcard(
        StudyLibraryId.en,
        FlashcardRecord(
          id: 'fc-m2',
          languageCode: 'en',
          cardType: 'clip',
          frontText: 'Excluded Clip',
          contextSentence: 'Do not pick me.',
          mediaId: 'm2',
          dueAt: now,
          updatedAt: now,
        ),
      );
      await learningRecords.saveFlashcard(
        StudyLibraryId.en,
        FlashcardRecord(
          id: 'fc-detached',
          languageCode: 'en',
          cardType: 'clip',
          frontText: 'Detached Clip',
          contextSentence: "Hold on, don't fall.",
          mediaId: null,
          audioBlobHash: hash,
          dueAt: now,
          updatedAt: now,
        ),
      );

      // Source 2: intensive cue in EN (m1) and JA (should stay isolated)
      await learningRecords.saveDictationItem(
        StudyLibraryId.en,
        DictationItemRecord(
          id: 'int-en',
          languageCode: 'en',
          sourceKind: 'intensive',
          mediaId: 'm1',
          sentenceText: 'We welcome aboard the navigator.',
          updatedAt: now,
        ),
      );
      await learningRecords.saveDictationItem(
        StudyLibraryId.en,
        DictationItemRecord(
          id: 'int-ja',
          languageCode: 'ja',
          sourceKind: 'intensive',
          sentenceText: 'おはようございます。',
          updatedAt: now,
        ),
      );

      // Source 3: mistake pool item
      await learningRecords.saveDictationItem(
        StudyLibraryId.en,
        DictationItemRecord(
          id: 'mis-en',
          languageCode: 'en',
          sourceKind: 'mistake',
          mediaId: 'm1',
          sentenceText: 'Look at this adorable creature.',
          mistakeCount: 2,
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
      await learningRecords.saveDictationItem(
        StudyLibraryId.en,
        DictationItemRecord(
          id: 'd-item-1',
          languageCode: 'en',
          sourceKind: 'intensive',
          sentenceText: 'Eloquent speakers inspire courage.',
          translationText: '雄辩的演讲者鼓舞勇气。',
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

      expect(learningRecords.reviewLogs, hasLength(1));
      expect(learningRecords.reviewLogs.single.sourceModule, 'dictation');
      expect(
        learningRecords.reviewLogs.single.targetKind,
        ReviewTargetKind.dictation,
      );
      expect(learningRecords.reviewLogs.single.rating, 1);

      final mistakes = learningRecords.dictationItems.values
          .where((d) => d.sourceKind == 'mistake')
          .toList();
      expect(mistakes, hasLength(1));
      expect(
        mistakes.single.sentenceText,
        'Eloquent speakers inspire courage.',
      );

      final savedRes = await scheduler.saveMissedWordsToFlashcards(
        languageCode: 'en',
        words: const <String>['eloquent', 'courage'],
        contextSentence: 'Eloquent speakers inspire courage.',
      );
      expect(savedRes.isOk, isTrue);
      expect(savedRes.valueOrNull, 2);

      final wordCards = learningRecords.flashcards.values
          .where((c) => c.cardType == 'word' && c.status == 'active')
          .toList();
      expect(wordCards.map((c) => c.frontText),
          containsAll(<String>['eloquent', 'courage']));
    });
  });

  group('DictationTabView minimalist entry & Zen typewriter (#15)', () {
    late InMemoryLearningRecordPort learningRecords;

    setUp(() {
      learningRecords = InMemoryLearningRecordPort();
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
        overrides: buildFakeDictationOverrides(
          learningRecords: learningRecords,
          cefrLevel: level,
        ),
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
      await learningRecords.saveDictationItem(
        StudyLibraryId.en,
        DictationItemRecord(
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
      await learningRecords.saveDictationItem(
        StudyLibraryId.en,
        DictationItemRecord(
          id: 'd-good',
          languageCode: 'en',
          sourceKind: 'intensive',
          sentenceText: "Don't go!",
          updatedAt: now + 10,
        ),
      );
      await learningRecords.saveDictationItem(
        StudyLibraryId.en,
        DictationItemRecord(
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
          overrides: buildFakeDictationOverrides(
            learningRecords: learningRecords,
            cefrLevel: CefrLevel.b1,
          ),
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
      final wordCards = learningRecords.flashcards.values
          .where((c) => c.cardType == 'word')
          .toList();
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
      await learningRecords.saveDictationItem(
        StudyLibraryId.en,
        DictationItemRecord(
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
      await learningRecords.saveDictationItem(
        StudyLibraryId.en,
        DictationItemRecord(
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
      await learningRecords.saveDictationItem(
        StudyLibraryId.en,
        DictationItemRecord(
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
