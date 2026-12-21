import 'dart:typed_data';

import 'result.dart';
import 'uuid_v7.dart';

/// Seam for encrypting/decrypting stored credentials (Stage 2 pure-Dart
/// ChaCha20+HMAC; Stage 3 drop-in compatible with `libsodium`).
abstract interface class CredentialCipher {
  Uint8List seal(Uint8List plaintext, {required Uint8List key, Uint8List? aad});

  Result<Uint8List, EchoError> open(
    Uint8List envelope, {
    required Uint8List key,
    Uint8List? aad,
  });
}

/// Encrypted credential storage seam referenced by
/// [ServiceProviderInstance.credentialRef].
abstract interface class SecretStore {
  Future<Result<String, EchoError>> putSecret({
    String? existingRef,
    required String plaintext,
  });

  Future<Result<String?, EchoError>> getSecret(String ref);

  Future<Result<void, EchoError>> deleteSecret(String ref);
}

/// Pure-Dart in-memory [SecretStore] for unit/widget tests.
final class InMemorySecretStore implements SecretStore {
  final Map<String, String> _values = <String, String>{};

  @override
  Future<Result<String, EchoError>> putSecret({
    String? existingRef,
    required String plaintext,
  }) async {
    final trimmed = plaintext.trim();
    if (trimmed.isEmpty) {
      if (existingRef != null && existingRef.isNotEmpty) {
        _values.remove(existingRef);
      }
      return const Ok<String, EchoError>('');
    }
    final ref = (existingRef != null && existingRef.trim().isNotEmpty)
        ? existingRef.trim()
        : 'sec_${UuidV7.generate()}';
    _values[ref] = trimmed;
    return Ok<String, EchoError>(ref);
  }

  @override
  Future<Result<String?, EchoError>> getSecret(String ref) async {
    if (ref.trim().isEmpty) return const Ok<String?, EchoError>(null);
    return Ok<String?, EchoError>(_values[ref]);
  }

  @override
  Future<Result<void, EchoError>> deleteSecret(String ref) async {
    _values.remove(ref);
    return const Ok<void, EchoError>(null);
  }
}
