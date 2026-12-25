import 'dart:convert';
import 'dart:math';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_library/engine_library.dart';

import 'database_connection_pool.dart';
import 'sqlite_error_mapper.dart';
import 'storage_mappers.dart';

/// Concrete `global.sqlite` adapter implementing [GlobalStoragePort] (ADR-0005, ADR-0008).
final class SqliteGlobalStorageAdapter implements GlobalStoragePort {
  SqliteGlobalStorageAdapter({
    required this.pool,
    CredentialCipher? cipher,
    SecretDeviceKeyLoader? deviceKeyLoader,
    Random? random,
  })  : _cipher = cipher ?? ChaCha20HmacCredentialCipher(random: random),
        _deviceKeyLoader = deviceKeyLoader,
        _random = random ?? Random.secure();

  static const String activeLibrarySettingKey = 'app.activeStudyLibraryId';
  static const String deviceKeySettingKey = 'vfs.device_key_v1';

  final StorageDatabasePool pool;
  final CredentialCipher _cipher;
  final SecretDeviceKeyLoader? _deviceKeyLoader;
  final Random _random;

  @override
  Future<Result<String?, EchoError>> getSetting(String key) async {
    try {
      final db = await pool.acquireGlobalDb();
      final row = await (db.select(db.globalAppSettings)
            ..where((t) => t.key.equals(key)))
          .getSingleOrNull();
      return Ok<String?, EchoError>(row?.valueJson);
    } catch (e) {
      return Err<String?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取全局设置失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> setSetting(
    String key,
    String valueJson, {
    int? updatedAtMs,
  }) async {
    try {
      final db = await pool.acquireGlobalDb();
      final ts = updatedAtMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.globalAppSettings).insertOnConflictUpdate(
            GlobalAppSettingsCompanion.insert(
              key: key,
              valueJson: valueJson,
              updatedAt: ts,
            ),
          );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '保存全局设置失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> deleteSetting(String key) async {
    try {
      final db = await pool.acquireGlobalDb();
      await (db.delete(db.globalAppSettings)..where((t) => t.key.equals(key)))
          .go();
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '删除全局设置失败'),
      );
    }
  }

  @override
  Future<Result<StudyLibraryId?, EchoError>> getActiveLibraryId() async {
    final res = await getSetting(activeLibrarySettingKey);
    if (res.isErr) return Err<StudyLibraryId?, EchoError>(res.errorOrNull!);
    final raw = res.valueOrNull;
    if (raw == null || raw.trim().isEmpty) {
      return const Ok<StudyLibraryId?, EchoError>(null);
    }
    String decoded = raw.trim();
    try {
      final parsed = jsonDecode(decoded);
      if (parsed is String) decoded = parsed;
    } catch (_) {
      // Allow plain string values as well.
    }
    final parsedId = StudyLibraryId.parse(decoded);
    return parsedId.fold(
      onOk: (id) => Ok<StudyLibraryId?, EchoError>(id),
      onErr: (error) => Err<StudyLibraryId?, EchoError>(error),
    );
  }

  @override
  Future<Result<void, EchoError>> setActiveLibraryId(
    StudyLibraryId libraryId,
  ) {
    return setSetting(activeLibrarySettingKey, jsonEncode(libraryId.value));
  }

  @override
  Future<Result<List<LanguageLevelMirrorRecord>, EchoError>>
      listLevelMirrors() async {
    try {
      final db = await pool.acquireGlobalDb();
      final rows = await (db.select(db.languageLevelMirrors)
            ..orderBy([(t) => OrderingTerm.asc(t.languageCode)]))
          .get();
      return Ok<List<LanguageLevelMirrorRecord>, EchoError>(
        rows.map(StorageMappers.levelMirrorFromRow).toList(growable: false),
      );
    } catch (e) {
      return Err<List<LanguageLevelMirrorRecord>, EchoError>(
        mapStorageError(e, fallbackMessage: '读取五语等级镜像失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> upsertLevelMirror(
    LanguageLevelMirrorRecord mirror,
  ) async {
    try {
      final db = await pool.acquireGlobalDb();
      await db
          .into(db.languageLevelMirrors)
          .insertOnConflictUpdate(StorageMappers.levelMirrorToCompanion(mirror));
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '更新等级镜像失败'),
      );
    }
  }

  @override
  Future<Result<List<RemoteConnectionRecord>, EchoError>> listRemoteConnections({
    RemoteProtocol? protocol,
  }) async {
    try {
      final db = await pool.acquireGlobalDb();
      final query = db.select(db.globalRemoteConnections)
        ..orderBy([
          (t) => OrderingTerm.asc(t.protocol),
          (t) => OrderingTerm.asc(t.name),
        ]);
      if (protocol != null) {
        query.where((t) => t.protocol.equals(protocol.dbValue));
      }
      final rows = await query.get();
      return Ok<List<RemoteConnectionRecord>, EchoError>(
        rows
            .map(StorageMappers.remoteConnectionFromRow)
            .toList(growable: false),
      );
    } catch (e) {
      return Err<List<RemoteConnectionRecord>, EchoError>(
        mapStorageError(e, fallbackMessage: '读取全局来源配置失败'),
      );
    }
  }

  @override
  Future<Result<RemoteConnectionRecord?, EchoError>> getRemoteConnection(
    String id,
  ) async {
    try {
      final db = await pool.acquireGlobalDb();
      final row = await (db.select(db.globalRemoteConnections)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      return Ok<RemoteConnectionRecord?, EchoError>(
        row == null ? null : StorageMappers.remoteConnectionFromRow(row),
      );
    } catch (e) {
      return Err<RemoteConnectionRecord?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取来源配置失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> saveRemoteConnection(
    RemoteConnectionRecord connection,
  ) async {
    try {
      final db = await pool.acquireGlobalDb();
      await db.into(db.globalRemoteConnections).insertOnConflictUpdate(
            StorageMappers.remoteConnectionToCompanion(connection),
          );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '保存来源配置失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> deleteRemoteConnection(String id) async {
    try {
      final db = await pool.acquireGlobalDb();
      // Intentionally does NOT open or scan unopened study_<lang>.sqlite files
      // (ADR-0008 Decision 4, D21).
      await (db.delete(db.globalRemoteConnections)
            ..where((t) => t.id.equals(id)))
          .go();
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '删除来源配置失败'),
      );
    }
  }

  @override
  Future<Result<List<ServiceProviderInstance>, EchoError>> listServiceProviders({
    String? domain,
  }) async {
    try {
      final db = await pool.acquireGlobalDb();
      final query = db.select(db.globalServiceProviderInstances)
        ..orderBy([
          (t) => OrderingTerm.asc(t.domain),
          (t) => OrderingTerm.asc(t.priority),
          (t) => OrderingTerm.asc(t.displayName),
        ]);
      if (domain != null) {
        query.where((t) => t.domain.equals(domain));
      }
      final rows = await query.get();
      return Ok<List<ServiceProviderInstance>, EchoError>(
        rows
            .map(StorageMappers.serviceProviderFromRow)
            .toList(growable: false),
      );
    } catch (e) {
      return Err<List<ServiceProviderInstance>, EchoError>(
        mapStorageError(e, fallbackMessage: '读取服务供应商配置失败'),
      );
    }
  }

  @override
  Future<Result<ServiceProviderInstance?, EchoError>> getServiceProvider(
    String instanceId,
  ) async {
    try {
      final db = await pool.acquireGlobalDb();
      final row = await (db.select(db.globalServiceProviderInstances)
            ..where((t) => t.instanceId.equals(instanceId)))
          .getSingleOrNull();
      return Ok<ServiceProviderInstance?, EchoError>(
        row == null ? null : StorageMappers.serviceProviderFromRow(row),
      );
    } catch (e) {
      return Err<ServiceProviderInstance?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取服务供应商失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> saveServiceProvider(
    ServiceProviderInstance instance,
  ) async {
    try {
      final db = await pool.acquireGlobalDb();
      await db.into(db.globalServiceProviderInstances).insertOnConflictUpdate(
            StorageMappers.serviceProviderToCompanion(instance),
          );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '保存服务供应商失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> setServiceProviderEnabled(
    String instanceId,
    bool enabled,
  ) async {
    try {
      final db = await pool.acquireGlobalDb();
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await (db.update(db.globalServiceProviderInstances)
            ..where((t) => t.instanceId.equals(instanceId)))
          .write(
        GlobalServiceProviderInstancesCompanion(
          enabled: Value(enabled),
          updatedAt: Value(now),
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '更新供应商启用状态失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> deleteServiceProvider(
    String instanceId,
  ) async {
    try {
      final db = await pool.acquireGlobalDb();
      await db.transaction(() async {
        final existing = await (db.select(db.globalServiceProviderInstances)
              ..where((t) => t.instanceId.equals(instanceId)))
            .getSingleOrNull();
        await (db.delete(db.globalServiceProviderInstances)
              ..where((t) => t.instanceId.equals(instanceId)))
            .go();
        final credRef = existing?.credentialRef;
        if (credRef != null && credRef.isNotEmpty) {
          final countExp = db.globalServiceProviderInstances.instanceId.count();
          final countRow = await (db.selectOnly(db.globalServiceProviderInstances)
                ..addColumns([countExp])
                ..where(
                  db.globalServiceProviderInstances.credentialRef
                      .equals(credRef),
                ))
              .getSingle();
          if ((countRow.read(countExp) ?? 0) == 0) {
            await (db.delete(db.globalServiceSecrets)
                  ..where((t) => t.secretRef.equals(credRef)))
                .go();
          }
        }
      });
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '删除服务供应商失败'),
      );
    }
  }

  /// Resolves (or atomically initializes) the 32-byte device encryption key
  /// stored under `vfs.device_key_v1` in `global.sqlite`.
  Future<Uint8List> resolveOrCreateDeviceKey() async {
    final db = await pool.acquireGlobalDb();
    return _resolveKey(db);
  }

  Future<Uint8List> _resolveKey(GlobalDatabase db) async {
    if (_deviceKeyLoader != null) {
      return _deviceKeyLoader();
    }
    return db.transaction(() async {
      final existing = await (db.select(db.globalAppSettings)
            ..where((t) => t.key.equals(deviceKeySettingKey)))
          .getSingleOrNull();
      if (existing != null && existing.valueJson.isNotEmpty) {
        try {
          final decoded = base64Decode(existing.valueJson);
          if (decoded.length == 32) {
            return Uint8List.fromList(decoded);
          }
        } catch (_) {
          // Regenerate on malformed stored key below.
        }
      }
      final generated = Uint8List(32);
      for (var i = 0; i < 32; i++) {
        generated[i] = _random.nextInt(256);
      }
      final encoded = base64Encode(generated);
      if (existing != null) {
        await db.into(db.globalAppSettings).insertOnConflictUpdate(
              GlobalAppSettingsCompanion.insert(
                key: deviceKeySettingKey,
                valueJson: encoded,
                updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
              ),
            );
        return generated;
      }
      await db.into(db.globalAppSettings).insert(
            GlobalAppSettingsCompanion.insert(
              key: deviceKeySettingKey,
              valueJson: encoded,
              updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
            ),
            mode: InsertMode.insertOrIgnore,
          );
      final persisted = await (db.select(db.globalAppSettings)
            ..where((t) => t.key.equals(deviceKeySettingKey)))
          .getSingle();
      final decoded = base64Decode(persisted.valueJson);
      if (decoded.length != 32) {
        throw StateError('Persisted device key has unexpected length');
      }
      return Uint8List.fromList(decoded);
    });
  }

  static Uint8List _aadFor(String secretRef) =>
      Uint8List.fromList(utf8.encode('service_secret|$secretRef'));

  @override
  Future<Result<String, EchoError>> putSecret({
    String? existingRef,
    required String plaintext,
  }) async {
    try {
      final db = await pool.acquireGlobalDb();
      final trimmed = plaintext.trim();
      if (trimmed.isEmpty) {
        if (existingRef != null && existingRef.trim().isNotEmpty) {
          await deleteSecret(existingRef.trim());
        }
        return const Ok<String, EchoError>('');
      }
      final ref = (existingRef != null && existingRef.trim().isNotEmpty)
          ? existingRef.trim()
          : 'sec_${UuidV7.generate()}';
      final key = await _resolveKey(db);
      final envelope = _cipher.seal(
        Uint8List.fromList(utf8.encode(trimmed)),
        key: key,
        aad: _aadFor(ref),
      );
      await db.into(db.globalServiceSecrets).insertOnConflictUpdate(
            GlobalServiceSecretsCompanion.insert(
              secretRef: ref,
              cipherVersion:
                  const Value(ChaCha20HmacCredentialCipher.formatVersion),
              ciphertextBlob: envelope,
              updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
            ),
          );
      return Ok<String, EchoError>(ref);
    } catch (e) {
      return Err<String, EchoError>(
        mapStorageError(e, fallbackMessage: '加密保存供应商凭据失败'),
      );
    }
  }

  @override
  Future<Result<String?, EchoError>> getSecret(String ref) async {
    final normalized = ref.trim();
    if (normalized.isEmpty) return const Ok<String?, EchoError>(null);
    try {
      final db = await pool.acquireGlobalDb();
      final row = await (db.select(db.globalServiceSecrets)
            ..where((t) => t.secretRef.equals(normalized)))
          .getSingleOrNull();
      if (row == null) return const Ok<String?, EchoError>(null);
      final key = await _resolveKey(db);
      final opened = _cipher.open(
        row.ciphertextBlob,
        key: key,
        aad: _aadFor(normalized),
      );
      return opened.fold<Result<String?, EchoError>>(
        onOk: (plain) => Ok<String?, EchoError>(utf8.decode(plain)),
        onErr: (error) => Err<String?, EchoError>(error),
      );
    } catch (e) {
      return Err<String?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取供应商凭据失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> deleteSecret(String ref) async {
    final normalized = ref.trim();
    if (normalized.isEmpty) return const Ok<void, EchoError>(null);
    try {
      final db = await pool.acquireGlobalDb();
      await (db.delete(db.globalServiceSecrets)
            ..where((t) => t.secretRef.equals(normalized)))
          .go();
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '删除供应商凭据失败'),
      );
    }
  }

  @override
  Future<Result<SharedDownloadRecord, EchoError>> upsertSharedDownloadWithRef({
    required SharedDownloadRecord download,
    required StudyLibraryId libraryId,
    required String ownerId,
  }) async {
    if (ownerId.trim().isEmpty) {
      return const Err<SharedDownloadRecord, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '共享下载引用 ownerId 不能为空',
        ),
      );
    }
    return pool.runWithSharedDownloadLock(() async {
      try {
        final db = await pool.acquireGlobalDb();
        final stored = await db.transaction(() async {
          final existing = await (db.select(db.sharedDownloads)
                ..where((t) => t.downloadKey.equals(download.downloadKey)))
              .getSingleOrNull();
          final SharedDownloadRow row;
          if (existing != null) {
            row = existing;
          } else {
            await db.into(db.sharedDownloads).insert(
                  StorageMappers.sharedDownloadToCompanion(download),
                );
            row = await (db.select(db.sharedDownloads)
                  ..where((t) => t.id.equals(download.id)))
                .getSingle();
          }
          await db.into(db.sharedDownloadRefs).insert(
                SharedDownloadRefsCompanion.insert(
                  downloadId: row.id,
                  libraryId: libraryId.value,
                  ownerId: ownerId.trim(),
                  createdAt: DateTime.now().toUtc().millisecondsSinceEpoch,
                ),
                mode: InsertMode.insertOrIgnore,
              );
          return row;
        });
        return Ok<SharedDownloadRecord, EchoError>(
          StorageMappers.sharedDownloadFromRow(stored),
        );
      } catch (e) {
        return Err<SharedDownloadRecord, EchoError>(
          mapStorageError(e, fallbackMessage: '登记全局共享下载引用失败'),
        );
      }
    });
  }

  @override
  Future<Result<List<SharedDownloadRecord>, EchoError>>
      listSharedDownloads() async {
    try {
      final db = await pool.acquireGlobalDb();
      final rows = await db.select(db.sharedDownloads).get();
      return Ok<List<SharedDownloadRecord>, EchoError>(
        rows
            .map(StorageMappers.sharedDownloadFromRow)
            .toList(growable: false),
      );
    } catch (e) {
      return Err<List<SharedDownloadRecord>, EchoError>(
        mapStorageError(e, fallbackMessage: '读取共享下载列表失败'),
      );
    }
  }

  @override
  Future<Result<SharedDownloadRecord?, EchoError>> getSharedDownloadByKey(
    String downloadKey,
  ) async {
    try {
      final db = await pool.acquireGlobalDb();
      final row = await (db.select(db.sharedDownloads)
            ..where((t) => t.downloadKey.equals(downloadKey)))
          .getSingleOrNull();
      return Ok<SharedDownloadRecord?, EchoError>(
        row == null ? null : StorageMappers.sharedDownloadFromRow(row),
      );
    } catch (e) {
      return Err<SharedDownloadRecord?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取共享下载记录失败'),
      );
    }
  }

  @override
  Future<Result<List<SharedDownloadRefRecord>, EchoError>>
      listSharedDownloadRefs(String downloadId) async {
    try {
      final db = await pool.acquireGlobalDb();
      final rows = await (db.select(db.sharedDownloadRefs)
            ..where((t) => t.downloadId.equals(downloadId)))
          .get();
      return Ok<List<SharedDownloadRefRecord>, EchoError>(
        rows
            .map(StorageMappers.sharedDownloadRefFromRow)
            .toList(growable: false),
      );
    } catch (e) {
      return Err<List<SharedDownloadRefRecord>, EchoError>(
        mapStorageError(e, fallbackMessage: '读取共享下载引用失败'),
      );
    }
  }

  @override
  Future<Result<int, EchoError>> releaseSharedDownloadRef({
    required String downloadId,
    required StudyLibraryId libraryId,
    required String ownerId,
  }) async {
    return pool.runWithSharedDownloadLock(() async {
      try {
        final db = await pool.acquireGlobalDb();
        final outcome = await db.transaction(() async {
          await (db.delete(db.sharedDownloadRefs)
                ..where(
                  (t) =>
                      t.downloadId.equals(downloadId) &
                      t.libraryId.equals(libraryId.value) &
                      t.ownerId.equals(ownerId.trim()),
                ))
              .go();
          final countExp = db.sharedDownloadRefs.downloadId.count();
          final countRow = await (db.selectOnly(db.sharedDownloadRefs)
                ..addColumns([countExp])
                ..where(db.sharedDownloadRefs.downloadId.equals(downloadId)))
              .getSingle();
          final remaining = countRow.read(countExp) ?? 0;
          String? fileRelPathToDelete;
          if (remaining == 0) {
            final existing = await (db.select(db.sharedDownloads)
                  ..where((t) => t.id.equals(downloadId)))
                .getSingleOrNull();
            if (existing != null) {
              await (db.delete(db.sharedDownloads)
                    ..where((t) => t.id.equals(downloadId)))
                  .go();
              final pathCountExp = db.sharedDownloads.id.count();
              final pathRow = await (db.selectOnly(db.sharedDownloads)
                    ..addColumns([pathCountExp])
                    ..where(
                      db.sharedDownloads.localRelPath
                          .equals(existing.localRelPath),
                    ))
                  .getSingle();
              if ((pathRow.read(pathCountExp) ?? 0) == 0) {
                fileRelPathToDelete = existing.localRelPath;
              }
            }
          }
          return (remaining: remaining, fileRelPathToDelete: fileRelPathToDelete);
        });

        final toDelete = outcome.fileRelPathToDelete;
        if (toDelete != null && toDelete.isNotEmpty) {
          final stillLive = await (db.select(db.sharedDownloads)
                ..where((t) => t.localRelPath.equals(toDelete)))
              .get();
          if (stillLive.isEmpty) {
            await pool.paths.deleteSharedDownloadAsync(toDelete);
          }
        }
        return Ok<int, EchoError>(outcome.remaining);
      } catch (e) {
        return Err<int, EchoError>(
          mapStorageError(e, fallbackMessage: '释放共享下载引用失败'),
        );
      }
    });
  }
}
