import 'dart:async';

import 'package:adapter_media/adapter_media.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_playback/engine_playback.dart';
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
    required this.duration,
    required this.rate,
    required this.tracks,
    required this.position,
    required this.videoParams,
    required this.log,
  });

  @override
  final Stream<bool> playing;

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
}

final class _FakePlayer extends Fake implements Player {
  _FakePlayer()
      : _playing = StreamController<bool>.broadcast(),
        _duration = StreamController<Duration>.broadcast(),
        _rate = StreamController<double>.broadcast(),
        _tracks = StreamController<Tracks>.broadcast(),
        _position = StreamController<Duration>.broadcast(),
        _videoParams = StreamController<VideoParams>.broadcast(),
        _log = StreamController<PlayerLog>.broadcast() {
    _platform = _FakeNativePlatform(events);
  }

  final List<String> events = <String>[];
  late final _FakeNativePlatform _platform;
  final StreamController<bool> _playing;
  final StreamController<Duration> _duration;
  final StreamController<double> _rate;
  final StreamController<Tracks> _tracks;
  final StreamController<Duration> _position;
  final StreamController<VideoParams> _videoParams;
  final StreamController<PlayerLog> _log;

  PlayerState _state = const PlayerState();
  Completer<void>? nextOpenGate;
  bool throwOnNextOpen = false;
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
        duration: _duration.stream,
        rate: _rate.stream,
        tracks: _tracks.stream,
        position: _position.stream,
        videoParams: _videoParams.stream,
        log: _log.stream,
      );

  void emitVideoParams(VideoParams params) {
    _videoParams.add(params);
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
  Future<void> pause() async {
    _state = _state.copyWith(playing: false);
    _playing.add(false);
  }

  @override
  Future<void> dispose() async {
    await _playing.close();
    await _duration.close();
    await _rate.close();
    await _tracks.close();
    await _position.close();
    await _videoParams.close();
    await _log.close();
  }
}

final class _FakeVideoController extends Fake implements VideoController {}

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
}
