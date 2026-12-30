import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_sources/adapter_sources.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:test/test.dart';

void main() {
  group('LocalVfsStreamProxy over SmbVfsAdapter', () {
    test(
      'serves HEAD, full GET, random Range 206 seeks, and rejects bad tokens with 403',
      () async {
        final payload =
            Uint8List.fromList(List<int>.generate(600 * 1024, (i) => i % 253));

        final transport = InMemorySmbTransport(
          expectedCredentials: const VfsCredentials(
            username: 'smb_user',
            password: 'smb_fake_password',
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
            password: 'smb_fake_password',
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

        final badUri = streamUri.replace(path: '/wrongtoken/1/lesson.mp4');
        final badResp = await (await client.getUrl(badUri)).close();
        expect(badResp.statusCode, HttpStatus.forbidden);
        await badResp.drain<void>();

        final headResp = await (await client.headUrl(streamUri)).close();
        expect(headResp.statusCode, HttpStatus.ok);
        expect(headResp.headers.value('accept-ranges'), 'bytes');
        expect(headResp.contentLength, payload.length);
        await headResp.drain<void>();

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
      },
    );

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
        adapter.reads,
        <({int offset, int length})>[(offset: 0, length: 1)],
      );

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

  group('LocalVfsStreamProxy lifecycle & recovery (#128)', () {
    test('clears failed bind attempt so register can retry after bind failure',
        () async {
      final payload = Uint8List.fromList(List<int>.generate(64, (i) => i));
      final adapter = _RecordingSmbAdapter(payload);
      var attempts = 0;
      final proxy = LocalVfsStreamProxy(
        bindServer: (address, port) async {
          attempts++;
          if (attempts == 1) {
            throw const SocketException('simulated bind failure');
          }
          return HttpServer.bind(address, port);
        },
      );
      addTearDown(proxy.dispose);

      await expectLater(
        () => proxy.register(adapter, '/retry.mp4', fileName: 'retry.mp4'),
        throwsA(isA<SocketException>()),
      );
      expect(proxy.isRunning, isFalse);

      final uri =
          await proxy.register(adapter, '/retry.mp4', fileName: 'retry.mp4');
      expect(attempts, 2);
      expect(proxy.isRunning, isTrue);

      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final resp = await (await client.headUrl(uri)).close();
      expect(resp.statusCode, HttpStatus.ok);
      expect(resp.contentLength, payload.length);
      await resp.drain<void>();
    });

    test('unregister removes only matching tokenized entry', () async {
      final payload = Uint8List.fromList(List<int>.generate(32, (i) => i));
      final adapter = _RecordingSmbAdapter(payload);
      final proxy = LocalVfsStreamProxy();
      addTearDown(proxy.dispose);

      final uri1 = await proxy.register(adapter, '/a.mp4', fileName: 'a.mp4');
      final uri2 = await proxy.register(adapter, '/b.mp4', fileName: 'b.mp4');
      expect(proxy.registeredCount, 2);

      final badUri1 = uri1.replace(path: '/wrongtoken/1/a.mp4');
      expect(proxy.unregister(badUri1), isFalse);
      expect(proxy.registeredCount, 2);

      expect(proxy.unregister(uri1), isTrue);
      expect(proxy.unregister(uri1), isFalse);
      expect(proxy.registeredCount, 1);

      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final resp1 = await (await client.headUrl(uri1)).close();
      expect(resp1.statusCode, HttpStatus.notFound);
      await resp1.drain<void>();

      final resp2 = await (await client.headUrl(uri2)).close();
      expect(resp2.statusCode, HttpStatus.ok);
      await resp2.drain<void>();
    });

    test('health endpoint requires valid token and skips adapter reads',
        () async {
      final payload = Uint8List.fromList(List<int>.generate(16, (i) => i));
      final adapter = _RecordingSmbAdapter(payload);
      final proxy = LocalVfsStreamProxy();
      addTearDown(proxy.dispose);

      final uri = await proxy.register(adapter, '/h.mp4', fileName: 'h.mp4');
      expect(await proxy.isHealthy(), isTrue);
      expect(adapter.reads, isEmpty);

      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final badHealth = await (await client.headUrl(
        uri.replace(path: '/badtoken/__health'),
      ))
          .close();
      expect(badHealth.statusCode, HttpStatus.forbidden);
      await badHealth.drain<void>();

      final extraSegHealth = await (await client.headUrl(
        uri.replace(path: '/${uri.pathSegments[0]}/__health/extra'),
      ))
          .close();
      expect(extraSegHealth.statusCode, HttpStatus.notFound);
      await extraSegHealth.drain<void>();
      expect(adapter.reads, isEmpty);
    });

    test('healthy rebind(force: false) is a no-op keeping existing URL',
        () async {
      final payload = Uint8List.fromList(List<int>.generate(16, (i) => i));
      final adapter = _RecordingSmbAdapter(payload);
      var bindCount = 0;
      final proxy = LocalVfsStreamProxy(
        bindServer: (address, port) async {
          bindCount++;
          return HttpServer.bind(address, port);
        },
      );
      addTearDown(proxy.dispose);

      final uri = await proxy.register(adapter, '/ok.mp4', fileName: 'ok.mp4');
      expect(bindCount, 1);
      expect(await proxy.rebind(), isFalse);
      expect(bindCount, 1);
      expect(proxy.resolveCurrentUri(uri), uri);
    });

    test(
        'emits onServerInvalidated on unexpected close, rebinds cleanly, and resolves new live URI',
        () async {
      final payload =
          Uint8List.fromList(List<int>.generate(4096, (i) => i % 251));
      final adapter = _RecordingSmbAdapter(payload);
      final boundServers = <HttpServer>[];
      final proxy = LocalVfsStreamProxy(
        chunkSizeBytes: 512,
        bindServer: (address, port) async {
          final server = await HttpServer.bind(address, port);
          boundServers.add(server);
          return server;
        },
      );
      addTearDown(proxy.dispose);

      var invalidations = 0;
      final invalidatedCompleter = Completer<void>();
      final sub = proxy.onServerInvalidated.listen((_) {
        invalidations++;
        if (!invalidatedCompleter.isCompleted) {
          invalidatedCompleter.complete();
        }
      });
      addTearDown(sub.cancel);

      final oldUri =
          await proxy.register(adapter, '/vod.mp4', fileName: 'vod.mp4');
      expect(boundServers, hasLength(1));

      // Simulate iOS reclaiming the loopback listening socket.
      await boundServers.first.close(force: true);
      await invalidatedCompleter.future.timeout(const Duration(seconds: 3));
      expect(invalidations, 1);
      expect(proxy.isRunning, isFalse);
      expect(await proxy.isHealthy(), isFalse);

      final rebound = await proxy.rebind();
      expect(rebound, isTrue);
      expect(boundServers, hasLength(2));
      expect(proxy.isRunning, isTrue);
      expect(await proxy.isHealthy(), isTrue);

      final newUri = proxy.resolveCurrentUri(oldUri);
      expect(newUri, isNotNull);
      expect(newUri!.pathSegments.first, isNot(oldUri.pathSegments.first));

      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final req = await client.getUrl(newUri);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=100-599');
      final resp = await req.close();
      expect(resp.statusCode, HttpStatus.partialContent);
      final bytes =
          await resp.fold<List<int>>(<int>[], (acc, c) => acc..addAll(c));
      expect(bytes, payload.sublist(100, 600));

      // Unregistering with the previous URI still cleans up the entry.
      expect(proxy.unregister(oldUri), isTrue);
      expect(proxy.registeredCount, 0);
    });

    test('concurrent rebind calls bind only one replacement server', () async {
      final payload = Uint8List.fromList(List<int>.generate(16, (i) => i));
      final adapter = _RecordingSmbAdapter(payload);
      final boundServers = <HttpServer>[];
      final proxy = LocalVfsStreamProxy(
        bindServer: (address, port) async {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          final server = await HttpServer.bind(address, port);
          boundServers.add(server);
          return server;
        },
      );
      addTearDown(proxy.dispose);

      await proxy.register(adapter, '/c.mp4', fileName: 'c.mp4');
      expect(boundServers, hasLength(1));

      await boundServers.first.close(force: true);
      final results = await Future.wait<bool>(<Future<bool>>[
        proxy.rebind(),
        proxy.rebind(),
      ]);
      expect(results, <bool>[true, false]);
      expect(boundServers, hasLength(2));
      expect(await proxy.isHealthy(), isTrue);
      expect(proxy.isRunning, isTrue);
    });

    test('dispose during in-flight bind closes late server without leaking',
        () async {
      final payload = Uint8List.fromList(List<int>.generate(16, (i) => i));
      final adapter = _RecordingSmbAdapter(payload);
      final allowBind = Completer<void>();
      HttpServer? lateServer;
      int? latePort;
      final proxy = LocalVfsStreamProxy(
        bindServer: (address, port) async {
          await allowBind.future;
          final server = await HttpServer.bind(address, port);
          latePort = server.port;
          lateServer = server;
          return server;
        },
      );

      final regFuture = proxy.register(adapter, '/late.mp4', fileName: 'late.mp4');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final disposeFuture = proxy.dispose();
      allowBind.complete();

      await expectLater(regFuture, throwsA(isA<StateError>()));
      await disposeFuture;
      expect(proxy.isRunning, isFalse);
      expect(lateServer, isNotNull);
      expect(latePort, isNotNull);

      final client = HttpClient()
        ..connectionTimeout = const Duration(milliseconds: 500);
      addTearDown(() => client.close(force: true));
      await expectLater(
        () => client.headUrl(Uri.parse('http://127.0.0.1:$latePort/')),
        throwsA(isA<SocketException>()),
      );
    });

    test('client abort mid-stream does not invalidate proxy server', () async {
      final payload =
          Uint8List.fromList(List<int>.generate(64 * 1024, (i) => i % 251));
      final adapter = _RecordingSmbAdapter(payload);
      final proxy = LocalVfsStreamProxy(chunkSizeBytes: 4 * 1024);
      addTearDown(proxy.dispose);

      var invalidations = 0;
      final sub = proxy.onServerInvalidated.listen((_) => invalidations++);
      addTearDown(sub.cancel);

      final uri =
          await proxy.register(adapter, '/big.mp4', fileName: 'big.mp4');
      final sock = await Socket.connect('127.0.0.1', uri.port);
      sock.write('GET ${uri.path} HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n');
      await sock.flush();
      sock.destroy();

      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(invalidations, 0);
      expect(proxy.isRunning, isTrue);
      expect(await proxy.isHealthy(), isTrue);
    });

    test('rebind returns false without binding a new server after dispose',
        () async {
      final payload = Uint8List.fromList(List<int>.generate(16, (i) => i));
      final adapter = _RecordingSmbAdapter(payload);
      var bindCount = 0;
      final proxy = LocalVfsStreamProxy(
        bindServer: (address, port) async {
          bindCount++;
          return HttpServer.bind(address, port);
        },
      );

      await proxy.register(adapter, '/d.mp4', fileName: 'd.mp4');
      expect(bindCount, 1);

      await proxy.dispose();
      expect(await proxy.rebind(force: true), isFalse);
      expect(bindCount, 1);
      expect(proxy.isRunning, isFalse);
    });

    test('server listen onError without onDone closes server and emits invalidation',
        () async {
      final payload = Uint8List.fromList(List<int>.generate(16, (i) => i));
      final adapter = _RecordingSmbAdapter(payload);
      final reqController = StreamController<HttpRequest>();
      addTearDown(reqController.close);
      final fakeServer = _ErrorInjectableHttpServer(reqController.stream);
      final proxy = LocalVfsStreamProxy(
        bindServer: (_, __) async => fakeServer,
      );
      addTearDown(proxy.dispose);

      final invalidated = Completer<void>();
      final sub = proxy.onServerInvalidated.listen((_) {
        if (!invalidated.isCompleted) invalidated.complete();
      });
      addTearDown(sub.cancel);

      await proxy.register(adapter, '/err.mp4', fileName: 'err.mp4');
      reqController.addError(const SocketException('simulated listener error'));
      await invalidated.future.timeout(const Duration(seconds: 2));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(fakeServer.closeCount, 1);
      expect(proxy.isRunning, isFalse);
    });

    test(
      'single-encodes complex SMB filenames and caps first GET chunk for fast TTFB (#128)',
      () async {
        final payload = Uint8List.fromList(
          List<int>.generate(200 * 1024, (i) => i & 0xFF),
        );
        final adapter = _RecordingSmbAdapter(payload);
        final proxy = LocalVfsStreamProxy(
          chunkSizeBytes: 128 * 1024,
          firstChunkMaxBytes: 32 * 1024,
        );
        addTearDown(proxy.dispose);

        const complexName =
            'Shameless.US.S01E01.2011.1080p.Blu-ray.x265 [DD5.1] 100%.mkv';
        final uri = await proxy.register(
          adapter,
          '/$complexName',
          fileName: complexName,
        );
        // Must NOT double-encode '%' into '%2520' / '%255B' / '%2525'.
        expect(uri.toString(), isNot(contains('%2520')));
        expect(uri.toString(), isNot(contains('%255B')));
        expect(uri.pathSegments.last, complexName);

        final client = HttpClient();
        addTearDown(() => client.close(force: true));
        final resp = await (await client.getUrl(uri)).close();
        expect(resp.statusCode, HttpStatus.ok);
        final body = await resp.fold<List<int>>(<int>[], (a, c) => a..addAll(c));
        expect(body, payload);
        // Reads: 1-byte size probe, 32 KiB first chunk, then 128 KiB + 40 KiB.
        expect(adapter.reads[0], (offset: 0, length: 1));
        expect(adapter.reads[1], (offset: 0, length: 32 * 1024));
        expect(adapter.reads[2], (offset: 32 * 1024, length: 128 * 1024));
      },
    );

    test(
      'returns truthful HTTP 502/403/404 when first GET chunk fails even after totalSize is cached (#128)',
      () async {
        final client = HttpClient();
        addTearDown(() => client.close(force: true));

        for (final tc in <({EchoErrorCode errCode, int expectedStatus})>[
          (errCode: EchoErrorCode.networkError, expectedStatus: HttpStatus.badGateway),
          (errCode: EchoErrorCode.authFailed, expectedStatus: HttpStatus.forbidden),
          (errCode: EchoErrorCode.notFound, expectedStatus: HttpStatus.notFound),
        ]) {
          final adapter = _FailingAfterProbeAdapter(
            totalSize: 4096,
            getFailure: EchoError(code: tc.errCode, message: 'upstream failed'),
          );
          final proxy = LocalVfsStreamProxy();
          addTearDown(proxy.dispose);

          final uri = await proxy.register(adapter, '/ep1.mkv', fileName: 'ep1.mkv');
          final head = await (await client.headUrl(uri)).close();
          expect(head.statusCode, HttpStatus.ok);
          await head.drain<void>();

          final getResp = await (await client.getUrl(uri)).close();
          expect(getResp.statusCode, tc.expectedStatus);
          await getResp.drain<void>();
        }
      },
    );

    test(
      'emits onServerRebound (not onServerInvalidated) on rebind and resolveOrRebindUri heals dead ports (#128/#263)',
      () async {
        final payload = Uint8List.fromList(List<int>.generate(1024, (i) => i & 0xFF));
        final adapter = _RecordingSmbAdapter(payload);
        final boundServers = <HttpServer>[];
        final proxy = LocalVfsStreamProxy(
          bindServer: (address, port) async {
            final server = await HttpServer.bind(address, port);
            boundServers.add(server);
            return server;
          },
        );
        addTearDown(proxy.dispose);

        var invalidatedCount = 0;
        var reboundCount = 0;
        final subInv = proxy.onServerInvalidated.listen((_) => invalidatedCount++);
        final subReb = proxy.onServerRebound.listen((_) => reboundCount++);
        addTearDown(() async {
          await subInv.cancel();
          await subReb.cancel();
        });

        final oldUri = await proxy.register(adapter, '/s01e01.mkv', fileName: 's01e01.mkv');
        expect(proxy.isRegisteredUri(oldUri), isTrue);

        // Forced rebind notifies onServerRebound without false invalidation.
        expect(await proxy.rebind(force: true), isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(reboundCount, 1);
        expect(invalidatedCount, 0);

        // Stale oldUri resolves transparently to the live rebound URI.
        final liveAfterRebind = await proxy.resolveOrRebindUri(oldUri);
        expect(liveAfterRebind, isNotNull);
        expect(liveAfterRebind!.port, boundServers.last.port);
        expect(liveAfterRebind.pathSegments.first, isNot(oldUri.pathSegments.first));

        // Kill the rebound listener -> resolveOrRebindUri auto-rebinds & heals.
        await boundServers.last.close(force: true);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final healedUri = await proxy.resolveOrRebindUri(oldUri);
        expect(healedUri, isNotNull);
        expect(healedUri!.port, boundServers.last.port);

        final client = HttpClient();
        addTearDown(() => client.close(force: true));
        final resp = await (await client.getUrl(healedUri)).close();
        expect(resp.statusCode, HttpStatus.ok);
        final body = await resp.fold<List<int>>(<int>[], (a, c) => a..addAll(c));
        expect(body, payload);

        // Repeat 10+ forced rebind rounds (exceeding maxRetainedTokens=8):
        // original round-0 URI must STILL resolve cleanly to the latest port.
        for (var round = 0; round < 10; round++) {
          expect(await proxy.rebind(force: true), isTrue);
        }
        final resolvedAfterMany = await proxy.resolveOrRebindUri(oldUri);
        expect(resolvedAfterMany, isNotNull);
        expect(resolvedAfterMany!.port, boundServers.last.port);
      },
    );

    test(
      'applies TCP backpressure via addStream and stops reading upstream promptly when HTTP client disconnects early (#263)',
      () async {
        // 64 MiB virtual file with 15ms read latency per chunk.
        const totalSize = 64 * 1024 * 1024;
        var readCalls = 0;
        final adapter = _VirtualSlowRangeAdapter(
          totalSize: totalSize,
          onRead: () => readCalls++,
        );
        final proxy = LocalVfsStreamProxy(
          chunkSizeBytes: 1024 * 1024,
          firstChunkMaxBytes: 64 * 1024,
        );
        addTearDown(proxy.dispose);

        final uri = await proxy.register(
          adapter,
          '/big_episode.mkv',
          fileName: 'big_episode.mkv',
          totalSize: totalSize,
        );

        final client = HttpClient();
        addTearDown(() => client.close(force: true));
        final req = await client.getUrl(uri);
        req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-');
        final resp = await req.close();
        expect(resp.statusCode, HttpStatus.partialContent);

        // Read only the first chunk, then immediately abort the HTTP socket
        // (matching libmpv probing an MKV header before seeking to EOF Cues).
        final sub = resp.listen((_) {});
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await sub.cancel();
        client.close(force: true);

        await Future<void>.delayed(const Duration(milliseconds: 250));
        final readsAfterClose = readCalls;
        await Future<void>.delayed(const Duration(milliseconds: 150));

        // Upstream reading MUST have halted (not pumping all 64 MiB).
        expect(readCalls, equals(readsAfterClose));
        expect(readsAfterClose, lessThan(8));
      },
    );
  });
}

final class _VirtualSlowRangeAdapter implements VfsAdapter {
  _VirtualSlowRangeAdapter({
    required this.totalSize,
    required this.onRead,
  });

  final int totalSize;
  final void Function() onRead;

  @override
  VfsProtocol get protocol => VfsProtocol.smb;

  @override
  Map<String, String> buildPlaybackHeaders() => const <String, String>{};

  @override
  Future<Result<void, EchoError>> testConnection({CancelToken? cancelToken}) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<List<VfsEntry>, EchoError>> listDirectory(
    String remotePath, {
    CancelToken? cancelToken,
  }) async =>
      const Ok<List<VfsEntry>, EchoError>(<VfsEntry>[]);

  @override
  Future<Result<Uint8List, EchoError>> readFileBytes(
    String remotePath, {
    int maxBytes = 10 * 1024 * 1024,
    CancelToken? cancelToken,
  }) async =>
      Ok<Uint8List, EchoError>(Uint8List(0));

  @override
  Future<Result<VfsByteSlice, EchoError>> readRange(
    String remotePath, {
    required int offset,
    required int length,
    CancelToken? cancelToken,
  }) async {
    onRead();
    await Future<void>.delayed(const Duration(milliseconds: 15));
    final toRead = (offset + length > totalSize) ? (totalSize - offset) : length;
    return Ok<VfsByteSlice, EchoError>(
      VfsByteSlice(
        offset: offset,
        bytes: Uint8List(toRead > 0 ? toRead : 0),
        totalSize: totalSize,
      ),
    );
  }
}

final class _FailingAfterProbeAdapter implements VfsAdapter {
  _FailingAfterProbeAdapter({
    required this.totalSize,
    required this.getFailure,
  });

  final int totalSize;
  final EchoError getFailure;

  @override
  VfsProtocol get protocol => VfsProtocol.smb;

  @override
  Map<String, String> buildPlaybackHeaders() => const <String, String>{};

  @override
  Future<Result<void, EchoError>> testConnection({CancelToken? cancelToken}) async =>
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
    if (offset == 0 && length == 1) {
      return Ok<VfsByteSlice, EchoError>(
        VfsByteSlice(offset: 0, bytes: Uint8List.fromList(<int>[1]), totalSize: totalSize),
      );
    }
    return Err<VfsByteSlice, EchoError>(getFailure);
  }

  @override
  Future<Result<Uint8List, EchoError>> readFileBytes(
    String remotePath, {
    int maxBytes = 5 * 1024 * 1024,
    CancelToken? cancelToken,
  }) async =>
      Err<Uint8List, EchoError>(getFailure);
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

final class _ErrorInjectableHttpServer extends Stream<HttpRequest>
    implements HttpServer {
  _ErrorInjectableHttpServer(this._requests);

  final Stream<HttpRequest> _requests;
  int closeCount = 0;

  @override
  int get port => 45678;

  @override
  InternetAddress get address => InternetAddress.loopbackIPv4;

  @override
  StreamSubscription<HttpRequest> listen(
    void Function(HttpRequest event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return _requests.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  Future<void> close({bool force = false}) async {
    closeCount++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected: ${invocation.memberName}');
}
