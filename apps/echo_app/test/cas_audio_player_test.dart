import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/cas_audio_player.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeCasBackend implements CasAudioPlaybackBackend {
  final StreamController<bool> _completed = StreamController<bool>.broadcast();
  final List<String> openedPaths = <String>[];
  double? lastVolume;
  double? lastRate;
  int setVolumeCalls = 0;
  int setRateCalls = 0;
  int stopCalls = 0;
  Result<void, EchoError> setDeviceResult = const Ok<void, EchoError>(null);
  Object? throwOnOpen;

  @override
  Stream<bool> get completedStream => _completed.stream;

  void emitCompleted(bool value) => _completed.add(value);

  @override
  Future<void> dispose() async {
    await _completed.close();
  }

  @override
  Future<void> openAndPlay(String filePath) async {
    if (throwOnOpen != null) {
      throw throwOnOpen!;
    }
    openedPaths.add(filePath);
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<void> setPitch(double pitch) async {}

  @override
  Future<void> setRate(double rate) async {
    setRateCalls++;
    lastRate = rate;
  }

  @override
  Future<void> setVolume(double volume) async {
    setVolumeCalls++;
    lastVolume = volume;
  }

  @override
  Future<Result<void, EchoError>> setPreferredOutputDevice(
    String? deviceId, {
    String? deviceName,
  }) async =>
      setDeviceResult;

  @override
  Future<void> stop() async {
    stopCalls++;
    // Simulate media_kit emitting a stale completed=true right after stop().
    _completed.add(true);
  }
}

void main() {
  Uint8List sampleWav({int variant = 0}) => Uint8List.fromList(<int>[
        0x52, 0x49, 0x46, 0x46, // RIFF
        0x24, 0x00, 0x00, 0x00, // size
        0x57, 0x41, 0x56, 0x45, // WAVE
        0x66, 0x6D, 0x74, variant, // fmt + version byte
      ]);

  group('CasAudioBytesPlayer.detectTempExtension', () {
    test('detects RIFF/WAVE header as wav', () {
      expect(CasAudioBytesPlayer.detectTempExtension(sampleWav()), 'wav');
    });

    test('falls back to m4a for non-WAV bytes', () {
      final m4a = Uint8List.fromList(<int>[
        0x00, 0x00, 0x00, 0x18,
        0x66, 0x74, 0x79, 0x70, // ftyp
        0x4D, 0x34, 0x41, 0x20, // M4A
      ]);
      expect(CasAudioBytesPlayer.detectTempExtension(m4a), 'm4a');
      expect(CasAudioBytesPlayer.detectTempExtension(Uint8List(4)), 'm4a');
    });
  });

  group('CasAudioBytesPlayer temp file lifecycle', () {
    test('stale completed event during stop() does not delete active WAV file',
        () async {
      final tempDir =
          Directory.systemTemp.createTempSync('cas_audio_player_test_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final backend = _FakeCasBackend();
      final player = CasAudioBytesPlayer(
        storageRoot: tempDir,
        backendFactory: () => backend,
      );
      addTearDown(player.dispose);

      await player.playBytes(sampleWav(variant: 0x20), 1.0);
      expect(backend.lastVolume, 100.0);
      expect(backend.openedPaths, hasLength(1));
      final wavPath = backend.openedPaths.single;
      expect(wavPath.endsWith('.wav'), isTrue);
      expect(File(wavPath).existsSync(), isTrue);

      // Switching to different bytes while playing calls stop(), which emits a
      // stale completed=true: the newly created second WAV file must survive.
      await player.playBytes(sampleWav(variant: 0x21), 1.0);
      expect(backend.openedPaths, hasLength(2));
      final secondWavPath = backend.openedPaths.last;
      expect(File(wavPath).existsSync(), isFalse);
      expect(File(secondWavPath).existsSync(), isTrue);
      expect(File(secondWavPath).readAsBytesSync(), sampleWav(variant: 0x21));

      // Explicit stop() stops playback and cleans up the active temp file.
      await player.stop();
      expect(File(secondWavPath).existsSync(), isFalse);
      expect(player.playingListenable.value, isFalse);
    });

    test(
      'idle play and consecutive replay skip unnecessary stop() and temp file rewrite (#132 Part B6)',
      () async {
        final tempDir =
            Directory.systemTemp.createTempSync('cas_audio_replay_test_');
        addTearDown(() {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        });

        final backend = _FakeCasBackend();
        final player = CasAudioBytesPlayer(
          storageRoot: tempDir,
          backendFactory: () => backend,
        );
        addTearDown(player.dispose);

        final bytesV1 = sampleWav(variant: 0x10);
        // First play from idle state must NOT issue an unnecessary stop().
        await player.playBytes(bytesV1, 1.0);
        expect(backend.stopCalls, 0);
        expect(backend.setVolumeCalls, 1);
        expect(backend.setRateCalls, 1);
        final firstPath = backend.openedPaths.single;
        expect(File(firstPath).existsSync(), isTrue);

        // Replay while actively playing reuses the same temp file without stop() or redundant setters.
        await player.playBytes(bytesV1, 1.0);
        expect(backend.stopCalls, 0);
        expect(backend.setVolumeCalls, 1);
        expect(backend.setRateCalls, 1);
        expect(backend.openedPaths.last, firstPath);
        expect(player.playingListenable.value, isTrue);

        // Replay with a new speed updates rate while still reusing the temp file without stop().
        await player.playBytes(bytesV1, 1.25);
        expect(backend.stopCalls, 0);
        expect(backend.setRateCalls, 2);
        expect(backend.lastRate, 1.25);
        expect(backend.openedPaths.last, firstPath);

        // Same-length DIFFERENT bytes (new CAS resource version) MUST invalidate and rewrite.
        final bytesV2 = sampleWav(variant: 0x99);
        await player.playBytes(bytesV2, 1.25);
        expect(backend.stopCalls, 1);
        final secondPath = backend.openedPaths.last;
        expect(secondPath, isNot(firstPath));
        expect(File(firstPath).existsSync(), isFalse);
        expect(File(secondPath).readAsBytesSync(), bytesV2);

        // Natural completion cleans up temp file per existing contract (#33).
        backend.emitCompleted(true);
        await Future<void>.delayed(Duration.zero);
        expect(player.playingListenable.value, isFalse);
        expect(File(secondPath).existsSync(), isFalse);

        // Playing again after natural completion from idle skips stop().
        await player.playBytes(bytesV2, 1.25);
        expect(backend.stopCalls, 1);
        final thirdPath = backend.openedPaths.last;
        expect(File(thirdPath).existsSync(), isTrue);

        // dispose() removes the active temp file cleanly.
        await player.dispose();
        expect(File(thirdPath).existsSync(), isFalse);
      },
    );

    test(
      'playBytesWithResult returns explicit Err for missing backend, unavailable device, and open failure while preserving playBytes compatibility',
      () async {
        final tempRoot = Directory.systemTemp.createTempSync('cas_err_test_');
        addTearDown(() {
          if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
        });

        // 1. Missing backend
        final noBackendPlayer = CasAudioBytesPlayer(
          storageRoot: tempRoot,
          backendFactory: () => throw StateError('MediaKit not initialized'),
        );
        addTearDown(noBackendPlayer.dispose);
        final noBackendRes =
            await noBackendPlayer.playBytesWithResult(sampleWav(), 1.0);
        expect(noBackendRes.isErr, isTrue);
        expect(
          noBackendRes.errorOrNull!.code,
          EchoErrorCode.resourceUnavailable,
        );
        // Legacy playBytes stays non-throwing.
        await noBackendPlayer.playBytes(sampleWav(), 1.0);

        // 2. Unavailable preferred output device
        final deviceBackend = _FakeCasBackend()
          ..setDeviceResult = const Err<void, EchoError>(
            EchoError(
              code: EchoErrorCode.notFound,
              message: '找不到指定的输出设备',
            ),
          );
        final devicePlayer = CasAudioBytesPlayer(
          storageRoot: tempRoot,
          backendFactory: () => deviceBackend,
        );
        addTearDown(devicePlayer.dispose);
        final setDevRes = await devicePlayer.setPreferredOutputDevice(
          'missing-id',
          deviceName: 'Missing Headset',
        );
        expect(setDevRes.isErr, isTrue);
        final devPlayRes =
            await devicePlayer.playBytesWithResult(sampleWav(), 1.0);
        expect(devPlayRes.isErr, isTrue);
        expect(devPlayRes.errorOrNull!.code, EchoErrorCode.notFound);
        expect(devicePlayer.playingListenable.value, isFalse);

        // 3. openAndPlay failure
        final openBackend = _FakeCasBackend()
          ..throwOnOpen = StateError('mpv open failed');
        final openPlayer = CasAudioBytesPlayer(
          storageRoot: tempRoot,
          backendFactory: () => openBackend,
        );
        addTearDown(openPlayer.dispose);
        final openRes = await openPlayer.playBytesWithResult(sampleWav(), 1.0);
        expect(openRes.isErr, isTrue);
        expect(openPlayer.playingListenable.value, isFalse);
      },
    );
  });
}
