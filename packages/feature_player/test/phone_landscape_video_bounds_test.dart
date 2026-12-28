import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

void main() {
  Future<FakeMediaEngine> pumpPhoneRotatedPlayer(
    WidgetTester tester, {
    required Size size,
    required EdgeInsets safePadding,
    double bottomNavHeight = 56.0,
    double? videoAspectRatio,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final engine = FakeMediaEngine(
      duration: const Duration(seconds: 60),
      videoAspectRatio: videoAspectRatio,
    );
    addTearDown(engine.dispose);

    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    final isLandscape = size.width > size.height;
    final deviceClass = DeviceClass(
      os: HostOperatingSystem.ios,
      formFactor: DeviceFormFactor.phone,
      orientation: isLandscape
          ? ScreenOrientation.landscape
          : ScreenOrientation.portrait,
    );

    const request = PlayerLaunchRequest(
      mediaId: 'm-phone-rotate',
      title: 'S01E01 · Midnight in Eden',
      sourceScheme: 'local',
      sourceUri: '/tmp/demo.mp4',
      initialPositionMs: 4000,
      primaryLanguageCode: 'en',
      cues: <PlayerCueItem>[
        PlayerCueItem(
          index: 0,
          startMs: 0,
          endMs: 8000,
          text:
              'We wandered through the forgotten courtyard, listening to raindrops.',
          translation: '我们漫步在被遗忘的庭院里，聆听雨滴声。',
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          ...requiredFakePlayerPortOverrides(),
          playerMediaEngineProvider.overrideWithValue(engine),
          audioSessionBridgeProvider
              .overrideWithValue(FakeAudioSessionBridge()),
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
            debugShowCheckedModeBanner: false,
            theme: buildEchoTheme(tokens, Brightness.light),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: safePadding,
                viewPadding: safePadding,
              ),
              child: child!,
            ),
            home: Scaffold(
              backgroundColor: tokens.bgCanvas,
              body: SafeArea(
                bottom: false,
                child: IntensivePlayerView(
                  request: request,
                  onBack: () {},
                ),
              ),
              bottomNavigationBar: Container(
                color: tokens.bgSurface,
                padding: EdgeInsets.only(bottom: safePadding.bottom),
                child: SizedBox(
                  height: bottomNavHeight,
                  child: const Center(child: Text('资料库 听写 闪卡 导入 我的')),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return engine;
  }

  for (final tc in const <({
    String name,
    Size size,
    EdgeInsets safe,
  })>[
    (
      name: 'iPhone 12-16 landscape 844x390',
      size: Size(844, 390),
      safe: EdgeInsets.only(left: 47, right: 47, bottom: 21),
    ),
    (
      name: 'iPhone SE landscape 667x375',
      size: Size(667, 375),
      safe: EdgeInsets.zero,
    ),
  ]) {
    testWidgets(
      '${tc.name}: video stage and fullscreen button stay within visible viewport bounds and remain tappable',
      (tester) async {
        await pumpPhoneRotatedPlayer(
          tester,
          size: tc.size,
          safePadding: tc.safe,
        );

        final bodyBottom = tc.size.height - tc.safe.bottom - 56.0;
        final videoStage =
            find.byKey(const ValueKey<String>('player_video_stage'));
        final fsBtn =
            find.byKey(const ValueKey<String>('player_fullscreen_btn'));

        expect(videoStage, findsOneWidget);
        expect(fsBtn, findsOneWidget);

        final videoRect = tester.getRect(videoStage);
        final fsRect = tester.getRect(fsBtn);

        expect(
          videoRect.bottom,
          lessThanOrEqualTo(bodyBottom + 0.5),
          reason:
              '${tc.name}: video stage bottom (${videoRect.bottom}) overflows visible body bottom ($bodyBottom)',
        );
        expect(
          fsRect.bottom,
          lessThanOrEqualTo(bodyBottom + 0.5),
          reason:
              '${tc.name}: fullscreen button (${fsRect.center}) is pushed off-screen below $bodyBottom',
        );
        expect(
          fsRect.top,
          greaterThanOrEqualTo(48.0),
          reason: '${tc.name}: fullscreen button clipped above header',
        );
        expect(
          videoRect.width / videoRect.height,
          closeTo(16 / 9, 0.05),
          reason: '${tc.name}: video aspect ratio must stay un-distorted',
        );

        // Reveal video controls and verify fullscreen button is actually hit-testable.
        await tester.tap(videoStage);
        await tester.pumpAndSettle();
        final prevFatal = WidgetController.hitTestWarningShouldBeFatal;
        WidgetController.hitTestWarningShouldBeFatal = true;
        try {
          await tester.tap(fsBtn);
          await tester.pumpAndSettle();
        } finally {
          WidgetController.hitTestWarningShouldBeFatal = prevFatal;
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'iPhone landscape 844x390 with 4:3 and 2.39:1 ratios keeps exact aspect ratio and fullscreen button reachable',
    (tester) async {
      final engine = await pumpPhoneRotatedPlayer(
        tester,
        size: const Size(844, 390),
        safePadding: const EdgeInsets.only(left: 47, right: 47, bottom: 21),
        videoAspectRatio: 4 / 3,
      );
      const bodyBottom = 390.0 - 21.0 - 56.0;
      final videoStage =
          find.byKey(const ValueKey<String>('player_video_stage'));
      final fsBtn =
          find.byKey(const ValueKey<String>('player_fullscreen_btn'));

      final classicRect = tester.getRect(videoStage);
      expect(classicRect.bottom, lessThanOrEqualTo(bodyBottom + 0.5));
      expect(classicRect.width / classicRect.height, closeTo(4 / 3, 0.05));
      expect(tester.getRect(fsBtn).bottom, lessThanOrEqualTo(bodyBottom + 0.5));

      engine.setVideoAspectRatio(2.39);
      await tester.pumpAndSettle();
      final wideRect = tester.getRect(videoStage);
      expect(wideRect.bottom, lessThanOrEqualTo(bodyBottom + 0.5));
      expect(wideRect.width / wideRect.height, closeTo(2.39, 0.05));
      expect(tester.getRect(fsBtn).bottom, lessThanOrEqualTo(bodyBottom + 0.5));
      expect(tester.takeException(), isNull);
    },
  );
}
