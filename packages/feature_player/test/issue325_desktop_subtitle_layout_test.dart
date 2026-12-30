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

File? _findFileCaseInsensitive(Directory dir, List<String> lowerNames) {
  if (!dir.existsSync()) return null;
  final wanted = lowerNames.toSet();
  try {
    for (final entity in dir.listSync(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final base = entity.uri.pathSegments.isEmpty
          ? ''
          : entity.uri.pathSegments.last.toLowerCase();
      if (wanted.contains(base)) return entity;
    }
  } catch (_) {}
  return null;
}

Directory? _resolveFlutterMaterialFontsDir() {
  final candidates = <String>[
    if (Platform.environment['FLUTTER_ROOT'] case final root?
        when root.isNotEmpty)
      '$root${Platform.pathSeparator}bin${Platform.pathSeparator}cache'
          '${Platform.pathSeparator}artifacts${Platform.pathSeparator}material_fonts',
  ];
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    candidates.add(
      '${dir.path}${Platform.pathSeparator}artifacts'
      '${Platform.pathSeparator}material_fonts',
    );
    candidates.add(
      '${dir.path}${Platform.pathSeparator}bin${Platform.pathSeparator}cache'
      '${Platform.pathSeparator}artifacts${Platform.pathSeparator}material_fonts',
    );
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  for (final path in candidates) {
    final candidate = Directory(path);
    if (_findFileCaseInsensitive(
          candidate,
          const <String>['roboto-regular.ttf'],
        ) !=
        null) {
      return candidate;
    }
  }
  return null;
}

Future<void> _loadPortableTestFonts() async {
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

  final sep = Platform.pathSeparator;
  final fontsDir = _resolveFlutterMaterialFontsDir();
  if (fontsDir != null) {
    final regular = _findFileCaseInsensitive(
      fontsDir,
      const <String>['roboto-regular.ttf'],
    );
    final medium = _findFileCaseInsensitive(
      fontsDir,
      const <String>['roboto-medium.ttf'],
    );
    final bold = _findFileCaseInsensitive(
      fontsDir,
      const <String>['roboto-bold.ttf'],
    );
    final icons = _findFileCaseInsensitive(
      fontsDir,
      const <String>['materialicons-regular.otf'],
    );
    await loadFont('Inter', <String>[
      if (regular != null) regular.path,
      if (medium != null) medium.path,
      if (bold != null) bold.path,
    ]);
    await loadFont('SF Mono', <String>[if (regular != null) regular.path]);
    await loadFont('MaterialIcons', <String>[if (icons != null) icons.path]);
  } else {
    final systemRoots = <Directory>[
      Directory('/usr/share/fonts'),
      Directory('/usr/local/share/fonts'),
      Directory('/System/Library/Fonts'),
      Directory(r'C:\Windows\Fonts'),
    ];
    File? proportional;
    File? mono;
    for (final root in systemRoots) {
      proportional ??= _findFileCaseInsensitive(root, const <String>[
        'roboto-regular.ttf',
        'liberationsans-regular.ttf',
        'dejavusans.ttf',
        'notosans-regular.ttf',
        'segoeui.ttf',
        'arial.ttf',
      ]);
      mono ??= _findFileCaseInsensitive(root, const <String>[
        'liberationmono-regular.ttf',
        'dejavusansmono.ttf',
        'consola.ttf',
      ]);
      if (proportional != null && mono != null) break;
    }
    if (proportional == null) {
      throw StateError(
        'Unable to locate Flutter SDK material_fonts or system proportional font.',
      );
    }
    await loadFont('Inter', <String>[proportional.path]);
    await loadFont('SF Mono', <String>[(mono ?? proportional).path]);
  }

  // Optional CJK fallback strictly for readable screenshot PNGs; layout metrics
  // remain governed by the portable SDK fonts loaded above.
  final dir = Platform.environment['FRESA_325_SCREENSHOT_DIR'];
  if (dir == null || dir.isEmpty) return;
  final winDir = Platform.environment['WINDIR'];
  final cjkCandidates = <String>[
    if (winDir != null && winDir.isNotEmpty)
      '$winDir${sep}Fonts${sep}Deng.ttf',
    '/System/Library/Fonts/PingFang.ttc',
    '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc',
    '/usr/share/fonts/truetype/noto/NotoSansCJK-Regular.ttc',
  ];
  await loadFont('Deng', cjkCandidates);
  await loadFont('Microsoft YaHei', cjkCandidates);
  await loadFont('PingFang SC', cjkCandidates);
}

Future<void> _maybeCapture(WidgetTester tester, GlobalKey key, String name) async {
  final dir = Platform.environment['FRESA_325_SCREENSHOT_DIR'];
  if (dir == null || dir.isEmpty) return;
  await tester.runAsync(() async {
    final boundary =
        key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    final image = await boundary.toImage(pixelRatio: 1.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) return;
    final out = File('$dir${Platform.pathSeparator}$name');
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(bytes.buffer.asUint8List());
  });
}

void main() {
  setUpAll(_loadPortableTestFonts);

  const shortReq = PlayerLaunchRequest(
    mediaId: 'issue-325-short',
    title: 'Shameless S01E01',
    sourceScheme: 'asset',
    sourceUri: 'assets/demo/demo_sprite_fright.mp4',
    cues: <PlayerCueItem>[
      PlayerCueItem(
        index: 0,
        startMs: 0,
        endMs: 5000,
        text: 'Hi!',
        translation: '嗨！',
      ),
    ],
  );

  // Exact real-world counterexample cue from narrow 760x720 & fullscreen 1280x800.
  const longCounterexampleReq = PlayerLaunchRequest(
    mediaId: 'issue-325-long',
    title: 'Shameless S01E01',
    sourceScheme: 'asset',
    sourceUri: 'assets/demo/demo_sprite_fright.mp4',
    cues: <PlayerCueItem>[
      PlayerCueItem(
        index: 0,
        startMs: 0,
        endMs: 9000,
        text:
            "Seriously, you're gonna let that bouncer treat you like that tonight in front of everybody while we're standing right here waiting in the cold rain outside the club?",
        translation: '说真的，我们大家就站在俱乐部外面冷雨里等着，你今晚真打算让那个保安当着所有人的面那样对你吗？',
      ),
      PlayerCueItem(
        index: 1,
        startMs: 9000,
        endMs: 14000,
        text: 'Check the front door before closing.',
        translation: '打烊前检查一下前门。',
      ),
    ],
  );

  const ultraLongOverflowReq = PlayerLaunchRequest(
    mediaId: 'issue-325-overflow',
    title: 'Shameless S01E01',
    sourceScheme: 'asset',
    sourceUri: 'assets/demo/demo_sprite_fright.mp4',
    cues: <PlayerCueItem>[
      PlayerCueItem(
        index: 0,
        startMs: 0,
        endMs: 12000,
        text:
            'When the storm rolled across the harbor right before midnight, every lantern along the stone pier flickered out one by one while the ferry crew shouted warnings over the wind, trying to secure the heavy ropes before the next swell hit the wooden dock where everyone was gathering quietly.',
        translation:
            '当暴风雨在午夜前席卷港口时，石堤上的每一盏灯笼接连熄灭，渡船船员迎着狂风大声提醒，赶在下一股巨浪拍上众人静静聚集的木质码头之前，拼命系紧沉重的缆绳。',
      ),
      PlayerCueItem(
        index: 1,
        startMs: 12000,
        endMs: 16000,
        text: 'Everything looks calm again.',
        translation: '一切又恢复了平静。',
      ),
    ],
  );

  Future<GlobalKey> pumpInline(
    WidgetTester tester, {
    required Size size,
    required DeviceClass deviceClass,
    required PlayerLaunchRequest request,
    TargetPlatform platform = TargetPlatform.windows,
  }) async {
    final engine =
        FakeMediaEngine(duration: const Duration(minutes: 18, seconds: 4));
    addTearDown(engine.dispose);
    final key = GlobalKey();
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.dark);
    final baseTheme = buildEchoTheme(tokens, Brightness.dark);
    final theme = baseTheme.copyWith(
      platform: platform,
      textTheme: baseTheme.textTheme.apply(
        fontFamily: 'Inter',
        fontFamilyFallback: const <String>['Deng', 'Microsoft YaHei'],
      ),
    );
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          ...requiredFakePlayerPortOverrides(),
          playerMediaEngineProvider.overrideWithValue(engine),
          audioSessionBridgeProvider
              .overrideWithValue(FakeAudioSessionBridge()),
        ],
        child: EchoDeviceClassScope(
          deviceClass: deviceClass,
          child: RepaintBoundary(
            key: key,
            child: MaterialApp(
              theme: theme,
              home: Scaffold(
                body: IntensivePlayerView(
                  request: request,
                  onBack: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    return key;
  }

  ScrollableState cardScrollable(WidgetTester tester) {
    final card = find.byKey(const ValueKey<String>('player_subtitle_stage'));
    final scrollable =
        find.descendant(of: card, matching: find.byType(Scrollable));
    return tester.state<ScrollableState>(scrollable.first);
  }

  group('#325 Desktop inline top-align, horizontal center, and overflow cues', () {
    for (final os in const <({
      String label,
      HostOperatingSystem host,
      TargetPlatform platform,
    })>[
      (
        label: 'Windows',
        host: HostOperatingSystem.windows,
        platform: TargetPlatform.windows,
      ),
      (
        label: 'macOS',
        host: HostOperatingSystem.macos,
        platform: TargetPlatform.macOS,
      ),
    ]) {
      testWidgets(
        '${os.label} wide 1280x800 top-aligns short cues, keeps horizontal center, and preserves right rail',
        (tester) async {
          final key = await pumpInline(
            tester,
            size: const Size(1280, 800),
            deviceClass: DeviceClass(
              os: os.host,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
            request: shortReq,
            platform: os.platform,
          );

          final cardRect = tester.getRect(
            find.byKey(const ValueKey<String>('player_subtitle_stage')),
          );
          final enRect = tester.getRect(find.text('Hi!').first);
          final zhRect = tester.getRect(find.text('嗨！').first);

          expect(cardRect.height, closeTo(128.0, 0.5));
          // Top-aligned close to video bottom edge (previously 45.5pt).
          expect(enRect.top - cardRect.top, lessThanOrEqualTo(30.0));
          expect(cardRect.bottom - zhRect.bottom, greaterThan(40.0));
          // Horizontally centered inside card.
          expect((enRect.center.dx - cardRect.center.dx).abs(), lessThan(2.0));
          expect(
            find.byKey(const ValueKey<String>('subtitle_scroll_hint_pill')),
            findsNothing,
          );

          // Word tap updates right rail without popping an inline bubble.
          await tester.tap(find.text('Hi!').first);
          await tester.pumpAndSettle();
          expect(find.text('词典精析'), findsOneWidget);
          expect(
            find.byKey(const ValueKey<String>('player_word_popover')),
            findsNothing,
          );

          if (os.host == HostOperatingSystem.windows) {
            await _maybeCapture(tester, key, '01_win_1280x800_short.png');
          }
        },
      );

      testWidgets(
        '${os.label} wide 1280x800 overflowing bilingual cue shows fade/pill, hides at bottom, resets on cue change',
        (tester) async {
          final key = await pumpInline(
            tester,
            size: const Size(1280, 800),
            deviceClass: DeviceClass(
              os: os.host,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
            request: ultraLongOverflowReq,
            platform: os.platform,
          );

          final videoBefore = tester.getRect(
            find.byKey(const ValueKey<String>('player_video_stage')),
          );
          final cardBefore = tester.getRect(
            find.byKey(const ValueKey<String>('player_subtitle_stage')),
          );
          final scroll = cardScrollable(tester);
          expect(scroll.position.maxScrollExtent, greaterThan(10.0));
          expect(
            find.byKey(const ValueKey<String>('subtitle_scroll_fade')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey<String>('subtitle_scroll_hint_pill')),
            findsOneWidget,
          );

          if (os.host == HostOperatingSystem.windows) {
            await _maybeCapture(tester, key, '02_win_1280x800_overflow_top.png');
          }

          // Scrolling to bottom hides fade/pill cleanly without moving video/card.
          scroll.position.jumpTo(scroll.position.maxScrollExtent);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          expect(
            find.byKey(const ValueKey<String>('subtitle_scroll_hint_pill')),
            findsNothing,
          );
          expect(
            tester.getRect(
              find.byKey(const ValueKey<String>('player_video_stage')),
            ),
            equals(videoBefore),
          );
          expect(
            tester.getRect(
              find.byKey(const ValueKey<String>('player_subtitle_stage')),
            ),
            equals(cardBefore),
          );

          // Stepping to next cue resets scroll offset to 0.
          await tester.tap(find.textContaining('Everything looks calm').first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 150));
          expect(cardScrollable(tester).position.pixels, closeTo(0.0, 0.5));
        },
      );

      testWidgets(
        '${os.label} narrow 760x720 pins bottom dock, expands subtitle card, shows full 3-line EN + ZH',
        (tester) async {
          final key = await pumpInline(
            tester,
            size: const Size(760, 720),
            deviceClass: DeviceClass(
              os: os.host,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
            request: longCounterexampleReq,
            platform: os.platform,
          );

          final videoRect = tester.getRect(
            find.byKey(const ValueKey<String>('player_video_stage')),
          );
          final cardRect = tester.getRect(
            find.byKey(const ValueKey<String>('player_subtitle_stage')),
          );
          final speedRect = tester.getRect(find.text('1.0x').last);
          final zhRect = tester.getRect(find.textContaining('说真的').first);
          final scroll = cardScrollable(tester);

          // Video stays fixed at 210pt; subtitle card expands past old 128pt!
          expect(videoRect.height, closeTo(210.0, 0.5));
          expect(cardRect.height, greaterThan(220.0));
          // Bottom dock anchored to bottom safe area (no ~200pt dead void!).
          expect(720.0 - speedRect.bottom, lessThan(45.0));
          // All 3 English lines + full Chinese translation visible without scroll.
          expect(scroll.position.maxScrollExtent, closeTo(0.0, 0.5));
          expect(zhRect.bottom, lessThanOrEqualTo(cardRect.bottom));
          expect(
            find.byKey(const ValueKey<String>('subtitle_scroll_hint_pill')),
            findsNothing,
          );
          // First cue word top-aligned close to card top.
          final firstWordRect = tester.getRect(find.text('Seriously,').first);
          expect(firstWordRect.top - cardRect.top, lessThanOrEqualTo(30.0));

          if (os.host == HostOperatingSystem.windows) {
            await _maybeCapture(
              tester,
              key,
              '03_win_760x720_narrow_long_pinned.png',
            );
          }

          // Word tap opens anchored popover without blocking hits.
          await tester.tap(find.text('bouncer').first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 150));
          expect(
            find.byKey(const ValueKey<String>('player_word_popover')),
            findsOneWidget,
          );
          if (os.host == HostOperatingSystem.windows) {
            await _maybeCapture(
              tester,
              key,
              '08_win_760x720_narrow_popover.png',
            );
          }
        },
      );
    }

    testWidgets(
      'Windows narrow 760x720 short cue stays top-aligned, horizontally centered, bottom dock pinned',
      (tester) async {
        final key = await pumpInline(
          tester,
          size: const Size(760, 720),
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.windows,
            formFactor: DeviceFormFactor.desktop,
            orientation: ScreenOrientation.landscape,
          ),
          request: shortReq,
        );

        final cardRect = tester.getRect(
          find.byKey(const ValueKey<String>('player_subtitle_stage')),
        );
        final enRect = tester.getRect(find.text('Hi!').first);
        final speedRect = tester.getRect(find.text('1.0x').last);

        expect(cardRect.height, greaterThan(220.0));
        expect(enRect.top - cardRect.top, lessThanOrEqualTo(30.0));
        expect((enRect.center.dx - cardRect.center.dx).abs(), lessThan(2.0));
        expect(720.0 - speedRect.bottom, lessThan(45.0));

        await _maybeCapture(
          tester,
          key,
          '04_win_760x720_narrow_short_pinned.png',
        );
      },
    );

    testWidgets(
      'Windows wide 1280x800 long bilingual cue keeps bottom bar Y identical to short cue',
      (tester) async {
        final key = await pumpInline(
          tester,
          size: const Size(1280, 800),
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.windows,
            formFactor: DeviceFormFactor.desktop,
            orientation: ScreenOrientation.landscape,
          ),
          request: longCounterexampleReq,
        );

        final cardRect = tester.getRect(
          find.byKey(const ValueKey<String>('player_subtitle_stage')),
        );
        final speedRect = tester.getRect(find.text('1.0x').last);
        expect(cardRect.height, closeTo(128.0, 0.5));
        expect(720.0, lessThan(speedRect.bottom));
        expect(cardScrollable(tester).position.maxScrollExtent, closeTo(0.0, 0.5));

        await _maybeCapture(tester, key, '05_win_1280x800_long.png');
      },
    );

    testWidgets(
      'iPad portrait 768x1024 pins bottom dock and expands card while keeping vertical center',
      (tester) async {
        await pumpInline(
          tester,
          size: const Size(768, 1024),
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.tablet,
            orientation: ScreenOrientation.portrait,
          ),
          request: shortReq,
          platform: TargetPlatform.iOS,
        );

        final cardRect = tester.getRect(
          find.byKey(const ValueKey<String>('player_subtitle_stage')),
        );
        final enRect = tester.getRect(find.text('Hi!').first);
        final zhRect = tester.getRect(find.text('嗨！').first);
        final speedRect = tester.getRect(find.text('1.0x').last);

        expect(cardRect.height, greaterThan(400.0));
        expect(1024.0 - speedRect.bottom, lessThan(45.0));
        // Non-desktop keeps vertical center rather than desktop top-align.
        final contentCenterY = (enRect.top + zhRect.bottom) / 2;
        expect((contentCenterY - cardRect.center.dy).abs(), lessThan(8.0));
      },
    );
  });

  Future<GlobalKey> pumpFullscreen(
    WidgetTester tester, {
    required Size size,
    required DeviceClass deviceClass,
    required TargetPlatform platform,
    required bool desktop,
    EdgeInsets safePadding = EdgeInsets.zero,
    PlayerLaunchRequest request = longCounterexampleReq,
  }) async {
    final engine =
        FakeMediaEngine(duration: const Duration(minutes: 18, seconds: 4));
    addTearDown(engine.dispose);
    final key = GlobalKey();
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.dark);
    final baseTheme = buildEchoTheme(tokens, Brightness.dark);
    final theme = baseTheme.copyWith(
      platform: platform,
      textTheme: baseTheme.textTheme.apply(
        fontFamily: 'Inter',
        fontFamilyFallback: const <String>['Deng', 'Microsoft YaHei'],
      ),
    );
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          ...requiredFakePlayerPortOverrides(),
          playerMediaEngineProvider.overrideWithValue(engine),
          audioSessionBridgeProvider
              .overrideWithValue(FakeAudioSessionBridge()),
        ],
        child: EchoDeviceClassScope(
          deviceClass: deviceClass,
          child: MaterialApp(
            theme: theme,
            home: Builder(
              builder: (context) {
                final mq = MediaQuery.of(context);
                return MediaQuery(
                  data: mq.copyWith(
                    size: size,
                    padding: safePadding,
                    viewPadding: safePadding,
                  ),
                  child: RepaintBoundary(
                    key: key,
                    child: ColoredBox(
                      color: tokens.bgCanvas,
                      child: FullscreenPlayerOverlay(
                        request: request,
                        desktop: desktop,
                        onExitFullscreen: () {},
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    return key;
  }

  group('#325 Fullscreen responsive subtitle width and mic clearance', () {
    testWidgets(
      'Windows desktop fullscreen 1280x800 widens subtitle beyond 760pt, stays centered, avoids mic overlap',
      (tester) async {
        final key = await pumpFullscreen(
          tester,
          size: const Size(1280, 800),
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.windows,
            formFactor: DeviceFormFactor.desktop,
            orientation: ScreenOrientation.landscape,
          ),
          platform: TargetPlatform.windows,
          desktop: true,
        );

        final subVisible = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_subtitle_box')),
        );
        final barVisible = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_bottom_controls')),
        );
        final micVisible = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn')),
        );

        // Must be wider than old hardcoded 760pt cap and centered.
        expect(subVisible.width, greaterThan(950.0));
        expect((subVisible.center.dx - 640.0).abs(), lessThanOrEqualTo(1.5));
        // Zero overlap with mic button.
        expect(subVisible.right, lessThanOrEqualTo(micVisible.left));
        // Bottom-anchored visible offsets preserved.
        expect(barVisible.height, closeTo(80.0, 0.5));
        expect(barVisible.top - subVisible.bottom, closeTo(12.0, 0.5));
        // Same long sentence should now wrap onto 2 lines (not 3).
        final firstWordY = tester.getRect(find.text('Seriously,').first).top;
        final lastWordY = tester.getRect(find.text('club?').first).top;
        expect(lastWordY - firstWordY, lessThan(60.0));

        await _maybeCapture(tester, key, '06_win_1280x800_fs_visible.png');

        // Wait for auto-hide and re-verify hidden state.
        await tester.pump(const Duration(milliseconds: 3500));
        await tester.pump(const Duration(milliseconds: 300));
        final subHidden = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_subtitle_box')),
        );
        final micHidden = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn')),
        );
        expect(subHidden.width, greaterThan(950.0));
        expect(800.0 - subHidden.bottom, closeTo(20.0, 0.5));
        // Mic stays unchanged (micDropsOnHide: false) with zero overlap!
        expect(micHidden, equals(micVisible));
        expect(subHidden.right, lessThanOrEqualTo(micHidden.left));

        await _maybeCapture(tester, key, '07_win_1280x800_fs_hidden.png');
      },
    );

    testWidgets(
      'Cross-platform fullscreen matrix checks macOS, iPad landscape/drawer/Split View/Slide Over, and iPhone landscape',
      (tester) async {
        final cases = <({
          String slug,
          Size size,
          EdgeInsets safe,
          DeviceClass deviceClass,
          TargetPlatform platform,
          bool desktop,
          bool openDrawer,
          double expectVisibleGap,
          double expectHiddenBottom,
          bool expectMicDrops,
          double? minWidth,
          bool expectTwoLines,
        })>[
          (
            slug: 'macos_1280x800',
            size: const Size(1280, 800),
            safe: EdgeInsets.zero,
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.macos,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
            platform: TargetPlatform.macOS,
            desktop: true,
            openDrawer: false,
            expectVisibleGap: 12.0,
            expectHiddenBottom: 20.0,
            expectMicDrops: false,
            minWidth: 950.0,
            expectTwoLines: true,
          ),
          (
            slug: 'macos_1440x900',
            size: const Size(1440, 900),
            safe: EdgeInsets.zero,
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.macos,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
            platform: TargetPlatform.macOS,
            desktop: true,
            openDrawer: false,
            expectVisibleGap: 12.0,
            expectHiddenBottom: 20.0,
            expectMicDrops: false,
            minWidth: 1100.0,
            expectTwoLines: true,
          ),
          (
            slug: 'ipad_land_1024x768',
            size: const Size(1024, 768),
            safe: const EdgeInsets.only(bottom: 20),
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.tablet,
              orientation: ScreenOrientation.landscape,
            ),
            platform: TargetPlatform.iOS,
            desktop: false,
            openDrawer: false,
            expectVisibleGap: 10.0,
            expectHiddenBottom: 18.0,
            expectMicDrops: true,
            minWidth: 800.0,
            expectTwoLines: true,
          ),
          (
            slug: 'ipad_land_1024x768_drawer',
            size: const Size(1024, 768),
            safe: const EdgeInsets.only(bottom: 20),
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.tablet,
              orientation: ScreenOrientation.landscape,
            ),
            platform: TargetPlatform.iOS,
            desktop: false,
            openDrawer: true,
            expectVisibleGap: 10.0,
            expectHiddenBottom: 18.0,
            expectMicDrops: true,
            minWidth: null,
            expectTwoLines: false,
          ),
          (
            slug: 'ipad_split_507x834',
            size: const Size(507, 834),
            safe: const EdgeInsets.only(top: 24, bottom: 20),
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.tablet,
              orientation: ScreenOrientation.portrait,
            ),
            platform: TargetPlatform.iOS,
            desktop: false,
            openDrawer: false,
            expectVisibleGap: 10.0,
            expectHiddenBottom: 18.0,
            expectMicDrops: true,
            minWidth: null,
            expectTwoLines: false,
          ),
          (
            slug: 'ipad_slideover_375x1024',
            size: const Size(375, 1024),
            safe: const EdgeInsets.only(top: 24, bottom: 20),
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.tablet,
              orientation: ScreenOrientation.portrait,
            ),
            platform: TargetPlatform.iOS,
            desktop: false,
            openDrawer: false,
            expectVisibleGap: 10.0,
            expectHiddenBottom: 18.0,
            expectMicDrops: true,
            minWidth: 280.0,
            expectTwoLines: false,
          ),
          (
            slug: 'iphone_land_844x390',
            size: const Size(844, 390),
            safe: const EdgeInsets.only(left: 59, right: 59, bottom: 21),
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.landscape,
            ),
            platform: TargetPlatform.iOS,
            desktop: false,
            openDrawer: false,
            expectVisibleGap: 6.0,
            expectHiddenBottom: 10.0,
            expectMicDrops: true,
            minWidth: null,
            expectTwoLines: false,
          ),
        ];

        for (final c in cases) {
          final key = await pumpFullscreen(
            tester,
            size: c.size,
            safePadding: c.safe,
            deviceClass: c.deviceClass,
            platform: c.platform,
            desktop: c.desktop,
          );

          if (c.openDrawer) {
            Rect geo(String k) =>
                tester.getRect(find.byKey(ValueKey<String>(k)));
            final keys = <String>[
              'fullscreen_subtitle_box',
              'fullscreen_bottom_controls',
              'fullscreen_shadow_mic_btn',
              'fullscreen_video_backdrop',
            ];
            final before = {for (final k in keys) k: geo(k)};
            await tester.tap(
              find.byKey(
                const ValueKey<String>('fullscreen_subtitle_settings_btn'),
              ),
            );
            await tester.pumpAndSettle();
            final drawerRect = tester.getRect(
              find.byKey(const ValueKey<String>('fullscreen_subtitle_drawer')),
            );
            final subDrawerCheck = tester.getRect(
              find.byKey(const ValueKey<String>('fullscreen_subtitle_box')),
            );
            // iPad landscape: drawer is a pure overlay; main picture,
            // subtitles, controls and mic geometry must be unchanged.
            expect(drawerRect.width, closeTo(340.0, 0.5),
                reason: '${c.slug} drawer overlays at 340pt');
            for (final k in keys) {
              expect(geo(k), before[k],
                  reason: '${c.slug} $k geometry unchanged by overlay drawer');
            }
            expect(subDrawerCheck.right, greaterThan(drawerRect.left),
                reason: '${c.slug} drawer overlays (not pushes) subtitle');
            await tester.tapAt(const Offset(100, 100));
            await tester.pumpAndSettle();
            for (final k in keys) {
              expect(geo(k), before[k], reason: '${c.slug} $k after toggle');
            }
          }

          final subVis = tester.getRect(
            find.byKey(const ValueKey<String>('fullscreen_subtitle_box')),
          );
          final barVis = tester.getRect(
            find.byKey(const ValueKey<String>('fullscreen_bottom_controls')),
          );
          final micVis = tester.getRect(
            find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn')),
          );
          final firstY = tester.getRect(find.text('Seriously,').first).top;
          final lastY = tester.getRect(find.text('club?').first).top;
          // ignore: avoid_print
          print('[fs_matrix:${c.slug}:vis] size=${c.size.width}x${c.size.height} '
              'subW=${subVis.width.toStringAsFixed(1)} '
              'subL=${subVis.left.toStringAsFixed(1)} subR=${subVis.right.toStringAsFixed(1)} '
              'subH=${subVis.height.toStringAsFixed(1)} lineDeltaY=${(lastY - firstY).toStringAsFixed(1)} '
              'micL=${micVis.left.toStringAsFixed(1)} gapToMic=${(micVis.left - subVis.right).toStringAsFixed(1)} '
              'barGap=${(barVis.top - subVis.bottom).toStringAsFixed(1)}');

          expect(subVis.left, greaterThanOrEqualTo(c.safe.left), reason: '${c.slug} left safe');
          expect(subVis.right, lessThanOrEqualTo(micVis.left + 0.5), reason: '${c.slug} mic overlap (visible)');
          expect(barVis.top - subVis.bottom, closeTo(c.expectVisibleGap, 1.5), reason: '${c.slug} visible bottom gap');
          if (c.minWidth != null) {
            expect(subVis.width, greaterThanOrEqualTo(c.minWidth!), reason: '${c.slug} width');
          }
          if (c.expectTwoLines) {
            expect(lastY - firstY, lessThan(60.0), reason: '${c.slug} should wrap to <=2 lines');
          }
          expect(tester.takeException(), isNull, reason: '${c.slug} visible exception');
          await _maybeCapture(tester, key, 'matrix_${c.slug}_visible.png');

          if (!c.openDrawer) {
            await tester.tapAt(Offset(c.size.width / 2, 100));
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pump(const Duration(milliseconds: 3500));
            await tester.pumpAndSettle();

            final subHid = tester.getRect(
              find.byKey(const ValueKey<String>('fullscreen_subtitle_box')),
            );
            final micHid = tester.getRect(
              find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn')),
            );
            // ignore: avoid_print
            print('[fs_matrix:${c.slug}:hid] subBottomGap=${(c.size.height - subHid.bottom).toStringAsFixed(1)} '
                'micBottomGap=${(c.size.height - micHid.bottom).toStringAsFixed(1)} '
                'gapToMic=${(micHid.left - subHid.right).toStringAsFixed(1)}');

            expect(
              c.size.height - subHid.bottom,
              closeTo(c.expectHiddenBottom, 1.5),
              reason: '${c.slug} hidden bottom gap',
            );
            expect(subHid.right, lessThanOrEqualTo(micHid.left + 0.5), reason: '${c.slug} mic overlap (hidden)');
            if (c.expectMicDrops) {
              expect(micHid.bottom, greaterThan(micVis.bottom + 20.0), reason: '${c.slug} mic drops on hide');
            } else {
              expect(micHid, equals(micVis), reason: '${c.slug} desktop mic stays fixed');
            }
            expect(tester.takeException(), isNull, reason: '${c.slug} hidden exception');
            await _maybeCapture(tester, key, 'matrix_${c.slug}_hidden.png');
          }
        }
      },
    );
  });
}
