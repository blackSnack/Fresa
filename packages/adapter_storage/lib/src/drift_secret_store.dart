import 'dart:convert';
import 'dart:math';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';

import 'echo_database_write_ops.dart';

/// Encrypted SQLite-backed [SecretStore] storing ciphertext envelopes in
/// `service_secrets` via [CredentialCipher] (confined to `adapter_storage`).
final class DriftSecretStore implements SecretStore {
  DriftSecretStore({
    required this.db,
    CredentialCipher? cipher,
    SecretDeviceKeyLoader? deviceKeyLoader,
    Random? random,
  })  : _cipher = cipher ?? ChaCha20HmacCredentialCipher(random: random),
        _deviceKeyLoader = deviceKeyLoader,
        _random = random ?? Random.secure();

  static const String deviceKeySettingKey = 'vfs.device_key_v1';

  final EchoDatabase db;
  final CredentialCipher _cipher;
  final SecretDeviceKeyLoader? _deviceKeyLoader;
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
        // Regenerate if malformed.
      }
    }
    final generated = Uint8List(32);
    for (var i = 0; i < 32; i++) {
      generated[i] = _random.nextInt(256);
    }
    await db.setSetting(deviceKeySettingKey, base64Encode(generated));
    return generated;
  }

  static Uint8List _aadFor(String secretRef) =>
      Uint8List.fromList(utf8.encode('service_secret|$secretRef'));

  @override
  Future<Result<String, EchoError>> putSecret({
    String? existingRef,
    required String plaintext,
  }) async {
    try {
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
      final key = await _resolveKey();
      final envelope = _cipher.seal(
        Uint8List.fromList(utf8.encode(trimmed)),
        key: key,
        aad: _aadFor(ref),
      );
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.serviceSecrets).insertOnConflictUpdate(
            ServiceSecretsCompanion.insert(
              secretRef: ref,
              cipherVersion:
                  const Value(ChaCha20HmacCredentialCipher.formatVersion),
              ciphertextBlob: envelope,
              updatedAt: now,
            ),
          );
      return Ok<String, EchoError>(ref);
    } catch (e) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '加密保存供应商凭据失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<String?, EchoError>> getSecret(String ref) async {
    final normalized = ref.trim();
    if (normalized.isEmpty) return const Ok<String?, EchoError>(null);
    try {
      final row = await (db.select(db.serviceSecrets)
            ..where((t) => t.secretRef.equals(normalized)))
          .getSingleOrNull();
      if (row == null) return const Ok<String?, EchoError>(null);
      final key = await _resolveKey();
      final opened = _cipher.open(
        row.ciphertextBlob,
        key: key,
        aad: _aadFor(normalized),
      );
      if (opened.isErr) {
        return Err<String?, EchoError>(opened.errorOrNull!);
      }
      return Ok<String?, EchoError>(utf8.decode(opened.valueOrNull!));
    } catch (e) {
      return Err<String?, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取供应商凭据失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> deleteSecret(String ref) async {
    final normalized = ref.trim();
    if (normalized.isEmpty) return const Ok<void, EchoError>(null);
    try {
      await (db.delete(db.serviceSecrets)
            ..where((t) => t.secretRef.equals(normalized)))
          .go();
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '删除供应商凭据失败',
          cause: e,
        ),
      );
    }
  }
}
