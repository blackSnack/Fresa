import 'package:core_foundation/core_foundation.dart';

import 'media_models.dart';

/// Cross-package contract implemented by stock `media_kit` in Stage 1
/// and by [FakeMediaEngine] in automated tests.
abstract interface class IMediaEngine {
  static const double minRate = 0.5;
  static const double maxRate = 2.0;

  MediaPlaybackState get currentState;
  Stream<MediaPlaybackState> get stateStream;
  Stream<Duration> get positionStream;

  Future<Result<void, EchoError>> open(
    String uri, {
    Duration initialPosition = Duration.zero,
    Map<String, String>? httpHeaders,
  });

  Future<Result<void, EchoError>> play();
  Future<Result<void, EchoError>> pause();
  Future<Result<void, EchoError>> seek(Duration position);
  Future<Result<void, EchoError>> setRate(double rate);
  Future<Result<void, EchoError>> selectAudioTrack(String trackId);
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end);
  Future<Result<void, EchoError>> clearAbLoop();

  /// Extension hook capturing the active video frame resized to [maxWidth].
  Future<Result<CapturedFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  });

  Future<void> dispose();
}
