import 'dart:async';
import 'dart:io';

import 'package:adapter_media/adapter_media.dart';
import 'package:adapter_sources/adapter_sources.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_import/feature_import.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'support/test_dictionary_port.dart';

final class _FakeNativePlatform extends Fake implements PlatformPlayer {
  Future<void> setProperty(String name, String value) async {}
}

final class _FakePlayerStream extends Fake implements PlayerStream {
  _FakePlayerStream({
    required this.playing,
    required this.completed,
    required this.duration,
    required this.rate,
    required this.tracks,
    required this.position,
    required this.videoParams,
    required this.log,
    required this.width,
    required this.height,
  });

  @override
  final Stream<bool> playing;

  @override
  final Stream<bool> completed;

  @override
  final Stream<Duration> duration;

  @override
  final Stream<double> rate;

  @override
  final Stream<Tracks> tracks;

  @override
  final Stream<Duration> position;

  @override
  final Stream<VideoParams> videoParams;

  @override
  final Stream<PlayerLog> log;

  @override
  final Stream<int?> width;

  @override
  final Stream<int?> height;
}

/// Test double for `media_kit.Player` that drives the REAL
/// [MediaKitEngineAdapter] and REAL [MediaKitVideoSurfaceWidget] (`Video` +
/// `FullscreenInheritedWidget`) without native libmpv FFI.
final class _LifecycleTestPlayer extends Fake implements Player {
  _LifecycleTestPlayer({this.deferDurationOnOpen = false})
      : _playing = StreamController<bool>.broadcast(),
        _completed = StreamController<bool>.broadcast(),
        _duration = StreamController<Duration>.broadcast(),
        _rate = StreamController<double>.broadcast(),
        _tracks = StreamController<Tracks>.broadcast(),
        _position = StreamController<Duration>.broadcast(),
        _videoParams = StreamController<VideoParams>.broadcast(),
        _log = StreamController<PlayerLog>.broadcast(),
        _width = StreamController<int?>.broadcast(),
        _height = StreamController<int?>.broadcast();

  final bool deferDurationOnOpen;
  final Duration mediaDuration = const Duration(seconds: 120);
  final _FakeNativePlatform _platform = _FakeNativePlatform();
  final StreamController<bool> _playing;
  final StreamController<bool> _completed;
  final StreamController<Duration> _duration;
  final StreamController<double> _rate;
  final StreamController<Tracks> _tracks;
  final StreamController<Duration> _position;
  final StreamController<VideoParams> _videoParams;
  final StreamController<PlayerLog> _log;
  final StreamController<int?> _width;
  final StreamController<int?> _height;

  final List<String> callLog = <String>[];
  final List<String> openedUris = <String>[];
  int directPauseCalls = 0;
  int directPlayCalls = 0;

  PlayerState _state = const PlayerState(width: 1280, height: 720);

  @override
  PlatformPlayer? get platform => _platform;

  @override
  PlayerState get state => _state;

  @override
  PlayerStream get stream => _FakePlayerStream(
        playing: _playing.stream,
        completed: _completed.stream,
        duration: _duration.stream,
        rate: _rate.stream,
        tracks: _tracks.stream,
        position: _position.stream,
        videoParams: _videoParams.stream,
        log: _log.stream,
        width: _width.stream,
        height: _height.stream,
      );

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    final media = playable as Media;
    callLog.add('open:${media.uri}:play=$play');
    openedUris.add(media.uri);
    final start = media.start ?? Duration.zero;
    final initialDuration = deferDurationOnOpen ? Duration.zero : mediaDuration;
    _state = _state.copyWith(
      playing: play,
      completed: false,
      position: start,
      duration: initialDuration,
      tracks: const Tracks(),
      track: Track(audio: AudioTrack.no(), subtitle: SubtitleTrack.no()),
    );
    if (!deferDurationOnOpen && !_duration.isClosed) {
      _duration.add(mediaDuration);
    }
    if (!_position.isClosed) _position.add(start);
    if (!_playing.isClosed) _playing.add(play);
  }

  @override
  Future<void> play() async {
    directPlayCalls++;
    callLog.add('play');
    _state = _state.copyWith(playing: true, completed: false);
    if (!_playing.isClosed) _playing.add(true);
  }

  @override
  Future<void> pause() async {
    directPauseCalls++;
    callLog.add('pause');
    _state = _state.copyWith(playing: false);
    if (!_playing.isClosed) _playing.add(false);
  }

  @override
  Future<void> stop() async {
    callLog.add('stop');
    _state = _state.copyWith(playing: false, position: Duration.zero);
    if (!_playing.isClosed) _playing.add(false);
  }

  @override
  Future<void> seek(Duration position) async {
    callLog.add('seek:${position.inMilliseconds}');
    _state = _state.copyWith(position: position);
    if (!_position.isClosed) _position.add(position);
  }

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    _state = _state.copyWith(
      track: _state.track.copyWith(subtitle: track),
    );
  }

  /// Emits a real playback clock tick (advancing position while playing).
  void advanceClock(Duration nextPosition) {
    _state = _state.copyWith(position: nextPosition);
    if (!_position.isClosed) _position.add(nextPosition);
  }

  /// Simulates native libmpv flipping `playing` silently without emitting on
  /// `_playing` (e.g. coalesced/dropped stream event across OS suspend).
  void setNativeStateSilent({bool? playing, Duration? position}) {
    _state = _state.copyWith(
      playing: playing ?? _state.playing,
      position: position ?? _state.position,
    );
  }

  void emitLogError(String text) {
    if (!_log.isClosed) {
      _log.add(PlayerLog(prefix: 'ffmpeg', level: 'error', text: text));
    }
  }

  @override
  Future<void> dispose() async {
    await _playing.close();
    await _completed.close();
    await _duration.close();
    await _rate.close();
    await _tracks.close();
    await _position.close();
    await _videoParams.close();
    await _log.close();
    await _width.close();
    await _height.close();
  }
}

final class _LifecycleTestVideoController extends Fake
    implements VideoController {
  _LifecycleTestVideoController(this.player);

  @override
  final Player player;

  @override
  final ValueNotifier<PlatformVideoController?> notifier =
      ValueNotifier<PlatformVideoController?>(null);

  @override
  final ValueNotifier<Rect?> rect =
      ValueNotifier<Rect?>(const Rect.fromLTWH(0, 0, 1280, 720));

  @override
  final ValueNotifier<int?> id = ValueNotifier<int?>(null);
}

final class _SpyThumbPort extends Fake implements FrameThumbnailPort {
  @override
  Future<void> dispose() async {}
}

final class _FakeSmbAdapter implements VfsAdapter {
  _FakeSmbAdapter(this._bytes);

  final Uint8List _bytes;

  @override
  VfsProtocol get protocol => VfsProtocol.smb;

  @override
  Map<String, String> buildPlaybackHeaders() => const <String, String>{};

  @override
  Future<Result<void, EchoError>> testConnection({
    CancelToken? cancelToken,
  }) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<List<VfsEntry>, EchoError>> listDirectory(
    String dirPath, {
    CancelToken? cancelToken,
  }) async =>
      const Ok<List<VfsEntry>, EchoError>(<VfsEntry>[]);

  @override
  Future<Result<VfsByteSlice, EchoError>> readRange(
    String remotePath, {
    required int offset,
    required int length,
    CancelToken? cancelToken,
  }) async {
    if (offset >= _bytes.length) {
      return Ok<VfsByteSlice, EchoError>(
        VfsByteSlice(
          offset: offset,
          bytes: Uint8List(0),
          totalSize: _bytes.length,
        ),
      );
    }
    final end =
        (offset + length) > _bytes.length ? _bytes.length : offset + length;
    return Ok<VfsByteSlice, EchoError>(
      VfsByteSlice(
        offset: offset,
        bytes: Uint8List.sublistView(_bytes, offset, end),
        totalSize: _bytes.length,
      ),
    );
  }

  @override
  Future<Result<Uint8List, EchoError>> readFileBytes(
    String remotePath, {
    int maxBytes = 5 * 1024 * 1024,
    CancelToken? cancelToken,
  }) async =>
      Ok<Uint8List, EchoError>(Uint8List.fromList(_bytes));
}

const String _testSrtContent = '''
1
00:00:00,000 --> 00:00:10,000
Alpha cue zero opening line

2
00:00:10,001 --> 00:00:25,000
Bravo cue one active middle line

3
00:00:25,001 --> 00:00:45,000
Charlie cue two resumed line

4
00:00:45,001 --> 00:01:10,000
Delta cue three second cycle line
''';

const String _ep2SrtContent = '''
1
00:00:00,000 --> 00:00:15,000
Episode two opening subtitle
''';

Future<void> _settle(WidgetTester tester, {int rounds = 8}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 80));
  }
}

void _sendLifecycle(WidgetTester tester, List<AppLifecycleState> states) {
  for (final s in states) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
}

EchoV6IconKind _readFullscreenPlayButtonIcon(WidgetTester tester) {
  final overlay = find.byType(FullscreenPlayerOverlay);
  expect(overlay, findsOneWidget);
  final btn = find.descendant(
    of: overlay,
    matching: find.byKey(const ValueKey<String>('player_scrubber_play_btn')),
  );
  expect(btn, findsOneWidget);
  final icon = tester.widget<EchoV6Icon>(
    find.descendant(of: btn, matching: find.byType(EchoV6Icon)),
  );
  return icon.kind;
}

void main() {
  late Directory tempDir;
  late EchoDatabase db;
  late SqliteStorageBundle storageBundle;
  HttpOverrides? previousHttpOverrides;

  const MethodChannel mediaKitVideoChannel =
      MethodChannel('com.alexmercerind/media_kit_video');

  setUp(() {
    previousHttpOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    tempDir = Directory.systemTemp.createTempSync('echo_353_lifecycle_');
    db = EchoDatabase.inMemory();
    storageBundle = SqliteStorageBundle.inMemory(rootDir: tempDir);
    // Stub native fullscreen/window channels invoked by media_kit_video's
    // defaultEnterNativeFullscreen / defaultExitNativeFullscreen in widget tests.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mediaKitVideoChannel, (call) async => null);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mediaKitVideoChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    HttpOverrides.global = previousHttpOverrides;
    await storageBundle.closeAll();
    await db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Future<void> seedSmbEpisodeWithSubtitles({
    required String mediaId,
    required String title,
    required String srtText,
    required ProviderContainer container,
    String? containerId,
    int? episodeOrder,
  }) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await db.into(db.remoteConnections).insertOnConflictUpdate(
          RemoteConnectionsCompanion.insert(
            id: 'conn_smb_353',
            protocol: 'smb',
            name: 'Test NAS 353',
            endpointUrl: 'smb://192.168.1.50/Media',
            updatedAt: now,
          ),
        );
    await db.into(db.mediaItems).insertOnConflictUpdate(
          MediaItemsCompanion.insert(
            id: mediaId,
            title: title,
            mediaType: 'video',
            sourceScheme: 'smb',
            sourceUri: 'smb://192.168.1.50/Media/$mediaId.mp4',
            durationMs: const Value(120000),
            lastPositionMs: const Value(0),
            sourceConnId: const Value('conn_smb_353'),
            containerId: Value(containerId),
            episodeOrder: episodeOrder != null
                ? Value(episodeOrder)
                : const Value.absent(),
            updatedAt: now,
          ),
        );
    final res = await container.read(echoSubtitleRepositoryProvider).bindLocalSubtitle(
      mediaId: mediaId,
      slot: SubtitleSlot.primaryTarget,
      languageCode: 'en',
      bytes: Uint8List.fromList(srtText.codeUnits),
      fileName: '$mediaId.srt',
    );
    expect(res.isOk, isTrue, reason: '${res.errorOrNull}');
  }

  Future<void> seedLocalOrWebDavMedia({
    required String mediaId,
    required String title,
    required String sourceScheme,
    required String sourceUri,
    required String srtText,
    required ProviderContainer container,
    String? remoteConnectionId,
  }) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    if (remoteConnectionId != null) {
      await db.into(db.remoteConnections).insertOnConflictUpdate(
            RemoteConnectionsCompanion.insert(
              id: remoteConnectionId,
              protocol: 'webdav',
              name: 'Test WebDAV 353',
              endpointUrl: 'https://dav.example.test/media',
              updatedAt: now,
            ),
          );
    }
    await db.into(db.mediaItems).insertOnConflictUpdate(
          MediaItemsCompanion.insert(
            id: mediaId,
            title: title,
            mediaType: 'video',
            sourceScheme: sourceScheme,
            sourceUri: sourceUri,
            durationMs: const Value(120000),
            lastPositionMs: const Value(0),
            sourceConnId: Value(remoteConnectionId),
            updatedAt: now,
          ),
        );
    final res = await container.read(echoSubtitleRepositoryProvider).bindLocalSubtitle(
      mediaId: mediaId,
      slot: SubtitleSlot.primaryTarget,
      languageCode: 'en',
      bytes: Uint8List.fromList(srtText.codeUnits),
      fileName: '$mediaId.srt',
    );
    expect(res.isOk, isTrue, reason: '${res.errorOrNull}');
  }

  testWidgets(
    'Issue #353 core repro: fullscreen SMB playing -> background -> foreground keeps video, subtitles, bottom bar, and pause/resume in strict sync across repeated cycles',
    timeout: const Timeout(Duration(seconds: 25)),
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(844, 390));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeBytes = Uint8List.fromList(List<int>.generate(4096, (i) => i % 251));
      final boundServers = <HttpServer>[];
      final proxy = LocalVfsStreamProxy(
        bindServer: (address, port) async {
          final srv = await HttpServer.bind(address, port);
          boundServers.add(srv);
          return srv;
        },
      );

      final player = _LifecycleTestPlayer();
      final videoController = _LifecycleTestVideoController(player);
      final transport = MediaKitEngineAdapter(
        player: player,
        videoController: videoController,
        thumbnailPort: _SpyThumbPort(),
        throttleInterval: Duration.zero,
        setNativeOutputSizeOverride: (_, __) async {},
      );
      final audioBridge = FakeAudioSessionBridge();
      final container = ProviderContainer(
        overrides: <Override>[
          ...buildRootProviderOverrides(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            database: db,
            storageBundle: storageBundle,
            initialActiveLibraryId: StudyLibraryId.en,
            storageRoot: tempDir,
            playbackTransport: transport,
            audioSessionBridge: audioBridge,
            hostOs: HostOperatingSystem.ios,
            hostFormFactor: DeviceFormFactor.phone,
            seedBundledDemo: false,
            animateDictationBreathing: false,
          ),
          playerBackgroundPlaybackProvider.overrideWith((_) => true),
          localVfsStreamProxyProvider.overrideWithValue(proxy),
          smbEnableWindowsUncProvider.overrideWithValue(false),
          vfsAdapterFactoryProvider.overrideWithValue(
            (_, __) => _FakeSmbAdapter(fakeBytes),
          ),
        ],
      );

      try {
        await seedSmbEpisodeWithSubtitles(
          mediaId: 'smb_fs_353',
          title: 'SMB Fullscreen 353',
          srtText: _testSrtContent,
          container: container,
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const EchoApp(),
          ),
        );
        await _settle(tester, rounds: 10);

        // Open media -> play -> enter REAL fullscreen route via MediaKitVideoSurfaceWidget.
        debugPrint('[353_STAGE] open_media_card');
        await tester.tap(find.byKey(const ValueKey<String>('library_card_smb_fs_353')));
        await _settle(tester, rounds: 10);
        debugPrint('[353_STAGE] tap_detail_play_cta');
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settle(tester, rounds: 12);
        expect(find.byType(IntensivePlayerView), findsOneWidget);

        final engine = container.read(playerMediaEngineProvider);
        await engine.play();
        player.advanceClock(const Duration(seconds: 12));
        await tester.pump();

        debugPrint('[353_STAGE] enter_fullscreen');
        await tester.tap(find.byType(MediaKitVideoSurfaceWidget));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey<String>('player_fullscreen_btn')));
        await _settle(tester, rounds: 6);
        debugPrint('[353_STAGE] fullscreen_opened');
        expect(find.byType(FullscreenPlayerOverlay), findsOneWidget);
        expect(find.textContaining('Bravo'), findsOneWidget);
        expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.pause);

        final pausesBeforeBg = player.directPauseCalls;

        // Cycle 1: background -> iOS drops loopback port -> foreground resume.
        debugPrint('[353_STAGE] cycle1_background');
        _sendLifecycle(tester, const <AppLifecycleState>[
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]);
        await _settle(tester, rounds: 4);

        final deadPort = boundServers.last.port;
        await tester.runAsync(() => boundServers.last.close(force: true));
        player.emitLogError(
          'tcp: Connection to tcp://127.0.0.1:$deadPort failed: Connection refused',
        );

        debugPrint(
          '[353_STAGE] cycle1_resume pausesDuringBg=${player.directPauseCalls - pausesBeforeBg}',
        );
        _sendLifecycle(tester, const <AppLifecycleState>[
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]);
        await _settle(tester, rounds: 14);

        player.advanceClock(const Duration(seconds: 30));
        await _settle(tester, rounds: 4);

        final iconAfterResume = _readFullscreenPlayButtonIcon(tester);
        final hasCharlieAfterResume = find.textContaining('Charlie').evaluate().isNotEmpty;
        final hasBravoStillFrozen = find.textContaining('Bravo').evaluate().isNotEmpty;
        debugPrint(
          '[353_STAGE] cycle1_post_resume enginePlaying=${engine.currentState.isPlaying} '
          'engineUri=${engine.currentState.sourceUri} '
          'fsIcon=$iconAfterResume hasCharlie=$hasCharlieAfterResume '
          'hasBravoFrozen=$hasBravoStillFrozen '
          'pausesDuringBg=${player.directPauseCalls - pausesBeforeBg}',
        );

        // With backgroundPlayback=true, media_kit_video Video MUST NOT forcibly
        // call player.pause() behind AudioFocusCoordinator's back.
        expect(
          player.directPauseCalls,
          pausesBeforeBg,
          reason: 'Video widget must not bypass backgroundPlayback=true and pause on background',
        );

        // Video auto-resumed on rebound port: fullscreen bottom bar MUST show
        // pause icon (playing=true) AND subtitles MUST advance with position!
        expect(engine.currentState.isPlaying, isTrue);
        expect(iconAfterResume, EchoV6IconKind.pause);
        expect(
          hasCharlieAfterResume,
          isTrue,
          reason: 'Fullscreen subtitle must advance to cue 2 at 30s after foreground resume',
        );

        // Tapping bottom bar play/pause in fullscreen MUST actually pause!
        await tester.tap(
          find.descendant(
            of: find.byType(FullscreenPlayerOverlay),
            matching: find.byKey(const ValueKey<String>('player_scrubber_play_btn')),
          ),
        );
        await _settle(tester, rounds: 4);
        expect(engine.currentState.isPlaying, isFalse);
        expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.play);

        // Cycle 2: User-initiated PAUSE -> background -> foreground MUST stay paused!
        _sendLifecycle(tester, const <AppLifecycleState>[
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]);
        await _settle(tester, rounds: 14);
        expect(engine.currentState.isPlaying, isFalse);
        expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.play);
        expect(find.textContaining('Charlie'), findsOneWidget);

        // Resume manually from fullscreen bottom bar -> Cycle 3 playing -> bg -> fg.
        await tester.tap(
          find.descendant(
            of: find.byType(FullscreenPlayerOverlay),
            matching: find.byKey(const ValueKey<String>('player_scrubber_play_btn')),
          ),
        );
        await _settle(tester, rounds: 4);
        expect(engine.currentState.isPlaying, isTrue);
        expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.pause);

        _sendLifecycle(tester, const <AppLifecycleState>[
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]);
        await _settle(tester, rounds: 14);
        expect(engine.currentState.isPlaying, isTrue);
        expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.pause);
        player.advanceClock(const Duration(seconds: 50));
        await _settle(tester, rounds: 4);
        expect(find.textContaining('Delta'), findsOneWidget);

        // Exit fullscreen cleanly even after multiple proxy rebinds!
        debugPrint('[353_STAGE] cycle3_exit_fullscreen');
        await tester.tap(
          find.descendant(
            of: find.byType(FullscreenPlayerOverlay),
            matching: find.byKey(const ValueKey<String>('player_fullscreen_exit_btn')),
          ),
        );
        await _settle(tester, rounds: 8);
        expect(find.byType(FullscreenPlayerOverlay), findsNothing);
        expect(transport.renderSurface.isFullscreen, isFalse);
        expect(engine.currentState.isPlaying, isTrue);

        // Re-enter fullscreen after exit and confirm still synced.
        await tester.tap(find.byType(MediaKitVideoSurfaceWidget));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey<String>('player_fullscreen_btn')));
        await _settle(tester, rounds: 6);
        expect(find.byType(FullscreenPlayerOverlay), findsOneWidget);
        expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.pause);
        expect(find.textContaining('Delta'), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        container.dispose();
        await tester.runAsync(() async {
          await proxy.dispose();
          await transport.dispose();
          await audioBridge.dispose();
        });
      }
    },
  );

  testWidgets(
    'Issue #353 SMB iPad with backgroundPlayback=false pauses cleanly on background, stays paused on foreground, and resumes all controls + subtitles on manual play',
    timeout: const Timeout(Duration(seconds: 25)),
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeBytes = Uint8List.fromList(List<int>.generate(4096, (i) => i % 251));
      final boundServers = <HttpServer>[];
      final proxy = LocalVfsStreamProxy(
        bindServer: (address, port) async {
          final srv = await HttpServer.bind(address, port);
          boundServers.add(srv);
          return srv;
        },
      );
      final player = _LifecycleTestPlayer();
      final transport = MediaKitEngineAdapter(
        player: player,
        videoController: _LifecycleTestVideoController(player),
        thumbnailPort: _SpyThumbPort(),
        throttleInterval: Duration.zero,
        setNativeOutputSizeOverride: (_, __) async {},
      );
      final audioBridge = FakeAudioSessionBridge();
      final container = ProviderContainer(
        overrides: <Override>[
          ...buildRootProviderOverrides(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            database: db,
            storageBundle: storageBundle,
            initialActiveLibraryId: StudyLibraryId.en,
            storageRoot: tempDir,
            playbackTransport: transport,
            audioSessionBridge: audioBridge,
            hostOs: HostOperatingSystem.ios,
            hostFormFactor: DeviceFormFactor.tablet,
            seedBundledDemo: false,
            animateDictationBreathing: false,
          ),
          playerBackgroundPlaybackProvider.overrideWith((_) => false),
          localVfsStreamProxyProvider.overrideWithValue(proxy),
          smbEnableWindowsUncProvider.overrideWithValue(false),
          vfsAdapterFactoryProvider.overrideWithValue(
            (_, __) => _FakeSmbAdapter(fakeBytes),
          ),
        ],
      );

      try {
        await seedSmbEpisodeWithSubtitles(
          mediaId: 'smb_ipad_bg_off',
          title: 'SMB iPad BG Off',
          srtText: _testSrtContent,
          container: container,
        );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const EchoApp(),
          ),
        );
        await _settle(tester, rounds: 10);

        await tester.tap(find.byKey(const ValueKey<String>('library_card_smb_ipad_bg_off')));
        await _settle(tester, rounds: 10);
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settle(tester, rounds: 12);

        final engine = container.read(playerMediaEngineProvider);
        await engine.play();
        player.advanceClock(const Duration(seconds: 12));
        await tester.pump();

        await tester.tap(find.byType(MediaKitVideoSurfaceWidget));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey<String>('player_fullscreen_btn')));
        await _settle(tester, rounds: 6);
        expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.pause);
        expect(find.textContaining('Bravo'), findsOneWidget);

        // Background with backgroundPlayback=false -> AudioFocusCoordinator pauses.
        _sendLifecycle(tester, const <AppLifecycleState>[
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]);
        await _settle(tester, rounds: 6);
        expect(engine.currentState.isPlaying, isFalse);
        final pausedFsOverlay = tester.widget<FullscreenPlayerOverlay>(
          find.byType(FullscreenPlayerOverlay),
        );
        expect(
          container
              .read(intensivePlayerControllerProvider(pausedFsOverlay.request))
              .playback
              .isPlaying,
          isFalse,
          reason:
              'Controller state must flip to paused immediately in background (while Flutter frames are suspended)',
        );

        // Foreground resume -> stays paused consistently across video/subtitles/bar.
        _sendLifecycle(tester, const <AppLifecycleState>[
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]);
        await _settle(tester, rounds: 14);
        expect(engine.currentState.isPlaying, isFalse);
        expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.play);
        expect(find.textContaining('Bravo'), findsOneWidget);

        // Manual Play in fullscreen bottom bar resumes playback + subtitles.
        await tester.tap(
          find.descendant(
            of: find.byType(FullscreenPlayerOverlay),
            matching: find.byKey(const ValueKey<String>('player_scrubber_play_btn')),
          ),
        );
        await _settle(tester, rounds: 4);
        expect(engine.currentState.isPlaying, isTrue);
        expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.pause);
        player.advanceClock(const Duration(seconds: 30));
        await _settle(tester, rounds: 4);
        expect(find.textContaining('Charlie'), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        container.dispose();
        await tester.runAsync(() async {
          await proxy.dispose();
          await transport.dispose();
          await audioBridge.dispose();
        });
      }
    },
  );

  testWidgets(
    'Issue #353 Local and WebDAV fullscreen lifecycle: playing vs intentional pause + native state reconciliation on resumed (iPhone portrait & Windows desktop)',
    timeout: const Timeout(Duration(seconds: 25)),
    (tester) async {
      final localFile = File(
        '${tempDir.path}${Platform.pathSeparator}local_353.mp4',
      )..writeAsBytesSync(const <int>[0, 1, 2, 3], flush: true);

      for (final cfg in <({
        String id,
        String scheme,
        String uri,
        String? connId,
        HostOperatingSystem os,
        DeviceFormFactor formFactor,
        Size size,
        bool bgPlayback,
      })>[
        (
          id: 'local_ios_portrait',
          scheme: 'local',
          uri: localFile.path,
          connId: null,
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.phone,
          size: const Size(390, 844),
          bgPlayback: true,
        ),
        (
          id: 'webdav_win_desktop',
          scheme: 'webdav',
          uri: 'https://dav.example.test/media/webdav_353.mp4',
          connId: 'conn_webdav_353',
          os: HostOperatingSystem.windows,
          formFactor: DeviceFormFactor.desktop,
          size: const Size(1280, 800),
          bgPlayback: false,
        ),
      ]) {
        debugPrint('[353_STAGE] matrix_case=${cfg.id}');
        await tester.binding.setSurfaceSize(cfg.size);

        final player = _LifecycleTestPlayer();
        final transport = MediaKitEngineAdapter(
          player: player,
          videoController: _LifecycleTestVideoController(player),
          thumbnailPort: _SpyThumbPort(),
          throttleInterval: Duration.zero,
          setNativeOutputSizeOverride: (_, __) async {},
        );
        final audioBridge = FakeAudioSessionBridge();
        final container = ProviderContainer(
          overrides: <Override>[
            ...buildRootProviderOverrides(
              dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
              database: db,
              storageBundle: storageBundle,
              initialActiveLibraryId: StudyLibraryId.en,
              storageRoot: tempDir,
              playbackTransport: transport,
              audioSessionBridge: audioBridge,
              hostOs: cfg.os,
              hostFormFactor: cfg.formFactor,
              seedBundledDemo: false,
              animateDictationBreathing: false,
            ),
            playerBackgroundPlaybackProvider.overrideWith((_) => cfg.bgPlayback),
          ],
        );

        try {
          await seedLocalOrWebDavMedia(
            mediaId: cfg.id,
            title: 'Title ${cfg.id}',
            sourceScheme: cfg.scheme,
            sourceUri: cfg.uri,
            srtText: _testSrtContent,
            container: container,
            remoteConnectionId: cfg.connId,
          );
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const EchoApp(),
            ),
          );
          await _settle(tester, rounds: 10);

          await tester.tap(find.byKey(ValueKey<String>('library_card_${cfg.id}')));
          await _settle(tester, rounds: 10);
          await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
          await _settle(tester, rounds: 12);

          final engine = container.read(playerMediaEngineProvider);
          await engine.play();
          player.advanceClock(const Duration(seconds: 12));
          await tester.pump();

          if (cfg.formFactor == DeviceFormFactor.desktop) {
            final mouse =
                await tester.createGesture(kind: PointerDeviceKind.mouse);
            await mouse.addPointer(location: Offset.zero);
            addTearDown(mouse.removePointer);
            await mouse.moveTo(
              tester.getCenter(find.byType(MediaKitVideoSurfaceWidget)),
            );
            await tester.pump();
          } else {
            await tester.tap(find.byType(MediaKitVideoSurfaceWidget));
            await tester.pump();
          }
          await tester.tap(find.byKey(const ValueKey<String>('player_fullscreen_btn')));
          await _settle(tester, rounds: 6);
          expect(find.byType(FullscreenPlayerOverlay), findsOneWidget);
          expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.pause);
          expect(find.textContaining('Bravo'), findsOneWidget);

          _sendLifecycle(tester, const <AppLifecycleState>[
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
          ]);
          await _settle(tester, rounds: 4);

          if (cfg.bgPlayback) {
            expect(engine.currentState.isPlaying, isTrue);
            // Simulate background native progress without stream emission;
            // foreground resumed must reconcile both position & subtitle.
            player.setNativeStateSilent(
              playing: true,
              position: const Duration(seconds: 31),
            );
            _sendLifecycle(tester, const <AppLifecycleState>[
              AppLifecycleState.hidden,
              AppLifecycleState.inactive,
              AppLifecycleState.resumed,
            ]);
            await _settle(tester, rounds: 6);
            expect(engine.currentState.isPlaying, isTrue);
            expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.pause);
            expect(find.textContaining('Charlie'), findsOneWidget);
          } else {
            expect(engine.currentState.isPlaying, isFalse);
            _sendLifecycle(tester, const <AppLifecycleState>[
              AppLifecycleState.hidden,
              AppLifecycleState.inactive,
              AppLifecycleState.resumed,
            ]);
            await _settle(tester, rounds: 6);
            expect(engine.currentState.isPlaying, isFalse);
            expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.play);
          }

          // Intentional pause -> bg -> fg MUST stay paused.
          if (engine.currentState.isPlaying) {
            await engine.pause();
            await _settle(tester, rounds: 4);
          }
          _sendLifecycle(tester, const <AppLifecycleState>[
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
            AppLifecycleState.hidden,
            AppLifecycleState.inactive,
            AppLifecycleState.resumed,
          ]);
          await _settle(tester, rounds: 6);
          expect(engine.currentState.isPlaying, isFalse);
          expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.play);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          container.dispose();
          await tester.runAsync(() async {
            await transport.dispose();
            await audioBridge.dispose();
          });
        }
      }
      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets(
    'Issue #353 fullscreen audio interruption and route loss during background MUST NOT auto-resume on foreground; manual play restores sync',
    timeout: const Timeout(Duration(seconds: 25)),
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(844, 390));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeBytes = Uint8List.fromList(List<int>.generate(4096, (i) => i % 251));
      final proxy = LocalVfsStreamProxy(
        bindServer: (address, port) => HttpServer.bind(address, port),
      );
      final player = _LifecycleTestPlayer();
      final transport = MediaKitEngineAdapter(
        player: player,
        videoController: _LifecycleTestVideoController(player),
        thumbnailPort: _SpyThumbPort(),
        throttleInterval: Duration.zero,
        setNativeOutputSizeOverride: (_, __) async {},
      );
      final audioBridge = FakeAudioSessionBridge();
      final container = ProviderContainer(
        overrides: <Override>[
          ...buildRootProviderOverrides(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            database: db,
            storageBundle: storageBundle,
            initialActiveLibraryId: StudyLibraryId.en,
            storageRoot: tempDir,
            playbackTransport: transport,
            audioSessionBridge: audioBridge,
            hostOs: HostOperatingSystem.ios,
            hostFormFactor: DeviceFormFactor.phone,
            seedBundledDemo: false,
            animateDictationBreathing: false,
          ),
          playerBackgroundPlaybackProvider.overrideWith((_) => true),
          localVfsStreamProxyProvider.overrideWithValue(proxy),
          smbEnableWindowsUncProvider.overrideWithValue(false),
          vfsAdapterFactoryProvider.overrideWithValue(
            (_, __) => _FakeSmbAdapter(fakeBytes),
          ),
        ],
      );

      try {
        await seedSmbEpisodeWithSubtitles(
          mediaId: 'smb_interrupt_353',
          title: 'SMB Interrupt 353',
          srtText: _testSrtContent,
          container: container,
        );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const EchoApp(),
          ),
        );
        await _settle(tester, rounds: 10);

        await tester.tap(find.byKey(const ValueKey<String>('library_card_smb_interrupt_353')));
        await _settle(tester, rounds: 10);
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settle(tester, rounds: 12);

        final engine = container.read(playerMediaEngineProvider);
        await engine.play();
        player.advanceClock(const Duration(seconds: 12));
        await tester.pump();

        await tester.tap(find.byType(MediaKitVideoSurfaceWidget));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey<String>('player_fullscreen_btn')));
        await _settle(tester, rounds: 6);
        expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.pause);

        // Background + OS audio interruption (e.g. incoming call) -> interruptionEnded -> foreground.
        _sendLifecycle(tester, const <AppLifecycleState>[
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]);
        await _settle(tester, rounds: 4);
        audioBridge.emitSessionEvent(
          const AudioSessionEvent(
            kind: AudioSessionEventKind.interruptionBegan,
            message: '系统音频会话已中断',
          ),
        );
        await _settle(tester, rounds: 4);
        expect(engine.currentState.isPlaying, isFalse);

        audioBridge.emitSessionEvent(
          const AudioSessionEvent(
            kind: AudioSessionEventKind.interruptionEnded,
            message: '系统音频中断已结束',
          ),
        );
        await _settle(tester, rounds: 4);

        _sendLifecycle(tester, const <AppLifecycleState>[
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]);
        await _settle(tester, rounds: 14);
        // MUST NOT auto-resume after interruption!
        expect(engine.currentState.isPlaying, isFalse);
        expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.play);

        // Manual resume works and advances subtitles.
        await tester.tap(
          find.descendant(
            of: find.byType(FullscreenPlayerOverlay),
            matching: find.byKey(const ValueKey<String>('player_scrubber_play_btn')),
          ),
        );
        await _settle(tester, rounds: 4);
        expect(engine.currentState.isPlaying, isTrue);
        expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.pause);

        // Route loss (headphone unplugged) while backgrounded also must NOT auto-resume.
        _sendLifecycle(tester, const <AppLifecycleState>[
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]);
        await _settle(tester, rounds: 4);
        audioBridge.emitSessionEvent(
          const AudioSessionEvent(
            kind: AudioSessionEventKind.routeChanged,
            routeReason: AudioRouteChangeReason.oldDeviceUnavailable,
          ),
        );
        await _settle(tester, rounds: 4);
        expect(engine.currentState.isPlaying, isFalse);

        _sendLifecycle(tester, const <AppLifecycleState>[
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]);
        await _settle(tester, rounds: 14);
        expect(engine.currentState.isPlaying, isFalse);
        expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.play);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        container.dispose();
        await tester.runAsync(() async {
          await proxy.dispose();
          await transport.dispose();
          await audioBridge.dispose();
        });
      }
    },
  );

  testWidgets(
    'Issue #353 media switch while in fullscreen rebinds overlay to new episode subtitles and controls cleanly',
    timeout: const Timeout(Duration(seconds: 25)),
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(844, 390));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final player = _LifecycleTestPlayer();
      final transport = MediaKitEngineAdapter(
        player: player,
        videoController: _LifecycleTestVideoController(player),
        thumbnailPort: _SpyThumbPort(),
        throttleInterval: Duration.zero,
        setNativeOutputSizeOverride: (_, __) async {},
      );
      final audioBridge = FakeAudioSessionBridge();
      final container = ProviderContainer(
        overrides: <Override>[
          ...buildRootProviderOverrides(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            database: db,
            storageBundle: storageBundle,
            initialActiveLibraryId: StudyLibraryId.en,
            storageRoot: tempDir,
            playbackTransport: transport,
            audioSessionBridge: audioBridge,
            hostOs: HostOperatingSystem.ios,
            hostFormFactor: DeviceFormFactor.phone,
            seedBundledDemo: false,
            animateDictationBreathing: false,
          ),
        ],
      );

      try {
        final ep1File = File(
          '${tempDir.path}${Platform.pathSeparator}ep1_353.mp4',
        )..writeAsBytesSync(const <int>[0, 1, 2, 3], flush: true);
        final ep2File = File(
          '${tempDir.path}${Platform.pathSeparator}ep2_353.mp4',
        )..writeAsBytesSync(const <int>[4, 5, 6, 7], flush: true);
        await seedLocalOrWebDavMedia(
          mediaId: 'ep1_switch_353',
          title: 'Series Ep 1',
          sourceScheme: 'local',
          sourceUri: ep1File.path,
          srtText: _testSrtContent,
          container: container,
        );
        await seedLocalOrWebDavMedia(
          mediaId: 'ep2_switch_353',
          title: 'Series Ep 2',
          sourceScheme: 'local',
          sourceUri: ep2File.path,
          srtText: _ep2SrtContent,
          container: container,
        );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const EchoApp(),
          ),
        );
        await _settle(tester, rounds: 10);

        await tester.tap(find.byKey(const ValueKey<String>('library_card_ep1_switch_353')));
        await _settle(tester, rounds: 10);
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settle(tester, rounds: 12);

        final engine = container.read(playerMediaEngineProvider);
        await engine.play();
        player.advanceClock(const Duration(seconds: 12));
        await tester.pump();

        await tester.tap(find.byType(MediaKitVideoSurfaceWidget));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey<String>('player_fullscreen_btn')));
        await _settle(tester, rounds: 6);
        expect(find.byType(FullscreenPlayerOverlay), findsOneWidget);
        expect(find.textContaining('Bravo'), findsOneWidget);

        // Trigger media switch to Episode 2 while fullscreen is open.
        container.read(pendingSourceJumpProvider.notifier).state = (
          mediaId: 'ep2_switch_353',
          timestampMs: 0,
        );
        await _settle(tester, rounds: 12);

        expect(find.byType(FullscreenPlayerOverlay), findsOneWidget);
        expect(find.textContaining('Episode'), findsOneWidget);
        expect(find.textContaining('opening'), findsOneWidget);
        expect(find.textContaining('Bravo'), findsNothing);
        expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.play);

        // Playing Ep 2 in fullscreen updates bottom bar & engine together.
        await tester.tap(
          find.descendant(
            of: find.byType(FullscreenPlayerOverlay),
            matching: find.byKey(const ValueKey<String>('player_scrubber_play_btn')),
          ),
        );
        await _settle(tester, rounds: 4);
        expect(engine.currentState.isPlaying, isTrue);
        expect(_readFullscreenPlayButtonIcon(tester), EchoV6IconKind.pause);

        // Clean exit fullscreen after media switch.
        await tester.tap(
          find.descendant(
            of: find.byType(FullscreenPlayerOverlay),
            matching: find.byKey(const ValueKey<String>('player_fullscreen_exit_btn')),
          ),
        );
        await _settle(tester, rounds: 6);
        expect(find.byType(FullscreenPlayerOverlay), findsNothing);
        expect(transport.renderSurface.isFullscreen, isFalse);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        container.dispose();
        await tester.runAsync(() async {
          await transport.dispose();
          await audioBridge.dispose();
        });
      }
    },
  );

  test(
    'Issue #353 autoPlayOnOpen race at duration=0: videotoolbox_vld hwaccel fallback does not drop play(), while genuine fatal errors still block play()',
    timeout: const Timeout(Duration(seconds: 20)),
    () async {
      final player = _LifecycleTestPlayer(deferDurationOnOpen: true);
      final recoverableLogs = <PlayerLog>[];
      final transport = MediaKitEngineAdapter(
        player: player,
        videoController: _LifecycleTestVideoController(player),
        thumbnailPort: _SpyThumbPort(),
        throttleInterval: Duration.zero,
        setNativeOutputSizeOverride: (_, __) async {},
        onRecoverableLog: recoverableLogs.add,
      );
      final bridge = TransportMediaEngineBridge(transport);
      addTearDown(() async {
        await bridge.dispose();
        await transport.dispose();
      });

      // Deterministic race wrapper: injects a PlayerLog right after open()
      // completes (while duration is still 0) and BEFORE IntensivePlayerController
      // checks `engine.currentState.errorMessage == null` for `autoPlayOnOpen`.
      Future<({bool played, String? errorMessage})> runOpenRace(
        PlayerLog injectedLog,
      ) async {
        final playCountBefore = player.directPlayCalls;
        final controller = IntensivePlayerController(
          engine: _PostOpenLogInjectingEngine(
            delegate: bridge,
            onAfterOpen: () async {
              player._log.add(injectedLog);
              await Future<void>.delayed(Duration.zero);
            },
          ),
          request: const PlayerLaunchRequest(
            mediaId: 'vt_race_353',
            title: 'VT Race 353',
            sourceScheme: 'smb',
            sourceUri: 'http://127.0.0.1:50992/token/1/issue353_ep1.mp4',
            initialPositionMs: 6800,
            autoPlayOnOpen: true,
            cues: <PlayerCueItem>[],
          ),
        );
        try {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          return (
            played: player.directPlayCalls > playCountBefore,
            errorMessage: transport.currentState.errorMessage,
          );
        } finally {
          controller.dispose();
        }
      }

      // 1. Positive case: exact videotoolbox_vld hwaccel fallback at duration=0
      // must NOT set errorMessage and MUST NOT cause autoPlayOnOpen to drop play().
      final vtOutcome = await runOpenRace(
        const PlayerLog(
          prefix: 'ffmpeg/video',
          level: 'error',
          text:
              'h264: Failed setup for format videotoolbox_vld: hwaccel initialisation returned error.',
        ),
      );
      expect(vtOutcome.errorMessage, isNull);
      expect(
        vtOutcome.played,
        isTrue,
        reason:
            'videotoolbox_vld hwaccel fallback at duration=0 must NOT drop autoPlayOnOpen play()',
      );
      expect(recoverableLogs, hasLength(1));

      // 2. Negative control: real fatal decoder error at the exact same
      // duration=0 boundary MUST still surface errorMessage and block autoPlayOnOpen.
      final fatalOutcome = await runOpenRace(
        const PlayerLog(
          prefix: 'ffmpeg/video',
          level: 'error',
          text: 'h264: Invalid data found when processing input',
        ),
      );
      expect(
        fatalOutcome.errorMessage,
        'h264: Invalid data found when processing input',
      );
      expect(
        fatalOutcome.played,
        isFalse,
        reason: 'True fatal error at duration=0 MUST still block autoPlayOnOpen',
      );
    },
  );
}

final class _PostOpenLogInjectingEngine implements IMediaEngine {
  _PostOpenLogInjectingEngine({
    required this.delegate,
    required this.onAfterOpen,
  });

  final IMediaEngine delegate;
  final Future<void> Function() onAfterOpen;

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
  }) async {
    final res = await delegate.open(
      uri,
      initialPosition: initialPosition,
      httpHeaders: httpHeaders,
    );
    await onAfterOpen();
    return res;
  }

  @override
  Future<Result<void, EchoError>> play() => delegate.play();

  @override
  Future<Result<void, EchoError>> pause() => delegate.pause();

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
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end) =>
      delegate.setAbLoop(start, end);

  @override
  Future<Result<void, EchoError>> clearAbLoop() => delegate.clearAbLoop();

  @override
  Future<Result<CapturedFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) =>
      delegate.captureCurrentFrame(maxWidth: maxWidth);

  @override
  Future<void> dispose() => delegate.dispose();
}
