import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

/// Simulates real libmpv asynchronous seek latency where position updates
/// arrive late and can be emitted out-of-order during rapid handle reversals.
final class _DelayedSeekMediaEngine implements IMediaEngine {
  _DelayedSeekMediaEngine({
    required Duration duration,
    required Duration initialPosition,
  }) : _state = MediaPlaybackState(
          duration: duration,
          position: initialPosition,
          isPlaying: false,
        );

  final StreamController<MediaPlaybackState> _stateController =
      StreamController<MediaPlaybackState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final List<({Duration target, Completer<void> done})> pendingSeeks =
      <({Duration target, Completer<void> done})>[];
  Result<void, EchoError>? nextSeekResult;

  MediaPlaybackState _state;

  void emitStalePosition(Duration pos) {
    _state = _state.copyWith(position: pos);
    _positionController.add(pos);
    _stateController.add(_state);
  }

  void completeSeekAt(int index) {
    final entry = pendingSeeks[index];
    if (!entry.done.isCompleted) {
      _state = _state.copyWith(position: entry.target);
      _positionController.add(entry.target);
      _stateController.add(_state);
      entry.done.complete();
    }
  }

  @override
  MediaPlaybackState get currentState => _state;

  @override
  Stream<MediaPlaybackState> get stateStream => _stateController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Future<Result<void, EchoError>> open(
    String uri, {
    Duration initialPosition = Duration.zero,
    Map<String, String>? httpHeaders,
  }) async {
    _state = _state.copyWith(
      sourceUri: uri,
      position: initialPosition,
      isPlaying: false,
    );
    _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> play() async {
    _state = _state.copyWith(isPlaying: true);
    _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> pause() async {
    _state = _state.copyWith(isPlaying: false);
    _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> seek(Duration position) async {
    final overrideResult = nextSeekResult;
    if (overrideResult != null) {
      return overrideResult;
    }
    final done = Completer<void>();
    pendingSeeks.add((target: position, done: done));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> setRate(double rate) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> selectAudioTrack(String trackId) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> clearAbLoop() async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<CapturedFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) async =>
      const Err<CapturedFrame, EchoError>(
        EchoError(code: EchoErrorCode.unknown, message: 'not needed'),
      );

  @override
  Future<void> dispose() async {
    if (!_stateController.isClosed) {
      await _stateController.close();
    }
    if (!_positionController.isClosed) {
      await _positionController.close();
    }
  }
}

Future<List<int>> _findPlayheadXs(
  WidgetTester tester,
  GlobalKey boundaryKey, {
  required Color whiteColor,
  required int sampleYStart,
  required int sampleYEnd,
  String? dumpPngPath,
}) async {
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final result = await tester.runAsync<List<int>>(() async {
    final img = await boundary.toImage(pixelRatio: 1.0);
    if (dumpPngPath != null) {
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      if (png != null) {
        File(dumpPngPath).writeAsBytesSync(png.buffer.asUint8List());
      }
    }
    final rgba = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final bytes = rgba.buffer.asUint8List();
    final w = img.width;
    final h = img.height;
    final targetR = (whiteColor.r * 255).round();
    final targetG = (whiteColor.g * 255).round();
    final targetB = (whiteColor.b * 255).round();

    final yStart = sampleYStart.clamp(0, h - 1);
    final yEnd = sampleYEnd.clamp(yStart + 1, h);
    final hits = <int>[];
    for (var x = 0; x < w; x++) {
      var colMatches = 0;
      for (var y = yStart; y < yEnd; y++) {
        final off = (y * w + x) * 4;
        final r = bytes[off];
        final g = bytes[off + 1];
        final b = bytes[off + 2];
        if ((r - targetR).abs() <= 18 &&
            (g - targetG).abs() <= 18 &&
            (b - targetB).abs() <= 18) {
          colMatches++;
        }
      }
      if (colMatches >= ((yEnd - yStart) * 0.70).floor()) {
        hits.add(x);
      }
    }
    img.dispose();
    return hits;
  });
  return result ?? const <int>[];
}

void main() {
  testWidgets(
    '#341 rapid left/right handle reversals keep white playhead synced with active handle and inside selection across zoom levels & stale async seeks',
    (tester) async {
      final engine = _DelayedSeekMediaEngine(
        duration: const Duration(milliseconds: 240000),
        initialPosition: const Duration(milliseconds: 120000),
      );
      addTearDown(engine.dispose);
      final bus = DomainEventBus();
      addTearDown(bus.dispose);

      const request = PlayerLaunchRequest(
        mediaId: 'm-341',
        title: 'Issue 341 Clip Sync',
        sourceScheme: 'local',
        sourceUri: '/virtual/ep.mp4',
        initialPositionMs: 120000,
        cues: <PlayerCueItem>[
          PlayerCueItem(
            index: 0,
            startMs: 112000,
            endMs: 118000,
            text: 'Previous cue',
          ),
          PlayerCueItem(
            index: 1,
            startMs: 120000,
            endMs: 128000,
            text: 'Active cue non-zero start',
          ),
          PlayerCueItem(
            index: 2,
            startMs: 131000,
            endMs: 137000,
            text: 'Next cue snap target',
          ),
        ],
      );

      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.dark);
      final boundaryKey = GlobalKey();
      final dumpDir = Platform.environment['ECHO_341_DUMP_DIR'];
      if (dumpDir != null && dumpDir.isNotEmpty) {
        Directory(dumpDir).createSync(recursive: true);
      }

      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            ...requiredFakePlayerPortOverrides(),
            playerMediaEngineProvider.overrideWithValue(engine),
            playerEventBusProvider.overrideWithValue(bus),
            playerActiveLibraryIdProvider
                .overrideWith((_) => StudyLibraryId.en),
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
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.portrait,
            ),
            child: MaterialApp(
              theme: buildEchoTheme(tokens, Brightness.dark),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    final provider = intensivePlayerControllerProvider(request);
                    final controller = ref.read(provider.notifier);
                    ref.watch(provider.select((s) => s.playback.duration));
                    return Column(
                      children: <Widget>[
                        RepaintBoundary(
                          key: boundaryKey,
                          child: MagneticClipperPanel(
                            request: request,
                            activeCue: request.cues[1],
                            totalDurationMs: 240000,
                            onClose: () {},
                            onClipRangeChanged: controller.updateClipSelection,
                            onPreviewSeek: (posMs) {
                              unawaited(controller.previewClipSeek(posMs));
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Ensure controller clipper state is expanded so previewClipSeek runs.
      final timelineFinder = find.byKey(const ValueKey<String>('clipper_timeline'));
      final timelineRect = tester.getRect(timelineFinder);
      final startHandleFinder =
          find.byKey(const ValueKey<String>('clipper_start_handle'));
      final endHandleFinder =
          find.byKey(const ValueKey<String>('clipper_end_handle'));

      double handleCenterX(Finder f) =>
          tester.getCenter(f).dx - timelineRect.left;

      // Capture timeline pixels relative to the RepaintBoundary wrapping
      // MagneticClipperPanel: extract crop offsets.
      final boundaryRect = tester.getRect(
        find.byWidgetPredicate((w) => w.key == boundaryKey),
      );
      final timelineOffsetInBoundary = timelineRect.left - boundaryRect.left;
      final timelineTopInBoundary = timelineRect.top - boundaryRect.top;
      final cueStripYStart = (timelineTopInBoundary + 74).round();
      final cueStripYEnd = (timelineTopInBoundary + 104).round();

      Future<void> verifyNoStrayPlayhead({
        required String label,
        required double activeHandleX,
        double handleHalfWidthPx = 8.0,
        bool dump = false,
      }) async {
        final hits = await _findPlayheadXs(
          tester,
          boundaryKey,
          whiteColor: tokens.mediaOverlayForeground,
          sampleYStart: cueStripYStart,
          sampleYEnd: cueStripYEnd,
          dumpPngPath: (dump && dumpDir != null && dumpDir.isNotEmpty)
              ? '$dumpDir/$label.png'
              : null,
        );
        final stray = hits
            .map((x) => x - timelineOffsetInBoundary)
            .where((tx) => (tx - activeHandleX).abs() > handleHalfWidthPx)
            .toList(growable: false);
        expect(
          stray,
          isEmpty,
          reason:
              '$label: stray white playhead vertical line detected outside '
              'active handle x=${activeHandleX.toStringAsFixed(1)} '
              '(strayXs=$stray, allHits=$hits)',
        );
      }

      // Frame 0: initial resting playhead at startMs (120000ms).
      final initialStartX = handleCenterX(startHandleFinder);
      await verifyNoStrayPlayhead(
        label: 'f0_initial',
        activeHandleX: initialStartX,
        dump: true,
      );

      // 1. Rapid RIGHT handle drag: right -> reverse left -> right (with stale
      // async positions injected mid-drag simulating libmpv lag/reordering!).
      final endDown = tester.getCenter(endHandleFinder);
      final gEnd = await tester.startGesture(endDown);
      await gEnd.moveBy(const Offset(55, 0));
      await tester.pump();
      // Inject stale OLD position outside selection while dragging!
      engine.emitStalePosition(const Duration(milliseconds: 115000));
      await tester.pump();
      await verifyNoStrayPlayhead(
        label: 'f1_right_fwd',
        activeHandleX: handleCenterX(endHandleFinder),
        dump: true,
      );

      await gEnd.moveBy(const Offset(-75, 0));
      await tester.pump();
      // Inject stale OVERSHOOT position from previous forward drag!
      engine.emitStalePosition(const Duration(milliseconds: 136000));
      await tester.pump();
      await verifyNoStrayPlayhead(
        label: 'f2_right_rev',
        activeHandleX: handleCenterX(endHandleFinder),
        dump: true,
      );

      await gEnd.moveBy(const Offset(42, 0));
      await tester.pump();
      await verifyNoStrayPlayhead(
        label: 'f3_right_fwd2',
        activeHandleX: handleCenterX(endHandleFinder),
        dump: true,
      );
      await gEnd.up();
      await tester.pump();

      // Immediately after release (before async seek completes): playhead
      // stays aligned with selection startMs instead of lingering at stale right edge.
      await verifyNoStrayPlayhead(
        label: 'f4_after_right_up',
        activeHandleX: handleCenterX(startHandleFinder),
        dump: true,
      );

      // 2. Rapid LEFT handle drag: left -> reverse right -> left.
      final startDown = tester.getCenter(startHandleFinder);
      final gStart = await tester.startGesture(startDown);
      await gStart.moveBy(const Offset(-48, 0));
      await tester.pump();
      engine.emitStalePosition(const Duration(milliseconds: 145000));
      await tester.pump();
      await verifyNoStrayPlayhead(
        label: 'f5_left_back',
        activeHandleX: handleCenterX(startHandleFinder),
        dump: true,
      );

      await gStart.moveBy(const Offset(62, 0));
      await tester.pump();
      engine.emitStalePosition(const Duration(milliseconds: 109000));
      await tester.pump();
      await verifyNoStrayPlayhead(
        label: 'f6_left_fwd',
        activeHandleX: handleCenterX(startHandleFinder),
        dump: true,
      );
      await gStart.up();
      await tester.pump();
      await verifyNoStrayPlayhead(
        label: 'f7_after_left_up',
        activeHandleX: handleCenterX(startHandleFinder),
        dump: true,
      );

      // 3. Zoom in and verify left/right drag stay synced at higher zoom.
      await tester.tap(find.byTooltip('放大时间轴'));
      await tester.pumpAndSettle();
      final gEndZoom = await tester.startGesture(tester.getCenter(endHandleFinder));
      await gEndZoom.moveBy(const Offset(40, 0));
      await tester.pump();
      engine.emitStalePosition(const Duration(milliseconds: 112000));
      await tester.pump();
      await verifyNoStrayPlayhead(
        label: 'f8_zoom_right',
        activeHandleX: handleCenterX(endHandleFinder),
        dump: true,
      );
      await gEndZoom.up();
      await tester.pump();

      // 4. When normal playback resumes, legitimate white playhead MUST still
      // render visibly and track live playback.position!
      final settleContainer = ProviderScope.containerOf(
        tester.element(timelineFinder),
      );
      final settledRange = settleContainer.read(
        intensivePlayerControllerProvider(request),
      );
      await tester.pump(const Duration(milliseconds: 700));
      final liveMidMs = settledRange.clipStartMs != null &&
              settledRange.clipEndMs != null
          ? ((settledRange.clipStartMs! + settledRange.clipEndMs!) ~/ 2)
          : 124500;
      await engine.play();
      engine.emitStalePosition(Duration(milliseconds: liveMidMs));
      await tester.pump();
      await tester.pump();
      final settledHits = await _findPlayheadXs(
        tester,
        boundaryKey,
        whiteColor: tokens.mediaOverlayForeground,
        sampleYStart: cueStripYStart,
        sampleYEnd: cueStripYEnd,
        dumpPngPath: (dumpDir != null && dumpDir.isNotEmpty)
            ? '$dumpDir/f9_settled_playback.png'
            : null,
      );
      expect(
        settledHits,
        isNotEmpty,
        reason: 'Normal playback white playhead must remain visible after drag settles',
      );
      final settledX = settledHits.reduce((a, b) => a + b) / settledHits.length -
          timelineOffsetInBoundary;
      final startAfterZoomX = handleCenterX(startHandleFinder);
      final endAfterZoomX = handleCenterX(endHandleFinder);
      expect(settledX, greaterThan(startAfterZoomX + 5));
      expect(settledX, lessThan(endAfterZoomX - 5));
    },
  );

  test(
    '#341 negative control: pixel scanner detects stray white vertical line',
    () async {
      const w = 200;
      const h = 40;
      final rgba = await _renderSyntheticVerticalLinesPng(
        width: w,
        height: h,
        xs: const <int>[40, 150],
      );
      final stray = rgba.where((x) => (x - 40).abs() > 8).toList();
      expect(stray, isNotEmpty);
      expect(stray.first, inInclusiveRange(149, 151));
    },
  );

  testWidgets(
    '#341 slow seek (>600ms) holds target edge, clears on play / new seek / media change, and releases at 2500ms cap',
    (tester) async {
      final engine = _DelayedSeekMediaEngine(
        duration: const Duration(milliseconds: 240000),
        initialPosition: const Duration(milliseconds: 115000), // outside [120000, 128000]
      );
      addTearDown(engine.dispose);
      final bus = DomainEventBus();
      addTearDown(bus.dispose);

      const reqA = PlayerLaunchRequest(
        mediaId: 'm-341-lifecycle',
        title: 'Issue 341 Lifecycle A',
        sourceScheme: 'local',
        sourceUri: '/virtual/a.mp4',
        initialPositionMs: 115000,
        cues: <PlayerCueItem>[
          PlayerCueItem(index: 0, startMs: 112000, endMs: 118000, text: 'Prev'),
          PlayerCueItem(index: 1, startMs: 120000, endMs: 128000, text: 'Active'),
          PlayerCueItem(index: 2, startMs: 131000, endMs: 137000, text: 'Next'),
        ],
      );
      const reqB = PlayerLaunchRequest(
        mediaId: 'm-341-lifecycle-b',
        title: 'Issue 341 Lifecycle B',
        sourceScheme: 'local',
        sourceUri: '/virtual/b.mp4',
        initialPositionMs: 115000,
        cues: <PlayerCueItem>[
          PlayerCueItem(index: 0, startMs: 112000, endMs: 118000, text: 'Prev B'),
          PlayerCueItem(index: 1, startMs: 120000, endMs: 128000, text: 'Active B'),
        ],
      );

      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.dark);
      final boundaryKey = GlobalKey();
      final activeReq = ValueNotifier<PlayerLaunchRequest>(reqA);
      addTearDown(activeReq.dispose);

      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            ...requiredFakePlayerPortOverrides(),
            playerMediaEngineProvider.overrideWithValue(engine),
            playerEventBusProvider.overrideWithValue(bus),
            playerActiveLibraryIdProvider.overrideWith((_) => StudyLibraryId.en),
            audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
            clipTimelineStrategyProvider.overrideWithValue(
              const MagneticClipTimelineStrategy(),
            ),
            frameThumbnailPortProvider.overrideWithValue(InMemoryFrameThumbnailPort()),
          ],
          child: EchoDeviceClassScope(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.windows,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
            child: MaterialApp(
              theme: buildEchoTheme(tokens, Brightness.dark),
              home: Scaffold(
                body: ValueListenableBuilder<PlayerLaunchRequest>(
                  valueListenable: activeReq,
                  builder: (context, req, _) => Consumer(
                    builder: (context, ref, _) {
                      final provider = intensivePlayerControllerProvider(req);
                      final controller = ref.read(provider.notifier);
                      ref.watch(provider.select((s) => s.playback.duration));
                      return RepaintBoundary(
                        key: boundaryKey,
                        child: MagneticClipperPanel(
                          request: req,
                          activeCue: req.cues[1],
                          totalDurationMs: 240000,
                          onClose: () {},
                          onClipRangeChanged: controller.updateClipSelection,
                          onPreviewSeekWithResult: controller.previewClipSeek,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final timelineFinder = find.byKey(const ValueKey<String>('clipper_timeline'));
      // Mark clipper expanded on the controller so previewClipSeek dispatches
      // directly to engine.seek (matching real production IntensivePlayerView).
      ProviderScope.containerOf(tester.element(timelineFinder))
          .read(intensivePlayerControllerProvider(reqA).notifier)
          .toggleClipperExpanded();
      await tester.pump();
      final timelineRect = tester.getRect(timelineFinder);
      final startFinder = find.byKey(const ValueKey<String>('clipper_start_handle'));
      final endFinder = find.byKey(const ValueKey<String>('clipper_end_handle'));
      final boundaryRect = tester.getRect(
        find.byWidgetPredicate((w) => w.key == boundaryKey),
      );
      final txOff = timelineRect.left - boundaryRect.left;
      final tyOff = timelineRect.top - boundaryRect.top;
      final cueY0 = (tyOff + 74).round();
      final cueY1 = (tyOff + 104).round();

      double cx(Finder f) => tester.getCenter(f).dx - timelineRect.left;

      Future<List<double>> scanWhiteTxs() async {
        final hits = await _findPlayheadXs(
          tester,
          boundaryKey,
          whiteColor: tokens.mediaOverlayForeground,
          sampleYStart: cueY0,
          sampleYEnd: cueY1,
        );
        return hits.map((x) => x - txOff).toList(growable: false);
      }

      Future<void> dragRightAndRelease() async {
        final gEnd = await tester.startGesture(tester.getCenter(endFinder));
        for (var i = 0; i < 6; i++) {
          await gEnd.moveBy(const Offset(5, 0));
          await tester.pump();
        }
        await gEnd.up();
        await tester.pump();
      }

      Future<void> dragLeftAndRelease() async {
        final gStart = await tester.startGesture(tester.getCenter(startFinder));
        for (var i = 0; i < 5; i++) {
          await gStart.moveBy(const Offset(-4, 0));
          await tester.pump();
        }
        await gStart.up();
        await tester.pump();
      }

      // Case A: slow seek (>600ms) while paused -> MUST NOT teleport outside selection at 900ms.
      await dragRightAndRelease();
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pump();
      var sX = cx(startFinder);
      var eX = cx(endFinder);
      var whites = await scanWhiteTxs();
      expect(
        whites.where((tx) => tx < sX - 8 || tx > eX + 8),
        isEmpty,
        reason: 'Slow seek at 900ms must not teleport playhead outside [$sX, $eX]: $whites',
      );

      // Case B: seek never completes past bounded 2500ms hard cap -> MUST release (no permanent fake playhead).
      await tester.pump(const Duration(milliseconds: 1700));
      await tester.pump();
      whites = await scanWhiteTxs();
      expect(
        whites.where((tx) => tx < sX - 8),
        isNotEmpty,
        reason: 'After 2500ms cap with failed/dropped seek, real live position must be shown',
      );

      // Case C: starting playback clears preview IMMEDIATELY even while live position is still outside selection.
      await dragLeftAndRelease();
      await engine.play();
      await tester.pump();
      await tester.pump();
      sX = cx(startFinder);
      whites = await scanWhiteTxs();
      expect(
        whites.where((tx) => tx < sX - 8),
        isNotEmpty,
        reason: 'isPlaying=true must clear drag preview immediately even if live position is outside',
      );
      await engine.pause();
      await tester.pump();

      // Case D (RED on f4d916a): late out-of-order position from an earlier
      // drag seek (OUTSIDE selection, != releaseLive) MUST NOT clear preview protection.
      await dragRightAndRelease();
      engine.emitStalePosition(const Duration(milliseconds: 110000));
      await tester.pump();
      await tester.pump();
      sX = cx(startFinder);
      eX = cx(endFinder);
      whites = await scanWhiteTxs();
      expect(
        whites.where((tx) => tx < sX - 8 || tx > eX + 8),
        isEmpty,
        reason:
            'Late out-of-order stale position (110000ms, outside [$sX, $eX]) '
            'must NOT clear active preview protection: $whites',
      );

      // Case G (PR #364 P2): an intermediate position inside the selection but
      // away from startMs MUST NOT clear preview protection while the final
      // release seek to startMs is still pending.
      await dragRightAndRelease();
      // An intermediate position inside the selection (124500ms), far from startMs.
      engine.emitStalePosition(const Duration(milliseconds: 124500));
      await tester.pump();
      await tester.pump();
      // A subsequent stale position outside the selection MUST still be masked.
      engine.emitStalePosition(const Duration(milliseconds: 110000));
      await tester.pump();
      await tester.pump();
      sX = cx(startFinder);
      eX = cx(endFinder);
      whites = await scanWhiteTxs();
      expect(
        whites.where((tx) => tx < sX - 8 || tx > eX + 8),
        isEmpty,
        reason:
            'Intermediate in-selection position must not drop preview protection '
            'before release seek reaches startMs: $whites',
      );
      // Once the engine actually settles near startMs, protection clears.
      engine.emitStalePosition(const Duration(milliseconds: 120050));
      await tester.pump();
      await tester.pump();

      // Case F: real non-cancelled seek failure clears preview immediately (no fake playhead).
      engine.emitStalePosition(const Duration(milliseconds: 115000));
      await tester.pump();
      await dragRightAndRelease();
      engine.nextSeekResult = const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.unknown, message: 'simulated seek failure'),
      );
      await dragLeftAndRelease();
      engine.nextSeekResult = null;
      await tester.pump();
      await tester.pump();
      sX = cx(startFinder);
      whites = await scanWhiteTxs();
      expect(
        whites.where((tx) => tx < sX - 8),
        isNotEmpty,
        reason: 'Real seek Err must immediately release preview and show live position',
      );

      // Case E: media change clears pending drag preview cleanly.
      await dragRightAndRelease();
      activeReq.value = reqB;
      await tester.pumpAndSettle();
      sX = cx(startFinder);
      whites = await scanWhiteTxs();
      expect(
        whites.where((tx) => tx < sX - 8),
        isNotEmpty,
        reason: 'Media change must clear prior media drag preview',
      );
    },
  );
}

Future<List<int>> _renderSyntheticVerticalLinesPng({
  required int width,
  required int height,
  required List<int> xs,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF000000),
  );
  final linePaint = ui.Paint()
    ..color = const ui.Color(0xFFFFFFFF)
    ..strokeWidth = 2.0;
  for (final x in xs) {
    canvas.drawLine(
      ui.Offset(x.toDouble(), 0),
      ui.Offset(x.toDouble(), height.toDouble()),
      linePaint,
    );
  }
  final picture = recorder.endRecording();
  final img = await picture.toImage(width, height);
  final rgba = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final bytes = rgba.buffer.asUint8List();
  final hits = <int>[];
  for (var x = 0; x < width; x++) {
    var matched = 0;
    for (var y = 0; y < height; y++) {
      final off = (y * width + x) * 4;
      if (bytes[off] > 235 && bytes[off + 1] > 235 && bytes[off + 2] > 235) {
        matched++;
      }
    }
    if (matched >= (height * 0.70).floor()) {
      hits.add(x);
    }
  }
  img.dispose();
  picture.dispose();
  return hits;
}
