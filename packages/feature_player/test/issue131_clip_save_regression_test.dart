import 'dart:async';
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

const _phonePortrait = DeviceClass(
  os: HostOperatingSystem.ios,
  formFactor: DeviceFormFactor.phone,
  orientation: ScreenOrientation.portrait,
);

Uint8List _validM4aBytes([int seed = 0x2A]) => Uint8List.fromList(<int>[
      0x00, 0x00, 0x00, 0x18,
      0x66, 0x74, 0x79, 0x70,
      0x4D, 0x34, 0x41, 0x20,
      0x00, 0x00, 0x00, 0x00,
      0x4D, 0x34, 0x41, 0x20,
      0x6D, 0x70, 0x34, 0x32,
      ...List<int>.filled(512, seed),
    ]);

final class _SpyAudioExtractionPort implements AudioExtractionPort {
  final List<AudioExtractionRequest> requests = <AudioExtractionRequest>[];
  final List<CancelToken?> cancelTokens = <CancelToken?>[];
  Future<Result<ExtractedAudioClip, EchoError>> Function(
    AudioExtractionRequest request,
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  )? handler;

  @override
  Future<Result<ExtractedAudioClip, EchoError>> extractClip(
    AudioExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    requests.add(request);
    cancelTokens.add(cancelToken);
    if (handler != null) {
      return handler!(request, cancelToken, onProgress);
    }
    onProgress?.call(
      const TaskProgress(completed: 1, total: 3, message: '准备'),
    );
    onProgress?.call(
      const TaskProgress(completed: 3, total: 3, message: '完成', isDone: true),
    );
    return Ok<ExtractedAudioClip, EchoError>(
      ExtractedAudioClip(
        m4aBytes: _validM4aBytes(),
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

final class _SpyLearningRecordPort implements LearningRecordPort {
  final List<AtomicClipCommitResult> commits = <AtomicClipCommitResult>[];

  @override
  Future<Result<AtomicClipCommitResult, EchoError>> saveClipBundleAtomically(
    StudyLibraryId libraryId,
    AtomicClipCommitRequest request, {
    MediaTaskExpectation? expectation,
  }) async {
    final hash = 'b' * 64;
    final blob = AssetBlobRecord(
      sha256: hash,
      mimeType: request.mimeType,
      byteSize: request.audioBytes.length,
      localRelPath:
          'PersistentAssets/${libraryId.value}/${hash.substring(0, 2)}/$hash.${request.extension}',
      syncedRemote: request.syncedRemote,
      createdAt: request.clip.createdAt,
    );
    final result = AtomicClipCommitResult(
      assetBlob: blob,
      clip: ClipRecord(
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
      ),
      flashcard: FlashcardRecord(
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
      ),
      dictationItem: DictationItemRecord(
        id: request.dictationItem.id,
        languageCode: libraryId.value,
        sourceKind: request.dictationItem.sourceKind,
        mediaId: request.dictationItem.mediaId,
        clipId: request.dictationItem.clipId,
        sentenceText: request.dictationItem.sentenceText,
        translationText: request.dictationItem.translationText,
        audioBlobHash: hash,
        updatedAt: request.dictationItem.updatedAt,
      ),
    );
    commits.add(result);
    return Ok<AtomicClipCommitResult, EchoError>(result);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

const PlayerLaunchRequest _nonZeroSmbRequest = PlayerLaunchRequest(
  mediaId: 'shameless-s01e01',
  title: 'Shameless.US.S01E01.2011.1080p.Blu-Ray.x264.mkv',
  sourceScheme: 'smb',
  sourceUri:
      'http://127.0.0.1:45123/deadbeef00112233445566778899aabb/1/shameless.mkv',
  initialPositionMs: 1864381,
  cues: <PlayerCueItem>[
    PlayerCueItem(
      index: 0,
      startMs: 1864381,
      endMs: 1866782,
      text: "You're your own worst enemy, you two.",
      translation: '人说坏事连三件 其实不是这样的',
    ),
  ],
);

final class _SpyThumbnailPort implements FrameThumbnailPort {
  final List<CancelToken?> tokens = <CancelToken?>[];
  int requestCount = 0;
  final List<Completer<Result<Uint8List, EchoError>>> pending =
      <Completer<Result<Uint8List, EchoError>>>[];

  @override
  Future<Result<Uint8List, EchoError>> captureThumbnail(
    FrameThumbnailRequest request, {
    CancelToken? cancelToken,
  }) {
    requestCount++;
    tokens.add(cancelToken);
    final completer = Completer<Result<Uint8List, EchoError>>();
    pending.add(completer);
    return completer.future;
  }

  @override
  Future<Result<MediaProbeResult, EchoError>> probeMedia(
    MediaSourceHandle source, {
    required String mediaType,
    int maxThumbnailWidth = 720,
    bool captureFrame = true,
    CancelToken? cancelToken,
  }) async =>
      const Ok<MediaProbeResult, EchoError>(MediaProbeResult(durationMs: 1000));

  @override
  Future<void> dispose() async {}
}

Widget _phonePlayerHarness({
  required FakeMediaEngine engine,
  required DomainEventBus bus,
  required ClipUseCase clipUseCase,
  required ValueNotifier<double> viewInsetsBottom,
  required Widget child,
  FrameThumbnailPort? thumbnailPort,
}) {
  final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
  return ProviderScope(
    overrides: <Override>[
      ...requiredFakePlayerPortOverrides(),
      playerMediaEngineProvider.overrideWithValue(engine),
      audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
      clipTimelineStrategyProvider.overrideWithValue(
        const MagneticClipTimelineStrategy(),
      ),
      frameThumbnailPortProvider.overrideWithValue(
        thumbnailPort ?? InMemoryFrameThumbnailPort(),
      ),
      playerEventBusProvider.overrideWithValue(bus),
      clipUseCaseProvider.overrideWithValue(clipUseCase),
    ],
    child: EchoDeviceClassScope(
      deviceClass: _phonePortrait,
      child: ValueListenableBuilder<double>(
        valueListenable: viewInsetsBottom,
        builder: (context, keyboardHeight, _) {
          return MediaQuery(
            data: MediaQueryData(
              size: const Size(393, 852),
              padding: const EdgeInsets.only(top: 59, bottom: 34),
              viewPadding: const EdgeInsets.only(top: 59, bottom: 34),
              viewInsets: EdgeInsets.only(bottom: keyboardHeight),
            ),
            child: MaterialApp(
              theme: buildEchoTheme(tokens, Brightness.light),
              home: Scaffold(
                body: SafeArea(bottom: false, child: child),
                bottomNavigationBar: const SizedBox(height: 56),
              ),
            ),
          );
        },
      ),
    ),
  );
}

void main() {
  testWidgets(
    '#131 phone portrait keyboard resize (0 -> 336 -> 0 mid-extraction) saves non-zero 31:04 clip cleanly without disposing panel or modal',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final engine = FakeMediaEngine(duration: const Duration(minutes: 45));
      addTearDown(engine.dispose);
      final bus = DomainEventBus();
      addTearDown(bus.dispose);

      final extractionCompleter =
          Completer<Result<ExtractedAudioClip, EchoError>>();
      void Function(TaskProgress)? capturedProgress;
      final extractionPort = _SpyAudioExtractionPort()
        ..handler = (request, cancelToken, onProgress) {
          capturedProgress = onProgress;
          onProgress?.call(
            const TaskProgress(completed: 1, total: 3, message: '准备'),
          );
          return extractionCompleter.future;
        };
      final learningRecords = _SpyLearningRecordPort();
      final clipUseCase = ClipUseCase(
        audioExtractionPort: extractionPort,
        learningRecords: learningRecords,
        eventBus: bus,
      );
      final coordinator = ClipSaveCoordinator(useCase: clipUseCase);
      addTearDown(coordinator.dispose);

      final viewInsetsBottom = ValueNotifier<double>(0.0);
      addTearDown(viewInsetsBottom.dispose);

      await tester.pumpWidget(
        _phonePlayerHarness(
          engine: engine,
          bus: bus,
          clipUseCase: clipUseCase,
          viewInsetsBottom: viewInsetsBottom,
          child: IntensivePlayerView(
            request: _nonZeroSmbRequest,
            onBack: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Expand clipper on phone portrait.
      await tester.tap(
        find.byKey(const ValueKey<String>('player_clipper_toggle_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('magnetic_clipper_panel')),
        findsOneWidget,
      );

      // Open TrimSaveModal.
      await tester.tap(find.byKey(const ValueKey<String>('clipper_save_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('trim_save_modal')),
        findsOneWidget,
      );

      // Simulate iOS keyboard sliding UP -> flips _PhonePortraitLayout
      // canPinBottom from true -> false.
      viewInsetsBottom.value = 336.0;
      await tester.pumpAndSettle();

      // Grab the provider-scoped coordinator directly from the widget tree.
      final liveCoordinator = ProviderScope.containerOf(
        tester.element(find.byKey(const ValueKey<String>('trim_save_modal'))),
      ).read(clipSaveCoordinatorProvider)!;
      final createdEvents = <ClipCreatedEvent>[];
      final eventSub = bus.on<ClipCreatedEvent>().listen(createdEvents.add);
      addTearDown(eventSub.cancel);

      // Tap "保存": modal & clipper MUST dismiss IMMEDIATELY without waiting
      // for extraction, and MUST NOT falsely commit before extraction finishes!
      await tester.tap(find.byKey(const ValueKey<String>('trim_confirm_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('trim_save_modal')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('magnetic_clipper_panel')),
        findsNothing,
      );
      expect(liveCoordinator.inFlightCount, 1);
      expect(extractionPort.requests, hasLength(1));
      expect(extractionPort.requests.single.startMs, 1864381);
      expect(extractionPort.requests.single.endMs, 1866782);
      expect(learningRecords.commits, isEmpty);
      expect(createdEvents, isEmpty);
      expect(extractionPort.cancelTokens.single?.isCancelled, isFalse);

      // Simulate iOS keyboard sliding DOWN while extraction is still in flight:
      // background save MUST NOT be cancelled!
      viewInsetsBottom.value = 0.0;
      await tester.pumpAndSettle();
      expect(extractionPort.cancelTokens.single?.isCancelled, isFalse);

      capturedProgress?.call(
        const TaskProgress(completed: 2, total: 3, message: '编码中'),
      );

      // Complete extraction -> atomic commit + ClipCreatedEvent fire now.
      extractionCompleter.complete(
        Ok<ExtractedAudioClip, EchoError>(
          ExtractedAudioClip(
            m4aBytes: _validM4aBytes(),
            durationMs: 1866782 - 1864381,
          ),
        ),
      );
      await liveCoordinator.waitForIdle();
      await tester.pumpAndSettle();

      expect(learningRecords.commits, hasLength(1));
      expect(createdEvents, hasLength(1));
      expect(
        learningRecords.commits.single.clip.title,
        "You're your own worst enemy, you two.",
      );
      expect(learningRecords.commits.single.clip.startMs, 1864381);
      expect(learningRecords.commits.single.clip.endMs, 1866782);
    },
  );

  testWidgets(
    '#131 standalone MagneticClipperPanel unmounted while TrimSaveModal is open still saves cleanly using captured dependencies',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final engine = FakeMediaEngine(duration: const Duration(minutes: 45));
      addTearDown(engine.dispose);
      final bus = DomainEventBus();
      addTearDown(bus.dispose);

      final extractionPort = _SpyAudioExtractionPort();
      final learningRecords = _SpyLearningRecordPort();
      final clipUseCase = ClipUseCase(
        audioExtractionPort: extractionPort,
        learningRecords: learningRecords,
        eventBus: bus,
      );

      final showPanel = ValueNotifier<bool>(true);
      addTearDown(showPanel.dispose);
      final viewInsetsBottom = ValueNotifier<double>(0.0);
      addTearDown(viewInsetsBottom.dispose);
      var closeCount = 0;

      await tester.pumpWidget(
        _phonePlayerHarness(
          engine: engine,
          bus: bus,
          clipUseCase: clipUseCase,
          viewInsetsBottom: viewInsetsBottom,
          child: ValueListenableBuilder<bool>(
            valueListenable: showPanel,
            builder: (_, visible, __) {
              if (!visible) return const SizedBox.shrink();
              return MagneticClipperPanel(
                request: _nonZeroSmbRequest,
                activeCue: _nonZeroSmbRequest.cues.single,
                totalDurationMs: const Duration(minutes: 45).inMilliseconds,
                onClose: () => closeCount++,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('clipper_save_btn')));
      await tester.pumpAndSettle();

      // Force-unmount MagneticClipperPanel while TrimSaveModal remains open!
      showPanel.value = false;
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('magnetic_clipper_panel')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('trim_save_modal')),
        findsOneWidget,
      );

      // Tapping 保存 must NOT hit StateError on disposed ref.
      await tester.tap(find.byKey(const ValueKey<String>('trim_confirm_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('trim_save_modal')), findsNothing);
      expect(extractionPort.requests, hasLength(1));
      expect(learningRecords.commits, hasLength(1));
      expect(closeCount, 1);
    },
  );

  testWidgets(
    '#131 extraction failure surfaces real classified error with zero commits and supports retry recovery',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final engine = FakeMediaEngine(duration: const Duration(minutes: 45));
      addTearDown(engine.dispose);
      final bus = DomainEventBus();
      addTearDown(bus.dispose);

      var attempt = 0;
      final extractionPort = _SpyAudioExtractionPort()
        ..handler = (request, cancelToken, onProgress) async {
          attempt++;
          if (attempt == 1) {
            return const Err<ExtractedAudioClip, EchoError>(
              EchoError(
                code: EchoErrorCode.networkError,
                message: '无法连接远程媒体源进行音频剥离，请检查网络后重试',
              ),
            );
          }
          return Ok<ExtractedAudioClip, EchoError>(
            ExtractedAudioClip(
              m4aBytes: _validM4aBytes(0x3B),
              durationMs: request.endMs - request.startMs,
            ),
          );
        };
      final learningRecords = _SpyLearningRecordPort();
      final clipUseCase = ClipUseCase(
        audioExtractionPort: extractionPort,
        learningRecords: learningRecords,
        eventBus: bus,
      );
      final viewInsetsBottom = ValueNotifier<double>(0.0);
      addTearDown(viewInsetsBottom.dispose);

      await tester.pumpWidget(
        _phonePlayerHarness(
          engine: engine,
          bus: bus,
          clipUseCase: clipUseCase,
          viewInsetsBottom: viewInsetsBottom,
          child: IntensivePlayerView(
            request: _nonZeroSmbRequest,
            onBack: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('player_clipper_toggle_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('clipper_save_btn')));
      await tester.pumpAndSettle();

      // First attempt submits non-blockingly and fails in background.
      final liveCoordinator = ProviderScope.containerOf(
        tester.element(find.byKey(const ValueKey<String>('trim_save_modal'))),
      ).read(clipSaveCoordinatorProvider)!;
      final outcomes = <ClipSaveOutcome>[];
      final outSub = liveCoordinator.outcomes.listen(outcomes.add);
      addTearDown(outSub.cancel);

      await tester.tap(find.byKey(const ValueKey<String>('trim_confirm_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('trim_save_modal')), findsNothing);
      await liveCoordinator.waitForIdle();
      await tester.pumpAndSettle();

      expect(outcomes, hasLength(1));
      expect(outcomes.single.isFailure, isTrue);
      expect(
        outcomes.single.error!.message,
        '无法连接远程媒体源进行音频剥离，请检查网络后重试',
      );
      expect(learningRecords.commits, isEmpty);

      // Re-open clipper/modal and retry -> recovers and commits cleanly.
      await tester.tap(
        find.byKey(const ValueKey<String>('player_clipper_toggle_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('clipper_save_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('trim_confirm_btn')));
      await tester.pumpAndSettle();
      await liveCoordinator.waitForIdle();

      expect(find.byKey(const ValueKey<String>('trim_save_modal')), findsNothing);
      expect(learningRecords.commits, hasLength(1));
      expect(outcomes.last.isSuccess, isTrue);
    },
  );

  testWidgets(
    '#131 cancelling in-flight save triggers CancelToken and leaves zero orphan commits',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final engine = FakeMediaEngine(duration: const Duration(minutes: 45));
      addTearDown(engine.dispose);
      final bus = DomainEventBus();
      addTearDown(bus.dispose);

      final pending = Completer<Result<ExtractedAudioClip, EchoError>>();
      final extractionPort = _SpyAudioExtractionPort()
        ..handler = (request, cancelToken, onProgress) => pending.future;
      final learningRecords = _SpyLearningRecordPort();
      final clipUseCase = ClipUseCase(
        audioExtractionPort: extractionPort,
        learningRecords: learningRecords,
        eventBus: bus,
      );
      final viewInsetsBottom = ValueNotifier<double>(0.0);
      addTearDown(viewInsetsBottom.dispose);

      await tester.pumpWidget(
        _phonePlayerHarness(
          engine: engine,
          bus: bus,
          clipUseCase: clipUseCase,
          viewInsetsBottom: viewInsetsBottom,
          child: IntensivePlayerView(
            request: _nonZeroSmbRequest,
            onBack: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('player_clipper_toggle_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('clipper_save_btn')));
      await tester.pumpAndSettle();

      final liveCoordinator = ProviderScope.containerOf(
        tester.element(find.byKey(const ValueKey<String>('trim_save_modal'))),
      ).read(clipSaveCoordinatorProvider)!;
      final outcomes = <ClipSaveOutcome>[];
      final outSub = liveCoordinator.outcomes.listen(outcomes.add);
      addTearDown(outSub.cancel);

      await tester.tap(find.byKey(const ValueKey<String>('trim_confirm_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('trim_save_modal')), findsNothing);
      expect(liveCoordinator.inFlightCount, 1);

      // Duplicate save of the exact same clip range is rejected inline immediately.
      await tester.tap(
        find.byKey(const ValueKey<String>('player_clipper_toggle_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('clipper_save_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('trim_confirm_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('trim_save_modal')), findsOneWidget);
      expect(find.textContaining('重复'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('trim_cancel_btn')));
      await tester.pumpAndSettle();

      // Cancel in-flight background save via coordinator -> zero orphan commits.
      liveCoordinator.cancelAll('user_cancelled');
      expect(extractionPort.cancelTokens.single?.isCancelled, isTrue);

      // Even if extraction finishes late after cancel, zero commit occurs.
      pending.complete(
        Ok<ExtractedAudioClip, EchoError>(
          ExtractedAudioClip(
            m4aBytes: _validM4aBytes(),
            durationMs: 2401,
          ),
        ),
      );
      await liveCoordinator.waitForIdle();
      await tester.pumpAndSettle();
      expect(learningRecords.commits, isEmpty);
      expect(outcomes.single.isCancelled, isTrue);
    },
  );

  testWidgets(
    '#131 TrimSaveModal classifies unexpected StateError instead of hiding cause behind opaque copy',
    (tester) async {
      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: Scaffold(
            body: TrimSaveModal(
              initialName: 'Unexpected error test',
              onSave: (_) async => throw StateError('disposed ref boom'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('trim_confirm_btn')));
      await tester.pumpAndSettle();

      expect(find.textContaining('disposed ref boom'), findsOneWidget);
      final saveBtn = tester.widget<FilledButton>(
        find.byKey(const ValueKey<String>('trim_confirm_btn')),
      );
      expect(saveBtn.onPressed, isNotNull);
    },
  );

  testWidgets(
    '#131 opening TrimSaveModal cancels in-flight thumbnail fetches and dismissing resumes them',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final engine = FakeMediaEngine(duration: const Duration(minutes: 45));
      addTearDown(engine.dispose);
      final bus = DomainEventBus();
      addTearDown(bus.dispose);

      final spyThumbPort = _SpyThumbnailPort();
      final extractionPort = _SpyAudioExtractionPort();
      final learningRecords = _SpyLearningRecordPort();
      final clipUseCase = ClipUseCase(
        audioExtractionPort: extractionPort,
        learningRecords: learningRecords,
        eventBus: bus,
      );
      final viewInsetsBottom = ValueNotifier<double>(0.0);
      addTearDown(viewInsetsBottom.dispose);

      await tester.pumpWidget(
        _phonePlayerHarness(
          engine: engine,
          bus: bus,
          clipUseCase: clipUseCase,
          viewInsetsBottom: viewInsetsBottom,
          thumbnailPort: spyThumbPort,
          child: MagneticClipperPanel(
            request: _nonZeroSmbRequest,
            activeCue: _nonZeroSmbRequest.cues.single,
            totalDurationMs: const Duration(minutes: 45).inMilliseconds,
            onClose: () {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(spyThumbPort.requestCount, greaterThan(0));
      final preModalCount = spyThumbPort.requestCount;
      final preModalTokens = List<CancelToken?>.from(spyThumbPort.tokens);
      expect(preModalTokens.every((t) => t != null && !t.isCancelled), isTrue);

      // Opening TrimSaveModal immediately cancels active thumbnail fetches.
      await tester.tap(find.byKey(const ValueKey<String>('clipper_save_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('trim_save_modal')),
        findsOneWidget,
      );
      expect(preModalTokens.every((t) => t!.isCancelled), isTrue);

      // Completing cancelled requests while the modal is open must NOT pump
      // additional thumbnail requests.
      for (final c in spyThumbPort.pending) {
        if (!c.isCompleted) {
          c.complete(
            const Err<Uint8List, EchoError>(
              EchoError(code: EchoErrorCode.cancelled, message: 'cancelled'),
            ),
          );
        }
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(spyThumbPort.requestCount, preModalCount);

      // Dismissing TrimSaveModal without saving resumes thumbnail loading with
      // a fresh, uncancelled CancelToken.
      await tester.tap(find.byKey(const ValueKey<String>('trim_cancel_btn')));
      await tester.pumpAndSettle();
      expect(spyThumbPort.requestCount, greaterThan(preModalCount));
      final resumedToken = spyThumbPort.tokens.last;
      expect(resumedToken, isNotNull);
      expect(resumedToken!.isCancelled, isFalse);

      // Clean up pending completers before widget teardown.
      for (final c in spyThumbPort.pending) {
        if (!c.isCompleted) {
          c.complete(
            const Err<Uint8List, EchoError>(
              EchoError(code: EchoErrorCode.cancelled, message: 'teardown'),
            ),
          );
        }
      }
      await tester.pump();
    },
  );
}
