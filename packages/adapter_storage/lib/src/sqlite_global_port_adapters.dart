import 'dart:convert';
import 'dart:math';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_vfs/engine_vfs.dart';

import 'database_connection_pool.dart';
import 'sqlite_error_mapper.dart';
import 'storage_mappers.dart';

/// Pure-Dart [AppSettingStorePort] backed strictly by `global.sqlite`
/// `app_settings` (ADR-0007, ADR-0008).
final class SqliteGlobalSettingsStoreAdapter implements AppSettingStorePort {
  const SqliteGlobalSettingsStoreAdapter({required this.globalStorage});

  final GlobalStoragePort globalStorage;

  @override
  Future<Result<String?, EchoError>> getSetting(String key) =>
      globalStorage.getSetting(key);

  @override
  Future<Result<void, EchoError>> setSetting(
    String key,
    String valueJson, {
    int? updatedAtMs,
  }) =>
      globalStorage.setSetting(key, valueJson, updatedAtMs: updatedAtMs);

  @override
  Future<Result<void, EchoError>> deleteSetting(String key) =>
      globalStorage.deleteSetting(key);
}

/// Encrypted [SecretStore] backed strictly by `global.sqlite` `service_secrets`
/// via [GlobalStoragePort] (ADR-0007, ADR-0008).
final class SqliteGlobalSecretStoreAdapter implements SecretStore {
  const SqliteGlobalSecretStoreAdapter({required this.globalStorage});

  final GlobalStoragePort globalStorage;

  @override
  Future<Result<String, EchoError>> putSecret({
    String? existingRef,
    required String plaintext,
  }) =>
      globalStorage.putSecret(existingRef: existingRef, plaintext: plaintext);

  @override
  Future<Result<String?, EchoError>> getSecret(String ref) =>
      globalStorage.getSecret(ref);

  @override
  Future<Result<void, EchoError>> deleteSecret(String ref) =>
      globalStorage.deleteSecret(ref);
}

/// Split-DB [ServiceProviderStorePort] backed strictly by `global.sqlite`
/// (`service_provider_instances`, `service_secrets`, and `app_settings`)
/// without touching legacy `EchoDatabase` (ADR-0007, ADR-0008).
final class SqliteServiceProviderStoreAdapter
    implements ServiceProviderStorePort {
  SqliteServiceProviderStoreAdapter({
    required this.pool,
    required this.globalStorage,
    SecretStore? secretStore,
  }) : secretStore =
            secretStore ?? SqliteGlobalSecretStoreAdapter(globalStorage: globalStorage);

  static const String migrationFlagKey = 'services.migration.v1';
  static const String keylessConsentKey = 'services.subtitle.keylessConsentV1';

  final StorageDatabasePool pool;
  final GlobalStoragePort globalStorage;

  @override
  final SecretStore secretStore;

  @override
  Future<Result<void, EchoError>> ensureSeededAndMigrated() async {
    try {
      final db = await pool.acquireGlobalDb();
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.transaction(() async {
        await _ensureBuiltInRowsExist(db, nowMs: now);
        await db.into(db.globalAppSettings).insertOnConflictUpdate(
              GlobalAppSettingsCompanion.insert(
                key: migrationFlagKey,
                valueJson: '1',
                updatedAt: now,
              ),
            );
      });
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '初始化服务供应商配置失败'),
      );
    }
  }

  Future<void> _ensureBuiltInRowsExist(
    GlobalDatabase db, {
    required int nowMs,
  }) async {
    await (db.update(db.globalServiceProviderInstances)
          ..where(
            (t) =>
                t.instanceId.equals('builtin_sub_osv3') &
                t.displayName.equals('OpenSubtitles 公共索引'),
          ))
        .write(
      GlobalServiceProviderInstancesCompanion(
        displayName: const Value('OpenSubtitles'),
        updatedAt: Value(nowMs),
      ),
    );
    await (db.update(db.globalServiceProviderInstances)
          ..where(
            (t) =>
                t.instanceId.equals('official_sub_assrt') &
                t.displayName.equals('Assrt 伪射手'),
          ))
        .write(
      GlobalServiceProviderInstancesCompanion(
        displayName: const Value('Assrt（射手字幕）'),
        updatedAt: Value(nowMs),
      ),
    );
    await (db.update(db.globalServiceProviderInstances)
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
      GlobalServiceProviderInstancesCompanion(
        enabled: const Value(false),
        updatedAt: Value(nowMs),
      ),
    );

    final defaults = <ServiceProviderInstance>[
      ServiceProviderInstance(
        instanceId: 'builtin_sub_osv3',
        domain: ServiceDomains.subtitleSearch,
        typeId: ProviderTypeIds.openSubtitlesPublic,
        displayName: 'OpenSubtitles',
        enabled: false,
        priority: 10,
        syncScope: ProviderSyncScope.synced,
        updatedAt: nowMs,
      ),
      ServiceProviderInstance(
        instanceId: 'official_sub_assrt',
        domain: ServiceDomains.subtitleSearch,
        typeId: ProviderTypeIds.assrtOfficial,
        displayName: 'Assrt（射手字幕）',
        enabled: false,
        priority: 30,
        syncScope: ProviderSyncScope.synced,
        updatedAt: nowMs,
      ),
      ServiceProviderInstance(
        instanceId: 'official_sub_subdl',
        domain: ServiceDomains.subtitleSearch,
        typeId: ProviderTypeIds.subdlOfficial,
        displayName: 'SubDL',
        enabled: false,
        priority: 40,
        syncScope: ProviderSyncScope.synced,
        updatedAt: nowMs,
      ),
      ServiceProviderInstance(
        instanceId: 'official_sub_opensubtitles',
        domain: ServiceDomains.subtitleSearch,
        typeId: ProviderTypeIds.openSubtitlesOfficial,
        displayName: 'OpenSubtitles 官方 API',
        enabled: false,
        priority: 50,
        syncScope: ProviderSyncScope.synced,
        updatedAt: nowMs,
      ),
      ServiceProviderInstance(
        instanceId: 'builtin_cover_tvmaze',
        domain: ServiceDomains.coverScraper,
        typeId: ProviderTypeIds.tvmazeCover,
        displayName: 'TVmaze',
        enabled: true,
        priority: 10,
        syncScope: ProviderSyncScope.synced,
        updatedAt: nowMs,
      ),
      ServiceProviderInstance(
        instanceId: 'builtin_cover_itunes',
        domain: ServiceDomains.coverScraper,
        typeId: ProviderTypeIds.itunesCover,
        displayName: 'iTunes',
        enabled: true,
        priority: 20,
        syncScope: ProviderSyncScope.synced,
        updatedAt: nowMs,
      ),
      ServiceProviderInstance(
        instanceId: 'builtin_cover_tmdb',
        domain: ServiceDomains.coverScraper,
        typeId: ProviderTypeIds.tmdbCover,
        displayName: 'TMDB',
        enabled: false,
        priority: 30,
        syncScope: ProviderSyncScope.synced,
        updatedAt: nowMs,
      ),
    ];

    for (final item in defaults) {
      await db.into(db.globalServiceProviderInstances).insert(
            StorageMappers.serviceProviderToCompanion(item),
            mode: InsertMode.insertOrIgnore,
          );
    }
  }

  @override
  Future<Result<bool, EchoError>> hasKeylessSubtitleConsent() async {
    final res = await globalStorage.getSetting(keylessConsentKey);
    return res.map((raw) => raw == '1');
  }

  @override
  Future<Result<void, EchoError>> grantKeylessSubtitleConsent({
    List<String> enableInstanceIds = const <String>[
      'builtin_sub_osv3',
    ],
  }) async {
    try {
      final db = await pool.acquireGlobalDb();
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.transaction(() async {
        await db.into(db.globalAppSettings).insertOnConflictUpdate(
              GlobalAppSettingsCompanion.insert(
                key: keylessConsentKey,
                valueJson: '1',
                updatedAt: now,
              ),
            );
        for (final id in enableInstanceIds) {
          await (db.update(db.globalServiceProviderInstances)
                ..where((t) => t.instanceId.equals(id)))
              .write(
            GlobalServiceProviderInstancesCompanion(
              enabled: const Value(true),
              updatedAt: Value(now),
            ),
          );
        }
      });
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '保存免 Key 字幕源授权失败'),
      );
    }
  }

  @override
  Future<Result<List<ServiceProviderInstance>, EchoError>> listByDomain(
    String domain,
  ) =>
      globalStorage.listServiceProviders(domain: domain);

  @override
  Future<Result<List<ServiceProviderInstance>, EchoError>> listAll() =>
      globalStorage.listServiceProviders();

  @override
  Future<Result<ServiceProviderInstance?, EchoError>> getById(
    String instanceId,
  ) =>
      globalStorage.getServiceProvider(instanceId);

  @override
  Future<Result<ServiceProviderInstance, EchoError>> saveInstance(
    ServiceProviderInstance instance, {
    String? secretPlaintext,
  }) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    var effective = instance;

    if (secretPlaintext != null) {
      final trimmed = secretPlaintext.trim();
      if (trimmed.isEmpty) {
        if (instance.hasCredential) {
          final delRes = await secretStore.deleteSecret(instance.credentialRef!);
          if (delRes.isErr) {
            return Err<ServiceProviderInstance, EchoError>(delRes.errorOrNull!);
          }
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
    final saveRes = await globalStorage.saveServiceProvider(effective);
    if (saveRes.isErr) {
      return Err<ServiceProviderInstance, EchoError>(saveRes.errorOrNull!);
    }
    return Ok<ServiceProviderInstance, EchoError>(effective);
  }

  @override
  Future<Result<void, EchoError>> setEnabled(
    String instanceId,
    bool enabled,
  ) =>
      globalStorage.setServiceProviderEnabled(instanceId, enabled);

  @override
  Future<Result<void, EchoError>> reorderDomainPriorities(
    String domain,
    List<String> orderedInstanceIds,
  ) async {
    try {
      final db = await pool.acquireGlobalDb();
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.transaction(() async {
        final existing = await (db.select(db.globalServiceProviderInstances)
              ..where((t) => t.domain.equals(domain))
              ..orderBy([
                (t) => OrderingTerm.asc(t.priority),
                (t) => OrderingTerm.asc(t.displayName),
              ]))
            .get();
        final byId = <String, GlobalServiceProviderInstanceRow>{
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
          await (db.update(db.globalServiceProviderInstances)
                ..where((t) => t.instanceId.equals(ordered[i])))
              .write(
            GlobalServiceProviderInstancesCompanion(
              priority: Value((i + 1) * 10),
              updatedAt: Value(now),
            ),
          );
        }
      });
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '保存供应商优先级顺序失败'),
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
  Future<Result<void, EchoError>> deleteInstance(String instanceId) =>
      globalStorage.deleteServiceProvider(instanceId);
}

/// Split-DB [ProviderQuotaPort] backed strictly by `global.sqlite`
/// `app_settings` (ADR-0007, ADR-0008).
final class SqliteProviderQuotaAdapter implements ProviderQuotaPort {
  const SqliteProviderQuotaAdapter({required this.globalStorage});

  final GlobalStoragePort globalStorage;

  static String _keyFor(String instanceId) => 'provider.quota.$instanceId';

  static int _nextUtcMidnightMs(DateTime nowUtc) {
    final nextDay = DateTime.utc(
      nowUtc.year,
      nowUtc.month,
      nowUtc.day,
    ).add(const Duration(days: 1));
    return nextDay.millisecondsSinceEpoch;
  }

  @override
  Future<Result<ProviderQuotaSnapshot?, EchoError>> loadSnapshot(
    ServiceProviderInstance instance, {
    DateTime? now,
  }) async {
    try {
      final spec = ProviderQuotaSpecs.specFor(instance.typeId);
      if (spec == null) {
        return const Ok<ProviderQuotaSnapshot?, EchoError>(null);
      }

      final nowUtc = (now ?? DateTime.now()).toUtc();
      final nowMs = nowUtc.millisecondsSinceEpoch;
      final defaultResetMs = _nextUtcMidnightMs(nowUtc);

      if (spec.dailyDownloadLimit == null) {
        return Ok<ProviderQuotaSnapshot?, EchoError>(
          ProviderQuotaSnapshot(
            hasDailyDownloadLimit: false,
            dailyLimit: 0,
            remaining: 0,
            resetAtMs: defaultResetMs,
            rateLimitLabel: spec.rateLimitLabel,
            signupHint: spec.signupHint,
          ),
        );
      }

      final limit = spec.dailyDownloadLimit!;
      final rawRes = await globalStorage.getSetting(_keyFor(instance.instanceId));
      if (rawRes.isErr) {
        return Err<ProviderQuotaSnapshot?, EchoError>(rawRes.errorOrNull!);
      }
      final raw = rawRes.valueOrNull;
      if (raw != null && raw.isNotEmpty) {
        try {
          final json = jsonDecode(raw) as Map<String, dynamic>;
          final storedReset = (json['resetAtMs'] as num?)?.toInt() ?? 0;
          final storedRemaining = (json['remaining'] as num?)?.toInt() ?? limit;
          if (storedReset > nowMs) {
            return Ok<ProviderQuotaSnapshot?, EchoError>(
              ProviderQuotaSnapshot(
                hasDailyDownloadLimit: true,
                dailyLimit: limit,
                remaining: storedRemaining.clamp(0, limit),
                resetAtMs: storedReset,
                rateLimitLabel: spec.rateLimitLabel,
                signupHint: spec.signupHint,
              ),
            );
          }
        } catch (_) {
          // Corrupt quota cache falls back to a fresh UTC day window.
        }
      }

      return Ok<ProviderQuotaSnapshot?, EchoError>(
        ProviderQuotaSnapshot(
          hasDailyDownloadLimit: true,
          dailyLimit: limit,
          remaining: limit,
          resetAtMs: defaultResetMs,
          rateLimitLabel: spec.rateLimitLabel,
          signupHint: spec.signupHint,
        ),
      );
    } catch (e) {
      return Err<ProviderQuotaSnapshot?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取供应商额度失败'),
      );
    }
  }

  @override
  Future<Result<ProviderQuotaSnapshot?, EchoError>> recordDownload(
    ServiceProviderInstance instance, {
    int? serverRemaining,
    int? serverResetAtMs,
    DateTime? now,
  }) async {
    try {
      final spec = ProviderQuotaSpecs.specFor(instance.typeId);
      if (spec == null || spec.dailyDownloadLimit == null) {
        return const Ok<ProviderQuotaSnapshot?, EchoError>(null);
      }

      final nowUtc = (now ?? DateTime.now()).toUtc();
      final nowMs = nowUtc.millisecondsSinceEpoch;
      final currentRes = await loadSnapshot(instance, now: nowUtc);
      if (currentRes.isErr) {
        return Err<ProviderQuotaSnapshot?, EchoError>(currentRes.errorOrNull!);
      }
      final current = currentRes.valueOrNull;
      final limit = spec.dailyDownloadLimit!;

      final nextRemaining = serverRemaining != null
          ? serverRemaining.clamp(0, limit)
          : ((current?.remaining ?? limit) - 1).clamp(0, limit);
      final nextResetMs = (serverResetAtMs != null && serverResetAtMs > nowMs)
          ? serverResetAtMs
          : (current?.resetAtMs ?? _nextUtcMidnightMs(nowUtc));

      final setRes = await globalStorage.setSetting(
        _keyFor(instance.instanceId),
        jsonEncode(<String, Object?>{
          'remaining': nextRemaining,
          'limit': limit,
          'resetAtMs': nextResetMs,
        }),
        updatedAtMs: nowMs,
      );
      if (setRes.isErr) {
        return Err<ProviderQuotaSnapshot?, EchoError>(setRes.errorOrNull!);
      }

      return Ok<ProviderQuotaSnapshot?, EchoError>(
        ProviderQuotaSnapshot(
          hasDailyDownloadLimit: true,
          dailyLimit: limit,
          remaining: nextRemaining,
          resetAtMs: nextResetMs,
          rateLimitLabel: spec.rateLimitLabel,
          signupHint: spec.signupHint,
        ),
      );
    } catch (e) {
      return Err<ProviderQuotaSnapshot?, EchoError>(
        mapStorageError(e, fallbackMessage: '更新供应商额度失败'),
      );
    }
  }
}

/// Split-DB [SettingsProviderCatalogPort] backed strictly by `global.sqlite`
/// (ADR-0007, ADR-0008).
final class SqliteSettingsProviderCatalogAdapter
    implements SettingsProviderCatalogPort {
  const SqliteSettingsProviderCatalogAdapter({
    required this.store,
    required this.quotaTracker,
  });

  final ServiceProviderStorePort store;
  final ProviderQuotaPort quotaTracker;

  @override
  Future<Result<void, EchoError>> ensureSeededAndMigrated() =>
      store.ensureSeededAndMigrated();

  @override
  Future<Result<List<ServiceProviderInstance>, EchoError>> listByDomain(
    String domain,
  ) =>
      store.listByDomain(domain);

  @override
  Future<Result<void, EchoError>> setEnabled(
    String instanceId,
    bool enabled,
  ) =>
      store.setEnabled(instanceId, enabled);

  @override
  Future<Result<ServiceProviderInstance, EchoError>> saveInstance(
    ServiceProviderInstance instance, {
    String? secretPlaintext,
  }) =>
      store.saveInstance(instance, secretPlaintext: secretPlaintext);

  @override
  Future<Result<void, EchoError>> deleteInstance(String instanceId) =>
      store.deleteInstance(instanceId);

  @override
  Future<Result<String?, EchoError>> loadQuotaLabel(
    ServiceProviderInstance instance,
  ) async {
    final res = await quotaTracker.loadSnapshot(instance);
    return res.map((snap) {
      if (snap == null) return null;
      if (snap.hasDailyDownloadLimit) {
        return '剩余 ${snap.remaining}/${snap.dailyLimit} 次（${snap.formatResetTimeLocal()} 重置）';
      }
      return snap.rateLimitLabel;
    });
  }
}

/// Split-DB [RemoteConnectionStore] backed strictly by `global.sqlite`
/// (`remote_connections` and `vfs.device_key_v1`) without scanning unopened
/// study libraries on deletion (ADR-0007, ADR-0008 Decision 4).
final class SqliteRemoteConnectionStoreAdapter
    implements RemoteConnectionStore {
  SqliteRemoteConnectionStoreAdapter({
    required this.pool,
    required this.globalStorage,
    required Future<Uint8List> Function() deviceKeyResolver,
    CredentialCipher? cipher,
    Random? random,
  })  : _deviceKeyResolver = deviceKeyResolver,
        _cipher = cipher ?? ChaCha20HmacCredentialCipher(random: random);

  final StorageDatabasePool pool;
  final GlobalStoragePort globalStorage;
  final Future<Uint8List> Function() _deviceKeyResolver;
  final CredentialCipher _cipher;

  Future<Uint8List> _resolveKey() => _deviceKeyResolver();

  static Uint8List _buildAad(String id, VfsProtocol protocol) =>
      Uint8List.fromList(utf8.encode('$id|${protocol.dbValue}'));

  static RemoteProtocol _toRemoteProtocol(VfsProtocol protocol) =>
      switch (protocol) {
        VfsProtocol.smb => RemoteProtocol.smb,
        VfsProtocol.webdav => RemoteProtocol.webdav,
        VfsProtocol.rss => RemoteProtocol.rss,
      };

  static VfsProtocol _toVfsProtocol(RemoteProtocol protocol) =>
      switch (protocol) {
        RemoteProtocol.smb => VfsProtocol.smb,
        RemoteProtocol.webdav => VfsProtocol.webdav,
        RemoteProtocol.rss => VfsProtocol.rss,
      };

  static VfsConnectionConfig _mapRecord(RemoteConnectionRecord record) {
    return VfsConnectionConfig(
      id: record.id,
      protocol: _toVfsProtocol(record.protocol),
      name: record.name,
      endpointUrl: record.endpointUrl,
      lastBrowseDir: record.lastBrowseDir,
      updatedAt: record.updatedAt,
      hasCredentials:
          record.authEncrypted != null && record.authEncrypted!.isNotEmpty,
    );
  }

  @override
  Future<Result<List<VfsConnectionConfig>, EchoError>> listConnections({
    VfsProtocol? protocol,
  }) async {
    final res = await globalStorage.listRemoteConnections(
      protocol: protocol == null ? null : _toRemoteProtocol(protocol),
    );
    return res.map((rows) {
      final sorted = List<RemoteConnectionRecord>.of(rows)
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return sorted.map(_mapRecord).toList(growable: false);
    });
  }

  @override
  Future<Result<VfsConnectionConfig?, EchoError>> getConnection(
    String id,
  ) async {
    final res = await globalStorage.getRemoteConnection(id);
    return res.map((row) => row == null ? null : _mapRecord(row));
  }

  @override
  Future<Result<VfsConnectionConfig, EchoError>> saveConnection({
    String? id,
    required VfsProtocol protocol,
    required String name,
    required String endpointUrl,
    VfsCredentials? credentials,
    bool clearCredentials = false,
    String? lastBrowseDir,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      return const Err<VfsConnectionConfig, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '连接名称不能为空',
        ),
      );
    }
    final String cleanUrl;
    if (protocol == VfsProtocol.smb) {
      final smbRes = validateSmbUrl(endpointUrl);
      if (smbRes.isErr) {
        return Err<VfsConnectionConfig, EchoError>(smbRes.errorOrNull!);
      }
      cleanUrl = smbRes.valueOrNull!.canonicalUrl;
    } else {
      final urlRes = validateHttpUrl(endpointUrl);
      if (urlRes.isErr) {
        return Err<VfsConnectionConfig, EchoError>(urlRes.errorOrNull!);
      }
      cleanUrl = urlRes.valueOrNull!.toString();
    }

    try {
      final connId = id ?? UuidV7.generate();
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final RemoteConnectionRecord? existing;
      if (id == null) {
        existing = null;
      } else {
        final existingRes = await globalStorage.getRemoteConnection(id);
        if (existingRes.isErr) {
          return Err<VfsConnectionConfig, EchoError>(
            existingRes.errorOrNull!,
          );
        }
        existing = existingRes.valueOrNull;
      }

      Uint8List? authBlob;
      if (clearCredentials) {
        authBlob = null;
      } else if (credentials != null &&
          (credentials.username.isNotEmpty ||
              credentials.password.isNotEmpty)) {
        final key = await _resolveKey();
        final plainBytes = Uint8List.fromList(
          utf8.encode(jsonEncode(credentials.toJson())),
        );
        authBlob = _cipher.seal(
          plainBytes,
          key: key,
          aad: _buildAad(connId, protocol),
        );
      } else {
        authBlob = existing?.authEncrypted;
      }

      final nextDir = lastBrowseDir != null
          ? normalizeRemotePath(lastBrowseDir)
          : existing?.lastBrowseDir;

      final record = RemoteConnectionRecord(
        id: connId,
        protocol: _toRemoteProtocol(protocol),
        name: trimmedName,
        endpointUrl: cleanUrl,
        authEncrypted: authBlob,
        lastBrowseDir: nextDir,
        updatedAt: now,
      );
      final saveRes = await globalStorage.saveRemoteConnection(record);
      if (saveRes.isErr) {
        return Err<VfsConnectionConfig, EchoError>(saveRes.errorOrNull!);
      }
      return Ok<VfsConnectionConfig, EchoError>(_mapRecord(record));
    } catch (e) {
      return Err<VfsConnectionConfig, EchoError>(
        mapStorageError(e, fallbackMessage: '保存远程连接失败'),
      );
    }
  }

  @override
  Future<Result<VfsCredentials?, EchoError>> loadCredentials(String id) async {
    try {
      final rowRes = await globalStorage.getRemoteConnection(id);
      if (rowRes.isErr) {
        return Err<VfsCredentials?, EchoError>(rowRes.errorOrNull!);
      }
      final row = rowRes.valueOrNull;
      if (row == null) {
        return const Err<VfsCredentials?, EchoError>(
          EchoError(
            code: EchoErrorCode.notFound,
            message: '来源不可用：关联的远程连接已删除',
          ),
        );
      }
      final blob = row.authEncrypted;
      if (blob == null || blob.isEmpty) {
        return const Ok<VfsCredentials?, EchoError>(null);
      }
      final key = await _resolveKey();
      final decrypted = _cipher.open(
        blob,
        key: key,
        aad: _buildAad(row.id, _toVfsProtocol(row.protocol)),
      );
      if (decrypted.isErr) {
        return Err<VfsCredentials?, EchoError>(decrypted.errorOrNull!);
      }
      final map = jsonDecode(utf8.decode(decrypted.valueOrNull!))
          as Map<String, dynamic>;
      return Ok<VfsCredentials?, EchoError>(VfsCredentials.fromJson(map));
    } catch (e) {
      return Err<VfsCredentials?, EchoError>(
        mapStorageError(e, fallbackMessage: '解密连接凭据失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> updateLastBrowseDir(
    String id,
    String dirPath,
  ) async {
    try {
      final db = await pool.acquireGlobalDb();
      final norm = normalizeRemotePath(dirPath);
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final updatedRows = await (db.update(db.globalRemoteConnections)
            ..where((t) => t.id.equals(id)))
          .write(
        GlobalRemoteConnectionsCompanion(
          lastBrowseDir: Value(norm),
          updatedAt: Value(now),
        ),
      );
      if (updatedRows == 0) {
        return const Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.notFound,
            message: '来源不可用：关联的远程连接已删除',
          ),
        );
      }
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '更新最近浏览目录失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> deleteConnection(String id) =>
      globalStorage.deleteRemoteConnection(id);
}
