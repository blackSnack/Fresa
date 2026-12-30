import 'dart:io';
import 'dart:ui' as ui;

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

const Map<String, CefrLevel> _demoCefrLevels = <String, CefrLevel>{
  'quiet': CefrLevel.a2,
  'wandered': CefrLevel.a2,
  'forgotten': CefrLevel.b1,
  'courtyard': CefrLevel.b2,
  'distant': CefrLevel.b1,
  'lanterns': CefrLevel.b2,
  'flicker': CefrLevel.c1,
  'misty': CefrLevel.b2,
  'harbor': CefrLevel.b1,
  'promise': CefrLevel.a2,
  'coastal': CefrLevel.b2,
  'vanished': CefrLevel.b2,
  'silvery': CefrLevel.c1,
  'weathered': CefrLevel.c1,
  'traced': CefrLevel.b2,
  'faded': CefrLevel.b1,
  'coordinate': CefrLevel.b2,
  'whispered': CefrLevel.b1,
  'familiar': CefrLevel.a2,
};

List<AnalyzedToken> _buildDemoTokens(String text) {
  final edgePunct = RegExp(r'^[^\w\x27]+|[^\w\x27]+$');
  final parts = text.split(RegExp(r'\s+')).where((s) => s.isNotEmpty);
  return parts.map((raw) {
    final norm = raw.toLowerCase().replaceAll(edgePunct, '');
    final cefr = _demoCefrLevels[norm];
    return AnalyzedToken(
      surface: raw,
      normalized: norm,
      lemma: norm,
      isWord: norm.isNotEmpty,
      cefr: cefr,
      isUnfamiliar: cefr != null,
    );
  }).toList(growable: false);
}

Future<void> _maybeLoadLocalFontsForScreenshots() async {
  if ((Platform.environment['FRESA_262_SCREENSHOT_DIR'] ?? '').isEmpty) return;
  Future<void> tryLoad(String family, String path) async {
    final file = File(path);
    if (!await file.exists()) return;
    final bytes = await file.readAsBytes();
    final loader = FontLoader(family)
      ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
  }

  if (Platform.isWindows) {
    await tryLoad('Inter', r'C:\Windows\Fonts\segoeui.ttf');
    await tryLoad('SF Mono', r'C:\Windows\Fonts\consola.ttf');
    await tryLoad('Deng', r'C:\Windows\Fonts\Deng.ttf');
    await tryLoad('Microsoft YaHei UI', r'C:\Windows\Fonts\Deng.ttf');
    await tryLoad('PingFang SC', r'C:\Windows\Fonts\Deng.ttf');
  }
}

void main() {
  const phonePortrait = DeviceClass(
    os: HostOperatingSystem.ios,
    formFactor: DeviceFormFactor.phone,
    orientation: ScreenOrientation.portrait,
  );

  final screenshotDir = Platform.environment['FRESA_262_SCREENSHOT_DIR'];

  const cue1En = 'It feels like a quiet garden.';
  const cue1Zh = '这里感觉像一座安静的花园。';

  const cue3En =
      'We wandered through the forgotten courtyard, listening to raindrops echoing softly across Eden.';
  const cue3Zh = '我们漫步在被遗忘的庭院里，聆听雨滴轻轻回荡在伊甸园中。';

  const cue5En =
      'Even when the distant lanterns began to flicker behind the misty harbor wall, we still remembered every quiet promise shared near Eden.';
  const cue5Zh = '即便远处雾气缭绕的港墙后灯笼开始闪烁，我们仍记得在伊甸园附近许下的每一个承诺。';

  const cueLongEn =
      'Long after midnight, when the coastal train finally vanished beyond the silvery cliffs, she opened the weathered notebook, traced every faded coordinate, and whispered that some journeys never truly begin until every familiar road leads straight back into Eden.';
  const cueLongZh =
      '午夜过后许久，当沿海列车终于消失在银色悬崖之后，她翻开那本饱经风霜的笔记本，描摹着每一组褪色的坐标，轻声说有些旅程直到所有熟悉的路都通向伊甸园才真正开始。';

  final sampleCues = <PlayerCueItem>[
    const PlayerCueItem(
      index: 0,
      startMs: 0,
      endMs: 3000,
      text: cue1En,
      translation: cue1Zh,
    ),
    const PlayerCueItem(
      index: 1,
      startMs: 3000,
      endMs: 8000,
      text: cue3En,
      translation: cue3Zh,
    ),
    const PlayerCueItem(
      index: 2,
      startMs: 8000,
      endMs: 14000,
      text: cue5En,
      translation: cue5Zh,
    ),
    const PlayerCueItem(
      index: 3,
      startMs: 14000,
      endMs: 24000,
      text: cueLongEn,
      translation: cueLongZh,
    ),
  ];

  setUpAll(() async {
    await _maybeLoadLocalFontsForScreenshots();
  });

  Future<void> maybeSaveScreenshot(
    WidgetTester tester,
    GlobalKey boundaryKey,
    String fileName,
  ) async {
    if (screenshotDir == null || screenshotDir.isEmpty) return;
    await tester.runAsync(() async {
      final boundary = boundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) return;
      final out = File('$screenshotDir/$fileName');
      await out.parent.create(recursive: true);
      await out.writeAsBytes(data.buffer.asUint8List());
    });
  }

  Future<({FakeMediaEngine engine, GlobalKey boundaryKey})> pumpPhonePlayer(
    WidgetTester tester, {
    required Size size,
    required EdgeInsets padding,
    double? videoAspectRatio,
    int initialPositionMs = 4000,
    List<PlayerCueItem>? cues,
    String styleId = EchoStyleRegistry.defaultStyleId,
    Brightness brightness = Brightness.light,
    double textScaleFactor = 1.0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final engine = FakeMediaEngine(
      duration: const Duration(seconds: 30),
      videoAspectRatio: videoAspectRatio,
    );
    addTearDown(engine.dispose);

    final tokens = EchoStyleRegistry.resolve(
      styleId: styleId,
      brightness: brightness,
    );
    final baseTheme = buildEchoTheme(tokens, brightness);
    final captureMode =
        (Platform.environment['FRESA_262_SCREENSHOT_DIR'] ?? '').isNotEmpty;
    final theme = captureMode
        ? baseTheme.copyWith(
            splashFactory: NoSplash.splashFactory,
            textTheme: baseTheme.textTheme.apply(
              fontFamily: 'Inter',
              fontFamilyFallback: const <String>[
                'Deng',
                'Microsoft YaHei UI',
                'PingFang SC',
              ],
            ),
          )
        : baseTheme.copyWith(splashFactory: NoSplash.splashFactory);
    final boundaryKey = GlobalKey();
    final request = PlayerLaunchRequest(
      mediaId: 'm-262-269',
      title: 'S01E01 · Midnight in Eden',
      sourceScheme: 'smb',
      sourceUri: 'smb://nas/s01e01.mkv',
      initialPositionMs: initialPositionMs,
      primaryLanguageCode: 'en',
      cues: cues ?? sampleCues,
    );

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
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults(),
            ),
            activeCefrLevelProvider.overrideWith((_) => CefrLevel.a1),
            playerCueAnalysisProvider.overrideWith((ref, query) {
              return PlayerCueAnalysisView(
                status: PlayerCueAnalysisStatus.snapshotBacked,
                studyLanguage: query.studyLanguage,
                tokens: _buildDemoTokens(query.text),
                isLanguageRegistered: true,
              );
            }),
          ],
          child: EchoDeviceClassScope(
            deviceClass: phonePortrait,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  padding: padding,
                  viewPadding: padding,
                  textScaler: TextScaler.linear(textScaleFactor),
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
                  padding: EdgeInsets.only(bottom: padding.bottom),
                  child: SizedBox(
                    height: 56,
                    child: Center(
                      child: Text(
                        '资料库   听写   闪卡   导入   我的',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ),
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

  Map<String, double> captureControlTopYs(WidgetTester tester) {
    return <String, double>{
      'subtitle_stage': tester
          .getRect(find.byKey(const ValueKey<String>('player_subtitle_stage')))
          .top,
      'transcript_pill': tester
          .getRect(
            find.byKey(const ValueKey<String>('phone_transcript_floating_btn')),
          )
          .top,
      'mic_btn': tester
          .getRect(
            find.byKey(const ValueKey<String>('player_shadow_toggle_btn')),
          )
          .top,
      'info_btn': tester
          .getRect(
            find.byKey(const ValueKey<String>('player_sentence_info_btn')),
          )
          .top,
      'bookmark_btn': tester
          .getRect(find.byKey(const ValueKey<String>('player_bookmark_btn')))
          .top,
      'control_dock': tester
          .getRect(find.byKey(const ValueKey<String>('player_control_dock')))
          .top,
    };
  }

  void expectZeroYShift(
    Map<String, double> baseline,
    Map<String, double> current,
    String reason,
  ) {
    for (final entry in baseline.entries) {
      expect(
        current[entry.key],
        closeTo(entry.value, 0.01),
        reason: '$reason -> ${entry.key} shifted vertically',
      );
    }
  }

  void expectCefrLabelsUnclippedAndNonOverlapping(
    WidgetTester tester,
    Finder stageFinder,
    String reason,
  ) {
    final transforms = find.descendant(
      of: stageFinder,
      matching: find.byType(Transform),
    );
    for (final el in transforms.evaluate()) {
      final t = el.widget as Transform;
      final ty = t.transform.getTranslation().y;
      expect(
        ty,
        greaterThanOrEqualTo(0.0),
        reason: '$reason: found negative vertical Transform ($ty)',
      );
    }

    final stageRect = tester.getRect(stageFinder);
    final scrollFinder = find.descendant(
      of: stageFinder,
      matching: find.byType(Scrollable),
    );
    final canScrollVertically = scrollFinder.evaluate().isNotEmpty &&
        tester.state<ScrollableState>(scrollFinder.first).position.maxScrollExtent >
            0.5;
    final labelRects = <Rect>[];
    for (final level in const <String>['A2', 'B1', 'B2', 'C1']) {
      final matches = find.descendant(
        of: stageFinder,
        matching: find.text(level),
      );
      for (final el in matches.evaluate()) {
        final r = tester.getRect(find.byWidget(el.widget));
        if (!canScrollVertically) {
          expect(
            r.top,
            greaterThanOrEqualTo(stageRect.top),
            reason: '$reason: $level top clipped above stage',
          );
          expect(
            r.bottom,
            lessThanOrEqualTo(stageRect.bottom),
            reason: '$reason: $level bottom clipped below stage',
          );
        }
        labelRects.add(r);
      }
    }
    expect(labelRects, isNotEmpty, reason: '$reason: expected CEFR labels rendered');

    // No two CEFR tags may overlap each other.
    for (var i = 0; i < labelRects.length; i++) {
      for (var j = i + 1; j < labelRects.length; j++) {
        expect(
          labelRects[i].overlaps(labelRects[j]),
          isFalse,
          reason: '$reason: CEFR labels $i and $j overlap',
        );
      }
    }

    // No CEFR tag may collide with any word text bounding box.
    for (final word in const <String>['We', 'wandered', 'through', 'forgotten', 'courtyard,', 'Eden.']) {
      final f = find.descendant(of: stageFinder, matching: find.text(word));
      for (final el in f.evaluate()) {
        final wr = tester.getRect(find.byWidget(el.widget));
        for (final lr in labelRects) {
          expect(
            lr.overlaps(wr),
            isFalse,
            reason: '$reason: CEFR label $lr overlaps word "$word" $wr',
          );
        }
      }
    }
  }

  group('#262/#269 Fixed-frame Option A v2 phone portrait layout', () {
    for (final spec in <({
      String name,
      String slug,
      Size size,
      EdgeInsets padding,
    })>[
      (
        name: 'iPhone 15/16 Pro 393x852',
        slug: 'pro_393x852',
        size: const Size(393, 852),
        padding: const EdgeInsets.only(top: 59, bottom: 34),
      ),
      (
        name: 'iPhone mini/X 375x812',
        slug: 'mini_375x812',
        size: const Size(375, 812),
        padding: const EdgeInsets.only(top: 44, bottom: 34),
      ),
      (
        name: 'iPhone SE 375x667',
        slug: 'se_375x667',
        size: const Size(375, 667),
        padding: const EdgeInsets.only(top: 20, bottom: 0),
      ),
    ]) {
      testWidgets(
        '${spec.name}: exact 16:9 video, wide fixed subtitle card, 0pt control shift across 1/3/5/long cues & modes, unclipped CEFR',
        (tester) async {
          final ctx = await pumpPhonePlayer(
            tester,
            size: spec.size,
            padding: spec.padding,
            initialPositionMs: 4000, // Cue 1 (3-line bilingual Eden)
          );

          final videoRect = tester.getRect(
            find.byKey(const ValueKey<String>('player_video_stage')),
          );
          final stageFinder =
              find.byKey(const ValueKey<String>('player_subtitle_stage'));
          final subRect = tester.getRect(stageFinder);

          // 1. Video matches exact 16:9 ratio (zero artificial black bars).
          expect(videoRect.height, closeTo(videoRect.width * 9 / 16, 1.0));
          // 2. Subtitle stage spans maximum horizontal width (only 6pt per side).
          expect(subRect.width, closeTo(spec.size.width - 12.0, 0.5));
          // 3. Baseline Y coordinates of bottom controls.
          final baseYs = captureControlTopYs(tester);

          // 4. CEFR labels (A2/B1/B2) strictly contained & non-overlapping.
          expectCefrLabelsUnclippedAndNonOverlapping(
            tester,
            stageFinder,
            '${spec.name} cue3',
          );

          // With real proportional fonts (or on Pro/mini even under Ahem),
          // 3-line bilingual cues fit completely without scrolling.
          final scrollFinder = find.descendant(
            of: stageFinder,
            matching: find.byType(Scrollable),
          );
          final maxScrollCue3 =
              tester.state<ScrollableState>(scrollFinder).position.maxScrollExtent;
          if ((Platform.environment['FRESA_262_SCREENSHOT_DIR'] ?? '').isNotEmpty ||
              spec.slug == 'pro_393x852') {
            expect(
              maxScrollCue3,
              closeTo(0.0, 0.5),
              reason: '${spec.name}: 3-line bilingual must fit without scrolling',
            );
            expect(
              tester.getRect(find.text('Eden.')).bottom,
              lessThanOrEqualTo(subRect.bottom - 2.0),
            );
            expect(
              tester.getRect(find.text(cue3Zh)).bottom,
              lessThanOrEqualTo(subRect.bottom - 2.0),
            );
          }

          await maybeSaveScreenshot(
            tester,
            ctx.boundaryKey,
            '262_269_${spec.slug}_3line_bilingual.png',
          );

          // 5. Switch to 1-line cue -> exact 0pt Y shift.
          await ctx.engine.seek(const Duration(milliseconds: 500));
          await tester.pumpAndSettle();
          expectZeroYShift(baseYs, captureControlTopYs(tester), '1-line cue');

          // 6. Switch to 5-line cue -> exact 0pt Y shift.
          await ctx.engine.seek(const Duration(milliseconds: 9000));
          await tester.pumpAndSettle();
          expectZeroYShift(baseYs, captureControlTopYs(tester), '5-line cue');
          if ((Platform.environment['FRESA_262_SCREENSHOT_DIR'] ?? '').isNotEmpty &&
              spec.slug == 'pro_393x852') {
            expect(
              tester.state<ScrollableState>(scrollFinder).position.maxScrollExtent,
              closeTo(0.0, 0.5),
              reason: 'Pro 393x852 5-line bilingual fits with zero scroll',
            );
            await maybeSaveScreenshot(
              tester,
              ctx.boundaryKey,
              '262_269_pro_393x852_5line_bilingual.png',
            );
          }

          // 7. Extreme long cue -> scrolls internally, exact 0pt Y shift.
          await ctx.engine.seek(const Duration(milliseconds: 16000));
          await tester.pumpAndSettle();
          expectZeroYShift(baseYs, captureControlTopYs(tester), 'long cue');
          if (spec.slug == 'pro_393x852') {
            await maybeSaveScreenshot(
              tester,
              ctx.boundaryKey,
              '262_269_pro_393x852_long_bilingual.png',
            );
          }

          final longMaxScroll =
              tester.state<ScrollableState>(scrollFinder).position.maxScrollExtent;
          if (longMaxScroll > 0) {
            await tester.drag(stageFinder, Offset(0, -longMaxScroll - 40));
            await tester.pumpAndSettle();
            expectZeroYShift(baseYs, captureControlTopYs(tester), 'after scroll');
            // Word tap still works after scrolling inside subtitle card!
            final edenFinder = find.text('Eden.');
            await tester.ensureVisible(edenFinder);
            await tester.pumpAndSettle();
            await tester.tap(edenFinder);
            await tester.pumpAndSettle();
            expect(
              find.byKey(const ValueKey<String>('player_word_popover')),
              findsOneWidget,
            );
            expectZeroYShift(
              baseYs,
              captureControlTopYs(tester),
              'word popover after scroll',
            );
            await tester.tap(find.byKey(const ValueKey<String>('player_subtitle_stage')));
            await tester.pumpAndSettle();
          }

          // 8. Cycle subtitle modes (双语 -> 仅学习语 -> 盲听 -> 双语) & hide -> 0pt shift.
          final modeBtn = find.byKey(const ValueKey<String>('player_sub_mode_btn'));
          await tester.tap(modeBtn);
          await tester.pumpAndSettle();
          expectZeroYShift(baseYs, captureControlTopYs(tester), 'targetOnly');
          await tester.tap(modeBtn);
          await tester.pumpAndSettle();
          expectZeroYShift(baseYs, captureControlTopYs(tester), 'blind');
          await tester.tap(modeBtn);
          await tester.pumpAndSettle();
          expectZeroYShift(baseYs, captureControlTopYs(tester), 'back bilingual');
          await tester.tap(find.byKey(const ValueKey<String>('player_sub_hide_btn')));
          await tester.pumpAndSettle();
          expectZeroYShift(baseYs, captureControlTopYs(tester), 'hidden');
          await tester.tap(find.byKey(const ValueKey<String>('player_sub_hide_btn')));
          await tester.pumpAndSettle();

          // 9. Return to 3-line cue and tap word -> popover opens with 0pt shift.
          await ctx.engine.seek(const Duration(milliseconds: 4000));
          await tester.pumpAndSettle();
          await tester.tap(find.text('wandered'));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey<String>('player_word_popover')),
            findsOneWidget,
          );
          expectZeroYShift(baseYs, captureControlTopYs(tester), 'word popover');
          if (spec.slug == 'pro_393x852') {
            await maybeSaveScreenshot(
              tester,
              ctx.boundaryKey,
              '262_269_pro_393x852_word_popover.png',
            );
          }

          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'video aspect ratio adapts cleanly for 2.39:1 wide and 4:3 classic (clamped to keep subtitle readable)',
      (tester) async {
        final ctx = await pumpPhonePlayer(
          tester,
          size: const Size(393, 852),
          padding: const EdgeInsets.only(top: 59, bottom: 34),
          videoAspectRatio: 2.39,
          initialPositionMs: 4000,
        );
        final wideRect = tester.getRect(
          find.byKey(const ValueKey<String>('player_video_stage')),
        );
        expect(wideRect.height, closeTo(wideRect.width / 2.39, 1.0));

        ctx.engine.setVideoAspectRatio(4 / 3);
        await tester.pumpAndSettle();
        final classicRect = tester.getRect(
          find.byKey(const ValueKey<String>('player_video_stage')),
        );
        expect(classicRect.height, greaterThan(wideRect.height));
        expect(classicRect.height, lessThanOrEqualTo(280.0));
        expect(
          tester
              .getRect(find.byKey(const ValueKey<String>('player_subtitle_stage')))
              .height,
          greaterThan(220.0),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'all 3 vocab highlight skins (underline / brush / bracket) keep CEFR tags inside bounds with zero negative offset',
      (tester) async {
        for (final preset in EchoStyleRegistry.presets) {
          await pumpPhonePlayer(
            tester,
            size: const Size(393, 852),
            padding: const EdgeInsets.only(top: 59, bottom: 34),
            initialPositionMs: 4000,
            styleId: preset.id,
          );
          expectCefrLabelsUnclippedAndNonOverlapping(
            tester,
            find.byKey(const ValueKey<String>('player_subtitle_stage')),
            'skin=${preset.id}',
          );
          expect(tester.takeException(), isNull, reason: preset.id);
        }
      },
    );

    testWidgets(
      'FullscreenPlayerOverlay reserves real CEFR headroom with zero negative Transform',
      (tester) async {
        tester.view.physicalSize = const Size(852, 393);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final engine = FakeMediaEngine(duration: const Duration(seconds: 30));
        addTearDown(engine.dispose);
        final tokens = EchoStyleRegistry.resolve(brightness: Brightness.dark);

        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              ...requiredFakePlayerPortOverrides(),
              playerMediaEngineProvider.overrideWithValue(engine),
              audioSessionBridgeProvider
                  .overrideWithValue(FakeAudioSessionBridge()),
              languagePackRegistryProvider.overrideWithValue(
                LanguagePackRegistry.defaults(),
              ),
              activeCefrLevelProvider.overrideWith((_) => CefrLevel.a1),
              playerCueAnalysisProvider.overrideWith((ref, query) {
                return PlayerCueAnalysisView(
                  status: PlayerCueAnalysisStatus.snapshotBacked,
                  studyLanguage: query.studyLanguage,
                  tokens: _buildDemoTokens(query.text),
                  isLanguageRegistered: true,
                );
              }),
            ],
            child: EchoDeviceClassScope(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.ios,
                formFactor: DeviceFormFactor.phone,
                orientation: ScreenOrientation.landscape,
              ),
              child: MaterialApp(
                theme: buildEchoTheme(tokens, Brightness.dark),
                home: Scaffold(
                  body: FullscreenPlayerOverlay(
                    request: PlayerLaunchRequest(
                      mediaId: 'm-fs',
                      title: 'S01E01',
                      sourceScheme: 'smb',
                      sourceUri: 'smb://nas/s01e01.mkv',
                      initialPositionMs: 4000,
                      primaryLanguageCode: 'en',
                      cues: sampleCues,
                    ),
                    desktop: false,
                    onExitFullscreen: () {},
                    enableHardwareKeyboard: false,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expectCefrLabelsUnclippedAndNonOverlapping(
          tester,
          find.byKey(const ValueKey<String>('fullscreen_subtitle_box')),
          'fullscreen overlay',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'P2 PRRT_kwDOWUypcM7JTcRS: compact 430px body with expanded clipper never overflows and keeps subtitle + clipper reachable',
      (tester) async {
        // Total height 430 + 48 header + 56 bottom nav = 534 -> body exactly 430px.
        await pumpPhonePlayer(
          tester,
          size: const Size(390, 534),
          padding: EdgeInsets.zero,
          initialPositionMs: 4000,
        );
        final closedDockTop = tester
            .getRect(find.byKey(const ValueKey<String>('player_control_dock')))
            .top;

        await tester.tap(
          find.byKey(const ValueKey<String>('player_clipper_toggle_btn')),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey<String>('magnetic_clipper_panel')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('player_subtitle_stage')),
          findsOneWidget,
        );
        expect(
          tester
              .getRect(
                find.byKey(const ValueKey<String>('player_subtitle_stage')),
              )
              .height,
          greaterThanOrEqualTo(90.0),
        );

        // Closing the clipper returns dock to exact original Y coordinate.
        final cancelBtn =
            find.byKey(const ValueKey<String>('clipper_cancel_btn'));
        await tester.ensureVisible(cancelBtn);
        await tester.pumpAndSettle();
        await tester.tap(cancelBtn);
        await tester.pumpAndSettle();
        expect(
          tester
              .getRect(find.byKey(const ValueKey<String>('player_control_dock')))
              .top,
          closeTo(closedDockTop, 0.01),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'P2 PRRT_kwDOWUypcM7JTcRV: 1.5x and 2.0x system text scaling never clips CEFR headroom (inline & fullscreen) and keeps dock pinned',
      (tester) async {
        for (final scale in const <double>[1.5, 2.0]) {
          final ctx = await pumpPhonePlayer(
            tester,
            size: const Size(393, 852),
            padding: const EdgeInsets.only(top: 59, bottom: 34),
            initialPositionMs: 4000,
            textScaleFactor: scale,
          );
          final stageFinder =
              find.byKey(const ValueKey<String>('player_subtitle_stage'));
          final baseYs = captureControlTopYs(tester);

          // Every CEFR label slot must be at least 9.0 * scale tall so text is never clipped.
          final a2Finder = find.descendant(
            of: stageFinder,
            matching: find.text('A2'),
          );
          expect(a2Finder, findsWidgets);
          final a2Rect = tester.getRect(a2Finder.first);
          expect(
            a2Rect.height,
            greaterThanOrEqualTo(9.0 * scale - 0.1),
            reason: 'inline A2 clipped at ${scale}x',
          );
          // Enclosing SizedBox/ConstrainedBox height must accommodate scaled text.
          final a2Box = find
              .ancestor(of: a2Finder.first, matching: find.byType(SizedBox))
              .first;
          expect(
            tester.getRect(a2Box).height,
            greaterThanOrEqualTo(9.0 * scale - 0.1),
            reason: 'inline CEFR slot height clipped at ${scale}x',
          );
          expectCefrLabelsUnclippedAndNonOverlapping(
            tester,
            stageFinder,
            'inline ${scale}x',
          );

          // Switching cue & bilingual mode still keeps bottom controls at exact ΔY = 0.0pt!
          await ctx.engine.seek(const Duration(milliseconds: 500));
          await tester.pumpAndSettle();
          expectZeroYShift(
            baseYs,
            captureControlTopYs(tester),
            'inline ${scale}x 1-line',
          );
          await tester.tap(
            find.byKey(const ValueKey<String>('player_sub_mode_btn')),
          );
          await tester.pumpAndSettle();
          expectZeroYShift(
            baseYs,
            captureControlTopYs(tester),
            'inline ${scale}x targetOnly',
          );
          expect(tester.takeException(), isNull);
        }

        // Fullscreen at 1.5x scaling.
        tester.view.physicalSize = const Size(852, 393);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final engine = FakeMediaEngine(duration: const Duration(seconds: 30));
        addTearDown(engine.dispose);
        final tokens = EchoStyleRegistry.resolve(brightness: Brightness.dark);
        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              ...requiredFakePlayerPortOverrides(),
              playerMediaEngineProvider.overrideWithValue(engine),
              audioSessionBridgeProvider
                  .overrideWithValue(FakeAudioSessionBridge()),
              languagePackRegistryProvider.overrideWithValue(
                LanguagePackRegistry.defaults(),
              ),
              activeCefrLevelProvider.overrideWith((_) => CefrLevel.a1),
              playerCueAnalysisProvider.overrideWith((ref, query) {
                return PlayerCueAnalysisView(
                  status: PlayerCueAnalysisStatus.snapshotBacked,
                  studyLanguage: query.studyLanguage,
                  tokens: _buildDemoTokens(query.text),
                  isLanguageRegistered: true,
                );
              }),
            ],
            child: EchoDeviceClassScope(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.ios,
                formFactor: DeviceFormFactor.phone,
                orientation: ScreenOrientation.landscape,
              ),
              child: MaterialApp(
                theme: buildEchoTheme(tokens, Brightness.dark),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: const TextScaler.linear(1.5),
                  ),
                  child: child!,
                ),
                home: Scaffold(
                  body: FullscreenPlayerOverlay(
                    request: PlayerLaunchRequest(
                      mediaId: 'm-fs-15',
                      title: 'S01E01',
                      sourceScheme: 'smb',
                      sourceUri: 'smb://nas/s01e01.mkv',
                      initialPositionMs: 4000,
                      primaryLanguageCode: 'en',
                      cues: sampleCues,
                    ),
                    desktop: false,
                    onExitFullscreen: () {},
                    enableHardwareKeyboard: false,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final fsStage =
            find.byKey(const ValueKey<String>('fullscreen_subtitle_box'));
        final fsA2 = find.descendant(of: fsStage, matching: find.text('A2'));
        expect(fsA2, findsWidgets);
        final fsA2Box = find
            .ancestor(of: fsA2.first, matching: find.byType(SizedBox))
            .first;
        expect(
          tester.getRect(fsA2Box).height,
          greaterThanOrEqualTo(9.5 * 1.5 - 0.1),
          reason: 'fullscreen CEFR slot height clipped at 1.5x',
        );
        expectCefrLabelsUnclippedAndNonOverlapping(
          tester,
          fsStage,
          'fullscreen 1.5x',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'A v3 (#292) parity: short & multi-line cues top-align near video, placeholder stays centered, long cue scrolls with fade & hint pill, 1.257 rhythm / 5pt gap / 10pt pad / dashed divider preserved',
      (tester) async {
        final ctx = await pumpPhonePlayer(
          tester,
          size: const Size(393, 852),
          padding: const EdgeInsets.only(top: 59, bottom: 34),
          initialPositionMs: 4000, // 3-line bilingual (no scroll)
        );
        final stageFinder =
            find.byKey(const ValueKey<String>('player_subtitle_stage'));
        final subRect = tester.getRect(stageFinder);
        final baseYs = captureControlTopYs(tester);
        final videoBottom = tester
            .getRect(find.byKey(const ValueKey<String>('player_video_stage')))
            .bottom;

        // Non-scrolling 3-line cue: no scroll fade or hint pill, exact A v2/v3 line rhythm.
        expect(
          find.byKey(const ValueKey<String>('subtitle_scroll_fade')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('subtitle_scroll_hint_pill')),
          findsNothing,
        );
        final cueWrap = tester.widget<Wrap>(
          find.descendant(of: stageFinder, matching: find.byType(Wrap)).first,
        );
        expect(cueWrap.runSpacing, closeTo(5.0, 0.01));
        final weText = tester.widget<Text>(
          find.descendant(of: stageFinder, matching: find.text('We')).first,
        );
        expect(weText.style?.fontSize, closeTo(17.5, 0.01));
        expect(weText.style?.height, closeTo(22.0 / 17.5, 0.01));
        expect(
          find.byKey(const ValueKey<String>('subtitle_bilingual_dashed_divider')),
          findsOneWidget,
        );

        // Horizontal inner padding is 10pt per side (not 12pt).
        final scrollView = tester.widget<SingleChildScrollView>(
          find.descendant(
            of: stageFinder,
            matching: find.byType(SingleChildScrollView),
          ),
        );
        final resolvedPad =
            (scrollView.padding as EdgeInsets?) ?? EdgeInsets.zero;
        expect(resolvedPad.left, closeTo(10.0, 0.01));
        expect(resolvedPad.right, closeTo(10.0, 0.01));
        expect(resolvedPad.top, closeTo(10.0, 0.01));
        expect(resolvedPad.bottom, closeTo(12.0, 0.01));

        // #292 A v3: 3-line cue top-aligns right below the video edge.
        final cue3Top = tester
            .getRect(find.descendant(of: stageFinder, matching: find.text('We')).first)
            .top;
        expect(
          cue3Top - subRect.top,
          lessThanOrEqualTo(24.0),
          reason: 'A v3 (#292) top-aligns 3-line cue inside fixed card',
        );
        expect(
          cue3Top - videoBottom,
          closeTo(29.5, 3.0),
          reason: 'gap 8 + border 1 + pad 10 + CEFR slot 10.5 ≈ 29.5pt',
        );
        expectZeroYShift(baseYs, captureControlTopYs(tester), '3-line cue A v3');

        // #292 A v3: 1-line short cue top-aligns close to video (~29.5pt, NOT centered).
        await ctx.engine.seek(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        final cue1Top = tester
            .getRect(find.descendant(of: stageFinder, matching: find.text('It')).first)
            .top;
        expect(
          cue1Top - subRect.top,
          lessThanOrEqualTo(24.0),
          reason: 'A v3 (#292) top-aligns short cue inside fixed card',
        );
        expect(
          cue1Top - videoBottom,
          closeTo(29.5, 3.0),
          reason:
              'A v3 (#292) anchors short cue ~29.5pt below video bottom edge',
        );
        expectZeroYShift(baseYs, captureControlTopYs(tester), '1-line cue A v3');
        await maybeSaveScreenshot(
          tester,
          ctx.boundaryKey,
          '262_269_av3_pro_393x852_1line_bilingual.png',
        );

        // Hidden placeholder remains vertically centered inside the fixed card.
        await tester.tap(find.byKey(const ValueKey<String>('player_sub_hide_btn')));
        await tester.pumpAndSettle();
        final hiddenPlaceholder = find.descendant(
          of: stageFinder,
          matching: find.text('字幕已隐藏'),
        );
        if (hiddenPlaceholder.evaluate().isNotEmpty) {
          final phCenterY = tester.getRect(hiddenPlaceholder.first).center.dy;
          expect(
            (phCenterY - subRect.center.dy).abs(),
            lessThanOrEqualTo(12.0),
            reason: 'Hidden placeholder must stay vertically centered',
          );
        }
        expectZeroYShift(baseYs, captureControlTopYs(tester), 'hidden A v3');
        await tester.tap(find.byKey(const ValueKey<String>('player_sub_hide_btn')));
        await tester.pumpAndSettle();

        // Overflowing long cue: top-aligns + shows bottom fade & scroll hint pill.
        await ctx.engine.seek(const Duration(milliseconds: 16000));
        await tester.pumpAndSettle();
        final scrollFinder = find.descendant(
          of: stageFinder,
          matching: find.byType(Scrollable),
        );
        final maxScroll =
            tester.state<ScrollableState>(scrollFinder).position.maxScrollExtent;
        expect(maxScroll, greaterThan(10.0));
        expect(
          find.byKey(const ValueKey<String>('subtitle_scroll_fade')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('subtitle_scroll_hint_pill')),
          findsOneWidget,
        );
        expect(find.text('内部滚动 ↕ · 点词保留'), findsOneWidget);
        final longWordTop = tester
            .getRect(
              find.descendant(of: stageFinder, matching: find.text('Long')).first,
            )
            .top;
        expect(
          longWordTop - subRect.top,
          lessThanOrEqualTo(24.0),
          reason:
              'Overflowing cue must top-align inside fixed card (border 1 + pad 10 + CEFR slot 10.5 = 21.5pt)',
        );
        expectZeroYShift(baseYs, captureControlTopYs(tester), 'long cue fade');
        await maybeSaveScreenshot(
          tester,
          ctx.boundaryKey,
          '262_269_av3_pro_393x852_long_top_fade.png',
        );

        // Scroll to the very bottom -> fade & pill disappear cleanly so final line is clear.
        await tester.drag(stageFinder, Offset(0, -maxScroll - 60));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('subtitle_scroll_fade')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('subtitle_scroll_hint_pill')),
          findsNothing,
        );
        expectZeroYShift(baseYs, captureControlTopYs(tester), 'long cue bottom');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '#335 pre-play and post-play video stage geometry match exactly for 9:16, 16:9, 4:3, 1:1, and 2.39:1 without needing play()',
      (tester) async {
        final ctx = await pumpPhonePlayer(
          tester,
          size: const Size(393, 852),
          padding: const EdgeInsets.only(top: 59, bottom: 34),
          videoAspectRatio: 16 / 9,
          initialPositionMs: 0,
        );
        final stageFinder =
            find.byKey(const ValueKey<String>('player_video_stage'));

        const ratios = <({String label, double ratio, bool expectHeightClamped})>[
          (label: '16:9', ratio: 16 / 9, expectHeightClamped: false),
          (label: '9:16', ratio: 9 / 16, expectHeightClamped: true),
          (label: '4:3', ratio: 4 / 3, expectHeightClamped: true),
          (label: '1:1', ratio: 1.0, expectHeightClamped: true),
          (label: '2.39:1', ratio: 2.39, expectHeightClamped: false),
        ];

        for (final entry in ratios) {
          ctx.engine.setVideoAspectRatio(entry.ratio);
          await ctx.engine.pause();
          await tester.pumpAndSettle();
          final prePlay = tester.getRect(stageFinder);
          final preControls = captureControlTopYs(tester);

          if (!entry.expectHeightClamped) {
            expect(
              prePlay.height,
              closeTo(prePlay.width / entry.ratio, 1.0),
              reason: '${entry.label} pre-play should match natural aspect',
            );
          } else {
            expect(
              prePlay.height,
              greaterThan(prePlay.width / (16 / 9)),
              reason: '${entry.label} pre-play should expand beyond 16:9 height',
            );
          }

          await ctx.engine.play();
          await tester.pumpAndSettle();
          final postPlay = tester.getRect(stageFinder);
          final postControls = captureControlTopYs(tester);

          expect(
            postPlay,
            equals(prePlay),
            reason: '${entry.label} video stage must not change size after play()',
          );
          expectZeroYShift(preControls, postControls, '#335 ${entry.label}');
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '#292 invariance: iPad portrait stays centered and iPad landscape/desktop wide keep two-column side rail',
      (tester) async {
        // iPad portrait (768x1024, fixedFrame == false, desktopInline == false) -> stays centered.
        final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
        final ipadPortEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
        addTearDown(ipadPortEngine.dispose);
        await tester.binding.setSurfaceSize(const Size(768, 1024));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              ...requiredFakePlayerPortOverrides(),
              playerMediaEngineProvider.overrideWithValue(ipadPortEngine),
              audioSessionBridgeProvider
                  .overrideWithValue(FakeAudioSessionBridge()),
            ],
            child: EchoDeviceClassScope(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.ios,
                formFactor: DeviceFormFactor.tablet,
                orientation: ScreenOrientation.portrait,
              ),
              child: MaterialApp(
                theme: buildEchoTheme(tokens, Brightness.light),
                home: Scaffold(
                  body: IntensivePlayerView(
                    request: PlayerLaunchRequest(
                      mediaId: 'm-ipad-port-292',
                      title: 'iPad Portrait Invariance',
                      sourceScheme: 'asset',
                      sourceUri: 'assets/demo/demo_sprite_fright.mp4',
                      cues: sampleCues,
                    ),
                    onBack: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await ipadPortEngine.seek(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        final ipadSubRect = tester.getRect(
          find.byKey(const ValueKey<String>('player_subtitle_stage')),
        );
        final ipadWordCenterY = tester
            .getRect(
              find.descendant(
                of: find.byKey(const ValueKey<String>('player_subtitle_stage')),
                matching: find.text('It'),
              ).first,
            )
            .center
            .dy;
        // Short cue in iPad portrait stays well away from the top edge (centered).
        expect(ipadWordCenterY - ipadSubRect.top, greaterThan(100.0));
        expect(
          find.byKey(const ValueKey<String>('player_dict_card')),
          findsNothing,
        );

        // iPad landscape (1024x768) and desktop (1280x800) keep right side rail.
        for (final entry in const <({Size size, DeviceClass dc})>[
          (
            size: Size(1024, 768),
            dc: DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.tablet,
              orientation: ScreenOrientation.landscape,
            ),
          ),
          (
            size: Size(1280, 800),
            dc: DeviceClass(
              os: HostOperatingSystem.windows,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
          ),
          (
            size: Size(1280, 800),
            dc: DeviceClass(
              os: HostOperatingSystem.macos,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
          ),
        ]) {
          await tester.binding.setSurfaceSize(entry.size);
          await tester.pumpWidget(
            ProviderScope(
              overrides: <Override>[
                ...requiredFakePlayerPortOverrides(),
                playerMediaEngineProvider.overrideWithValue(ipadPortEngine),
                audioSessionBridgeProvider
                    .overrideWithValue(FakeAudioSessionBridge()),
              ],
              child: EchoDeviceClassScope(
                deviceClass: entry.dc,
                child: MaterialApp(
                  theme: buildEchoTheme(tokens, Brightness.light),
                  home: Scaffold(
                    body: IntensivePlayerView(
                      request: PlayerLaunchRequest(
                        mediaId: 'm-wide-292-${entry.dc.os.name}',
                        title: 'Wide Invariance',
                        sourceScheme: 'asset',
                        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
                        cues: sampleCues,
                      ),
                      onBack: () {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey<String>('player_dict_card')),
            findsOneWidget,
            reason: '${entry.dc.os.name} ${entry.dc.formFactor.name} keeps side rail',
          );
          expect(
            find.byKey(const ValueKey<String>('player_transcript_card')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
