import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

import 'vfs_models.dart';

typedef VfsRangeReader = Future<Result<VfsByteSlice, EchoError>> Function(
  int offset,
  int length,
  CancelToken? cancelToken,
);

/// Bounded ring chunk pre-read buffer with generation guard against stale seeks.
final class RingPreReadBuffer {
  RingPreReadBuffer({
    required VfsRangeReader reader,
    this.chunkSize = 256 * 1024,
    this.maxBytes = 4 * 1024 * 1024,
  }) : _reader = reader {
    if (chunkSize <= 0) {
      throw ArgumentError.value(chunkSize, 'chunkSize', 'Must be > 0');
    }
    if (maxBytes < chunkSize) {
      throw ArgumentError.value(maxBytes, 'maxBytes', 'Must be >= chunkSize');
    }
  }

  final VfsRangeReader _reader;
  final int chunkSize;
  final int maxBytes;

  final Map<int, Uint8List> _chunks = <int, Uint8List>{};
  final Queue<int> _order = Queue<int>();
  int _cachedBytes = 0;
  int _generation = 0;
  int? _lastReadEnd;
  Future<void>? _pendingPrefetch;

  int get cachedBytes => _cachedBytes;
  int get generation => _generation;

  /// Reads `[offset, offset + length)` using cached chunks or upstream [_reader].
  Future<Result<Uint8List, EchoError>> read({
    required int offset,
    required int length,
    CancelToken? cancelToken,
    bool prefetchAhead = true,
  }) async {
    if (offset < 0 || length <= 0) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '无效读取偏移或长度'),
      );
    }
    if (cancelToken?.isCancelled ?? false) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '读取已取消'),
      );
    }

    // Detect out-of-window seeks and bump generation to invalidate in-flight prefetches.
    if (_lastReadEnd != null && (offset - _lastReadEnd!).abs() > maxBytes) {
      _generation++;
      _evictAll();
    }

    final activeGen = _generation;
    final firstChunk = (offset ~/ chunkSize) * chunkSize;
    final lastByte = offset + length - 1;
    final lastChunk = (lastByte ~/ chunkSize) * chunkSize;

    final out = BytesBuilder(copy: false);
    var totalRead = 0;
    var lastChunkStart = firstChunk;

    for (var chunkStart = firstChunk; chunkStart <= lastChunk; chunkStart += chunkSize) {
      lastChunkStart = chunkStart;
      var chunkData = _chunks[chunkStart];
      if (chunkData == null) {
        final fetchRes = await _reader(chunkStart, chunkSize, cancelToken);
        if (cancelToken?.isCancelled ?? false) {
          return const Err<Uint8List, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '读取已取消'),
          );
        }
        if (fetchRes.isErr) {
          return Err<Uint8List, EchoError>(fetchRes.errorOrNull!);
        }
        final slice = fetchRes.valueOrNull!;
        chunkData = slice.bytes;
        if (_generation == activeGen && chunkData.isNotEmpty) {
          _storeChunk(chunkStart, chunkData);
        }
      }

      if (chunkData.isEmpty) break;
      final startInChunk = (offset > chunkStart) ? (offset - chunkStart) : 0;
      if (startInChunk >= chunkData.length) break;

      final remainingNeeded = length - totalRead;
      final availableInChunk = chunkData.length - startInChunk;
      final take =
          remainingNeeded < availableInChunk ? remainingNeeded : availableInChunk;
      out.add(chunkData.sublist(startInChunk, startInChunk + take));
      totalRead += take;
      if (chunkData.length < chunkSize || totalRead >= length) {
        break;
      }
    }

    _lastReadEnd = offset + totalRead;

    if (prefetchAhead &&
        !(cancelToken?.isCancelled ?? false) &&
        _generation == activeGen) {
      final nextChunkStart = lastChunkStart + chunkSize;
      if (!_chunks.containsKey(nextChunkStart)) {
        _pendingPrefetch = _runPrefetch(
          chunkStart: nextChunkStart,
          expectedGeneration: activeGen,
          cancelToken: cancelToken,
        );
      }
    }

    return Ok<Uint8List, EchoError>(out.takeBytes());
  }

  Future<void> _runPrefetch({
    required int chunkStart,
    required int expectedGeneration,
    CancelToken? cancelToken,
  }) async {
    final res = await _reader(chunkStart, chunkSize, cancelToken);
    if (res.isErr) return;
    if (_generation != expectedGeneration || (cancelToken?.isCancelled ?? false)) {
      return;
    }
    final bytes = res.valueOrNull!.bytes;
    if (bytes.isEmpty) return;
    _storeChunk(chunkStart, bytes);
  }

  /// Waits for any background ahead-prefetch operation to finish (useful in tests).
  Future<void> waitForPendingPrefetch() async {
    final pending = _pendingPrefetch;
    if (pending != null) {
      await pending;
    }
  }

  void _storeChunk(int chunkStart, Uint8List data) {
    final existing = _chunks.remove(chunkStart);
    if (existing != null) {
      _cachedBytes -= existing.length;
      _order.remove(chunkStart);
    }

    _chunks[chunkStart] = data;
    _order.addLast(chunkStart);
    _cachedBytes += data.length;

    while (_cachedBytes > maxBytes && _order.isNotEmpty) {
      final oldestKey = _order.removeFirst();
      final evicted = _chunks.remove(oldestKey);
      if (evicted != null) {
        _cachedBytes -= evicted.length;
      }
    }
  }

  void _evictAll() {
    _chunks.clear();
    _order.clear();
    _cachedBytes = 0;
  }

  /// Clears all buffered chunks and invalidates in-flight prefetches.
  void clear() {
    _generation++;
    _evictAll();
    _lastReadEnd = null;
  }
}
