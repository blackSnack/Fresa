import 'dart:convert';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

void main() {
  late FakeMediaEngine fakeEngine;

  setUp(() {
    fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
  });

  tearDown(() async {
    await fakeEngine.dispose();
  });

  const request = PlayerLaunchRequest(
    mediaId: 'ui-regression-1',
    title: 'Understand FAST English in 2027 [480p]',
    sourceScheme: 'asset',
    sourceUri: 'assets/demo/demo_sprite_fright.mp4',
    primaryLanguageCode: 'en',
    primaryTrackBindingId: 'bind-ui-reg-1',
    effectiveSubtitleDigest: 'digest-ui-reg-1',
    primaryLanguageMatchStatus: SubtitleLanguageMatchStatus.matched,
    cues: <PlayerCueItem>[
      PlayerCueItem(
        index: 0,
        startMs: 1000,
        endMs: 5500,
        text: 'Hello dark matter cartographer.',
        translation: '你好暗物质制图师。',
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

  Widget appHarness({
    PlayerLaunchRequest launchRequest = request,
    List<Override> overrides = const <Override>[],
    DeviceClass deviceClass = const DeviceClass(
      os: HostOperatingSystem.windows,
      formFactor: DeviceFormFactor.desktop,
      orientation: ScreenOrientation.landscape,
    ),
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: <Override>[
        ...requiredFakePlayerPortOverrides(),
        playerMediaEngineProvider.overrideWithValue(fakeEngine),
        audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
        clipTimelineStrategyProvider.overrideWithValue(
          const MagneticClipTimelineStrategy(),
        ),
        frameThumbnailPortProvider.overrideWithValue(
          InMemoryFrameThumbnailPort(),
        ),
        ...overrides,
      ],
      child: EchoDeviceClassScope(
        deviceClass: deviceClass,
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: Scaffold(
            body: IntensivePlayerView(
              request: launchRequest,
              onBack: _noop,
            ),
          ),
        ),
      ),
    );
  }

  Future<Rect> expectTabletPillClearsStageAndFullscreen(
    WidgetTester tester, {
    required String label,
    required bool isDesktop,
  }) async {
    final videoStage = find.byKey(const ValueKey<String>('player_video_stage'));
    final mouseRegion =
        find.byKey(const ValueKey<String>('player_video_stage_mouse_region'));
    final fullscreenBtn =
        find.byKey(const ValueKey<String>('player_fullscreen_btn'));
    final subtitleStage =
        find.byKey(const ValueKey<String>('player_subtitle_stage'));
    final pillBtn =
        find.byKey(const ValueKey<String>('tablet_transcript_floating_btn'));

    // Reveal bottom video controls so fullscreen button rect is active.
    if (isDesktop) {
      final hover = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await hover.addPointer(location: tester.getCenter(mouseRegion));
      addTearDown(hover.removePointer);
      await tester.pumpAndSettle();
    } else {
      await tester.tap(videoStage);
      await tester.pumpAndSettle();
    }

    expect(pillBtn, findsOneWidget);
    expect(fullscreenBtn, findsOneWidget);
    final pillRect = tester.getRect(pillBtn);
    final videoRect = tester.getRect(videoStage);
    final fullscreenRect = tester.getRect(fullscreenBtn);
    final subtitleRect = tester.getRect(subtitleStage);

    expect(
      pillRect.overlaps(videoRect),
      isFalse,
      reason: '字幕流 pill ($pillRect) overlaps video stage ($videoRect) at $label',
    );
    expect(
      pillRect.overlaps(fullscreenRect),
      isFalse,
      reason:
          '字幕流 pill ($pillRect) overlaps fullscreen button ($fullscreenRect) at $label',
    );
    expect(
      pillRect.overlaps(subtitleRect),
      isFalse,
      reason:
          '字幕流 pill ($pillRect) overlaps subtitle stage ($subtitleRect) at $label',
    );
    return pillRect;
  }

  group('Player UI regressions', () {
    testWidgets(
        'narrow 184px phone layout and word popover never overflow horizontally',
        (tester) async {
      final errors = <FlutterErrorDetails>[];
      final previousOnError = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = previousOnError);
      await tester.binding.setSurfaceSize(const Size(184, 681));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        appHarness(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.phone,
            orientation: ScreenOrientation.portrait,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Subtitle track management is now available from the bottom dock,
      // while the old header button remains removed to protect narrow layouts.
      expect(
        find.byKey(const ValueKey<String>('player_subtitle_mgr_btn')),
        findsOneWidget,
      );
      expect(find.text('字幕'), findsNothing);

      final stage = find.byKey(const ValueKey<String>('player_subtitle_stage'));
      await tester.tap(
        find.descendant(of: stage, matching: find.text('cartographer.')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('player_word_popover')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      expect(errors, isEmpty);
    });

    testWidgets(
        'playback speed menu exposes 0.5/1.0/1.2/1.5/2.0 and applies the chosen rate',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(appHarness());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('player_rate_menu')));
      await tester.pumpAndSettle();
      for (final label in <String>['0.5x', '1.0x', '1.2x', '1.5x', '2.0x']) {
        expect(find.text(label), findsWidgets);
      }
      await tester.tap(find.text('1.5x').last);
      await tester.pumpAndSettle();
      expect(fakeEngine.currentState.rate, closeTo(1.5, 0.001));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('player_rate_menu')),
          matching: find.text('1.5x'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey<String>('player_rate_menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('0.5x').last);
      await tester.pumpAndSettle();
      expect(fakeEngine.currentState.rate, closeTo(0.5, 0.001));

      await tester.tap(find.byKey(const ValueKey<String>('player_rate_menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2.0x').last);
      await tester.pumpAndSettle();
      expect(fakeEngine.currentState.rate, closeTo(2.0, 0.001));
    });

    testWidgets('already saved flashcard shows delete action', (tester) async {
      final profiles = InMemoryLanguageProfileService()
        ..savedWordCards.add((
          id: 'fc-cartographer',
          languageCode: 'en',
          lemma: 'cartographer',
          frontText: 'cartographer',
        ));
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        appHarness(
          overrides: [languageProfileServiceProvider.overrideWithValue(profiles)],
        ),
      );
      await tester.pumpAndSettle();

      final stage = find.byKey(const ValueKey<String>('player_subtitle_stage'));
      await tester.tap(
        find.descendant(of: stage, matching: find.text('cartographer.')),
      );
      await tester.pumpAndSettle();

      final button =
          find.byKey(const ValueKey<String>('add_word_flashcard_btn'));
      expect(button, findsOneWidget);
      expect(find.text('删除闪卡'), findsOneWidget);
      expect(find.text('+ 收入闪卡'), findsNothing);
      expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    });

    testWidgets('tapping a highlighted subtitle word keeps its underline',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(appHarness());
      await tester.pumpAndSettle();

      final stage = find.byKey(const ValueKey<String>('player_subtitle_stage'));
      final wordFinder = find.descendant(
        of: stage,
        matching: find.text('cartographer.'),
      );
      await tester.tap(wordFinder);
      await tester.pumpAndSettle();

      final container = tester.widget<Container>(
        find
            .ancestor(
              of: wordFinder,
              matching: find.byType(Container),
            )
            .first,
      );
      final decoration = container.decoration! as BoxDecoration;
      expect(decoration.border, isNotNull);
      final border = decoration.border! as Border;
      expect(border.bottom.width, 2);
    });

    testWidgets(
        'playback progress is persisted so continue learning resumes at the saved position',
        (tester) async {
      final writer = InMemoryMediaMetadataWritePort();
      final container = ProviderContainer(
        overrides: [
          ...requiredFakePlayerPortOverrides(),
          playerMediaEngineProvider.overrideWithValue(fakeEngine),
          audioSessionBridgeProvider.overrideWithValue(
            FakeAudioSessionBridge(),
          ),
          playerMediaMetadataWritePortProvider.overrideWithValue(writer),
        ],
      );
      addTearDown(container.dispose);

      container.read(intensivePlayerControllerProvider(request).notifier);
      await fakeEngine.seek(const Duration(seconds: 7));
      await fakeEngine.pause();
      await tester.pump(const Duration(milliseconds: 100));

      expect(writer.lastPositionByMediaId[request.mediaId], 7000);
    });

    testWidgets('clipper preview restores the entry playback position on close',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(appHarness());
      await tester.pumpAndSettle();
      await fakeEngine.seek(const Duration(seconds: 7));
      await fakeEngine.play();
      await tester.pump();

      await tester.tap(
        find.byKey(const ValueKey<String>('player_clipper_toggle_btn')),
      );
      await tester.pumpAndSettle();
      expect(fakeEngine.currentState.isPlaying, isFalse);
      expect(fakeEngine.currentState.position, const Duration(seconds: 6));

      await tester
          .tap(find.byKey(const ValueKey<String>('clipper_cancel_btn')));
      await tester.pump(const Duration(milliseconds: 180));
      expect(fakeEngine.currentState.position, const Duration(seconds: 7));
      expect(fakeEngine.currentState.isPlaying, isTrue);
    });

    testWidgets(
        'clip preview owns the scrubber and removes the full-video progress bar',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(appHarness());
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('player_scrubber_progress')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('player_clipper_toggle_btn')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('player_scrubber_progress')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('clip_progress_bar')),
        findsOneWidget,
      );
    });

    testWidgets(
        'clipper subtitle change preserves zoom and edited selection; wheel-out then wheel-in keeps selection centered',
        (tester) async {
      const clipperRequest = PlayerLaunchRequest(
        mediaId: 'm-clip-cue-zoom',
        title: 'Long Video',
        sourceScheme: 'asset',
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
        cues: <PlayerCueItem>[
          PlayerCueItem(
            index: 0,
            startMs: 182000,
            endMs: 185000,
            text: 'Selection cue',
          ),
          PlayerCueItem(
            index: 1,
            startMs: 186000,
            endMs: 189000,
            text: 'Next playback cue',
          ),
        ],
      );
      final pngBytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
      );
      Widget buildPanel(PlayerCueItem activeCue) {
        final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
        return ProviderScope(
          overrides: [
            ...requiredFakePlayerPortOverrides(),
            playerMediaEngineProvider.overrideWithValue(fakeEngine),
            audioSessionBridgeProvider.overrideWithValue(
              FakeAudioSessionBridge(),
            ),
            clipTimelineStrategyProvider.overrideWithValue(
              const MagneticClipTimelineStrategy(),
            ),
            clipThumbnailFetcherProvider.overrideWithValue(
              (uri, position) async => pngBytes,
            ),
          ],
          child: EchoDeviceClassScope(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.windows,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
            child: MaterialApp(
              theme: buildEchoTheme(tokens, Brightness.light),
              home: Scaffold(
                body: MagneticClipperPanel(
                  request: clipperRequest,
                  activeCue: activeCue,
                  totalDurationMs: 60 * 60 * 1000,
                  onClose: () {},
                ),
              ),
            ),
          ),
        );
      }

      await tester.binding.setSurfaceSize(const Size(1000, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(buildPanel(clipperRequest.cues.first));
      await tester.pumpAndSettle();

      final progressFinder =
          find.byKey(const ValueKey<String>('clipper_zoom_label'));
      double progress() =>
          tester.widget<LinearProgressIndicator>(progressFinder).value ?? 0;
      String viewWindow() =>
          tester
              .widget<Semantics>(
                find.byKey(
                  const ValueKey<String>('clipper_timeline_semantics'),
                ),
              )
              .properties
              .value ??
          '';

      // Zoom in, then change the active subtitle cue: zoom must not reset.
      await tester
          .tap(find.byKey(const ValueKey<String>('clipper_zoom_in_btn')));
      await tester.pump();
      await tester
          .tap(find.byKey(const ValueKey<String>('clipper_zoom_in_btn')));
      await tester.pump();
      final zoomed = progress();
      final viewBefore = viewWindow();
      expect(zoomed, greaterThan(0.0));

      await tester.pumpWidget(buildPanel(clipperRequest.cues[1]));
      await tester.pump();
      expect(progress(), zoomed);
      expect(viewWindow(), viewBefore);

      // Wheel all the way out to the full-video overview, then back in to the
      // deepest zoom: selection (03:02-03:05) must remain visible and centered.
      final timeline = find.byKey(const ValueKey<String>('clipper_timeline'));
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester
          .sendEventToBinding(pointer.hover(tester.getCenter(timeline)));
      for (var i = 0; i < 20; i++) {
        await tester.sendEventToBinding(
          pointer.scroll(const Offset(0, 120)),
        );
        await tester.pump();
      }
      expect(progress(), closeTo(0.0, 0.001));
      for (var i = 0; i < 20; i++) {
        await tester.sendEventToBinding(
          pointer.scroll(const Offset(0, -120)),
        );
        await tester.pump();
      }
      expect(progress(), closeTo(1.0, 0.001));
      // The view window should be around the selection, not video midpoint.
      final parts = viewWindow().split('-').map(int.parse).toList();
      final viewStart = parts[0];
      final viewEnd = parts[1];
      expect(viewEnd - viewStart, MagneticSnapMath.detailZoomSpanMs);
      expect(viewStart, lessThanOrEqualTo(182000));
      expect(viewEnd, greaterThanOrEqualTo(185000));
      expect(find.text('03:02.000 — 03:05.000'), findsOneWidget);

      // Selection handles remain draggable after the wheel round trip.
      final endHandle =
          find.byKey(const ValueKey<String>('clipper_end_handle'));
      final drag = await tester.startGesture(tester.getCenter(endHandle));
      for (var i = 0; i < 8; i++) {
        await drag.moveBy(const Offset(8, 0));
        await tester.pump();
      }
      await drag.up();
      await tester.pump();
      expect(find.text('03:02.000 — 03:05.000'), findsNothing);
    });

    for (final preset in const <({
      String name,
      Size size,
      DeviceClass deviceClass,
    })>[
      (
        name: 'desktop narrow 760x720',
        size: Size(760, 720),
        deviceClass: DeviceClass(
          os: HostOperatingSystem.windows,
          formFactor: DeviceFormFactor.desktop,
          orientation: ScreenOrientation.landscape,
        ),
      ),
      (
        name: 'iPad portrait 768x1024',
        size: Size(768, 1024),
        deviceClass: DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.tablet,
          orientation: ScreenOrientation.portrait,
        ),
      ),
      (
        name: 'iPad Slide Over 375x1024',
        size: Size(375, 1024),
        deviceClass: DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.tablet,
          orientation: ScreenOrientation.portrait,
        ),
      ),
    ]) {
      testWidgets(
          'tablet transcript pill clears video stage, fullscreen button, and subtitle stage (${preset.name})',
          (tester) async {
        await tester.binding.setSurfaceSize(preset.size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          appHarness(deviceClass: preset.deviceClass),
        );
        await tester.pumpAndSettle();

        final pillBtn =
            find.byKey(const ValueKey<String>('tablet_transcript_floating_btn'));
        await expectTabletPillClearsStageAndFullscreen(
          tester,
          label: preset.name,
          isDesktop: preset.deviceClass.formFactor == DeviceFormFactor.desktop,
        );

        // Verify scrolling keeps pill clear of the video stage and fullscreen button.
        await tester.drag(
          find.byType(SingleChildScrollView).first,
          const Offset(0, -180),
        );
        await tester.pumpAndSettle();
        final scrolledPillRect = tester.getRect(pillBtn);
        expect(
          scrolledPillRect.overlaps(
            tester.getRect(
              find.byKey(const ValueKey<String>('player_video_stage')),
            ),
          ),
          isFalse,
        );
        expect(
          scrolledPillRect.overlaps(
            tester.getRect(
              find.byKey(const ValueKey<String>('player_fullscreen_btn')),
            ),
          ),
          isFalse,
        );
        await tester.drag(
          find.byType(SingleChildScrollView).first,
          const Offset(0, 180),
        );
        await tester.pumpAndSettle();

        // Tapping the pill opens the synced transcript modal and cue tap seeks.
        await tester.tap(pillBtn);
        await tester.pumpAndSettle();
        final modalDialog = find.byType(Dialog);
        expect(
          find.descendant(of: modalDialog, matching: find.text('同步字幕流')),
          findsOneWidget,
        );
        await tester.tap(
          find.descendant(
            of: modalDialog,
            matching: find.text('Dark matter cartographer.'),
          ),
        );
        await tester.pumpAndSettle();
        expect(modalDialog, findsNothing);
        expect(fakeEngine.currentState.position, const Duration(seconds: 6));

        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
        'unsubtitled iPad Slide Over 375x1024 keeps text-only empty state and transcript pill clear without overflow',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(375, 1024));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const emptyRequest = PlayerLaunchRequest(
        mediaId: 'ui-regression-empty-375',
        title: 'Unsubtitled Slide Over',
        sourceScheme: 'local',
        sourceUri: '/tmp/empty_375.mp4',
        cues: <PlayerCueItem>[],
      );
      await tester.pumpWidget(
        appHarness(
          launchRequest: emptyRequest,
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.tablet,
            orientation: ScreenOrientation.portrait,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pillRect = await expectTabletPillClearsStageAndFullscreen(
        tester,
        label: 'unsubtitled iPad Slide Over 375x1024',
        isDesktop: false,
      );
      final emptyCopy = find.text('当前资源尚未绑定字幕');
      expect(emptyCopy, findsOneWidget);
      expect(pillRect.overlaps(tester.getRect(emptyCopy)), isFalse);
      for (final key in const <String>[
        'empty_sub_local_btn',
        'empty_sub_online_btn',
        'empty_sub_ai_btn',
      ]) {
        expect(find.byKey(ValueKey<String>(key)), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'desktop 1280x800 and phone 390x844 keep their respective transcript entry layouts',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(appHarness());
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('tablet_transcript_floating_btn')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('player_transcript_card')),
        findsOneWidget,
      );

      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(
        appHarness(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.phone,
            orientation: ScreenOrientation.portrait,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('tablet_transcript_floating_btn')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('phone_transcript_floating_btn')),
        findsOneWidget,
      );
    });

    testWidgets(
        'phone controls bar exposes independent position/duration text semantics and accessible play/pause button',
        (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          appHarness(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.portrait,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final stage = find.byKey(const ValueKey<String>('player_video_stage'));
        await tester.tap(stage);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));

        final posSemantics = tester.getSemantics(find.bySemanticsLabel('00:00'));
        final durSemantics = tester.getSemantics(find.bySemanticsLabel('00:30'));
        expect(posSemantics.label, '00:00');
        expect(posSemantics.childrenCount, 0);
        expect(
          posSemantics.getSemanticsData().hasAction(SemanticsAction.tap),
          isFalse,
        );
        expect(durSemantics.label, '00:30');
        expect(durSemantics.childrenCount, 0);
        expect(
          durSemantics.getSemanticsData().hasAction(SemanticsAction.tap),
          isFalse,
        );

        final playBtn = find.bySemanticsLabel('播放');
        expect(playBtn, findsOneWidget);
        final playData = tester.getSemantics(playBtn).getSemanticsData();
        expect(playData.flagsCollection.isButton, isTrue);
        expect(playData.hasAction(SemanticsAction.tap), isTrue);

        await tester.tap(playBtn);
        await tester.pump(const Duration(milliseconds: 50));
        expect(fakeEngine.currentState.isPlaying, isTrue);
        expect(find.bySemanticsLabel('暂停'), findsOneWidget);

        await tester.tap(find.bySemanticsLabel('暂停'));
        await tester.pump(const Duration(milliseconds: 50));
        expect(fakeEngine.currentState.isPlaying, isFalse);
        expect(find.bySemanticsLabel('播放'), findsOneWidget);

        // Drain the 3s controls auto-hide timer before teardown.
        await tester.pump(const Duration(seconds: 4));
      } finally {
        semantics.dispose();
      }
    });
  });
}

void _noop() {}
