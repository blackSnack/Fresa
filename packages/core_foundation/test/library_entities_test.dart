import 'dart:math';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:test/test.dart';

void main() {
  group('UuidV4', () {
    test('generates canonical lowercase RFC 4122 v4 identifiers without duplicates',
        () {
      final generated = <String>{};
      for (var i = 0; i < 500; i++) {
        final id = UuidV4.generate();
        expect(UuidV4.isValid(id), isTrue, reason: 'Invalid UUIDv4: $id');
        expect(generated.add(id), isTrue, reason: 'Duplicate UUIDv4: $id');
      }
    });

    test('sets version 4 and RFC 4122 variant bits deterministically', () {
      final seeded = UuidV4.generate(random: Random(42));
      expect(UuidV4.isValid(seeded), isTrue);
      expect(seeded[14], '4');
      expect('89ab', contains(seeded[19]));
    });

    test('rejects UUIDv7 and malformed strings', () {
      expect(UuidV4.isValid(UuidV7.generate()), isFalse);
      expect(UuidV4.isValid('not-a-uuid'), isFalse);
      expect(UuidV4.isValid('550E8400-E29B-41D4-A716-446655440000'), isFalse);
    });
  });

  group('ReviewLogRecord invariants', () {
    test('accepts flashcard target without dictationItemId', () {
      final result = ReviewLogRecord.create(
        id: 'rl-1',
        targetKind: ReviewTargetKind.flashcard,
        cardId: 'card-1',
        sourceModule: 'flashcard',
        rating: 3,
        elapsedMs: 1200,
        reviewedAt: 1000,
      );
      expect(result.isOk, isTrue);
      expect(result.valueOrNull!.targetKind, ReviewTargetKind.flashcard);
      expect(result.valueOrNull!.cardId, 'card-1');
      expect(result.valueOrNull!.dictationItemId, isNull);
    });

    test('accepts dictation target without fake flashcard anchor row', () {
      final result = ReviewLogRecord.create(
        id: 'rl-2',
        targetKind: ReviewTargetKind.dictation,
        dictationItemId: 'dict-1',
        sourceModule: 'dictation',
        rating: 1,
        reviewedAt: 2000,
      );
      expect(result.isOk, isTrue);
      expect(result.valueOrNull!.cardId, isNull);
      expect(result.valueOrNull!.dictationItemId, 'dict-1');
    });

    test('rejects mismatched or missing target identifiers and negative elapsedMs',
        () {
      expect(
        ReviewLogRecord.create(
          id: 'bad-1',
          targetKind: ReviewTargetKind.flashcard,
          sourceModule: 'flashcard',
          rating: 1,
          reviewedAt: 1000,
        ).isErr,
        isTrue,
      );
      expect(
        ReviewLogRecord.create(
          id: 'bad-2',
          targetKind: ReviewTargetKind.dictation,
          cardId: 'dictation-anchor-en',
          dictationItemId: 'dict-1',
          sourceModule: 'dictation',
          rating: 1,
          reviewedAt: 1000,
        ).isErr,
        isTrue,
      );
      expect(
        ReviewLogRecord.create(
          id: 'bad-3',
          targetKind: ReviewTargetKind.flashcard,
          cardId: 'card-1',
          sourceModule: 'flashcard',
          rating: 3,
          elapsedMs: -5,
          reviewedAt: 1000,
        ).isErr,
        isTrue,
      );
    });
  });

  group('RemoteConnectionRecord binary equality', () {
    test('copies encrypted bytes defensively and compares content equality', () {
      final raw = Uint8List.fromList(<int>[1, 2, 3, 4]);
      final a = RemoteConnectionRecord(
        id: 'conn-1',
        protocol: RemoteProtocol.webdav,
        name: 'Home WebDAV',
        endpointUrl: 'https://example.com/dav',
        authEncrypted: raw,
        updatedAt: 100,
      );
      raw[0] = 99;
      final b = RemoteConnectionRecord(
        id: 'conn-1',
        protocol: RemoteProtocol.webdav,
        name: 'Home WebDAV',
        endpointUrl: 'https://example.com/dav',
        authEncrypted: Uint8List.fromList(<int>[1, 2, 3, 4]),
        updatedAt: 100,
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });
  });
}
