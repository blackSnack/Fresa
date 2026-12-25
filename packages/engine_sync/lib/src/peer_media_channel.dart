import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:meta/meta.dart';

/// Request for opening a media byte stream or file pull from a paired host
/// device over a transport channel strictly separate from durable sync logs
/// (`SyncRelayTransport`), ephemeral RPC (`PeerRpcChannel`), and media sources
/// (`VfsAdapter`) (#123 §4, ADR-0007).
@immutable
final class PeerMediaStreamRequest {
  const PeerMediaStreamRequest({
    required this.requestId,
    required this.hostDeviceId,
    required this.mediaId,
    required this.originLibraryId,
    this.startByte = 0,
    this.endByte,
  });

  final String requestId;
  final String hostDeviceId;
  final String mediaId;

  /// Originating study library owning the media reference (D25/D29).
  final StudyLibraryId originLibraryId;
  final int startByte;
  final int? endByte;
}

/// One ordered chunk delivered by [PeerMediaChannel].
@immutable
final class PeerMediaStreamChunk {
  const PeerMediaStreamChunk({
    required this.requestId,
    required this.offsetBytes,
    required this.bytes,
    required this.isLast,
    this.totalBytes,
  });

  final String requestId;
  final int offsetBytes;
  final Uint8List bytes;
  final bool isLast;
  final int? totalBytes;
}

/// Receipt emitted after a full media file transfer completes.
@immutable
final class PeerMediaTransferReceipt {
  const PeerMediaTransferReceipt({
    required this.requestId,
    required this.mediaId,
    required this.originLibraryId,
    required this.bytesTransferred,
    required this.sha256Hex,
  });

  final String requestId;
  final String mediaId;
  final StudyLibraryId originLibraryId;
  final int bytesTransferred;
  final String sha256Hex;
}

/// Frozen Stage 3 seam for peer-to-peer / LAN / Relay **media byte transport**.
///
/// Architectural invariants (#123 §4):
/// - Transport is NOT a media source (`VfsAdapter` / `MediaImportProvider`).
/// - Media bytes MUST NOT travel over [SyncRelayTransport] (durable op log) or
///   [PeerRpcChannel] (small ephemeral TTL control frames).
/// - No concrete Stage 3 implementation is provided in Stage 2.95.
abstract interface class PeerMediaChannel {
  String get channelId;

  /// Opens a cancellable ranged media stream from an online paired host device.
  Stream<Result<PeerMediaStreamChunk, EchoError>> streamMediaBytes(
    PeerMediaStreamRequest request, {
    required CancelToken cancelToken,
  });

  /// Downloads a full media object or clip blob with progress and cancellation.
  TaskHandle<PeerMediaTransferReceipt> pullMediaFile(
    PeerMediaStreamRequest request,
  );
}
