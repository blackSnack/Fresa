import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart'
    show FakePronunciationSpeaker;
import 'package:engine_srs/engine_srs.dart' show FsrsReviewScheduler;
import 'package:feature_flashcards/feature_flashcards.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_flashcard_ports.dart';

void main() {
  Widget buildHarness({
    required InMemoryAppSettingStorePort settingsStore,
    required InMemoryCasAssetStorePort casStore,
    required DomainEventBus eventBus,
    required InMemoryFlashcardRepository repository,
  }) {
    return ProviderScope(
      overrides: <Override>[
        flashcardsAppSettingStoreProvider.overrideWithValue(settingsStore),
        flashcardsEventBusProvider.overrideWithValue(eventBus),
        flashcardsCasAssetStoreProvider.overrideWithValue(casStore),
        flashcardsPronunciationProvider
            .overrideWithValue(FakePronunciationSpeaker()),
        flashcardRepositoryProvider.overrideWithValue(repository),
        flashcardCategoryProvider.overrideWith((_) => FlashcardCategory.clip),
        flashcardIsCardModeProvider.overrideWith((_) => true),
      ],
      child: EchoDeviceClassScope(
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
            body: FlashcardsView(),
          ),
        ),
      ),
    );
  }

  testWidgets(
    'FlashcardsView renders legacy clip contextSentence paired with contextTrans without changing V7 layout (#132 Part A)',
    (tester) async {
      final settingsStore = InMemoryAppSettingStorePort();
      final casStore = InMemoryCasAssetStorePort();
      final eventBus = DomainEventBus();
      addTearDown(eventBus.dispose);

      final repository = InMemoryFlashcardRepository(
        scheduler: const FsrsReviewScheduler(),
        eventBus: eventBus,
      );

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final blob = (await casStore.putBytes(
        bytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
        mimeType: 'audio/mp4',
        extension: 'm4a',
      ))
          .valueOrNull!;

      repository.seedCard(
        FlashcardRecord(
          id: 'clip-card-legacy-1',
          languageCode: 'en',
          cardType: 'clip',
          frontText:
              'Doing my job, unsuspected, all night long without stopping.',
          backMeaning: '',
          contextSentence: 'Doing my job, unsuspected.',
          contextTrans: '我正在工作，毫无疑问。',
          mediaId: 'm1',
          clipId: 'c1',
          timestampMs: 12000,
          audioBlobHash: blob.sha256,
          dueAt: now,
          updatedAt: now,
        ),
      );

      await tester.pumpWidget(
        buildHarness(
          settingsStore: settingsStore,
          casStore: casStore,
          eventBus: eventBus,
          repository: repository,
        ),
      );
      await tester.pumpAndSettle();

      // Flip card to inspect back face
      await tester
          .tap(find.byKey(const ValueKey<String>('flashcard_action_flip')));
      await tester.pumpAndSettle();

      expect(find.text('Doing my job, unsuspected.'), findsOneWidget);
      expect(find.text('我正在工作，毫无疑问。'), findsOneWidget);

      // V7 frozen layout invariants: fixed 304 height, 3 bottom controls only, no jump-to-source
      final stageSize = tester
          .getSize(find.byKey(const ValueKey<String>('flashcard_stage_card')));
      expect(stageSize.height, 304.0);
      expect(find.text('简单'), findsOneWidget);
      expect(find.text('忘记'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('flashcard_action_flip')),
        findsOneWidget,
      );
      expect(find.text('回源'), findsNothing);
    },
  );

  testWidgets(
    'FlashcardsView renders all multi-cue segments in order including empty translation cue (#132 Part A)',
    (tester) async {
      final settingsStore = InMemoryAppSettingStorePort();
      final casStore = InMemoryCasAssetStorePort();
      final eventBus = DomainEventBus();
      addTearDown(eventBus.dispose);

      final repository = InMemoryFlashcardRepository(
        scheduler: const FsrsReviewScheduler(),
        eventBus: eventBus,
      );

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final blob = (await casStore.putBytes(
        bytes: Uint8List.fromList(<int>[5, 6, 7, 8]),
        mimeType: 'audio/mp4',
        extension: 'm4a',
      ))
          .valueOrNull!;

      repository.seedCard(
        FlashcardRecord(
          id: 'clip-card-multi-1',
          languageCode: 'en',
          cardType: 'clip',
          frontText: 'First clip sentence with full untruncated heading text.',
          backMeaning: '第一句译文。\n第三句译文。',
          contextSentence:
              'First sentence.\nSecond without translation.\nThird sentence.',
          contextTrans: '第一句译文。\n第三句译文。',
          mediaId: 'm1',
          clipId: 'c2',
          timestampMs: 1000,
          audioBlobHash: blob.sha256,
          dueAt: now,
          updatedAt: now,
        ),
        clipSegments: const <ClipTranscriptSegment>[
          ClipTranscriptSegment(
            startMs: 1000,
            endMs: 3000,
            text: 'First sentence.',
            translation: '第一句译文。',
          ),
          ClipTranscriptSegment(
            startMs: 3100,
            endMs: 5500,
            text: 'Second without translation.',
            translation: '',
          ),
          ClipTranscriptSegment(
            startMs: 5600,
            endMs: 8000,
            text: 'Third sentence.',
            translation: '第三句译文。',
          ),
        ],
      );

      await tester.pumpWidget(
        buildHarness(
          settingsStore: settingsStore,
          casStore: casStore,
          eventBus: eventBus,
          repository: repository,
        ),
      );
      await tester.pumpAndSettle();

      await tester
          .tap(find.byKey(const ValueKey<String>('flashcard_action_flip')));
      await tester.pumpAndSettle();

      expect(find.text('First sentence.'), findsOneWidget);
      expect(find.text('第一句译文。'), findsOneWidget);
      expect(find.text('Second without translation.'), findsOneWidget);
      expect(find.text('Third sentence.'), findsOneWidget);
      expect(find.text('第三句译文。'), findsOneWidget);
    },
  );
}
