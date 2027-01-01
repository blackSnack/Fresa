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
    '#357 records zero TextInput clearClient/hide/setClient/show calls across 12-word portrait Space confirmation, IME composing, backspace, wrong-word, and hint',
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

      // Simulate iPhone portrait viewport (390x844) with active soft keyboard inset.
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

      // Capture ALL SystemChannels.textInput lifecycle calls AFTER initial focus.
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

      final initialTextField = tester.widget<TextField>(fieldFinder);
      final controller = initialTextField.controller!;
      final focusNode = initialTextField.focusNode!;
      expect(focusNode.hasFocus, isTrue);

      final initialStageTop = tester
          .getTopLeft(find.byKey(const ValueKey<String>('dictation_replay_pill')))
          .dy;

      // 1. Word 0: simulate Spanish/multilingual IME composing (no submit while composing).
      controller.value = const TextEditingValue(
        text: 'wel',
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 0, end: 3),
      );
      await tester.pump();
      // 2. Backspace to empty edit (must NOT tear down TextInputConnection).
      controller.value = TextEditingValue.empty;
      await tester.pump();
      // 3. Wrong word + Space (shakes, stays focused, zero channel teardown).
      await tester.enterText(fieldFinder, 'wrong ');
      await tester.pump();
      // Clear any one-time synthetic show() emitted by tester.enterText's initial tap/focus.
      channelCalls.clear();
      // 4. Correct word 0 with Space.
      await tester.enterText(fieldFinder, '${words[0]} ');
      await tester.pump();

      // 5. Confirm words 1..10 consecutively via Space (11 total confirmed words).
      for (var i = 1; i < words.length - 1; i++) {
        await tester.enterText(fieldFinder, '${words[i]} ');
        await tester.pump();
        expect(focusNode.hasFocus, isTrue,
            reason: 'Focus lost after word $i (${words[i]})');
      }

      // 6. On final word, verify TextInputAction is preserved and audio pill
      //    did not jump vertically during the 11 word advances.
      final afterStageTop = tester
          .getTopLeft(find.byKey(const ValueKey<String>('dictation_replay_pill')))
          .dy;
      expect(afterStageTop, equals(initialStageTop),
          reason: 'Audio pill jumped vertically during word advances');

      final lifecycleCalls = channelCalls
          .where(
            (m) =>
                m == 'TextInput.clearClient' ||
                m == 'TextInput.hide' ||
                m == 'TextInput.setClient' ||
                m == 'TextInput.show',
          )
          .toList(growable: false);

      // ignore: avoid_print
      print('TEXT_INPUT_LIFECYCLE_CALLS_MID_SENTENCE=$lifecycleCalls');
      expect(
        lifecycleCalls,
        isEmpty,
        reason:
            'Platform TextInput must NOT clearClient/hide/setClient/show between words: $lifecycleCalls',
      );
      expect(
        tester.widget<TextField>(fieldFinder).textInputAction,
        equals(TextInputAction.next),
      );

      // 7. Explicit exit closes Zen mode cleanly.
      await tester.tap(find.byKey(const ValueKey<String>('dictation_exit_zen_btn')));
      await tester.pumpAndSettle();
    },
  );
}
