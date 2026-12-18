import 'package:core_style/core_style.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late FakeMediaEngine fakeEngine;
  late PlayerLaunchRequest request;

  setUp(() {
    fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
    request = const PlayerLaunchRequest(
      mediaId: 'demo-1',
      title: 'Sprite Fright 2021',
      sourceScheme: 'asset',
      sourceUri: 'assets/demo/demo_sprite_fright.mp4',
      cues: <PlayerCueItem>[
        PlayerCueItem(
          index: 0,
          startMs: 1000,
          endMs: 5500,
          text: 'Hello adorable creature.',
          translation: '你好可爱的小生物。',
        ),
        PlayerCueItem(
          index: 1,
          startMs: 6000,
          endMs: 11500,
          text: 'Dark matter cartographer.',
          translation: '暗物质制图师。',
        ),
      ],
    );
  });

  tearDown(() async {
    await fakeEngine.dispose();
  });

  Widget buildHarness() {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: [
        playerMediaEngineProvider.overrideWithValue(fakeEngine),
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
    );
  }

  group('IntensivePlayerView 3-breakpoint collapse-free & shortcuts', () {
    testWidgets(
        'Desktop (1280x800) locks video height across cue steps, A-B loop, word tap & shortcuts',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildHarness());
      await tester.pumpAndSettle();

      final videoStage =
          find.byKey(const ValueKey<String>('player_video_stage'));
      expect(videoStage, findsOneWidget);
      expect(find.byKey(const ValueKey<String>('player_dict_card')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('player_transcript_card')),
          findsOneWidget);

      final initialHeight = tester.getSize(videoStage).height;

      // Keyboard: Space toggles play/pause
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(fakeEngine.currentState.isPlaying, isTrue);

      // Keyboard: ArrowRight steps to cue 1 and seeks
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(
          fakeEngine.currentState.position, const Duration(milliseconds: 6000));
      expect(tester.getSize(videoStage).height, initialHeight);

      // Keyboard: KeyR enables single-cue A-B loop
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.pump();
      expect(fakeEngine.currentState.abLoop?.start,
          const Duration(milliseconds: 6000));
      expect(fakeEngine.currentState.abLoop?.end,
          const Duration(milliseconds: 11500));
      expect(tester.getSize(videoStage).height, initialHeight);

      // Keyboard: KeyM toggles Blind mode
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pump();
      expect(find.text('盲听'), findsOneWidget);

      // Tap a word pauses playback & selects word without changing video height
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pump();
      await tester.tap(find.text('cartographer.'));
      await tester.pump();
      expect(fakeEngine.currentState.isPlaying, isFalse);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('player_dict_card')),
          matching: find.text('cartographer'),
        ),
        findsOneWidget,
      );
      expect(tester.getSize(videoStage).height, initialHeight);
    });

    testWidgets(
        'hovering the player scrubber exposes a circular handle and accepts a drag',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildHarness());
      await tester.pumpAndSettle();

      final stage = find.byKey(const ValueKey<String>('player_video_stage'));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      final stageCenter = tester.getCenter(stage);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(stageCenter);
      await tester.pump();

      final scrubber =
          find.byKey(const ValueKey<String>('player_scrubber_progress'));
      expect(scrubber, findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('player_scrubber_thumb')),
        findsOneWidget,
      );

      await tester.drag(scrubber, const Offset(240, 0));
      await tester.pump(const Duration(milliseconds: 60));
      expect(fakeEngine.currentState.position, greaterThan(Duration.zero));
      await mouse.removePointer();
    });

    testWidgets(
        'keeps fullscreen beside the scrubber in the bottom control row',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildHarness());
      await tester.pumpAndSettle();

      final scrubberRect = tester.getRect(
        find.byKey(const ValueKey<String>('player_scrubber_progress')),
      );
      final fullscreenRect = tester.getRect(
        find.byKey(const ValueKey<String>('player_fullscreen_btn')),
      );
      expect(
        (fullscreenRect.center.dy - scrubberRect.center.dy).abs(),
        lessThanOrEqualTo(24),
      );
      expect(fullscreenRect.left, greaterThan(scrubberRect.right));
    });

    testWidgets(
        'iPad portrait (768x1024) shows 2-column inspector below video stage',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(768, 1024));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildHarness());
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('tablet_two_col_inspector')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey<String>('player_dict_card')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('player_transcript_card')),
          findsOneWidget);
    });

    testWidgets(
        'iPhone portrait (390x844) keeps the clean subtitle-only V6 flow',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildHarness());
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('player_video_stage')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('player_subtitle_stage')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('player_control_dock')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('player_sub_mode_btn')),
          findsOneWidget);
      expect(
          find.byKey(const ValueKey<String>('player_dict_card')), findsNothing);
      expect(find.byKey(const ValueKey<String>('player_transcript_card')),
          findsNothing);
      expect(find.byKey(const ValueKey<String>('iphone_view_mode_toggle')),
          findsNothing);
    });
  });
}
