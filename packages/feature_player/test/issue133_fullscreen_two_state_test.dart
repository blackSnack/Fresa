import 'dart:io';
import 'dart:ui' as ui;

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

Future<void> _loadRealFontsIfCapturing() async {
  final dir = Platform.environment['FRESA_133_SCREENSHOT_DIR'];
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

  // Load real Latin UI, mono, standalone CJK TTF (not TTC), and MaterialIcons
  // strictly inside the test harness so screenshots are readable without
  // touching production font configuration.
  await loadFont('Inter', const <String>[
    r'C:\Windows\Fonts\segoeui.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]);
  await loadFont('SF Mono', const <String>[
    r'C:\Windows\Fonts\consola.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]);
  await loadFont('Deng', const <String>[
    r'C:\Windows\Fonts\Deng.ttf',
  ]);
  await loadFont('Microsoft YaHei', const <String>[
    r'C:\Windows\Fonts\Deng.ttf',
  ]);
  await loadFont('PingFang SC', const <String>[
    r'C:\Windows\Fonts\Deng.ttf',
  ]);
  await loadFont('MaterialIcons', const <String>[
    r'E:\flutter\bin\cache\artifacts\material_fonts\materialicons-regular.otf',
  ]);
}

Future<void> _maybeCapture(
  WidgetTester tester,
  GlobalKey key,
  String name,
) async {
  final dir = Platform.environment['FRESA_133_SCREENSHOT_DIR'];
  if (dir == null || dir.isEmpty) return;
  await tester.runAsync(() async {
    final boundary =
        key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) return;
    final out = File('$dir${Platform.pathSeparator}$name');
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(bytes.buffer.asUint8List());
  });
}

void main() {
  late FakeMediaEngine fakeEngine;

  setUpAll(_loadRealFontsIfCapturing);

  setUp(() {
    fakeEngine = FakeMediaEngine(duration: const Duration(minutes: 18, seconds: 4));
  });

  tearDown(() async {
    await fakeEngine.dispose();
  });

  const req = PlayerLaunchRequest(
    mediaId: 'fs-133-two-state',
    title: 'Shameless S01E01',
    sourceScheme: 'asset',
    sourceUri: 'assets/demo/demo_sprite_fright.mp4',
    cues: <PlayerCueItem>[
      PlayerCueItem(
        index: 0,
        startMs: 0,
        endMs: 5000,
        text: "Seriously, you're gonna let that bouncer treat you like that tonight?",
        translation: '说真的，你今晚就让那个保安那样对你吗？',
      ),
    ],
  );

  Widget buildOverlay({
    required GlobalKey boundaryKey,
    required Size size,
    required EdgeInsets safePadding,
    required TargetPlatform platform,
    required DeviceClass deviceClass,
    required bool desktop,
    PlayerLaunchRequest request = req,
    SubtitleVerticalPosition initialPos = SubtitleVerticalPosition.bottom,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.dark);
    final baseTheme = buildEchoTheme(tokens, Brightness.dark);
    final theme = baseTheme.copyWith(
      platform: platform,
      textTheme: baseTheme.textTheme.apply(
        fontFamily: 'Inter',
        fontFamilyFallback: const <String>['Deng', 'Microsoft YaHei'],
      ),
    );
    return ProviderScope(
      overrides: <Override>[
        ...requiredFakePlayerPortOverrides(),
        playerMediaEngineProvider.overrideWithValue(fakeEngine),
        audioSessionBridgeProvider
            .overrideWithValue(FakeAudioSessionBridge()),
        subtitleAppearancePrefsProvider.overrideWith(
          (_) => SubtitleAppearancePrefs(verticalPosition: initialPos),
        ),
      ],
      child: RepaintBoundary(
        key: boundaryKey,
        child: MediaQuery(
          data: MediaQueryData(
            size: size,
            padding: safePadding,
            viewPadding: safePadding,
          ),
          child: EchoDeviceClassScope(
            deviceClass: deviceClass,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              home: ColoredBox(
                color: const Color(0xFF141C2B),
                child: FullscreenPlayerOverlay(
                  request: request,
                  desktop: desktop,
                  onExitFullscreen: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  group('#133 bottom-only fullscreen two-state geometry', () {
    testWidgets(
      'iPhone landscape 852x393: compact bar when visible, subtitle & mic drop to bottom when hidden',
      (tester) async {
        const size = Size(852, 393);
        const safe = EdgeInsets.only(left: 59, right: 59, bottom: 21);
        final key = GlobalKey();
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildOverlay(
            boundaryKey: key,
            size: size,
            safePadding: safe,
            platform: TargetPlatform.iOS,
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.landscape,
            ),
            desktop: false,
            // Even if legacy persisted pref was "high", fullscreen locks to bottom ("靠下").
            initialPos: SubtitleVerticalPosition.high,
          ),
        );
        await tester.pumpAndSettle();

        final barVis = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_bottom_controls')),
        );
        final subVis = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_subtitle_box')),
        );
        final micVis = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn')),
        );

        expect(barVis.height, closeTo(70.0, 2.0));
        expect(barVis.top - subVis.bottom, closeTo(6.0, 1.5));
        expect(barVis.top - micVis.bottom, closeTo(6.0, 1.5));
        expect(micVis.width, closeTo(36.0, 0.5));
        await _maybeCapture(tester, key, '133_iphone_land_visible.png');

        // Tap video backdrop to hide controls -> wait past DoubleTapGestureRecognizer timeout (300ms).
        await tester.tapAt(const Offset(426, 120));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();

        final subHid = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_subtitle_box')),
        );
        final micHid = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn')),
        );
        expect(size.height - subHid.bottom, closeTo(10.0, 1.5));
        expect(size.height - micHid.bottom, closeTo(10.0, 1.5));
        expect(micHid.center.dy, greaterThan(micVis.center.dy + 50.0));
        await _maybeCapture(tester, key, '133_iphone_land_hidden.png');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'subtitle settings drawer removes middle/high vertical position options (#133 bottom-only)',
      (tester) async {
        const size = Size(852, 393);
        final key = GlobalKey();
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildOverlay(
            boundaryKey: key,
            size: size,
            safePadding: const EdgeInsets.only(left: 59, right: 59, bottom: 21),
            platform: TargetPlatform.iOS,
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.landscape,
            ),
            desktop: false,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('fullscreen_subtitle_settings_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('垂直位置'), findsNothing);
        expect(find.text('适中'), findsNothing);
        expect(find.text('偏上'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'desktop 1280x720 (Windows/macOS) preserves original 80pt bar, subtitle offsets, and 44pt mic',
      (tester) async {
        const size = Size(1280, 720);
        final key = GlobalKey();
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildOverlay(
            boundaryKey: key,
            size: size,
            safePadding: EdgeInsets.zero,
            platform: TargetPlatform.macOS,
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.macos,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
            desktop: true,
          ),
        );
        await tester.pumpAndSettle();

        final bar = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_bottom_controls')),
        );
        final sub = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_subtitle_box')),
        );
        final mic = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn')),
        );
        expect(bar.height, closeTo(80.0, 1.5));
        expect(bar.top - sub.bottom, closeTo(12.0, 1.5));
        expect(bar.top - mic.bottom, closeTo(8.0, 1.5));
        expect(mic.width, closeTo(44.0, 0.5));
        await _maybeCapture(tester, key, '133_desktop_visible.png');
        await tester.tapAt(const Offset(640, 240));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'iPhone landscape 852x393 long subtitle beside 36pt mic checks horizontal clearance',
      (tester) async {
        const size = Size(852, 393);
        const safe = EdgeInsets.only(left: 59, right: 59, bottom: 21);
        const longReq = PlayerLaunchRequest(
          mediaId: 'fs-133-long-land',
          title: 'Shameless S01E01',
          sourceScheme: 'asset',
          sourceUri: 'assets/demo/demo_sprite_fright.mp4',
          cues: <PlayerCueItem>[
            PlayerCueItem(
              index: 0,
              startMs: 0,
              endMs: 5000,
              text:
                  "Seriously, you're gonna let that bouncer treat you like that tonight in front of everybody waiting outside?",
              translation: '说真的，你今晚就要让那个保安当着外面所有排队人的面那样对你吗？',
            ),
          ],
        );
        final key = GlobalKey();
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildOverlay(
            boundaryKey: key,
            size: size,
            safePadding: safe,
            platform: TargetPlatform.iOS,
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.landscape,
            ),
            desktop: false,
            request: longReq,
          ),
        );
        await tester.pumpAndSettle();

        final sub = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_subtitle_box')),
        );
        final mic = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn')),
        );
        expect(
          sub.overlaps(mic),
          isFalse,
          reason: 'Long landscape subtitle ($sub) overlaps 36pt mic ($mic)',
        );
        await _maybeCapture(tester, key, '133_iphone_land_long_visible.png');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'iPhone portrait 393x852 and iPad landscape 1194x834 capture two states cleanly',
      (tester) async {
        for (final tc in const <({
          String slug,
          Size size,
          EdgeInsets safe,
          DeviceClass dc,
          double expectedBar,
          double expectedHidSubBottom,
        })>[
          (
            slug: 'iphone_port',
            size: Size(393, 852),
            safe: EdgeInsets.only(top: 59, bottom: 34),
            dc: DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.portrait,
            ),
            expectedBar: 92.0,
            expectedHidSubBottom: 24.0,
          ),
          (
            slug: 'ipad_land',
            size: Size(1194, 834),
            safe: EdgeInsets.only(top: 24, bottom: 20),
            dc: DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.tablet,
              orientation: ScreenOrientation.landscape,
            ),
            expectedBar: 90.0,
            expectedHidSubBottom: 18.0,
          ),
        ]) {
          final key = GlobalKey();
          await tester.binding.setSurfaceSize(tc.size);
          await tester.pumpWidget(
            buildOverlay(
              boundaryKey: key,
              size: tc.size,
              safePadding: tc.safe,
              platform: TargetPlatform.iOS,
              deviceClass: tc.dc,
              desktop: false,
            ),
          );
          await tester.pumpAndSettle();
          final bar = tester.getRect(
            find.byKey(const ValueKey<String>('fullscreen_bottom_controls')),
          );
          final subVis = tester.getRect(
            find.byKey(const ValueKey<String>('fullscreen_subtitle_box')),
          );
          final micVis = tester.getRect(
            find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn')),
          );
          expect(bar.height, closeTo(tc.expectedBar, 2.0), reason: tc.slug);
          expect(subVis.overlaps(micVis), isFalse, reason: '${tc.slug} visible');
          await _maybeCapture(tester, key, '133_${tc.slug}_visible.png');

          await tester.tapAt(Offset(tc.size.width / 2, tc.size.height * 0.3));
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pumpAndSettle();
          final subHid = tester.getRect(
            find.byKey(const ValueKey<String>('fullscreen_subtitle_box')),
          );
          expect(
            tc.size.height - subHid.bottom,
            closeTo(tc.expectedHidSubBottom, 1.5),
            reason: tc.slug,
          );
          await _maybeCapture(tester, key, '133_${tc.slug}_hidden.png');
          expect(tester.takeException(), isNull, reason: tc.slug);
        }
        await tester.binding.setSurfaceSize(null);
      },
    );
  });
}
