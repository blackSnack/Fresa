import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final class _SpyMediaEngine implements IMediaEngine {
  _SpyMediaEngine(this.delegate);

  final IMediaEngine delegate;
  int playCalls = 0;
  int pauseCalls = 0;
  int setAbLoopCalls = 0;
  int clearAbLoopCalls = 0;

  @override
  MediaPlaybackState get currentState => delegate.currentState;

  @override
  Stream<MediaPlaybackState> get stateStream => delegate.stateStream;

  @override
  Stream<Duration> get positionStream => delegate.positionStream;

  @override
  Future<Result<void, EchoError>> open(
    String uri, {
    Duration initialPosition = Duration.zero,
    Map<String, String>? httpHeaders,
  }) =>
      delegate.open(
        uri,
        initialPosition: initialPosition,
        httpHeaders: httpHeaders,
      );

  @override
  Future<Result<void, EchoError>> play() {
    playCalls++;
    return delegate.play();
  }

  @override
  Future<Result<void, EchoError>> pause() {
    pauseCalls++;
    return delegate.pause();
  }

  @override
  Future<Result<void, EchoError>> seek(Duration position) =>
      delegate.seek(position);

  @override
  Future<Result<void, EchoError>> setRate(double rate) =>
      delegate.setRate(rate);

  @override
  Future<Result<void, EchoError>> selectAudioTrack(String trackId) =>
      delegate.selectAudioTrack(trackId);

  @override
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end) {
    setAbLoopCalls++;
    return delegate.setAbLoop(start, end);
  }

  @override
  Future<Result<void, EchoError>> clearAbLoop() {
    clearAbLoopCalls++;
    return delegate.clearAbLoop();
  }

  @override
  Future<Result<CapturedFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) =>
      delegate.captureCurrentFrame(maxWidth: maxWidth);

  @override
  Future<void> dispose() => delegate.dispose();
}

void main() {
  late FakeMediaEngine fakeEngine;
  late EchoDatabase db;
  late DomainEventBus bus;

  setUp(() {
    fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
    db = EchoDatabase.inMemory();
    bus = DomainEventBus();
  });

  tearDown(() async {
    await bus.dispose();
    await fakeEngine.dispose();
    await db.close();
  });

  group('Ticket #8: In-place Magnetic Clipper & multi-module sync', () {
    Widget buildPanelHarness({
      required IMediaEngine engine,
      required PlayerLaunchRequest request,
      required PlayerCueItem activeCue,
      required int totalDurationMs,
      required VoidCallback onClose,
    }) {
      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      return ProviderScope(
        overrides: [
          playerMediaEngineProvider.overrideWithValue(engine),
        ],
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: Scaffold(
            body: MagneticClipperPanel(
              request: request,
              activeCue: activeCue,
              totalDurationMs: totalDurationMs,
              onClose: onClose,
            ),
          ),
        ),
      );
    }

    testWidgets(
        'expands in place with video visible, zooms 1x–8x, and saves CAS M4A clip across clips/flashcards/dictation',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final clipEvents = <ClipCreatedEvent>[];
      final sub = bus.on<ClipCreatedEvent>().listen(clipEvents.add);
      addTearDown(sub.cancel);

      const request = PlayerLaunchRequest(
        mediaId: 'm-clip-1',
        title: 'Clipper Test Video',
        sourceScheme: 'asset',
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
        primaryLanguageCode: 'en',
        cues: <PlayerCueItem>[
          PlayerCueItem(
            index: 0,
            startMs: 1000,
            endMs: 11000,
            text: 'To take on board our new dark matter cartographer.',
            translation: '欢迎新来的暗物质制图师登船。',
          ),
        ],
      );

      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerMediaEngineProvider.overrideWithValue(fakeEngine),
            playerDatabaseProvider.overrideWithValue(db),
            playerEventBusProvider.overrideWithValue(bus),
          ],
          child: MaterialApp(
            theme: buildEchoTheme(tokens, Brightness.light),
            home: Scaffold(
              body: IntensivePlayerView(
                request: request,
                onBack: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Expand Magnetic Clipper in place via ◄▢► button
      await tester.tap(
        find.byKey(const ValueKey<String>('player_clipper_toggle_btn')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('magnetic_clipper_panel')),
        findsOneWidget,
      );
      // Video stage & active subtitle remain visible above clipper
      expect(
        find.byKey(const ValueKey<String>('player_video_stage')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('player_subtitle_stage')),
        findsOneWidget,
      );
      expect(
        tester
            .getSize(
              find.byKey(const ValueKey<String>('clipper_audition_btn')),
            )
            .height,
        greaterThanOrEqualTo(44),
      );
      expect(
        tester
            .getSize(
              find.byKey(const ValueKey<String>('clipper_save_btn')),
            )
            .height,
        greaterThanOrEqualTo(44),
      );

      // Zoom 1x -> 2x -> 1x
      expect(
        tester
            .widget<Text>(
                find.byKey(const ValueKey<String>('clipper_zoom_label')))
            .data,
        '1.0x',
      );
      await tester
          .tap(find.byKey(const ValueKey<String>('clipper_zoom_in_btn')));
      await tester.pump();
      expect(
        tester
            .widget<Text>(
                find.byKey(const ValueKey<String>('clipper_zoom_label')))
            .data,
        '2.0x',
      );
      await tester
          .tap(find.byKey(const ValueKey<String>('clipper_zoom_out_btn')));
      await tester.pump();
      expect(
        tester
            .widget<Text>(
                find.byKey(const ValueKey<String>('clipper_zoom_label')))
            .data,
        '1.0x',
      );

      // Name & save clip -> writes CAS blob, clip, flashcard('clip'), dictation('intensive') & emits ClipCreatedEvent
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('clipper_save_btn')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('clipper_save_btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('trim_name_input')),
        'Cartographer 10s Segment',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('trim_confirm_btn')));
      await tester.pumpAndSettle();

      final blobs = await db.select(db.assetBlobs).get();
      expect(blobs, hasLength(1));
      expect(blobs.single.mimeType, 'audio/mp4');
      expect(blobs.single.byteSize, lessThanOrEqualTo(100000));
      expect(blobs.single.refCount, 1);

      final clips = await db.select(db.clips).get();
      expect(clips, hasLength(1));
      expect(clips.single.title, 'Cartographer 10s Segment');
      expect(clips.single.audioBlobHash, blobs.single.sha256);

      final cards = await db.select(db.flashcards).get();
      expect(cards, hasLength(1));
      expect(cards.single.cardType, 'clip');

      final dicts = await db.select(db.dictationItems).get();
      expect(dicts, hasLength(1));
      expect(dicts.single.sourceKind, 'intensive');

      expect(clipEvents, hasLength(1));
      expect(clipEvents.single.clipId, clips.single.id);
    });

    testWidgets(
      'keeps a handle draggable across repeated small pointer updates',
      (tester) async {
        const cue = PlayerCueItem(
          index: 0,
          startMs: 1000,
          endMs: 11000,
          text: 'Drag cue',
        );
        const request = PlayerLaunchRequest(
          mediaId: 'm-clip-drag',
          title: 'Drag Video',
          sourceScheme: 'asset',
          sourceUri: 'assets/demo/demo_sprite_fright.mp4',
          cues: <PlayerCueItem>[cue],
        );
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          buildPanelHarness(
            engine: fakeEngine,
            request: request,
            activeCue: cue,
            totalDurationMs: 30000,
            onClose: () {},
          ),
        );
        await tester.pump();

        final timeline = find.byKey(const ValueKey<String>('clipper_timeline'));
        final box = tester.renderObject<RenderBox>(timeline);
        final startX = box.size.width * (1000 / 30000);
        final gesture = await tester.startGesture(
          box.localToGlobal(Offset(startX, 46)),
        );
        for (var index = 0; index < 24; index++) {
          await gesture.moveBy(const Offset(1, 0));
          await tester.pump();
        }
        await gesture.up();
        await tester.pump();

        expect(find.text('00:01.000 — 00:11.000'), findsNothing);
      },
    );

    testWidgets(
      'renders a 300ms minimum selection cleanly on a three-hour video',
      (tester) async {
        const cue = PlayerCueItem(
          index: 0,
          startMs: 0,
          endMs: 300,
          text: 'Short cue',
        );
        const request = PlayerLaunchRequest(
          mediaId: 'm-clip-three-hours',
          title: 'Three Hour Video',
          sourceScheme: 'asset',
          sourceUri: 'assets/demo/demo_sprite_fright.mp4',
          cues: <PlayerCueItem>[cue],
        );
        final errors = <FlutterErrorDetails>[];
        final previousOnError = FlutterError.onError;
        FlutterError.onError = errors.add;
        try {
          await tester.binding.setSurfaceSize(const Size(1280, 800));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await tester.pumpWidget(
            buildPanelHarness(
              engine: fakeEngine,
              request: request,
              activeCue: cue,
              totalDurationMs: 3 * 60 * 60 * 1000,
              onClose: () {},
            ),
          );
          await tester.pump();
        } finally {
          FlutterError.onError = previousOnError;
        }

        expect(
          errors.where(
            (error) =>
                error.exceptionAsString().toLowerCase().contains('overflow'),
          ),
          isEmpty,
        );
        expect(find.text('00:00.000 — 00:00.300'), findsOneWidget);
      },
    );

    testWidgets(
      'auditions once without an A-B loop and pauses at the selected end',
      (tester) async {
        const cue = PlayerCueItem(
          index: 0,
          startMs: 1000,
          endMs: 1300,
          text: 'Audition cue',
        );
        const request = PlayerLaunchRequest(
          mediaId: 'm-clip-audition',
          title: 'Audition Video',
          sourceScheme: 'asset',
          sourceUri: 'assets/demo/demo_sprite_fright.mp4',
          cues: <PlayerCueItem>[cue],
        );
        final spy = _SpyMediaEngine(fakeEngine);
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          buildPanelHarness(
            engine: spy,
            request: request,
            activeCue: cue,
            totalDurationMs: 30000,
            onClose: () {},
          ),
        );
        await tester.pump();

        await tester.tap(
          find.byKey(const ValueKey<String>('clipper_audition_btn')),
        );
        await tester.pump();
        expect(spy.setAbLoopCalls, 0);
        expect(spy.playCalls, 1);
        expect(fakeEngine.currentState.position,
            const Duration(milliseconds: 1000));
        expect(fakeEngine.currentState.isPlaying, isTrue);

        fakeEngine.advance(const Duration(milliseconds: 300));
        await tester.pump();
        expect(fakeEngine.currentState.position,
            const Duration(milliseconds: 1300));
        expect(fakeEngine.currentState.isPlaying, isFalse);
      },
    );

    testWidgets(
      'cancelling an audition clears the A-B loop and stops playback',
      (tester) async {
        const cue = PlayerCueItem(
          index: 0,
          startMs: 1000,
          endMs: 2000,
          text: 'Cancellation cue',
        );
        const request = PlayerLaunchRequest(
          mediaId: 'm-clip-cancel',
          title: 'Cancel Video',
          sourceScheme: 'asset',
          sourceUri: 'assets/demo/demo_sprite_fright.mp4',
          cues: <PlayerCueItem>[cue],
        );
        final spy = _SpyMediaEngine(fakeEngine);
        var closed = false;
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          buildPanelHarness(
            engine: spy,
            request: request,
            activeCue: cue,
            totalDurationMs: 30000,
            onClose: () => closed = true,
          ),
        );
        await tester.pump();

        await tester.tap(
          find.byKey(const ValueKey<String>('clipper_audition_btn')),
        );
        await tester.pump();
        expect(fakeEngine.currentState.isPlaying, isTrue);

        await tester.tap(
          find.byKey(const ValueKey<String>('clipper_cancel_btn')),
        );
        await tester.pump(const Duration(milliseconds: 1));
        expect(closed, isTrue);
        expect(fakeEngine.currentState.isPlaying, isFalse);
        expect(spy.clearAbLoopCalls, greaterThanOrEqualTo(2));
        expect(find.text('试听'), findsOneWidget);
      },
    );
  });
}
