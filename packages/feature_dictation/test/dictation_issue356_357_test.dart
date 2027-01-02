import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_dictation_ports.dart';

void main() {
  final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);

  testWidgets(
    '#357 keeps the exact same EditableTextState, FocusNode, and TextEditingController across 12 consecutive Space word confirms',
    (tester) async {
      final learningRecords = InMemoryLearningRecordPort();
      const words = <String>[
        'one',
        'two',
        'three',
        'four',
        'five',
        'six',
        'seven',
        'eight',
        'nine',
        'ten',
        'eleven',
        'twelve',
      ];
      final sentence = words.join(' ');
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final libId = StudyLibraryId('en');
      await learningRecords.saveDictationItem(
        libId,
        DictationItemRecord(
          id: 'seq-12-words',
          languageCode: 'en',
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
      final initialField = tester.widget<TextField>(fieldFinder);
      final initialFocus = initialField.focusNode!;
      final initialController = initialField.controller!;
      final initialEditableState =
          tester.state<EditableTextState>(find.byType(EditableText));

      var focusLostCount = 0;
      void onFocusChange() {
        if (!initialFocus.hasFocus) {
          focusLostCount++;
        }
      }

      initialFocus.addListener(onFocusChange);
      addTearDown(() => initialFocus.removeListener(onFocusChange));

      // Confirm 11 words consecutively with Space (keeps us in the same sentence
      // through word 12 without entering the auto-advance timer).
      for (var i = 0; i < words.length - 1; i++) {
        final w = words[i];
        await tester.enterText(fieldFinder, '$w ');
        await tester.pump();
        final currentField = tester.widget<TextField>(fieldFinder);
        final currentEditableState =
            tester.state<EditableTextState>(find.byType(EditableText));
        expect(identical(currentField.focusNode, initialFocus), isTrue,
            reason: 'FocusNode changed on word $i ($w)');
        expect(identical(currentField.controller, initialController), isTrue,
            reason: 'TextEditingController changed on word $i ($w)');
        expect(identical(currentEditableState, initialEditableState), isTrue,
            reason: 'EditableTextState remounted on word $i ($w)');
        expect(initialFocus.hasFocus, isTrue,
            reason: 'Focus lost on word $i ($w)');
      }
      expect(focusLostCount, 0,
          reason: 'FocusNode must never lose focus during Space word advance');

      // Explicit close exits Zen mode cleanly.
      await tester.tap(find.byKey(const ValueKey<String>('dictation_exit_zen_btn')));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    '#356 drops stale delayed audio from Sentence A after advancing to Sentence B',
    (tester) async {
      final learningRecords = InMemoryLearningRecordPort();
      final libId = StudyLibraryId('en');
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final bytesA = Uint8List.fromList(const <int>[0xAA, 0x01, 0x02]);
      final bytesB = Uint8List.fromList(const <int>[0xBB, 0x03, 0x04]);

      // Sentence A sorts first (newer updatedAt), Sentence B second.
      await learningRecords.saveDictationItem(
        libId,
        DictationItemRecord(
          id: 'sent-a',
          languageCode: 'en',
          sourceKind: 'intensive',
          sentenceText: 'Alpha one',
          audioBlobHash: 'hash_a',
          updatedAt: now + 1000,
        ),
      );
      await learningRecords.saveDictationItem(
        libId,
        DictationItemRecord(
          id: 'sent-b',
          languageCode: 'en',
          sourceKind: 'intensive',
          sentenceText: 'Beta two',
          audioBlobHash: 'hash_b',
          updatedAt: now,
        ),
      );

      final readACompleter = Completer<Uint8List?>();
      final playedPayloads = <int>[];
      final audioActions = DictationAudioActions(
        speak: (_, {accent = PronunciationAccent.uk}) async =>
            const Ok<void, EchoError>(null),
        stop: () async {},
        readAudioBytes: (hash) async {
          if (hash == 'hash_a') return readACompleter.future;
          if (hash == 'hash_b') return bytesB;
          return null;
        },
      );

      await tester.binding.setSurfaceSize(const Size(960, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            ...buildFakeDictationOverrides(
              libraryId: libId,
              languageCode: 'en',
              learningRecords: learningRecords,
            ),
            dictationAudioActionsProvider.overrideWithValue(audioActions),
          ],
          child: EchoDeviceClassScope(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.portrait,
            ),
            child: MaterialApp(
              theme: buildEchoTheme(tokens, Brightness.light),
              home: Scaffold(
                body: DictationTabView(
                  animateBreathing: false,
                  onPlayAudioBytes: (bytes, _) async {
                    playedPayloads.add(bytes.first);
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Start session -> Sentence A begins loading hash_a (still blocked).
      await tester.tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
      await tester.pump();
      expect(playedPayloads, isEmpty);

      // Immediately advance to Sentence B via the Next button.
      await tester.tap(find.byKey(const ValueKey<String>('dictation_tb_next')));
      await tester.pumpAndSettle();

      // Sentence B's audio must have played.
      expect(playedPayloads, <int>[0xBB]);

      // Now Sentence A's slow read resolves late — MUST be strictly ignored.
      readACompleter.complete(bytesA);
      await tester.pumpAndSettle();
      expect(playedPayloads, <int>[0xBB],
          reason: 'Stale Sentence A audio must not play over Sentence B');
    },
  );
}
