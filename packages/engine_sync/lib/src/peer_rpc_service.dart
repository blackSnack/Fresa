import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';

import 'pc_delegation_policy.dart';
import 'peer_transport.dart';
import 'sync_contracts.dart';

typedef HostResolveHandler = Future<
    Result<
        ({
          String manifestId,
          Map<String, Object?> manifestJson,
          Set<String> videoTrackIds,
          Set<String> audioTrackIds,
          Set<String> subtitleTrackIds,
        }),
        EchoError>> Function(
  String serviceTypeId,
  Map<String, Object?> payload,
);

typedef HostDownloadHandler = Future<Result<Map<String, Object?>, EchoError>>
    Function({
  required String jobId,
  required CachedHostManifest manifest,
  required Map<String, Object?> payload,
  required String lockedDownloadRoot,
  required CancelToken cancelToken,
  required void Function(double fraction, String stage, {int? bytes, int? total})
      onProgress,
});

/// E2EE ephemeral RPC client & PC execution host backed by [SyncSealer],
/// [PeerRpcChannel], [PcDelegationPolicy], and Drift `remote_jobs`.
final class PeerRpcService {
  PeerRpcService({
    required this.localDeviceId,
    required this.sessionId,
    required this.sealer,
    required this.channel,
    this.db,
    this.policy,
    this.hostResolveHandler,
    this.hostDownloadHandler,
    this.availableDiskBytesProvider,
    int Function()? nowMs,
  }) : _nowMs = nowMs ?? (() => DateTime.now().toUtc().millisecondsSinceEpoch);

  final String localDeviceId;
  final String sessionId;
  final SyncSealer sealer;
  final PeerRpcChannel channel;
  final EchoDatabase? db;
  final PcDelegationPolicy? policy;
  final HostResolveHandler? hostResolveHandler;
  final HostDownloadHandler? hostDownloadHandler;
  final int Function()? availableDiskBytesProvider;
  final int Function() _nowMs;

  StreamSubscription<EphemeralSealedFrame>? _sub;
  final Map<String, Completer<PeerRpcTerminalEvent>> _pendingTerminal =
      <String, Completer<PeerRpcTerminalEvent>>{};
  final Map<String, StreamController<PeerRpcProgressEvent>> _progressStreams =
      <String, StreamController<PeerRpcProgressEvent>>{};
  final Map<String, CancelToken> _activeJobCancels = <String, CancelToken>{};
  final List<void Function()> _queuedJobs = <void Function()>[];
  int _runningJobs = 0;

  Uint8List _aad(String requestId, String kind) =>
      Uint8List.fromList(utf8.encode('$sessionId|rpc|$requestId|$kind'));

  /// Starts listening for encrypted incoming ephemeral RPC frames for this device.
  void startListening() {
    _sub ??= channel.incomingFramesFor(localDeviceId).listen((frame) {
      unawaited(_handleIncoming(frame));
    });
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    for (final c in _progressStreams.values) {
      await c.close();
    }
    _progressStreams.clear();
  }

  Future<Result<List<PeerDeviceCapability>, EchoError>> listAvailablePeers({
    String? requiredServiceTypeId,
    CancelToken? cancelToken,
  }) {
    return channel.listAvailablePeers(
      requiredServiceTypeId: requiredServiceTypeId,
      cancelToken: cancelToken,
    );
  }

  Stream<PeerRpcProgressEvent> watchProgress(String requestId) {
    return _progressStreams
        .putIfAbsent(
          requestId,
          StreamController<PeerRpcProgressEvent>.broadcast,
        )
        .stream;
  }

  /// Sends an encrypted ephemeral RPC request and awaits its explicit
  /// [PeerRpcTerminalEvent] (`result` or `error`).
  Future<Result<PeerRpcTerminalEvent, EchoError>> invoke(
    PeerRpcRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<PeerRpcTerminalEvent, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
      );
    }

    final sealedRes = await sealer.seal(
      sessionId: sessionId,
      senderDeviceId: localDeviceId,
      plaintext: Uint8List.fromList(utf8.encode(jsonEncode(request.toJson()))),
      associatedData: _aad(request.requestId, 'request'),
    );
    if (sealedRes.isErr) {
      return Err<PeerRpcTerminalEvent, EchoError>(sealedRes.errorOrNull!);
    }

    final completer = Completer<PeerRpcTerminalEvent>();
    _pendingTerminal[request.requestId] = completer;

    final sendRes = await channel.sendFrame(
      EphemeralSealedFrame(
        frameId: 'frm_${UuidV7.generate()}',
        requestId: request.requestId,
        senderDeviceId: localDeviceId,
        targetDeviceId: request.targetDeviceId,
        kind: 'request',
        envelope: sealedRes.valueOrNull!,
        expiresAtMs: request.expiresAtMs,
      ),
    );
    if (sendRes.isErr) {
      _pendingTerminal.remove(request.requestId);
      return Err<PeerRpcTerminalEvent, EchoError>(sendRes.errorOrNull!);
    }

    try {
      final terminal = await completer.future.timeout(
        Duration(milliseconds: request.ttlMs),
      );
      return Ok<PeerRpcTerminalEvent, EchoError>(terminal);
    } on TimeoutException {
      _pendingTerminal.remove(request.requestId);
      return const Err<PeerRpcTerminalEvent, EchoError>(
        EchoError(code: EchoErrorCode.networkError, message: '等待电脑端响应超时'),
      );
    }
  }

  /// Queries persisted `remote_jobs` status on the PC (supports reconnect recovery).
  Future<Result<RemoteJob?, EchoError>> queryJobStatus(String jobId) async {
    final database = db;
    if (database == null) {
      return const Ok<RemoteJob?, EchoError>(null);
    }
    try {
      final row = await (database.select(database.remoteJobs)
            ..where((t) => t.jobId.equals(jobId)))
          .getSingleOrNull();
      return Ok<RemoteJob?, EchoError>(row);
    } catch (e) {
      return Err<RemoteJob?, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '查询远程任务状态失败',
          cause: e,
        ),
      );
    }
  }

  Future<void> _handleIncoming(EphemeralSealedFrame frame) async {
    if (frame.isExpired(nowMs: _nowMs())) return;
    final openedRes = await sealer.open(
      envelope: frame.envelope,
      associatedData: _aad(frame.requestId, frame.kind),
    );
    if (openedRes.isErr) return;

    Map<String, Object?> decoded;
    try {
      final raw = jsonDecode(utf8.decode(openedRes.valueOrNull!));
      if (raw is! Map<String, dynamic>) return;
      decoded = raw.cast<String, Object?>();
    } catch (_) {
      return;
    }

    switch (frame.kind) {
      case 'progress':
        final evt = PeerRpcProgressEvent.fromJson(decoded);
        if (!(_progressStreams[frame.requestId]?.isClosed ?? true)) {
          _progressStreams[frame.requestId]?.add(evt);
        }
      case 'terminal':
        final evt = PeerRpcTerminalEvent.fromJson(decoded);
        final completer = _pendingTerminal.remove(frame.requestId);
        if (completer != null && !completer.isCompleted) {
          completer.complete(evt);
        }
        final ctrl = _progressStreams.remove(frame.requestId);
        if (ctrl != null && !ctrl.isClosed) {
          await ctrl.close();
        }
      case 'request':
        await _handleHostRequest(PeerRpcRequest.fromJson(decoded));
    }
  }

  Future<void> _handleHostRequest(PeerRpcRequest req) async {
    final hostPolicy = policy;
    if (hostPolicy == null) {
      await _sendTerminal(
        req.requesterDeviceId,
        PeerRpcTerminalEvent.err(
          requestId: req.requestId,
          error: const EchoError(
            code: EchoErrorCode.permissionDenied,
            message: '目标设备未启用远程托管服务',
          ),
        ),
      );
      return;
    }

    if (req.action == 'cancel') {
      final auth = hostPolicy.authorizeRequest(
        requesterDeviceId: req.requesterDeviceId,
        requestId: req.requestId,
        action: 'cancel',
        expiresAtMs: req.expiresAtMs,
      );
      if (auth.isErr) {
        await _sendTerminal(
          req.requesterDeviceId,
          PeerRpcTerminalEvent.err(
            requestId: req.requestId,
            error: auth.errorOrNull!,
          ),
        );
        return;
      }
      final jobId = req.payload['jobId'] as String? ?? '';
      _activeJobCancels[jobId]?.cancel('cancelled by peer');
      await _updateJobRow(jobId, status: 'cancelled', errorCode: 'cancelled');
      await _sendTerminal(
        req.requesterDeviceId,
        PeerRpcTerminalEvent.ok(
          requestId: req.requestId,
          jobId: jobId,
          result: <String, Object?>{'cancelled': true},
        ),
      );
      return;
    }

    if (req.action == 'status_query') {
      final auth = hostPolicy.authorizeRequest(
        requesterDeviceId: req.requesterDeviceId,
        requestId: req.requestId,
        action: 'status_query',
        expiresAtMs: req.expiresAtMs,
      );
      if (auth.isErr) {
        await _sendTerminal(
          req.requesterDeviceId,
          PeerRpcTerminalEvent.err(
            requestId: req.requestId,
            error: auth.errorOrNull!,
          ),
        );
        return;
      }
      final jobId = req.payload['jobId'] as String? ?? '';
      final job = (await queryJobStatus(jobId)).valueOrNull;
      if (job == null) {
        await _sendTerminal(
          req.requesterDeviceId,
          PeerRpcTerminalEvent.err(
            requestId: req.requestId,
            error: const EchoError(code: EchoErrorCode.notFound, message: '任务不存在'),
          ),
        );
        return;
      }
      await _sendTerminal(
        req.requesterDeviceId,
        PeerRpcTerminalEvent.ok(
          requestId: req.requestId,
          jobId: job.jobId,
          result: <String, Object?>{
            'jobId': job.jobId,
            'status': job.status,
            'progressFraction': job.progressFraction,
            if (job.resultMediaId != null) 'resultMediaId': job.resultMediaId,
            if (job.errorCode != null) 'errorCode': job.errorCode,
          },
        ),
      );
      return;
    }

    final auth = hostPolicy.authorizeRequest(
      requesterDeviceId: req.requesterDeviceId,
      requestId: req.requestId,
      action: req.action,
      expiresAtMs: req.expiresAtMs,
    );
    if (auth.isErr) {
      await _sendTerminal(
        req.requesterDeviceId,
        PeerRpcTerminalEvent.err(
          requestId: req.requestId,
          error: auth.errorOrNull!,
        ),
      );
      return;
    }

    if (req.action == 'resolve') {
      final handler = hostResolveHandler;
      if (handler == null) {
        await _sendTerminal(
          req.requesterDeviceId,
          PeerRpcTerminalEvent.err(
            requestId: req.requestId,
            error: const EchoError(
              code: EchoErrorCode.unsupportedFormat,
              message: '电脑端尚未实现该服务的解析器',
            ),
          ),
        );
        return;
      }
      final res = await handler(req.serviceTypeId, req.payload);
      if (res.isErr) {
        await _sendTerminal(
          req.requesterDeviceId,
          PeerRpcTerminalEvent.err(
            requestId: req.requestId,
            error: res.errorOrNull!,
          ),
        );
        return;
      }
      final data = res.valueOrNull!;
      hostPolicy.cacheManifest(
        manifestId: data.manifestId,
        serviceTypeId: req.serviceTypeId,
        manifestJson: data.manifestJson,
        videoTrackIds: data.videoTrackIds,
        audioTrackIds: data.audioTrackIds,
        subtitleTrackIds: data.subtitleTrackIds,
      );
      await _sendTerminal(
        req.requesterDeviceId,
        PeerRpcTerminalEvent.ok(
          requestId: req.requestId,
          result: data.manifestJson,
        ),
      );
      return;
    }

    if (req.action == 'download') {
      final valid = hostPolicy.validateDownloadPayload(
        payload: req.payload,
        availableDiskBytes: availableDiskBytesProvider?.call(),
      );
      if (valid.isErr) {
        await _sendTerminal(
          req.requesterDeviceId,
          PeerRpcTerminalEvent.err(
            requestId: req.requestId,
            error: valid.errorOrNull!,
          ),
        );
        return;
      }
      final manifest = valid.valueOrNull!;
      final jobId = 'job_${UuidV7.generate()}';
      final cancelToken = CancelToken();
      _activeJobCancels[jobId] = cancelToken;

      await _insertJobRow(
        jobId: jobId,
        requesterDeviceId: req.requesterDeviceId,
        serviceTypeId: req.serviceTypeId,
        manifestId: manifest.manifestId,
      );

      void startTask() {
        _runningJobs++;
        unawaited(() async {
          try {
            if (cancelToken.isCancelled) {
              await _updateJobRow(jobId, status: 'cancelled', errorCode: 'cancelled');
              await _sendTerminal(
                req.requesterDeviceId,
                PeerRpcTerminalEvent.err(
                  requestId: req.requestId,
                  jobId: jobId,
                  error: const EchoError(
                    code: EchoErrorCode.cancelled,
                    message: '远程下载已取消',
                  ),
                ),
              );
              return;
            }
            await _updateJobRow(jobId, status: 'running');
            final handler = hostDownloadHandler;
            if (handler == null) {
              await _updateJobRow(jobId, status: 'failed', errorCode: 'unsupportedFormat');
              await _sendTerminal(
                req.requesterDeviceId,
                PeerRpcTerminalEvent.err(
                  requestId: req.requestId,
                  jobId: jobId,
                  error: const EchoError(
                    code: EchoErrorCode.unsupportedFormat,
                    message: '电脑端尚未实现下载处理器',
                  ),
                ),
              );
              return;
            }
            final dlRes = await handler(
              jobId: jobId,
              manifest: manifest,
              payload: req.payload,
              lockedDownloadRoot: hostPolicy.lockedDownloadRoot,
              cancelToken: cancelToken,
              onProgress: (fraction, stage, {int? bytes, int? total}) {
                unawaited(_updateJobRow(jobId, progressFraction: fraction));
                unawaited(
                  _sendProgress(
                    req.requesterDeviceId,
                    PeerRpcProgressEvent(
                      requestId: req.requestId,
                      jobId: jobId,
                      stage: stage,
                      fraction: fraction,
                      bytesTransferred: bytes,
                      totalBytes: total,
                    ),
                  ),
                );
              },
            );
            if (dlRes.isOk) {
              final receipt = dlRes.valueOrNull!;
              await _updateJobRow(
                jobId,
                status: 'completed',
                progressFraction: 1.0,
                resultMediaId: receipt['mediaId'] as String?,
              );
              await _sendTerminal(
                req.requesterDeviceId,
                PeerRpcTerminalEvent.ok(
                  requestId: req.requestId,
                  jobId: jobId,
                  result: receipt,
                ),
              );
            } else {
              final err = dlRes.errorOrNull!;
              await _updateJobRow(
                jobId,
                status: err.code == EchoErrorCode.cancelled ? 'cancelled' : 'failed',
                errorCode: err.code.name,
              );
              await _sendTerminal(
                req.requesterDeviceId,
                PeerRpcTerminalEvent.err(
                  requestId: req.requestId,
                  jobId: jobId,
                  error: err,
                ),
              );
            }
          } finally {
            _activeJobCancels.remove(jobId);
            _runningJobs--;
            if (_queuedJobs.isNotEmpty &&
                _runningJobs < hostPolicy.maxConcurrentDownloads) {
              final next = _queuedJobs.removeAt(0);
              next();
            }
          }
        }());
      }

      if (_runningJobs < hostPolicy.maxConcurrentDownloads) {
        startTask();
      } else {
        _queuedJobs.add(startTask);
        unawaited(
          _sendProgress(
            req.requesterDeviceId,
            PeerRpcProgressEvent(
              requestId: req.requestId,
              jobId: jobId,
              stage: 'queued',
              fraction: 0.0,
              message: '电脑端下载队列已满，排队等待中',
            ),
          ),
        );
      }
    }
  }

  Future<void> _sendProgress(
    String targetDeviceId,
    PeerRpcProgressEvent evt,
  ) async {
    final sealed = await sealer.seal(
      sessionId: sessionId,
      senderDeviceId: localDeviceId,
      plaintext: Uint8List.fromList(utf8.encode(jsonEncode(evt.toJson()))),
      associatedData: _aad(evt.requestId, 'progress'),
    );
    if (sealed.isErr) return;
    await channel.sendFrame(
      EphemeralSealedFrame(
        frameId: 'frm_${UuidV7.generate()}',
        requestId: evt.requestId,
        senderDeviceId: localDeviceId,
        targetDeviceId: targetDeviceId,
        kind: 'progress',
        envelope: sealed.valueOrNull!,
        expiresAtMs: _nowMs() + 60000,
      ),
    );
  }

  Future<void> _sendTerminal(
    String targetDeviceId,
    PeerRpcTerminalEvent evt,
  ) async {
    final sealed = await sealer.seal(
      sessionId: sessionId,
      senderDeviceId: localDeviceId,
      plaintext: Uint8List.fromList(utf8.encode(jsonEncode(evt.toJson()))),
      associatedData: _aad(evt.requestId, 'terminal'),
    );
    if (sealed.isErr) return;
    await channel.sendFrame(
      EphemeralSealedFrame(
        frameId: 'frm_${UuidV7.generate()}',
        requestId: evt.requestId,
        senderDeviceId: localDeviceId,
        targetDeviceId: targetDeviceId,
        kind: 'terminal',
        envelope: sealed.valueOrNull!,
        expiresAtMs: _nowMs() + 60000,
      ),
    );
  }

  Future<void> _insertJobRow({
    required String jobId,
    required String requesterDeviceId,
    required String serviceTypeId,
    required String manifestId,
  }) async {
    final database = db;
    if (database == null) return;
    final now = _nowMs();
    await database.into(database.remoteJobs).insert(
          RemoteJobsCompanion.insert(
            jobId: jobId,
            requesterDeviceId: requesterDeviceId,
            serviceTypeId: serviceTypeId,
            manifestId: manifestId,
            status: 'queued',
            createdAt: now,
            expiresAt: now + const Duration(days: 7).inMilliseconds,
          ),
        );
  }

  Future<void> _updateJobRow(
    String jobId, {
    String? status,
    double? progressFraction,
    String? resultMediaId,
    String? errorCode,
  }) async {
    final database = db;
    if (database == null) return;
    await (database.update(database.remoteJobs)
          ..where((t) => t.jobId.equals(jobId)))
        .write(
      RemoteJobsCompanion(
        status: status != null ? Value(status) : const Value.absent(),
        progressFraction: progressFraction != null
            ? Value(progressFraction)
            : const Value.absent(),
        resultMediaId:
            resultMediaId != null ? Value(resultMediaId) : const Value.absent(),
        errorCode: errorCode != null ? Value(errorCode) : const Value.absent(),
      ),
    );
  }
}
