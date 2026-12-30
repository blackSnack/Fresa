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
  late PlayerLaunchRequest request;

  setUp(() {
    fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 90));
    request = const PlayerLaunchRequest(
      mediaId: 'semantics-contract-1',
      title: 'Semantics Contract Episode',
      sourceScheme: 'asset',
      sourceUri: 'assets/demo/demo_sprite_fright.mp4',
      cues: <PlayerCueItem>[
        PlayerCueItem(
          index: 0,
          startMs: 1000,
          endMs: 5000,
          text: 'Hello accessibility contract.',
          translation: '你好无障碍契约。',
        ),
      ],
    );
  });

  tearDown(() async {
    await fakeEngine.dispose();
  });

  Widget buildHarness({required DeviceClass deviceClass}) {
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

  List<SemanticsNode> collectSubtreeSemantics(SemanticsNode root) {
    final result = <SemanticsNode>[];
    void visit(SemanticsNode node) {
      result.add(node);
      node.visitChildren((child) {
        visit(child);
        return true;
      });
    }

    visit(root);
    return result;
  }

  group('Player control-bar accessibility semantics contract (#297, #308)', () {
    testWidgets(
      'Desktop control bar exposes independent time leaf nodes and non-empty isButton labels without GestureDetector swallowing',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.binding.setSurfaceSize(const Size(1280, 800));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            buildHarness(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.windows,
                formFactor: DeviceFormFactor.desktop,
                orientation: ScreenOrientation.landscape,
              ),
            ),
          );
          await tester.pumpAndSettle();

          await fakeEngine.seek(const Duration(seconds: 12));
          await tester.pump();

          // Reveal desktop hover overlay (pumpAndSettle lets the 3s auto-hide
          // timer elapse, hiding AnimatedOpacity semantics).
          final mouse =
              await tester.createGesture(kind: PointerDeviceKind.mouse);
          await mouse.addPointer(location: Offset.zero);
          addTearDown(mouse.removePointer);
          final stageRegion = find.byKey(
            const ValueKey<String>('player_video_stage_mouse_region'),
          );
          await mouse.moveTo(tester.getCenter(stageRegion));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));

          final playBtnFinder =
              find.byKey(const ValueKey<String>('player_scrubber_play_btn'));
          expect(playBtnFinder, findsOneWidget);

          final posTextFinder = find.text('00:12');
          final durTextFinder = find.text('01:30');
          expect(posTextFinder, findsOneWidget);
          expect(durTextFinder, findsOneWidget);

          // 1. Independent time leaf nodes (must not be merged into a single
          //    ancestor GestureDetector node).
          final posSemantics = tester.getSemantics(posTextFinder);
          final durSemantics = tester.getSemantics(durTextFinder);
          expect(posSemantics.label, '00:12');
          expect(durSemantics.label, '01:30');
          expect(posSemantics.id, isNot(equals(durSemantics.id)));
          expect(posSemantics.childrenCount, 0);
          expect(durSemantics.childrenCount, 0);

          // 2. Play/pause scrubber button exposes non-empty isButton label and
          //    updates dynamically between paused ('播放') and playing ('暂停').
          final playSemanticsPaused = tester.getSemantics(playBtnFinder);
          expect(
            playSemanticsPaused.flagsCollection.isButton,
            isTrue,
            reason:
                'player_scrubber_play_btn must expose SemanticsFlag.isButton',
          );
          expect(playSemanticsPaused.label.trim(), '播放');
          expect(playSemanticsPaused.id, isNot(equals(posSemantics.id)));

          // Fullscreen button exposes non-empty isButton label/tooltip.
          final fullscreenBtnFinder =
              find.byKey(const ValueKey<String>('player_fullscreen_btn'));
          expect(fullscreenBtnFinder, findsOneWidget);
          final fullscreenSemantics = tester.getSemantics(fullscreenBtnFinder);
          expect(fullscreenSemantics.flagsCollection.isButton, isTrue);
          expect(
            '${fullscreenSemantics.label}${fullscreenSemantics.tooltip}'.trim(),
            '全屏',
          );
          expect(find.bySemanticsLabel('全屏'), findsOneWidget);

          // 3. Every button semantics node inside the control bar row must have
          //    a non-empty label.
          final controlBarRowFinder = find.ancestor(
            of: playBtnFinder,
            matching: find.byType(Row),
          );
          expect(controlBarRowFinder, findsWidgets);
          final barRootSemantics =
              tester.getSemantics(controlBarRowFinder.first);
          final barNodes = collectSubtreeSemantics(barRootSemantics);
          final buttonNodes = barNodes
              .where((n) => n.flagsCollection.isButton)
              .toList(growable: false);
          expect(
            buttonNodes,
            isNotEmpty,
            reason:
                'Control bar must expose at least one isButton semantics node',
          );
          for (final node in buttonNodes) {
            final combinedLabel = '${node.label}${node.tooltip}'.trim();
            expect(
              combinedLabel,
              isNotEmpty,
              reason:
                  'Control-bar isButton node #${node.id} had an empty label',
            );
          }

          // 4. Tapping play button toggles playback and updates semantic label.
          await tester.tap(playBtnFinder);
          await tester.pump();
          expect(fakeEngine.currentState.isPlaying, isTrue);
          final playSemanticsPlaying = tester.getSemantics(playBtnFinder);
          expect(playSemanticsPlaying.flagsCollection.isButton, isTrue);
          expect(playSemanticsPlaying.label.trim(), '暂停');
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'iPhone portrait control bar preserves independent time leaf nodes and non-empty isButton labels for XCUITest',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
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

          await fakeEngine.seek(const Duration(seconds: 25));
          await tester.pump();

          // Tap video stage to reveal touch control bar (pumpAndSettle lets the
          // 3s auto-hide timer expire).
          final stageFinder =
              find.byKey(const ValueKey<String>('player_video_stage'));
          await tester.tap(stageFinder);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));

          final posSemantics = tester.getSemantics(find.text('00:25'));
          final durSemantics = tester.getSemantics(find.text('01:30'));
          expect(posSemantics.label, '00:25');
          expect(durSemantics.label, '01:30');
          expect(posSemantics.id, isNot(equals(durSemantics.id)));

          final playBtnFinder =
              find.byKey(const ValueKey<String>('player_scrubber_play_btn'));
          final playSemantics = tester.getSemantics(playBtnFinder);
          expect(playSemantics.flagsCollection.isButton, isTrue);
          expect(playSemantics.label.trim(), '播放');

          final rateMenuFinder =
              find.byKey(const ValueKey<String>('player_bar_rate_menu'));
          expect(rateMenuFinder, findsOneWidget);
          final rateSemantics = tester.getSemantics(rateMenuFinder);
          expect(
            '${rateSemantics.label}${rateSemantics.tooltip}'.trim(),
            isNotEmpty,
          );

          final fullscreenSemantics = tester.getSemantics(
            find.byKey(const ValueKey<String>('player_fullscreen_btn')),
          );
          expect(fullscreenSemantics.flagsCollection.isButton, isTrue);
          expect(
            '${fullscreenSemantics.label}${fullscreenSemantics.tooltip}'.trim(),
            '全屏',
          );
          expect(find.bySemanticsLabel('全屏'), findsOneWidget);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });
}
