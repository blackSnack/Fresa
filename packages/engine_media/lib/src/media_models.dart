import 'dart:typed_data';

/// Audio track metadata exposed by [IMediaEngine].
final class AudioTrackInfo {
  const AudioTrackInfo({
    required this.id,
    required this.title,
    this.languageCode,
  });

  final String id;
  final String title;
  final String? languageCode;
}

/// Active A-B repeat boundary range.
final class AbLoopRange {
  const AbLoopRange({
    required this.start,
    required this.end,
  });

  final Duration start;
  final Duration end;
}

/// Snapshot of current playback transport state.
final class MediaPlaybackState {
  const MediaPlaybackState({
    this.sourceUri,
    this.isPlaying = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.rate = 1.0,
    this.audioTracks = const <AudioTrackInfo>[],
    this.activeAudioTrackId,
    this.abLoop,
  });

  final String? sourceUri;
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final double rate;
  final List<AudioTrackInfo> audioTracks;
  final String? activeAudioTrackId;
  final AbLoopRange? abLoop;

  MediaPlaybackState copyWith({
    String? sourceUri,
    bool? isPlaying,
    Duration? position,
    Duration? duration,
    double? rate,
    List<AudioTrackInfo>? audioTracks,
    String? activeAudioTrackId,
    AbLoopRange? abLoop,
    bool clearAbLoop = false,
  }) {
    return MediaPlaybackState(
      sourceUri: sourceUri ?? this.sourceUri,
      isPlaying: isPlaying ?? this.isPlaying,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      rate: rate ?? this.rate,
      audioTracks: audioTracks ?? this.audioTracks,
      activeAudioTrackId: activeAudioTrackId ?? this.activeAudioTrackId,
      abLoop: clearAbLoop ? null : (abLoop ?? this.abLoop),
    );
  }
}

/// Video frame snapshot returned by `IMediaEngine.captureCurrentFrame`.
final class CapturedFrame {
  const CapturedFrame({
    required this.width,
    required this.height,
    required this.jpegBytes,
  });

  final int width;
  final int height;
  final Uint8List jpegBytes;
}
