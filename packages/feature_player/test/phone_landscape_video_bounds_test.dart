import 'dart:io';
import 'dart:ui' as ui;

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

Future<void> _loadShotFonts() async {
  final dir = Platform.environment['FRESA_303_SCREENSHOT_DIR'];
  if (dir == null || dir.isEmpty) return;
  Future<void> loadFont(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var loaded = false;
    for (final p in paths) {
      final f = File(p);
      if (!f.existsSync()) continue;
      loader.addFont(f.readAsBytes().then((b) => ByteData.sublistView(b)));
      loaded = true;
    }
    if (loaded) await loader.load();
  }

  await loadFont('Inter', const <String>[
    r'C:\Windows\Fonts\segoeui.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]);
  await loadFont('SF Mono', const <String>[
    r'C:\Windows\Fonts\consola.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]);
  await loadFont('Deng', const <String>[r'C:\Windows\Fonts\Deng.ttf']);
  await loadFont('MaterialIcons', const <String>[
    r'E:\flutter\bin\cache\artifacts\material_fonts\materialicons-regular.otf',
  ]);
}

Future<void> _maybeCapture(
  WidgetTester tester,
  GlobalKey key,
  String name,
) async {
  final dir = Platform.environment['FRESA_303_SCREENSHOT_DIR'];
  if (dir == null || dir.isEmpty) return;
  await tester.runAsync(() async {
    final boundary =
        key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) return;
    final out = File('$dir${Platform.pathSeparator}$name');
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(bytes.buffer.asUint8List());
  });
}

void main() {
  setUpAll(_loadShotFonts);

  Future<({FakeMediaEngine engine, GlobalKey boundaryKey})>
      pumpPhoneRotatedPlayer(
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

    final boundaryKey = GlobalKey();
    final baseTheme = buildEchoTheme(tokens, Brightness.light);
    final captureMode =
        (Platform.environment['FRESA_303_SCREENSHOT_DIR'] ?? '').isNotEmpty;
    final theme = captureMode
        ? baseTheme.copyWith(
            textTheme: baseTheme.textTheme.apply(
              fontFamily: 'Inter',
              fontFamilyFallback: const <String>['Deng'],
            ),
          )
        : baseTheme;

    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: ProviderScope(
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
              theme: theme,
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
      ),
    );
    await tester.pumpAndSettle();
    return (engine: engine, boundaryKey: boundaryKey);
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
        final ctx = await pumpPhoneRotatedPlayer(
          tester,
          size: tc.size,
          safePadding: tc.safe,
        );

        final bodyBottom = tc.size.height - tc.safe.bottom - 56.0;
        final videoStage =
            find.byKey(const ValueKey<String>('player_video_stage'));
        final mediaFrame =
            find.byKey(const ValueKey<String>('player_video_media_frame'));
        final fsBtn =
            find.byKey(const ValueKey<String>('player_fullscreen_btn'));

        expect(videoStage, findsOneWidget);
        expect(mediaFrame, findsOneWidget);
        expect(fsBtn, findsOneWidget);

        final videoRect = tester.getRect(videoStage);
        final frameRect = tester.getRect(mediaFrame);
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
          frameRect.width / frameRect.height,
          closeTo(16 / 9, 0.05),
          reason: '${tc.name}: video aspect ratio must stay un-distorted',
        );

        // Reveal video controls and verify fullscreen button is actually hit-testable.
        await tester.tap(videoStage);
        await tester.pumpAndSettle();
        await _maybeCapture(
          tester,
          ctx.boundaryKey,
          '303_${tc.size.width.toInt()}x${tc.size.height.toInt()}_16x9.png',
        );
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
      '${tc.name}: 9:16 portrait video preserves ratio while transport controls stay full-width, overflow-free, and tappable',
      (tester) async {
        final ctx = await pumpPhoneRotatedPlayer(
          tester,
          size: tc.size,
          safePadding: tc.safe,
          videoAspectRatio: 9 / 16,
        );

        final bodyBottom = tc.size.height - tc.safe.bottom - 56.0;
        final videoStage =
            find.byKey(const ValueKey<String>('player_video_stage'));
        final mediaFrame =
            find.byKey(const ValueKey<String>('player_video_media_frame'));
        final playBtn =
            find.byKey(const ValueKey<String>('player_scrubber_play_btn'));
        final rateMenu =
            find.byKey(const ValueKey<String>('player_bar_rate_menu'));
        final fsBtn =
            find.byKey(const ValueKey<String>('player_fullscreen_btn'));

        // Drain any initial layout overflow exception and assert none occurred.
        expect(
          tester.takeException(),
          isNull,
          reason: '${tc.name} 9:16: control row must not overflow',
        );

        final stageRect = tester.getRect(videoStage);
        expect(stageRect.bottom, lessThanOrEqualTo(bodyBottom + 0.5));
        expect(
          stageRect.width,
          greaterThan(360.0),
          reason:
              '${tc.name} 9:16: stage/control overlay must retain usable width instead of shrinking to video width (${stageRect.width})',
        );

        // Reveal controls and assert play / rate / fullscreen are all inside
        // viewport bounds and strictly hit-testable.
        await tester.tap(videoStage);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _maybeCapture(
          tester,
          ctx.boundaryKey,
          '303_${tc.size.width.toInt()}x${tc.size.height.toInt()}_9x16.png',
        );

        final prevFatal = WidgetController.hitTestWarningShouldBeFatal;
        WidgetController.hitTestWarningShouldBeFatal = true;
        try {
          for (final btn in <Finder>[playBtn, rateMenu, fsBtn]) {
            final r = tester.getRect(btn);
            expect(r.left, greaterThanOrEqualTo(0.0));
            expect(r.right, lessThanOrEqualTo(tc.size.width));
            expect(r.top, greaterThanOrEqualTo(48.0));
            expect(r.bottom, lessThanOrEqualTo(bodyBottom + 0.5));
          }
          await tester.tap(playBtn);
          await tester.pumpAndSettle();
          await tester.tap(fsBtn);
          await tester.pumpAndSettle();
        } finally {
          WidgetController.hitTestWarningShouldBeFatal = prevFatal;
        }

        expect(mediaFrame, findsOneWidget);
        final frameRect = tester.getRect(mediaFrame);
        expect(
          frameRect.width / frameRect.height,
          closeTo(9 / 16, 0.05),
          reason: '${tc.name} 9:16: media frame aspect ratio distorted',
        );
        expect(frameRect.bottom, lessThanOrEqualTo(bodyBottom + 0.5));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'iPhone landscape 844x390 with 4:3 and 2.39:1 ratios keeps exact aspect ratio and fullscreen button reachable',
    (tester) async {
      final ctx = await pumpPhoneRotatedPlayer(
        tester,
        size: const Size(844, 390),
        safePadding: const EdgeInsets.only(left: 47, right: 47, bottom: 21),
        videoAspectRatio: 4 / 3,
      );
      const bodyBottom = 390.0 - 21.0 - 56.0;
      final mediaFrame =
          find.byKey(const ValueKey<String>('player_video_media_frame'));
      final fsBtn =
          find.byKey(const ValueKey<String>('player_fullscreen_btn'));

      final classicRect = tester.getRect(mediaFrame);
      expect(classicRect.bottom, lessThanOrEqualTo(bodyBottom + 0.5));
      expect(classicRect.width / classicRect.height, closeTo(4 / 3, 0.05));
      expect(tester.getRect(fsBtn).bottom, lessThanOrEqualTo(bodyBottom + 0.5));

      ctx.engine.setVideoAspectRatio(2.39);
      await tester.pumpAndSettle();
      final wideRect = tester.getRect(mediaFrame);
      expect(wideRect.bottom, lessThanOrEqualTo(bodyBottom + 0.5));
      expect(wideRect.width / wideRect.height, closeTo(2.39, 0.05));
      expect(tester.getRect(fsBtn).bottom, lessThanOrEqualTo(bodyBottom + 0.5));
      expect(tester.takeException(), isNull);
    },
  );
}
