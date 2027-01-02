import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter/services.dart'
    show MethodCall, SystemChannels, TextInputAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_dictation_ports.dart';

void main() {
  final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);

  testWidgets(
    '#357 Framework SystemChannels.textInput stays silent (no clearClient/hide/setClient/show) across composing, backspace, wrong-word, hint, and 11 consecutive Space confirms at 390x844',
    (tester) async {
      final learningRecords = InMemoryLearningRecordPort();
      const words = <String>[
        'welcome',
        'everyone',
        'to',
        'the',
        'daily',
        'english',
        'listening',
        'practice',
        'session',
        'on',
        'mobile',
        'phone',
      ];
      final sentence = words.join(' ');
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final libId = StudyLibraryId('en');
      await learningRecords.saveDictationItem(
        libId,
        DictationItemRecord(
          id: 'ime-channel-12-words',
          languageCode: 'en',
          sourceKind: 'intensive',
          sentenceText: sentence,
          updatedAt: now,
        ),
      );

      // Simulate iPhone portrait viewport (390x844) with soft-keyboard inset.
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewInsets();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: buildFakeDictationOverrides(
            libraryId: libId,
            languageCode: 'en',
            learningRecords: learningRecords,
          ),
          child: EchoDeviceClassScope(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.portrait,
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
      await tester.tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
      await tester.pumpAndSettle();

      final fieldFinder =
          find.byKey(const ValueKey<String>('dictation_word_input_field'));
      expect(fieldFinder, findsOneWidget);

      final initialTextField = tester.widget<TextField>(fieldFinder);
      final focusNode = initialTextField.focusNode!;
      expect(focusNode.hasFocus, isTrue);

      final pillFinder =
          find.byKey(const ValueKey<String>('dictation_replay_pill'));
      final initialPillTop = tester.getTopLeft(pillFinder).dy;

      // Intercept ALL SystemChannels.textInput calls directly after initial
      // Zen focus is established — never cleared mid-test.
      final channelCalls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.textInput,
        (MethodCall call) async {
          channelCalls.add(call.method);
          return null;
        },
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.textInput, null),
      );

      void sendIme(String text, {TextRange composing = TextRange.empty}) {
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
            composing: composing,
          ),
        );
      }

      List<String> lifecycleOnly() => channelCalls
          .where(
            (m) =>
                m == 'TextInput.clearClient' ||
                m == 'TextInput.hide' ||
                m == 'TextInput.setClient' ||
                m == 'TextInput.show',
          )
          .toList(growable: false);

      // 1. IME composing (Spanish/multilingual pre-commit) MUST NOT advance slot.
      sendIme('wel', composing: const TextRange(start: 0, end: 3));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('dictation_word_slot_0')), findsNothing);
      expect(lifecycleOnly(), isEmpty, reason: 'IME composing must keep TextInput attached');

      // 2. Backspace to empty MUST NOT tear down TextInputConnection.
      sendIme('');
      await tester.pump();
      expect(focusNode.hasFocus, isTrue);
      expect(lifecycleOnly(), isEmpty, reason: 'Backspace-to-empty must keep TextInput attached');

      // 3. Wrong word + Space shakes and stays on slot 0 with zero teardown.
      sendIme('wrong ');
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('dictation_word_slot_0')), findsNothing);
      expect(focusNode.hasFocus, isTrue);
      expect(lifecycleOnly(), isEmpty, reason: 'Wrong-word Space must keep TextInput attached');

      // 4. Hint button MUST be rendered and preserve focus & TextInput connection.
      final hintFinder = find.byKey(const ValueKey<String>('dictation_tb_hint'));
      expect(hintFinder, findsOneWidget);
      await tester.tap(hintFinder);
      await tester.pump();
      expect(focusNode.hasFocus, isTrue);
      expect(lifecycleOnly(), isEmpty, reason: 'Hint button must keep TextInput attached');

      // 5. Confirm words 0..10 consecutively via true TestTextInput channel
      //    commits; verify monotonic slot advancement, viewport invariance,
      //    and zero platform TextInput lifecycle calls on EVERY word.
      for (var i = 0; i < words.length - 1; i++) {
        sendIme('${words[i]} ');
        await tester.pump();
        expect(
          find.byKey(ValueKey<String>('dictation_word_slot_$i')),
          findsOneWidget,
          reason: 'Slot $i (${words[i]}) did not advance after Space confirm',
        );
        expect(
          tester.widget<Text>(find.descendant(
            of: find.byKey(ValueKey<String>('dictation_word_slot_$i')),
            matching: find.byType(Text),
          )).data,
          equals(words[i]),
        );
        expect(focusNode.hasFocus, isTrue,
            reason: 'Focus lost on word $i (${words[i]})');
        expect(
          tester.getTopLeft(pillFinder).dy,
          equals(initialPillTop),
          reason: 'Audio pill jumped vertically on word $i (${words[i]})',
        );
        expect(
          lifecycleOnly(),
          isEmpty,
          reason:
              'TextInput lifecycle churn on word $i (${words[i]}): ${lifecycleOnly()}',
        );
      }

      expect(
        tester.widget<TextField>(fieldFinder).textInputAction,
        equals(TextInputAction.next),
      );

      // 6. Explicit exit closes Zen mode cleanly (not counted as mid-sentence).
      await tester.tap(find.byKey(const ValueKey<String>('dictation_exit_zen_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('dictation_word_input_field')), findsNothing);
    },
  );

  testWidgets(
    '#357 keeps persistent TextField, focus, and TextInputConnection across final-word 720ms hold into next sentence, then releases cleanly on final sentence summary',
    (tester) async {
      tester.view.devicePixelRatio = 3.0;
      tester.view.physicalSize = const Size(1179, 2556);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final libId = StudyLibraryId('en');
      final learningRecords = InMemoryLearningRecordPort();
      await learningRecords.saveDictationItem(
        libId,
        const DictationItemRecord(
          id: 'cross-s1',
          languageCode: 'en',
          sourceKind: 'intensive',
          sentenceText: 'hello world',
          updatedAt: 2000,
        ),
      );
      await learningRecords.saveDictationItem(
        libId,
        const DictationItemRecord(
          id: 'cross-s2',
          languageCode: 'en',
          sourceKind: 'intensive',
          sentenceText: 'good morning',
          updatedAt: 1000,
        ),
      );

      final channelCalls = <String>[];
      const lifecycleMethods = <String>{
        'TextInput.clearClient',
        'TextInput.hide',
        'TextInput.setClient',
        'TextInput.show',
      };
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.textInput, (call) async {
        channelCalls.add(call.method);
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.textInput, null);
      });

      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildFakeDictationOverrides(
            libraryId: libId,
            languageCode: 'en',
            learningRecords: learningRecords,
          ),
          child: EchoDeviceClassScope(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.portrait,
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
      await tester.tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
      await tester.pumpAndSettle();

      final fieldFinder =
          find.byKey(const ValueKey<String>('dictation_word_input_field'));
      expect(fieldFinder, findsOneWidget);
      final focusNode = tester.widget<TextField>(fieldFinder).focusNode!;
      expect(focusNode.hasFocus, isTrue);

      void sendIme(String text) {
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          ),
        );
      }

      List<String> lifecycleOnly() =>
          channelCalls.where(lifecycleMethods.contains).toList();

      // Clear initial mount calls before measuring cross-sentence continuity.
      channelCalls.clear();

      // Sentence 1: confirm word 0 ('hello'), then final word 1 ('world').
      sendIme('hello ');
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('dictation_word_slot_0')), findsOneWidget,
          reason: 'hello must advance slot 0');
      expect(focusNode.hasFocus, isTrue);
      expect(lifecycleOnly(), isEmpty);

      sendIme('world ');
      await tester.pump();
      // During the 720ms completed-sentence hold, the persistent TextField MUST
      // remain mounted & focused with zero TextInput disconnect/hide calls.
      expect(fieldFinder, findsOneWidget,
          reason: 'TextField unmounted during 720ms sentence-complete hold');
      expect(focusNode.hasFocus, isTrue,
          reason: 'Focus lost during 720ms sentence-complete hold');
      expect(lifecycleOnly(), isEmpty,
          reason: 'TextInput churn during 720ms hold: ${lifecycleOnly()}');

      // Advance past the 720ms hold into sentence 2 ('good morning').
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump();
      expect(fieldFinder, findsOneWidget);
      expect(focusNode.hasFocus, isTrue);
      expect(lifecycleOnly(), isEmpty,
          reason: 'TextInput churn on transition to sentence 2: ${lifecycleOnly()}');

      // Confirm sentence 2 word 0 ('good') -> still zero churn.
      sendIme('good ');
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('dictation_word_slot_0')), findsOneWidget,
          reason: 'good must advance sentence 2 slot 0');
      expect(focusNode.hasFocus, isTrue);
      expect(lifecycleOnly(), isEmpty);

      // Confirm sentence 2 FINAL word ('morning') -> no next sentence, so the
      // session completes to summary and MUST NOT forcibly keep the field open.
      sendIme('morning ');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      expect(fieldFinder, findsNothing,
          reason: 'Final sentence completion must unmount TextField and show summary');
    },
  );
}
