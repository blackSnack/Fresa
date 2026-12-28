import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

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

  Widget buildHarness({
    DeviceClass deviceClass = const DeviceClass(
      os: HostOperatingSystem.windows,
      formFactor: DeviceFormFactor.desktop,
      orientation: ScreenOrientation.landscape,
    ),
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: [
        ...requiredFakePlayerPortOverrides(),
        playerMediaEngineProvider.overrideWithValue(fakeEngine),
        audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
        clipTimelineStrategyProvider.overrideWithValue(
          const MagneticClipTimelineStrategy(),
        ),
        frameThumbnailPortProvider.overrideWithValue(
          InMemoryFrameThumbnailPort(),
        ),
      ],
      child: EchoDeviceClassScope(
        deviceClass: deviceClass,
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
        'iPad portrait (768x1024) switches to compact single-column with transcript pill and anchored word popover (#290)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(768, 1024));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildHarness(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.tablet,
            orientation: ScreenOrientation.portrait,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('tablet_transcript_floating_btn')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey<String>('player_dict_card')),
          findsNothing);
      expect(find.byKey(const ValueKey<String>('player_transcript_card')),
          findsNothing);
    });

    testWidgets(
        'iPhone portrait (390x844) keeps the clean subtitle-only V6 flow',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildHarness(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.phone,
            orientation: ScreenOrientation.portrait,
          ),
        ),
      );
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

      // Transcript button aligns horizontally with the mic button row.
      final micCenterY = tester
          .getCenter(find.byKey(const ValueKey<String>('player_shadow_toggle_btn')))
          .dy;
      final transcriptCenterY = tester
          .getCenter(
            find.byKey(const ValueKey<String>('phone_transcript_floating_btn')),
          )
          .dy;
      expect((transcriptCenterY - micCenterY).abs(), lessThanOrEqualTo(1.0));

      // Fixed-frame phone portrait (#262/#269): video renders at its natural
      // 16:9 ratio on top (no extra vertical black bars), the subtitle card
      // absorbs the fixed remainder, and the bottom dock is pinned near the
      // bottom edge.
      final videoRect = tester.getRect(
        find.byKey(const ValueKey<String>('player_video_stage')),
      );
      final subtitleRect = tester.getRect(
        find.byKey(const ValueKey<String>('player_subtitle_stage')),
      );
      final dockRect = tester.getRect(
        find.byKey(const ValueKey<String>('player_control_dock')),
      );
      final expected16x9H = videoRect.width * 9 / 16;
      expect(videoRect.height, closeTo(expected16x9H, 1.0));
      expect(subtitleRect.height, greaterThan(200));
      expect(844 - dockRect.bottom, lessThanOrEqualTo(24));
      expect(dockRect.top, greaterThan(subtitleRect.bottom));

      // Tapping a word shows the popover via OverlayPortal with 0px shift on subtitle stage.
      final stageBeforeTop = tester
          .getTopLeft(find.byKey(const ValueKey<String>('player_subtitle_stage')))
          .dy;
      await tester.tap(find.text('adorable'));
      await tester.pumpAndSettle();
      final stageAfterTop = tester
          .getTopLeft(find.byKey(const ValueKey<String>('player_subtitle_stage')))
          .dy;
      expect(stageAfterTop, stageBeforeTop);
      expect(
        find.byKey(const ValueKey<String>('player_word_popover')),
        findsOneWidget,
      );
    });
  });

  group('Player control visibility state machine, cursor and short windows',
      () {
    double controlsOpacity(WidgetTester tester) {
      final opacity = tester.widget<AnimatedOpacity>(
        find
            .ancestor(
              of: find.byKey(
                const ValueKey<String>('player_scrubber_play_btn'),
              ),
              matching: find.byType(AnimatedOpacity),
            )
            .first,
      );
      return opacity.opacity;
    }

    testWidgets(
        'desktop hover/move reveals controls, hides after 3s idle, exit preserves state and click toggles playback',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(buildHarness());
      await tester.pumpAndSettle();

      final stage = find.byKey(const ValueKey<String>('player_video_stage'));
      expect(controlsOpacity(tester), 0);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      final stageCenter = tester.getCenter(stage);
      await mouse.moveTo(stageCenter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(controlsOpacity(tester), 1);

      // Continuous movement keeps them visible.
      await tester.pump(const Duration(seconds: 1));
      await mouse.moveTo(stageCenter + const Offset(12, 0));
      await tester.pump(const Duration(seconds: 1));
      await mouse.moveTo(stageCenter + const Offset(24, 0));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 200));
      expect(controlsOpacity(tester), 1);

      // 3 seconds after the last movement they hide.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 200));
      expect(controlsOpacity(tester), 0);

      // Reveal again, then leave the player: visibility is preserved.
      await mouse.moveTo(stageCenter + const Offset(6, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(controlsOpacity(tester), 1);
      await mouse.moveTo(const Offset(4, 4));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 200));
      expect(controlsOpacity(tester), 1);

      // Mouse left-click on the video toggles play/pause.
      await mouse.moveTo(stageCenter);
      await tester.pump();
      final rect = tester.getRect(stage);
      await mouse.down(Offset(rect.left + rect.width * 0.4, rect.top + 60));
      await mouse.up();
      await tester.pump();
      expect(fakeEngine.currentState.isPlaying, isTrue);
      await mouse.moveTo(stageCenter);
      await mouse.down(Offset(rect.left + rect.width * 0.4, rect.top + 60));
      await mouse.up();
      await tester.pump();
      expect(fakeEngine.currentState.isPlaying, isFalse);

      // Progress cursor is a regular click pointer, not a resize arrow.
      expect(
        tester
            .widget<MouseRegion>(
              find.byKey(const ValueKey<String>('player_scrubber_progress')),
            )
            .cursor,
        SystemMouseCursors.click,
      );
      await mouse.removePointer();
    });

    testWidgets(
        'touch single tap only reveals controls, double tap toggles playback once',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        buildHarness(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.phone,
            orientation: ScreenOrientation.portrait,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final stage = find.byKey(const ValueKey<String>('player_video_stage'));
      expect(controlsOpacity(tester), 0);

      await tester.tapAt(tester.getCenter(stage));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(controlsOpacity(tester), 1);
      expect(fakeEngine.currentState.isPlaying, isFalse);

      // After 3s idle the touch controls hide again.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 200));
      expect(controlsOpacity(tester), 0);

      // Double tap toggles playback exactly once.
      final center = tester.getCenter(stage);
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 400));
      expect(fakeEngine.currentState.isPlaying, isTrue);
      await tester.pumpAndSettle(const Duration(milliseconds: 250));
    });

    testWidgets(
        'resizing across breakpoints and short heights never throws layout errors',
        (tester) async {
      final errors = <FlutterErrorDetails>[];
      final previousOnError = FlutterError.onError;
      FlutterError.onError = errors.add;
      try {
        await tester.pumpWidget(buildHarness());
        for (final size in const <Size>[
          Size(1280, 800),
          Size(1024, 720),
          Size(900, 700),
          Size(768, 1024),
          Size(600, 480),
          Size(390, 844),
          Size(390, 220),
          Size(1280, 800),
        ]) {
          await tester.binding.setSurfaceSize(size);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));
          expect(tester.takeException(), isNull, reason: 'resize $size');
        }
      } finally {
        FlutterError.onError = previousOnError;
      }
      addTearDown(() => tester.binding.setSurfaceSize(null));
      expect(
        errors.map((e) => e.exceptionAsString()).toList(),
        isEmpty,
      );
    });

    testWidgets(
        'tablet clipper layout stays scrollable at the real 980px window and never paints a yellow overflow strip',
        (tester) async {
      final errors = <FlutterErrorDetails>[];
      final previousOnError = FlutterError.onError;
      FlutterError.onError = errors.add;
      try {
        await tester.binding.setSurfaceSize(const Size(980, 665));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(buildHarness());
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('player_clipper_toggle_btn')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.byKey(const ValueKey<String>('magnetic_clipper_panel')),
          findsOneWidget,
        );
      } finally {
        FlutterError.onError = previousOnError;
      }
      expect(
        errors.where(
          (error) => error
              .exceptionAsString()
              .toLowerCase()
              .contains('bottom overflowed'),
        ),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('transcript auto-follows the active cue on long lists',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 300));
      final cues = List<PlayerCueItem>.generate(
        80,
        (i) => PlayerCueItem(
          index: i,
          startMs: 1000 + i * 3000,
          endMs: 3000 + i * 3000,
          text: 'Transcript cue number $i',
        ),
      );
      request = PlayerLaunchRequest(
        mediaId: 'many-cues',
        title: 'Many cues',
        sourceScheme: 'asset',
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
        cues: cues,
      );
      await tester.pumpWidget(buildHarness());
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(IntensivePlayerView)),
      );
      await container
          .read(intensivePlayerControllerProvider(request).notifier)
          .jumpToCue(45);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.byKey(const ValueKey<String>('player_cue_row_45')),
        findsOneWidget,
      );
    });
  });
}
