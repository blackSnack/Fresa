import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:smb_connect/smb_connect.dart';
import 'package:test/test.dart';

void main() {
  group('SmbConnectTransport.buildConnectConfiguration', () {
    test(
        'blank or null credentials use empty USER logon so the server maps them to Guest',
        () {
      for (final creds in <VfsCredentials?>[
        null,
        const VfsCredentials(username: '', password: ''),
        const VfsCredentials(username: '   ', password: ''),
      ]) {
        final config = SmbConnectTransport.buildConnectConfiguration(creds);
        // Explicit ANONYMOUS/NULL sessions are rejected by Windows servers that
        // negotiate signing; an empty USER logon is mapped to Guest instead.
        expect(config.credentials.isAnonymous(), isFalse);
        expect(config.credentials.isGuest(), isFalse);
        expect(config.credentials.getUserDomain(), '');
        expect(config.username, '');
        expect(config.password, '');
        expect(config.domain, '');
      }
    });

    test(
        'named credentials select USER auth and preserve split domain/user/password',
        () {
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

    test(
        'blank username with non-empty password remains authenticated USER mode',
        () {
      final config = SmbConnectTransport.buildConnectConfiguration(
        const VfsCredentials(username: '', password: 'secret'),
      );
      expect(config.credentials.isAnonymous(), isFalse);
      expect(config.credentials.isGuest(), isFalse);
    });

    test(
        'guest username uses USER mode to avoid smb_connect GUEST null-domain crash',
        () {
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
        const transport = TcpAndUncSmbTransport(enableWindowsUnc: true);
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

  group('SmbConnectTransport range/file reads', () {
    const endpoint = SmbEndpoint(host: '127.0.0.1', share: 'EchoTest');

    test('readRange reads >4095 bytes without reused-buffer corruption',
        () async {
      final payload = Uint8List.fromList(
        List<int>.generate(20000, (i) => (i * 31 + 7) & 0xFF),
      );
      final fakeConn = _BufferedFakeSmbConnect(payload);
      final transport = SmbConnectTransport(
        connectOverride: (_, __) async => fakeConn,
      );

      final res = await transport.readRange(
        endpoint,
        '/video.mp4',
        offset: 123,
        length: 9000,
      );

      expect(res.isOk, isTrue);
      final slice = res.valueOrNull!;
      expect(slice.totalSize, payload.length);
      expect(slice.bytes.length, 9000);
      expect(slice.bytes, payload.sublist(123, 123 + 9000));
      expect(fakeConn.openReadCalls, 0);
      expect(fakeConn.openCalls, 1);
    });

    test('readFile reads >4095 bytes without reused-buffer corruption',
        () async {
      final payload = Uint8List.fromList(
        List<int>.generate(12000, (i) => (i * 17 + 3) & 0xFF),
      );
      final fakeConn = _BufferedFakeSmbConnect(payload);
      final transport = SmbConnectTransport(
        connectOverride: (_, __) async => fakeConn,
      );

      final res = await transport.readFile(
        endpoint,
        '/subtitle.srt',
        maxBytes: 20000,
      );

      expect(res.isOk, isTrue);
      expect(res.valueOrNull, payload);
      expect(fakeConn.openReadCalls, 0);
      expect(fakeConn.openCalls, 1);
    });

    test('readFile rejects files larger than maxBytes before opening handle',
        () async {
      final payload = Uint8List(2048);
      final fakeConn = _BufferedFakeSmbConnect(payload);
      final transport = SmbConnectTransport(
        connectOverride: (_, __) async => fakeConn,
      );

      final res = await transport.readFile(
        endpoint,
        '/big.srt',
        maxBytes: 1024,
      );

      expect(res.isErr, isTrue);
      expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
      expect(fakeConn.openCalls, 0);
    });
  });
}

final class _BufferedFakeSmbConnect implements SmbConnect {
  _BufferedFakeSmbConnect(this._bytes);

  final Uint8List _bytes;
  int openCalls = 0;
  int openReadCalls = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<SmbFile> file(String path) async => SmbFile(
        path,
        '\\\\127.0.0.1\\EchoTest$path',
        'EchoTest',
        0,
        0,
        0,
        0,
        _bytes.length,
        true,
      );

  @override
  Future<RandomAccessFile> open(
    SmbFile file, {
    FileMode mode = FileMode.read,
  }) async {
    openCalls++;
    return _InMemoryRandomAccessFile(_bytes);
  }

  @override
  Future<Stream<Uint8List>> openRead(
    SmbFile file, [
    int? start,
    int? end,
  ]) async {
    openReadCalls++;
    final from = start ?? 0;
    final to = end ?? _bytes.length;
    final length = to - from;
    final buff = Uint8List(length < 0xFFF ? length : 0xFFF);
    Stream<Uint8List> legacyStream() async* {
      var position = 0;
      while (position < length) {
        final remain = length - position;
        final readLen = buff.length < remain ? buff.length : remain;
        for (var i = 0; i < readLen; i++) {
          buff[i] = _bytes[from + position + i];
        }
        yield readLen == buff.length
            ? buff
            : Uint8List.view(buff.buffer, 0, readLen);
        position += readLen;
      }
    }

    return legacyStream();
  }

  @override
  Future<void> close() async {}
}

final class _InMemoryRandomAccessFile implements RandomAccessFile {
  _InMemoryRandomAccessFile(this._bytes);

  final Uint8List _bytes;
  int _position = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<RandomAccessFile> setPosition(int position) async {
    _position = position;
    return this;
  }

  @override
  Future<int> readInto(List<int> buffer, [int start = 0, int? end]) async {
    final stop = end ?? buffer.length;
    final maxLen = stop - start;
    if (maxLen <= 0 || _position >= _bytes.length) return 0;
    final available = _bytes.length - _position;
    final count = available < maxLen ? available : maxLen;
    buffer.setRange(start, start + count, _bytes, _position);
    _position += count;
    return count;
  }

  @override
  Future<void> close() async {}
}
