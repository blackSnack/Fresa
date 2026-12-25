import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_import_ports.dart';

void main() {
  group('FakeCredentialCipher contract', () {
    Uint8List testKey([int seed = 7]) => Uint8List.fromList(
          List<int>.generate(32, (i) => (i * 13 + seed) & 0xff),
        );

    test('produces unique ciphertexts and rejects tampering', () {
      final cipher = FakeCredentialCipher(random: Random(42));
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

  group('RemoteConnectionStore & relinkMediaConnection contract', () {
    late FakeRemoteConnectionStore store;
    late FakeImportDataPort importPort;

    setUp(() {
      store = FakeRemoteConnectionStore(random: Random(11));
      importPort = FakeImportDataPort(connections: store);
    });

    test(
      'encrypts credentials without plaintext leaks, preserves auth on edit, clears for anonymous SMB, and stores lastBrowseDir',
      () async {
        final saveRes = await store.saveConnection(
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

        final rawCipher = store.rawCiphertextFor(saved.id);
        expect(rawCipher, isNotNull);
        final rawDecoded = String.fromCharCodes(rawCipher!);
        expect(rawDecoded, isNot(contains('FakePassword_991')));
        expect(rawDecoded, isNot(contains('echo_user')));

        final editRes = await store.saveConnection(
          id: saved.id,
          protocol: VfsProtocol.webdav,
          name: 'Renamed WebDAV',
          endpointUrl: 'https://dav.example.com:8443/media',
        );
        expect(editRes.valueOrNull!.hasCredentials, isTrue);
        expect(
          (await store.loadCredentials(saved.id)).valueOrNull?.password,
          'FakePassword_991',
        );

        await store.updateLastBrowseDir(saved.id, '/English/Season 2');
        expect(
          (await store.getConnection(saved.id)).valueOrNull!.lastBrowseDir,
          '/English/Season 2',
        );

        final smbRes = await store.saveConnection(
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
        final anonRes = await store.saveConnection(
          id: smb.id,
          protocol: VfsProtocol.smb,
          name: 'Home SMB',
          endpointUrl: 'smb://192.168.50.2/video',
          clearCredentials: true,
        );
        expect(anonRes.valueOrNull!.hasCredentials, isFalse);
        expect((await store.loadCredentials(smb.id)).valueOrNull, isNull);

        expect((await store.deleteConnection(saved.id)).isOk, isTrue);
        final missingCreds = await store.loadCredentials(saved.id);
        expect(missingCreds.errorOrNull?.code, EchoErrorCode.notFound);
        expect(missingCreds.errorOrNull?.message, contains('来源不可用'));
      },
    );

    test(
      'relinkMediaConnection rejects mismatched host/share and succeeds when matching',
      () async {
        final davId = (await importPort.importRemoteMedia(
          sourceScheme: 'webdav',
          sourceUri: 'https://dav.example.com/media/lecture.mp4',
          title: 'Lecture',
          mediaType: 'video',
        ))
            .valueOrNull!;
        final smbId = (await importPort.importRemoteMedia(
          sourceScheme: 'smb',
          sourceUri: 'smb://192.168.1.42/shows/Ep1.mp4',
          title: 'Ep1',
          mediaType: 'video',
        ))
            .valueOrNull!;

        final wrongDav = (await store.saveConnection(
          protocol: VfsProtocol.webdav,
          name: 'Wrong Host',
          endpointUrl: 'https://evil.example.org',
        ))
            .valueOrNull!;
        final rightDav = (await store.saveConnection(
          protocol: VfsProtocol.webdav,
          name: 'Right Host',
          endpointUrl: 'https://dav.example.com/media',
        ))
            .valueOrNull!;
        final wrongSmb = (await store.saveConnection(
          protocol: VfsProtocol.smb,
          name: 'Wrong Share',
          endpointUrl: 'smb://192.168.1.42/other',
        ))
            .valueOrNull!;
        final rightSmb = (await store.saveConnection(
          protocol: VfsProtocol.smb,
          name: 'Right Share',
          endpointUrl: 'smb://192.168.1.42/shows',
        ))
            .valueOrNull!;

        expect(
          (await importPort.relinkMediaConnection(
            mediaId: davId,
            connectionId: wrongDav.id,
          ))
              .errorOrNull
              ?.code,
          EchoErrorCode.invalidInput,
        );
        expect(
          (await importPort.relinkMediaConnection(
            mediaId: davId,
            connectionId: rightDav.id,
          ))
              .isOk,
          isTrue,
        );
        expect(
          (await importPort.relinkMediaConnection(
            mediaId: smbId,
            connectionId: wrongSmb.id,
          ))
              .errorOrNull
              ?.code,
          EchoErrorCode.invalidInput,
        );
        expect(
          (await importPort.relinkMediaConnection(
            mediaId: smbId,
            connectionId: rightSmb.id,
          ))
              .isOk,
          isTrue,
        );
      },
    );
  });
}
