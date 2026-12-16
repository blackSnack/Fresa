import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late FakeMediaEngine fakeEngine;
  late EchoDatabase db;
  late DomainEventBus bus;

  setUp(() {
    fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
    db = EchoDatabase.inMemory();
    bus = DomainEventBus();
  });

  tearDown(() async {
    await bus.dispose();
    await fakeEngine.dispose();
    await db.close();
  });

  group('Ticket #8: In-place Magnetic Clipper & multi-module sync', () {
    testWidgets(
        'expands in place with video visible, zooms 1x–8x, and saves CAS M4A clip across clips/flashcards/dictation',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final clipEvents = <ClipCreatedEvent>[];
      final sub = bus.on<ClipCreatedEvent>().listen(clipEvents.add);
      addTearDown(sub.cancel);

      const request = PlayerLaunchRequest(
        mediaId: 'm-clip-1',
        title: 'Clipper Test Video',
        sourceScheme: 'asset',
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
        primaryLanguageCode: 'en',
        cues: <PlayerCueItem>[
          PlayerCueItem(
            index: 0,
            startMs: 1000,
            endMs: 11000,
            text: 'To take on board our new dark matter cartographer.',
            translation: '欢迎新来的暗物质制图师登船。',
          ),
        ],
      );

      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerMediaEngineProvider.overrideWithValue(fakeEngine),
            playerDatabaseProvider.overrideWithValue(db),
            playerEventBusProvider.overrideWithValue(bus),
          ],
          child: MaterialApp(
            theme: buildEchoTheme(tokens, Brightness.light),
            home: Scaffold(
              body: IntensivePlayerView(
                request: request,
                onBack: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Expand Magnetic Clipper in place via ◄▢► button
      await tester.tap(
        find.byKey(const ValueKey<String>('player_clipper_toggle_btn')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('magnetic_clipper_panel')),
        findsOneWidget,
      );
      // Video stage & active subtitle remain visible above clipper
      expect(
        find.byKey(const ValueKey<String>('player_video_stage')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('player_subtitle_stage')),
        findsOneWidget,
      );

      // Zoom 1x -> 2x -> 1x
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey<String>('clipper_zoom_label')))
            .data,
        '1.0x',
      );
      await tester.tap(find.byKey(const ValueKey<String>('clipper_zoom_in_btn')));
      await tester.pump();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey<String>('clipper_zoom_label')))
            .data,
        '2.0x',
      );
      await tester.tap(find.byKey(const ValueKey<String>('clipper_zoom_out_btn')));
      await tester.pump();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey<String>('clipper_zoom_label')))
            .data,
        '1.0x',
      );

      // Name & save clip -> writes CAS blob, clip, flashcard('clip'), dictation('intensive') & emits ClipCreatedEvent
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('clipper_save_btn')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('clipper_save_btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('trim_name_input')),
        'Cartographer 10s Segment',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('trim_confirm_btn')));
      await tester.pumpAndSettle();

      final blobs = await db.select(db.assetBlobs).get();
      expect(blobs, hasLength(1));
      expect(blobs.single.mimeType, 'audio/mp4');
      expect(blobs.single.byteSize, lessThanOrEqualTo(100000));
      expect(blobs.single.refCount, 1);

      final clips = await db.select(db.clips).get();
      expect(clips, hasLength(1));
      expect(clips.single.title, 'Cartographer 10s Segment');
      expect(clips.single.audioBlobHash, blobs.single.sha256);

      final cards = await db.select(db.flashcards).get();
      expect(cards, hasLength(1));
      expect(cards.single.cardType, 'clip');

      final dicts = await db.select(db.dictationItems).get();
      expect(dicts, hasLength(1));
      expect(dicts.single.sourceKind, 'intensive');

      expect(clipEvents, hasLength(1));
      expect(clipEvents.single.clipId, clips.single.id);
    });
  });
}
