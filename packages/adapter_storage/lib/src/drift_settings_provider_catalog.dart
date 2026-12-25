import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';

import 'provider_quota_store.dart';
import 'service_provider_store.dart';

/// Drift-backed implementation of [SettingsProviderCatalogPort] isolating
/// `feature_settings` views from `core_database` and `ProviderQuotaTracker`.
final class DriftSettingsProviderCatalog implements SettingsProviderCatalogPort {
  DriftSettingsProviderCatalog({
    required this.db,
    ServiceProviderStore? store,
    ProviderQuotaTracker? quotaTracker,
  })  : _store = store ?? ServiceProviderStore(db: db),
        _quotaTracker = quotaTracker ?? ProviderQuotaTracker(db: db);

  final EchoDatabase db;
  final ServiceProviderStore _store;
  final ProviderQuotaTracker _quotaTracker;

  @override
  Future<Result<void, EchoError>> ensureSeededAndMigrated() =>
      _store.ensureSeededAndMigrated();

  @override
  Future<Result<List<ServiceProviderInstance>, EchoError>> listByDomain(
    String domain,
  ) =>
      _store.listByDomain(domain);

  @override
  Future<Result<void, EchoError>> setEnabled(
    String instanceId,
    bool enabled,
  ) =>
      _store.setEnabled(instanceId, enabled);

  @override
  Future<Result<ServiceProviderInstance, EchoError>> saveInstance(
    ServiceProviderInstance instance, {
    String? secretPlaintext,
  }) =>
      _store.saveInstance(instance, secretPlaintext: secretPlaintext);

  @override
  Future<Result<void, EchoError>> deleteInstance(String instanceId) =>
      _store.deleteInstance(instanceId);

  @override
  Future<Result<String?, EchoError>> loadQuotaLabel(
    ServiceProviderInstance instance,
  ) async {
    final res = await _quotaTracker.loadSnapshot(instance);
    return res.map((snap) {
      if (snap == null) return null;
      if (snap.hasDailyDownloadLimit) {
        return '剩余 ${snap.remaining}/${snap.dailyLimit} 次（${snap.formatResetTimeLocal()} 重置）';
      }
      return snap.rateLimitLabel;
    });
  }
}
