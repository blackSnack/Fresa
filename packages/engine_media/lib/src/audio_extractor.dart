import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

/// Stripped lightweight clip media output ready for CAS deduplication (~80KB/10s M4A).
final class ExtractedClipMedia {
  const ExtractedClipMedia({
    required this.m4aBytes,
    required this.durationMs,
    this.mimeType = 'audio/mp4',
    this.extension = 'm4a',
    this.thumbJpegBytes,
  });

  final Uint8List m4aBytes;
  final int durationMs;
  final String mimeType;
  final String extension;
  final Uint8List? thumbJpegBytes;
}

/// Abstract audio stripping contract (`M4A / AAC-LC 64kbps`, `audio/mp4`).
abstract interface class AudioExtractor {
  Future<Result<ExtractedClipMedia, EchoError>> extractClip({
    required String sourceUri,
    required int startMs,
    required int endMs,
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  });
}

/// Deterministic ISO-BMFF M4A (`ftypM4A `) generator producing ~80KB per 10s
/// (`64kbps` = `8,000 bytes/s`) for tests and offline/stub pipelines.
final class StubM4aAudioExtractor implements AudioExtractor {
  @override
  Future<Result<ExtractedClipMedia, EchoError>> extractClip({
    required String sourceUri,
    required int startMs,
    required int endMs,
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<ExtractedClipMedia, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: '音频剥离已取消',
        ),
      );
    }

    final spanMs = (endMs - startMs).clamp(500, 600000);
    onProgress?.call(
      const TaskProgress(completed: 1, total: 3, message: '提取音轨参数'),
    );

    if (cancelToken?.isCancelled ?? false) {
      return const Err<ExtractedClipMedia, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: '音频剥离已取消',
        ),
      );
    }

    // 64 kbps AAC-LC ≈ 8000 bytes/sec -> 10s ≈ 80,000 bytes
    final targetBytes = ((spanMs / 1000.0) * 8000).round().clamp(4096, 240000);
    final payload = Uint8List(targetBytes);

    // Valid ISO-BMFF ftyp M4A box header followed by deterministic AAC frame payload
    const ftypHeader = <int>[
      0x00, 0x00, 0x00, 0x18, // size 24
      0x66, 0x74, 0x79, 0x70, // 'ftyp'
      0x4D, 0x34, 0x41, 0x20, // 'M4A '
      0x00, 0x00, 0x00, 0x00, // minor version
      0x4D, 0x34, 0x41, 0x20, // compatible brand 'M4A '
      0x6D, 0x70, 0x34, 0x32, // compatible brand 'mp42'
    ];
    payload.setRange(0, ftypHeader.length, ftypHeader);

    final seedBytes = utf8.encode('$sourceUri|$startMs|$endMs');
    var acc = 17;
    for (final b in seedBytes) {
      acc = (acc * 31 + b) & 0xFF;
    }
    for (var i = ftypHeader.length; i < targetBytes; i++) {
      acc = (acc * 73 + i) & 0xFF;
      payload[i] = acc;
    }

    onProgress?.call(
      const TaskProgress(
        completed: 3,
        total: 3,
        message: '完成 M4A 音频编码',
        isDone: true,
      ),
    );

    return Ok<ExtractedClipMedia, EchoError>(
      ExtractedClipMedia(
        m4aBytes: payload,
        durationMs: spanMs,
      ),
    );
  }
}
