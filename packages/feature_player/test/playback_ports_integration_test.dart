import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final class _RecordingAudioExtractor implements AudioExtractor {
  Map<String, String>? lastHttpHeaders;
  String? lastAudioTrackId;
  int? lastDelayMs;
  int? lastGainDb;
  bool? lastPreventClipping;

  @override
  Future<Result<ExtractedClipMedia, EchoError>> extractClip({
    required String sourceUri,
    required int startMs,
    required int endMs,
    Map<String, String>? httpHeaders,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    bool preventClipping = true,
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    lastHttpHeaders = httpHeaders;
    lastAudioTrackId = audioTrackId;
    lastDelayMs = delayMs;
    lastGainDb = gainDb;
    lastPreventClipping = preventClipping;
    return Ok<ExtractedClipMedia, EchoError>(
      ExtractedClipMedia(
        m4aBytes: Uint8List.fromList(<int>[
          0x00, 0x00, 0x00, 0x18,
          0x66, 0x74, 0x79, 0x70,
          0x4D, 0x34, 0x41, 0x20,
          0x00, 0x00, 0x00, 0x00,
          0x4D, 0x34, 0x41, 0x20,
          0x6D, 0x70, 0x34, 0x32,
        ]),
        durationMs: endMs - startMs,
      ),
    );
  }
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
            playerMediaEngineProvider.overrideWithValue(fakeEngine),
            audioSessionBridgeProvider.overrideWithValue(
              FakeAudioSessionBridge(),
            ),
            playerVideoRenderSurfaceProvider.overrideWithValue(fakeSurface),
            videoSurfaceWidgetBuilderProvider.overrideWithValue(
              (context, surface, overlayBuilder) {
                mountedSurface = surface;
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
    'MagneticClipperPanel forwards WebDAV headers to FrameThumbnailPort and track DSP config to ClipRepository using IndexedClipTimelineStrategy',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
      final thumbPort = InMemoryFrameThumbnailPort();
      final spyExtractor = _RecordingAudioExtractor();
      final db = EchoDatabase.inMemory();
      addTearDown(() async {
        await thumbPort.dispose();
        await fakeEngine.dispose();
        await db.close();
      });

      const cue = PlayerCueItem(
        index: 0,
        startMs: 1000,
        endMs: 5000,
        text: 'Clip WebDAV sentence.',
        translation: '剪辑 WebDAV 句子。',
      );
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
            playerMediaEngineProvider.overrideWithValue(fakeEngine),
            audioSessionBridgeProvider.overrideWithValue(
              FakeAudioSessionBridge(),
            ),
            frameThumbnailPortProvider.overrideWithValue(thumbPort),
            playerDatabaseProvider.overrideWithValue(db),
            audioExtractorProvider.overrideWithValue(spyExtractor),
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

      expect(spyExtractor.lastHttpHeaders?['Authorization'], 'Bearer dav-secret');
      expect(spyExtractor.lastAudioTrackId, '2');
      expect(spyExtractor.lastDelayMs, 250);
      expect(spyExtractor.lastGainDb, 9);
      expect(spyExtractor.lastPreventClipping, isTrue);
    },
  );
}
