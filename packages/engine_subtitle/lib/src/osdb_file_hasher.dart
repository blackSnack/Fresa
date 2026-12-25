import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

typedef ByteRangeReader = Future<Result<Uint8List, EchoError>> Function(
  int offset,
  int length,
);

/// Computes the standard OpenSubtitles (OSDB) 64-bit media file hash from the
/// file size plus the first 64KB and last 64KB of the file.
///
/// Works identically for local files and remote SMB/WebDAV files via
/// [ByteRangeReader] (e.g. `VfsAdapter.readRange`), costing at most 128KB.
final class OsdbFileHasher {
  const OsdbFileHasher._();

  static const int chunkBytes = 65536; // 64 KiB

  /// Computes the 16-char lowercase hex OSDB hash for a local [file].
  static Future<Result<String, EchoError>> hashFile(
    File file, {
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<String, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '指纹计算已取消'),
      );
    }
    try {
      if (!await file.exists()) {
        return const Err<String, EchoError>(
          EchoError(code: EchoErrorCode.fileMoved, message: '媒体文件不存在，无法计算指纹'),
        );
      }
      final size = await file.length();
      if (size < chunkBytes) {
        return const Err<String, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '媒体文件小于 64KB，无法计算 OSDB 文件指纹',
          ),
        );
      }
      final raf = await file.open();
      try {
        final head = await raf.read(chunkBytes);
        await raf.setPosition(size - chunkBytes);
        final tail = await raf.read(chunkBytes);
        return Ok<String, EchoError>(_computeFromChunks(size, head, tail));
      } finally {
        await raf.close();
      }
    } catch (e) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取文件计算 OSDB 指纹失败',
          cause: e,
        ),
      );
    }
  }

  /// Computes the OSDB hash from a remote range reader (e.g. SMB/WebDAV).
  static Future<Result<String, EchoError>> hashFromRangeReader({
    required int fileSize,
    required ByteRangeReader readRange,
  }) async {
    if (fileSize < chunkBytes) {
      return const Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '远程媒体小于 64KB，无法计算 OSDB 指纹',
        ),
      );
    }
    final headRes = await readRange(0, chunkBytes);
    if (headRes.isErr) {
      return Err<String, EchoError>(headRes.errorOrNull!);
    }
    final tailRes = await readRange(fileSize - chunkBytes, chunkBytes);
    if (tailRes.isErr) {
      return Err<String, EchoError>(tailRes.errorOrNull!);
    }
    final head = headRes.valueOrNull!;
    final tail = tailRes.valueOrNull!;
    if (head.length < chunkBytes || tail.length < chunkBytes) {
      return const Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '读取远程文件头尾分片不足 64KB，无法计算 OSDB 指纹',
        ),
      );
    }
    return Ok<String, EchoError>(_computeFromChunks(fileSize, head, tail));
  }

  /// Computes the OSDB hash directly from in-memory [bytes] (at least 64KB).
  static Result<String, EchoError> hashBytes(Uint8List bytes) {
    if (bytes.length < chunkBytes) {
      return const Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '数据小于 64KB，无法计算 OSDB 指纹',
        ),
      );
    }
    final head = Uint8List.sublistView(bytes, 0, chunkBytes);
    final tail = Uint8List.sublistView(bytes, bytes.length - chunkBytes);
    return Ok<String, EchoError>(_computeFromChunks(bytes.length, head, tail));
  }

  static String _computeFromChunks(
    int fileSize,
    Uint8List head,
    Uint8List tail,
  ) {
    // Use BigInt unsigned 64-bit arithmetic so behavior is identical on 64-bit
    // native VMs and JS/web runtimes.
    final mask64 = (BigInt.one << 64) - BigInt.one;
    var hash = BigInt.from(fileSize) & mask64;

    BigInt addChunk(BigInt acc, Uint8List chunk) {
      var out = acc;
      final limit = chunk.length - (chunk.length % 8);
      for (var i = 0; i < limit; i += 8) {
        final lo = chunk[i] |
            (chunk[i + 1] << 8) |
            (chunk[i + 2] << 16) |
            (chunk[i + 3] << 24);
        final hi = chunk[i + 4] |
            (chunk[i + 5] << 8) |
            (chunk[i + 6] << 16) |
            (chunk[i + 7] << 24);
        final word = (BigInt.from(hi) << 32) | BigInt.from(lo);
        out = (out + word) & mask64;
      }
      return out;
    }

    hash = addChunk(hash, head);
    hash = addChunk(hash, tail);
    return hash.toRadixString(16).padLeft(16, '0');
  }
}
