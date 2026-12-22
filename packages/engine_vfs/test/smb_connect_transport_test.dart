import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:test/test.dart';

void main() {
  group('SmbConnectTransport.buildConnectConfiguration', () {
    test('blank or null credentials select explicit ANONYMOUS auth instead of USER', () {
      for (final creds in <VfsCredentials?>[
        null,
        const VfsCredentials(username: '', password: ''),
        const VfsCredentials(username: '   ', password: ''),
      ]) {
        final config = SmbConnectTransport.buildConnectConfiguration(creds);
        expect(config.credentials.isAnonymous(), isTrue);
        expect(config.credentials.isGuest(), isFalse);
        expect(config.credentials.getUserDomain(), '');
        expect(config.username, '');
        expect(config.password, '');
        expect(config.domain, '');
      }
    });

    test('named credentials select USER auth and preserve split domain/user/password', () {
      final config = SmbConnectTransport.buildConnectConfiguration(
        const VfsCredentials(username: r' CORP\alice ', password: 'secret'),
      );
      expect(config.credentials.isAnonymous(), isFalse);
      expect(config.credentials.isGuest(), isFalse);
      expect(config.credentials.getUserDomain(), 'CORP');
      expect(config.credentials.toString(), r'CORP\alice');
      expect(config.username, 'alice');
      expect(config.password, 'secret');
      expect(config.domain, 'CORP');
    });

    test('user@domain credentials retain smb_connect domain parsing', () {
      final config = SmbConnectTransport.buildConnectConfiguration(
        const VfsCredentials(username: 'alice@corp.local', password: 'secret'),
      );
      expect(config.credentials.isAnonymous(), isFalse);
      expect(config.credentials.getUserDomain(), 'corp.local');
      expect(config.credentials.toString(), r'corp.local\alice');
    });

    test('blank username with non-empty password remains authenticated USER mode', () {
      final config = SmbConnectTransport.buildConnectConfiguration(
        const VfsCredentials(username: '', password: 'secret'),
      );
      expect(config.credentials.isAnonymous(), isFalse);
      expect(config.credentials.isGuest(), isFalse);
    });

    test('guest username uses USER mode to avoid smb_connect GUEST null-domain crash', () {
      final config = SmbConnectTransport.buildConnectConfiguration(
        const VfsCredentials(username: 'Guest', password: ''),
      );
      expect(config.credentials.isAnonymous(), isFalse);
      expect(config.credentials.isGuest(), isFalse);
      expect(config.username, 'Guest');
    });
  });

  group('TcpAndUncSmbTransport anonymous guard', () {
    test(
      'rejects anonymous credentials instead of inheriting the current Windows user',
      () async {
        const transport = TcpAndUncSmbTransport();
        const endpoint = SmbEndpoint(
          host: '127.0.0.1',
          port: 445,
          share: 'EchoTest',
        );
        for (final creds in <VfsCredentials?>[
          null,
          const VfsCredentials(username: '', password: ''),
          const VfsCredentials(username: '   ', password: ''),
        ]) {
          final res = await transport.list(
            endpoint,
            '/',
            credentials: creds,
          );
          expect(res.isErr, isTrue);
          expect(res.errorOrNull?.code, EchoErrorCode.authFailed);
        }
      },
      skip: !Platform.isWindows,
    );
  });
}
