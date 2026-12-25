import 'dart:convert';
import 'dart:math';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_vfs/engine_vfs.dart';

import 'echo_database_write_ops.dart';

typedef DeviceKeyLoader = Future<Uint8List> Function();

/// Legacy `EchoDatabase`-backed implementation of [RemoteConnectionStore].
///
/// Retained inside `feature_import` solely until F1-05 (#145) switches the
/// composition root onto `adapter_storage`'s `GlobalStoragePort`.
final class RemoteConnectionRepository implements RemoteConnectionStore {
  RemoteConnectionRepository({
    required this.db,
    CredentialCipher? cipher,
    DeviceKeyLoader? deviceKeyLoader,
    Random? random,
  })  : _cipher = cipher ?? ChaCha20HmacCredentialCipher(random: random),
        _deviceKeyLoader = deviceKeyLoader,
        _random = random ?? Random.secure();

  static const String deviceKeySettingKey = 'vfs.device_key_v1';

  final EchoDatabase db;
  final CredentialCipher _cipher;
  final DeviceKeyLoader? _deviceKeyLoader;
  final Random _random;

  Future<Uint8List> _resolveKey() async {
    if (_deviceKeyLoader != null) {
      return _deviceKeyLoader();
    }
    final existing = await db.getSetting(deviceKeySettingKey);
    if (existing != null && existing.isNotEmpty) {
      try {
        final decoded = base64Decode(existing);
        if (decoded.length == 32) {
          return Uint8List.fromList(decoded);
        }
      } catch (_) {
        // Re-generate below if corrupt.
      }
    }
    final generated = Uint8List(32);
    for (var i = 0; i < 32; i++) {
      generated[i] = _random.nextInt(256);
    }
    await db.setSetting(deviceKeySettingKey, base64Encode(generated));
    return generated;
  }

  static Uint8List _buildAad(String id, VfsProtocol protocol) =>
      Uint8List.fromList(utf8.encode('$id|${protocol.dbValue}'));

  static VfsConnectionConfig _mapRow(RemoteConnection row) {
    return VfsConnectionConfig(
      id: row.id,
      protocol: VfsProtocol.parse(row.protocol) ?? VfsProtocol.webdav,
      name: row.name,
      endpointUrl: row.endpointUrl,
      lastBrowseDir: row.lastBrowseDir,
      updatedAt: row.updatedAt,
      hasCredentials: row.authEncrypted != null && row.authEncrypted!.isNotEmpty,
    );
  }

  @override
  Future<Result<List<VfsConnectionConfig>, EchoError>> listConnections({
    VfsProtocol? protocol,
  }) async {
    try {
      final query = db.select(db.remoteConnections)
        ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);
      if (protocol != null) {
        query.where((t) => t.protocol.equals(protocol.dbValue));
      }
      final rows = await query.get();
      return Ok<List<VfsConnectionConfig>, EchoError>(
        rows.map(_mapRow).toList(growable: false),
      );
    } catch (e) {
      return Err<List<VfsConnectionConfig>, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取远程连接列表失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<VfsConnectionConfig?, EchoError>> getConnection(
    String id,
  ) async {
    try {
      final row = await (db.select(db.remoteConnections)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      return Ok<VfsConnectionConfig?, EchoError>(
        row == null ? null : _mapRow(row),
      );
    } catch (e) {
      return Err<VfsConnectionConfig?, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取远程连接失败',
          cause: e,
        ),
      );
    }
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
      final existing = id == null
          ? null
          : await (db.select(db.remoteConnections)
                ..where((t) => t.id.equals(id)))
              .getSingleOrNull();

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

      await db.into(db.remoteConnections).insertOnConflictUpdate(
            RemoteConnectionsCompanion.insert(
              id: connId,
              protocol: protocol.dbValue,
              name: trimmedName,
              endpointUrl: cleanUrl,
              authEncrypted: Value(authBlob),
              lastBrowseDir: Value(nextDir),
              updatedAt: now,
            ),
          );

      final saved = await (db.select(db.remoteConnections)
            ..where((t) => t.id.equals(connId)))
          .getSingle();
      return Ok<VfsConnectionConfig, EchoError>(_mapRow(saved));
    } catch (e) {
      return Err<VfsConnectionConfig, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '保存远程连接失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<VfsCredentials?, EchoError>> loadCredentials(String id) async {
    try {
      final row = await (db.select(db.remoteConnections)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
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
      final protocol = VfsProtocol.parse(row.protocol) ?? VfsProtocol.webdav;
      final decrypted = _cipher.open(
        blob,
        key: key,
        aad: _buildAad(row.id, protocol),
      );
      if (decrypted.isErr) {
        return Err<VfsCredentials?, EchoError>(decrypted.errorOrNull!);
      }
      final map = jsonDecode(utf8.decode(decrypted.valueOrNull!))
          as Map<String, dynamic>;
      return Ok<VfsCredentials?, EchoError>(VfsCredentials.fromJson(map));
    } catch (e) {
      return Err<VfsCredentials?, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '解密连接凭据失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> updateLastBrowseDir(
    String id,
    String dirPath,
  ) async {
    try {
      final norm = normalizeRemotePath(dirPath);
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await (db.update(db.remoteConnections)..where((t) => t.id.equals(id)))
          .write(
        RemoteConnectionsCompanion(
          lastBrowseDir: Value(norm),
          updatedAt: Value(now),
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '更新最近浏览目录失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> deleteConnection(String id) async {
    try {
      await (db.delete(db.remoteConnections)..where((t) => t.id.equals(id)))
          .go();
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '删除远程连接失败',
          cause: e,
        ),
      );
    }
  }
}

/// Legacy `EchoDatabase`-backed implementation of [PodcastLibraryStore].
final class DriftPodcastLibraryStore implements PodcastLibraryStore {
  const DriftPodcastLibraryStore({required this.db});

  final EchoDatabase db;

  @override
  Future<Result<bool, EchoError>> hasContainerNamed(String title) async {
    try {
      final dup = await (db.select(db.mediaContainers)
            ..where((t) => t.kind.equals('podcast') & t.title.equals(title)))
          .getSingleOrNull();
      return Ok<bool, EchoError>(dup != null);
    } catch (e) {
      return Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '检查播客名称失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<String, EchoError>> createPodcastSubscription({
    required String title,
    required String rssConnId,
    required List<ParsedPodcastEpisode> episodesOldestFirst,
  }) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final containerId = UuidV7.generate();
      await db.transaction(() async {
        await db.into(db.mediaContainers).insert(
              MediaContainersCompanion.insert(
                id: containerId,
                kind: 'podcast',
                title: title,
                rssConnId: Value(rssConnId),
                createdAt: now,
                updatedAt: now,
              ),
            );
        var order = 0;
        for (final ep in episodesOldestFirst) {
          final dup = await (db.select(db.mediaItems)
                ..where(
                  (t) =>
                      t.sourceScheme.equals('rss') &
                      t.sourceUri.equals(ep.enclosureUrl) &
                      t.isDeleted.equals(false),
                ))
              .getSingleOrNull();
          if (dup != null) continue;
          order++;
          await db.into(db.mediaItems).insert(
                MediaItemsCompanion.insert(
                  id: UuidV7.generate(),
                  mediaType: ep.mediaType,
                  title: ep.title,
                  containerId: Value(containerId),
                  episodeOrder: Value(order),
                  sourceScheme: 'rss',
                  sourceUri: ep.enclosureUrl,
                  sourceConnId: Value(rssConnId),
                  durationMs: Value(ep.durationMs),
                  updatedAt: now,
                ),
              );
        }
      });
      return Ok<String, EchoError>(containerId);
    } catch (e) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '订阅播客失败',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }

  @override
  Future<Result<List<String>, EchoError>> importStandaloneEpisodes(
    List<ParsedPodcastEpisode> episodes,
  ) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final insertedIds = <String>[];
      await db.transaction(() async {
        for (final ep in episodes) {
          final dup = await (db.select(db.mediaItems)
                ..where(
                  (t) =>
                      t.sourceScheme.equals('rss') &
                      t.sourceUri.equals(ep.enclosureUrl) &
                      t.isDeleted.equals(false),
                ))
              .getSingleOrNull();
          if (dup != null) continue;
          final mediaId = UuidV7.generate();
          await db.into(db.mediaItems).insert(
                MediaItemsCompanion.insert(
                  id: mediaId,
                  mediaType: ep.mediaType,
                  title: ep.title,
                  sourceScheme: 'rss',
                  sourceUri: ep.enclosureUrl,
                  durationMs: Value(ep.durationMs),
                  updatedAt: now,
                ),
              );
          insertedIds.add(mediaId);
        }
      });
      return Ok<List<String>, EchoError>(insertedIds);
    } catch (e) {
      return Err<List<String>, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '导入播客单集失败',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }

  @override
  Future<Result<PodcastContainerSnapshot?, EchoError>> loadPodcastContainer(
    String containerId,
  ) async {
    try {
      final container = await (db.select(db.mediaContainers)
            ..where((t) => t.id.equals(containerId)))
          .getSingleOrNull();
      if (container == null) {
        return const Ok<PodcastContainerSnapshot?, EchoError>(null);
      }
      final existingRows = await (db.select(db.mediaItems)
            ..where(
              (t) =>
                  t.containerId.equals(containerId) & t.isDeleted.equals(false),
            ))
          .get();
      final maxOrder = existingRows.fold<int>(
        0,
        (maxVal, e) => e.episodeOrder > maxVal ? e.episodeOrder : maxVal,
      );
      return Ok<PodcastContainerSnapshot?, EchoError>(
        PodcastContainerSnapshot(
          id: container.id,
          title: container.title,
          rssConnId: container.rssConnId,
          existingEpisodeUris: existingRows.map((e) => e.sourceUri).toSet(),
          maxEpisodeOrder: maxOrder,
        ),
      );
    } catch (e) {
      return Err<PodcastContainerSnapshot?, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取播客容器失败',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }

  @override
  Future<Result<int, EchoError>> appendPodcastEpisodes({
    required String containerId,
    required String rssConnId,
    required List<ParsedPodcastEpisode> episodesOldestFirst,
  }) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      var added = 0;
      await db.transaction(() async {
        final existingRows = await (db.select(db.mediaItems)
              ..where(
                (t) =>
                    t.containerId.equals(containerId) &
                    t.isDeleted.equals(false),
              ))
            .get();
        final existingUris = existingRows.map((e) => e.sourceUri).toSet();
        var nextOrder = existingRows.fold<int>(
          0,
          (maxVal, e) => e.episodeOrder > maxVal ? e.episodeOrder : maxVal,
        );
        for (final ep in episodesOldestFirst) {
          if (existingUris.contains(ep.enclosureUrl)) continue;
          final globalDup = await (db.select(db.mediaItems)
                ..where(
                  (t) =>
                      t.sourceScheme.equals('rss') &
                      t.sourceUri.equals(ep.enclosureUrl) &
                      t.isDeleted.equals(false),
                ))
              .getSingleOrNull();
          if (globalDup != null) continue;
          nextOrder++;
          await db.into(db.mediaItems).insert(
                MediaItemsCompanion.insert(
                  id: UuidV7.generate(),
                  mediaType: ep.mediaType,
                  title: ep.title,
                  containerId: Value(containerId),
                  episodeOrder: Value(nextOrder),
                  sourceScheme: 'rss',
                  sourceUri: ep.enclosureUrl,
                  sourceConnId: Value(rssConnId),
                  durationMs: Value(ep.durationMs),
                  updatedAt: now,
                ),
              );
          existingUris.add(ep.enclosureUrl);
          added++;
        }
        if (added > 0) {
          await (db.update(db.mediaContainers)
                ..where((t) => t.id.equals(containerId)))
              .write(MediaContainersCompanion(updatedAt: Value(now)));
        }
      });
      return Ok<int, EchoError>(added);
    } catch (e) {
      return Err<int, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '刷新播客更新失败',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }
}
