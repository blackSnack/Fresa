import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_dictation_ports.dart';

void main() {
  final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);

  Future<void> pumpDictation(
    WidgetTester tester, {
    required InMemoryLearningRecordPort learningRecords,
    required List<String> played,
    required String sentence,
    String languageCode = 'en',
    LanguagePackRegistry? registry,
    List<LogicalKeyboardKey>? bubbledKeyDowns,
  }) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final libId = StudyLibraryId(languageCode);
    await learningRecords.saveDictationItem(
      libId,
      DictationItemRecord(
        id: 'ime-$languageCode-${sentence.hashCode}',
        languageCode: languageCode,
        sourceKind: 'intensive',
        sentenceText: sentence,
        updatedAt: now,
      ),
    );
    await tester.binding.setSurfaceSize(const Size(960, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: buildFakeDictationOverrides(
          libraryId: libId,
          languageCode: languageCode,
          learningRecords: learningRecords,
          registry: registry,
          sfxSettings: const DictationSfxSettings(
            enabled: true,
            volume: 80,
            keySfxId: '01',
            errorSfxId: '01',
          ),
          onPlaySfx: (assetPath, volume) async => played.add(assetPath),
        ),
        child: EchoDeviceClassScope(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.windows,
            formFactor: DeviceFormFactor.desktop,
            orientation: ScreenOrientation.landscape,
          ),
          child: MaterialApp(
            theme: buildEchoTheme(tokens, Brightness.light),
            home: Scaffold(
              body: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onKeyEvent: (_, event) {
                  if (event is KeyDownEvent) {
                    bubbledKeyDowns?.add(event.logicalKey);
                  }
                  return KeyEventResult.ignored;
                },
                child: const DictationTabView(animateBreathing: false),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
    await tester.pumpAndSettle();
  }

  Finder activeWordField() =>
      find.byKey(const ValueKey<String>('dictation_word_input_field'));
  Finder fullSentenceField() =>
      find.byKey(const ValueKey<String>('dictation_full_sentence_field'));
  TextField wordFieldWidget(WidgetTester tester) =>
      tester.widget<TextField>(activeWordField());
  TextField fullFieldWidget(WidgetTester tester) =>
      tester.widget<TextField>(fullSentenceField());

  group('Dictation IME composing protection (#154)', () {
    testWidgets(
      'word-by-word mode suppresses space check, Enter submit, and key/error SFX while composing is valid and uncollapsed, then validates after commit',
      (tester) async {
        final learningRecords = InMemoryLearningRecordPort();
        final played = <String>[];
        final bubbledKeyDowns = <LogicalKeyboardKey>[];
        await pumpDictation(
          tester,
          learningRecords: learningRecords,
          played: played,
          sentence: '私はコーヒーを飲みます。',
          languageCode: 'ja',
          bubbledKeyDowns: bubbledKeyDowns,
        );

        played.clear();
        bubbledKeyDowns.clear();

        // Simulate Japanese IME composing with a space inside composing text.
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'watashi ',
            selection: TextSelection.collapsed(offset: 8),
            composing: TextRange(start: 0, end: 8),
          ),
        );
        await tester.pump();
        expect(wordFieldWidget(tester).controller!.text, 'watashi ');
        expect(played, isEmpty);

        // Hardware Space key while composing must NOT evaluate, play SFX, or
        // swallow the event (it must bubble out so CJK IMEs can page candidates).
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(played, isEmpty);
        expect(wordFieldWidget(tester).controller!.text, 'watashi ');
        expect(bubbledKeyDowns, contains(LogicalKeyboardKey.space));

        // Enter submit while composing must NOT evaluate or play SFX.
        wordFieldWidget(tester).onSubmitted!('watashi ');
        await tester.pump();
        expect(played, isEmpty);
        expect(wordFieldWidget(tester).controller!.text, 'watashi ');

        // Commit the Japanese candidate (composing cleared to TextRange.empty).
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: '私',
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange.empty,
          ),
        );
        await tester.pump();
        expect(played, <String>['assets/sfx/01/Key_01_Soft.wav']);

        // Submitting committed word with Space evaluates normally, consumes the
        // shortcut event, and advances to は.
        played.clear();
        bubbledKeyDowns.clear();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(played, isNot(contains('assets/sfx/01/Error_01_Soft_Fall.wav')));
        expect(bubbledKeyDowns, isNot(contains(LogicalKeyboardKey.space)));
        expect(wordFieldWidget(tester).controller!.text, isEmpty);
      },
    );

    testWidgets(
      'Enter error-cycle is suppressed during active IME composing and resumes once composing commits',
      (tester) async {
        final learningRecords = InMemoryLearningRecordPort();
        final played = <String>[];
        await pumpDictation(
          tester,
          learningRecords: learningRecords,
          played: played,
          sentence: '你好，世界！',
          languageCode: 'zh',
        );

        // First submit wrong word to enter error stage 1.
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: '错',
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange.empty,
          ),
        );
        await tester.pump();
        wordFieldWidget(tester).onSubmitted!('错');
        await tester.pump();
        expect(played, contains('assets/sfx/01/Error_01_Soft_Fall.wav'));
        played.clear();

        // Start IME composing without clearing text yet; Enter must NOT advance
        // the error cycle (no select-all, no clear, no SFX).
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: '错ni',
            selection: TextSelection.collapsed(offset: 3),
            composing: TextRange(start: 1, end: 3),
          ),
        );
        await tester.pump();
        wordFieldWidget(tester).onSubmitted!('错ni');
        await tester.pump();
        expect(played, isEmpty);
        expect(
          wordFieldWidget(tester).controller!.selection,
          const TextSelection.collapsed(offset: 3),
        );

        // Commit composition (composing collapsed/empty) -> next Enter advances
        // error cycle to select-all normally.
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: '错你',
            selection: TextSelection.collapsed(offset: 2),
            composing: TextRange.collapsed(2),
          ),
        );
        await tester.pump();
        // Text change after commit cleared error state; trigger fresh error first.
        wordFieldWidget(tester).onSubmitted!('错你');
        await tester.pump();
        expect(played, contains('assets/sfx/01/Error_01_Soft_Fall.wav'));

        // Second Enter when NOT composing selects the whole word.
        wordFieldWidget(tester).onSubmitted!('错你');
        await tester.pump();
        expect(wordFieldWidget(tester).controller!.selection.baseOffset, 0);
        expect(wordFieldWidget(tester).controller!.selection.extentOffset, 2);
      },
    );

    testWidgets(
      'full-sentence mode suppresses SFX and diff grading while composing and grades normally after commit',
      (tester) async {
        final learningRecords = InMemoryLearningRecordPort();
        final played = <String>[];
        await pumpDictation(
          tester,
          learningRecords: learningRecords,
          played: played,
          sentence: '안녕하세요, 오늘 날씨가 정말 좋네요!',
          languageCode: 'ko',
        );

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_zen_more_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('整句盲打'));
        await tester.pumpAndSettle();
        played.clear();

        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: '안녕ㅎ',
            selection: TextSelection.collapsed(offset: 3),
            composing: TextRange(start: 2, end: 3),
          ),
        );
        await tester.pump();
        expect(played, isEmpty);

        fullFieldWidget(tester).onSubmitted!('안녕ㅎ');
        await tester.pump();
        expect(find.byKey(const ValueKey<String>('dictation_diff_result')),
            findsNothing);
        expect(played, isEmpty);

        // Commit completed sentence with composing empty -> SFX fires and diff grades.
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: '안녕하세요 오늘 날씨가 정말 좋네요',
            selection: TextSelection.collapsed(offset: 19),
            composing: TextRange.empty,
          ),
        );
        await tester.pump();
        expect(played, contains('assets/sfx/01/Key_01_Soft.wav'));

        played.clear();
        fullFieldWidget(tester).onSubmitted!('안녕하세요 오늘 날씨가 정말 좋네요');
        await tester.pump();
        expect(find.byKey(const ValueKey<String>('dictation_diff_result')),
            findsOneWidget);
        expect(played, contains(kDictationSfxCorrectAssetPath));
      },
    );
  });

  group('DictationGrader StudyLanguagePack delegation (#154)', () {
    test('delegates five-language tokenization, diff, and rune-safe hints', () {
      final esSlots = DictationGrader.tokenizeSentenceForSlots(
        '¿Cómo estás, niño?',
        languagePack: BaseLanguagePacks.es,
      );
      expect(esSlots.map((s) => s.word), <String>['Cómo', 'estás', 'niño']);
      expect(esSlots.first.leadingPunctuation, '¿');

      final jaDiff = DictationGrader.diffFullSentence(
        '私はコヒを飲みます',
        '私はコーヒーを飲みます。',
        languagePack: BaseLanguagePacks.ja,
      );
      expect(jaDiff.any((s) => s.status == WordDiffStatus.wrong), isTrue);

      final zhDiff = DictationGrader.diffFullSentence(
        '你好 世界',
        '你好，世界！',
        languagePack: BaseLanguagePacks.zh,
      );
      expect(
        zhDiff.every((s) => s.status == WordDiffStatus.correct),
        isTrue,
      );

      // Surrogate pair (𠮷 = U+20BB7) must not be sliced in half.
      expect(DictationGrader.buildHint('𠮷野家', level: 1), '𠮷__');
      expect(DictationGrader.buildHint('bright', level: 1), 'b_____');
      expect(DictationGrader.buildHint('bright', level: 2), 'bright');
    });

    test(
      'dictationLanguagePackProvider rejects unregistered codes and supports dynamic 6th pack (fr)',
      () {
        final unregistered = ProviderContainer(
          overrides: <Override>[
            languagePackRegistryProvider
                .overrideWithValue(LanguagePackRegistry.defaults()),
            dictationActiveLanguageProvider.overrideWith((_) => 'fr'),
          ],
        );
        addTearDown(unregistered.dispose);

        expect(
          () => unregistered.read(dictationLanguagePackProvider),
          throwsA(isA<StateError>()),
        );
        expect(
          () => unregistered.read(dictationActiveLanguageSummaryProvider),
          throwsA(isA<StateError>()),
        );

        final registered = ProviderContainer(
          overrides: <Override>[
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults().withPack(syntheticFrenchPack),
            ),
            dictationActiveLanguageProvider.overrideWith((_) => 'fr'),
          ],
        );
        addTearDown(registered.dispose);

        expect(registered.read(dictationLanguagePackProvider).code, 'fr');
        expect(
          registered.read(dictationActiveLanguageSummaryProvider).displayNameZh,
          '法语',
        );
      },
    );

    testWidgets(
      'DictationTabView renders synthetic 6th language pack displayNameZh from languagePackRegistryProvider',
      (tester) async {
        final learningRecords = InMemoryLearningRecordPort();
        final played = <String>[];
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await learningRecords.saveDictationItem(
          StudyLibraryId('fr'),
          DictationItemRecord(
            id: 'fr-1',
            languageCode: 'fr',
            sourceKind: 'intensive',
            sentenceText: 'Bonjour monde!',
            updatedAt: now,
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: buildFakeDictationOverrides(
              libraryId: StudyLibraryId('fr'),
              languageCode: 'fr',
              learningRecords: learningRecords,
              registry:
                  LanguagePackRegistry.defaults().withPack(syntheticFrenchPack),
              onPlaySfx: (assetPath, volume) async => played.add(assetPath),
            ),
            child: EchoDeviceClassScope(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.windows,
                formFactor: DeviceFormFactor.desktop,
                orientation: ScreenOrientation.landscape,
              ),
              child: MaterialApp(
                theme: buildEchoTheme(tokens, Brightness.light),
                home: const Scaffold(
                  body: DictationTabView(animateBreathing: false),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('法语 · B1 中级'), findsOneWidget);
      },
    );
  });
}
