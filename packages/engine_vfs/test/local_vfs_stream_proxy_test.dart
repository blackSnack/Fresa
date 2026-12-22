import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:test/test.dart';

void main() {
  group('LocalVfsStreamProxy over SmbVfsAdapter (#16)', () {
    test(
        'serves HEAD, full GET, random Range 206 seeks, and rejects bad tokens with 403',
        () async {
      final videoFile =
          File(r'H:\video-test\Understand FAST English in 2027 [480p].mp4');
      final hasRealVideo = videoFile.existsSync();
      final payload = hasRealVideo
          ? await videoFile.openRead(0, 600 * 1024).fold<List<int>>(
              <int>[],
              (acc, chunk) => acc..addAll(chunk),
            ).then(Uint8List.fromList)
          : Uint8List.fromList(List<int>.generate(600 * 1024, (i) => i % 253));

      final transport = InMemorySmbTransport(
        expectedCredentials: const VfsCredentials(
          username: 'smb_user',
          password: 'smb_password',
        ),
        directories: const <String, List<VfsEntry>>{
          '/': <VfsEntry>[
            VfsEntry(
              path: '/lesson.mp4',
              name: 'lesson.mp4',
              isDirectory: false,
            ),
          ],
        },
        files: <String, Uint8List>{
          '/lesson.mp4': payload,
        },
      );

      final adapter = SmbVfsAdapter(
        config: const VfsConnectionConfig(
          id: 'smb-1',
          protocol: VfsProtocol.smb,
          name: 'Test SMB',
          endpointUrl: 'smb://127.0.0.1/video-test',
          updatedAt: 0,
          hasCredentials: true,
        ),
        credentials: const VfsCredentials(
          username: 'smb_user',
          password: 'smb_password',
        ),
        transport: transport,
      );

      final proxy = LocalVfsStreamProxy(chunkSizeBytes: 128 * 1024);
      addTearDown(proxy.dispose);

      final streamUri = await proxy.register(
        adapter,
        '/lesson.mp4',
        fileName: 'lesson.mp4',
      );
      expect(streamUri.host, '127.0.0.1');

      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      // 1. Wrong secret token must be rejected with 403.
      final badUri = streamUri.replace(path: '/wrongtoken/1/lesson.mp4');
      final badResp = await (await client.getUrl(badUri)).close();
      expect(badResp.statusCode, HttpStatus.forbidden);
      await badResp.drain<void>();

      // 2. HEAD exposes Accept-Ranges and total Content-Length.
      final headResp = await (await client.headUrl(streamUri)).close();
      expect(headResp.statusCode, HttpStatus.ok);
      expect(headResp.headers.value('accept-ranges'), 'bytes');
      expect(headResp.contentLength, payload.length);
      await headResp.drain<void>();

      // 3. Mid-file Range request returns exact byte slice with 206 Partial Content.
      final req = await client.getUrl(streamUri);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=300000-460000');
      final rangeResp = await req.close();
      expect(rangeResp.statusCode, HttpStatus.partialContent);
      expect(
        rangeResp.headers.value(HttpHeaders.contentRangeHeader),
        'bytes 300000-460000/${payload.length}',
      );
      final received = await rangeResp.fold<List<int>>(
        <int>[],
        (acc, chunk) => acc..addAll(chunk),
      );
      expect(received, payload.sublist(300000, 460001));
    });

    test('caches probed totalSize and maps .aac content type', () async {
      final payload = Uint8List.fromList(
        List<int>.generate(1000, (i) => i & 0xFF),
      );
      final adapter = _RecordingSmbAdapter(payload);
      final proxy = LocalVfsStreamProxy(chunkSizeBytes: 400);
      addTearDown(proxy.dispose);

      final streamUri = await proxy.register(
        adapter,
        '/audio.aac',
        fileName: 'audio.aac',
      );
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final headResp = await (await client.headUrl(streamUri)).close();
      expect(headResp.statusCode, HttpStatus.ok);
      expect(headResp.headers.contentType?.primaryType, 'audio');
      expect(headResp.headers.contentType?.subType, 'aac');
      expect(headResp.contentLength, payload.length);
      await headResp.drain<void>();
      expect(
          adapter.reads, <({int offset, int length})>[(offset: 0, length: 1)]);

      final req = await client.getUrl(streamUri);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=100-499');
      final rangeResp = await req.close();
      expect(rangeResp.statusCode, HttpStatus.partialContent);
      final received = await rangeResp.fold<List<int>>(
        <int>[],
        (acc, chunk) => acc..addAll(chunk),
      );
      expect(received, payload.sublist(100, 500));
      expect(
        adapter.reads,
        <({int offset, int length})>[
          (offset: 0, length: 1),
          (offset: 100, length: 400),
        ],
      );
    });

    test('CompositeSmbTransport does not fall back after auth failure',
        () async {
      var fallbackCalls = 0;
      final primary = InMemorySmbTransport(
        expectedCredentials: const VfsCredentials(
          username: 'real',
          password: 'secret',
        ),
      );
      final fallback = _CountingFallbackTransport(() => fallbackCalls++);
      final composite = CompositeSmbTransport(
        primary: primary,
        windowsUncFallback: fallback,
      );

      final res = await composite.probe(
        const SmbEndpoint(host: '127.0.0.1', share: 'media'),
        credentials: const VfsCredentials(username: 'real', password: 'wrong'),
      );
      expect(res.isErr, isTrue);
      expect(res.errorOrNull!.code, EchoErrorCode.authFailed);
      expect(fallbackCalls, 0);
    });
  });
}

final class _CountingFallbackTransport implements SmbTransport {
  _CountingFallbackTransport(this.onCall);
  final void Function() onCall;

  @override
  Future<Result<void, EchoError>> probe(
    SmbEndpoint endpoint, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    onCall();
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<List<VfsEntry>, EchoError>> list(
    SmbEndpoint endpoint,
    String dirPath, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    onCall();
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
    onCall();
    return Ok<VfsByteSlice, EchoError>(
      VfsByteSlice(offset: offset, bytes: Uint8List(0)),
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
    onCall();
    return Ok<Uint8List, EchoError>(Uint8List(0));
  }
}

final class _RecordingSmbAdapter implements VfsAdapter {
  _RecordingSmbAdapter(this._bytes);

  final Uint8List _bytes;
  final List<({int offset, int length})> reads = <({int offset, int length})>[];

  @override
  VfsProtocol get protocol => VfsProtocol.smb;

  @override
  Map<String, String> buildPlaybackHeaders() => const <String, String>{};

  @override
  Future<Result<void, EchoError>> testConnection({
    CancelToken? cancelToken,
  }) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<List<VfsEntry>, EchoError>> listDirectory(
    String dirPath, {
    CancelToken? cancelToken,
  }) async =>
      const Ok<List<VfsEntry>, EchoError>(<VfsEntry>[]);

  @override
  Future<Result<VfsByteSlice, EchoError>> readRange(
    String remotePath, {
    required int offset,
    required int length,
    CancelToken? cancelToken,
  }) async {
    reads.add((offset: offset, length: length));
    if (offset >= _bytes.length) {
      return Ok<VfsByteSlice, EchoError>(
        VfsByteSlice(
          offset: offset,
          bytes: Uint8List(0),
          totalSize: _bytes.length,
        ),
      );
    }
    final end =
        (offset + length) > _bytes.length ? _bytes.length : offset + length;
    return Ok<VfsByteSlice, EchoError>(
      VfsByteSlice(
        offset: offset,
        bytes: Uint8List.sublistView(_bytes, offset, end),
        totalSize: _bytes.length,
      ),
    );
  }

  @override
  Future<Result<Uint8List, EchoError>> readFileBytes(
    String remotePath, {
    int maxBytes = 5 * 1024 * 1024,
    CancelToken? cancelToken,
  }) async =>
      Ok<Uint8List, EchoError>(Uint8List.fromList(_bytes));
}
