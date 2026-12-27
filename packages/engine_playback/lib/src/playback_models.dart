import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:meta/meta.dart';

/// Pure-Dart audio track descriptor exposed by `PlaybackTransportPort`.
@immutable
final class PlaybackAudioTrack {
  const PlaybackAudioTrack({
    required this.id,
    required this.title,
    this.languageCode,
    this.isDefault = false,
  });

  final String id;
  final String title;
  final String? languageCode;
  final bool isDefault;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackAudioTrack &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          languageCode == other.languageCode &&
          isDefault == other.isDefault;

  @override
  int get hashCode => Object.hash(id, title, languageCode, isDefault);

  @override
  String toString() =>
      'PlaybackAudioTrack(id: $id, title: $title, languageCode: $languageCode, isDefault: $isDefault)';
}

/// Active A-B repeat boundary range in `PlaybackTransportPort`.
@immutable
final class PlaybackAbLoop {
  const PlaybackAbLoop({
    required this.start,
    required this.end,
  });

  final Duration start;
  final Duration end;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackAbLoop &&
          runtimeType == other.runtimeType &&
          start == other.start &&
          end == other.end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// Audio output device metadata exposed for desktop routing verification.
@immutable
final class AudioOutputDeviceInfo {
  const AudioOutputDeviceInfo({
    required this.id,
    required this.description,
  });

  final String id;
  final String description;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioOutputDeviceInfo &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          description == other.description;

  @override
  int get hashCode => Object.hash(id, description);
}

/// Immutable snapshot of current playback transport state.
@immutable
final class PlaybackTransportState {
  const PlaybackTransportState({
    this.source,
    this.isPlaying = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.rate = 1.0,
    this.audioTracks = const <PlaybackAudioTrack>[],
    this.activeAudioTrackId,
    this.activeTrackConfig,
    this.preferredOutputDeviceId,
    this.abLoop,
    this.errorMessage,
    this.videoAspectRatio,
  });

  final MediaSourceHandle? source;
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final double rate;
  final List<PlaybackAudioTrack> audioTracks;
  final String? activeAudioTrackId;
  final AudioTrackConfig? activeTrackConfig;
  final String? preferredOutputDeviceId;
  final PlaybackAbLoop? abLoop;
  final String? errorMessage;
  final double? videoAspectRatio;

  PlaybackTransportState copyWith({
    MediaSourceHandle? source,
    bool clearSource = false,
    bool? isPlaying,
    Duration? position,
    Duration? duration,
    double? rate,
    List<PlaybackAudioTrack>? audioTracks,
    String? activeAudioTrackId,
    bool clearActiveAudioTrackId = false,
    AudioTrackConfig? activeTrackConfig,
    bool clearActiveTrackConfig = false,
    String? preferredOutputDeviceId,
    bool clearPreferredOutputDeviceId = false,
    PlaybackAbLoop? abLoop,
    bool clearAbLoop = false,
    String? errorMessage,
    bool clearErrorMessage = false,
    double? videoAspectRatio,
    bool clearVideoAspectRatio = false,
  }) {
    return PlaybackTransportState(
      source: clearSource ? null : (source ?? this.source),
      isPlaying: isPlaying ?? this.isPlaying,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      rate: rate ?? this.rate,
      audioTracks: audioTracks ?? this.audioTracks,
      activeAudioTrackId: clearActiveAudioTrackId
          ? null
          : (activeAudioTrackId ?? this.activeAudioTrackId),
      activeTrackConfig: clearActiveTrackConfig
          ? null
          : (activeTrackConfig ?? this.activeTrackConfig),
      preferredOutputDeviceId: clearPreferredOutputDeviceId
          ? null
          : (preferredOutputDeviceId ?? this.preferredOutputDeviceId),
      abLoop: clearAbLoop ? null : (abLoop ?? this.abLoop),
      errorMessage:
          clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
      videoAspectRatio: clearVideoAspectRatio
          ? null
          : (videoAspectRatio ?? this.videoAspectRatio),
    );
  }
}

/// Encoded video frame returned by `PlaybackTransportPort.captureCurrentFrame`.
@immutable
final class CapturedVideoFrame {
  const CapturedVideoFrame({
    required this.width,
    required this.height,
    required this.jpegBytes,
  });

  final int width;
  final int height;
  final Uint8List jpegBytes;
}

/// Request payload for `FrameThumbnailPort.captureThumbnail`.
@immutable
final class FrameThumbnailRequest {
  const FrameThumbnailRequest({
    required this.source,
    required this.position,
    this.maxWidth = 96,
  });

  final MediaSourceHandle source;
  final Duration position;
  final int maxWidth;
}

/// Result payload returned by `FrameThumbnailPort.probeMedia`.
@immutable
final class MediaProbeResult {
  const MediaProbeResult({
    required this.durationMs,
    this.firstFrameJpeg,
    this.audioTracks = const <PlaybackAudioTrack>[],
    this.thumbnailFailureReason,
  });

  final int durationMs;
  final Uint8List? firstFrameJpeg;
  final List<PlaybackAudioTrack> audioTracks;
  final String? thumbnailFailureReason;
}

/// Request payload for extracting a stripped ~80KB/10s AAC-LC M4A clip segment.
@immutable
final class AudioExtractionRequest {
  const AudioExtractionRequest({
    required this.source,
    required this.startMs,
    required this.endMs,
    this.audioTrackId,
    this.delayMs = 0,
    this.gainDb = 0,
    this.preventClipping = true,
    this.targetBitrateBps = 64000,
    this.sampleRateHz = 44100,
    this.channels = 1,
  });

  final MediaSourceHandle source;
  final int startMs;
  final int endMs;
  final String? audioTrackId;
  final int delayMs;
  final int gainDb;
  final bool preventClipping;
  final int targetBitrateBps;
  final int sampleRateHz;
  final int channels;

  /// Validates span and per-track audio adjustment bounds before invoking an adapter.
  Result<void, EchoError> validate() {
    if (endMs <= startMs) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '结束时间必须大于开始时间',
        ),
      );
    }
    if (delayMs < AudioTrackConfig.minDelayMs ||
        delayMs > AudioTrackConfig.maxDelayMs) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'delayMs must be within [${AudioTrackConfig.minDelayMs}, ${AudioTrackConfig.maxDelayMs}]: $delayMs',
        ),
      );
    }
    if (gainDb < AudioTrackConfig.minGainDb ||
        gainDb > AudioTrackConfig.maxGainDb) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'gainDb must be within [${AudioTrackConfig.minGainDb}, ${AudioTrackConfig.maxGainDb}]: $gainDb',
        ),
      );
    }
    if (targetBitrateBps <= 0 || sampleRateHz <= 0 || channels <= 0) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Audio encoding parameters must be positive',
        ),
      );
    }
    return const Ok<void, EchoError>(null);
  }
}

/// Stripped lightweight clip media output ready for CAS storage.
@immutable
final class ExtractedAudioClip {
  const ExtractedAudioClip({
    required this.m4aBytes,
    required this.durationMs,
    this.mimeType = 'audio/mp4',
    this.extension = 'm4a',
    this.peakLimited = false,
    this.thumbJpegBytes,
  });

  final Uint8List m4aBytes;
  final int durationMs;
  final String mimeType;
  final String extension;
  final bool peakLimited;
  final Uint8List? thumbJpegBytes;
}

/// Request payload for decoding a media source into 16kHz mono s16le PCM.
@immutable
final class PcmExtractionRequest {
  const PcmExtractionRequest({
    required this.source,
    required this.outputPath,
    this.sampleRateHz = 16000,
    this.maxDurationMs = 0,
    this.audioTrackId,
    this.delayMs = 0,
    this.gainDb = 0,
    this.preventClipping = true,
  });

  final MediaSourceHandle source;
  final String outputPath;
  final int sampleRateHz;
  final int maxDurationMs;
  final String? audioTrackId;
  final int delayMs;
  final int gainDb;
  final bool preventClipping;

  Result<void, EchoError> validate() {
    if (outputPath.trim().isEmpty) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'PCM outputPath must not be empty',
        ),
      );
    }
    if (sampleRateHz < 8000 || sampleRateHz > 48000) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'sampleRateHz must be within [8000, 48000]: $sampleRateHz',
        ),
      );
    }
    if (maxDurationMs < 0) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'maxDurationMs must be non-negative: $maxDurationMs',
        ),
      );
    }
    if (delayMs < AudioTrackConfig.minDelayMs ||
        delayMs > AudioTrackConfig.maxDelayMs) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'delayMs must be within [${AudioTrackConfig.minDelayMs}, ${AudioTrackConfig.maxDelayMs}]: $delayMs',
        ),
      );
    }
    if (gainDb < AudioTrackConfig.minGainDb ||
        gainDb > AudioTrackConfig.maxGainDb) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'gainDb must be within [${AudioTrackConfig.minGainDb}, ${AudioTrackConfig.maxGainDb}]: $gainDb',
        ),
      );
    }
    return const Ok<void, EchoError>(null);
  }
}

/// Output metadata returned by `AudioExtractionPort.extractPcm16`.
@immutable
final class ExtractedPcmAudio {
  const ExtractedPcmAudio({
    required this.outputPath,
    required this.sampleRateHz,
    required this.byteLength,
    this.peakLimited = false,
  });

  final String outputPath;
  final int sampleRateHz;
  final int byteLength;
  final bool peakLimited;
}

/// Pure-Dart ISO-BMFF container header validator for `audio/mp4` M4A segments.
final class Mp4ContainerHeader {
  const Mp4ContainerHeader._();

  /// Returns `true` when [bytes] starts with a structurally valid ISO-BMFF `ftyp` box.
  static bool isValidFtypHeader(Uint8List bytes) {
    if (bytes.length < 12) return false;
    final boxSize =
        (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
    if (boxSize < 16 || boxSize > bytes.length) return false;
    return bytes[4] == 0x66 && // 'f'
        bytes[5] == 0x74 && // 't'
        bytes[6] == 0x79 && // 'y'
        bytes[7] == 0x70; // 'p'
  }

  /// Reads the 4-byte major brand (`M4A `, `mp42`, `isom`, ...) or `null`.
  static String? readMajorBrand(Uint8List bytes) {
    if (!isValidFtypHeader(bytes)) return null;
    return String.fromCharCodes(bytes.sublist(8, 12));
  }
}
