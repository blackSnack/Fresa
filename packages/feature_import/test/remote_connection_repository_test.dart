import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_import/feature_import.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChaCha20HmacCredentialCipher', () {
    Uint8List testKey([int seed = 7]) =>
        Uint8List.fromList(List<int>.generate(32, (i) => (i * 13 + seed) & 0xff));

    test('produces unique versioned ciphertexts and rejects tampering', () {
      final cipher = ChaCha20HmacCredentialCipher(random: Random(42));
      final key = testKey(1);
      final wrongKey = testKey(9);
      final aad = Uint8List.fromList(utf8.encode('conn-123|webdav'));
      final wrongAad = Uint8List.fromList(utf8.encode('conn-xyz|webdav'));
      final plain = Uint8List.fromList(
        utf8.encode('{"username":"alice","password":"fake-password"}'),
      );

      final env1 = cipher.seal(plain, key: key, aad: aad);
      final env2 = cipher.seal(plain, key: key, aad: aad);
      expect(env1, isNot(equals(env2)));
      expect(cipher.open(env1, key: key, aad: aad).valueOrNull, equals(plain));
      expect(
        cipher.open(env1, key: wrongKey, aad: aad).errorOrNull?.code,
        EchoErrorCode.invalidInput,
      );
      expect(
        cipher.open(env1, key: key, aad: wrongAad).errorOrNull?.code,
        EchoErrorCode.invalidInput,
      );
      final badTag = Uint8List.fromList(env1)..[env1.length - 1] ^= 0x04;
      expect(
        cipher.open(badTag, key: key, aad: aad).errorOrNull?.code,
        EchoErrorCode.invalidInput,
      );
    });
  });

  group('RemoteConnectionRepository', () {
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

    test(
      'encrypts credentials without plaintext leaks, preserves auth on edit, clears for anonymous SMB, and stores lastBrowseDir',
      () async {
        final saveRes = await repo.saveConnection(
          protocol: VfsProtocol.webdav,
          name: 'Loopback WebDAV',
          endpointUrl: 'https://dav.example.com:8443/media/',
          credentials: const VfsCredentials(
            username: 'echo_user',
            password: 'FakePassword_991',
          ),
        );
        expect(saveRes.isOk, isTrue);
        final saved = saveRes.valueOrNull!;

        final row = await (db.select(db.remoteConnections)
              ..where((t) => t.id.equals(saved.id)))
            .getSingle();
        expect(row.authEncrypted, isNotNull);
        final rawDecoded = String.fromCharCodes(row.authEncrypted!);
        expect(rawDecoded, isNot(contains('FakePassword_991')));
        expect(rawDecoded, isNot(contains('echo_user')));

        final editRes = await repo.saveConnection(
          id: saved.id,
          protocol: VfsProtocol.webdav,
          name: 'Renamed WebDAV',
          endpointUrl: 'https://dav.example.com:8443/media',
        );
        expect(editRes.valueOrNull!.hasCredentials, isTrue);
        expect(
          (await repo.loadCredentials(saved.id)).valueOrNull?.password,
          'FakePassword_991',
        );

        await repo.updateLastBrowseDir(saved.id, '/English/Season 2');
        expect(
          (await repo.getConnection(saved.id)).valueOrNull!.lastBrowseDir,
          '/English/Season 2',
        );

        final smbRes = await repo.saveConnection(
          protocol: VfsProtocol.smb,
          name: 'Home SMB',
          endpointUrl: r'\\192.168.50.2\video\',
          credentials: const VfsCredentials(
            username: 'smbuser',
            password: 'smb-fake-password',
          ),
        );
        final smb = smbRes.valueOrNull!;
        expect(smb.endpointUrl, 'smb://192.168.50.2/video');
        final anonRes = await repo.saveConnection(
          id: smb.id,
          protocol: VfsProtocol.smb,
          name: 'Home SMB',
          endpointUrl: 'smb://192.168.50.2/video',
          clearCredentials: true,
        );
        expect(anonRes.valueOrNull!.hasCredentials, isFalse);
        expect((await repo.loadCredentials(smb.id)).valueOrNull, isNull);

        expect((await repo.deleteConnection(saved.id)).isOk, isTrue);
        final missingCreds = await repo.loadCredentials(saved.id);
        expect(missingCreds.errorOrNull?.code, EchoErrorCode.notFound);
        expect(missingCreds.errorOrNull?.message, contains('来源不可用'));
      },
    );

    test(
      'ImportRepository.relinkMediaConnection rejects mismatched WebDAV host or SMB share and succeeds when matching',
      () async {
        final importRepo = ImportRepository(db: db);
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await db.into(db.mediaItems).insert(
              MediaItemsCompanion.insert(
                id: 'dav_item_1',
                mediaType: 'video',
                title: 'Lecture',
                sourceScheme: 'webdav',
                sourceUri: 'https://dav.example.com/media/lecture.mp4',
                updatedAt: now,
              ),
            );
        await db.into(db.mediaItems).insert(
              MediaItemsCompanion.insert(
                id: 'smb_item_1',
                mediaType: 'video',
                title: 'Ep1',
                sourceScheme: 'smb',
                sourceUri: 'smb://192.168.1.42/shows/Ep1.mp4',
                updatedAt: now,
              ),
            );

        final wrongDav = (await repo.saveConnection(
          protocol: VfsProtocol.webdav,
          name: 'Wrong Host',
          endpointUrl: 'https://evil.example.org',
        ))
            .valueOrNull!;
        final rightDav = (await repo.saveConnection(
          protocol: VfsProtocol.webdav,
          name: 'Right Host',
          endpointUrl: 'https://dav.example.com/media',
        ))
            .valueOrNull!;
        final wrongSmb = (await repo.saveConnection(
          protocol: VfsProtocol.smb,
          name: 'Wrong Share',
          endpointUrl: 'smb://192.168.1.42/other',
        ))
            .valueOrNull!;
        final rightSmb = (await repo.saveConnection(
          protocol: VfsProtocol.smb,
          name: 'Right Share',
          endpointUrl: 'smb://192.168.1.42/shows',
        ))
            .valueOrNull!;

        expect(
          (await importRepo.relinkMediaConnection(
            mediaId: 'dav_item_1',
            connectionId: wrongDav.id,
          ))
              .errorOrNull
              ?.code,
          EchoErrorCode.invalidInput,
        );
        expect(
          (await importRepo.relinkMediaConnection(
            mediaId: 'dav_item_1',
            connectionId: rightDav.id,
          ))
              .isOk,
          isTrue,
        );
        expect(
          (await importRepo.relinkMediaConnection(
            mediaId: 'smb_item_1',
            connectionId: wrongSmb.id,
          ))
              .errorOrNull
              ?.code,
          EchoErrorCode.invalidInput,
        );
        expect(
          (await importRepo.relinkMediaConnection(
            mediaId: 'smb_item_1',
            connectionId: rightSmb.id,
          ))
              .isOk,
          isTrue,
        );
      },
    );
  });
}
