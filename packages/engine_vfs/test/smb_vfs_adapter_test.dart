import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:test/test.dart';

void main() {
  group('validateSmbUrl & SmbEndpoint (#25)', () {
    test('normalizes smb://, custom port, Windows UNC paths, and strips userinfo', () {
      final res1 = validateSmbUrl('smb://192.168.1.20/media/shows/');
      expect(res1.isOk, isTrue);
      final ep1 = res1.valueOrNull!;
      expect(ep1.host, '192.168.1.20');
      expect(ep1.port, 445);
      expect(ep1.share, 'media');
      expect(ep1.basePath, '/shows');
      expect(ep1.canonicalUrl, 'smb://192.168.1.20/media/shows');
      expect(
        ep1.toUncPath('/Season1/ep1.mp4'),
        r'\\192.168.1.20\media\shows\Season1\ep1.mp4',
      );

      final res2 = validateSmbUrl(r'\\nas.local\Podcasts\EN');
      expect(res2.isOk, isTrue);
      expect(res2.valueOrNull!.canonicalUrl, 'smb://nas.local/Podcasts/EN');
      expect(
        res2.valueOrNull!.toUncPath('/day1.mp3'),
        r'\\nas.local\Podcasts\EN\day1.mp3',
      );

      final res3 = validateSmbUrl('smb://alice:secret@files.local:1445/share/#frag');
      expect(res3.isOk, isTrue);
      expect(res3.valueOrNull!.canonicalUrl, 'smb://files.local:1445/share');
    });

    test('rejects http schemes, empty strings, and invalid ports', () {
      expect(validateSmbUrl('').errorOrNull?.code, EchoErrorCode.invalidInput);
      expect(
        validateSmbUrl('https://dav.example.com/media').errorOrNull?.code,
        EchoErrorCode.invalidInput,
      );
      expect(validateSmbUrl('smb:///nohost').errorOrNull?.code, EchoErrorCode.invalidInput);
      expect(
        validateSmbUrl('smb://nas.local:99999/share').errorOrNull?.code,
        EchoErrorCode.invalidInput,
      );
    });
  });

  group('RemoteConnectionRepository with SMB (#25)', () {
    test('persists canonical SMB URL, encrypts/decrypts credentials, and supports anonymous mode', () async {
      final db = EchoDatabase.inMemory();
      addTearDown(db.close);
      final repo = RemoteConnectionRepository(
        db: db,
        cipher: ChaCha20HmacCredentialCipher(random: Random(19)),
      );

      final savedRes = await repo.saveConnection(
        protocol: VfsProtocol.smb,
        name: 'Living Room NAS',
        endpointUrl: r'\\192.168.50.2\video\',
        credentials: const VfsCredentials(
          username: 'smbuser',
          password: 'smb-password-999',
        ),
      );
      expect(savedRes.isOk, isTrue);
      final saved = savedRes.valueOrNull!;
      expect(saved.protocol, VfsProtocol.smb);
      expect(saved.endpointUrl, 'smb://192.168.50.2/video');
      expect(saved.hasCredentials, isTrue);

      final credsRes = await repo.loadCredentials(saved.id);
      expect(credsRes.isOk, isTrue);
      expect(credsRes.valueOrNull?.username, 'smbuser');
      expect(credsRes.valueOrNull?.password, 'smb-password-999');

      // Switching to anonymous access clears encrypted blob.
      final anonRes = await repo.saveConnection(
        id: saved.id,
        protocol: VfsProtocol.smb,
        name: 'Living Room NAS',
        endpointUrl: 'smb://192.168.50.2/video',
        clearCredentials: true,
      );
      expect(anonRes.isOk, isTrue);
      expect(anonRes.valueOrNull!.hasCredentials, isFalse);
      final anonCreds = await repo.loadCredentials(saved.id);
      expect(anonCreds.isOk, isTrue);
      expect(anonCreds.valueOrNull, isNull);
    });
  });

  group('SmbVfsAdapter (#25)', () {
    const smbConfig = VfsConnectionConfig(
      id: 'conn-smb-1',
      protocol: VfsProtocol.smb,
      name: 'Studio SMB',
      endpointUrl: 'smb://192.168.1.88/library',
      updatedAt: 2000,
      hasCredentials: true,
    );
    const smbCreds = VfsCredentials(username: 'guest', password: 'pw');

    test('testConnection validates credentials, offline state, and cancellation', () async {
      final onlineTransport = InMemorySmbTransport(
        expectedCredentials: smbCreds,
      );
      final adapter = SmbVfsAdapter(
        config: smbConfig,
        credentials: smbCreds,
        transport: onlineTransport,
      );
      expect((await adapter.testConnection()).isOk, isTrue);

      final cancelled = CancelToken()..cancel();
      expect(
        (await adapter.testConnection(cancelToken: cancelled)).errorOrNull?.code,
        EchoErrorCode.cancelled,
      );

      final wrongAuth = SmbVfsAdapter(
        config: smbConfig,
        credentials: const VfsCredentials(username: 'guest', password: 'bad'),
        transport: onlineTransport,
      );
      expect(
        (await wrongAuth.testConnection()).errorOrNull?.code,
        EchoErrorCode.authFailed,
      );

      final offline = SmbVfsAdapter(
        config: smbConfig,
        credentials: smbCreds,
        transport: InMemorySmbTransport(isOnline: false),
      );
      expect(
        (await offline.testConnection()).errorOrNull?.code,
        EchoErrorCode.networkError,
      );
    });

    test('listDirectory orders folders first with natural sort and builds Windows UNC / SMB playback URIs', () async {
      final transport = InMemorySmbTransport(
        expectedCredentials: smbCreds,
        directories: <String, List<VfsEntry>>{
          '/': const <VfsEntry>[
            VfsEntry(path: '/Ep10.mp4', name: 'Ep10.mp4', isDirectory: false, sizeBytes: 4096),
            VfsEntry(path: '/Season 1', name: 'Season 1', isDirectory: true),
            VfsEntry(path: '/Ep2.mp4', name: 'Ep2.mp4', isDirectory: false, sizeBytes: 2048),
          ],
        },
      );
      final adapter = SmbVfsAdapter(
        config: smbConfig,
        credentials: smbCreds,
        transport: transport,
      );

      final res = await adapter.listDirectory('/');
      expect(res.isOk, isTrue);
      final names = res.valueOrNull!.map((e) => e.name).toList();
      expect(names, <String>['Season 1', 'Ep2.mp4', 'Ep10.mp4']);
      expect(res.valueOrNull![1].downloadUri?.toString(), 'smb://192.168.1.88/library/Ep2.mp4');

      expect(
        adapter.buildPlaybackUri('/Season 1/Ep2.mp4', isWindows: true),
        r'\\192.168.1.88\library\Season 1\Ep2.mp4',
      );
      expect(
        adapter.buildPlaybackUri('/Season 1/Ep2.mp4', isWindows: false),
        'smb://192.168.1.88/library/Season%201/Ep2.mp4',
      );
      expect(adapter.buildPlaybackHeaders(), isEmpty);
    });

    test('readRange integrates with RingPreReadBuffer and readFileBytes enforces maxBytes cap', () async {
      final payload = Uint8List.fromList(List<int>.generate(256, (i) => i & 0xff));
      final subBytes = Uint8List.fromList(utf8.encode('1\n00:00:00,000 --> 00:00:02,000\nHello SMB\n'));
      final transport = InMemorySmbTransport(
        expectedCredentials: smbCreds,
        files: <String, Uint8List>{
          '/ep1.mp4': payload,
          '/ep1.srt': subBytes,
        },
      );
      final adapter = SmbVfsAdapter(
        config: smbConfig,
        credentials: smbCreds,
        transport: transport,
      );

      final ring = RingPreReadBuffer(
        reader: (offset, length, cancelToken) => adapter.readRange(
          '/ep1.mp4',
          offset: offset,
          length: length,
          cancelToken: cancelToken,
        ),
        chunkSize: 64,
        maxBytes: 192,
      );
      final slice = await ring.read(offset: 100, length: 24);
      expect(slice.isOk, isTrue);
      expect(slice.valueOrNull!, equals(payload.sublist(100, 124)));

      final okSub = await adapter.readFileBytes('/ep1.srt', maxBytes: 1024);
      expect(okSub.isOk, isTrue);
      expect(utf8.decode(okSub.valueOrNull!), contains('Hello SMB'));

      final tooBig = await adapter.readFileBytes('/ep1.mp4', maxBytes: 128);
      expect(tooBig.errorOrNull?.code, EchoErrorCode.invalidInput);
    });
  });

  group('CompositeSmbTransport routing & fallback', () {
    const endpoint = SmbEndpoint(
      host: '127.0.0.1',
      port: 445,
      share: 'EchoTest',
    );

    test('anonymous connection uses pure-Dart primary and never routes to Windows UNC', () async {
      final calls = <String>[];
      final primary = _RecordingSmbTransport(
        label: 'primary',
        calls: calls,
        probeResult: const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.authFailed, message: 'Access is denied'),
        ),
      );
      final unc = _RecordingSmbTransport(
        label: 'unc',
        calls: calls,
        probeResult: const Ok<void, EchoError>(null),
      );
      final composite = CompositeSmbTransport(
        primary: primary,
        windowsUncFallback: unc,
        enableWindowsUnc: true,
      );

      for (final creds in <VfsCredentials?>[
        null,
        const VfsCredentials(username: '', password: ''),
      ]) {
        calls.clear();
        final res = await composite.probe(endpoint, credentials: creds);
        expect(res.isErr, isTrue);
        expect(res.errorOrNull?.code, EchoErrorCode.authFailed);
        expect(calls, <String>['primary:probe']);
      }
    });

    test('anonymous connection does not fall back to Windows UNC on transport error', () async {
      final calls = <String>[];
      final primary = _RecordingSmbTransport(
        label: 'primary',
        calls: calls,
        probeResult: const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.networkError, message: 'smb2.1 rejected'),
        ),
      );
      final unc = _RecordingSmbTransport(
        label: 'unc',
        calls: calls,
        probeResult: const Ok<void, EchoError>(null),
      );
      final composite = CompositeSmbTransport(
        primary: primary,
        windowsUncFallback: unc,
        enableWindowsUnc: true,
      );

      final res = await composite.probe(endpoint);
      expect(res.isErr, isTrue);
      expect(res.errorOrNull?.code, EchoErrorCode.networkError);
      expect(calls, <String>['primary:probe']);
    });

    test('authenticated connection falls back from primary networkError to UNC', () async {
      final calls = <String>[];
      final primary = _RecordingSmbTransport(
        label: 'primary',
        calls: calls,
        probeResult: const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.networkError, message: 'smb2.1 rejected'),
        ),
      );
      final unc = _RecordingSmbTransport(
        label: 'unc',
        calls: calls,
        probeResult: const Ok<void, EchoError>(null),
      );
      final composite = CompositeSmbTransport(
        primary: primary,
        windowsUncFallback: unc,
        enableWindowsUnc: true,
      );

      final res = await composite.probe(
        endpoint,
        credentials: const VfsCredentials(username: 'user', password: 'pw'),
      );
      expect(res.isOk, isTrue);
      expect(calls, <String>['primary:probe', 'unc:probe']);
    });

    test('authenticated authFailed and cancelled errors do not trigger fallback', () async {
      for (final code in <EchoErrorCode>[
        EchoErrorCode.authFailed,
        EchoErrorCode.cancelled,
      ]) {
        final calls = <String>[];
        final primary = _RecordingSmbTransport(
          label: 'primary',
          calls: calls,
          probeResult: Err<void, EchoError>(
            EchoError(code: code, message: 'stop'),
          ),
        );
        final unc = _RecordingSmbTransport(
          label: 'unc',
          calls: calls,
          probeResult: const Ok<void, EchoError>(null),
        );
        final composite = CompositeSmbTransport(
          primary: primary,
          windowsUncFallback: unc,
          enableWindowsUnc: true,
        );

        final res = await composite.probe(
          endpoint,
          credentials: const VfsCredentials(username: 'user', password: 'pw'),
        );
        expect(res.errorOrNull?.code, code);
        expect(calls, <String>['primary:probe']);
      }
    });
  });
}

final class _RecordingSmbTransport implements SmbTransport {
  const _RecordingSmbTransport({
    required this.label,
    required this.calls,
    required this.probeResult,
  });

  final String label;
  final List<String> calls;
  final Result<void, EchoError> probeResult;

  @override
  Future<Result<void, EchoError>> probe(
    SmbEndpoint endpoint, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    calls.add('$label:probe');
    return probeResult;
  }

  @override
  Future<Result<List<VfsEntry>, EchoError>> list(
    SmbEndpoint endpoint,
    String dirPath, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    calls.add('$label:list');
    return const Ok<List<VfsEntry>, EchoError>(<VfsEntry>[]);
  }

  @override
  Future<Result<VfsByteSlice, EchoError>> readRange(
    SmbEndpoint endpoint,
    String remotePath, {
    required int offset,
    required int length,
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    calls.add('$label:readRange');
    return Ok<VfsByteSlice, EchoError>(
      VfsByteSlice(offset: offset, bytes: Uint8List(0), totalSize: 0),
    );
  }

  @override
  Future<Result<Uint8List, EchoError>> readFile(
    SmbEndpoint endpoint,
    String remotePath, {
    required int maxBytes,
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    calls.add('$label:readFile');
    return Ok<Uint8List, EchoError>(Uint8List(0));
  }
}
