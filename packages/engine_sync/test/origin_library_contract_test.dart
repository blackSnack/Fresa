import 'package:core_foundation/core_foundation.dart';
import 'package:engine_sync/engine_sync.dart';
import 'package:test/test.dart';

void main() {
  group('D25/D29 reserved origin library contracts', () {
    test('PeerRpcRequest round-trips originLibraryId and omits when absent', () {
      const withLang = PeerRpcRequest(
        requestId: 'req-1',
        requesterDeviceId: 'ios-1',
        targetDeviceId: 'win-1',
        serviceTypeId: 'builtin_import_stream',
        action: 'resolve',
        payload: <String, Object?>{'url': 'https://example.com/a.mp4'},
        issuedAtMs: 1000,
        originLibraryId: StudyLibraryId.en,
      );
      final encoded = withLang.toJson();
      expect(encoded['originLibraryId'], 'en');
      expect(
        PeerRpcRequest.fromJson(encoded).originLibraryId,
        StudyLibraryId.en,
      );

      const withoutLang = PeerRpcRequest(
        requestId: 'req-2',
        requesterDeviceId: 'ios-1',
        targetDeviceId: 'win-1',
        serviceTypeId: 'builtin_import_stream',
        action: 'resolve',
        payload: <String, Object?>{},
        issuedAtMs: 1000,
      );
      final encodedLegacy = withoutLang.toJson();
      expect(encodedLegacy.containsKey('originLibraryId'), isFalse);
      expect(PeerRpcRequest.fromJson(encodedLegacy).originLibraryId, isNull);
    });

    test('SyncOperation round-trips libraryId and omits when absent', () {
      final op = SyncOperation.create(
        deviceId: 'win-1',
        entityType: 'clip',
        entityId: 'clip-1',
        kind: SyncOperationKind.upsert,
        payload: const <String, Object?>{'title': 'hello'},
        libraryId: StudyLibraryId.es,
        createdAt: 1000,
      );
      final encoded = op.toJson();
      expect(encoded['libraryId'], 'es');
      expect(SyncOperation.fromJson(encoded).libraryId, StudyLibraryId.es);

      final legacy = SyncOperation.create(
        deviceId: 'win-1',
        entityType: 'clip',
        entityId: 'clip-2',
        kind: SyncOperationKind.upsert,
        payload: const <String, Object?>{},
        createdAt: 1000,
      );
      final encodedLegacy = legacy.toJson();
      expect(encodedLegacy.containsKey('libraryId'), isFalse);
      expect(SyncOperation.fromJson(encodedLegacy).libraryId, isNull);
    });
  });
}
