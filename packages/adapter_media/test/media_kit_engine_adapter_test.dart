import 'dart:async';

import 'package:adapter_media/adapter_media.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

final class _FakeNativePlatform extends Fake {
  final List<({String name, String value})> propertyCalls =
      <({String name, String value})>[];

  Future<void> setProperty(String name, String value) async {
    propertyCalls.add((name: name, value: value));
  }
}

final class _FakePlayerStream extends Fake implements PlayerStream {
  _FakePlayerStream({
    required this.playing,
    required this.duration,
    required this.rate,
    required this.tracks,
    required this.position,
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
  final Stream<PlayerLog> log;
}

final class _FakePlayer extends Fake implements Player {
  _FakePlayer()
      : _platform = _FakeNativePlatform(),
        _playing = StreamController<bool>.broadcast(),
        _duration = StreamController<Duration>.broadcast(),
        _rate = StreamController<double>.broadcast(),
        _tracks = StreamController<Tracks>.broadcast(),
        _position = StreamController<Duration>.broadcast(),
        _log = StreamController<PlayerLog>.broadcast();

  final _FakeNativePlatform _platform;
  final StreamController<bool> _playing;
  final StreamController<Duration> _duration;
  final StreamController<double> _rate;
  final StreamController<Tracks> _tracks;
  final StreamController<Duration> _position;
  final StreamController<PlayerLog> _log;

  PlayerState _state = const PlayerState();
  Completer<void>? nextOpenGate;
  bool throwOnNextOpen = false;
  final List<Completer<void>> openGates = <Completer<void>>[];
  final List<String> openedUris = <String>[];

  @override
  PlatformPlayer? get platform => null;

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
        log: _log.stream,
      );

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

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    final media = playable as Media;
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
}
