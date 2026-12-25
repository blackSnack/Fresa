import 'dart:async';

import 'package:core_foundation/core_foundation.dart';

import 'sync_contracts.dart';
import 'sync_models.dart';

/// Describes an online paired device and the desktop-hosted service types it
/// currently authorizes for remote peer delegation.
final class PeerDeviceCapability {
  const PeerDeviceCapability({
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.online,
    required this.exposedServiceTypeIds,
    required this.lastSeenAt,
  });

  final String deviceId;
  final String deviceName;
  /// `windows` | `macos` | `ios` | `ipados`
  final String platform;
  final bool online;
  final List<String> exposedServiceTypeIds;
  final int lastSeenAt;
}

/// Encrypted, **ephemeral (non-persisted)** frame exchanged on the RPC plane.
///
/// MUST NEVER be appended to the durable [SyncOperationQueue] / Relay log.
final class EphemeralSealedFrame {
  const EphemeralSealedFrame({
    required this.frameId,
    required this.requestId,
    required this.senderDeviceId,
    required this.targetDeviceId,
    required this.kind,
    required this.envelope,
    required this.expiresAtMs,
  });

  final String frameId;
  final String requestId;
  final String senderDeviceId;
  final String targetDeviceId;
  /// `'request'` | `'progress'` | `'terminal'` | `'cancel'` | `'status_query'`
  final String kind;
  final SealedSyncEnvelope envelope;
  final int expiresAtMs;

  bool isExpired({int? nowMs}) =>
      (nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch) >= expiresAtMs;
}

/// Plaintext payload (encrypted before transmission via [SyncSealer]) for an
/// ephemeral peer RPC request.
final class PeerRpcRequest {
  const PeerRpcRequest({
    required this.requestId,
    required this.requesterDeviceId,
    required this.targetDeviceId,
    required this.serviceTypeId,
    required this.action,
    required this.payload,
    required this.issuedAtMs,
    this.ttlMs = 60000,
    this.originLibraryId,
  });

  final String requestId;
  final String requesterDeviceId;
  final String targetDeviceId;
  final String serviceTypeId;
  /// `'resolve'` | `'download'` | `'cancel'` | `'status_query'`
  final String action;
  /// Must NEVER include a client-supplied `destinationDir` for downloads.
  final Map<String, Object?> payload;
  final int issuedAtMs;
  final int ttlMs;

  /// Reserved originating study library identifier for remote delegation (D25/D29).
  final StudyLibraryId? originLibraryId;

  int get expiresAtMs => issuedAtMs + ttlMs;

  Map<String, Object?> toJson() => <String, Object?>{
        'requestId': requestId,
        'requesterDeviceId': requesterDeviceId,
        'targetDeviceId': targetDeviceId,
        'serviceTypeId': serviceTypeId,
        'action': action,
        'payload': payload,
        'issuedAtMs': issuedAtMs,
        'ttlMs': ttlMs,
        if (originLibraryId != null) 'originLibraryId': originLibraryId!.value,
      };

  factory PeerRpcRequest.fromJson(Map<String, Object?> json) {
    final rawPayload = json['payload'];
    final rawOrigin = json['originLibraryId'];
    final originLibraryId = rawOrigin is String && rawOrigin.isNotEmpty
        ? StudyLibraryId.parse(rawOrigin).valueOrNull
        : null;
    return PeerRpcRequest(
      requestId: json['requestId'] as String? ?? '',
      requesterDeviceId: json['requesterDeviceId'] as String? ?? '',
      targetDeviceId: json['targetDeviceId'] as String? ?? '',
      serviceTypeId: json['serviceTypeId'] as String? ?? '',
      action: json['action'] as String? ?? '',
      payload: rawPayload is Map<String, dynamic>
          ? rawPayload.cast<String, Object?>()
          : const <String, Object?>{},
      issuedAtMs: (json['issuedAtMs'] as num?)?.toInt() ?? 0,
      ttlMs: (json['ttlMs'] as num?)?.toInt() ?? 60000,
      originLibraryId: originLibraryId,
    );
  }
}

/// Non-terminal progress update pushed from PC to mobile for an active job.
final class PeerRpcProgressEvent {
  const PeerRpcProgressEvent({
    required this.requestId,
    required this.jobId,
    required this.stage,
    required this.fraction,
    this.bytesTransferred,
    this.totalBytes,
    this.message = '',
  });

  final String requestId;
  final String jobId;
  final String stage;
  final double fraction;
  final int? bytesTransferred;
  final int? totalBytes;
  final String message;

  Map<String, Object?> toJson() => <String, Object?>{
        'requestId': requestId,
        'jobId': jobId,
        'stage': stage,
        'fraction': fraction,
        if (bytesTransferred != null) 'bytesTransferred': bytesTransferred,
        if (totalBytes != null) 'totalBytes': totalBytes,
        'message': message,
      };

  factory PeerRpcProgressEvent.fromJson(Map<String, Object?> json) {
    return PeerRpcProgressEvent(
      requestId: json['requestId'] as String? ?? '',
      jobId: json['jobId'] as String? ?? '',
      stage: json['stage'] as String? ?? '',
      fraction: (json['fraction'] as num?)?.toDouble() ?? 0.0,
      bytesTransferred: (json['bytesTransferred'] as num?)?.toInt(),
      totalBytes: (json['totalBytes'] as num?)?.toInt(),
      message: json['message'] as String? ?? '',
    );
  }
}

/// Explicit terminal event resolving an ephemeral RPC request with either a
/// typed JSON result or a structured [EchoError].
final class PeerRpcTerminalEvent {
  const PeerRpcTerminalEvent.ok({
    required this.requestId,
    required this.result,
    this.jobId,
  })  : ok = true,
        error = null;

  const PeerRpcTerminalEvent.err({
    required this.requestId,
    required this.error,
    this.jobId,
  })  : ok = false,
        result = null;

  final String requestId;
  final String? jobId;
  final bool ok;
  final Map<String, Object?>? result;
  final EchoError? error;

  Map<String, Object?> toJson() => <String, Object?>{
        'requestId': requestId,
        if (jobId != null) 'jobId': jobId,
        'ok': ok,
        if (result != null) 'result': result,
        if (error != null)
          'error': <String, Object?>{
            'code': error!.code.name,
            'message': error!.message,
          },
      };

  factory PeerRpcTerminalEvent.fromJson(Map<String, Object?> json) {
    final ok = json['ok'] == true;
    final requestId = json['requestId'] as String? ?? '';
    final jobId = json['jobId'] as String?;
    if (ok) {
      final rawRes = json['result'];
      return PeerRpcTerminalEvent.ok(
        requestId: requestId,
        jobId: jobId,
        result: rawRes is Map<String, dynamic>
            ? rawRes.cast<String, Object?>()
            : const <String, Object?>{},
      );
    }
    final rawErr = json['error'];
    EchoErrorCode code = EchoErrorCode.unknown;
    String message = '远程执行失败';
    if (rawErr is Map<String, dynamic>) {
      final codeName = rawErr['code'] as String? ?? '';
      for (final candidate in EchoErrorCode.values) {
        if (candidate.name == codeName) {
          code = candidate;
          break;
        }
      }
      message = rawErr['message'] as String? ?? message;
    }
    return PeerRpcTerminalEvent.err(
      requestId: requestId,
      jobId: jobId,
      error: EchoError(code: code, message: message),
    );
  }
}

/// Ephemeral, non-persisted TTL RPC plane isolated from durable sync logs.
abstract interface class PeerRpcChannel {
  Future<Result<List<PeerDeviceCapability>, EchoError>> listAvailablePeers({
    String? requiredServiceTypeId,
    CancelToken? cancelToken,
  });

  Future<Result<void, EchoError>> sendFrame(EphemeralSealedFrame frame);

  Stream<EphemeralSealedFrame> incomingFramesFor(String deviceId);
}

/// Pluggable peer transport infrastructure uniting two strictly separated planes:
/// 1. [dataSyncPlane] — durable append-only cursor log for study metadata/clips
/// 2. [rpcPlane] — ephemeral TTL channel for device-to-device RPC delegation
///
/// Deliberately kept OUTSIDE `ServiceProviderRegistry`: Cloudflare Relay,
/// self-hosted Relay, and future LAN direct transports swap cleanly here.
abstract interface class PeerTransport {
  String get transportId;
  SyncRelayTransport get dataSyncPlane;
  PeerRpcChannel get rpcPlane;
}

/// Semantic alias matching ADR-0004 vocabulary.
typedef RelayChannel = PeerTransport;
