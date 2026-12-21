import 'dart:convert';
import 'dart:math';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';

import 'vfs_models.dart';

export 'package:core_database/core_database.dart'
    show ChaCha20HmacCredentialCipher;
export 'package:core_foundation/core_foundation.dart' show CredentialCipher;

typedef DeviceKeyLoader = Future<Uint8List> Function();

/// Persists `remote_connections` rows with encrypted auth blobs and `last_browse_dir`.
final class RemoteConnectionRepository {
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

  /// Lists saved connections, optionally filtered by [protocol].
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

  /// Loads a single saved connection by [id].
  Future<Result<VfsConnectionConfig?, EchoError>> getConnection(String id) async {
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

  /// Creates or updates a remote connection, encrypting [credentials] at rest.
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

  /// Decrypts saved credentials for [id], or `null` if anonymous/absent.
  Future<Result<VfsCredentials?, EchoError>> loadCredentials(String id) async {
    try {
      final row = await (db.select(db.remoteConnections)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (row == null) {
        return const Err<VfsCredentials?, EchoError>(
          EchoError(
            code: EchoErrorCode.notFound,
            message: '远程连接不存在',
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
      final map =
          jsonDecode(utf8.decode(decrypted.valueOrNull!)) as Map<String, dynamic>;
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

  /// Records the last visited directory for seamless resume in L2 browser.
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

  /// Deletes a saved remote connection row.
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
