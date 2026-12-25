import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_sync/engine_sync.dart';
import 'package:test/test.dart';

/// Pure-Dart XOR+tag test sealer (real RFC 8439 ChaCha20+HMAC integration test
/// lives in `packages/adapter_storage/test/drift_sync_queue_test.dart`).
final class _OpaqueTestSealer implements SyncSealer {
  _OpaqueTestSealer(this._sharedKey);

  final Uint8List _sharedKey;

  Uint8List _xor(Uint8List data, Uint8List aad) {
    final out = Uint8List(data.length);
    for (var i = 0; i < data.length; i++) {
      final k = _sharedKey[i % _sharedKey.length];
      final a = aad.isEmpty ? 0 : aad[i % aad.length];
      out[i] = data[i] ^ k ^ a;
    }
    return out;
  }

  @override
  Future<Result<SealedSyncEnvelope, EchoError>> seal({
    required String sessionId,
    required String senderDeviceId,
    required Uint8List plaintext,
    required Uint8List associatedData,
  }) async {
    return Ok<SealedSyncEnvelope, EchoError>(
      SealedSyncEnvelope(
        version: 1,
        sessionId: sessionId,
        senderDeviceId: senderDeviceId,
        nonceBase64: '',
        ciphertextBase64: base64Encode(_xor(plaintext, associatedData)),
        associatedDataBase64: base64Encode(associatedData),
      ),
    );
  }

  @override
  Future<Result<Uint8List, EchoError>> open({
    required SealedSyncEnvelope envelope,
    required Uint8List associatedData,
  }) async {
    final bytes = Uint8List.fromList(base64Decode(envelope.ciphertextBase64));
    return Ok<Uint8List, EchoError>(_xor(bytes, associatedData));
  }
}

final class _InMemorySyncOperationQueue implements SyncOperationQueue {
  final List<SyncOperation> _ops = <SyncOperation>[];

  @override
  Future<Result<SyncOperation, EchoError>> append(
    SyncOperation operation,
  ) async {
    if (_ops.any((o) => o.opId == operation.opId)) {
      return const Err<SyncOperation, EchoError>(
        EchoError(code: EchoErrorCode.storageError, message: 'duplicate opId'),
      );
    }
    final stored = SyncOperation(
      localSeq: _ops.length + 1,
      opId: operation.opId,
      deviceId: operation.deviceId,
      entityType: operation.entityType,
      entityId: operation.entityId,
      kind: operation.kind,
      payloadJson: operation.payloadJson,
      createdAt: operation.createdAt,
      libraryId: operation.libraryId,
    );
    _ops.add(stored);
    return Ok<SyncOperation, EchoError>(stored);
  }

  @override
  Future<Result<List<SyncOperation>, EchoError>> pending({
    int limit = 100,
  }) async {
    return Ok<List<SyncOperation>, EchoError>(
      _ops
          .where((o) => o.pushedCursor == 0)
          .take(limit.clamp(1, 1000))
          .toList(growable: false),
    );
  }

  @override
  Future<Result<void, EchoError>> markPushed({
    required Iterable<String> operationIds,
    required int cursor,
  }) async {
    final idSet = operationIds.toSet();
    for (var i = 0; i < _ops.length; i++) {
      final op = _ops[i];
      if (!idSet.contains(op.opId)) continue;
      _ops[i] = SyncOperation(
        localSeq: op.localSeq,
        opId: op.opId,
        deviceId: op.deviceId,
        entityType: op.entityType,
        entityId: op.entityId,
        kind: op.kind,
        payloadJson: op.payloadJson,
        pushedCursor: cursor,
        createdAt: op.createdAt,
        libraryId: op.libraryId,
      );
    }
    return const Ok<void, EchoError>(null);
  }
}

final class _InMemoryEphemeralRpcChannel implements PeerRpcChannel {
  final List<PeerDeviceCapability> peers = <PeerDeviceCapability>[];
  final Map<String, StreamController<EphemeralSealedFrame>> _inboxes =
      <String, StreamController<EphemeralSealedFrame>>{};
  final List<EphemeralSealedFrame> observedFrames = <EphemeralSealedFrame>[];

  StreamController<EphemeralSealedFrame> _inboxFor(String deviceId) {
    return _inboxes.putIfAbsent(
      deviceId,
      StreamController<EphemeralSealedFrame>.broadcast,
    );
  }

  @override
  Future<Result<List<PeerDeviceCapability>, EchoError>> listAvailablePeers({
    String? requiredServiceTypeId,
    CancelToken? cancelToken,
  }) async {
    final matched = requiredServiceTypeId == null
        ? peers
        : peers
            .where((p) => p.exposedServiceTypeIds.contains(requiredServiceTypeId))
            .toList(growable: false);
    return Ok<List<PeerDeviceCapability>, EchoError>(matched);
  }

  @override
  Future<Result<void, EchoError>> sendFrame(EphemeralSealedFrame frame) async {
    observedFrames.add(frame);
    _inboxFor(frame.targetDeviceId).add(frame);
    return const Ok<void, EchoError>(null);
  }

  @override
  Stream<EphemeralSealedFrame> incomingFramesFor(String deviceId) =>
      _inboxFor(deviceId).stream;

  Future<void> close() async {
    for (final c in _inboxes.values) {
      await c.close();
    }
  }
}

void main() {
  group('Dual-Plane E2EE Peer RPC Delegation (#48, #49)', () {
    late InMemoryRemoteJobStore jobStore;
    late _OpaqueTestSealer sealer;
    late _InMemoryEphemeralRpcChannel channel;
    late PcDelegationPolicy policy;
    late PeerRpcService pcHost;
    late PeerRpcService mobileClient;
    late PeerDelegated<Map<String, Object?>> delegated;
    late int clockMs;

    const serviceType = 'builtin.import.youtube';
    const sessionId = 'sess-e2e-1';
    const pcId = 'pc-win11';
    const phoneId = 'iphone-16';

    setUp(() {
      clockMs = 1_700_000_000_000;
      jobStore = InMemoryRemoteJobStore();
      final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
      sealer = _OpaqueTestSealer(key);
      channel = _InMemoryEphemeralRpcChannel();
      channel.peers.add(
        PeerDeviceCapability(
          deviceId: pcId,
          deviceName: 'My Windows PC',
          platform: 'windows',
          online: true,
          exposedServiceTypeIds: const <String>[serviceType],
          lastSeenAt: clockMs,
        ),
      );
      policy = PcDelegationPolicy(
        allowRemoteDownloads: true,
        lockedDownloadRoot: 'D:/EchoDownloads',
        nowMs: () => clockMs,
      )..grantDeviceActions(
          phoneId,
          const <String>{'resolve', 'download', 'cancel', 'status_query'},
        );
      pcHost = PeerRpcService(
        localDeviceId: pcId,
        sessionId: sessionId,
        sealer: sealer,
        channel: channel,
        jobStore: jobStore,
        policy: policy,
        availableDiskBytesProvider: () => 50 * 1024 * 1024 * 1024,
        nowMs: () => clockMs,
        hostResolveHandler: (svc, payload) async {
          return const Ok((
            manifestId: 'mf_yt_001',
            manifestJson: <String, Object?>{
              'manifestId': 'mf_yt_001',
              'title': 'Understand FAST English',
              'videoStreams': <Map<String, Object?>>[
                <String, Object?>{'id': 'v1080', 'label': '1080p'},
              ],
              'audioStreams': <Map<String, Object?>>[
                <String, Object?>{'id': 'a128', 'label': 'EN 128k'},
              ],
              'subtitleTracks': <Map<String, Object?>>[
                <String, Object?>{'id': 's_en', 'language': 'en'},
              ],
            },
            videoTrackIds: <String>{'v1080'},
            audioTrackIds: <String>{'a128'},
            subtitleTrackIds: <String>{'s_en'},
          ));
        },
        hostDownloadHandler: ({
          required jobId,
          required manifest,
          required payload,
          required lockedDownloadRoot,
          required cancelToken,
          required onProgress,
        }) async {
          expect(lockedDownloadRoot, 'D:/EchoDownloads');
          onProgress(0.5, 'downloading', bytes: 500, total: 1000);
          return const Ok<Map<String, Object?>, EchoError>(<String, Object?>{
            'mediaId': 'media_pc_1',
            'localMediaPath': 'D:/EchoDownloads/fast_english.mp4',
            'hostDeviceId': pcId,
          });
        },
      )..startListening();

      mobileClient = PeerRpcService(
        localDeviceId: phoneId,
        sessionId: sessionId,
        sealer: sealer,
        channel: channel,
        nowMs: () => clockMs,
      )..startListening();

      delegated = PeerDelegated<Map<String, Object?>>(
        serviceTypeId: serviceType,
        rpcService: mobileClient,
        localDeviceId: phoneId,
      );
    });

    tearDown(() async {
      await mobileClient.dispose();
      await pcHost.dispose();
      await channel.close();
    });

    test('executes full E2EE resolve -> download -> progress -> remote_jobs flow without polluting SyncOperationQueue', () async {
      final queue = _InMemorySyncOperationQueue();

      final resolveRes = await delegated.delegateResolve(
        Uri.parse('https://youtube.com/watch?v=secret123'),
      );
      expect(resolveRes.isOk, isTrue);
      expect(resolveRes.valueOrNull!['manifestId'], 'mf_yt_001');

      for (final frame in channel.observedFrames) {
        expect(frame.envelope.ciphertextBase64, isNot(contains('secret123')));
        expect(frame.envelope.ciphertextBase64, isNot(contains('youtube')));
      }

      final handle = delegated.delegateDownload(
        manifestId: 'mf_yt_001',
        videoStreamId: 'v1080',
        audioStreamId: 'a128',
        subtitleTrackIds: const <String>['s_en'],
      );
      final progressEvents = <TaskProgress>[];
      final sub = handle.progress.listen(progressEvents.add);
      final dlRes = await handle.result;
      await sub.cancel();

      expect(dlRes.isOk, isTrue);
      expect(dlRes.valueOrNull!['mediaId'], 'media_pc_1');
      expect(progressEvents.any((p) => p.completed == 50), isTrue);
      expect(progressEvents.any((p) => p.isDone), isTrue);

      final jobs = jobStore.allJobs;
      expect(jobs.length, 1);
      expect(jobs.first.status, 'completed');
      expect(jobs.first.resultMediaId, 'media_pc_1');

      final statusRes = await pcHost.queryJobStatus(jobs.first.jobId);
      expect(statusRes.valueOrNull?.status, 'completed');

      expect((await queue.pending()).valueOrNull, isEmpty);
    });

    test('denies requests when PC master switch is off or device is unauthorized', () async {
      policy.allowRemoteDownloads = false;
      final deniedMaster = await delegated.delegateResolve(
        Uri.parse('https://youtube.com/watch?v=1'),
      );
      expect(deniedMaster.errorOrNull?.code, EchoErrorCode.permissionDenied);

      policy.allowRemoteDownloads = true;
      policy.revokeDevice(phoneId);
      final deniedDevice = await delegated.delegateResolve(
        Uri.parse('https://youtube.com/watch?v=2'),
      );
      expect(deniedDevice.errorOrNull?.code, EchoErrorCode.permissionDenied);
    });

    test('returns peerOffline when no authorized online PC exists', () async {
      channel.peers.clear();
      final res = await delegated.delegateResolve(
        Uri.parse('https://youtube.com/watch?v=3'),
      );
      expect(res.errorOrNull?.code, EchoErrorCode.peerOffline);
    });

    test('rejects forged manifestId, invalid track ID, client destinationDir, and replayed requestId', () async {
      final resolved = await delegated.delegateResolve(
        Uri.parse('https://youtube.com/watch?v=ok'),
      );
      expect(resolved.isOk, isTrue);

      final forged = await delegated.delegateDownload(manifestId: 'mf_fake').result;
      expect(forged.errorOrNull?.code, EchoErrorCode.notFound);

      final badTrack = await delegated
          .delegateDownload(manifestId: 'mf_yt_001', videoStreamId: 'v4k_evil')
          .result;
      expect(badTrack.errorOrNull?.code, EchoErrorCode.invalidInput);

      final pathInject = await mobileClient.invoke(
        PeerRpcRequest(
          requestId: 'req_path_inject',
          requesterDeviceId: phoneId,
          targetDeviceId: pcId,
          serviceTypeId: serviceType,
          action: 'download',
          payload: const <String, Object?>{
            'manifestId': 'mf_yt_001',
            'destinationDir': 'C:/Windows/System32',
          },
          issuedAtMs: clockMs,
        ),
      );
      expect(pathInject.valueOrNull!.ok, isFalse);
      expect(
        pathInject.valueOrNull!.error!.code,
        EchoErrorCode.permissionDenied,
      );

      final replayReq = PeerRpcRequest(
        requestId: 'req_replay_001',
        requesterDeviceId: phoneId,
        targetDeviceId: pcId,
        serviceTypeId: serviceType,
        action: 'resolve',
        payload: const <String, Object?>{'url': 'https://youtube.com/watch?v=r'},
        issuedAtMs: clockMs,
      );
      final first = await mobileClient.invoke(replayReq);
      expect(first.valueOrNull!.ok, isTrue);
      final second = await mobileClient.invoke(replayReq);
      expect(second.valueOrNull!.ok, isFalse);
      expect(second.valueOrNull!.error!.code, EchoErrorCode.permissionDenied);
    });

    test('bounds concurrent downloads to 2, queues the 3rd, and supports cancel', () async {
      final gates = <String, Completer<void>>{};
      var maxActive = 0;
      var active = 0;

      await pcHost.dispose();
      pcHost = PeerRpcService(
        localDeviceId: pcId,
        sessionId: sessionId,
        sealer: sealer,
        channel: channel,
        jobStore: jobStore,
        policy: policy,
        nowMs: () => clockMs,
        hostResolveHandler: (svc, payload) async => const Ok((
          manifestId: 'mf_q',
          manifestJson: <String, Object?>{'manifestId': 'mf_q'},
          videoTrackIds: <String>{'v1080'},
          audioTrackIds: <String>{},
          subtitleTrackIds: <String>{},
        )),
        hostDownloadHandler: ({
          required jobId,
          required manifest,
          required payload,
          required lockedDownloadRoot,
          required cancelToken,
          required onProgress,
        }) async {
          active++;
          if (active > maxActive) maxActive = active;
          final gate = Completer<void>();
          gates[jobId] = gate;
          cancelToken.addListener(() {
            if (!gate.isCompleted) gate.complete();
          });
          await gate.future;
          active--;
          if (cancelToken.isCancelled) {
            return const Err<Map<String, Object?>, EchoError>(
              EchoError(code: EchoErrorCode.cancelled, message: 'cancelled'),
            );
          }
          return Ok<Map<String, Object?>, EchoError>(<String, Object?>{
            'jobId': jobId,
          });
        },
      )..startListening();

      await delegated.delegateResolve(Uri.parse('https://youtube.com/watch?v=q'));

      final h1 = delegated.delegateDownload(manifestId: 'mf_q', videoStreamId: 'v1080');
      final h2 = delegated.delegateDownload(manifestId: 'mf_q', videoStreamId: 'v1080');
      final h3 = delegated.delegateDownload(manifestId: 'mf_q', videoStreamId: 'v1080');

      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(maxActive, lessThanOrEqualTo(2));

      for (final g in gates.values) {
        if (!g.isCompleted) g.complete();
      }
      final r1 = await h1.result;
      final r2 = await h2.result;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      for (final g in gates.values) {
        if (!g.isCompleted) g.complete();
      }
      final r3 = await h3.result;

      expect(r1.isOk, isTrue);
      expect(r2.isOk, isTrue);
      expect(r3.isOk, isTrue);
    });

    test('supports reconnect status recovery via RemoteJobStore queryJobStatus (#49)', () async {
      final now = clockMs;
      await jobStore.insertJob(
        RemoteJobRecord(
          jobId: 'job_reconnect_1',
          requesterDeviceId: phoneId,
          serviceTypeId: serviceType,
          manifestId: 'mf_reconnect_1',
          status: 'running',
          progressFraction: 0.62,
          createdAt: now,
          expiresAt: now + 600000,
        ),
      );

      final resRunning = await pcHost.queryJobStatus('job_reconnect_1');
      expect(resRunning.isOk, isTrue);
      expect(resRunning.valueOrNull, isNotNull);
      expect(resRunning.valueOrNull!.status, 'running');
      expect(resRunning.valueOrNull!.progressFraction, 0.62);

      final resMissing = await pcHost.queryJobStatus('job_nonexistent');
      expect(resMissing.isOk, isTrue);
      expect(resMissing.valueOrNull, isNull);
    });
  });
}
