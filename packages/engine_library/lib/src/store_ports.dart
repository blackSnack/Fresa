import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:meta/meta.dart';

/// Pure-Dart Content-Addressed Storage seam replacing direct `CasAssetStore`
/// imports outside `adapter_storage` (ADR-0007).
abstract interface class CasAssetStorePort {
  Future<Result<AssetBlobRecord, EchoError>> putBytes({
    required Uint8List bytes,
    required String mimeType,
    required String extension,
  });

  Future<Result<int, EchoError>> releaseRef(String sha256Hash);

  Future<Result<Uint8List?, EchoError>> readBytes(String sha256Hash);
}

/// Free-tier quota snapshot for a subtitle search provider.
@immutable
final class ProviderQuotaSnapshot {
  const ProviderQuotaSnapshot({
    required this.hasDailyDownloadLimit,
    required this.dailyLimit,
    required this.remaining,
    required this.resetAtMs,
    required this.rateLimitLabel,
    required this.signupHint,
  });

  final bool hasDailyDownloadLimit;
  final int dailyLimit;
  final int remaining;
  final int resetAtMs;
  final String? rateLimitLabel;
  final String? signupHint;

  /// Formats local reset wall-clock time as `HH:mm`.
  String formatResetTimeLocal() {
    final local =
        DateTime.fromMillisecondsSinceEpoch(resetAtMs, isUtc: true).toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}

/// Static free-tier quota specification hints per built-in provider type.
abstract final class ProviderQuotaSpecs {
  static const Map<String, ({int? dailyDownloadLimit, String? rateLimitLabel, String? signupHint})>
      _specs = <String, ({int? dailyDownloadLimit, String? rateLimitLabel, String? signupHint})>{
    ProviderTypeIds.subdlOfficial: (
      dailyDownloadLimit: 50,
      rateLimitLabel: null,
      signupHint: '前往 subdl.com 免费注册获取 API Key（每日 2,000 次搜索 / 50 次下载）',
    ),
    ProviderTypeIds.openSubtitlesOfficial: (
      dailyDownloadLimit: 5,
      rateLimitLabel: null,
      signupHint: '前往 opensubtitles.com 免费注册获取 API Key（每日 5 次免费下载）',
    ),
    ProviderTypeIds.assrtOfficial: (
      dailyDownloadLimit: null,
      rateLimitLabel: '20 次/分钟',
      signupHint: '前往 assrt.net 免费注册获取 Token（限速 20 次/分钟）',
    ),
  };

  static ({int? dailyDownloadLimit, String? rateLimitLabel, String? signupHint})?
      specFor(String typeId) => _specs[typeId];

  static String? signupHintFor(String typeId) => _specs[typeId]?.signupHint;

  static String unconfiguredHintFor(String typeId) {
    final spec = _specs[typeId];
    if (spec == null) return '需先配置免费 Key';
    if (spec.dailyDownloadLimit != null) {
      return '免费 Key · ${spec.dailyDownloadLimit} 次下载/天';
    }
    if (spec.rateLimitLabel != null) {
      return '免费 Token · ${spec.rateLimitLabel}';
    }
    return '需先配置免费 Key';
  }
}

/// Pure-Dart port tracking daily free subtitle download quotas (ADR-0007).
abstract interface class ProviderQuotaPort {
  Future<Result<ProviderQuotaSnapshot?, EchoError>> loadSnapshot(
    ServiceProviderInstance instance, {
    DateTime? now,
  });

  Future<Result<ProviderQuotaSnapshot?, EchoError>> recordDownload(
    ServiceProviderInstance instance, {
    int? serverRemaining,
    int? serverResetAtMs,
    DateTime? now,
  });
}

/// Pure-Dart persistence seam for `service_provider_instances` & keyless
/// consent flags (ADR-0007).
abstract interface class ServiceProviderStorePort {
  SecretStore get secretStore;

  Future<Result<void, EchoError>> ensureSeededAndMigrated();

  Future<Result<bool, EchoError>> hasKeylessSubtitleConsent();

  Future<Result<void, EchoError>> grantKeylessSubtitleConsent({
    List<String> enableInstanceIds = const <String>[
      'builtin_sub_osv3',
    ],
  });

  Future<Result<List<ServiceProviderInstance>, EchoError>> listByDomain(
    String domain,
  );

  Future<Result<List<ServiceProviderInstance>, EchoError>> listAll();

  Future<Result<ServiceProviderInstance?, EchoError>> getById(
    String instanceId,
  );

  Future<Result<ServiceProviderInstance, EchoError>> saveInstance(
    ServiceProviderInstance instance, {
    String? secretPlaintext,
  });

  Future<Result<void, EchoError>> setEnabled(
    String instanceId,
    bool enabled,
  );

  Future<Result<void, EchoError>> reorderDomainPriorities(
    String domain,
    List<String> orderedInstanceIds,
  );

  Future<Result<String?, EchoError>> readSecretForInstance(
    ServiceProviderInstance instance,
  );

  Future<Result<void, EchoError>> deleteInstance(String instanceId);
}

/// Pure-Dart key-value settings persistence port for legacy `app_settings`
/// reads/writes outside `adapter_storage` (ADR-0007 Rule #6).
abstract interface class AppSettingStorePort {
  Future<Result<String?, EchoError>> getSetting(String key);

  Future<Result<void, EchoError>> setSetting(
    String key,
    String valueJson, {
    int? updatedAtMs,
  });

  Future<Result<void, EchoError>> deleteSetting(String key);
}

/// Asset string loader callback injected into [DemoSeederPort] implementations.
typedef AssetStringLoader = Future<String> Function(String assetPath);

/// Checks whether a local/remote media source is still reachable without
/// tying storage adapters to Flutter or platform SDKs.
typedef SourceExistsCheck = Future<bool> Function(
  String scheme,
  String uri, {
  String? bookmarkRef,
});
