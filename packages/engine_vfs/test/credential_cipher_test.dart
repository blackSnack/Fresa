import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:test/test.dart';

void main() {
  group('ChaCha20HmacCredentialCipher (#21)', () {
    Uint8List testKey([int seed = 7]) {
      return Uint8List.fromList(List<int>.generate(32, (i) => (i * 13 + seed) & 0xff));
    }

    test('produces unique ciphertexts with versioned 24B-nonce envelope and round-trips plaintext', () {
      final cipher = ChaCha20HmacCredentialCipher(random: Random(42));
      final key = testKey(1);
      final aad = Uint8List.fromList(utf8.encode('conn-123|webdav'));
      final plain = Uint8List.fromList(utf8.encode('{"username":"alice","password":"s3cr3t!"}'));

      final env1 = cipher.seal(plain, key: key, aad: aad);
      final env2 = cipher.seal(plain, key: key, aad: aad);

      expect(env1[0], ChaCha20HmacCredentialCipher.formatVersion);
      expect(
        env1.length,
        1 +
            ChaCha20HmacCredentialCipher.nonceLength +
            plain.length +
            ChaCha20HmacCredentialCipher.macLength,
      );
      expect(env1, isNot(equals(env2)));

      final dec1 = cipher.open(env1, key: key, aad: aad);
      final dec2 = cipher.open(env2, key: key, aad: aad);
      expect(dec1.isOk, isTrue);
      expect(dec2.isOk, isTrue);
      expect(dec1.valueOrNull, equals(plain));
      expect(dec2.valueOrNull, equals(plain));
    });

    test('rejects tampered nonce, ciphertext, MAC tag, wrong key, or wrong AAD', () {
      final cipher = ChaCha20HmacCredentialCipher(random: Random(99));
      final key = testKey(5);
      final wrongKey = testKey(9);
      final aad = Uint8List.fromList(utf8.encode('conn-abc|webdav'));
      final wrongAad = Uint8List.fromList(utf8.encode('conn-xyz|webdav'));
      final plain = Uint8List.fromList(utf8.encode('top-secret-token'));

      final env = cipher.seal(plain, key: key, aad: aad);

      // Flip a bit in nonce
      final badNonce = Uint8List.fromList(env)..[3] ^= 0x01;
      expect(cipher.open(badNonce, key: key, aad: aad).errorOrNull?.code, EchoErrorCode.invalidInput);

      // Flip a bit in ciphertext
      final badCipher = Uint8List.fromList(env)
        ..[1 + ChaCha20HmacCredentialCipher.nonceLength] ^= 0x80;
      expect(cipher.open(badCipher, key: key, aad: aad).errorOrNull?.code, EchoErrorCode.invalidInput);

      // Flip a bit in MAC tag
      final badTag = Uint8List.fromList(env)..[env.length - 1] ^= 0x04;
      expect(cipher.open(badTag, key: key, aad: aad).errorOrNull?.code, EchoErrorCode.invalidInput);

      // Wrong key or wrong AAD
      expect(cipher.open(env, key: wrongKey, aad: aad).errorOrNull?.code, EchoErrorCode.invalidInput);
      expect(cipher.open(env, key: key, aad: wrongAad).errorOrNull?.code, EchoErrorCode.invalidInput);
    });
  });

  group('RemoteConnectionRepository (#21)', () {
    late EchoDatabase db;
    late RemoteConnectionRepository repo;

    setUp(() {
      db = EchoDatabase.inMemory();
      repo = RemoteConnectionRepository(
        db: db,
        cipher: ChaCha20HmacCredentialCipher(random: Random(11)),
        random: Random(12),
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('persists encrypted credentials without plaintext leak, preserves auth on metadata edit, and stores last_browse_dir', () async {
      final saveRes = await repo.saveConnection(
        protocol: VfsProtocol.webdav,
        name: 'Home NAS WebDAV',
        endpointUrl: 'https://nas.example.com:8443/media/',
        credentials: const VfsCredentials(
          username: 'echo_user',
          password: 'UltraSecretPassword_991',
        ),
      );
      expect(saveRes.isOk, isTrue);
      final saved = saveRes.valueOrNull!;
      expect(saved.hasCredentials, isTrue);
      expect(saved.protocol, VfsProtocol.webdav);
      expect(saved.endpointUrl, 'https://nas.example.com:8443/media');

      // Raw DB row must NOT contain plaintext credentials anywhere
      final row = await (db.select(db.remoteConnections)
            ..where((t) => t.id.equals(saved.id)))
          .getSingle();
      expect(row.authEncrypted, isNotNull);
      final rawDecoded = String.fromCharCodes(row.authEncrypted!);
      expect(rawDecoded, isNot(contains('UltraSecretPassword_991')));
      expect(rawDecoded, isNot(contains('echo_user')));

      // Load decrypted credentials cleanly
      final credsRes = await repo.loadCredentials(saved.id);
      expect(credsRes.isOk, isTrue);
      expect(credsRes.valueOrNull?.username, 'echo_user');
      expect(credsRes.valueOrNull?.password, 'UltraSecretPassword_991');
      expect(credsRes.valueOrNull.toString(), isNot(contains('UltraSecretPassword_991')));

      // Rename without re-passing credentials preserves existing encrypted credentials
      final editRes = await repo.saveConnection(
        id: saved.id,
        protocol: VfsProtocol.webdav,
        name: 'Renamed NAS WebDAV',
        endpointUrl: 'https://nas.example.com:8443/media',
      );
      expect(editRes.isOk, isTrue);
      expect(editRes.valueOrNull!.name, 'Renamed NAS WebDAV');
      expect(editRes.valueOrNull!.hasCredentials, isTrue);
      expect((await repo.loadCredentials(saved.id)).valueOrNull?.password, 'UltraSecretPassword_991');

      // Update lastBrowseDir
      final dirRes = await repo.updateLastBrowseDir(saved.id, '/English/Season 2');
      expect(dirRes.isOk, isTrue);
      final fetched = (await repo.getConnection(saved.id)).valueOrNull!;
      expect(fetched.lastBrowseDir, '/English/Season 2');

      // Delete removes row
      expect((await repo.deleteConnection(saved.id)).isOk, isTrue);
      expect((await repo.listConnections(protocol: VfsProtocol.webdav)).valueOrNull, isEmpty);
    });
  });
}
