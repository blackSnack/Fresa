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
  int stopCalls = 0;

  @override
  Stream<bool> get completedStream => _completed.stream;

  void emitCompleted(bool value) => _completed.add(value);

  @override
  Future<void> dispose() async {
    await _completed.close();
  }

  @override
  Future<void> openAndPlay(String filePath) async {
    openedPaths.add(filePath);
  }

  @override
  Future<void> setPitch(double pitch) async {}

  @override
  Future<void> setRate(double rate) async {}

  @override
  Future<void> setVolume(double volume) async {
    lastVolume = volume;
  }

  @override
  Future<Result<void, EchoError>> setPreferredOutputDevice(
    String? deviceId, {
    String? deviceName,
  }) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<void> stop() async {
    stopCalls++;
    // Simulate media_kit emitting a stale completed=true right after stop().
    _completed.add(true);
  }
}

void main() {
  Uint8List sampleWav() => Uint8List.fromList(<int>[
        0x52, 0x49, 0x46, 0x46, // RIFF
        0x24, 0x00, 0x00, 0x00, // size
        0x57, 0x41, 0x56, 0x45, // WAVE
        0x66, 0x6D, 0x74, 0x20, // fmt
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

      await player.playBytes(sampleWav(), 1.0);
      expect(backend.lastVolume, 100.0);
      expect(backend.openedPaths, hasLength(1));
      final wavPath = backend.openedPaths.single;
      expect(wavPath.endsWith('.wav'), isTrue);
      expect(File(wavPath).existsSync(), isTrue);

      // Trigger a second playBytes() where stop() emits a stale completed=true:
      // the newly created second WAV file must still exist on disk.
      await player.playBytes(sampleWav(), 1.0);
      expect(backend.openedPaths, hasLength(2));
      final secondWavPath = backend.openedPaths.last;
      expect(File(wavPath).existsSync(), isFalse);
      expect(File(secondWavPath).existsSync(), isTrue);

      // Explicit stop() stops playback and cleans up the active temp file.
      await player.stop();
      expect(File(secondWavPath).existsSync(), isFalse);
      expect(player.playingListenable.value, isFalse);
    });
  });
}
