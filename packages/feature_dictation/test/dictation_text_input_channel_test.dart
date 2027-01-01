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
}
