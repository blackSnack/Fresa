import 'package:core_foundation/core_foundation.dart';

/// Cached short-TTL resolved manifest owned strictly by the PC execution host.
///
/// Mobile download RPCs may ONLY reference track IDs present in this cached
/// entry — preventing arbitrary URL/flag injection.
final class CachedHostManifest {
  const CachedHostManifest({
    required this.manifestId,
    required this.serviceTypeId,
    required this.manifestJson,
    required this.allowedVideoTrackIds,
    required this.allowedAudioTrackIds,
    required this.allowedSubtitleTrackIds,
    required this.expiresAtMs,
  });

  final String manifestId;
  final String serviceTypeId;
  final Map<String, Object?> manifestJson;
  final Set<String> allowedVideoTrackIds;
  final Set<String> allowedAudioTrackIds;
  final Set<String> allowedSubtitleTrackIds;
  final int expiresAtMs;

  bool isExpired(int nowMs) => nowMs >= expiresAtMs;
}

/// PC-side security, authorization, quota, replay-guard, and concurrency policy
/// enforced before executing any peer-delegated RPC request.
final class PcDelegationPolicy {
  PcDelegationPolicy({
    this.allowRemoteDownloads = false,
    Map<String, Set<String>>? deviceAllowlist,
    required this.lockedDownloadRoot,
    this.minFreeBytesQuota = 200 * 1024 * 1024,
    this.maxConcurrentDownloads = 2,
    this.manifestTtl = const Duration(minutes: 15),
    int Function()? nowMs,
  })  : _deviceAllowlist = deviceAllowlist ?? <String, Set<String>>{},
        _nowMs = nowMs ?? (() => DateTime.now().toUtc().millisecondsSinceEpoch);

  /// Master switch on PC (`允许已配对设备远程下载`). Defaults to `false`.
  bool allowRemoteDownloads;

  /// Explicit per-device allowed actions (`deviceId -> {'resolve', 'download', ...}`).
  final Map<String, Set<String>> _deviceAllowlist;

  /// PC-owned root directory. Mobile clients can never override this path.
  final String lockedDownloadRoot;

  final int minFreeBytesQuota;
  final int maxConcurrentDownloads;
  final Duration manifestTtl;
  final int Function() _nowMs;

  final Set<String> _seenRequestIds = <String>{};
  final Map<String, CachedHostManifest> _manifestCache =
      <String, CachedHostManifest>{};

  void grantDeviceActions(String deviceId, Set<String> actions) {
    _deviceAllowlist[deviceId] = Set<String>.from(actions);
  }

  void revokeDevice(String deviceId) {
    _deviceAllowlist.remove(deviceId);
  }

  /// Validates master toggle, per-device allowlist, TTL expiry, and replay.
  Result<void, EchoError> authorizeRequest({
    required String requesterDeviceId,
    required String requestId,
    required String action,
    required int expiresAtMs,
  }) {
    final now = _nowMs();
    if (now >= expiresAtMs) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '远程请求已过期，请重试'),
      );
    }
    if (requestId.trim().isEmpty || !_seenRequestIds.add(requestId)) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.permissionDenied, message: '检测到重复或无效请求 ID，已拒绝'),
      );
    }
    if (!allowRemoteDownloads) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.permissionDenied,
          message: '电脑端尚未开启「允许已配对设备远程下载」',
        ),
      );
    }
    final allowed = _deviceAllowlist[requesterDeviceId];
    if (allowed == null || !allowed.contains(action)) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.permissionDenied,
          message: '当前设备未被授权执行此远程操作（$action）',
        ),
      );
    }
    return const Ok<void, EchoError>(null);
  }

  /// Caches a PC-resolved manifest with a short TTL (`15m` default).
  void cacheManifest({
    required String manifestId,
    required String serviceTypeId,
    required Map<String, Object?> manifestJson,
    required Set<String> videoTrackIds,
    required Set<String> audioTrackIds,
    required Set<String> subtitleTrackIds,
  }) {
    _manifestCache[manifestId] = CachedHostManifest(
      manifestId: manifestId,
      serviceTypeId: serviceTypeId,
      manifestJson: manifestJson,
      allowedVideoTrackIds: Set<String>.unmodifiable(videoTrackIds),
      allowedAudioTrackIds: Set<String>.unmodifiable(audioTrackIds),
      allowedSubtitleTrackIds: Set<String>.unmodifiable(subtitleTrackIds),
      expiresAtMs: _nowMs() + manifestTtl.inMilliseconds,
    );
  }

  /// Validates a mobile-submitted download payload against cached `manifestId`,
  /// track-ID allowlists, no client-supplied `destinationDir`, and disk quota.
  Result<CachedHostManifest, EchoError> validateDownloadPayload({
    required Map<String, Object?> payload,
    int? availableDiskBytes,
  }) {
    if (payload.containsKey('destinationDir') ||
        payload.containsKey('outputPath')) {
      return const Err<CachedHostManifest, EchoError>(
        EchoError(
          code: EchoErrorCode.permissionDenied,
          message: '禁止远程指定电脑端下载路径',
        ),
      );
    }
    if (availableDiskBytes != null && availableDiskBytes < minFreeBytesQuota) {
      return const Err<CachedHostManifest, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '电脑端可用磁盘空间不足，已拒绝远程下载',
        ),
      );
    }
    final manifestId = (payload['manifestId'] as String? ?? '').trim();
    final cached = _manifestCache[manifestId];
    if (cached == null || cached.isExpired(_nowMs())) {
      return const Err<CachedHostManifest, EchoError>(
        EchoError(
          code: EchoErrorCode.notFound,
          message: '解析清单不存在或已过期，请重新解析链接',
        ),
      );
    }

    final videoId = payload['videoStreamId'] as String?;
    if (videoId != null &&
        videoId.isNotEmpty &&
        !cached.allowedVideoTrackIds.contains(videoId)) {
      return const Err<CachedHostManifest, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '请求的视频清晰度轨不在已解析清单内',
        ),
      );
    }
    final audioId = payload['audioStreamId'] as String?;
    if (audioId != null &&
        audioId.isNotEmpty &&
        !cached.allowedAudioTrackIds.contains(audioId)) {
      return const Err<CachedHostManifest, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '请求的音轨不在已解析清单内',
        ),
      );
    }
    final rawSubs = payload['subtitleTrackIds'];
    if (rawSubs is List) {
      for (final subId in rawSubs) {
        if (!cached.allowedSubtitleTrackIds.contains(subId.toString())) {
          return const Err<CachedHostManifest, EchoError>(
            EchoError(
              code: EchoErrorCode.invalidInput,
              message: '请求的字幕轨不在已解析清单内',
            ),
          );
        }
      }
    }
    return Ok<CachedHostManifest, EchoError>(cached);
  }
}
