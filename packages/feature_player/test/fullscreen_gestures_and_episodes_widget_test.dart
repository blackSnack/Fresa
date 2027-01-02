import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

final class _CountingSeekMediaEngine implements IMediaEngine {
  _CountingSeekMediaEngine(this.inner);

  final FakeMediaEngine inner;
  final List<Duration> seekCalls = <Duration>[];
  final List<double> rateCalls = <double>[];

  @override
  MediaPlaybackState get currentState => inner.currentState;

  @override
  Stream<MediaPlaybackState> get stateStream => inner.stateStream;

  @override
  Stream<Duration> get positionStream => inner.positionStream;

  @override
  Future<Result<void, EchoError>> open(
    String uri, {
    Duration initialPosition = Duration.zero,
    Map<String, String>? httpHeaders,
  }) =>
      inner.open(
        uri,
        initialPosition: initialPosition,
        httpHeaders: httpHeaders,
      );

  @override
  Future<Result<void, EchoError>> play() => inner.play();

  @override
  Future<Result<void, EchoError>> pause() => inner.pause();

  @override
  Future<Result<void, EchoError>> seek(Duration position) {
    seekCalls.add(position);
    return inner.seek(position);
  }

  @override
  Future<Result<void, EchoError>> setRate(double rate) {
    rateCalls.add(rate);
    return inner.setRate(rate);
  }

  @override
  Future<Result<void, EchoError>> selectAudioTrack(String trackId) =>
      inner.selectAudioTrack(trackId);

  @override
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end) =>
      inner.setAbLoop(start, end);

  @override
  Future<Result<void, EchoError>> clearAbLoop() => inner.clearAbLoop();

  @override
  Future<Result<CapturedFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) =>
      inner.captureCurrentFrame(maxWidth: maxWidth);

  @override
  Future<void> dispose() => inner.dispose();
}

void main() {
  late FakeMediaEngine baseEngine;
  late _CountingSeekMediaEngine engine;
  late InMemoryDeviceMediaControlFake mediaControl;

  const sampleEpisodes = <PlayerEpisodeSummary>[
    PlayerEpisodeSummary(
      id: 'ep-1',
      episodeOrder: 1,
      title: 'Ep1 · Pilot',
      durationMs: 1200000,
      lastPositionMs: 1180000, // 98% completed
      sourceLabel: '本地',
    ),
    PlayerEpisodeSummary(
      id: 'ep-2',
      episodeOrder: 2,
      title: 'Ep2 · The Sonogram',
      durationMs: 1200000,
      lastPositionMs: 360000, // 30%
      sourceLabel: '本地',
    ),
    PlayerEpisodeSummary(
      id: 'ep-3',
      episodeOrder: 3,
      title: 'Ep3 · The Thumb',
      durationMs: 1200000,
      lastPositionMs: 0,
      sourceLabel: 'SMB',
      isOffline: true,
    ),
    PlayerEpisodeSummary(
      id: 'ep-10',
      episodeOrder: 10,
      title: 'Ep10 · The Monkey',
      durationMs: 1200000,
      lastPositionMs: 0,
      sourceLabel: 'WebDAV',
    ),
  ];

  const sampleCues = <PlayerCueItem>[
    PlayerCueItem(
      index: 0,
      startMs: 0,
      endMs: 60000,
      text: 'Short cue.',
      translation: '短句。',
    ),
    PlayerCueItem(
      index: 1,
      startMs: 60001,
      endMs: 150000,
      text:
          'Actually, I thought the acoustics in this hall were extraordinarily remarkable and unforgettable.',
      translation: '其实我觉得这个大厅的声学效果非常出色且令人难忘。',
    ),
    PlayerCueItem(
      index: 2,
      startMs: 150001,
      endMs: 300000,
      text: 'Hello cartographer world.',
      translation: '你好制图师世界。',
    ),
  ];

  PlayerLaunchRequest makeSeriesRequest({
    String mediaId = 'ep-2',
    int initialPositionMs = 120000,
    List<PlayerEpisodeSummary> episodes = sampleEpisodes,
    String? containerId = 'series-1',
    List<PlayerCueItem> cues = sampleCues,
  }) {
    return PlayerLaunchRequest(
      mediaId: mediaId,
      title: 'Friends S01E02 · The Sonogram',
      sourceScheme: 'asset',
      sourceUri: 'assets/demo/demo_sprite_fright.mp4',
      initialPositionMs: initialPositionMs,
      primaryLanguageCode: 'en',
      containerId: containerId,
      seriesTitle: 'Friends · Season 1',
      seriesEpisodes: episodes,
      cues: cues,
    );
  }

  setUp(() {
    baseEngine = FakeMediaEngine(duration: const Duration(seconds: 1200));
    engine = _CountingSeekMediaEngine(baseEngine);
    mediaControl = InMemoryDeviceMediaControlFake(
      initialVolume: 0.50,
      initialBrightness: 0.60,
    );
  });

  tearDown(() async {
    await engine.dispose();
  });

  Widget buildFullscreen({
    required PlayerLaunchRequest request,
    required Size size,
    required DeviceClass deviceClass,
    bool desktop = false,
    EdgeInsets safePadding = EdgeInsets.zero,
    ValueChanged<String>? onSelectEpisode,
    List<Override> overrides = const <Override>[],
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: <Override>[
        ...requiredFakePlayerPortOverrides(),
        playerMediaEngineProvider.overrideWithValue(engine),
        audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
        playerDeviceMediaControlPortProvider.overrideWithValue(mediaControl),
        ...overrides,
      ],
      child: MediaQuery(
        data: MediaQueryData(
          size: size,
          padding: safePadding,
          viewPadding: safePadding,
        ),
        child: EchoDeviceClassScope(
          deviceClass: deviceClass,
          child: MaterialApp(
            theme: buildEchoTheme(tokens, Brightness.light),
            home: FullscreenPlayerOverlay(
              request: request,
              desktop: desktop,
              onExitFullscreen: () {},
              onSelectEpisode: onSelectEpisode,
            ),
          ),
        ),
      ),
    );
  }

  group('ADR-0011 Swipe-Seek Widget Acceptance (#354)', () {
    testWidgets(
      'touch horizontal swipe shows fixed 280px HUD with 0 seeks during drag, commits once on release, preserves paused state, and cancels on upward swipe',
      (tester) async {
        const size = Size(844, 390);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildFullscreen(
            request: makeSeriesRequest(initialPositionMs: 120000),
            size: size,
            safePadding: const EdgeInsets.only(left: 59, right: 59, bottom: 21),
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.landscape,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(engine.currentState.isPlaying, isFalse);
        engine.seekCalls.clear();

        // Touch drag right +96pt (+20s) from empty upper-middle canvas (above subtitle box)
        final touch = await tester.startGesture(
          const Offset(422, 120),
          kind: PointerDeviceKind.touch,
        );
        await touch.moveBy(const Offset(50, 0));
        await tester.pump();

        final hudFinder = find.byKey(const ValueKey<String>('fullscreen_seek_hud'));
        expect(hudFinder, findsOneWidget);
        final widthAtCue1 = tester.getSize(hudFinder).width;
        expect(widthAtCue1, 280.0);
        expect(engine.seekCalls, isEmpty); // 0 seeks during drag!

        // Drag further into another cue -> HUD width stays strictly 280px (zero jitter!)
        await touch.moveBy(const Offset(90, 0));
        await tester.pump();
        expect(tester.getSize(hudFinder).width, 280.0);
        expect(engine.seekCalls, isEmpty);

        // Release commits single seek and stays paused (preserves play/pause state)
        await touch.up();
        await tester.pumpAndSettle();
        expect(hudFinder, findsNothing);
        expect(engine.seekCalls.length, 1);
        expect(engine.seekCalls.single.inMilliseconds, greaterThan(120000));
        expect(engine.currentState.isPlaying, isFalse);

        // Second drag with upward swipe past -56pt -> cancels with 0 seek commits!
        engine.seekCalls.clear();
        final cancelTouch = await tester.startGesture(
          const Offset(422, 130),
          kind: PointerDeviceKind.touch,
        );
        await cancelTouch.moveBy(const Offset(96, 0));
        await tester.pump();
        await cancelTouch.moveBy(const Offset(0, -64));
        await tester.pump();
        expect(find.text('松手取消'), findsOneWidget);
        await cancelTouch.up();
        await tester.pumpAndSettle();
        expect(engine.seekCalls, isEmpty);
      },
    );

    testWidgets(
      'mouse drag does not trigger touch swipe-seek; edge guard protects left/right edges; portrait HUD is fixed 252px',
      (tester) async {
        const portraitSize = Size(390, 844);
        await tester.binding.setSurfaceSize(portraitSize);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildFullscreen(
            request: makeSeriesRequest(initialPositionMs: 120000),
            size: portraitSize,
            safePadding: const EdgeInsets.only(top: 59, bottom: 34),
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.portrait,
            ),
          ),
        );
        await tester.pumpAndSettle();
        engine.seekCalls.clear();

        // Mouse drag -> ignored (ADR-0005 PointerDeviceKind.touch only)
        final mouse = await tester.startGesture(
          const Offset(195, 360),
          kind: PointerDeviceKind.mouse,
        );
        await mouse.moveBy(const Offset(100, 0));
        await tester.pump();
        expect(
          find.byKey(const ValueKey<String>('fullscreen_seek_hud')),
          findsNothing,
        );
        await mouse.up();
        await tester.pumpAndSettle();
        expect(engine.seekCalls, isEmpty);

        // Edge guard hit at x=12 (< 24pt) -> ignored
        final edgeTouch = await tester.startGesture(
          const Offset(12, 360),
          kind: PointerDeviceKind.touch,
        );
        await edgeTouch.moveBy(const Offset(100, 0));
        await tester.pump();
        expect(
          find.byKey(const ValueKey<String>('fullscreen_seek_hud')),
          findsNothing,
        );
        await edgeTouch.up();
        await tester.pumpAndSettle();

        // Valid touch swipe in portrait -> HUD width locked at 252px
        final portTouch = await tester.startGesture(
          const Offset(195, 360),
          kind: PointerDeviceKind.touch,
        );
        await portTouch.moveBy(const Offset(80, 0));
        await tester.pump();
        final hudFinder = find.byKey(const ValueKey<String>('fullscreen_seek_hud'));
        expect(hudFinder, findsOneWidget);
        expect(tester.getSize(hudFinder).width, 252.0);
        await portTouch.up();
        await tester.pumpAndSettle();
      },
    );
  });

  group('ADR-0013 Volume, Brightness & Scheme C Speed Bar (#366)', () {
    testWidgets(
      'left 35% adjusts volume, right 35% adjusts brightness, center 30% buffer yields',
      (tester) async {
        const size = Size(844, 390);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildFullscreen(
            request: makeSeriesRequest(),
            size: size,
            safePadding: const EdgeInsets.only(left: 59, right: 59, bottom: 21),
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.landscape,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Left 35% (x=150, y=130 empty canvas) upward drag -> volume increases
        final volTouch = await tester.startGesture(
          const Offset(150, 130),
          kind: PointerDeviceKind.touch,
        );
        await volTouch.moveBy(const Offset(0, -60));
        await tester.pump();
        expect(
          find.byKey(const ValueKey<String>('fullscreen_meter_hud')),
          findsOneWidget,
        );
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('fullscreen_meter_hud')))
              .width,
          196.0,
        );
        expect(mediaControl.setVolumeCalls, isNotEmpty);
        expect(mediaControl.currentVolume, greaterThan(0.50));
        await volTouch.up();
        await tester.pumpAndSettle();

        // Right 35% (x=700, y=90 empty canvas) downward drag -> brightness decreases
        final briTouch = await tester.startGesture(
          const Offset(700, 90),
          kind: PointerDeviceKind.touch,
        );
        await briTouch.moveBy(const Offset(0, 60));
        await tester.pump();
        expect(mediaControl.setBrightnessCalls, isNotEmpty);
        expect(mediaControl.currentBrightness, lessThan(0.60));
        await briTouch.up();
        await tester.pumpAndSettle();

        // Center 30% (x=422, y=130) vertical drag -> buffer yields (0 extra calls)
        final volCountBefore = mediaControl.setVolumeCalls.length;
        final briCountBefore = mediaControl.setBrightnessCalls.length;
        final midTouch = await tester.startGesture(
          const Offset(422, 130),
          kind: PointerDeviceKind.touch,
        );
        await midTouch.moveBy(const Offset(0, -60));
        await tester.pump();
        expect(
          find.byKey(const ValueKey<String>('fullscreen_meter_hud')),
          findsNothing,
        );
        await midTouch.up();
        await tester.pumpAndSettle();
        expect(mediaControl.setVolumeCalls.length, volCountBefore);
        expect(mediaControl.setBrightnessCalls.length, briCountBefore);
      },
    );

    testWidgets(
      'Scheme C complete loop: 350ms long-press shows 300x32 zero-shift bar, up-swipe locks 2x with passive whisper badge, re-long-press to 1x + up-swipe restores normal speed and hides whisper badge',
      (tester) async {
        const size = Size(844, 390);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildFullscreen(
            request: makeSeriesRequest(),
            size: size,
            safePadding: const EdgeInsets.only(left: 59, right: 59, bottom: 21),
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.landscape,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Long-press 350ms on empty canvas -> Scheme C bar appears (300x32), lock slot fixed at "锁定"
        final lp1 = await tester.startGesture(
          const Offset(422, 130),
          kind: PointerDeviceKind.touch,
        );
        await tester.pump(const Duration(milliseconds: 370));
        final barFinder =
            find.byKey(const ValueKey<String>('fullscreen_scheme_c_speed_bar'));
        final lockSlotFinder =
            find.byKey(const ValueKey<String>('fullscreen_scheme_c_lock_slot'));
        expect(barFinder, findsOneWidget);
        expect(tester.getSize(barFinder), const Size(300.0, 32.0));
        final idleLockRect = tester.getRect(lockSlotFinder);
        expect(find.text('锁定'), findsOneWidget);
        expect(engine.currentState.rate, 2.0);

        // Slide right +44pt to 3x -> lock slot rect has 0px shift!
        await lp1.moveBy(const Offset(44, 0));
        await tester.pump();
        expect(engine.currentState.rate, 3.0);
        expect(tester.getRect(lockSlotFinder), idleLockRect);

        // Slide back left -44pt to 2x and swipe UP -56pt -> armed lock, 0px shift, still "锁定"!
        await lp1.moveBy(const Offset(-44, -56));
        await tester.pump();
        expect(engine.currentState.rate, 2.0);
        expect(tester.getRect(lockSlotFinder), idleLockRect);
        expect(find.text('锁定'), findsOneWidget);

        // Release -> locks 2x persistently, hides bar, shows passive 22px whisper badge
        await lp1.up();
        await tester.pumpAndSettle();
        expect(barFinder, findsNothing);
        expect(engine.currentState.rate, 2.0);
        final whisperFinder =
            find.byKey(const ValueKey<String>('fullscreen_speed_whisper_badge'));
        expect(whisperFinder, findsOneWidget);
        expect(tester.getSize(whisperFinder).height, 22.0);

        // 2. Re-long-press -> slide to 1x WITHOUT upward swipe -> keeps 2x lock
        final lp2 = await tester.startGesture(
          const Offset(422, 130),
          kind: PointerDeviceKind.touch,
        );
        await tester.pump(const Duration(milliseconds: 370));
        expect(barFinder, findsOneWidget);
        await lp2.moveBy(const Offset(-88, 0)); // 2x -> 1x
        await tester.pump();
        expect(engine.currentState.rate, 1.0);
        await lp2.up();
        await tester.pumpAndSettle();
        expect(engine.currentState.rate, 2.0);
        expect(whisperFinder, findsOneWidget);

        // 3. Re-long-press -> slide to 1x WITH upward swipe -56pt -> restores 1x & hides whisper badge!
        final lp3 = await tester.startGesture(
          const Offset(422, 130),
          kind: PointerDeviceKind.touch,
        );
        await tester.pump(const Duration(milliseconds: 370));
        await lp3.moveBy(const Offset(-88, -56));
        await tester.pump();
        expect(tester.getRect(lockSlotFinder), idleLockRect);
        await lp3.up();
        await tester.pumpAndSettle();
        expect(engine.currentState.rate, 1.0);
        expect(whisperFinder, findsNothing);

        // 4. Subtitle box isolation: long-pressing subtitle triggers 0.7x temp slow, NOT Scheme C bar
        final subCenter = tester.getCenter(
          find.byKey(const ValueKey<String>('fullscreen_subtitle_box')),
        );
        final subLp = await tester.startGesture(
          subCenter,
          kind: PointerDeviceKind.touch,
        );
        await tester.pump(const Duration(milliseconds: 600));
        expect(barFinder, findsNothing);
        expect(engine.currentState.rate, closeTo(0.7, 0.01));
        await subLp.up();
        await tester.pumpAndSettle();
        expect(engine.currentState.rate, 1.0);
      },
    );
  });

  group('ADR-0012 In-Player Episode Selector (#354)', () {
    testWidgets(
      'standalone item hides episode button; desktop/landscape series opens pure-overlay drawer without pushing subtitle layout; offline SMB stays put',
      (tester) async {
        const size = Size(1280, 800);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // Single standalone item -> episode entry completely hidden
        await tester.pumpWidget(
          buildFullscreen(
            request: makeSeriesRequest(
              containerId: null,
              episodes: const <PlayerEpisodeSummary>[],
            ),
            size: size,
            desktop: true,
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.windows,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('fullscreen_episodes_btn')),
          findsNothing,
        );

        // Series with >=2 episodes -> shows entry in bottom trailing group
        final picked = <String>[];
        await tester.pumpWidget(
          buildFullscreen(
            request: makeSeriesRequest(),
            size: size,
            desktop: true,
            onSelectEpisode: picked.add,
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.windows,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final subtitleFinder =
            find.byKey(const ValueKey<String>('fullscreen_subtitle_box'));
        final subtitleRectBefore = tester.getRect(subtitleFinder);

        await tester.tap(
          find.byKey(const ValueKey<String>('fullscreen_episodes_btn')),
        );
        await tester.pumpAndSettle();

        final drawerFinder =
            find.byKey(const ValueKey<String>('fullscreen_episodes_drawer'));
        expect(drawerFinder, findsOneWidget);
        expect(tester.getSize(drawerFinder).width, closeTo(332.0, 0.5));

        // PURE OVERLAY INVARIANT: opening drawer causes ZERO push/shift of subtitle box!
        expect(tester.getRect(subtitleFinder), subtitleRectBefore);

        // Distilled list: zero redundant subtitle-type or detached-source copy
        expect(find.textContaining('双语字幕'), findsNothing);
        expect(find.textContaining('源文件已移除'), findsNothing);
        expect(find.textContaining('自动连播'), findsNothing);
        expect(find.text('SMB'), findsOneWidget);
        expect(find.text('离线'), findsOneWidget);

        // Tapping offline SMB episode does NOT call onSelectEpisode
        await tester.tap(
          find.byKey(const ValueKey<String>('episode_selector_row_ep-3')),
        );
        await tester.pump();
        expect(picked, isEmpty);

        // Tapping current episode closes drawer without calling onSelectEpisode
        await tester.tap(
          find.byKey(const ValueKey<String>('episode_selector_row_ep-2')),
        );
        await tester.pumpAndSettle();
        expect(drawerFinder, findsNothing);
        expect(picked, isEmpty);

        // Reopen and tap available Ep1 -> closes drawer and fires onSelectEpisode('ep-1')
        await tester.tap(
          find.byKey(const ValueKey<String>('fullscreen_episodes_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('episode_selector_row_ep-1')),
        );
        await tester.pumpAndSettle();
        expect(drawerFinder, findsNothing);
        expect(picked, <String>['ep-1']);
      },
    );

    testWidgets(
      'iPhone portrait fullscreen shows episode button in top bar and opens bottom sheet; normal player header shows episode pill next to more menu',
      (tester) async {
        const portraitSize = Size(390, 844);
        await tester.binding.setSurfaceSize(portraitSize);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildFullscreen(
            request: makeSeriesRequest(),
            size: portraitSize,
            safePadding: const EdgeInsets.only(top: 59, bottom: 34),
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.portrait,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final epBtn = find.byKey(const ValueKey<String>('fullscreen_episodes_btn'));
        expect(epBtn, findsOneWidget);
        // Must sit in the top bar (upper third of portrait screen)
        expect(tester.getCenter(epBtn).dy, lessThan(140.0));

        await tester.tap(epBtn);
        await tester.pumpAndSettle();
        final sheetFinder =
            find.byKey(const ValueKey<String>('fullscreen_episodes_sheet'));
        expect(sheetFinder, findsOneWidget);
        expect(
          tester.getSize(sheetFinder).height,
          closeTo(portraitSize.height * 0.66, 1.0),
        );

        // Normal IntensivePlayerView header entry
        final pickedNormal = <String>[];
        final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey<String>('normal_player_scope'),
            overrides: <Override>[
              ...requiredFakePlayerPortOverrides(),
              playerMediaEngineProvider.overrideWithValue(engine),
              audioSessionBridgeProvider
                  .overrideWithValue(FakeAudioSessionBridge()),
            ],
            child: EchoDeviceClassScope(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.ios,
                formFactor: DeviceFormFactor.phone,
                orientation: ScreenOrientation.portrait,
              ),
              child: MaterialApp(
                theme: buildEchoTheme(tokens, Brightness.light),
                home: Scaffold(
                  body: IntensivePlayerView(
                    request: makeSeriesRequest(),
                    onBack: () {},
                    onSelectEpisode: pickedNormal.add,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final headerBtn =
            find.byKey(const ValueKey<String>('player_header_episodes_btn'));
        expect(headerBtn, findsOneWidget);
        expect(find.text('2/4'), findsOneWidget);

        await tester.tap(headerBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('normal_player_episode_selector')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('episode_selector_row_ep-10')),
        );
        await tester.pumpAndSettle();
        expect(pickedNormal, <String>['ep-10']);
      },
    );
  });
}
