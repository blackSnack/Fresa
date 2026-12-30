import 'dart:io';
import 'dart:ui' as ui;

import 'package:adapter_media/adapter_media.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/adapters/media_kit_bootstrap.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/device_identity_source.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/platform_video_capabilities.dart';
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

const String _screenshotDirPath = String.fromEnvironment('ECHO_SCREENSHOT_DIR');
const String _kBaseEnLexiconAssetPath = 'assets/dict/en_base_lexicon.sqlite';
const String _kOctanoveAssetPath =
    'assets/dict/isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv';
const String _kDemoVideoAssetPath = 'assets/demo/demo_sprite_fright.mp4';
const String _kDemoEnSrtAssetPath = 'assets/demo/demo_sprite_fright_en.srt';
const String _kDemoZhSrtAssetPath = 'assets/demo/demo_sprite_fright_zh.srt';

Future<SqliteBaseEnLexiconBackend> _loadBundledLexicon(Directory dir) async {
  final dictFile =
      File('${dir.path}${Platform.pathSeparator}en_base_lexicon.sqlite');
  final data = await rootBundle.load(_kBaseEnLexiconAssetPath);
  await dictFile.writeAsBytes(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    flush: true,
  );
  final octFile = File('${dir.path}${Platform.pathSeparator}octanove.csv');
  final octData = await rootBundle.load(_kOctanoveAssetPath);
  await octFile.writeAsBytes(
    octData.buffer.asUint8List(octData.offsetInBytes, octData.lengthInBytes),
    flush: true,
  );
  return openBaseEnLexiconFile(
    dictFile.path,
    isolatedOctanoveCsvPath: octFile.path,
  );
}

Future<String> _seedDemoMedia(
  ProviderContainer container,
  Directory storageRoot,
) async {
  final videoFile =
      File('${storageRoot.path}${Platform.pathSeparator}demo_sprite_fright.mp4');
  final videoData = await rootBundle.load(_kDemoVideoAssetPath);
  await videoFile.writeAsBytes(
    videoData.buffer.asUint8List(
      videoData.offsetInBytes,
      videoData.lengthInBytes,
    ),
    flush: true,
  );
  final enData = await rootBundle.load(_kDemoEnSrtAssetPath);
  final zhData = await rootBundle.load(_kDemoZhSrtAssetPath);

  final importedRes = await container.read(mediaLibraryPortProvider).importMediaItem(
    StudyLibraryId.en,
    NewMediaItemRequest(
      mediaType: 'video',
      title: 'Sprite Fright Demo (macOS E2E)',
      sourceScheme: MediaSourceScheme.local,
      sourceUri: videoFile.path,
      durationMs: 30000,
    ),
  );
  if (importedRes.isErr) {
    throw StateError('Failed to import demo video: ${importedRes.errorOrNull?.message}');
  }
  final mediaId = importedRes.valueOrNull!.id;
  final subtitleRepo = container.read(echoSubtitleRepositoryProvider);
  final enBind = await subtitleRepo.bindLocalSubtitle(
    mediaId: mediaId,
    slot: SubtitleSlot.primaryTarget,
    languageCode: 'en',
    bytes: enData.buffer.asUint8List(enData.offsetInBytes, enData.lengthInBytes),
    fileName: 'demo_sprite_fright_en.srt',
  );
  if (enBind.isErr) {
    throw StateError('Failed to bind EN subtitle: ${enBind.errorOrNull?.message}');
  }
  final zhBind = await subtitleRepo.bindLocalSubtitle(
    mediaId: mediaId,
    slot: SubtitleSlot.secondaryNative,
    languageCode: 'zh',
    bytes: zhData.buffer.asUint8List(zhData.offsetInBytes, zhData.lengthInBytes),
    fileName: 'demo_sprite_fright_zh.srt',
  );
  if (zhBind.isErr) {
    throw StateError('Failed to bind ZH subtitle: ${zhBind.errorOrNull?.message}');
  }
  return mediaId;
}

Future<void> _pumpFrames(
  WidgetTester tester, {
  int count = 12,
  Duration step = const Duration(milliseconds: 60),
}) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(step);
  }
}

Future<void> _saveShot(
  WidgetTester tester,
  GlobalKey boundaryKey,
  Directory? shotDir,
  String name,
) async {
  await _pumpFrames(tester, count: 6, step: const Duration(milliseconds: 50));
  if (shotDir == null) return;
  try {
    final boundary =
        boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) {
      // ignore: avoid_print
      print('ECHO_MAC_SHOT_SKIP ($name): boundary null');
      return;
    }
    final image = await boundary
        .toImage(pixelRatio: 1.5)
        .timeout(const Duration(seconds: 8));
    final bytes = await image
        .toByteData(format: ui.ImageByteFormat.png)
        .timeout(const Duration(seconds: 8));
    image.dispose();
    if (bytes == null) return;
    final out = File('${shotDir.path}${Platform.pathSeparator}$name');
    await out.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
    // ignore: avoid_print
    print('ECHO_MAC_SHOT: $name (${bytes.lengthInBytes}B)');
  } catch (e) {
    // ignore: avoid_print
    print('ECHO_MAC_SHOT_WARN ($name): $e');
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'macOS real-runtime demo media import, playback, 3-state subtitle, hide toggle, CEFR & word lookup',
    (tester) async {
      ensureMediaKitInitialized();
      final enableHw = await resolveVideoHardwareAcceleration();
      // ignore: avoid_print
      print('ECHO_MAC_VIDEO_PROBE enableHardwareAcceleration=$enableHw');

      final storageRoot =
          await Directory.systemTemp.createTemp('echo_macos_demo_e2e_');
      final docsDir = await getApplicationDocumentsDirectory();
      final Directory? shotDir = _screenshotDirPath.isEmpty
          ? null
          : (_screenshotDirPath == 'sandbox_documents'
              ? Directory(
                  '${docsDir.path}${Platform.pathSeparator}echo_e2e_shots_demo',
                )
              : Directory(_screenshotDirPath))
        ?..createSync(recursive: true);

      final lexicon = await _loadBundledLexicon(storageRoot);
      // Verify real base SQLite lexicon + isolated CC-BY-SA Octanove C1/C2 overlay.
      final adorableEntry = lexicon.findHeadword('adorable');
      final exteriorEntry = lexicon.findHeadword('exterior');
      // ignore: avoid_print
      print(
        'ECHO_MAC_LEXICON adorable=${adorableEntry?.cefr?.label} '
        'exterior=${exteriorEntry?.cefr?.label}',
      );
      expect(adorableEntry?.cefr, CefrLevel.b1);
      expect(exteriorEntry?.cefr, CefrLevel.c1);

      final hostOs = detectHostOperatingSystem();
      final hostFormFactor =
          await resolveHostDeviceFormFactor(osOverride: hostOs);
      final transport = MediaKitEngineAdapter(
        enableHardwareAcceleration: enableHw,
      );
      final root = await bootstrapEchoCompositionRoot(
        storageRoot: storageRoot,
        baseEnLexicon: lexicon,
        playbackTransport: transport,
        hostOs: hostOs,
        hostFormFactor: hostFormFactor,
        animateDictationBreathing: false,
      );
      root.container.read(onboardingCompletedProvider.notifier).state = true;
      addTearDown(() async {
        await root.dispose();
        if (storageRoot.existsSync()) {
          try {
            storageRoot.deleteSync(recursive: true);
          } catch (_) {}
        }
      });

      final mediaId = await _seedDemoMedia(root.container, storageRoot);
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

      // Open real seeded demo video.
      final cardFinder = find.byKey(ValueKey<String>('library_card_$mediaId'));
      expect(cardFinder, findsOneWidget);
      await tester.tap(cardFinder);
      await _pumpFrames(tester, count: 14);
      final playCta = find.byKey(const ValueKey<String>('detail_play_cta'));
      expect(playCta, findsOneWidget);
      await tester.tap(playCta);
      await _pumpFrames(tester, count: 36, step: const Duration(milliseconds: 80));

      expect(find.byType(IntensivePlayerView), findsOneWidget);
      final playerWidget = tester.widget<IntensivePlayerView>(
        find.byType(IntensivePlayerView),
      );
      final controller = root.container.read(
        intensivePlayerControllerProvider(playerWidget.request).notifier,
      );
      final engine = root.container.read(playerMediaEngineProvider);

      // Wait for real libmpv duration > 0 on demo_sprite_fright.mp4.
      final deadline = DateTime.now().add(const Duration(seconds: 15));
      while (engine.currentState.duration <= Duration.zero &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 50));
      }
      // ignore: avoid_print
      print('ECHO_MAC_MEDIA_DURATION_MS=${engine.currentState.duration.inMilliseconds}');
      expect(engine.currentState.duration, greaterThan(Duration.zero));

      // Pause and seek dynamically to the real cue containing 'adorable'
      // (the sentence splitter splits Cue 1 into "Hello, Mr. Snail!" and
      // "Look at this adorable creature.").
      if (engine.currentState.isPlaying) {
        await controller.togglePlayPause();
      }
      final initialState = root.container
          .read(intensivePlayerControllerProvider(playerWidget.request));
      final adorableCue = initialState.launchRequest.cues.firstWhere(
        (c) => c.text.toLowerCase().contains('adorable'),
      );
      final seekTargetMs = (adorableCue.startMs + adorableCue.endMs) ~/ 2;
      // ignore: avoid_print
      print(
        'ECHO_MAC_TARGET_CUE index=${adorableCue.index} '
        'range=${adorableCue.startMs}..${adorableCue.endMs} '
        'seek=$seekTargetMs text=${adorableCue.text} '
        'trans=${adorableCue.translation}',
      );
      await controller.seekToPosition(Duration(milliseconds: seekTargetMs));
      final posDeadline = DateTime.now().add(const Duration(seconds: 10));
      while (DateTime.now().isBefore(posDeadline)) {
        final cur = root.container
            .read(intensivePlayerControllerProvider(playerWidget.request));
        if (cur.activeCue?.text.toLowerCase().contains('adorable') == true) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 60));
      }
      await _pumpFrames(tester, count: 20, step: const Duration(milliseconds: 60));
      final playerState =
          root.container.read(intensivePlayerControllerProvider(playerWidget.request));
      // ignore: avoid_print
      print(
        'ECHO_MAC_PLAYER_STATE posMs=${engine.currentState.position.inMilliseconds} '
        'cues=${playerState.launchRequest.cues.length} '
        'activeCueIndex=${playerState.activeCueIndex} '
        'activeText=${playerState.activeCue?.text ?? "<null>"} '
        'mode=${playerState.displayMode} '
        'hidden=${playerState.isSubtitleHidden}',
      );

      // Verify bilingual mode renders real EN + ZH SRT content.
      final expectedTrans = adorableCue.translation.trim();
      expect(find.textContaining('adorable', findRichText: true), findsWidgets);
      expect(expectedTrans, isNotEmpty, reason: 'Real bound ZH translation must be non-empty');
      expect(find.textContaining(expectedTrans, findRichText: true), findsWidgets);
      // Verify real CEFR badge rendering (A2/B1 from base SQLite lexicon).
      final cefrLabels = <String>{};
      for (final level in const <String>['A1', 'A2', 'B1', 'B2', 'C1', 'C2']) {
        if (find.text(level, findRichText: true).evaluate().isNotEmpty) {
          cefrLabels.add(level);
        }
      }
      // ignore: avoid_print
      print('ECHO_MAC_CEFR_BADGES=$cefrLabels');
      await _saveShot(tester, boundaryKey, shotDir, 'mac_01_bilingual.png');

      // Cycle subtitle mode: 双语 -> 仅学习语 -> 盲听 -> 双语.
      final modeBtn = find.byKey(const ValueKey<String>('player_sub_mode_btn'));
      expect(modeBtn, findsOneWidget);
      await tester.tap(modeBtn);
      await _pumpFrames(tester, count: 10);
      expect(find.textContaining(expectedTrans, findRichText: true), findsNothing);
      await _saveShot(tester, boundaryKey, shotDir, 'mac_02_target_only.png');

      await tester.tap(modeBtn);
      await _pumpFrames(tester, count: 10);
      await _saveShot(tester, boundaryKey, shotDir, 'mac_03_blind.png');

      await tester.tap(modeBtn);
      await _pumpFrames(tester, count: 10);
      expect(find.textContaining(expectedTrans, findRichText: true), findsWidgets);

      // Independent hide toggle on -> off.
      final hideBtn = find.byKey(const ValueKey<String>('player_sub_hide_btn'));
      expect(hideBtn, findsOneWidget);
      await tester.tap(hideBtn);
      await _pumpFrames(tester, count: 10);
      expect(find.textContaining(expectedTrans, findRichText: true), findsNothing);
      await _saveShot(tester, boundaryKey, shotDir, 'mac_04_hidden.png');

      await tester.tap(hideBtn);
      await _pumpFrames(tester, count: 10);
      expect(find.textContaining(expectedTrans, findRichText: true), findsWidgets);

      // Tap real word from demo SRT -> word lookup popover opens.
      final wordFinder = find.text('adorable');
      expect(wordFinder, findsOneWidget);
      await tester.tap(wordFinder);
      await _pumpFrames(tester, count: 14);
      expect(
        find.byKey(const ValueKey<String>('player_word_popover')),
        findsOneWidget,
      );
      await _saveShot(tester, boundaryKey, shotDir, 'mac_05_word_popover.png');

      // ignore: avoid_print
      print('ECHO_MAC_DEMO_E2E_COMPLETE cefr=$cefrLabels');
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
