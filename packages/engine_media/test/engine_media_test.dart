import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:test/test.dart';

void main() {
  group('AbLoopController', () {
    test('rejects invalid ranges where end <= start', () {
      final controller = AbLoopController();
      final res = controller.setLoop(
        const Duration(seconds: 5),
        const Duration(seconds: 5),
      );
      expect(res.isErr, isTrue);
      expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
    });

    test('triggers loop rewind within <=50ms tolerance across 25 cycles without drift', () {
      final controller = AbLoopController();
      const start = Duration(milliseconds: 1200);
      const end = Duration(milliseconds: 4800);
      expect(controller.setLoop(start, end).isOk, isTrue);

      var pos = start;
      var loops = 0;
      for (var step = 0; step < 25 * 40; step++) {
        pos += const Duration(milliseconds: 100);
        final rewindTarget = controller.evaluatePosition(pos);
        if (rewindTarget != null) {
          expect((pos - end).abs().inMilliseconds, lessThanOrEqualTo(100));
          pos = rewindTarget;
          loops++;
        }
      }
      expect(loops, greaterThanOrEqualTo(20));

      // Verify exact <=50ms boundary trigger
      expect(
        controller.evaluatePosition(const Duration(milliseconds: 4740)),
        isNull,
      );
      expect(
        controller.evaluatePosition(const Duration(milliseconds: 4780)),
        start,
      );

      controller.clearLoop();
      expect(controller.evaluatePosition(const Duration(seconds: 10)), isNull);
    });
  });

  group('PositionThrottler', () {
    test('throttles rapid ticks to 30ms unless forced', () {
      var now = DateTime.utc(2026, 1, 1, 0, 0, 0);
      final throttler = PositionThrottler(
        interval: const Duration(milliseconds: 30),
        clock: () => now,
      );

      expect(throttler.shouldEmit(), isTrue);
      now = now.add(const Duration(milliseconds: 10));
      expect(throttler.shouldEmit(), isFalse);
      now = now.add(const Duration(milliseconds: 15));
      expect(throttler.shouldEmit(), isFalse);
      now = now.add(const Duration(milliseconds: 10)); // +35ms total
      expect(throttler.shouldEmit(), isTrue);

      // Forced emission bypasses throttle window (e.g. seek/pause)
      now = now.add(const Duration(milliseconds: 5));
      expect(throttler.shouldEmit(force: true), isTrue);
    });
  });

  group('FakeMediaEngine contract', () {
    test('supports open, play, pause, rate clamping, tracks, A-B loop & frame capture', () async {
      final engine = FakeMediaEngine(
        duration: const Duration(seconds: 30),
        availableTracks: const <AudioTrackInfo>[
          AudioTrackInfo(id: 'en', title: 'English', languageCode: 'en'),
          AudioTrackInfo(id: 'ja', title: 'Japanese', languageCode: 'ja'),
        ],
      );

      expect((await engine.open('asset://demo.mp4')).isOk, isTrue);
      expect(engine.currentState.sourceUri, 'asset://demo.mp4');

      expect((await engine.play()).isOk, isTrue);
      expect(engine.currentState.isPlaying, isTrue);

      // Clamps speed to 0.6x–1.6x or rejects out-of-range invalid rate
      expect((await engine.setRate(1.25)).isOk, isTrue);
      expect(engine.currentState.rate, 1.25);
      final badRate = await engine.setRate(0.2);
      expect(badRate.isErr, isTrue);

      expect((await engine.selectAudioTrack('ja')).isOk, isTrue);
      expect(engine.currentState.activeAudioTrackId, 'ja');

      expect(
        (await engine.setAbLoop(
          const Duration(milliseconds: 1000),
          const Duration(milliseconds: 3000),
        ))
            .isOk,
        isTrue,
      );
      await engine.seek(const Duration(milliseconds: 1500));
      engine.advance(const Duration(milliseconds: 1600)); // passes 3000 -> loops back
      expect(engine.currentState.position, const Duration(milliseconds: 1000));

      final frame = await engine.captureCurrentFrame(maxWidth: 720);
      expect(frame.isOk, isTrue);
      expect(frame.valueOrNull!.width, 720);
      expect(frame.valueOrNull!.jpegBytes, isNotEmpty);

      await engine.dispose();
    });

    test('EngineMediaMetadataProbe seeks to non-zero offset before capture',
        () async {
      late FakeMediaEngine probeEngine;
      final probe = EngineMediaMetadataProbe(
        engineFactory: () {
          probeEngine = FakeMediaEngine(
            duration: const Duration(seconds: 20),
          );
          return probeEngine;
        },
      );
      final res = await probe.probe('file:///sample.mp4', mediaType: 'video');
      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.durationMs, 20000);
      expect(probeEngine.currentState.position,
          const Duration(milliseconds: 3000));
      expect(res.valueOrNull!.firstFrameJpeg, isNotNull);
      expect(res.valueOrNull!.firstFrameJpeg, isNotEmpty);
    });
  });
}
