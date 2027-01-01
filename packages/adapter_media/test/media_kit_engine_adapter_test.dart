import 'dart:async';

import 'package:adapter_media/adapter_media.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

final class _FakeNativePlatform extends Fake implements PlatformPlayer {
  _FakeNativePlatform(this._events);

  final List<String> _events;
  final List<({String name, String value})> propertyCalls =
      <({String name, String value})>[];

  Future<void> setProperty(String name, String value) async {
    propertyCalls.add((name: name, value: value));
    _events.add('setProperty:$name=$value');
  }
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

final class _FakePlayer extends Fake implements Player {
  _FakePlayer()
      : _playing = StreamController<bool>.broadcast(),
        _completed = StreamController<bool>.broadcast(),
        _duration = StreamController<Duration>.broadcast(),
        _rate = StreamController<double>.broadcast(),
        _tracks = StreamController<Tracks>.broadcast(),
        _position = StreamController<Duration>.broadcast(),
        _videoParams = StreamController<VideoParams>.broadcast(),
        _log = StreamController<PlayerLog>.broadcast(),
        _width = StreamController<int?>.broadcast(),
        _height = StreamController<int?>.broadcast() {
    _platform = _FakeNativePlatform(events);
  }

  final List<String> events = <String>[];
  late final _FakeNativePlatform _platform;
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

  PlayerState _state = const PlayerState();
  Completer<void>? nextOpenGate;
  bool throwOnNextOpen = false;
  bool silentPlayNext = false;
  final List<Completer<void>> openGates = <Completer<void>>[];
  final List<String> openedUris = <String>[];

  @override
  PlatformPlayer? get platform => _platform;

  _FakeNativePlatform get fakePlatform => _platform;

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

  void emitCompleted(bool completed) {
    _state = _state.copyWith(completed: completed);
    _completed.add(completed);
  }

  void setStateSilent({bool? playing, Duration? position, Duration? duration}) {
    _state = _state.copyWith(
      playing: playing ?? _state.playing,
      position: position ?? _state.position,
      duration: duration ?? _state.duration,
    );
  }

  void emitVideoParams(VideoParams params) {
    _state = _state.copyWith(videoParams: params);
    _videoParams.add(params);
  }

  void setVideoParamsSilent(VideoParams params) {
    _state = _state.copyWith(videoParams: params);
  }

  void emitPlaying(bool playing) {
    _state = _state.copyWith(playing: playing);
    _playing.add(playing);
  }

  void emitTracks(List<AudioTrack> audio, {AudioTrack? active}) {
    final activeTrack =
        active ?? (audio.isNotEmpty ? audio.first : AudioTrack.no());
    final tracks = Tracks(audio: audio);
    _state = _state.copyWith(
      tracks: tracks,
      track: Track(audio: activeTrack, subtitle: SubtitleTrack.no()),
    );
    _tracks.add(tracks);
  }

  void emitDuration(Duration duration) {
    _state = _state.copyWith(duration: duration);
    _duration.add(duration);
  }

  void emitPosition(Duration position) {
    _state = _state.copyWith(position: position);
    _position.add(position);
  }

  void emitLog(PlayerLog log) {
    _log.add(log);
  }

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    final media = playable as Media;
    events.add('open:${media.uri}');
    openedUris.add(media.uri);
    final shouldThrow = throwOnNextOpen;
    throwOnNextOpen = false;
    final gate = nextOpenGate;
    nextOpenGate = null;
    if (gate != null) {
      openGates.add(gate);
      await gate.future;
    }
    if (shouldThrow) {
      throw StateError('simulated open failure');
    }
    _state = _state.copyWith(
      tracks: const Tracks(),
      track: Track(audio: AudioTrack.no(), subtitle: SubtitleTrack.no()),
      duration: Duration.zero,
      playing: false,
    );
  }

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    _state = _state.copyWith(
      track: _state.track.copyWith(subtitle: track),
    );
  }

  @override
  Future<void> play() async {
    _state = _state.copyWith(playing: true);
    if (silentPlayNext) {
      silentPlayNext = false;
      return;
    }
    _playing.add(true);
  }

  @override
  Future<void> pause() async {
    _state = _state.copyWith(playing: false);
    _playing.add(false);
  }

  @override
  Future<void> stop() async {
    _state = _state.copyWith(playing: false);
    _playing.add(false);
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

final class _FakeVideoController extends Fake implements VideoController {
  _FakeVideoController([this._player]);

  final Player? _player;

  @override
  Player get player => _player!;

  @override
  final ValueNotifier<PlatformVideoController?> notifier =
      ValueNotifier<PlatformVideoController?>(null);

  @override
  final ValueNotifier<Rect?> rect = ValueNotifier<Rect?>(null);

  @override
  final ValueNotifier<int?> id = ValueNotifier<int?>(null);
}

final class _SpyThumbPort extends Fake implements FrameThumbnailPort {
  @override
  Future<void> dispose() async {}
}

void main() {
  test(
    'MediaKitEngineAdapter.open clears stale tracks immediately, ignores in-flight stale events, and prevents superseded open from clobbering newer media',
    () async {
      final player = _FakePlayer();
      final adapter = MediaKitEngineAdapter(
        player: player,
        videoController: _FakeVideoController(),
        thumbnailPort: _SpyThumbPort(),
      );
      addTearDown(adapter.dispose);

      final emitted = <PlaybackTransportState>[];
      final sub = adapter.stateStream.listen(emitted.add);
      addTearDown(sub.cancel);

      final mediaA = MediaSourceHandle(
        uri: 'file:///media_a_dual_audio.mkv',
        scheme: MediaSourceScheme.local,
      );
      final mediaB = MediaSourceHandle(
        uri: 'file:///media_b_no_subs.mp4',
        scheme: MediaSourceScheme.local,
      );
      final mediaC = MediaSourceHandle(
        uri: 'file:///media_c_final.mp4',
        scheme: MediaSourceScheme.local,
      );

      // Load Media A with dual audio tracks.
      await adapter.open(mediaA);
      player.emitDuration(const Duration(seconds: 60));
      player.emitTracks(const <AudioTrack>[
        AudioTrack('1', 'English 440Hz', 'eng'),
        AudioTrack('2', 'Japanese 880Hz', 'jpn'),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(adapter.currentState.audioTracks, hasLength(2));
      expect(adapter.currentState.activeAudioTrackId, '1');

      // Start opening Media B, paused mid-open.
      emitted.clear();
      final gateB = Completer<void>();
      player.nextOpenGate = gateB;
      final openBFuture = adapter.open(mediaB);

      // Immediately after open(B) starts, state must already switch to B with
      // cleared tracks and active audio track config.
      expect(adapter.currentState.source?.uri, mediaB.uri);
      expect(adapter.currentState.audioTracks, isEmpty);
      expect(adapter.currentState.activeAudioTrackId, isNull);
      expect(adapter.currentState.activeTrackConfig, isNull);
      expect(adapter.currentState.duration, Duration.zero);

      // Stale events from A arriving while B is still opening must be ignored.
      player.emitTracks(const <AudioTrack>[
        AudioTrack('1', 'English 440Hz', 'eng'),
        AudioTrack('2', 'Japanese 880Hz', 'jpn'),
      ]);
      player.emitDuration(const Duration(seconds: 60));
      await Future<void>.delayed(Duration.zero);
      expect(
        emitted.where((s) => s.source?.uri == mediaB.uri && s.audioTracks.isNotEmpty),
        isEmpty,
      );

      // Supersede B with C before B finishes opening.
      final gateC = Completer<void>();
      player.nextOpenGate = gateC;
      final openCFuture = adapter.open(mediaC);

      // B completes late — must report cancelled and NOT overwrite C's source.
      gateB.complete();
      final openBRes = await openBFuture;
      expect(openBRes.errorOrNull?.code, EchoErrorCode.cancelled);
      expect(adapter.currentState.source?.uri, mediaC.uri);

      // Transport track mutations while C is opening must be rejected as cancelled.
      final applyWhileOpening = await adapter.applyAudioTrackConfig(
        AudioTrackConfig(trackId: '1', gainDb: 2),
      );
      expect(applyWhileOpening.errorOrNull?.code, EchoErrorCode.cancelled);

      // Another stale track emission while C is still opening must be ignored.
      player.emitTracks(const <AudioTrack>[
        AudioTrack('1', 'English 440Hz', 'eng'),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(adapter.currentState.audioTracks, isEmpty);

      // C finishes opening, then emits its real track.
      gateC.complete();
      final openCRes = await openCFuture;
      expect(openCRes.isOk, isTrue);
      player.emitTracks(const <AudioTrack>[
        AudioTrack('1', 'Main Dialogue', 'eng'),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(adapter.currentState.source?.uri, mediaC.uri);
      expect(adapter.currentState.audioTracks.map((t) => t.title), <String>[
        'Main Dialogue',
      ]);

      // Failed open blocks stale tracks until a later successful open().
      player.throwOnNextOpen = true;
      final failedRes = await adapter.open(mediaB);
      expect(failedRes.isErr, isTrue);
      player.emitTracks(const <AudioTrack>[
        AudioTrack('1', 'Stale After Fail', 'eng'),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(adapter.currentState.audioTracks, isEmpty);

      // 'auto' active track id normalizes to null.
      await adapter.open(mediaC);
      player.emitTracks(
        const <AudioTrack>[AudioTrack('1', 'Main Dialogue', 'eng')],
        active: AudioTrack.auto(),
      );
      await Future<void>.delayed(Duration.zero);
      expect(adapter.currentState.activeAudioTrackId, isNull);
    },
  );

  group('MediaKitEngineAdapter file-cache warning & real error handling (#129)',
      () {
    test(
      'sets cache-on-disk=no before open, ignores recoverable Failed to create file cache log, keeps watchdog armed, and still surfaces real errors',
      () async {
        final player = _FakePlayer();
        final recoverableLogs = <PlayerLog>[];
        final adapter = MediaKitEngineAdapter(
          player: player,
          videoController: _FakeVideoController(),
          thumbnailPort: _SpyThumbPort(),
          loadWatchdogDelay: const Duration(milliseconds: 120),
          onRecoverableLog: recoverableLogs.add,
        );
        addTearDown(adapter.dispose);

        final streamMedia = MediaSourceHandle(
          uri: 'http://127.0.0.1:41234/token/1/episode.mp4',
          scheme: MediaSourceScheme.stream,
        );

        final openRes = await adapter.open(streamMedia);
        expect(openRes.isOk, isTrue);

        // Verify cache-on-disk=no and network-timeout=20 were applied strictly
        // before player.open().
        final cacheIdx = player.events.indexOf('setProperty:cache-on-disk=no');
        final timeoutIdx =
            player.events.indexOf('setProperty:network-timeout=20');
        final openIdx = player.events.indexOf('open:${streamMedia.uri}');
        expect(cacheIdx, greaterThanOrEqualTo(0));
        expect(timeoutIdx, greaterThanOrEqualTo(0));
        expect(openIdx, greaterThan(cacheIdx));
        expect(openIdx, greaterThan(timeoutIdx));

        // Recoverable disk-cache fallback log while duration is still 0 must
        // neither surface as an error banner nor cancel the load watchdog.
        player.emitLog(
          const PlayerLog(
            prefix: 'cache',
            level: 'error',
            text: '  Failed to create file cache.\n',
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(adapter.currentState.errorMessage, isNull);
        expect(recoverableLogs, hasLength(1));
        expect(
          recoverableLogs.single.text.trim(),
          'Failed to create file cache.',
        );

        // Because the load watchdog stayed armed, a genuine stall still times out.
        await Future<void>.delayed(const Duration(milliseconds: 160));
        expect(
          adapter.currentState.errorMessage,
          contains('媒体加载超时'),
        );

        // Happy path: when duration arrives after a recoverable cache log,
        // the watchdog is cancelled cleanly and errorMessage stays null.
        await adapter.open(streamMedia);
        player.emitLog(
          const PlayerLog(
            prefix: 'cache',
            level: 'error',
            text: 'Failed to create file cache.',
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        player.emitDuration(const Duration(minutes: 55, seconds: 44));
        await Future<void>.delayed(const Duration(milliseconds: 160));
        expect(adapter.currentState.duration, const Duration(minutes: 55, seconds: 44));
        expect(adapter.currentState.errorMessage, isNull);
      },
    );

    test(
      'never hides real mpv playback errors or breaks when onRecoverableLog throws',
      () async {
        final player = _FakePlayer();
        final adapter = MediaKitEngineAdapter(
          player: player,
          videoController: _FakeVideoController(),
          thumbnailPort: _SpyThumbPort(),
          loadWatchdogDelay: const Duration(seconds: 10),
          onRecoverableLog: (_) => throw StateError('logger failure'),
        );
        addTearDown(adapter.dispose);

        final localMedia = MediaSourceHandle(
          uri: 'file:///broken.mkv',
          scheme: MediaSourceScheme.local,
        );

        for (final realError in const <PlayerLog>[
          PlayerLog(
            prefix: 'ffmpeg',
            level: 'error',
            text: 'tcp: Connection to tcp://127.0.0.1:55560 failed: Connection refused',
          ),
          PlayerLog(
            prefix: 'cplayer',
            level: 'error',
            text: 'Failed to recognize file format.',
          ),
          PlayerLog(
            prefix: 'file',
            level: 'error',
            text: 'Cannot open file: No such file or directory',
          ),
          PlayerLog(
            prefix: 'ao',
            level: 'error',
            text: 'Could not open/initialize audio device -> no sound.',
          ),
        ]) {
          await adapter.open(localMedia);
          player.emitLog(
            const PlayerLog(
              prefix: 'demux',
              level: 'error',
              text: 'Failed to create file cache.',
            ),
          );
          await Future<void>.delayed(Duration.zero);
          expect(adapter.currentState.errorMessage, isNull);

          player.emitLog(realError);
          await Future<void>.delayed(Duration.zero);
          expect(adapter.currentState.errorMessage, realError.text);
        }
      },
    );

    test(
      'surfaces mid-playback loopback 127.0.0.1 Connection refused even after duration > 0 (#128)',
      () async {
        final player = _FakePlayer();
        final adapter = MediaKitEngineAdapter(
          player: player,
          videoController: _FakeVideoController(),
          thumbnailPort: _SpyThumbPort(),
          loadWatchdogDelay: const Duration(seconds: 10),
        );
        addTearDown(adapter.dispose);

        await adapter.open(
          MediaSourceHandle(
            uri: 'http://127.0.0.1:57770/token/4/Shameless.S01E01.mkv',
            scheme: MediaSourceScheme.stream,
          ),
        );
        player.emitDuration(const Duration(minutes: 55));
        await Future<void>.delayed(Duration.zero);
        expect(adapter.currentState.duration, const Duration(minutes: 55));
        expect(adapter.currentState.errorMessage, isNull);

        const dropMsg =
            'tcp: Connection to tcp://127.0.0.1:57770 failed: Connection refused';
        player.emitLog(
          const PlayerLog(prefix: 'ffmpeg', level: 'error', text: dropMsg),
        );
        await Future<void>.delayed(Duration.zero);
        expect(adapter.currentState.errorMessage, dropMsg);

        // Buffered position ticks after a mid-playback loopback drop must NOT
        // wipe the error banner or falsely signal recovery.
        player.emitPosition(const Duration(seconds: 12));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(adapter.currentState.errorMessage, dropMsg);
      },
    );

    test(
      'ignores stale loopback port Connection refused logs after opening a rebound URI while still surfacing active-port errors (#128)',
      () async {
        final player = _FakePlayer();
        final diags = <String>[];
        final adapter = MediaKitEngineAdapter(
          player: player,
          videoController: _FakeVideoController(),
          thumbnailPort: _SpyThumbPort(),
          loadWatchdogDelay: const Duration(seconds: 10),
          onDiagnostic: diags.add,
        );
        addTearDown(adapter.dispose);

        await adapter.open(
          MediaSourceHandle(
            uri: 'http://127.0.0.1:58850/tok1/1/Shameless.S01E02.mkv',
            scheme: MediaSourceScheme.stream,
          ),
        );
        await adapter.open(
          MediaSourceHandle(
            uri: 'http://127.0.0.1:58912/tok2/1/Shameless.S01E02.mkv',
            scheme: MediaSourceScheme.stream,
          ),
        );
        player.emitDuration(const Duration(minutes: 55));
        await Future<void>.delayed(Duration.zero);
        expect(adapter.currentState.errorMessage, isNull);

        // Asynchronous libmpv error from the superseded port 58850 must not
        // poison the healthy rebound 58912 playback session.
        player.emitLog(
          const PlayerLog(
            prefix: 'ffmpeg',
            level: 'error',
            text:
                'tcp: Connection to tcp://127.0.0.1:58850 failed: Connection refused',
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(adapter.currentState.errorMessage, isNull);
        expect(
          diags.any(
            (e) =>
                e.contains('mpv_stale_loopback_error_ignored') &&
                e.contains('errPort=58850') &&
                e.contains('activePort=58912'),
          ),
          isTrue,
        );

        // A real failure on the active port 58912 MUST still surface honestly.
        const activeErr =
            'tcp: Connection to tcp://127.0.0.1:58912 failed: Connection refused';
        player.emitLog(
          const PlayerLog(prefix: 'ffmpeg', level: 'error', text: activeErr),
        );
        await Future<void>.delayed(Duration.zero);
        expect(adapter.currentState.errorMessage, activeErr);
      },
    );
  });

  test(
    'MediaKitEngineAdapter resolves videoAspectRatio (aspect -> dw/dh -> w/h) and clears on open',
    () async {
      final player = _FakePlayer();
      final adapter = MediaKitEngineAdapter(
        player: player,
        videoController: _FakeVideoController(),
        thumbnailPort: _SpyThumbPort(),
      );
      addTearDown(adapter.dispose);

      player.emitVideoParams(const VideoParams(w: 1920, h: 1080));
      await Future<void>.delayed(Duration.zero);
      expect(adapter.currentState.videoAspectRatio, closeTo(16 / 9, 0.001));

      player.emitVideoParams(
        const VideoParams(w: 1440, h: 1080, dw: 1920, dh: 1080),
      );
      await Future<void>.delayed(Duration.zero);
      expect(adapter.currentState.videoAspectRatio, closeTo(16 / 9, 0.001));

      player.emitVideoParams(
        const VideoParams(w: 1920, h: 800, dw: 1920, dh: 800, aspect: 2.39),
      );
      await Future<void>.delayed(Duration.zero);
      expect(adapter.currentState.videoAspectRatio, closeTo(2.39, 0.001));

      await adapter.open(
        MediaSourceHandle(
          scheme: MediaSourceScheme.local,
          uri: 'file:///next.mp4',
        ),
      );
      expect(adapter.currentState.videoAspectRatio, isNull);
    },
  );

  group('Pre-play video aspect ratio, rotation, and stale native output size', () {
    test(
      'resolveAspectRatio and resolveDisplaySize handle 9:16, 16:9, rotated displaymatrix, null rotate, 4:3, 1:1, anamorphic SAR, and 2.39:1',
      () {
        // Landscape 16:9
        const p16x9 = VideoParams(w: 960, h: 540, dw: 960, dh: 540, aspect: 16 / 9, rotate: 0);
        expect(MediaKitEngineAdapter.resolveAspectRatio(p16x9), closeTo(16 / 9, 0.001));
        expect(MediaKitEngineAdapter.resolveDisplaySize(p16x9), (width: 960, height: 540));

        // Portrait 9:16 unrotated
        const p9x16 = VideoParams(w: 540, h: 960, dw: 540, dh: 960, aspect: 9 / 16, rotate: 0);
        expect(MediaKitEngineAdapter.resolveAspectRatio(p9x16), closeTo(9 / 16, 0.001));
        expect(MediaKitEngineAdapter.resolveDisplaySize(p9x16), (width: 540, height: 960));

        // Portrait 9:16 stored as 960x540 with displaymatrix rotate=90 / 270 / -90
        for (final deg in <int>[90, 270, -90, -270]) {
          final rotated = VideoParams(
            w: 960,
            h: 540,
            dw: 960,
            dh: 540,
            aspect: 16 / 9,
            rotate: deg,
          );
          expect(
            MediaKitEngineAdapter.resolveAspectRatio(rotated),
            closeTo(9 / 16, 0.001),
            reason: 'rotate=$deg should invert aspect ratio to 9:16',
          );
          expect(
            MediaKitEngineAdapter.resolveDisplaySize(rotated),
            (width: 540, height: 960),
            reason: 'rotate=$deg should swap dw/dh',
          );
        }

        // rotate=180 keeps axes
        const p180 = VideoParams(w: 960, h: 540, dw: 960, dh: 540, aspect: 16 / 9, rotate: 180);
        expect(MediaKitEngineAdapter.resolveAspectRatio(p180), closeTo(16 / 9, 0.001));
        expect(MediaKitEngineAdapter.resolveDisplaySize(p180), (width: 960, height: 540));

        // rotate=null must NOT swap (unlike media_kit_video NativeVideoController bug)
        const pNullRot = VideoParams(w: 540, h: 960, dw: 540, dh: 960, rotate: null);
        expect(MediaKitEngineAdapter.resolveAspectRatio(pNullRot), closeTo(9 / 16, 0.001));
        expect(MediaKitEngineAdapter.resolveDisplaySize(pNullRot), (width: 540, height: 960));

        // 4:3 classic, 1:1 square, anamorphic 16:9 SAR, 2.39:1 ultrawide
        const p4x3 = VideoParams(w: 640, h: 480, dw: 640, dh: 480, aspect: 4 / 3, rotate: 0);
        expect(MediaKitEngineAdapter.resolveAspectRatio(p4x3), closeTo(4 / 3, 0.001));
        expect(MediaKitEngineAdapter.resolveDisplaySize(p4x3), (width: 640, height: 480));

        const p1x1 = VideoParams(w: 540, h: 540, dw: 540, dh: 540, aspect: 1.0, rotate: 0);
        expect(MediaKitEngineAdapter.resolveAspectRatio(p1x1), closeTo(1.0, 0.001));
        expect(MediaKitEngineAdapter.resolveDisplaySize(p1x1), (width: 540, height: 540));

        const pAnamorphic = VideoParams(w: 720, h: 540, dw: 960, dh: 540, rotate: 0);
        expect(MediaKitEngineAdapter.resolveAspectRatio(pAnamorphic), closeTo(16 / 9, 0.001));
        expect(MediaKitEngineAdapter.resolveDisplaySize(pAnamorphic), (width: 960, height: 540));

        const p239 = VideoParams(w: 956, h: 400, dw: 956, dh: 400, aspect: 2.39, rotate: 0);
        expect(MediaKitEngineAdapter.resolveAspectRatio(p239), closeTo(2.39, 0.001));
        expect(MediaKitEngineAdapter.resolveDisplaySize(p239), (width: 956, height: 400));
      },
    );

    test(
      'open resets stale native VideoOutput size BEFORE calling player.open across 16:9 -> 9:16 -> 16:9 -> 4:3 switches',
      () async {
        final player = _FakePlayer();
        final videoController = _FakeVideoController();
        final sizeCalls = <(int?, int?)>[];
        final order = <String>[];
        final adapter = MediaKitEngineAdapter(
          player: player,
          videoController: videoController,
          thumbnailPort: _SpyThumbPort(),
          setNativeOutputSizeOverride: (w, h) async {
            sizeCalls.add((w, h));
            order.add('setSize:${w ?? 'null'}x${h ?? 'null'}');
          },
        );
        addTearDown(adapter.dispose);

        await adapter.open(
          MediaSourceHandle(scheme: MediaSourceScheme.local, uri: 'file:///16x9.mp4'),
        );
        expect(sizeCalls.first, (null, null));
        expect(order.first, 'setSize:nullxnull');
        expect(player.openedUris, isNotEmpty);

        player.emitVideoParams(
          const VideoParams(w: 1920, h: 1080, dw: 1920, dh: 1080, aspect: 16 / 9, rotate: 0),
        );
        await Future<void>.delayed(Duration.zero);
        expect(sizeCalls.last, (1920, 1080));

        sizeCalls.clear();
        await adapter.open(
          MediaSourceHandle(scheme: MediaSourceScheme.local, uri: 'file:///9x16.mp4'),
        );
        // Must clear previous 1920x1080 BEFORE opening 9:16 media!
        expect(sizeCalls.first, (null, null));

        // Even if rotate is null, must sync unswapped (1080, 1920) — NOT (1920, 1080)!
        player.emitVideoParams(
          const VideoParams(w: 1080, h: 1920, dw: 1080, dh: 1920, rotate: null),
        );
        await Future<void>.delayed(Duration.zero);
        expect(adapter.currentState.videoAspectRatio, closeTo(9 / 16, 0.001));
        expect(sizeCalls.last, (1080, 1920));

        // Switch 9:16 -> rotated 9:16 -> 4:3
        sizeCalls.clear();
        await adapter.open(
          MediaSourceHandle(scheme: MediaSourceScheme.local, uri: 'file:///4x3.mp4'),
        );
        expect(sizeCalls.first, (null, null));
        player.setVideoParamsSilent(
          const VideoParams(w: 640, h: 480, dw: 640, dh: 480, aspect: 4 / 3, rotate: 0),
        );
        // Simulate videoParams populated during open before stream event delivered.
        player.emitVideoParams(
          const VideoParams(w: 640, h: 480, dw: 640, dh: 480, aspect: 4 / 3, rotate: 0),
        );
        await Future<void>.delayed(Duration.zero);
        expect(adapter.currentState.videoAspectRatio, closeTo(4 / 3, 0.001));
        expect(sizeCalls.last, (640, 480));
      },
    );

    test(
      'paused texture rect mismatch triggers bounded resync + redraw before playback starts, and stays quiet once matched or playing',
      () async {
        final player = _FakePlayer();
        final videoController = _FakeVideoController();
        final sizeCalls = <(int?, int?)>[];
        var redrawCount = 0;
        final adapter = MediaKitEngineAdapter(
          player: player,
          videoController: videoController,
          thumbnailPort: _SpyThumbPort(),
          setNativeOutputSizeOverride: (w, h) async => sizeCalls.add((w, h)),
          redrawPausedFrameOverride: () async => redrawCount++,
        );
        addTearDown(adapter.dispose);

        await adapter.open(
          MediaSourceHandle(scheme: MediaSourceScheme.local, uri: 'file:///dog_9x16.mp4'),
        );
        // Stale 16:9 texture rect emitted on first frame BEFORE rotation/SetSize took effect.
        videoController.rect.value = const Rect.fromLTWH(0, 0, 1920, 1080);
        await Future<void>.delayed(Duration.zero);
        expect(redrawCount, 0);

        player.emitVideoParams(
          const VideoParams(w: 1920, h: 1080, dw: 1920, dh: 1080, aspect: 16 / 9, rotate: 90),
        );
        await Future<void>.delayed(Duration.zero);
        expect(adapter.currentState.videoAspectRatio, closeTo(9 / 16, 0.001));
        expect(sizeCalls.last, (1080, 1920));
        expect(redrawCount, 1);

        // Once native texture updates to matching 9:16 rect, zero extra redraws fire.
        videoController.rect.value = const Rect.fromLTWH(0, 0, 1080, 1920);
        await Future<void>.delayed(Duration.zero);
        expect(redrawCount, 1);

        // While actively playing, mismatched transient rect never forces a paused redraw.
        player.emitPlaying(true);
        await Future<void>.delayed(Duration.zero);
        videoController.rect.value = const Rect.fromLTWH(0, 0, 1920, 1080);
        await Future<void>.delayed(Duration.zero);
        expect(redrawCount, 1);
      },
    );

    test(
      'open reads already-populated player.state.videoParams immediately if no post-open stream event fires',
      () async {
        final player = _FakePlayer();
        final adapter = MediaKitEngineAdapter(
          player: player,
          videoController: _FakeVideoController(),
          thumbnailPort: _SpyThumbPort(),
          setNativeOutputSizeOverride: (_, __) async {},
        );
        addTearDown(adapter.dispose);

        // Override state during open by emitting right after open() begins.
        final openFuture = adapter.open(
          MediaSourceHandle(scheme: MediaSourceScheme.local, uri: 'file:///rot90.mp4'),
        );
        player.setVideoParamsSilent(
          const VideoParams(w: 960, h: 540, dw: 960, dh: 540, aspect: 16 / 9, rotate: 90),
        );
        await openFuture;
        expect(adapter.currentState.videoAspectRatio, closeTo(9 / 16, 0.001));
      },
    );
  });

  group('Issue #353 transport & surface lifecycle sync', () {
    test(
      'play(), position ticks, and completed stream reconcile diverged native playing state',
      () async {
        final player = _FakePlayer();
        final adapter = MediaKitEngineAdapter(
          player: player,
          videoController: _FakeVideoController(player),
          thumbnailPort: _SpyThumbPort(),
          throttleInterval: Duration.zero,
          setNativeOutputSizeOverride: (_, __) async {},
        );
        addTearDown(adapter.dispose);

        await adapter.open(
          MediaSourceHandle(scheme: MediaSourceScheme.local, uri: 'file:///sync.mp4'),
        );
        player.emitDuration(const Duration(seconds: 60));
        await Future<void>.delayed(Duration.zero);
        expect(adapter.currentState.isPlaying, isFalse);

        // Even if native stream.playing misses an event during play(), adapter
        // reconciles against _player.state.playing immediately.
        player.silentPlayNext = true;
        final playRes = await adapter.play();
        expect(playRes.isOk, isTrue);
        expect(adapter.currentState.isPlaying, isTrue);

        // If native player flips back to paused silently, next position tick reconciles.
        player.setStateSilent(playing: false);
        player.emitPosition(const Duration(seconds: 5));
        await Future<void>.delayed(Duration.zero);
        expect(adapter.currentState.isPlaying, isFalse);
        expect(adapter.currentState.position, const Duration(seconds: 5));

        // If native player flips to playing silently, next position tick reconciles immediately.
        player.setStateSilent(playing: true);
        player.emitPosition(const Duration(seconds: 6));
        await Future<void>.delayed(Duration.zero);
        expect(adapter.currentState.isPlaying, isTrue);

        // Completed stream transitions playing -> false cleanly.
        player.emitCompleted(true);
        await Future<void>.delayed(Duration.zero);
        expect(adapter.currentState.isPlaying, isFalse);
      },
    );

    testWidgets(
      'MediaKitVideoSurfaceWidget disables Video background auto-pause, reconciles native state on resumed, and updates fullscreen overlay across updates and remounts',
      timeout: const Timeout(Duration(seconds: 20)),
      (tester) async {
        const videoCh = MethodChannel('com.alexmercerind/media_kit_video');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(videoCh, (_) async => null);
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(videoCh, null);
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        final player = _FakePlayer();
        final adapter = MediaKitEngineAdapter(
          player: player,
          videoController: _FakeVideoController(player),
          thumbnailPort: _SpyThumbPort(),
          throttleInterval: Duration.zero,
          setNativeOutputSizeOverride: (_, __) async {},
        );
        addTearDown(adapter.dispose);

        await adapter.open(
          MediaSourceHandle(scheme: MediaSourceScheme.local, uri: 'file:///fs.mp4'),
        );
        await adapter.play();

        var overlayLabel = 'Session-A';
        const surfaceKey = ValueKey<String>('surface_1');

        Widget buildHost() {
          return Directionality(
            textDirection: TextDirection.ltr,
            child: Navigator(
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (_, __, ___) => MediaKitVideoSurfaceWidget(
                  key: surfaceKey,
                  surface: adapter.renderSurface,
                  fullscreenOverlayBuilder: (_, onExit) => GestureDetector(
                    key: const ValueKey<String>('test_fs_exit'),
                    onTap: onExit,
                    child: Text(overlayLabel),
                  ),
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(buildHost());
        await tester.pump();

        final videoWidget = tester.widget<Video>(find.byType(Video));
        expect(videoWidget.pauseUponEnteringBackgroundMode, isFalse);
        expect(videoWidget.resumeUponEnteringForegroundMode, isFalse);

        // Enter fullscreen.
        unawaited(adapter.renderSurface.toggleFullscreen());
        await tester.pump();
        await tester.pump();
        expect(adapter.renderSurface.isFullscreen, isTrue);
        expect(find.text('Session-A'), findsOneWidget);

        // Background + silent native drift + foreground resume reconciles adapter
        // state without MediaKitVideoSurfaceWidget pausing the player.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(player.state.playing, isTrue);

        player.setStateSilent(
          playing: true,
          position: const Duration(seconds: 19),
          duration: const Duration(seconds: 60),
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        expect(adapter.currentState.position, const Duration(seconds: 19));
        expect(adapter.currentState.isPlaying, isTrue);

        // In-place update (`didUpdateWidget`) must live-update fullscreen overlay
        // without disposing VideoState or VideoControlsThemeDataInjector's context.
        overlayLabel = 'Session-B';
        await tester.pumpWidget(buildHost());
        await tester.pump();
        expect(find.text('Session-B'), findsOneWidget);
        expect(find.text('Session-A'), findsNothing);
        expect(adapter.renderSurface.isFullscreen, isTrue);

        // Second in-place update (`Session-C`) + clean exitFullscreen().
        overlayLabel = 'Session-C';
        await tester.pumpWidget(buildHost());
        await tester.pump();
        expect(find.text('Session-C'), findsOneWidget);
        expect(adapter.renderSurface.isFullscreen, isTrue);

        final exitRes = await adapter.renderSurface.exitFullscreen();
        expect(exitRes.isOk, isTrue);
        await tester.pump();
        await tester.pump();
        expect(find.text('Session-C'), findsNothing);
        expect(adapter.renderSurface.isFullscreen, isFalse);

        // Re-enter fullscreen and unmount host cleanly: post-frame cleanup must
        // close the orphaned fullscreen route without throwing.
        unawaited(adapter.renderSurface.toggleFullscreen());
        await tester.pump();
        await tester.pump();
        expect(adapter.renderSurface.isFullscreen, isTrue);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.pump();
        expect(adapter.renderSurface.isFullscreen, isFalse);
      },
    );

    test(
      'treats exact ffmpeg/video videotoolbox_vld hwaccel fallback at duration=0 as recoverable without cancelling watchdog or hiding fatal decoder/network/audio errors',
      () async {
        final player = _FakePlayer();
        final recoverableLogs = <PlayerLog>[];
        final adapter = MediaKitEngineAdapter(
          player: player,
          videoController: _FakeVideoController(),
          thumbnailPort: _SpyThumbPort(),
          loadWatchdogDelay: const Duration(milliseconds: 120),
          onRecoverableLog: recoverableLogs.add,
        );
        addTearDown(adapter.dispose);

        final streamMedia = MediaSourceHandle(
          uri: 'http://127.0.0.1:50992/token/1/issue353_ep1.mp4',
          scheme: MediaSourceScheme.stream,
        );
        expect((await adapter.open(streamMedia)).isOk, isTrue);

        // Exact log observed on ARM64 iOS Simulator right after mpv_open_done
        // while duration == 0 (libmpv immediately falls back to software H.264).
        const vtFallback = PlayerLog(
          prefix: 'ffmpeg/video',
          level: 'error',
          text:
              'h264: Failed setup for format videotoolbox_vld: hwaccel initialisation returned error.',
        );
        player.emitLog(vtFallback);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          adapter.currentState.errorMessage,
          isNull,
          reason:
              'Non-fatal videotoolbox_vld hwaccel fallback must not populate errorMessage at duration=0',
        );
        expect(recoverableLogs, hasLength(1));
        expect(recoverableLogs.single.text, vtFallback.text);

        // Watchdog must stay armed so a genuine stall still times out.
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(adapter.currentState.errorMessage, contains('媒体加载超时'));

        // Negative controls: real fatal decoder, container, network, audio, and
        // wrong-prefix logs MUST remain non-recoverable and surface errorMessage.
        const fatalLogs = <PlayerLog>[
          PlayerLog(
            prefix: 'ffmpeg/video',
            level: 'error',
            text: 'h264: Invalid data found when processing input',
          ),
          PlayerLog(
            prefix: 'ffmpeg/video',
            level: 'error',
            text: 'hevc: Failed setup for format yuv420p: unsupported codec',
          ),
          PlayerLog(
            prefix: 'ffmpeg/demuxer',
            level: 'error',
            text:
                'h264: Failed setup for format videotoolbox_vld: hwaccel initialisation returned error.',
          ),
          PlayerLog(
            prefix: 'cplayer',
            level: 'error',
            text: 'Could not open/initialize audio device -> no sound.',
          ),
          PlayerLog(
            prefix: 'ffmpeg',
            level: 'error',
            text:
                'tcp: Connection to tcp://127.0.0.1:50992 failed: Connection refused',
          ),
        ];
        for (final fatal in fatalLogs) {
          expect(
            MediaKitEngineAdapter.isRecoverableMpvErrorLog(fatal),
            isFalse,
            reason: 'Fatal log must NOT be classified recoverable: $fatal',
          );
          expect((await adapter.open(streamMedia)).isOk, isTrue);
          player.emitLog(fatal);
          await Future<void>.delayed(Duration.zero);
          expect(
            adapter.currentState.errorMessage,
            fatal.text,
            reason: 'Fatal log must surface errorMessage: $fatal',
          );
        }
      },
    );
  });
}
