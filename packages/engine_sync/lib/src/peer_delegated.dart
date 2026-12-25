import 'dart:async';

import 'package:core_foundation/core_foundation.dart';

import 'peer_rpc_service.dart';
import 'peer_transport.dart';

/// Composition wrapper allowing mobile/tablet devices to delegate desktop-only
/// operations (`resolve` / `download`) to an online authorized paired PC over
/// [PeerRpcService].
final class PeerDelegated<T> {
  const PeerDelegated({
    required this.serviceTypeId,
    required this.rpcService,
    required this.localDeviceId,
  });

  final String serviceTypeId;
  final PeerRpcService rpcService;
  final String localDeviceId;

  Future<Result<PeerDeviceCapability, EchoError>> _selectPeer({
    CancelToken? cancelToken,
  }) async {
    final peersRes = await rpcService.listAvailablePeers(
      requiredServiceTypeId: serviceTypeId,
      cancelToken: cancelToken,
    );
    if (peersRes.isErr) {
      return Err<PeerDeviceCapability, EchoError>(peersRes.errorOrNull!);
    }
    final peers = peersRes.valueOrNull!
        .where((p) => p.online && p.exposedServiceTypeIds.contains(serviceTypeId))
        .toList(growable: false);
    if (peers.isEmpty) {
      return const Err<PeerDeviceCapability, EchoError>(
        EchoError(
          code: EchoErrorCode.peerOffline,
          message: '未找到在线且已授权的电脑端设备，请先在电脑端启动 Echo Speak 并开启远程下载授权',
        ),
      );
    }
    return Ok<PeerDeviceCapability, EchoError>(peers.first);
  }

  /// Sends an encrypted `resolve` RPC to the online authorized PC peer.
  Future<Result<Map<String, Object?>, EchoError>> delegateResolve(
    Uri sourceUrl, {
    StudyLibraryId? originLibraryId,
    CancelToken? cancelToken,
    int ttlMs = 30000,
  }) async {
    final peerRes = await _selectPeer(cancelToken: cancelToken);
    if (peerRes.isErr) {
      return Err<Map<String, Object?>, EchoError>(peerRes.errorOrNull!);
    }
    final reqId = 'req_${UuidV7.generate()}';
    final terminalRes = await rpcService.invoke(
      PeerRpcRequest(
        requestId: reqId,
        requesterDeviceId: localDeviceId,
        targetDeviceId: peerRes.valueOrNull!.deviceId,
        serviceTypeId: serviceTypeId,
        action: 'resolve',
        payload: <String, Object?>{'url': sourceUrl.toString()},
        issuedAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
        ttlMs: ttlMs,
        originLibraryId: originLibraryId,
      ),
      cancelToken: cancelToken,
    );
    if (terminalRes.isErr) {
      return Err<Map<String, Object?>, EchoError>(terminalRes.errorOrNull!);
    }
    final terminal = terminalRes.valueOrNull!;
    if (!terminal.ok) {
      return Err<Map<String, Object?>, EchoError>(
        terminal.error ??
            const EchoError(code: EchoErrorCode.unknown, message: '远程解析失败'),
      );
    }
    return Ok<Map<String, Object?>, EchoError>(
      terminal.result ?? const <String, Object?>{},
    );
  }

  /// Sends an encrypted `download` RPC referencing a PC-cached `manifestId` and
  /// returns an unambiguous [TaskHandle] carrying live progress and final receipt.
  TaskHandle<Map<String, Object?>> delegateDownload({
    required String manifestId,
    String? videoStreamId,
    String? audioStreamId,
    List<String> subtitleTrackIds = const <String>[],
    StudyLibraryId? originLibraryId,
    CancelToken? cancelToken,
    int ttlMs = 120000,
  }) {
    final token = cancelToken ?? CancelToken();
    final reqId = 'req_${UuidV7.generate()}';
    final progressCtrl = StreamController<TaskProgress>.broadcast();

    final resultFuture = () async {
      try {
        final peerRes = await _selectPeer(cancelToken: token);
        if (peerRes.isErr) {
          return Err<Map<String, Object?>, EchoError>(peerRes.errorOrNull!);
        }
        final peer = peerRes.valueOrNull!;
        String? knownJobId;
        final progSub = rpcService.watchProgress(reqId).listen((evt) {
          knownJobId = evt.jobId;
          if (!progressCtrl.isClosed) {
            progressCtrl.add(
              TaskProgress(
                completed: (evt.fraction * 100).round(),
                total: 100,
                message: evt.message.isNotEmpty ? evt.message : evt.stage,
              ),
            );
          }
        });
        void cancelListener() {
          final jid = knownJobId;
          if (jid != null && jid.isNotEmpty) {
            unawaited(
              rpcService.invoke(
                PeerRpcRequest(
                  requestId: 'req_${UuidV7.generate()}',
                  requesterDeviceId: localDeviceId,
                  targetDeviceId: peer.deviceId,
                  serviceTypeId: serviceTypeId,
                  action: 'cancel',
                  payload: <String, Object?>{'jobId': jid},
                  issuedAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
                ),
              ),
            );
          }
        }
        token.addListener(cancelListener);

        try {
          final terminalRes = await rpcService.invoke(
            PeerRpcRequest(
              requestId: reqId,
              requesterDeviceId: localDeviceId,
              targetDeviceId: peer.deviceId,
              serviceTypeId: serviceTypeId,
              action: 'download',
              payload: <String, Object?>{
                'manifestId': manifestId,
                if (videoStreamId != null) 'videoStreamId': videoStreamId,
                if (audioStreamId != null) 'audioStreamId': audioStreamId,
                'subtitleTrackIds': subtitleTrackIds,
              },
              issuedAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
              ttlMs: ttlMs,
              originLibraryId: originLibraryId,
            ),
            cancelToken: token,
          );
          if (terminalRes.isErr) {
            return Err<Map<String, Object?>, EchoError>(terminalRes.errorOrNull!);
          }
          final terminal = terminalRes.valueOrNull!;
          if (!terminal.ok) {
            return Err<Map<String, Object?>, EchoError>(
              terminal.error ??
                  const EchoError(code: EchoErrorCode.unknown, message: '远程下载失败'),
            );
          }
          if (!progressCtrl.isClosed) {
            progressCtrl.add(
              const TaskProgress(
                completed: 100,
                total: 100,
                message: '电脑端已完成下载',
                isDone: true,
              ),
            );
          }
          return Ok<Map<String, Object?>, EchoError>(
            terminal.result ?? const <String, Object?>{},
          );
        } finally {
          token.removeListener(cancelListener);
          await progSub.cancel();
        }
      } finally {
        if (!progressCtrl.isClosed) {
          await progressCtrl.close();
        }
      }
    }();

    return TaskHandle<Map<String, Object?>>(
      progress: progressCtrl.stream,
      result: resultFuture,
      cancelToken: token,
    );
  }
}
