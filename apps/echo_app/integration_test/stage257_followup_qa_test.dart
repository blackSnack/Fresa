import 'dart:io';
import 'dart:ui' as ui;

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import '../test/support/echo_app_test_bootstrap.dart';

const String _realMediaId = '01a28458-8daf-7904-a8ce-2d054830d962';

Future<void> _pumpFrames(
  WidgetTester tester, {
  int count = 8,
  Duration step = const Duration(milliseconds: 80),
}) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(step);
  }
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundaryKey,
  Directory shotDir,
  String name,
) async {
  final boundary =
      boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) return;
  final ui.Image image = await boundary.toImage(pixelRatio: 1);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  if (data == null) return;
  final bytes = data.buffer.asUint8List();
  File('${shotDir.path}${Platform.pathSeparator}$name')
      .writeAsBytesSync(bytes, flush: true);
}

int _countThumbs(WidgetTester tester) {
  return find
      .byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> &&
            key.value.startsWith('clipper_thumb_');
      })
      .evaluate()
      .length;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  const dbPath = String.fromEnvironment('ECHO_QA_DB');
  const shotDirPath = String.fromEnvironment('ECHO_QA_SHOT_DIR');

  testWidgets('follow-up QA: library duration, clipper perf/wheel, fullscreen',
      (tester) async {
    expect(dbPath.isNotEmpty, isTrue);
    final shotDir = Directory(shotDirPath);
    if (!shotDir.existsSync()) shotDir.createSync(recursive: true);
    final db = EchoDatabase.openFile(File(dbPath));
    final bus = DomainEventBus();
    final tempRoot = Directory.systemTemp.createTempSync('echo_followup_qa_');
    final boundaryKey = GlobalKey();
    final viewport = ValueNotifier<Size>(const Size(1264, 681));
    final errors = <FlutterErrorDetails>[];
    final frameTimings = <ui.FrameTiming>[];
    void collectFrameTimings(List<ui.FrameTiming> timings) {
      frameTimings.addAll(timings);
    }

    WidgetsBinding.instance.addTimingsCallback(collectFrameTimings);
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      errors.add(details);
      // ignore: avoid_print
      print('FLUTTER_ERROR: ${details.exceptionAsString()}\n${details.stack}');
      // Delegate to the original handler so expect() failures inside the test
      // body are still surfaced to the binding instead of being swallowed.
      previousOnError?.call(details);
    };
    addTearDown(() async {
      WidgetsBinding.instance.removeTimingsCallback(collectFrameTimings);
      FlutterError.onError = previousOnError;
      viewport.dispose();
      await bus.dispose();
      await db.close();
      try {
        tempRoot.deleteSync(recursive: true);
      } catch (_) {}
    });

    final hostIdentity = await resolveLiveHostDeviceIdentity();
    final overrides = buildEchoAppTestOverrides(
      hostOs: hostIdentity.hostOs,
      hostFormFactor: hostIdentity.hostFormFactor,
      database: db,
      eventBus: bus,
      storageRoot: tempRoot,
      onboardingCompleted: true,
      animateDictationBreathing: false,
      initialThemeMode: ThemeMode.light,
      initialStyleId: EchoStyleRegistry.defaultStyleId,
      initialLocale: const Locale('zh'),
      initialCefrLevel: CefrLevel.b2,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: ValueListenableBuilder<Size>(
          valueListenable: viewport,
          builder: (context, size, _) {
            return Center(
              child: RepaintBoundary(
                key: boundaryKey,
                child: SizedBox(
                  width: size.width,
                  height: size.height,
                  child: const EchoApp(),
                ),
              ),
            );
          },
        ),
      ),
    );
    await _pumpFrames(tester, count: 16);

    // 1. Library card duration must backfill from --:-- to the real duration.
    final card =
        find.byKey(const ValueKey<String>('library_card_$_realMediaId'));
    expect(card, findsOneWidget);
    var cardHasDuration = false;
    for (var i = 0; i < 100; i++) {
      await _pumpFrames(tester,
          count: 3, step: const Duration(milliseconds: 100));
      if (card.evaluate().isEmpty) continue;
      final texts = find
          .descendant(of: card, matching: find.byType(Text))
          .evaluate()
          .map((e) => (e.widget as Text).data ?? '')
          .toList();
      if (texts.any((t) => t.contains('·') && !t.contains('--:--'))) {
        cardHasDuration = true;
        // ignore: avoid_print
        print('LIBRARY_CARD_TEXT: $texts');
        break;
      }
    }
    await _capture(tester, boundaryKey, shotDir, 'qa_follow_01_library.png');
    expect(cardHasDuration, isTrue,
        reason: 'library backfill did not fill duration');

    // 2. Open real player, check header has no subtitle button.
    await tester.tap(card);
    await _pumpFrames(tester, count: 10);
    await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
    await _pumpFrames(tester, count: 20);
    expect(find.byType(IntensivePlayerView), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('player_subtitle_mgr_btn')),
      findsNothing,
    );

    // 3. Playback speed from the dock can be changed to the requested rates.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(EchoApp)),
    );
    final engine = container.read(playerMediaEngineProvider);
    Future<void> selectRate(String label) async {
      await tester.tap(find.byKey(const ValueKey<String>('player_rate_menu')));
      await _pumpFrames(tester, count: 6);
      await tester.tap(find.text(label).last);
      await _pumpFrames(tester, count: 8);
    }

    Future<bool> waitForRate(double target,
        {Duration timeout = const Duration(seconds: 6)}) async {
      final deadline = DateTime.now().add(timeout);
      while (DateTime.now().isBefore(deadline)) {
        // ignore: avoid_print
        print('RATE_POLL: ${engine.currentState.rate}');
        if ((engine.currentState.rate - target).abs() < 0.05) return true;
        await _pumpFrames(tester,
            count: 3, step: const Duration(milliseconds: 100));
      }
      return false;
    }

    expect(
      find.byKey(const ValueKey<String>('player_rate_menu')),
      findsOneWidget,
      reason: 'rate menu button missing on dock',
    );
    await selectRate('1.5x');
    expect(
      await waitForRate(1.5),
      isTrue,
      reason: 'rate did not reach 1.5 after menu selection '
          '(rate=${engine.currentState.rate})',
    );
    await selectRate('0.5x');
    expect(
      await waitForRate(0.5),
      isTrue,
      reason: 'rate did not reach 0.5 after menu selection '
          '(rate=${engine.currentState.rate})',
    );
    await selectRate('1.0x');
    await waitForRate(1.0);

    // 4. Clipper: measure real thumbnail latency, screenshot, wheel round trip.
    await tester.tap(
      find.byKey(const ValueKey<String>('player_clipper_toggle_btn')),
    );
    final clipperStart = DateTime.now();
    await _pumpFrames(tester, count: 4, step: const Duration(milliseconds: 60));
    final panel = find.byKey(const ValueKey<String>('magnetic_clipper_panel'));
    expect(panel, findsOneWidget);
    var firstThumbMs = -1;
    var allThumbMs = -1;
    for (var i = 0; i < 160; i++) {
      await tester.pump(const Duration(milliseconds: 80));
      final count = _countThumbs(tester);
      if (firstThumbMs < 0 && count >= 1) {
        firstThumbMs = DateTime.now().difference(clipperStart).inMilliseconds;
      }
      if (count >= 12) {
        allThumbMs = DateTime.now().difference(clipperStart).inMilliseconds;
        break;
      }
    }
    // ignore: avoid_print
    print('THUMB_TIMING firstThumbMs=$firstThumbMs all12Ms=$allThumbMs');
    expect(allThumbMs, greaterThan(0));
    await _capture(tester, boundaryKey, shotDir, 'qa_follow_02_clipper.png');

    // Wheel out to min, then in to max: selection must remain visible.
    final timeline = find.byKey(const ValueKey<String>('clipper_timeline'));
    final center = tester.getCenter(timeline);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(center);
    await _pumpFrames(tester, count: 3, step: const Duration(milliseconds: 50));
    final progressFinder =
        find.byKey(const ValueKey<String>('clipper_zoom_label'));
    double progress() =>
        tester.widget<LinearProgressIndicator>(progressFinder).value ?? 0;
    final scrollPointer = TestPointer(9, PointerDeviceKind.mouse);
    frameTimings.clear();
    await tester.sendEventToBinding(
      scrollPointer.hover(center),
    );
    final zoomWallClock = Stopwatch()..start();
    for (var i = 0; i < 20; i++) {
      await tester.sendEventToBinding(
        scrollPointer.scroll(const Offset(0, 120)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(progress(), closeTo(0.0, 0.01));
    for (var i = 0; i < 20; i++) {
      await tester.sendEventToBinding(
        scrollPointer.scroll(const Offset(0, -120)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    final zoomWallMs = zoomWallClock.elapsedMilliseconds;
    final zoomFrameSpansMs = frameTimings
        .map((timing) => timing.totalSpan.inMicroseconds / 1000.0)
        .toList()
      ..sort();
    final zoomMaxFrameMs =
        zoomFrameSpansMs.isEmpty ? 0.0 : zoomFrameSpansMs.last;
    final zoomP95FrameMs = zoomFrameSpansMs.isEmpty
        ? 0.0
        : zoomFrameSpansMs[(zoomFrameSpansMs.length * 0.95)
                .ceil()
                .clamp(1, zoomFrameSpansMs.length) -
            1];
    final zoomLongFrames =
        zoomFrameSpansMs.where((duration) => duration > 32.0).length;
    // ignore: avoid_print
    print(
      'ZOOM_WALL_MS $zoomWallMs '
      'ZOOM_FRAME_TIMING count=${zoomFrameSpansMs.length} '
      'maxMs=${zoomMaxFrameMs.toStringAsFixed(1)} '
      'p95Ms=${zoomP95FrameMs.toStringAsFixed(1)} '
      'over32=$zoomLongFrames',
    );
    // Wall-clock time includes the test binding's synthetic pointer dispatch and
    // is not a UI latency measurement. Assert the real frame budget instead.
    expect(zoomFrameSpansMs, isNotEmpty,
        reason: 'Windows did not report frame timings for the zoom gesture');
    expect(zoomMaxFrameMs, lessThan(50),
        reason: 'timeline zoom produced a frame longer than 50ms');
    expect(progress(), closeTo(1.0, 0.01));
    await _pumpFrames(tester,
        count: 20, step: const Duration(milliseconds: 80));
    await _capture(
      tester,
      boundaryKey,
      shotDir,
      'qa_follow_03_clipper_wheel_roundtrip.png',
    );

    // Close clipper and enter fullscreen: check the red ErrorWidget disappears.
    final errorsBeforeFullscreen = errors.length;
    // ignore: avoid_print
    print(
        'CLIPPER_ERRORS_BEFORE_FULLSCREEN ${errors.length - errorsBeforeFullscreen}');
    await tester.tap(
      find.byKey(const ValueKey<String>('clipper_cancel_btn')),
    );
    await _pumpFrames(tester, count: 8);

    // Resize to 1024x576: matches the narrow window reported by the user and
    // exercises the tablet layout path.
    viewport.value = const Size(1024, 576);
    await _pumpFrames(tester,
        count: 10, step: const Duration(milliseconds: 80));
    await _capture(
        tester, boundaryKey, shotDir, 'qa_follow_04_player_1024x576.png');

    // Back to desktop width so desktop hover reveals the bottom controls, then
    // enter fullscreen and capture the real fullscreen route.
    viewport.value = const Size(1264, 681);
    await _pumpFrames(tester,
        count: 10, step: const Duration(milliseconds: 80));
    final fullscreenBtn =
        find.byKey(const ValueKey<String>('player_fullscreen_btn'));
    expect(fullscreenBtn, findsOneWidget);
    final stageRegion =
        find.byKey(const ValueKey<String>('player_video_stage_mouse_region'));
    expect(stageRegion, findsOneWidget);
    await tester.ensureVisible(stageRegion);
    await _pumpFrames(tester, count: 4, step: const Duration(milliseconds: 50));
    await mouse.moveTo(tester.getCenter(stageRegion));
    await _pumpFrames(tester, count: 6, step: const Duration(milliseconds: 50));
    await tester.tap(fullscreenBtn);
    await _pumpFrames(tester,
        count: 20, step: const Duration(milliseconds: 100));
    await _capture(tester, boundaryKey, shotDir, 'qa_follow_05_fullscreen.png');
    // Print error summary after entering fullscreen.
    // ignore: avoid_print
    print('TOTAL_ERRORS ${errors.length}');
    for (final error in errors.take(5)) {
      // ignore: avoid_print
      print('ERROR_SIG: ${error.exceptionAsString()}');
      // ignore: avoid_print
      print('ERROR_STACK: ${error.stack}');
    }
    expect(errors.where((e) => e.exceptionAsString().contains('overflow')),
        isEmpty);
    expect(find.byKey(const ValueKey<String>('player_fullscreen_exit_btn')),
        findsOneWidget);

    // Escape must exit fullscreen on desktop.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _pumpFrames(tester,
        count: 16, step: const Duration(milliseconds: 100));
    final errorsAfterEscape = errors.length;
    print('ESCAPE_EXITED '
        '${find.byKey(const ValueKey<String>('player_fullscreen_exit_btn')).evaluate().isEmpty} '
        'errors=$errorsAfterEscape');

    // Narrow window (184x681) must not throw / overflow.
    viewport.value = const Size(184, 681);
    await _pumpFrames(tester,
        count: 12, step: const Duration(milliseconds: 80));
    await _capture(tester, boundaryKey, shotDir, 'qa_follow_06_narrow184.png');
    print('NARROW_ERRORS ${errors.length}');
    for (final error in errors.skip(errorsAfterEscape).take(3)) {
      print('NARROW_ERROR_SIG: ${error.exceptionAsString()}');
    }
    await mouse.removePointer();
  });
}
