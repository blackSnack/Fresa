import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

final class _FakeAudioExtractionPort implements AudioExtractionPort {
  AudioExtractionRequest? lastRequest;

  @override
  Future<Result<ExtractedAudioClip, EchoError>> extractClip(
    AudioExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    lastRequest = request;
    final bytes = Uint8List.fromList(<int>[
      0x00, 0x00, 0x00, 0x18,
      0x66, 0x74, 0x79, 0x70,
      0x4D, 0x34, 0x41, 0x20,
      0x00, 0x00, 0x00, 0x00,
      0x4D, 0x34, 0x41, 0x20,
      0x6D, 0x70, 0x34, 0x32,
      ...List<int>.filled(1024, 0x11),
    ]);
    return Ok<ExtractedAudioClip, EchoError>(
      ExtractedAudioClip(
        m4aBytes: bytes,
        durationMs: request.endMs - request.startMs,
      ),
    );
  }

  @override
  Future<Result<ExtractedPcmAudio, EchoError>> extractPcm16(
    PcmExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async =>
      throw UnimplementedError();
}

final class _InMemoryLearningRecordPort implements LearningRecordPort {
  final List<AssetBlobRecord> blobs = <AssetBlobRecord>[];
  final List<AssetBlobRef> refs = <AssetBlobRef>[];
  final List<ClipRecord> clips = <ClipRecord>[];
  final List<FlashcardRecord> flashcards = <FlashcardRecord>[];
  final List<DictationItemRecord> dictationItems = <DictationItemRecord>[];
  StudyLibraryId? lastLibraryId;

  @override
  Future<Result<AtomicClipCommitResult, EchoError>> saveClipBundleAtomically(
    StudyLibraryId libraryId,
    AtomicClipCommitRequest request, {
    MediaTaskExpectation? expectation,
  }) async {
    lastLibraryId = libraryId;
    final hash = 'a' * 64;
    final blob = AssetBlobRecord(
      sha256: hash,
      mimeType: request.mimeType,
      byteSize: request.audioBytes.length,
      localRelPath:
          'PersistentAssets/${libraryId.value}/${hash.substring(0, 2)}/$hash.${request.extension}',
      syncedRemote: request.syncedRemote,
      createdAt: request.clip.createdAt,
    );
    blobs.add(blob);
    final clip = ClipRecord(
      id: request.clip.id,
      mediaId: request.clip.mediaId,
      languageCode: libraryId.value,
      title: request.clip.title,
      startMs: request.clip.startMs,
      endMs: request.clip.endMs,
      transcriptJson: request.clip.transcriptJson,
      audioBlobHash: hash,
      createdAt: request.clip.createdAt,
      updatedAt: request.clip.updatedAt,
    );
    final card = FlashcardRecord(
      id: request.flashcard.id,
      languageCode: libraryId.value,
      cardType: request.flashcard.cardType,
      frontText: request.flashcard.frontText,
      backMeaning: request.flashcard.backMeaning,
      contextSentence: request.flashcard.contextSentence,
      contextTrans: request.flashcard.contextTrans,
      mediaId: request.flashcard.mediaId,
      clipId: request.flashcard.clipId,
      timestampMs: request.flashcard.timestampMs,
      audioBlobHash: hash,
      dueAt: request.flashcard.dueAt,
      updatedAt: request.flashcard.updatedAt,
    );
    final dict = DictationItemRecord(
      id: request.dictationItem.id,
      languageCode: libraryId.value,
      sourceKind: request.dictationItem.sourceKind,
      mediaId: request.dictationItem.mediaId,
      clipId: request.dictationItem.clipId,
      sentenceText: request.dictationItem.sentenceText,
      translationText: request.dictationItem.translationText,
      audioBlobHash: hash,
      updatedAt: request.dictationItem.updatedAt,
    );
    clips.add(clip);
    flashcards.add(card);
    dictationItems.add(dict);
    refs.addAll(<AssetBlobRef>[
      AssetBlobRef.create(
        libraryId: libraryId,
        blobSha256: hash,
        ownerKind: AssetOwnerKind.clip,
        ownerId: clip.id,
      ).valueOrNull!,
      AssetBlobRef.create(
        libraryId: libraryId,
        blobSha256: hash,
        ownerKind: AssetOwnerKind.flashcard,
        ownerId: card.id,
      ).valueOrNull!,
      AssetBlobRef.create(
        libraryId: libraryId,
        blobSha256: hash,
        ownerKind: AssetOwnerKind.dictation,
        ownerId: dict.id,
      ).valueOrNull!,
    ]);
    return Ok<AtomicClipCommitResult, EchoError>(
      AtomicClipCommitResult(
        assetBlob: blob,
        clip: clip,
        flashcard: card,
        dictationItem: dict,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
        'Unexpected call: ${invocation.memberName}',
      );
}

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
  late DomainEventBus bus;

  setUp(() {
    fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
    bus = DomainEventBus();
  });

  tearDown(() async {
    await bus.dispose();
    await fakeEngine.dispose();
  });

  group('Ticket #8: In-place Magnetic Clipper & multi-module sync', () {
    Widget buildPanelHarness({
      required IMediaEngine engine,
      required PlayerLaunchRequest request,
      required PlayerCueItem activeCue,
      required int totalDurationMs,
      required VoidCallback onClose,
      ClipThumbnailFetcher? thumbnailFetcher,
    }) {
      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      return ProviderScope(
        overrides: [
          ...requiredFakePlayerPortOverrides(),
          playerMediaEngineProvider.overrideWithValue(engine),
          audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
          clipTimelineStrategyProvider.overrideWithValue(
            const MagneticClipTimelineStrategy(),
          ),
          frameThumbnailPortProvider.overrideWithValue(
            InMemoryFrameThumbnailPort(),
          ),
          if (thumbnailFetcher != null)
            clipThumbnailFetcherProvider.overrideWithValue(thumbnailFetcher),
        ],
        child: EchoDeviceClassScope(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.windows,
            formFactor: DeviceFormFactor.desktop,
            orientation: ScreenOrientation.landscape,
          ),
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

      final extractor = _FakeAudioExtractionPort();
      final records = _InMemoryLearningRecordPort();
      final clipUseCase = ClipUseCase(
        audioExtractionPort: extractor,
        learningRecords: records,
        eventBus: bus,
      );

      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...requiredFakePlayerPortOverrides(),
            playerMediaEngineProvider.overrideWithValue(fakeEngine),
            audioSessionBridgeProvider.overrideWithValue(
              FakeAudioSessionBridge(),
            ),
            clipTimelineStrategyProvider.overrideWithValue(
              const MagneticClipTimelineStrategy(),
            ),
            frameThumbnailPortProvider.overrideWithValue(
              InMemoryFrameThumbnailPort(),
            ),
            playerActiveLibraryIdProvider.overrideWith((_) => StudyLibraryId.en),
            clipUseCaseProvider.overrideWithValue(clipUseCase),
            playerEventBusProvider.overrideWithValue(bus),
          ],
          child: EchoDeviceClassScope(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.windows,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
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

      // Zoom is a visual progress track only: no percentage or x-multiplier
      // text is rendered.
      LinearProgressIndicator zoomProgress() =>
          tester.widget<LinearProgressIndicator>(
            find.byKey(const ValueKey<String>('clipper_zoom_label')),
          );
      expect(zoomProgress().value, closeTo(0.0, 0.001));
      final clipperScope =
          find.byKey(const ValueKey<String>('magnetic_clipper_panel'));
      expect(
        find.descendant(
          of: clipperScope,
          matching: find.textContaining('%'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: clipperScope, matching: find.textContaining('x')),
        findsNothing,
      );
      await tester
          .tap(find.byKey(const ValueKey<String>('clipper_zoom_in_btn')));
      await tester.pump();
      expect(zoomProgress().value, greaterThan(0.0));
      await tester
          .tap(find.byKey(const ValueKey<String>('clipper_zoom_out_btn')));
      await tester.pump();
      expect(zoomProgress().value, closeTo(0.0, 0.001));
      await tester
          .tap(find.byKey(const ValueKey<String>('clipper_zoom_fit_btn')));
      await tester.pump();
      expect(zoomProgress().value, closeTo(0.0, 0.001));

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

      expect(records.blobs, hasLength(1));
      expect(records.blobs.single.mimeType, 'audio/mp4');
      expect(records.blobs.single.byteSize, lessThanOrEqualTo(100000));
      expect(records.refs, hasLength(3));
      expect(
        records.refs.map((r) => r.ownerKind).toSet(),
        <AssetOwnerKind>{
          AssetOwnerKind.clip,
          AssetOwnerKind.flashcard,
          AssetOwnerKind.dictation,
        },
      );

      expect(records.clips, hasLength(1));
      expect(records.clips.single.title, 'Cartographer 10s Segment');
      expect(records.clips.single.audioBlobHash, records.blobs.single.sha256);

      expect(records.flashcards, hasLength(1));
      expect(records.flashcards.single.cardType, 'clip');

      expect(records.dictationItems, hasLength(1));
      expect(records.dictationItems.single.sourceKind, 'intensive');

      expect(clipEvents, hasLength(1));
      expect(clipEvents.single.clipId, records.clips.single.id);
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
      'vertical motion over the timeline does not move the selection',
      (tester) async {
        const cue = PlayerCueItem(
          index: 0,
          startMs: 1000,
          endMs: 11000,
          text: 'Vertical cue',
        );
        const request = PlayerLaunchRequest(
          mediaId: 'm-clip-vertical',
          title: 'Vertical Video',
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
        expect(find.text('00:01.000 — 00:11.000'), findsOneWidget);
        final timeline = find.byKey(const ValueKey<String>('clipper_timeline'));
        final gesture = await tester.startGesture(tester.getCenter(timeline));
        await gesture.moveBy(const Offset(0, 80));
        await tester.pump();
        await gesture.up();
        await tester.pump();
        expect(find.text('00:01.000 — 00:11.000'), findsOneWidget);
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

    testWidgets(
      'max-duration badge overlays without shifting layout and the Out handle cannot extend past the cap',
      (tester) async {
        const cue = PlayerCueItem(
          index: 0,
          startMs: 0,
          endMs: 10000,
          text: 'Capped cue',
        );
        const request = PlayerLaunchRequest(
          mediaId: 'm-clip-cap',
          title: 'Cap Video',
          sourceScheme: 'asset',
          sourceUri: 'assets/demo/demo_sprite_fright.mp4',
          cues: <PlayerCueItem>[cue],
        );
        await tester.binding.setSurfaceSize(const Size(900, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          buildPanelHarness(
            engine: fakeEngine,
            request: request,
            activeCue: cue,
            totalDurationMs: 60000,
            onClose: () {},
          ),
        );
        await tester.pump();

        final timelineFinder =
            find.byKey(const ValueKey<String>('clipper_timeline'));
        final semanticsFinder = find.byKey(
          const ValueKey<String>('clipper_timeline_semantics'),
        );
        String viewWindow() =>
            tester.widget<Semantics>(semanticsFinder).properties.value ?? '';
        final viewBefore = viewWindow();
        final saveFinder =
            find.byKey(const ValueKey<String>('clipper_save_btn'));
        final timelineRectBefore = tester.getRect(timelineFinder);
        final saveRectBefore = tester.getRect(saveFinder);
        final panelHeightBefore = tester
            .getSize(
                find.byKey(const ValueKey<String>('magnetic_clipper_panel')))
            .height;

        final start = tester.getCenter(
          find.byKey(const ValueKey<String>('clipper_end_handle')),
        );
        final drag = await tester.startGesture(start);
        for (var i = 0; i < 45; i++) {
          await drag.moveBy(const Offset(12, 0));
          await tester.pump();
        }
        await drag.up();
        await tester.pump();

        // First gesture extends 0-10s up to the 20s cap and stops there
        // without auto-panning the timeline.
        expect(find.text('00:00.000 — 00:20.000'), findsOneWidget);
        expect(viewWindow(), viewBefore);
        expect(
          find.byKey(const ValueKey<String>('clipper_max_duration_badge')),
          findsOneWidget,
        );
        // Overlay badge must not change any layout metrics.
        expect(tester.getRect(timelineFinder), timelineRectBefore);
        expect(tester.getRect(saveFinder), saveRectBefore);
        expect(
          tester
              .getSize(
                  find.byKey(const ValueKey<String>('magnetic_clipper_panel')))
              .height,
          panelHeightBefore,
        );

        // Second gesture at the cap slides the 20s window forward so it can be
        // pulled out, while the timeline viewport itself stays fixed.
        final second = await tester.startGesture(
          tester.getCenter(
            find.byKey(const ValueKey<String>('clipper_end_handle')),
          ),
        );
        for (var i = 0; i < 24; i++) {
          await second.moveBy(const Offset(10, 0));
          await tester.pump();
        }
        await second.up();
        await tester.pump();
        final rangeLine = find
            .descendant(
              of: find.byKey(const ValueKey<String>('magnetic_clipper_panel')),
              matching: find.byType(Text),
            )
            .evaluate()
            .map((e) => (e.widget as Text).data ?? '')
            .firstWhere((t) => t.contains(' — '));
        final rangeMatch =
            RegExp(r'^(\d\d):(\d\d)\.(\d{3}) — (\d\d):(\d\d)\.(\d{3})$')
                .firstMatch(rangeLine)!;
        int clockMs(int minutes, int seconds, int millis) =>
            minutes * 60000 + seconds * 1000 + millis;
        final movedStart = clockMs(
          int.parse(rangeMatch.group(1)!),
          int.parse(rangeMatch.group(2)!),
          int.parse(rangeMatch.group(3)!),
        );
        final movedEnd = clockMs(
          int.parse(rangeMatch.group(4)!),
          int.parse(rangeMatch.group(5)!),
          int.parse(rangeMatch.group(6)!),
        );
        expect(movedStart, greaterThan(0));
        expect(movedEnd - movedStart, 20000);
        expect(viewWindow(), viewBefore);

        // A third drag at the end of the video cannot extend past the
        // duration or pan the timeline.
        final third = await tester.startGesture(
          tester.getCenter(
            find.byKey(const ValueKey<String>('clipper_end_handle')),
          ),
        );
        for (var i = 0; i < 60; i++) {
          await third.moveBy(const Offset(12, 0));
          await tester.pump();
        }
        await third.up();
        await tester.pump();
        expect(find.text('00:40.000 — 01:00.000'), findsOneWidget);
        expect(viewWindow(), viewBefore);
      },
    );

    testWidgets(
      'a 20s capped selection at the far left of a full-video overview can be dragged out',
      (tester) async {
        const cue = PlayerCueItem(
          index: 0,
          startMs: 0,
          endMs: 20000,
          text: 'Capped overview cue',
        );
        const request = PlayerLaunchRequest(
          mediaId: 'm-clip-cap-fit',
          title: 'Cap Fit Video',
          sourceScheme: 'asset',
          sourceUri: 'assets/demo/demo_sprite_fright.mp4',
          cues: <PlayerCueItem>[cue],
        );
        await tester.binding.setSurfaceSize(const Size(900, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          buildPanelHarness(
            engine: fakeEngine,
            request: request,
            activeCue: cue,
            totalDurationMs: 20 * 60 * 1000,
            onClose: () {},
          ),
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const ValueKey<String>('clipper_zoom_fit_btn')),
        );
        await tester.pump();
        expect(find.text('00:00.000 — 00:20.000'), findsOneWidget);
        final viewBefore = tester
            .widget<Semantics>(
              find.byKey(const ValueKey<String>('clipper_timeline_semantics')),
            )
            .properties
            .value;
        final endHandle =
            find.byKey(const ValueKey<String>('clipper_end_handle'));
        final drag = await tester.startGesture(tester.getCenter(endHandle));
        for (var i = 0; i < 12; i++) {
          await drag.moveBy(const Offset(10, 0));
          await tester.pump();
        }
        await drag.up();
        await tester.pump();
        // Selection window moved into the timeline and kept its 20s duration.
        expect(find.text('00:00.000 — 00:20.000'), findsNothing);
        final viewAfter = tester
            .widget<Semantics>(
              find.byKey(const ValueKey<String>('clipper_timeline_semantics')),
            )
            .properties
            .value;
        expect(viewAfter, viewBefore);
      },
    );

    testWidgets(
      'zoom range derives from video duration, shows percentage, supports fit and two-finger pinch',
      (tester) async {
        const cue = PlayerCueItem(
          index: 0,
          startMs: 0,
          endMs: 300,
          text: 'Short cue',
        );
        const request = PlayerLaunchRequest(
          mediaId: 'm-clip-3h-zoom',
          title: 'Three Hour Video',
          sourceScheme: 'asset',
          sourceUri: 'assets/demo/demo_sprite_fright.mp4',
          cues: <PlayerCueItem>[cue],
        );
        await tester.binding.setSurfaceSize(const Size(900, 600));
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

        final timeline = find.byKey(const ValueKey<String>('clipper_timeline'));
        final rect = tester.getRect(timeline);
        final progressFinder =
            find.byKey(const ValueKey<String>('clipper_zoom_label'));
        double progress() =>
            tester.widget<LinearProgressIndicator>(progressFinder).value ?? 0;
        expect(progress(), greaterThan(0.0));
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('magnetic_clipper_panel')),
            matching: find.textContaining('%'),
          ),
          findsNothing,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('clipper_zoom_fit_btn')),
        );
        await tester.pump();
        expect(progress(), closeTo(0.0, 0.001));

        // Zoom in all the way: the track reaches its end without a number.
        for (var i = 0; i < 20; i++) {
          await tester
              .tap(find.byKey(const ValueKey<String>('clipper_zoom_in_btn')));
          await tester.pump();
        }
        expect(progress(), closeTo(1.0, 0.001));

        await tester.tap(
          find.byKey(const ValueKey<String>('clipper_zoom_fit_btn')),
        );
        await tester.pump();
        expect(progress(), closeTo(0.0, 0.001));
        final p1 = await tester.startGesture(
          Offset(rect.left + rect.width * 0.4, rect.center.dy),
          pointer: 1,
        );
        final p2 = await tester.startGesture(
          Offset(rect.left + rect.width * 0.6, rect.center.dy),
          pointer: 2,
        );
        for (var i = 0; i < 10; i++) {
          await p1.moveBy(const Offset(-10, 0));
          await p2.moveBy(const Offset(10, 0));
          await tester.pump();
        }
        await p1.up();
        await p2.up();
        await tester.pump();
        expect(progress(), greaterThan(0.0));
      },
    );

    testWidgets(
      'renders frame thumbnails for visible cues when the thumbnail fetcher returns bytes',
      (tester) async {
        const cue = PlayerCueItem(
          index: 0,
          startMs: 2000,
          endMs: 9000,
          text: 'Thumb cue',
        );
        const request = PlayerLaunchRequest(
          mediaId: 'm-clip-thumb',
          title: 'Thumb Video',
          sourceScheme: 'asset',
          sourceUri: 'assets/demo/demo_sprite_fright.mp4',
          cues: <PlayerCueItem>[cue],
        );
        // 1x1 transparent PNG
        final pngBytes = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
        );
        final fetched = <Duration>[];
        await tester.binding.setSurfaceSize(const Size(900, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          buildPanelHarness(
            engine: fakeEngine,
            request: request,
            activeCue: cue,
            totalDurationMs: 30000,
            onClose: () {},
            thumbnailFetcher: (uri, position) async {
              fetched.add(position);
              return pngBytes;
            },
          ),
        );
        await tester.pumpAndSettle();
        expect(fetched, isNotEmpty);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('magnetic_clipper_panel')),
            matching: find.textContaining('%'),
          ),
          findsNothing,
        );
        expect(find.byType(Image), findsWidgets);
      },
    );

    testWidgets(
      '#225 magnetic snap removes dynamic status copy/placeholder and keeps panel, timeline, and buttons geometrically fixed across snap/unsnap cycles',
      (tester) async {
        const cues = <PlayerCueItem>[
          PlayerCueItem(
            index: 0,
            startMs: 5000,
            endMs: 9000,
            text: 'First sentence boundary.',
          ),
          PlayerCueItem(
            index: 1,
            startMs: 11000,
            endMs: 15000,
            text: 'Second sentence boundary.',
          ),
        ];
        const request = PlayerLaunchRequest(
          mediaId: 'm-clip-225',
          title: 'Magnetic Snap Stability Video',
          sourceScheme: 'asset',
          sourceUri: 'assets/demo/demo_sprite_fright.mp4',
          cues: cues,
        );

        await tester.binding.setSurfaceSize(const Size(1024, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildPanelHarness(
            engine: fakeEngine,
            request: request,
            activeCue: cues.first,
            totalDurationMs: 30000,
            onClose: () {},
          ),
        );
        await tester.pumpAndSettle();

        final panelFinder =
            find.byKey(const ValueKey<String>('magnetic_clipper_panel'));
        final timelineFinder =
            find.byKey(const ValueKey<String>('clipper_timeline'));
        final auditionFinder =
            find.byKey(const ValueKey<String>('clipper_audition_btn'));
        final cancelFinder =
            find.byKey(const ValueKey<String>('clipper_cancel_btn'));
        final saveFinder =
            find.byKey(const ValueKey<String>('clipper_save_btn'));
        final startHandleFinder =
            find.byKey(const ValueKey<String>('clipper_start_handle'));
        final endHandleFinder =
            find.byKey(const ValueKey<String>('clipper_end_handle'));

        final panelRect0 = tester.getRect(panelFinder);
        final timelineRect0 = tester.getRect(timelineFinder);
        final auditionRect0 = tester.getRect(auditionFinder);
        final cancelRect0 = tester.getRect(cancelFinder);
        final saveRect0 = tester.getRect(saveFinder);

        void expectNoSnapTextAndStableGeometry(String phase) {
          expect(find.text('靠近字幕边界自动磁吸'), findsNothing, reason: phase);
          expect(find.text('已吸附句首'), findsNothing, reason: phase);
          expect(find.text('已吸附句尾'), findsNothing, reason: phase);
          expect(find.byType(SnackBar), findsNothing, reason: phase);
          expect(
            find.byKey(const ValueKey<String>('echo_overlay_toast')),
            findsNothing,
            reason: phase,
          );
          expect(tester.getRect(panelFinder), panelRect0, reason: phase);
          expect(tester.getRect(timelineFinder), timelineRect0, reason: phase);
          expect(tester.getRect(auditionFinder), auditionRect0, reason: phase);
          expect(tester.getRect(cancelFinder), cancelRect0, reason: phase);
          expect(tester.getRect(saveFinder), saveRect0, reason: phase);
        }

        // Initial idle state: zero snap hint copy/placeholder.
        expectNoSnapTextAndStableGeometry('idle');

        final timelineWidth = timelineRect0.width;
        // Total duration is 30_000ms and base viewport span is 30_000ms.
        // Drag end handle from 9000ms toward 15000ms (+6000ms), passing through
        // unsnapped zone (e.g. ~10000ms), cue[1].start (11000ms), unsnapped (~13000ms),
        // and cue[1].end (15000ms).
        final endDrag =
            await tester.startGesture(tester.getCenter(endHandleFinder));
        final pxPerSec = timelineWidth / 30.0;
        var sawSnappedCueStart = false;
        var sawUnsnapped = false;
        var sawSnappedCueEnd = false;

        String readRangeText() {
          return find
              .descendant(of: panelFinder, matching: find.byType(Text))
              .evaluate()
              .map((e) => (e.widget as Text).data ?? '')
              .firstWhere((t) => t.contains(' — '));
        }

        // Move in small increments to hit unsnapped -> cue[1].start (00:11.000)
        // -> unsnapped -> cue[1].end (00:15.000).
        const stepPx = 6.0;
        final totalPx = pxPerSec * 6.5;
        final steps = (totalPx / stepPx).ceil();
        for (var i = 0; i < steps; i++) {
          await endDrag.moveBy(const Offset(stepPx, 0));
          await tester.pump();
          final range = readRangeText();
          if (range.endsWith('00:11.000')) {
            sawSnappedCueStart = true;
          } else if (range.endsWith('00:15.000')) {
            sawSnappedCueEnd = true;
          } else if (!range.endsWith('00:09.000')) {
            sawUnsnapped = true;
          }
          expectNoSnapTextAndStableGeometry('end-drag step $i ($range)');
        }
        await endDrag.up();
        await tester.pump();
        expectNoSnapTextAndStableGeometry('after end-drag release');

        // Magnetic snap behavior itself must remain active and unchanged.
        expect(sawSnappedCueStart, isTrue);
        expect(sawUnsnapped, isTrue);
        expect(sawSnappedCueEnd, isTrue);

        // Now drag start handle left out of cue[0].start (5000ms) and back into it.
        final startDrag =
            await tester.startGesture(tester.getCenter(startHandleFinder));
        final startDragSteps = (pxPerSec * 2.5 / stepPx).ceil();
        var sawStartUnsnapped = false;
        var sawStartResnapped = false;
        for (var i = 0; i < startDragSteps; i++) {
          await startDrag.moveBy(const Offset(-stepPx, 0));
          await tester.pump();
          final range = readRangeText();
          if (!range.startsWith('00:05.000')) {
            sawStartUnsnapped = true;
          }
          expectNoSnapTextAndStableGeometry('start-drag left $i ($range)');
        }
        for (var i = 0; i < startDragSteps; i++) {
          await startDrag.moveBy(const Offset(stepPx, 0));
          await tester.pump();
          final range = readRangeText();
          if (range.startsWith('00:05.000')) {
            sawStartResnapped = true;
          }
          expectNoSnapTextAndStableGeometry('start-drag right $i ($range)');
        }
        await startDrag.up();
        await tester.pump();
        expectNoSnapTextAndStableGeometry('after start-drag release');

        expect(sawStartUnsnapped, isTrue);
        expect(sawStartResnapped, isTrue);
      },
    );

    testWidgets(
      '#131 TrimSaveModal recovers from saveTimeout, cancels token, and keeps cancel enabled while saving',
      (tester) async {
        final hangCompleter = Completer<String?>();
        CancelToken? capturedToken;

        await tester.pumpWidget(
          MaterialApp(
            theme: buildEchoTheme(
              EchoStyleRegistry.resolve(brightness: Brightness.light),
              Brightness.light,
            ),
            home: Scaffold(
              body: TrimSaveModal(
                initialName: 'Test Clip',
                saveTimeout: const Duration(milliseconds: 50),
                onSave: (_) => hangCompleter.future,
                onSaveWithCancel: (_, token, __) {
                  capturedToken = token;
                  return hangCompleter.future;
                },
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const ValueKey<String>('trim_confirm_btn')));
        await tester.pump();

        expect(find.textContaining('保存中...'), findsOneWidget);
        final cancelBtn = tester.widget<OutlinedButton>(
          find.byKey(const ValueKey<String>('trim_cancel_btn')),
        );
        expect(cancelBtn.onPressed, isNotNull);

        await tester.pump(const Duration(milliseconds: 80));
        await tester.pumpAndSettle();

        expect(capturedToken?.isCancelled, isTrue);
        expect(
          find.byKey(const ValueKey<String>('clipper_status_text')),
          findsOneWidget,
        );
        expect(find.text('保存切片超时，请重试'), findsOneWidget);
        expect(find.text('保存'), findsOneWidget);
      },
    );
  });
}
