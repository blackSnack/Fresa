import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('engine.open failure is surfaced on the playback state', () async {
    final engine = FakeMediaEngine();
    final controller = IntensivePlayerController(
      engine: engine,
      request: const PlayerLaunchRequest(
        mediaId: 'media-1',
        title: 'Broken source',
        sourceScheme: 'local',
        sourceUri: '',
        cues: <PlayerCueItem>[],
      ),
    );

    expect(controller.state.playback.errorMessage, isNull);

    await pumpEventQueue();

    expect(
      controller.state.playback.errorMessage,
      'Media URI cannot be empty',
    );

    controller.dispose();
  });

  test('a successful open leaves the playback error empty', () async {
    final engine = FakeMediaEngine();
    final controller = IntensivePlayerController(
      engine: engine,
      request: const PlayerLaunchRequest(
        mediaId: 'media-2',
        title: 'Playable source',
        sourceScheme: 'local',
        sourceUri: '/tmp/lesson.mp4',
        cues: <PlayerCueItem>[],
      ),
    );

    await pumpEventQueue();

    expect(controller.state.playback.errorMessage, isNull);
    expect(controller.state.playback.sourceUri, '/tmp/lesson.mp4');

    controller.dispose();
  });
}