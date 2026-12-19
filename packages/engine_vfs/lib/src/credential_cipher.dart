import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import 'vfs_models.dart';

/// Seam for encrypting/decrypting stored remote credentials (Stage 2 pure-Dart
/// ChaCha20+HMAC; Stage 3 drop-in compatible with `libsodium`).
abstract interface class CredentialCipher {
  Uint8List seal(Uint8List plaintext, {required Uint8List key, Uint8List? aad});

  Result<Uint8List, EchoError> open(
    Uint8List envelope, {
    required Uint8List key,
    Uint8List? aad,
  });
}

/// Pure-Dart versioned RFC 8439 ChaCha20 + HMAC-SHA256 Encrypt-then-MAC cipher.
final class ChaCha20HmacCredentialCipher implements CredentialCipher {
  ChaCha20HmacCredentialCipher({Random? random})
      : _random = random ?? Random.secure();

  static const int formatVersion = 1;
  static const int nonceLength = 24;
  static const int macLength = 32;

  final Random _random;

  @override
  Uint8List seal(
    Uint8List plaintext, {
    required Uint8List key,
    Uint8List? aad,
  }) {
    if (key.length != 32) {
      throw ArgumentError.value(key.length, 'key.length', 'Expected 32-byte key');
    }

    final nonce = Uint8List(nonceLength);
    for (var i = 0; i < nonceLength; i++) {
      nonce[i] = _random.nextInt(256);
    }

    final keys = _deriveSubKeys(key, nonce);
    final ciphertext = _chacha20Xor(
      key: keys.encKey,
      nonce12: keys.chachaNonce,
      counter: 1,
      input: plaintext,
    );

    final mac = _computeMac(
      macKey: keys.macKey,
      version: formatVersion,
      nonce: nonce,
      aad: aad ?? Uint8List(0),
      ciphertext: ciphertext,
    );

    final out = Uint8List(1 + nonceLength + ciphertext.length + macLength);
    out[0] = formatVersion;
    out.setRange(1, 1 + nonceLength, nonce);
    out.setRange(
      1 + nonceLength,
      1 + nonceLength + ciphertext.length,
      ciphertext,
    );
    out.setRange(1 + nonceLength + ciphertext.length, out.length, mac);
    return out;
  }

  @override
  Result<Uint8List, EchoError> open(
    Uint8List envelope, {
    required Uint8List key,
    Uint8List? aad,
  }) {
    if (key.length != 32) {
      return const Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '密钥长度无效',
        ),
      );
    }
    const minLen = 1 + nonceLength + macLength;
    if (envelope.length < minLen || envelope[0] != formatVersion) {
      return const Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '凭据密文格式或版本无效',
        ),
      );
    }

    final nonce = envelope.sublist(1, 1 + nonceLength);
    final cipherEnd = envelope.length - macLength;
    final ciphertext = envelope.sublist(1 + nonceLength, cipherEnd);
    final providedMac = envelope.sublist(cipherEnd);

    final keys = _deriveSubKeys(key, nonce);
    final expectedMac = _computeMac(
      macKey: keys.macKey,
      version: formatVersion,
      nonce: nonce,
      aad: aad ?? Uint8List(0),
      ciphertext: ciphertext,
    );

    if (!_constantTimeEquals(providedMac, expectedMac)) {
      return const Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '凭据校验失败：密文已损坏或密钥不匹配',
        ),
      );
    }

    final plain = _chacha20Xor(
      key: keys.encKey,
      nonce12: keys.chachaNonce,
      counter: 1,
      input: ciphertext,
    );
    return Ok<Uint8List, EchoError>(plain);
  }

  static ({Uint8List encKey, Uint8List macKey, Uint8List chachaNonce})
      _deriveSubKeys(Uint8List masterKey, Uint8List nonce) {
    final hmac = Hmac(sha256, masterKey);
    final encKey = Uint8List.fromList(
      hmac.convert(<int>[...utf8.encode('echo.enc.v1'), ...nonce]).bytes,
    );
    final macKey = Uint8List.fromList(
      hmac.convert(<int>[...utf8.encode('echo.mac.v1'), ...nonce]).bytes,
    );
    final chachaNonce = Uint8List.fromList(
      hmac
          .convert(<int>[...utf8.encode('echo.nonce.v1'), ...nonce])
          .bytes
          .sublist(0, 12),
    );
    return (encKey: encKey, macKey: macKey, chachaNonce: chachaNonce);
  }

  static Uint8List _computeMac({
    required Uint8List macKey,
    required int version,
    required Uint8List nonce,
    required Uint8List aad,
    required Uint8List ciphertext,
  }) {
    final aadLen = ByteData(4)..setUint32(0, aad.length, Endian.big);
    final macInput = <int>[
      version,
      ...nonce,
      ...aadLen.buffer.asUint8List(),
      ...aad,
      ...ciphertext,
    ];
    return Uint8List.fromList(Hmac(sha256, macKey).convert(macInput).bytes);
  }

  static bool _constantTimeEquals(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  static Uint8List _chacha20Xor({
    required Uint8List key,
    required Uint8List nonce12,
    required int counter,
    required Uint8List input,
  }) {
    final output = Uint8List(input.length);
    var blockCounter = counter;
    final keystream = Uint8List(64);
    for (var offset = 0; offset < input.length; offset += 64) {
      _chacha20Block(key, blockCounter++, nonce12, keystream);
      final remaining = input.length - offset;
      final limit = remaining < 64 ? remaining : 64;
      for (var i = 0; i < limit; i++) {
        output[offset + i] = input[offset + i] ^ keystream[i];
      }
    }
    return output;
  }

  static void _chacha20Block(
    Uint8List key,
    int counter,
    Uint8List nonce12,
    Uint8List out,
  ) {
    final state = Uint32List(16)
      ..[0] = 0x61707865
      ..[1] = 0x3320646e
      ..[2] = 0x79622d32
      ..[3] = 0x6b206574;

    final keyData = ByteData.sublistView(key);
    for (var i = 0; i < 8; i++) {
      state[4 + i] = keyData.getUint32(i * 4, Endian.little);
    }
    state[12] = counter & 0xffffffff;
    final nonceData = ByteData.sublistView(nonce12);
    for (var i = 0; i < 3; i++) {
      state[13 + i] = nonceData.getUint32(i * 4, Endian.little);
    }

    final working = Uint32List.fromList(state);
    for (var round = 0; round < 10; round++) {
      _quarterRound(working, 0, 4, 8, 12);
      _quarterRound(working, 1, 5, 9, 13);
      _quarterRound(working, 2, 6, 10, 14);
      _quarterRound(working, 3, 7, 11, 15);
      _quarterRound(working, 0, 5, 10, 15);
      _quarterRound(working, 1, 6, 11, 12);
      _quarterRound(working, 2, 7, 8, 13);
      _quarterRound(working, 3, 4, 9, 14);
    }

    final outData = ByteData.sublistView(out);
    for (var i = 0; i < 16; i++) {
      outData.setUint32(i * 4, (working[i] + state[i]) & 0xffffffff, Endian.little);
    }
  }

  static void _quarterRound(Uint32List s, int a, int b, int c, int d) {
    s[a] = (s[a] + s[b]) & 0xffffffff;
    s[d] = _rotl32(s[d] ^ s[a], 16);
    s[c] = (s[c] + s[d]) & 0xffffffff;
    s[b] = _rotl32(s[b] ^ s[c], 12);
    s[a] = (s[a] + s[b]) & 0xffffffff;
    s[d] = _rotl32(s[d] ^ s[a], 8);
    s[c] = (s[c] + s[d]) & 0xffffffff;
    s[b] = _rotl32(s[b] ^ s[c], 7);
  }

  static int _rotl32(int value, int shift) =>
      ((value << shift) & 0xffffffff) | ((value & 0xffffffff) >>> (32 - shift));
}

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
