import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

import 'playback_models.dart';

/// Opaque, SDK-free handle representing a video render surface owned by a
/// [PlaybackTransportPort] implementation (ADR-0007, #124 §1).
///
/// Feature UI layers never touch `VideoController`, `VideoState`, or
/// `package:media_kit_video`; they pass this handle to a composition-root
/// surface host builder.
abstract interface class VideoRenderSurface {
  String get surfaceId;
  bool get supportsFullscreen;
  bool get isFullscreen;

  Future<Result<void, EchoError>> toggleFullscreen();
  Future<Result<void, EchoError>> exitFullscreen();
}

/// Pure-Dart playback transport contract replacing direct `media_kit` usage
/// inside `feature_player` (ADR-0007, #124 §1).
abstract interface class PlaybackTransportPort {
  static const double minRate = 0.5;
  static const double maxRate = 2.0;

  /// Opaque video rendering handle coupled to this transport instance.
  VideoRenderSurface get renderSurface;

  PlaybackTransportState get currentState;
  Stream<PlaybackTransportState> get stateStream;
  Stream<Duration> get positionStream;

  Future<Result<void, EchoError>> open(
    MediaSourceHandle source, {
    Duration initialPosition = Duration.zero,
  });

  Future<Result<void, EchoError>> play();
  Future<Result<void, EchoError>> pause();
  Future<Result<void, EchoError>> seek(Duration position);
  Future<Result<void, EchoError>> setRate(double rate);

  Future<Result<void, EchoError>> selectAudioTrack(
    String trackId, {
    AudioTrackConfig? config,
  });

  Future<Result<void, EchoError>> applyAudioTrackConfig(
    AudioTrackConfig config, {
    bool preventClipping = true,
  });

  Future<Result<void, EchoError>> setPreferredOutputDevice(
    String? deviceId, {
    String? deviceName,
  });

  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end);
  Future<Result<void, EchoError>> clearAbLoop();

  Future<Result<CapturedVideoFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  });

  Future<void> dispose();
}

/// Headless timeline thumbnail and metadata probe contract, isolated from the
/// active foreground playback instance (ADR-0007, #124 §1).
abstract interface class FrameThumbnailPort {
  Future<Result<Uint8List, EchoError>> captureThumbnail(
    FrameThumbnailRequest request, {
    CancelToken? cancelToken,
  });

  Future<Result<MediaProbeResult, EchoError>> probeMedia(
    MediaSourceHandle source, {
    required String mediaType,
    int maxThumbnailWidth = 720,
    bool captureFrame = true,
    CancelToken? cancelToken,
  });

  Future<void> dispose();
}

/// Audio clip stripping (AAC-LC M4A) and 16kHz PCM decoding contract serving
/// both the Magnetic Clipper and subtitle alignment (ADR-0007, #124 §1).
abstract interface class AudioExtractionPort {
  Future<Result<ExtractedAudioClip, EchoError>> extractClip(
    AudioExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  });

  Future<Result<ExtractedPcmAudio, EchoError>> extractPcm16(
    PcmExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  });
}
