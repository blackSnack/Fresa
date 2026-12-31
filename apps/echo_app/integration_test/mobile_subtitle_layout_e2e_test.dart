import 'dart:io';
import 'dart:ui' as ui;

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/adapters/media_kit_bootstrap.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/device_identity_source.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

const String _kBaseEnLexiconAssetPath = 'assets/dict/en_base_lexicon.sqlite';
const String _kOctanoveAssetPath =
    'assets/dict/isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv';
const String _kDemoVideoAssetPath = 'assets/demo/demo_sprite_fright.mp4';
const String _kDemoEnSrtAssetPath = 'assets/demo/demo_sprite_fright_en.srt';
const String _kDemoZhSrtAssetPath = 'assets/demo/demo_sprite_fright_zh.srt';

Future<SqliteBaseEnLexiconBackend> _loadLexicon(Directory dir) async {
  final dictFile = File('${dir.path}${Platform.pathSeparator}en_base_lexicon.sqlite');
  final data = await rootBundle.load(_kBaseEnLexiconAssetPath);
  await dictFile.writeAsBytes(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    flush: true,
  );
  String? octanovePath;
  try {
    final octData = await rootBundle.load(_kOctanoveAssetPath);
    final octFile = File('${dir.path}${Platform.pathSeparator}octanove.csv');
    await octFile.writeAsBytes(
      octData.buffer.asUint8List(octData.offsetInBytes, octData.lengthInBytes),
      flush: true,
    );
    octanovePath = octFile.path;
  } catch (_) {
    octanovePath = null;
  }
  return openBaseEnLexiconFile(
    dictFile.path,
    isolatedOctanoveCsvPath: octanovePath,
  );
}

Future<String> _seedLocalDemoMedia(
  ProviderContainer container,
  Directory storageRoot,
) async {
  final videoFile = File(
    '${storageRoot.path}${Platform.pathSeparator}demo_sprite_fright.mp4',
  );
  final videoData = await rootBundle.load(_kDemoVideoAssetPath);
  await videoFile.writeAsBytes(
    videoData.buffer.asUint8List(
      videoData.offsetInBytes,
      videoData.lengthInBytes,
    ),
    flush: true,
  );
  final enData = await rootBundle.load(_kDemoEnSrtAssetPath);
  final enBytes = enData.buffer.asUint8List(
    enData.offsetInBytes,
    enData.lengthInBytes,
  );
  final zhData = await rootBundle.load(_kDemoZhSrtAssetPath);
  final zhBytes = zhData.buffer.asUint8List(
    zhData.offsetInBytes,
    zhData.lengthInBytes,
  );

  final mediaLibrary = container.read(mediaLibraryPortProvider);
  final importedRes = await mediaLibrary.importMediaItem(
    StudyLibraryId.en,
    NewMediaItemRequest(
      mediaType: 'video',
      title: 'S01E01 · Midnight in Eden',
      sourceScheme: MediaSourceScheme.local,
      sourceUri: videoFile.path,
      durationMs: 30000,
    ),
  );
  if (importedRes.isErr) {
    throw StateError('Failed to seed local demo video: ${importedRes.errorOrNull?.message}');
  }
  final mediaId = importedRes.valueOrNull!.id;

  final subtitleRepo = container.read(echoSubtitleRepositoryProvider);
  final enBind = await subtitleRepo.bindLocalSubtitle(
    mediaId: mediaId,
    slot: SubtitleSlot.primaryTarget,
    languageCode: 'en',
    bytes: enBytes,
    fileName: 'demo_sprite_fright_en.srt',
  );
  if (enBind.isErr) {
    throw StateError('Failed to bind EN subtitle: ${enBind.errorOrNull?.message}');
  }
  final zhBind = await subtitleRepo.bindLocalSubtitle(
    mediaId: mediaId,
    slot: SubtitleSlot.secondaryNative,
    languageCode: 'zh',
    bytes: zhBytes,
    fileName: 'demo_sprite_fright_zh.srt',
  );
  if (zhBind.isErr) {
    throw StateError('Failed to bind ZH subtitle: ${zhBind.errorOrNull?.message}');
  }
  return mediaId;
}

Future<void> _pumpFrames(
  WidgetTester tester, {
  int count = 10,
  Duration step = const Duration(milliseconds: 60),
}) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(step);
  }
}

Future<void> _captureShot(
  WidgetTester tester,
  GlobalKey boundaryKey,
  Directory shotDir,
  String fileName, {
  bool settleFrames = true,
}) async {
  if (settleFrames) {
    await _pumpFrames(tester, count: 6, step: const Duration(milliseconds: 50));
  } else {
    await _pumpFrames(tester, count: 2, step: const Duration(milliseconds: 16));
  }
  // Emit a clear marker so the CI host captures a real simctl framebuffer PNG
  // (including native video textures, Dynamic Island, home indicator, PingFang SC).
  // ignore: avoid_print
  print('ECHO_SIM_SHOT: $fileName');
  if (settleFrames) {
    await _pumpFrames(tester, count: 6, step: const Duration(milliseconds: 120));
  } else {
    await _pumpFrames(tester, count: 1, step: const Duration(milliseconds: 16));
  }
  final boundary =
      boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) return;
  try {
    final image = await boundary
        .toImage(pixelRatio: 2.0)
        .timeout(const Duration(seconds: 8));
    final bytes = await image
        .toByteData(format: ui.ImageByteFormat.png)
        .timeout(const Duration(seconds: 8));
    image.dispose();
    if (bytes == null) return;
    final out = File('${shotDir.path}${Platform.pathSeparator}widget_$fileName');
    await out.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
  } catch (e) {
    // Expected on simulator if native video texture stalls RepaintBoundary.toImage;
    // the host simctl screenshot marker above still captures the real screen.
    // ignore: avoid_print
    print('ECHO_SIM_SHOT_WARN ($fileName): $e');
  }
}

bool _bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Map<String, double> _captureDockTopYs(WidgetTester tester) {
  double topOf(String key) =>
      tester.getRect(find.byKey(ValueKey<String>(key))).top;
  return <String, double>{
    'subtitle_stage': topOf('player_subtitle_stage'),
    'transcript_pill': topOf('phone_transcript_floating_btn'),
    'mic_btn': topOf('player_shadow_toggle_btn'),
    'info_btn': topOf('player_sentence_info_btn'),
    'bookmark_btn': topOf('player_bookmark_btn'),
    'control_dock': topOf('player_control_dock'),
  };
}

void _expectZeroYShift(
  Map<String, double> baseline,
  Map<String, double> current,
  String phase,
) {
  for (final entry in baseline.entries) {
    final actual = current[entry.key]!;
    expect(
      actual,
      closeTo(entry.value, 0.25),
      reason: '$phase -> ${entry.key} shifted from ${entry.value} to $actual',
    );
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  ensureMediaKitInitialized();

  testWidgets(
    'iOS Simulator real-runtime #262/#269/#133/#290 subtitle layout, touch, scroll, popover & rotation',
    (tester) async {
      final docsDir = await getApplicationDocumentsDirectory();
      final shotDir = Directory(
        '${docsDir.path}${Platform.pathSeparator}echo_layout_shots',
      );
      if (shotDir.existsSync()) {
        shotDir.deleteSync(recursive: true);
      }
      shotDir.createSync(recursive: true);

      final storageRoot = await Directory.systemTemp.createTemp(
        'echo_ios_layout_e2e_',
      );
      final baseEnLexicon = await _loadLexicon(storageRoot);
      final hostOs = detectHostOperatingSystem();
      final hostFormFactor = hostOs == HostOperatingSystem.ios
          ? await resolveHostDeviceFormFactor(osOverride: hostOs)
          : DeviceFormFactor.phone;

      final root = await bootstrapEchoCompositionRoot(
        storageRoot: storageRoot,
        baseEnLexicon: baseEnLexicon,
        hostOs: hostOs,
        hostFormFactor: hostFormFactor,
        animateDictationBreathing: false,
      );
      root.container.read(onboardingCompletedProvider.notifier).state = true;
      addTearDown(() async {
        await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
          DeviceOrientation.portraitUp,
        ]);
        await root.dispose();
        if (storageRoot.existsSync()) {
          try {
            storageRoot.deleteSync(recursive: true);
          } catch (_) {}
        }
      });

      // ignore: avoid_print
      print('ECHO_SIM_REC_START');
      final mediaId = await _seedLocalDemoMedia(root.container, storageRoot);
      // ignore: avoid_print
      print('ECHO_SIM_SEEDED mediaId=$mediaId');

      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: UncontrolledProviderScope(
            container: root.container,
            child: const EchoApp(),
          ),
        ),
      );
      await _pumpFrames(tester, count: 24, step: const Duration(milliseconds: 60));

      // 1. Open seeded real demo video (demo_sprite_fright.mp4 + EN/ZH SRT).
      final demoCard =
          find.byKey(ValueKey<String>('library_card_$mediaId'));
      expect(demoCard, findsOneWidget);
      await tester.tap(demoCard);
      await _pumpFrames(tester, count: 14);
      final playCta = find.byKey(const ValueKey<String>('detail_play_cta'));
      expect(playCta, findsOneWidget);
      await tester.tap(playCta);
      await _pumpFrames(tester, count: 30, step: const Duration(milliseconds: 80));

      expect(find.byType(IntensivePlayerView), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('echo_bottom_nav')), findsOneWidget);

      final playerWidget = tester.widget<IntensivePlayerView>(
        find.byType(IntensivePlayerView),
      );
      final controller = root.container.read(
        intensivePlayerControllerProvider(playerWidget.request).notifier,
      );
      // Pause transport so our scripted cue steps stay deterministic.
      final engine = root.container.read(playerMediaEngineProvider);
      if (engine.currentState.isPlaying) {
        await controller.togglePlayPause();
        await _pumpFrames(tester, count: 8);
      }

      // 2. Replace cues with realistic 1 / 3 / 5 / overflowing bilingual cues
      //    while keeping the real video playback stage mounted underneath.
      final liveReq = root.container
          .read(intensivePlayerControllerProvider(playerWidget.request))
          .launchRequest;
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

      controller.updateCues(
        PlayerLaunchRequest(
          mediaId: liveReq.mediaId,
          title: liveReq.title,
          sourceScheme: liveReq.sourceScheme,
          sourceUri: liveReq.sourceUri,
          initialPositionMs: 4000,
          primaryLanguageCode: liveReq.primaryLanguageCode,
          primaryTrackBindingId: liveReq.primaryTrackBindingId,
          effectiveSubtitleDigest: liveReq.effectiveSubtitleDigest,
          primarySlotLabel: liveReq.primarySlotLabel,
          secondarySlotLabel: liveReq.secondarySlotLabel,
          secondaryOffsetMs: liveReq.secondaryOffsetMs,
          primaryLanguageMatchStatus: liveReq.primaryLanguageMatchStatus,
          httpHeaders: liveReq.httpHeaders,
          containerId: liveReq.containerId,
          cues: const <PlayerCueItem>[
            PlayerCueItem(index: 0, startMs: 0, endMs: 3000, text: cue1En, translation: cue1Zh),
            PlayerCueItem(index: 1, startMs: 3000, endMs: 8000, text: cue3En, translation: cue3Zh),
            PlayerCueItem(index: 2, startMs: 8000, endMs: 14000, text: cue5En, translation: cue5Zh),
            PlayerCueItem(index: 3, startMs: 14000, endMs: 24000, text: cueLongEn, translation: cueLongZh),
          ],
        ),
      );
      await controller.seekToPosition(const Duration(milliseconds: 4000));
      await _pumpFrames(tester, count: 16);

      final screenSize = tester.view.physicalSize / tester.view.devicePixelRatio;
      final stageFinder = find.byKey(const ValueKey<String>('player_subtitle_stage'));
      final subRect = tester.getRect(stageFinder);
      expect(subRect.width, closeTo(screenSize.width - 12.0, 1.5));
      final baseYs = _captureDockTopYs(tester);
      // ignore: avoid_print
      print('ECHO_SIM_BASE_YS: screen=$screenSize subRect=$subRect baseYs=$baseYs');

      // 3-line bilingual shot + verify A v2 rhythm / dashed divider.
      expect(
        find.byKey(const ValueKey<String>('subtitle_bilingual_dashed_divider')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('subtitle_scroll_hint_pill')),
        findsNothing,
      );
      await _captureShot(tester, boundaryKey, shotDir, '01_portrait_3line_bilingual.png');

      // 3. Mode cycling: 双语 -> 仅学习语 -> 盲听 -> 双语 & hide toggle -> ΔY == 0pt.
      final modeBtn = find.byKey(const ValueKey<String>('player_sub_mode_btn'));
      await tester.tap(modeBtn);
      await _pumpFrames(tester, count: 10);
      _expectZeroYShift(baseYs, _captureDockTopYs(tester), 'targetOnly');
      await _captureShot(tester, boundaryKey, shotDir, '02_portrait_target_only.png');

      await tester.tap(modeBtn);
      await _pumpFrames(tester, count: 10);
      _expectZeroYShift(baseYs, _captureDockTopYs(tester), 'blind');
      await _captureShot(tester, boundaryKey, shotDir, '03_portrait_blind.png');

      await tester.tap(modeBtn);
      await _pumpFrames(tester, count: 10);
      _expectZeroYShift(baseYs, _captureDockTopYs(tester), 'backBilingual');

      // 4. 1-line and 5-line cues -> ΔY == 0pt.
      await controller.seekToPosition(const Duration(milliseconds: 500));
      await _pumpFrames(tester, count: 12);
      _expectZeroYShift(baseYs, _captureDockTopYs(tester), '1-line cue');
      await _captureShot(tester, boundaryKey, shotDir, '04_portrait_1line_bilingual.png');

      await controller.seekToPosition(const Duration(milliseconds: 9000));
      await _pumpFrames(tester, count: 12);
      _expectZeroYShift(baseYs, _captureDockTopYs(tester), '5-line cue');
      await _captureShot(tester, boundaryKey, shotDir, '05_portrait_5line_bilingual.png');

      // 5. Overflowing long cue -> top-align + scroll fade & hint pill -> scroll hides pill.
      await controller.seekToPosition(const Duration(milliseconds: 16000));
      await _pumpFrames(tester, count: 16);
      final scrollFinder = find.descendant(
        of: stageFinder,
        matching: find.byType(Scrollable),
      );
      final maxScroll =
          tester.state<ScrollableState>(scrollFinder).position.maxScrollExtent;
      expect(maxScroll, greaterThan(10.0), reason: 'Long cue must overflow and scroll');
      expect(
        find.byKey(const ValueKey<String>('subtitle_scroll_fade')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('subtitle_scroll_hint_pill')),
        findsOneWidget,
      );
      final longWordTop = tester
          .getRect(find.descendant(of: stageFinder, matching: find.text('Long')).first)
          .top;
      expect(
        longWordTop - subRect.top,
        lessThanOrEqualTo(24.0),
        reason: 'Overflowing cue must top-align inside fixed card',
      );
      _expectZeroYShift(baseYs, _captureDockTopYs(tester), 'long cue top');
      await _captureShot(tester, boundaryKey, shotDir, '06_portrait_long_fade.png');

      await tester.drag(stageFinder, Offset(0, -maxScroll - 60));
      await _pumpFrames(tester, count: 14);
      expect(
        find.byKey(const ValueKey<String>('subtitle_scroll_fade')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('subtitle_scroll_hint_pill')),
        findsNothing,
      );
      _expectZeroYShift(baseYs, _captureDockTopYs(tester), 'long cue bottom');
      await _captureShot(tester, boundaryKey, shotDir, '07_portrait_long_scrolled.png');

      // 6. Tap word -> anchored popover opens cleanly with ΔY == 0pt.
      await controller.seekToPosition(const Duration(milliseconds: 4000));
      await _pumpFrames(tester, count: 12);
      await tester.tap(find.text('wandered'));
      await _pumpFrames(tester, count: 14);
      expect(
        find.byKey(const ValueKey<String>('player_word_popover')),
        findsOneWidget,
      );
      _expectZeroYShift(baseYs, _captureDockTopYs(tester), 'word popover');
      await _captureShot(tester, boundaryKey, shotDir, '08_portrait_word_popover.png');

      // Dismiss popover by tapping empty video backdrop or close button.
      final closeBtn = find.descendant(
        of: find.byKey(const ValueKey<String>('player_word_popover')),
        matching: find.byIcon(Icons.close),
      );
      if (closeBtn.evaluate().isNotEmpty) {
        await tester.tap(closeBtn.first);
      } else {
        await tester.tapAt(Offset(screenSize.width * 0.5, subRect.bottom - 16));
      }
      await _pumpFrames(tester, count: 10);

      // 7. Rotate to landscape & enter fullscreen (#133 bottom controls check).
      await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await _pumpFrames(tester, count: 20, step: const Duration(milliseconds: 80));
      final videoStage = find.byKey(const ValueKey<String>('player_video_stage'));
      if (videoStage.evaluate().isNotEmpty) {
        await tester.tap(videoStage);
        await _pumpFrames(tester, count: 8);
      }
      final fsBtn = find.byKey(const ValueKey<String>('player_fullscreen_btn'));
      expect(fsBtn, findsOneWidget, reason: 'player_fullscreen_btn must exist');
      await tester.tap(fsBtn);
      await _pumpFrames(tester, count: 20, step: const Duration(milliseconds: 80));
      final fsOverlay = find.byKey(const ValueKey<String>('fullscreen_bottom_controls'));
      expect(
        fsOverlay,
        findsOneWidget,
        reason: 'fullscreen_bottom_controls must exist in fullscreen',
      );
      final fsControlsGate = find
          .ancestor(of: fsOverlay, matching: find.byType(IgnorePointer))
          .first;
      expect(
        tester.widget<IgnorePointer>(fsControlsGate).ignoring,
        isFalse,
        reason: 'controls must start visible for 09_landscape_fullscreen_visible.png',
      );
      final micFinder = find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn'));
      final backdrop = find.byKey(const ValueKey<String>('fullscreen_video_backdrop'));
      expect(backdrop, findsOneWidget, reason: 'fullscreen_video_backdrop must exist');
      final landSize = tester.view.physicalSize / tester.view.devicePixelRatio;
      final shot09 = File('${shotDir.path}${Platform.pathSeparator}widget_09_landscape_fullscreen_visible.png');
      final shot10 = File('${shotDir.path}${Platform.pathSeparator}widget_10_landscape_fullscreen_hidden.png');

      // Capture 09 while controls stay verified visible both BEFORE and AFTER
      // async RepaintBoundary.toImage() + PNG encode, so the 3s _hideTimer
      // cannot silently turn shot 09 into a hidden-state duplicate of shot 10.
      double? micVisCenterY;
      bool visibleShotConfirmed = false;
      for (int visAttempt = 1; visAttempt <= 3; visAttempt++) {
        if (tester.widget<IgnorePointer>(fsControlsGate).ignoring) {
          await tester.tapAt(Offset(landSize.width * 0.5, landSize.height * 0.25));
          await Future<void>.delayed(const Duration(milliseconds: 450));
          await _pumpFrames(tester, count: 6, step: const Duration(milliseconds: 50));
        }
        final hiddenBefore = tester.widget<IgnorePointer>(fsControlsGate).ignoring;
        if (hiddenBefore) {
          continue;
        }
        micVisCenterY = micFinder.evaluate().isNotEmpty
            ? tester.getRect(micFinder).center.dy
            : null;
        await _captureShot(
          tester,
          boundaryKey,
          shotDir,
          '09_landscape_fullscreen_visible.png',
          settleFrames: false,
        );
        final hiddenAfter = tester.widget<IgnorePointer>(fsControlsGate).ignoring;
        final shot09Len = shot09.existsSync() ? shot09.lengthSync() : -1;
        // ignore: avoid_print
        print(
          'ECHO_SIM_FS_VIS: attempt=$visAttempt hiddenBefore=$hiddenBefore '
          'hiddenAfter=$hiddenAfter micVisY=$micVisCenterY shot09Bytes=$shot09Len',
        );
        if (!hiddenBefore && !hiddenAfter && shot09Len > 0) {
          visibleShotConfirmed = true;
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 350));
        await _pumpFrames(tester, count: 4, step: const Duration(milliseconds: 60));
      }
      expect(
        visibleShotConfirmed,
        isTrue,
        reason: '09_landscape_fullscreen_visible.png must be captured while controls remain visible before and after rasterization',
      );

      // Tap explicit video backdrop and wait past DoubleTapGestureRecognizer timeout (300ms)
      // before reading visibility so a delayed onTap() toggle cannot race with the 3s
      // _hideTimer. If controls were already auto-hidden when shot 09 finished and the
      // tap toggled them back visible, wait (bounded 4500ms) for the next 3s auto-hide
      // plus AnimatedOpacity (160ms) / AnimatedPositioned (220ms) to settle.
      final hideWaitStart = DateTime.now();
      await tester.tapAt(Offset(landSize.width * 0.5, landSize.height * 0.25));
      await Future<void>.delayed(const Duration(milliseconds: 450));
      await _pumpFrames(tester, count: 4, step: const Duration(milliseconds: 50));

      final hideDeadline = hideWaitStart.add(const Duration(milliseconds: 4500));
      bool controlsHidden = false;
      bool micDropped = micVisCenterY == null;
      double? micHidCenterY;
      while (DateTime.now().isBefore(hideDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 60));
        controlsHidden = fsControlsGate.evaluate().isNotEmpty &&
            tester.widget<IgnorePointer>(fsControlsGate).ignoring;
        if (micVisCenterY != null && micFinder.evaluate().isNotEmpty) {
          micHidCenterY = tester.getRect(micFinder).center.dy;
          micDropped = micHidCenterY > micVisCenterY + 40.0;
        }
        if (controlsHidden && micDropped) {
          break;
        }
      }
      // Finish fade/drop animations and re-verify live state right before asserting/shooting.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await _pumpFrames(tester, count: 8, step: const Duration(milliseconds: 60));
      controlsHidden = fsControlsGate.evaluate().isNotEmpty &&
          tester.widget<IgnorePointer>(fsControlsGate).ignoring;
      if (micVisCenterY != null && micFinder.evaluate().isNotEmpty) {
        micHidCenterY = tester.getRect(micFinder).center.dy;
      }
      // ignore: avoid_print
      print(
        'ECHO_SIM_FS_HIDE: controlsHidden=$controlsHidden '
        'micVisY=$micVisCenterY micHidY=$micHidCenterY '
        'elapsedMs=${DateTime.now().difference(hideWaitStart).inMilliseconds}',
      );
      expect(
        controlsHidden,
        isTrue,
        reason: 'fullscreen controls must hide after tapping backdrop or bounded 4500ms auto-hide',
      );
      if (micVisCenterY != null && micFinder.evaluate().isNotEmpty) {
        expect(
          micHidCenterY,
          greaterThan(micVisCenterY + 40.0),
          reason: 'fullscreen shadow mic button must drop down when controls hide',
        );
      }
      await _captureShot(tester, boundaryKey, shotDir, '10_landscape_fullscreen_hidden.png');
      if (shot09.existsSync() && shot10.existsSync()) {
        final bytes09 = shot09.readAsBytesSync();
        final bytes10 = shot10.readAsBytesSync();
        expect(bytes09, isNotEmpty);
        expect(bytes10, isNotEmpty);
        expect(
          _bytesEqual(bytes09, bytes10),
          isFalse,
          reason: 'widget_09 (visible) and widget_10 (hidden) screenshots must not be byte-identical',
        );
      }

      // ignore: avoid_print
      print('ECHO_SIM_TAIL_STAGE: reset_orientation_start');
      final tailSw = Stopwatch()..start();
      await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
        DeviceOrientation.portraitUp,
      ]).timeout(const Duration(seconds: 15));
      // ignore: avoid_print
      print('ECHO_SIM_TAIL_STAGE: reset_orientation_done elapsedMs=${tailSw.elapsedMilliseconds}');
      await _pumpFrames(tester, count: 12)
          .timeout(const Duration(seconds: 30));
      // ignore: avoid_print
      print('ECHO_SIM_TAIL_STAGE: tail_pump_done elapsedMs=${tailSw.elapsedMilliseconds}');
      // ignore: avoid_print
      print('ECHO_SIM_REC_STOP');
      // ignore: avoid_print
      print('ECHO_SIM_LAYOUT_E2E_COMPLETE shots=${shotDir.listSync().length}');
    },
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
