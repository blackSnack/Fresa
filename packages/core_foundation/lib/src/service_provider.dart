import 'dart:convert';

import 'cancel_token.dart';
import 'result.dart';

/// Well-known string domain identifiers for modular service providers.
///
/// Uses string constants rather than closed enums so future plugins and
/// cross-version synced configs never fail deserialization on unknown values.
abstract final class ServiceDomains {
  static const String subtitleSearch = 'subtitle_search';
  static const String subtitleTranslation = 'subtitle_translation';
  static const String coverScraper = 'cover_scraper';
  static const String mediaImport = 'media_import';
}

/// Well-known string protocol / plugin type identifiers.
abstract final class ProviderTypeIds {
  // Subtitle Search
  static const String openSubtitlesPublic = 'builtin.subtitle.osv3';
  static const String assrtOfficial = 'official.subtitle.assrt';
  static const String subdlOfficial = 'official.subtitle.subdl';
  static const String openSubtitlesOfficial = 'official.subtitle.opensubtitles';
  static const String echoHttpSubtitle = 'custom.subtitle.echo_http_v1';

  // Subtitle Translation
  static const String echoHttpTranslate = 'custom.translation.echo_http_v1';
  static const String openAiCompatibleTranslate =
      'custom.translation.openai_compatible_v1';

  // Cover Scraper (Stage 2.8)
  static const String tvmazeCover = 'builtin.cover.tvmaze';
  static const String itunesCover = 'builtin.cover.itunes';
  static const String tmdbCover = 'official.cover.tmdb';

  // Media Import (Stage 2.8+)
  static const String localImport = 'builtin.import.local';
  static const String smbImport = 'builtin.import.smb';
  static const String webdavImport = 'builtin.import.webdav';
  static const String rssImport = 'builtin.import.rss';
  static const String directUrlImport = 'builtin.import.direct_url';
}

/// Controls whether a provider instance's configuration and secret sync across
/// paired devices via E2EE Relay.
enum ProviderSyncScope {
  /// Stays strictly on the local device (e.g., local paths, SMB mounts).
  deviceLocal('device_local'),

  /// Non-secret config and encrypted credential envelope sync via E2EE Relay.
  synced('synced'),

  /// Non-secret config syncs; secret credential stays local to this device.
  syncedWithoutSecret('synced_without_secret');

  const ProviderSyncScope(this.dbValue);
  final String dbValue;

  static ProviderSyncScope fromDbValue(String? raw) {
    final normalized = raw?.trim().toLowerCase() ?? '';
    for (final value in ProviderSyncScope.values) {
      if (value.dbValue == normalized) return value;
    }
    return ProviderSyncScope.deviceLocal;
  }
}

/// Bounded field types supported by [ServiceConfigField].
enum ServiceConfigFieldType {
  text,
  url,
  secret,
  select,
}

/// Declarative configuration field rendered by Settings UI.
final class ServiceConfigField {
  const ServiceConfigField({
    required this.key,
    required this.label,
    this.type = ServiceConfigFieldType.text,
    this.hint = '',
    this.required = false,
    this.defaultValue = '',
    this.options = const <String>[],
  });

  final String key;
  final String label;
  final ServiceConfigFieldType type;
  final String hint;
  final bool required;
  final String defaultValue;
  final List<String> options;

  bool get isSecret => type == ServiceConfigFieldType.secret;
}

/// Static code-only metadata describing a provider type/protocol.
///
/// Never persisted to SQLite; paired with [ServiceProviderInstance] rows via
/// [typeId]. Capabilities are determined by the Dart interfaces implemented by
/// the provider object rather than a duplicate enum set.
final class ServiceProviderDescriptor {
  const ServiceProviderDescriptor({
    required this.typeId,
    required this.domain,
    required this.defaultDisplayName,
    required this.subtitle,
    required this.builtIn,
    this.requiresSecret = false,
    this.supportsMultipleInstances = false,
    this.defaultSyncScope = ProviderSyncScope.synced,
    this.configFields = const <ServiceConfigField>[],
  });

  final String typeId;
  final String domain;
  final String defaultDisplayName;
  final String subtitle;
  final bool builtIn;
  final bool requiresSecret;
  final bool supportsMultipleInstances;
  final ProviderSyncScope defaultSyncScope;
  final List<ServiceConfigField> configFields;
}

/// Persisted user configuration for one provider instance.
///
/// Strictly separates [typeId] (protocol/plugin type) from [instanceId] (UUID),
/// and references encrypted credentials via [credentialRef] instead of storing
/// plaintext secrets.
final class ServiceProviderInstance {
  const ServiceProviderInstance({
    required this.instanceId,
    required this.domain,
    required this.typeId,
    required this.displayName,
    required this.enabled,
    this.priority = 100,
    this.config = const <String, Object?>{},
    this.schemaVersion = 1,
    this.credentialRef,
    this.syncScope = ProviderSyncScope.synced,
    this.updatedAt = 0,
  });

  final String instanceId;
  final String domain;
  final String typeId;
  final String displayName;
  final bool enabled;
  final int priority;
  final Map<String, Object?> config;
  final int schemaVersion;
  final String? credentialRef;
  final ProviderSyncScope syncScope;
  final int updatedAt;

  String get baseUrl => (config['baseUrl'] as String? ?? '').trim();

  String get model => (config['model'] as String? ?? '').trim();

  bool get allowPrivateNetwork => config['allowPrivateNetwork'] == true;

  bool get hasCredential =>
      credentialRef != null && credentialRef!.trim().isNotEmpty;

  String get configJson => jsonEncode(config);

  ServiceProviderInstance copyWith({
    String? instanceId,
    String? domain,
    String? typeId,
    String? displayName,
    bool? enabled,
    int? priority,
    Map<String, Object?>? config,
    int? schemaVersion,
    String? credentialRef,
    bool clearCredentialRef = false,
    ProviderSyncScope? syncScope,
    int? updatedAt,
  }) {
    return ServiceProviderInstance(
      instanceId: instanceId ?? this.instanceId,
      domain: domain ?? this.domain,
      typeId: typeId ?? this.typeId,
      displayName: displayName ?? this.displayName,
      enabled: enabled ?? this.enabled,
      priority: priority ?? this.priority,
      config: config ?? this.config,
      schemaVersion: schemaVersion ?? this.schemaVersion,
      credentialRef:
          clearCredentialRef ? null : (credentialRef ?? this.credentialRef),
      syncScope: syncScope ?? this.syncScope,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'instanceId': instanceId,
        'domain': domain,
        'typeId': typeId,
        'displayName': displayName,
        'enabled': enabled,
        'priority': priority,
        'config': config,
        'schemaVersion': schemaVersion,
        if (credentialRef != null) 'credentialRef': credentialRef,
        'syncScope': syncScope.dbValue,
        'updatedAt': updatedAt,
      };

  static Map<String, Object?> decodeConfigJson(String raw) {
    if (raw.trim().isEmpty) return const <String, Object?>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return Map<String, Object?>.unmodifiable(decoded);
      }
    } catch (_) {
      // Fallback to empty map on malformed persisted JSON.
    }
    return const <String, Object?>{};
  }

  factory ServiceProviderInstance.fromJson(Map<String, Object?> json) {
    final rawConfig = json['config'];
    final configMap = rawConfig is Map<String, dynamic>
        ? Map<String, Object?>.unmodifiable(rawConfig)
        : const <String, Object?>{};
    return ServiceProviderInstance(
      instanceId: json['instanceId'] as String? ?? '',
      domain: json['domain'] as String? ?? '',
      typeId: json['typeId'] as String? ?? '',
      displayName: json['displayName'] as String? ?? '',
      enabled: json['enabled'] == true,
      priority: (json['priority'] as num?)?.toInt() ?? 100,
      config: configMap,
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      credentialRef: json['credentialRef'] as String?,
      syncScope: ProviderSyncScope.fromDbValue(json['syncScope'] as String?),
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Base contract implemented by every modular service provider.
abstract interface class ServiceProvider {
  ServiceProviderDescriptor get descriptor;
  ServiceProviderInstance get instance;
}

/// Returns whether [instance] has the minimal persisted configuration needed
/// for live invocation or manual connectivity probing.
bool isServiceProviderConfigured(
  ServiceProviderInstance instance, {
  ServiceProviderDescriptor? descriptor,
}) {
  if (descriptor?.requiresSecret == true) {
    return instance.hasCredential;
  }
  switch (instance.typeId) {
    case ProviderTypeIds.assrtOfficial:
    case ProviderTypeIds.subdlOfficial:
    case ProviderTypeIds.openSubtitlesOfficial:
    case ProviderTypeIds.tmdbCover:
      return instance.hasCredential;
    case ProviderTypeIds.echoHttpSubtitle:
    case ProviderTypeIds.echoHttpTranslate:
      return instance.baseUrl.isNotEmpty;
    case ProviderTypeIds.openAiCompatibleTranslate:
      return instance.baseUrl.isNotEmpty && instance.model.isNotEmpty;
    default:
      if (descriptor != null &&
          descriptor.configFields.any(
            (f) => f.type == ServiceConfigFieldType.url && f.required,
          )) {
        return instance.baseUrl.isNotEmpty;
      }
      return true;
  }
}

/// Optional interface implemented by providers that support live connectivity
/// probing from Settings or diagnostics.
abstract interface class HealthCheckable {
  Future<Result<bool, EchoError>> checkHealth({
    CancelToken? cancelToken,
  });
}

/// Factory callback injected at app bootstrap to build a [ServiceProvider] from
/// a persisted [ServiceProviderInstance].
typedef ServiceProviderFactory = ServiceProvider Function(
  ServiceProviderInstance instance,
);

/// Bootstrap-populated registry decoupling `core_foundation` from concrete
/// provider implementations in `engine_*` / `apps/*`.
final class ServiceProviderRegistry {
  final Map<String, ServiceProviderDescriptor> _descriptors =
      <String, ServiceProviderDescriptor>{};
  final Map<String, ServiceProviderFactory> _factories =
      <String, ServiceProviderFactory>{};

  /// Registers a provider descriptor and its constructor factory by `typeId`.
  void register({
    required ServiceProviderDescriptor descriptor,
    required ServiceProviderFactory factory,
  }) {
    _descriptors[descriptor.typeId] = descriptor;
    _factories[descriptor.typeId] = factory;
  }

  /// Removes a previously registered provider type (useful for tests/plugins).
  void unregister(String typeId) {
    _descriptors.remove(typeId);
    _factories.remove(typeId);
  }

  ServiceProviderDescriptor? descriptorFor(String typeId) =>
      _descriptors[typeId];

  List<ServiceProviderDescriptor> descriptorsForDomain(String domain) {
    return _descriptors.values
        .where((d) => d.domain == domain)
        .toList(growable: false);
  }

  bool hasType(String typeId) => _factories.containsKey(typeId);

  /// Instantiates a single provider if its `typeId` is registered.
  ServiceProvider? build(ServiceProviderInstance instance) {
    final factory = _factories[instance.typeId];
    if (factory == null) return null;
    return factory(instance);
  }

  /// Instantiates all matching providers of subtype [T] for [domain], sorted by
  /// `(priority ASC, displayName ASC, instanceId ASC)`. Unknown `typeId`s are
  /// safely skipped for forward compatibility across app versions.
  List<T> buildForDomain<T extends ServiceProvider>(
    String domain,
    Iterable<ServiceProviderInstance> instances, {
    bool enabledOnly = true,
  }) {
    final filtered = instances
        .where(
          (item) =>
              item.domain == domain &&
              (!enabledOnly || item.enabled) &&
              _factories.containsKey(item.typeId),
        )
        .toList(growable: false)
      ..sort((a, b) {
        final byPriority = a.priority.compareTo(b.priority);
        if (byPriority != 0) return byPriority;
        final byName = a.displayName.compareTo(b.displayName);
        if (byName != 0) return byName;
        return a.instanceId.compareTo(b.instanceId);
      });

    final out = <T>[];
    for (final item in filtered) {
      final built = build(item);
      if (built is T) {
        out.add(built);
      }
    }
    return List<T>.unmodifiable(out);
  }
}
