import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:feature_flashcards/feature_flashcards.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late EchoDatabase db;
  late CasAssetStore casStore;
  late DomainEventBus eventBus;

  setUp(() {
    db = EchoDatabase.inMemory();
    casStore = CasAssetStore(db: db);
    eventBus = DomainEventBus();
  });

  tearDown(() async {
    await eventBus.dispose();
    await db.close();
  });

  Widget wrapView({
    JumpToSourceCallback? onJumpToSource,
    PlayAudioBytesCallback? onPlayAudioBytes,
  }) {
    return ProviderScope(
      overrides: <Override>[
        flashcardsDatabaseProvider.overrideWithValue(db),
        flashcardsEventBusProvider.overrideWithValue(eventBus),
        flashcardsCasAssetStoreProvider.overrideWithValue(casStore),
      ],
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
    );
  }

  Future<void> seedSampleCards({bool detachedClip = false}) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final blob = (await casStore.putBytes(
      bytes: Uint8List.fromList(<int>[9, 8, 7, 6, 5]),
      mimeType: 'audio/mp4',
      extension: 'm4a',
    ))
        .valueOrNull!;

    if (!detachedClip) {
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm1',
              mediaType: 'video',
              title: 'Attached Movie',
              sourceScheme: 'local',
              sourceUri: '/tmp/attached.mp4',
              updatedAt: now,
            ),
          );
    }

    await db.into(db.clips).insert(
          ClipsCompanion.insert(
            id: 'clip-1',
            mediaId: Value(detachedClip ? null : 'm1'),
            languageCode: 'en',
            title: 'Adrenaline Clip',
            startMs: 5000,
            endMs: 9000,
            transcriptJson: '{"text":"Do not panic now."}',
            audioBlobHash: blob.sha256,
            isSourceDetached: Value(detachedClip),
            createdAt: now,
            updatedAt: now,
          ),
        );

    await db.into(db.flashcards).insert(
          FlashcardsCompanion.insert(
            id: 'card-clip',
            languageCode: 'en',
            cardType: 'clip',
            frontText: 'Adrenaline Clip',
            backMeaning: const Value('保持镇定，不要惊慌'),
            contextSentence: const Value('Do not panic now.'),
            mediaId: Value(detachedClip ? null : 'm1'),
            clipId: const Value('clip-1'),
            timestampMs: const Value(5000),
            audioBlobHash: Value(blob.sha256),
            dueAt: now,
            updatedAt: now,
          ),
        );

    await db.into(db.flashcards).insert(
          FlashcardsCompanion.insert(
            id: 'card-word',
            languageCode: 'en',
            cardType: 'word',
            frontText: 'eloquent',
            backMeaning: const Value('adj. 雄辩的；有说服力的'),
            cefrLevel: const Value('C1'),
            mediaId: Value(detachedClip ? null : 'm1'),
            dueAt: now,
            updatedAt: now,
          ),
        );
  }

  group('FlashcardsView frozen invariants (#14)', () {
    testWidgets('preserves all 5 footer controls on phone (390x844) & desktop (1280x800)',
        (tester) async {
      await seedSampleCards();

      for (final size in const <Size>[Size(390, 844), Size(1280, 800)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(wrapView());
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey<String>('flashcard_action_more')), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('flashcard_action_easy')), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('flashcard_action_flip')), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('flashcard_action_forgot')), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('flashcard_action_source_thumb')),
          findsOneWidget,
        );
      }
      addTearDown(() => tester.binding.setSurfaceSize(null));
    });

    testWidgets('Space flips card, category pills filter, Easy finishes queue',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await seedSampleCards();

      String? jumpedMedia;
      int? jumpedTs;
      await tester.pumpWidget(
        wrapView(
          onJumpToSource: (mediaId, ts) {
            jumpedMedia = mediaId;
            jumpedTs = ts;
          },
        ),
      );
      await tester.pumpAndSettle();

      // Switch to 单词 category -> shows eloquent
      await tester.tap(find.byKey(const ValueKey<String>('fc_cat_word')));
      await tester.pumpAndSettle();
      expect(find.text('eloquent'), findsWidgets);

      // Flip with Space key on desktop
      expect(find.byKey(const ValueKey<String>('flashcard_back_meaning')), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('flashcard_back_meaning')), findsOneWidget);

      // Jump to source media via thumbnail
      await tester.tap(find.byKey(const ValueKey<String>('flashcard_action_source_thumb')));
      await tester.pumpAndSettle();
      expect(jumpedMedia, 'm1');
      expect(jumpedTs, 0);

      // Rate Forgot once (feeds mistake pool), then Easy clears word queue
      await tester.tap(find.byKey(const ValueKey<String>('flashcard_action_forgot')));
      await tester.pumpAndSettle();
      expect(
        await (db.select(db.dictationItems)
              ..where((t) => t.sourceKind.equals('mistake')))
            .get(),
        isNotEmpty,
      );

      await tester.tap(find.byKey(const ValueKey<String>('flashcard_action_easy')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('flashcard_empty_state')), findsOneWidget);
    });

    testWidgets(
        'detached clip card still plays CAS audio bytes and shows archived-source notice on thumbnail tap',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await seedSampleCards(detachedClip: true);

      Uint8List? playedBytes;
      await tester.pumpWidget(
        wrapView(
          onPlayAudioBytes: (bytes, _) async => playedBytes = bytes,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('fc_cat_clip')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('flashcard_play_audio_btn')));
      await tester.pumpAndSettle();
      expect(playedBytes, isNotNull);
      expect(playedBytes!, <int>[9, 8, 7, 6, 5]);

      await tester.tap(find.byKey(const ValueKey<String>('flashcard_action_source_thumb')));
      await tester.pumpAndSettle();
      expect(find.text('原资源已从资料库移除，已保留离线切片音频'), findsOneWidget);
    });
  });
}
