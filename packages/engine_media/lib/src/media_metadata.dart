import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

import 'media_engine.dart';

/// Metadata captured while importing a media source.
///
/// [firstFrameJpeg] is intentionally optional: audio sources do not have a
/// frame, and a damaged/unreadable video should still be importable without a
/// thumbnail.
final class MediaMetadata {
  const MediaMetadata({
    required this.durationMs,
    this.firstFrameJpeg,
    this.thumbnailFailureReason,
  });

  final int durationMs;
  final Uint8List? firstFrameJpeg;
  final String? thumbnailFailureReason;

  /// Alias used by callers that treat the frame as a card thumbnail.
  Uint8List? get thumbnailBytes => firstFrameJpeg;

  /// Alias that makes the encoded format explicit at call sites.
  Uint8List? get firstFrameJpegBytes => firstFrameJpeg;
}

/// Injectable metadata reader used by import flows and tests.
abstract interface class MediaMetadataProbe {
  Future<Result<MediaMetadata, EchoError>> probe(
    String sourceUri, {
    required String mediaType,
    CancelToken? cancelToken,
  });
}

/// Safe default for platforms that do not provide a media metadata backend.
///
/// Import remains useful with the supplied duration (when any), while the
/// library falls back to `--:--` and a generated cover when probing is not
/// available.
final class UnavailableMediaMetadataProbe implements MediaMetadataProbe {
  const UnavailableMediaMetadataProbe();

  @override
  Future<Result<MediaMetadata, EchoError>> probe(
    String sourceUri, {
    required String mediaType,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<MediaMetadata, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '元数据探测已取消'),
      );
    }
    return const Ok<MediaMetadata, EchoError>(MediaMetadata(durationMs: 0));
  }
}

/// Reads metadata through an [IMediaEngine] without presenting a player UI.
///
/// A fresh engine is created for each probe and disposed in all paths. The
/// engine is opened paused, so the first captured frame is the source's first
/// frame rather than a frame from the active learning player.
final class EngineMediaMetadataProbe implements MediaMetadataProbe {
  EngineMediaMetadataProbe({
    required IMediaEngine Function() engineFactory,
    this.waitTimeout = const Duration(seconds: 8),
    this.maxThumbnailWidth = 720,
  }) : _engineFactory = engineFactory;

  final IMediaEngine Function() _engineFactory;
  final Duration waitTimeout;
  final int maxThumbnailWidth;

  @override
  Future<Result<MediaMetadata, EchoError>> probe(
    String sourceUri, {
    required String mediaType,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<MediaMetadata, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '元数据探测已取消'),
      );
    }
    late final IMediaEngine engine;
    try {
      engine = _engineFactory();
    } catch (e) {
      return Err<MediaMetadata, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Unable to create media metadata reader',
          cause: e,
        ),
      );
    }

    try {
      final openResult = await engine.open(sourceUri);
      if (openResult.isErr) {
        return Err<MediaMetadata, EchoError>(openResult.errorOrNull!);
      }

      var state = engine.currentState;
      if (state.duration <= Duration.zero) {
        try {
          state = await engine.stateStream
              .firstWhere((next) => next.duration > Duration.zero)
              .timeout(waitTimeout);
        } on TimeoutException catch (e) {
          return Err<MediaMetadata, EchoError>(
            EchoError(
              code: EchoErrorCode.unknown,
              message: 'Media duration is unavailable',
              cause: e,
            ),
          );
        } catch (e) {
          return Err<MediaMetadata, EchoError>(
            EchoError(
              code: EchoErrorCode.unknown,
              message: 'Media metadata could not be read',
              cause: e,
            ),
          );
        }
      }

      Uint8List? firstFrame;
      if (mediaType == 'video') {
        // A frame failure is deliberately non-fatal. Duration is still valid
        // and the library can render its normal V6 gradient fallback.
        try {
          final durationMs = state.duration.inMilliseconds;
          final seekOffsetMs = durationMs >= 6000
              ? 3000
              : (durationMs >= 1000 ? durationMs ~/ 3 : 0);
          if (seekOffsetMs > 0) {
            await engine.seek(Duration(milliseconds: seekOffsetMs));
          }
          final frameResult = await engine.captureCurrentFrame(
            maxWidth: maxThumbnailWidth,
          );
          if (frameResult.isOk) {
            final bytes = frameResult.valueOrNull!.jpegBytes;
            if (bytes.isNotEmpty) firstFrame = bytes;
          }
        } catch (_) {
          firstFrame = null;
        }
      }

      return Ok<MediaMetadata, EchoError>(
        MediaMetadata(
          durationMs:
              state.duration.inMilliseconds.clamp(0, 0x7fffffff).toInt(),
          firstFrameJpeg: firstFrame,
        ),
      );
    } catch (e) {
      return Err<MediaMetadata, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Media metadata could not be read',
          cause: e,
        ),
      );
    } finally {
      try {
        await engine.dispose();
      } catch (_) {
        // Metadata probing must never make an otherwise valid import fail.
      }
    }
  }
}
