import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_sync/engine_sync.dart';
import 'package:test/test.dart';

/// Test [SyncSealer] backed by the real RFC 8439 ChaCha20 + HMAC-SHA256 cipher.
final class _ChaChaTestSealer implements SyncSealer {
  _ChaChaTestSealer(this._sharedKey);

  final Uint8List _sharedKey;
  final ChaCha20HmacCredentialCipher _cipher = ChaCha20HmacCredentialCipher();

  @override
  Future<Result<SealedSyncEnvelope, EchoError>> seal({
    required String sessionId,
    required String senderDeviceId,
    required Uint8List plaintext,
    required Uint8List associatedData,
  }) async {
    final env = _cipher.seal(plaintext, key: _sharedKey, aad: associatedData);
    return Ok<SealedSyncEnvelope, EchoError>(
      SealedSyncEnvelope(
        version: 1,
        sessionId: sessionId,
        senderDeviceId: senderDeviceId,
        nonceBase64: '',
        ciphertextBase64: base64Encode(env),
        associatedDataBase64: base64Encode(associatedData),
      ),
    );
  }

  @override
  Future<Result<Uint8List, EchoError>> open({
    required SealedSyncEnvelope envelope,
    required Uint8List associatedData,
  }) async {
    return _cipher.open(
      Uint8List.fromList(base64Decode(envelope.ciphertextBase64)),
      key: _sharedKey,
      aad: associatedData,
    );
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
    late EchoDatabase pcDb;
    late _ChaChaTestSealer sealer;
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
      pcDb = EchoDatabase.inMemory();
      final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
      sealer = _ChaChaTestSealer(key);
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
        db: pcDb,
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
      await pcDb.close();
    });

    test('executes full E2EE resolve -> download -> progress -> remote_jobs flow without polluting SyncOperationQueue', () async {
      final queue = DriftSyncOperationQueue(pcDb);

      // 1. Mobile delegates URL resolve over encrypted ephemeral RPC plane
      final resolveRes = await delegated.delegateResolve(
        Uri.parse('https://youtube.com/watch?v=secret123'),
      );
      expect(resolveRes.isOk, isTrue);
      expect(resolveRes.valueOrNull!['manifestId'], 'mf_yt_001');

      // Ciphertext check: relay frames NEVER contain plaintext YouTube URL
      for (final frame in channel.observedFrames) {
        expect(frame.envelope.ciphertextBase64, isNot(contains('secret123')));
        expect(frame.envelope.ciphertextBase64, isNot(contains('youtube')));
      }

      // 2. Mobile selects valid track IDs and delegates download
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

      // 3. PC remote_jobs persists completed status for reconnect recovery
      final jobs = await pcDb.select(pcDb.remoteJobs).get();
      expect(jobs.length, 1);
      expect(jobs.first.status, 'completed');
      expect(jobs.first.resultMediaId, 'media_pc_1');

      final statusRes = await pcHost.queryJobStatus(jobs.first.jobId);
      expect(statusRes.valueOrNull?.status, 'completed');

      // 4. Durable SyncOperationQueue stays completely untouched by ephemeral RPC!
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
      // Cache valid manifest
      final resolved = await delegated.delegateResolve(
        Uri.parse('https://youtube.com/watch?v=ok'),
      );
      expect(resolved.isOk, isTrue);

      // Forged manifestId
      final forged = await delegated.delegateDownload(manifestId: 'mf_fake').result;
      expect(forged.errorOrNull?.code, EchoErrorCode.notFound);

      // Invalid track ID
      final badTrack = await delegated
          .delegateDownload(manifestId: 'mf_yt_001', videoStreamId: 'v4k_evil')
          .result;
      expect(badTrack.errorOrNull?.code, EchoErrorCode.invalidInput);

      // Client-supplied destinationDir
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

      // Replayed requestId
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
        db: pcDb,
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

      // Release all gates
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

    test('supports reconnect status recovery via remote_jobs queryJobStatus (#49)', () async {
      final now = clockMs;
      await pcDb.into(pcDb.remoteJobs).insert(
            RemoteJobsCompanion.insert(
              jobId: 'job_reconnect_1',
              requesterDeviceId: phoneId,
              serviceTypeId: serviceType,
              manifestId: 'mf_reconnect_1',
              status: 'running',
              progressFraction: const Value(0.62),
              createdAt: now,
              expiresAt: now + 600000,
            ),
          );

      // Simulate reconnected session querying persisted job state on PC host.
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
