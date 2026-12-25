import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

import 'sync_models.dart';

/// Cryptographic seam for Relay envelopes.
///
/// The production implementation must be backed by sodium XChaCha20-Poly1305
/// and device keys. This interface deliberately has no plaintext fallback.
abstract interface class SyncSealer {
  Future<Result<SealedSyncEnvelope, EchoError>> seal({
    required String sessionId,
    required String senderDeviceId,
    required Uint8List plaintext,
    required Uint8List associatedData,
  });

  Future<Result<Uint8List, EchoError>> open({
    required SealedSyncEnvelope envelope,
    required Uint8List associatedData,
  });
}

/// Transport seam for Cloudflare Workers + Durable Objects Relay.
///
/// The transport only moves opaque envelopes and cursors. It must not inspect
/// operation payloads or expose database terminology to the UI layer.
abstract interface class SyncRelayTransport {
  Future<Result<RelayPairingTicket, EchoError>> createPairing({
    required String deviceId,
  });

  Future<Result<RelayPairingTicket, EchoError>> joinPairing({
    required String code,
    required String deviceId,
  });

  Future<Result<SyncPushAck, EchoError>> push({
    required String sessionId,
    required List<SealedSyncEnvelope> envelopes,
    CancelToken? cancelToken,
  });

  Future<Result<SyncPullPage, EchoError>> pull({
    required String sessionId,
    required int afterCursor,
    CancelToken? cancelToken,
  });
}

/// Local queue seam used by feature modules to append mutations without
/// depending on the Relay implementation.
abstract interface class SyncOperationQueue {
  Future<Result<SyncOperation, EchoError>> append(SyncOperation operation);

  Future<Result<List<SyncOperation>, EchoError>> pending({int limit = 100});

  Future<Result<void, EchoError>> markPushed({
    required Iterable<String> operationIds,
    required int cursor,
  });
}
