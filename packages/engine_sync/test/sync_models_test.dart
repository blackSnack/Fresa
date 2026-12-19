import 'package:engine_sync/engine_sync.dart';
import 'package:test/test.dart';

void main() {
  test('creates and round-trips a local sync operation', () {
    final operation = SyncOperation.create(
      deviceId: 'device-a',
      entityType: 'flashcard',
      entityId: 'card-1',
      kind: SyncOperationKind.upsert,
      payload: <String, Object?>{'status': 'active', 'reps': 2},
      createdAt: 1234,
    );

    final restored = SyncOperation.fromJson(operation.toJson());
    expect(restored.opId, operation.opId);
    expect(restored.deviceId, 'device-a');
    expect(restored.kind, SyncOperationKind.upsert);
    expect(restored.payloadJson, '{"status":"active","reps":2}');
    expect(restored.createdAt, 1234);
  });

  test('rejects unknown operation kinds instead of silently dropping them', () {
    expect(
      () => SyncOperation.fromJson(<String, Object?>{
        'opId': 'op-1',
        'deviceId': 'device-a',
        'entityType': 'flashcard',
        'entityId': 'card-1',
        'opType': 'unknown',
        'payloadJson': '{}',
        'createdAt': 1234,
      }),
      throwsFormatException,
    );
  });

  test('sealed envelope and pairing ticket preserve wire fields', () {
    const envelope = SealedSyncEnvelope(
      version: 1,
      sessionId: 'session-1',
      senderDeviceId: 'device-a',
      nonceBase64: 'nonce',
      ciphertextBase64: 'opaque-ciphertext',
      associatedDataBase64: 'aad',
    );
    expect(
      SealedSyncEnvelope.fromJson(envelope.toJson()).toJson(),
      envelope.toJson(),
    );

    const ticket = RelayPairingTicket(
      sessionId: 'session-1',
      code: '123456',
      expiresAt: 2000,
    );
    expect(ticket.isExpired(nowMs: 1999), isFalse);
    expect(ticket.isExpired(nowMs: 2000), isTrue);
    expect(RelayPairingTicket.fromJson(ticket.toJson()).code, '123456');
  });
}
