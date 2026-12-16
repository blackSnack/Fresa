import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:test/test.dart';

void main() {
  group('RingPreReadBuffer (#21)', () {
    test('hits sequential prefetched chunks without redundant upstream reads and enforces maxBytes eviction', () async {
      final backing = Uint8List.fromList(List<int>.generate(64, (i) => (i + 1) & 0xff));
      var readerCalls = 0;

      final buffer = RingPreReadBuffer(
        chunkSize: 8,
        maxBytes: 16,
        reader: (offset, length, cancelToken) async {
          readerCalls++;
          final end = (offset + length).clamp(0, backing.length);
          return Ok<VfsByteSlice, EchoError>(
            VfsByteSlice(
              offset: offset,
              bytes: backing.sublist(offset, end),
              totalSize: backing.length,
            ),
          );
        },
      );

      final first = await buffer.read(offset: 0, length: 8, prefetchAhead: true);
      expect(first.isOk, isTrue);
      expect(first.valueOrNull, equals(backing.sublist(0, 8)));

      await buffer.waitForPendingPrefetch();
      expect(readerCalls, 2); // chunk 0..8 + prefetched chunk 8..16
      expect(buffer.cachedBytes, lessThanOrEqualTo(16));

      // Reading chunk 8..16 should hit cache directly without a 3rd reader call
      final second = await buffer.read(offset: 8, length: 8, prefetchAhead: false);
      expect(second.isOk, isTrue);
      expect(second.valueOrNull, equals(backing.sublist(8, 16)));
      expect(readerCalls, 2);

      // Advance further to verify eviction keeps cachedBytes <= maxBytes
      final third = await buffer.read(offset: 16, length: 8, prefetchAhead: false);
      expect(third.valueOrNull, equals(backing.sublist(16, 24)));
      expect(buffer.cachedBytes, lessThanOrEqualTo(16));
    });

    test('bumps generation on out-of-window seek so stale late prefetch cannot pollute cache', () async {
      final backing = Uint8List.fromList(List<int>.generate(64, (i) => i));
      final stalePrefetchGate = Completer<void>();

      final buffer = RingPreReadBuffer(
        chunkSize: 8,
        maxBytes: 16,
        reader: (offset, length, cancelToken) async {
          if (offset == 8) {
            await stalePrefetchGate.future;
          }
          final end = (offset + length).clamp(0, backing.length);
          return Ok<VfsByteSlice, EchoError>(
            VfsByteSlice(
              offset: offset,
              bytes: backing.sublist(offset, end),
              totalSize: backing.length,
            ),
          );
        },
      );

      final genBefore = buffer.generation;
      final head = await buffer.read(offset: 0, length: 8, prefetchAhead: true);
      expect(head.isOk, isTrue);

      // Seek outside maxBytes window (offset 40) while offset=8 prefetch is still in flight
      final seeked = await buffer.read(offset: 40, length: 8, prefetchAhead: false);
      expect(seeked.isOk, isTrue);
      expect(seeked.valueOrNull, equals(backing.sublist(40, 48)));
      expect(buffer.generation, greaterThan(genBefore));

      // Now release stale prefetch; it must NOT add chunk 8 back into cache
      stalePrefetchGate.complete();
      await buffer.waitForPendingPrefetch();
      expect(buffer.cachedBytes, 8);
    });
  });
}
