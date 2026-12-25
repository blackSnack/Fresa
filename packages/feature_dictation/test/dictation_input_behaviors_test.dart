import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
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
  }) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await learningRecords.saveDictationItem(
      StudyLibraryId.en,
      DictationItemRecord(
        id: 'beh-${sentence.hashCode}',
        languageCode: 'en',
        sourceKind: 'intensive',
        sentenceText: sentence,
        updatedAt: now,
      ),
    );
    await tester.binding.setSurfaceSize(const Size(900, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: buildFakeDictationOverrides(
          learningRecords: learningRecords,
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
            home: const Scaffold(body: DictationTabView(animateBreathing: false)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
    await tester.pumpAndSettle();
  }

  Finder activeField() =>
      find.byKey(const ValueKey<String>('dictation_word_input_field'));
  TextField fieldWidget(WidgetTester tester) =>
      tester.widget<TextField>(activeField());

  testWidgets('deleting a character plays the delete tick', (tester) async {
    final learningRecords = InMemoryLearningRecordPort();
    final played = <String>[];
    await pumpDictation(
      tester,
      learningRecords: learningRecords,
      played: played,
      sentence: 'home',
    );

    await tester.enterText(activeField(), 'home');
    await tester.pump();
    played.clear();
    await tester.enterText(activeField(), 'hom');
    await tester.pump();

    expect(played, contains(kDictationSfxDeleteAssetPath));
  });

  testWidgets(
      'a correct sentence plays the success chime then advances after a short pause',
      (tester) async {
    final learningRecords = InMemoryLearningRecordPort();
    final played = <String>[];
    await pumpDictation(
      tester,
      learningRecords: learningRecords,
      played: played,
      sentence: 'home',
    );

    await tester.enterText(activeField(), 'home ');
    await tester.pump();

    expect(played, contains(kDictationSfxCorrectAssetPath));
    // Still on the Zen screen during the pause.
    expect(find.byKey(const ValueKey<String>('dictation_summary_view')),
        findsNothing);

    await tester.pump(const Duration(milliseconds: 900));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('dictation_summary_view')),
        findsOneWidget);
  });

  testWidgets(
      'wrong word Enter cycle: error -> select all -> clear -> retype validates',
      (tester) async {
    final learningRecords = InMemoryLearningRecordPort();
    final played = <String>[];
    await pumpDictation(
      tester,
      learningRecords: learningRecords,
      played: played,
      sentence: 'home',
    );

    await tester.enterText(activeField(), 'wrong');
    await tester.pump();

    // First Enter -> shows error.
    fieldWidget(tester).onSubmitted!('wrong');
    await tester.pump();
    expect(fieldWidget(tester).controller!.text, 'wrong');
    expect(played, contains('assets/sfx/01/Error_01_Soft_Fall.wav'));

    // Second Enter -> selects the whole word.
    fieldWidget(tester).onSubmitted!('wrong');
    await tester.pump();
    final sel = fieldWidget(tester).controller!.selection;
    expect(sel.baseOffset, 0);
    expect(sel.extentOffset, 5);

    // Third Enter -> clears the field.
    fieldWidget(tester).onSubmitted!('wrong');
    await tester.pump();
    expect(fieldWidget(tester).controller!.text, '');

    // Retype the correct word and submit with Space -> validates and advances.
    played.clear();
    await tester.enterText(activeField(), 'home ');
    await tester.pump();
    expect(played, contains(kDictationSfxCorrectAssetPath));
    expect(played, isNot(contains('assets/sfx/01/Error_01_Soft_Fall.wav')));
  });

  testWidgets(
      'space after Ctrl+H hint validates instead of replacing the placeholder',
      (tester) async {
    final learningRecords = InMemoryLearningRecordPort();
    final played = <String>[];
    await pumpDictation(
      tester,
      learningRecords: learningRecords,
      played: played,
      sentence: 'bright',
    );

    await tester.tap(find.byKey(const ValueKey<String>('dictation_tb_hint')));
    await tester.pump();
    expect(fieldWidget(tester).controller!.text, 'b_____');
    played.clear();

    // Typing a space replaces the selected '_' with ' '; must submit + error,
    // not leave a stray space inside the word.
    await tester.enterText(activeField(), 'b ____');
    await tester.pump();

    expect(fieldWidget(tester).controller!.text, 'b');
    expect(played, contains('assets/sfx/01/Error_01_Soft_Fall.wav'));
  });

  testWidgets('space on an empty slot validates and never inserts a space',
      (tester) async {
    final learningRecords = InMemoryLearningRecordPort();
    final played = <String>[];
    await pumpDictation(
      tester,
      learningRecords: learningRecords,
      played: played,
      sentence: 'home',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();

    expect(fieldWidget(tester).controller!.text, '');
    expect(fieldWidget(tester).focusNode!.hasFocus, isTrue);
    expect(played, contains('assets/sfx/01/Error_01_Soft_Fall.wav'));

    // The next character must arrive through the same connection without a
    // second tap after the empty-space validation.
    tester.testTextInput.enterText('h');
    await tester.pump();
    expect(fieldWidget(tester).controller!.text, 'h');
  });

  testWidgets('hint space validation keeps focus for the next correction edit',
      (tester) async {
    final learningRecords = InMemoryLearningRecordPort();
    final played = <String>[];
    await pumpDictation(
      tester,
      learningRecords: learningRecords,
      played: played,
      sentence: 'bright day',
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();

    expect(fieldWidget(tester).controller!.text, 'b_____');
    expect(fieldWidget(tester).focusNode!.hasFocus, isTrue);
    tester.testTextInput.enterText('br');
    await tester.pump();
    expect(fieldWidget(tester).controller!.text, 'br');

    tester.testTextInput.enterText('bright');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(fieldWidget(tester).controller!.text, isEmpty);
    expect(fieldWidget(tester).focusNode!.hasFocus, isTrue);
    tester.testTextInput.enterText('d');
    await tester.pump();
    expect(fieldWidget(tester).controller!.text, 'd');
  });
}
