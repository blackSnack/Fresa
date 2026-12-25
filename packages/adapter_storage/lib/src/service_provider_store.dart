import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_library/engine_library.dart';

import 'drift_secret_store.dart';
import 'echo_database_write_ops.dart';

/// Row-isolated Drift persistence and transactional legacy migration for
/// modular [ServiceProviderInstance] rows and encrypted secrets.
final class ServiceProviderStore implements ServiceProviderStorePort {
  ServiceProviderStore({
    required this.db,
    SecretStore? secretStore,
  }) : secretStore = secretStore ?? DriftSecretStore(db: db);

  static const String migrationFlagKey = 'services.migration.v1';
  static const String keylessConsentKey = 'services.subtitle.keylessConsentV1';
  static const String legacyGatewayUrlKey = 'cloud.subtitleGatewayBaseUrl';
  static const String legacyCoverProviderKey = 'cover.scraperProvider';
  static const String legacyCoverTmdbKey = 'cover.tmdbApiKey';

  final EchoDatabase db;
  @override
  final SecretStore secretStore;

  static ServiceProviderInstance _mapRow(ServiceProviderInstanceRow row) {
    return ServiceProviderInstance(
      instanceId: row.instanceId,
      domain: row.domain,
      typeId: row.typeId,
      displayName: row.displayName,
      enabled: row.enabled,
      priority: row.priority,
      config: ServiceProviderInstance.decodeConfigJson(row.configJson),
      schemaVersion: row.schemaVersion,
      credentialRef: row.credentialRef,
      syncScope: ProviderSyncScope.fromDbValue(row.syncScope),
      updatedAt: row.updatedAt,
    );
  }

  static ServiceProviderInstancesCompanion _toCompanion(
    ServiceProviderInstance item,
    int nowMs,
  ) {
    return ServiceProviderInstancesCompanion.insert(
      instanceId: item.instanceId,
      domain: item.domain,
      typeId: item.typeId,
      displayName: item.displayName,
      enabled: Value(item.enabled),
      priority: Value(item.priority),
      configJson: Value(item.configJson),
      schemaVersion: Value(item.schemaVersion),
      credentialRef: Value(item.credentialRef),
      syncScope: Value(item.syncScope.dbValue),
      updatedAt: nowMs,
    );
  }

  /// Ensures built-in provider rows exist and performs an idempotent,
  /// transactional one-time migration of legacy settings (`cloud.subtitleGatewayBaseUrl`,
  /// `cover.tmdbApiKey`) into `service_provider_instances` + encrypted `service_secrets`.
  @override
  Future<Result<void, EchoError>> ensureSeededAndMigrated() async {
    try {
      final migrated = await db.getSetting(migrationFlagKey);
      if (migrated == '1') {
        await _ensureBuiltInRowsExist();
        return const Ok<void, EchoError>(null);
      }

      await db.transaction(() async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await _ensureBuiltInRowsExist(nowMs: now);

        // 1. Migrate legacy `cloud.subtitleGatewayBaseUrl` if present.
        final rawGateway = await db.getSetting(legacyGatewayUrlKey);
        final legacyUrl = _decodeMaybeJsonString(rawGateway);
        if (legacyUrl.isNotEmpty) {
          final parsed = Uri.tryParse(legacyUrl);
          final allowPrivate = parsed != null &&
              OutboundUrlPolicy.validate(parsed).errorOrNull?.code ==
                  EchoErrorCode.permissionDenied;
          final cfg = <String, Object?>{
            'baseUrl': legacyUrl,
            if (allowPrivate) 'allowPrivateNetwork': true,
          };

          await _upsertIfAbsent(
            ServiceProviderInstance(
              instanceId: 'migrated_echo_subtitle_v1',
              domain: ServiceDomains.subtitleSearch,
              typeId: ProviderTypeIds.echoHttpSubtitle,
              displayName: '默认自建字幕网关',
              enabled: true,
              priority: 5,
              config: cfg,
              syncScope: ProviderSyncScope.synced,
              updatedAt: now,
            ),
            now,
          );
          await _upsertIfAbsent(
            ServiceProviderInstance(
              instanceId: 'migrated_echo_translation_v1',
              domain: ServiceDomains.subtitleTranslation,
              typeId: ProviderTypeIds.echoHttpTranslate,
              displayName: '默认自建翻译网关',
              enabled: true,
              priority: 10,
              config: cfg,
              syncScope: ProviderSyncScope.synced,
              updatedAt: now,
            ),
            now,
          );
          await (db.delete(db.appSettings)
                ..where((t) => t.key.equals(legacyGatewayUrlKey)))
              .go();
        }

        // 2. Migrate legacy `cover.scraperProvider` and plaintext `cover.tmdbApiKey`.
        final legacyCoverProvider =
            _decodeMaybeJsonString(await db.getSetting(legacyCoverProviderKey));
        final rawTmdbKey = await db.getSetting(legacyCoverTmdbKey);
        final tmdbPlain = _decodeMaybeJsonString(rawTmdbKey);
        if (legacyCoverProvider.isNotEmpty) {
          final isAuto = legacyCoverProvider == 'auto';
          await (db.update(db.serviceProviderInstances)
                ..where((t) => t.instanceId.equals('builtin_cover_tvmaze')))
              .write(
            ServiceProviderInstancesCompanion(
              enabled: Value(isAuto || legacyCoverProvider == 'tvmaze'),
              updatedAt: Value(now),
            ),
          );
          await (db.update(db.serviceProviderInstances)
                ..where((t) => t.instanceId.equals('builtin_cover_itunes')))
              .write(
            ServiceProviderInstancesCompanion(
              enabled: Value(isAuto || legacyCoverProvider == 'itunes'),
              updatedAt: Value(now),
            ),
          );
          await (db.update(db.serviceProviderInstances)
                ..where((t) => t.instanceId.equals('builtin_cover_tmdb')))
              .write(
            ServiceProviderInstancesCompanion(
              enabled: Value(isAuto || legacyCoverProvider == 'tmdb'),
              updatedAt: Value(now),
            ),
          );
          await (db.delete(db.appSettings)
                ..where((t) => t.key.equals(legacyCoverProviderKey)))
              .go();
        }
        if (tmdbPlain.isNotEmpty) {
          final putRes = await secretStore.putSecret(
            existingRef: 'sec_builtin_cover_tmdb',
            plaintext: tmdbPlain,
          );
          if (putRes.isErr) {
            throw StateError(putRes.errorOrNull!.message);
          }
          final secretRef = putRes.valueOrNull!;
          // Verify round-trip before wiping plaintext.
          final checkRes = await secretStore.getSecret(secretRef);
          if (checkRes.isErr || checkRes.valueOrNull != tmdbPlain) {
            throw StateError('TMDB 密钥加密迁移校验失败');
          }

          final enableTmdb = legacyCoverProvider.isEmpty ||
              legacyCoverProvider == 'auto' ||
              legacyCoverProvider == 'tmdb';

          await (db.update(db.serviceProviderInstances)
                ..where((t) => t.instanceId.equals('builtin_cover_tmdb')))
              .write(
            ServiceProviderInstancesCompanion(
              credentialRef: Value(secretRef),
              enabled: Value(enableTmdb),
              updatedAt: Value(now),
            ),
          );
          // Wipe plaintext TMDB key after successful encrypted verification.
          await (db.delete(db.appSettings)
                ..where((t) => t.key.equals(legacyCoverTmdbKey)))
              .go();
        }

        await db.setSetting(migrationFlagKey, '1');
      });

      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '初始化或迁移服务供应商配置失败',
          cause: e,
        ),
      );
    }
  }

  Future<void> _ensureBuiltInRowsExist({int? nowMs}) async {
    final now = nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    // Normalize verbose legacy display name for OpenSubtitles public source.
    await (db.update(db.serviceProviderInstances)
          ..where(
            (t) =>
                t.instanceId.equals('builtin_sub_osv3') &
                t.displayName.equals('OpenSubtitles 公共索引'),
          ))
        .write(
      ServiceProviderInstancesCompanion(
        displayName: const Value('OpenSubtitles'),
        updatedAt: Value(now),
      ),
    );
    // Rename Assrt legacy label to clearer user-facing title.
    await (db.update(db.serviceProviderInstances)
          ..where(
            (t) =>
                t.instanceId.equals('official_sub_assrt') &
                t.displayName.equals('Assrt 伪射手'),
          ))
        .write(
      ServiceProviderInstancesCompanion(
        displayName: const Value('Assrt（射手字幕）'),
        updatedAt: Value(now),
      ),
    );
    // Disable official providers that were previously flipped ON without a key.
    await (db.update(db.serviceProviderInstances)
          ..where(
            (t) =>
                t.instanceId.isIn(const <String>[
                  'official_sub_assrt',
                  'official_sub_subdl',
                  'official_sub_opensubtitles',
                ]) &
                t.credentialRef.isNull() &
                t.enabled.equals(true),
          ))
        .write(
      ServiceProviderInstancesCompanion(
        enabled: const Value(false),
        updatedAt: Value(now),
      ),
    );
    final defaults = <ServiceProviderInstance>[
      // Built-in keyless subtitle search (opt-in via first-use consent dialog)
      ServiceProviderInstance(
        instanceId: 'builtin_sub_osv3',
        domain: ServiceDomains.subtitleSearch,
        typeId: ProviderTypeIds.openSubtitlesPublic,
        displayName: 'OpenSubtitles',
        enabled: false,
        priority: 10,
        syncScope: ProviderSyncScope.synced,
        updatedAt: now,
      ),
      // Official free-key subtitle search presets (off until user adds key)
      ServiceProviderInstance(
        instanceId: 'official_sub_assrt',
        domain: ServiceDomains.subtitleSearch,
        typeId: ProviderTypeIds.assrtOfficial,
        displayName: 'Assrt（射手字幕）',
        enabled: false,
        priority: 30,
        syncScope: ProviderSyncScope.synced,
        updatedAt: now,
      ),
      ServiceProviderInstance(
        instanceId: 'official_sub_subdl',
        domain: ServiceDomains.subtitleSearch,
        typeId: ProviderTypeIds.subdlOfficial,
        displayName: 'SubDL',
        enabled: false,
        priority: 40,
        syncScope: ProviderSyncScope.synced,
        updatedAt: now,
      ),
      ServiceProviderInstance(
        instanceId: 'official_sub_opensubtitles',
        domain: ServiceDomains.subtitleSearch,
        typeId: ProviderTypeIds.openSubtitlesOfficial,
        displayName: 'OpenSubtitles 官方 API',
        enabled: false,
        priority: 50,
        syncScope: ProviderSyncScope.synced,
        updatedAt: now,
      ),
      // Built-in cover scrapers (Stage 2.8 full switchover; ready now)
      ServiceProviderInstance(
        instanceId: 'builtin_cover_tvmaze',
        domain: ServiceDomains.coverScraper,
        typeId: ProviderTypeIds.tvmazeCover,
        displayName: 'TVmaze',
        enabled: true,
        priority: 10,
        syncScope: ProviderSyncScope.synced,
        updatedAt: now,
      ),
      ServiceProviderInstance(
        instanceId: 'builtin_cover_itunes',
        domain: ServiceDomains.coverScraper,
        typeId: ProviderTypeIds.itunesCover,
        displayName: 'iTunes',
        enabled: true,
        priority: 20,
        syncScope: ProviderSyncScope.synced,
        updatedAt: now,
      ),
      ServiceProviderInstance(
        instanceId: 'builtin_cover_tmdb',
        domain: ServiceDomains.coverScraper,
        typeId: ProviderTypeIds.tmdbCover,
        displayName: 'TMDB',
        enabled: false,
        priority: 30,
        syncScope: ProviderSyncScope.synced,
        updatedAt: now,
      ),
    ];

    for (final item in defaults) {
      await _upsertIfAbsent(item, now);
    }
  }

  Future<void> _upsertIfAbsent(ServiceProviderInstance item, int now) async {
    await db.into(db.serviceProviderInstances).insert(
          _toCompanion(item, now),
          mode: InsertMode.insertOrIgnore,
        );
  }

  static String _decodeMaybeJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    final trimmed = raw.trim();
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is String) return decoded.trim();
    } catch (_) {
      // Plain unquoted string fallback.
    }
    return trimmed;
  }

  @override
  Future<Result<bool, EchoError>> hasKeylessSubtitleConsent() async {
    try {
      return Ok<bool, EchoError>(
        (await db.getSetting(keylessConsentKey)) == '1',
      );
    } catch (e) {
      return Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取免 Key 字幕源授权状态失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> grantKeylessSubtitleConsent({
    List<String> enableInstanceIds = const <String>[
      'builtin_sub_osv3',
    ],
  }) async {
    try {
      await db.transaction(() async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await db.setSetting(keylessConsentKey, '1');
        for (final id in enableInstanceIds) {
          await (db.update(db.serviceProviderInstances)
                ..where((t) => t.instanceId.equals(id)))
              .write(
            ServiceProviderInstancesCompanion(
              enabled: const Value(true),
              updatedAt: Value(now),
            ),
          );
        }
      });
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '保存免 Key 字幕源授权失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<List<ServiceProviderInstance>, EchoError>> listByDomain(
    String domain,
  ) async {
    try {
      final rows = await (db.select(db.serviceProviderInstances)
            ..where((t) => t.domain.equals(domain))
            ..orderBy([
              (t) => OrderingTerm.asc(t.priority),
              (t) => OrderingTerm.asc(t.displayName),
            ]))
          .get();
      return Ok<List<ServiceProviderInstance>, EchoError>(
        rows.map(_mapRow).toList(growable: false),
      );
    } catch (e) {
      return Err<List<ServiceProviderInstance>, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取服务供应商列表失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<List<ServiceProviderInstance>, EchoError>> listAll() async {
    try {
      final rows = await (db.select(db.serviceProviderInstances)
            ..orderBy([
              (t) => OrderingTerm.asc(t.domain),
              (t) => OrderingTerm.asc(t.priority),
            ]))
          .get();
      return Ok<List<ServiceProviderInstance>, EchoError>(
        rows.map(_mapRow).toList(growable: false),
      );
    } catch (e) {
      return Err<List<ServiceProviderInstance>, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取服务供应商配置失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<ServiceProviderInstance?, EchoError>> getById(
    String instanceId,
  ) async {
    try {
      final row = await (db.select(db.serviceProviderInstances)
            ..where((t) => t.instanceId.equals(instanceId)))
          .getSingleOrNull();
      return Ok<ServiceProviderInstance?, EchoError>(
        row == null ? null : _mapRow(row),
      );
    } catch (e) {
      return Err<ServiceProviderInstance?, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取服务供应商失败',
          cause: e,
        ),
      );
    }
  }

  /// Upserts [instance] and optionally updates or clears its encrypted secret.
  ///
  /// Pass [secretPlaintext] as `null` to leave the existing secret untouched,
  /// `''` (empty) to clear/delete any existing secret, or a non-empty string to
  /// encrypt and bind it via [SecretStore].
  @override
  Future<Result<ServiceProviderInstance, EchoError>> saveInstance(
    ServiceProviderInstance instance, {
    String? secretPlaintext,
  }) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      var effective = instance;

      if (secretPlaintext != null) {
        final trimmed = secretPlaintext.trim();
        if (trimmed.isEmpty) {
          if (instance.hasCredential) {
            await secretStore.deleteSecret(instance.credentialRef!);
          }
          effective = instance.copyWith(clearCredentialRef: true);
        } else {
          final putRes = await secretStore.putSecret(
            existingRef: instance.credentialRef,
            plaintext: trimmed,
          );
          if (putRes.isErr) {
            return Err<ServiceProviderInstance, EchoError>(putRes.errorOrNull!);
          }
          effective = instance.copyWith(credentialRef: putRes.valueOrNull!);
        }
      }

      effective = effective.copyWith(updatedAt: now);
      await db
          .into(db.serviceProviderInstances)
          .insertOnConflictUpdate(_toCompanion(effective, now));
      return Ok<ServiceProviderInstance, EchoError>(effective);
    } catch (e) {
      return Err<ServiceProviderInstance, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '保存服务供应商失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> setEnabled(
    String instanceId,
    bool enabled,
  ) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await (db.update(db.serviceProviderInstances)
            ..where((t) => t.instanceId.equals(instanceId)))
          .write(
        ServiceProviderInstancesCompanion(
          enabled: Value(enabled),
          updatedAt: Value(now),
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '切换供应商开关失败',
          cause: e,
        ),
      );
    }
  }

  /// Atomically persists the explicit priority order for [domain].
  ///
  /// Instances listed in [orderedInstanceIds] receive ascending priorities
  /// (`10, 20, 30, ...`); any remaining instances in [domain] keep their
  /// relative order after them.
  @override
  Future<Result<void, EchoError>> reorderDomainPriorities(
    String domain,
    List<String> orderedInstanceIds,
  ) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.transaction(() async {
        final existing = await (db.select(db.serviceProviderInstances)
              ..where((t) => t.domain.equals(domain))
              ..orderBy([
                (t) => OrderingTerm.asc(t.priority),
                (t) => OrderingTerm.asc(t.displayName),
              ]))
            .get();
        final byId = <String, ServiceProviderInstanceRow>{
          for (final row in existing) row.instanceId: row,
        };
        final ordered = <String>[];
        final seen = <String>{};
        for (final id in orderedInstanceIds) {
          if (byId.containsKey(id) && seen.add(id)) {
            ordered.add(id);
          }
        }
        for (final row in existing) {
          if (seen.add(row.instanceId)) {
            ordered.add(row.instanceId);
          }
        }
        for (var i = 0; i < ordered.length; i++) {
          await (db.update(db.serviceProviderInstances)
                ..where((t) => t.instanceId.equals(ordered[i])))
              .write(
            ServiceProviderInstancesCompanion(
              priority: Value((i + 1) * 10),
              updatedAt: Value(now),
            ),
          );
        }
      });
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '保存供应商优先级顺序失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<String?, EchoError>> readSecretForInstance(
    ServiceProviderInstance instance,
  ) async {
    if (!instance.hasCredential) return const Ok<String?, EchoError>(null);
    return secretStore.getSecret(instance.credentialRef!);
  }

  @override
  Future<Result<void, EchoError>> deleteInstance(String instanceId) async {
    try {
      final existing = await getById(instanceId);
      final credRef = existing.valueOrNull?.credentialRef;
      await db.transaction(() async {
        await (db.delete(db.serviceProviderInstances)
              ..where((t) => t.instanceId.equals(instanceId)))
            .go();
        if (credRef != null && credRef.isNotEmpty) {
          await secretStore.deleteSecret(credRef);
        }
      });
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '删除服务供应商失败',
          cause: e,
        ),
      );
    }
  }
}
