import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('IntensivePlayerController autoPauseOnWordTap (#14)', () {
    const request = PlayerLaunchRequest(
      mediaId: 'm1',
      title: 'Lesson',
      sourceScheme: 'local',
      sourceUri: '/tmp/lesson.mp4',
      cues: <PlayerCueItem>[
        PlayerCueItem(
          index: 0,
          startMs: 0,
          endMs: 3000,
          text: 'Hello wonderful world.',
        ),
      ],
    );

    test('pauses playback on selectWord when enabled (default true)', () async {
      final engine = FakeMediaEngine();
      addTearDown(engine.dispose);
      final controller = IntensivePlayerController(
        engine: engine,
        request: request,
        readAutoPauseOnWordTap: () => true,
      );
      addTearDown(controller.dispose);

      await engine.play();
      expect(engine.currentState.isPlaying, isTrue);

      await controller.selectWord('wonderful');
      expect(engine.currentState.isPlaying, isFalse);
      expect(controller.state.selectedWord, 'wonderful');
    });

    test('keeps playback running on selectWord when disabled', () async {
      final engine = FakeMediaEngine();
      addTearDown(engine.dispose);
      final controller = IntensivePlayerController(
        engine: engine,
        request: request,
        readAutoPauseOnWordTap: () => false,
      );
      addTearDown(controller.dispose);

      await engine.play();
      expect(engine.currentState.isPlaying, isTrue);

      await controller.selectWord('wonderful');
      expect(engine.currentState.isPlaying, isTrue);
      expect(controller.state.selectedWord, 'wonderful');
    });
  });
}
