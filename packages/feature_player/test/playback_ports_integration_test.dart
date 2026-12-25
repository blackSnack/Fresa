import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

final class _RecordingAudioExtractionPort implements AudioExtractionPort {
  AudioExtractionRequest? lastRequest;

  @override
  Future<Result<ExtractedAudioClip, EchoError>> extractClip(
    AudioExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    lastRequest = request;
    return Ok<ExtractedAudioClip, EchoError>(
      ExtractedAudioClip(
        m4aBytes: Uint8List.fromList(<int>[
          0x00, 0x00, 0x00, 0x18,
          0x66, 0x74, 0x79, 0x70,
          0x4D, 0x34, 0x41, 0x20,
          0x00, 0x00, 0x00, 0x00,
          0x4D, 0x34, 0x41, 0x20,
          0x6D, 0x70, 0x34, 0x32,
        ]),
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

final class _RecordingLearningRecordPort implements LearningRecordPort {
  StudyLibraryId? lastLibraryId;
  AtomicClipCommitRequest? lastCommit;

  @override
  Future<Result<AtomicClipCommitResult, EchoError>> saveClipBundleAtomically(
    StudyLibraryId libraryId,
    AtomicClipCommitRequest request, {
    MediaTaskExpectation? expectation,
  }) async {
    lastLibraryId = libraryId;
    lastCommit = request;
    return Ok<AtomicClipCommitResult, EchoError>(
      AtomicClipCommitResult(
        assetBlob: AssetBlobRecord(
          sha256: 'b' * 64,
          mimeType: request.mimeType,
          byteSize: request.audioBytes.length,
          localRelPath: 'PersistentAssets/${libraryId.value}/bb/${'b' * 64}.m4a',
          syncedRemote: false,
          createdAt: request.clip.createdAt,
        ),
        clip: request.clip,
        flashcard: request.flashcard,
        dictationItem: request.dictationItem,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
        'Unexpected call: ${invocation.memberName}',
      );
}

void main() {
  testWidgets(
    'IntensivePlayerView mounts opaque VideoRenderSurface and toggles fullscreen without media_kit',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
      final fakeSurface = FakeVideoRenderSurface(surfaceId: 'opaque-42');
      VideoRenderSurface? mountedSurface;
      addTearDown(fakeEngine.dispose);

      const request = PlayerLaunchRequest(
        mediaId: 'm-surface-1',
        title: 'Opaque Surface Test',
        sourceScheme: 'webdav',
        sourceUri: 'https://dav.example.com/talk.mkv',
        httpHeaders: <String, String>{'Authorization': 'Bearer opaque-token'},
        cues: <PlayerCueItem>[
          PlayerCueItem(
            index: 0,
            startMs: 1000,
            endMs: 4000,
            text: 'Opaque surface works.',
          ),
        ],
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
            playerVideoRenderSurfaceProvider.overrideWithValue(fakeSurface),
            videoSurfaceWidgetBuilderProvider.overrideWithValue(
              (context, surface, overlayBuilder) {
                mountedSurface = surface as VideoRenderSurface;
                return ColoredBox(
                  key: const ValueKey<String>('fake_opaque_video_surface'),
                  color: tokens.bgSurface,
                  child: const SizedBox.expand(),
                );
              },
            ),
            clipTimelineStrategyProvider.overrideWithValue(
              const IndexedClipTimelineStrategy(),
            ),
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

      expect(
        find.byKey(const ValueKey<String>('fake_opaque_video_surface')),
        findsOneWidget,
      );
      expect(mountedSurface?.surfaceId, 'opaque-42');
      expect(fakeEngine.lastHttpHeaders?['Authorization'], 'Bearer opaque-token');

      final gesture = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(
        tester.getCenter(
          find.byKey(const ValueKey<String>('fake_opaque_video_surface')),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('player_fullscreen_btn')),
      );
      await tester.pump();
      expect(fakeSurface.toggleCalls, 1);
      expect(fakeSurface.isFullscreen, isTrue);
    },
  );

  testWidgets(
    'MagneticClipperPanel forwards WebDAV headers to FrameThumbnailPort and originating libraryId + track DSP config to ClipUseCase using IndexedClipTimelineStrategy',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
      final thumbPort = InMemoryFrameThumbnailPort();
      final spyExtractor = _RecordingAudioExtractionPort();
      final spyRecords = _RecordingLearningRecordPort();
      final useCase = ClipUseCase(
        audioExtractionPort: spyExtractor,
        learningRecords: spyRecords,
      );
      addTearDown(() async {
        await thumbPort.dispose();
        await fakeEngine.dispose();
      });

      const cue = PlayerCueItem(
        index: 0,
        startMs: 1000,
        endMs: 5000,
        text: 'Clip WebDAV sentence.',
        translation: '剪辑 WebDAV 句子。',
      );
      // Intentionally set primaryLanguageCode to 'en' while active library is 'ja'
      // to verify ClipUseCase carries originating libraryId instead of subtitle guess.
      const request = PlayerLaunchRequest(
        mediaId: 'm-dav-clip',
        title: 'WebDAV Talk',
        sourceScheme: 'webdav',
        sourceUri: 'https://dav.example.com/talk.mkv',
        primaryLanguageCode: 'en',
        httpHeaders: <String, String>{'Authorization': 'Bearer dav-secret'},
        cues: <PlayerCueItem>[cue],
      );

      final trackCfg = AudioTrackConfig(trackId: '2', delayMs: 250, gainDb: 9);
      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...requiredFakePlayerPortOverrides(),
            playerMediaEngineProvider.overrideWithValue(fakeEngine),
            audioSessionBridgeProvider.overrideWithValue(
              FakeAudioSessionBridge(),
            ),
            frameThumbnailPortProvider.overrideWithValue(thumbPort),
            playerActiveLibraryIdProvider.overrideWith((_) => StudyLibraryId.ja),
            clipUseCaseProvider.overrideWithValue(useCase),
            playerActiveAudioTrackConfigProvider.overrideWith((_) => trackCfg),
            clipTimelineStrategyProvider.overrideWithValue(
              const IndexedClipTimelineStrategy(),
            ),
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
                  activeCue: cue,
                  totalDurationMs: 30000,
                  onClose: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(thumbPort.thumbnailRequests, isNotEmpty);
      expect(
        thumbPort.thumbnailRequests.first.source.httpHeaders['Authorization'],
        'Bearer dav-secret',
      );

      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('clipper_save_btn')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('clipper_save_btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('trim_name_input')),
        'WebDAV Clip',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('trim_confirm_btn')));
      await tester.pumpAndSettle();

      expect(spyExtractor.lastRequest?.source.scheme, MediaSourceScheme.webdav);
      expect(
        spyExtractor.lastRequest?.source.httpHeaders['Authorization'],
        'Bearer dav-secret',
      );
      expect(spyExtractor.lastRequest?.audioTrackId, '2');
      expect(spyExtractor.lastRequest?.delayMs, 250);
      expect(spyExtractor.lastRequest?.gainDb, 9);
      expect(spyExtractor.lastRequest?.preventClipping, isTrue);
      expect(spyRecords.lastLibraryId, StudyLibraryId.ja);
      expect(spyRecords.lastCommit?.clip.languageCode, 'ja');
      expect(spyRecords.lastCommit?.flashcard.languageCode, 'ja');
      expect(spyRecords.lastCommit?.dictationItem.languageCode, 'ja');
    },
  );
}
