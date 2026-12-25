import 'dart:convert';

import 'package:core_foundation/core_foundation.dart';

/// Operation kinds accepted by the Relay append-only log.
enum SyncOperationKind {
  upsert('upsert'),
  delete('delete'),
  appendLog('append_log');

  const SyncOperationKind(this.value);

  final String value;

  static SyncOperationKind fromValue(String value) =>
      SyncOperationKind.values.firstWhere(
        (kind) => kind.value == value,
        orElse: () =>
            throw FormatException('Unknown sync operation kind: $value'),
      );
}

/// A local-first mutation waiting to be sealed and pushed to Relay.
final class SyncOperation {
  const SyncOperation({
    required this.opId,
    required this.deviceId,
    required this.entityType,
    required this.entityId,
    required this.kind,
    required this.payloadJson,
    required this.createdAt,
    this.localSeq,
    this.pushedCursor = 0,
    this.libraryId,
  });

  factory SyncOperation.create({
    required String deviceId,
    required String entityType,
    required String entityId,
    required SyncOperationKind kind,
    required Map<String, Object?> payload,
    StudyLibraryId? libraryId,
    int? createdAt,
  }) {
    return SyncOperation(
      opId: UuidV7.generate(),
      deviceId: deviceId,
      entityType: entityType,
      entityId: entityId,
      kind: kind,
      payloadJson: jsonEncode(payload),
      createdAt: createdAt ?? DateTime.now().toUtc().millisecondsSinceEpoch,
      libraryId: libraryId,
    );
  }

  factory SyncOperation.fromJson(Map<String, Object?> json) {
    final rawLibraryId = json['libraryId'];
    final libraryId = rawLibraryId is String && rawLibraryId.isNotEmpty
        ? StudyLibraryId.parse(rawLibraryId).valueOrNull
        : null;
    return SyncOperation(
      opId: _requiredString(json, 'opId'),
      deviceId: _requiredString(json, 'deviceId'),
      entityType: _requiredString(json, 'entityType'),
      entityId: _requiredString(json, 'entityId'),
      kind: SyncOperationKind.fromValue(_requiredString(json, 'opType')),
      payloadJson: _requiredString(json, 'payloadJson'),
      createdAt: _requiredInt(json, 'createdAt'),
      localSeq: (json['localSeq'] as num?)?.toInt(),
      pushedCursor: (json['pushedCursor'] as num?)?.toInt() ?? 0,
      libraryId: libraryId,
    );
  }

  final int? localSeq;
  final String opId;
  final String deviceId;
  final String entityType;
  final String entityId;
  final SyncOperationKind kind;
  final String payloadJson;
  final int pushedCursor;
  final int createdAt;

  /// Reserved originating study library identifier for future sync (D25/D29).
  final StudyLibraryId? libraryId;

  Map<String, Object?> toJson() => <String, Object?>{
        if (localSeq != null) 'localSeq': localSeq,
        'opId': opId,
        'deviceId': deviceId,
        'entityType': entityType,
        'entityId': entityId,
        'opType': kind.value,
        'payloadJson': payloadJson,
        'pushedCursor': pushedCursor,
        'createdAt': createdAt,
        if (libraryId != null) 'libraryId': libraryId!.value,
      };
}

/// Opaque sealed payload sent through Relay. The server never interprets the
/// ciphertext; the sodium-backed [SyncSealer] owns encryption and decryption.
final class SealedSyncEnvelope {
  const SealedSyncEnvelope({
    required this.version,
    required this.sessionId,
    required this.senderDeviceId,
    required this.nonceBase64,
    required this.ciphertextBase64,
    required this.associatedDataBase64,
  });

  factory SealedSyncEnvelope.fromJson(Map<String, Object?> json) {
    return SealedSyncEnvelope(
      version: _requiredInt(json, 'version'),
      sessionId: _requiredString(json, 'sessionId'),
      senderDeviceId: _requiredString(json, 'senderDeviceId'),
      nonceBase64: _requiredString(json, 'nonce'),
      ciphertextBase64: _requiredString(json, 'ciphertext'),
      associatedDataBase64: _requiredString(json, 'associatedData'),
    );
  }

  final int version;
  final String sessionId;
  final String senderDeviceId;
  final String nonceBase64;
  final String ciphertextBase64;
  final String associatedDataBase64;

  Map<String, Object?> toJson() => <String, Object?>{
        'version': version,
        'sessionId': sessionId,
        'senderDeviceId': senderDeviceId,
        'nonce': nonceBase64,
        'ciphertext': ciphertextBase64,
        'associatedData': associatedDataBase64,
      };
}

/// Relay pairing ticket returned by the 180-second code exchange.
final class RelayPairingTicket {
  const RelayPairingTicket({
    required this.sessionId,
    required this.code,
    required this.expiresAt,
  });

  factory RelayPairingTicket.fromJson(Map<String, Object?> json) {
    return RelayPairingTicket(
      sessionId: _requiredString(json, 'sessionId'),
      code: _requiredString(json, 'code'),
      expiresAt: _requiredInt(json, 'expiresAt'),
    );
  }

  final String sessionId;
  final String code;
  final int expiresAt;

  bool isExpired({int? nowMs}) =>
      (nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch) >= expiresAt;

  Map<String, Object?> toJson() => <String, Object?>{
        'sessionId': sessionId,
        'code': code,
        'expiresAt': expiresAt,
      };
}

final class SyncPushAck {
  const SyncPushAck({
    required this.nextCursor,
    required this.acceptedOperationIds,
  });

  final int nextCursor;
  final List<String> acceptedOperationIds;
}

final class SyncPullPage {
  const SyncPullPage({required this.nextCursor, required this.envelopes});

  final int nextCursor;
  final List<SealedSyncEnvelope> envelopes;
}

String _requiredString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is String && value.isNotEmpty) return value;
  throw FormatException('Missing sync field: $key');
}

int _requiredInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is num) return value.toInt();
  throw FormatException('Missing sync field: $key');
}
