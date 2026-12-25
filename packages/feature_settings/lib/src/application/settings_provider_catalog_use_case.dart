import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:riverpod/riverpod.dart';

import 'settings_providers.dart';

/// Pure-Dart application use case fronting [SettingsProviderCatalogPort] and
/// [ProviderQuotaSpecs] so Settings UI never imports `engine_*`, `core_database`,
/// or `ProviderQuotaTracker` (ADR-0007 Rules #1, #2).
final class SettingsProviderCatalogUseCase {
  const SettingsProviderCatalogUseCase(this._ref);

  final Ref _ref;

  SettingsProviderCatalogPort get _catalog =>
      _ref.read(settingsProviderCatalogPortProvider);

  String? signupHintFor(String typeId) =>
      ProviderQuotaSpecs.signupHintFor(typeId);

  String unconfiguredHintFor(String typeId) =>
      ProviderQuotaSpecs.unconfiguredHintFor(typeId);

  Future<Result<void, EchoError>> ensureSeededAndMigrated() =>
      _catalog.ensureSeededAndMigrated();

  Future<Result<List<ServiceProviderInstance>, EchoError>> listByDomain(
    String domain,
  ) =>
      _catalog.listByDomain(domain);

  Future<Result<String?, EchoError>> loadQuotaLabel(
    ServiceProviderInstance instance,
  ) =>
      _catalog.loadQuotaLabel(instance);

  Future<Result<void, EchoError>> setEnabled(
    String instanceId,
    bool enabled,
  ) =>
      _catalog.setEnabled(instanceId, enabled);

  Future<Result<ServiceProviderInstance, EchoError>> saveInstance(
    ServiceProviderInstance instance, {
    String? secretPlaintext,
  }) =>
      _catalog.saveInstance(instance, secretPlaintext: secretPlaintext);

  Future<Result<void, EchoError>> deleteInstance(String instanceId) =>
      _catalog.deleteInstance(instanceId);

  /// Persists the explicit priority order for [domain].
  ///
  /// Uses the optional atomic host callback when wired; otherwise writes
  /// ascending priorities (`10, 20, 30, ...`) through
  /// [SettingsProviderCatalogPort.saveInstance] while preserving secrets.
  Future<Result<void, EchoError>> reorderDomainPriorities(
    String domain,
    List<String> orderedInstanceIds,
  ) async {
    final atomicReorder = _ref.read(settingsProviderReorderCallbackProvider);
    if (atomicReorder != null) {
      return atomicReorder(domain, orderedInstanceIds);
    }

    final listRes = await _catalog.listByDomain(domain);
    if (listRes.isErr) {
      return Err<void, EchoError>(listRes.errorOrNull!);
    }
    final existing = listRes.valueOrNull!;
    final byId = <String, ServiceProviderInstance>{
      for (final item in existing) item.instanceId: item,
    };
    final ordered = <ServiceProviderInstance>[];
    final seen = <String>{};
    for (final id in orderedInstanceIds) {
      final item = byId[id];
      if (item != null && seen.add(id)) {
        ordered.add(item);
      }
    }
    for (final item in existing) {
      if (seen.add(item.instanceId)) {
        ordered.add(item);
      }
    }
    for (var i = 0; i < ordered.length; i++) {
      final saveRes = await _catalog.saveInstance(
        ordered[i].copyWith(priority: (i + 1) * 10),
      );
      if (saveRes.isErr) {
        return Err<void, EchoError>(saveRes.errorOrNull!);
      }
    }
    return const Ok<void, EchoError>(null);
  }
}

/// Application-layer provider fronting provider catalog CRUD & quota hints.
final settingsProviderCatalogUseCaseProvider =
    Provider<SettingsProviderCatalogUseCase>(
  (ref) => SettingsProviderCatalogUseCase(ref),
);
