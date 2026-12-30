import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_sources/adapter_sources.dart';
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
          expect(config.credentials.isAnonymous(), isFalse);
          expect(config.credentials.isGuest(), isFalse);
          expect(config.credentials.getUserDomain(), '');
          expect(config.username, '');
          expect(config.password, '');
          expect(config.domain, '');
        }
      },
    );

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
      },
    );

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
      },
    );

    test(
      'guest username uses USER mode to avoid smb_connect GUEST null-domain crash',
      () {
        final config = SmbConnectTransport.buildConnectConfiguration(
          const VfsCredentials(username: 'Guest', password: ''),
        );
        expect(config.credentials.isAnonymous(), isFalse);
        expect(config.credentials.isGuest(), isFalse);
        expect(config.username, 'Guest');
      },
    );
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
      addTearDown(transport.dispose);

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
      addTearDown(transport.dispose);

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
      addTearDown(transport.dispose);

      final res = await transport.readFile(
        endpoint,
        '/big.srt',
        maxBytes: 1024,
      );

      expect(res.isErr, isTrue);
      expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
      expect(fakeConn.openCalls, 0);
    });

    test(
      'sequential readRange calls reuse pooled SMB session and open file handle',
      () async {
        final payload = Uint8List.fromList(
          List<int>.generate(25000, (i) => (i * 29 + 11) & 0xFF),
        );
        var connectCalls = 0;
        final fakeConn = _BufferedFakeSmbConnect(payload);
        final transport = SmbConnectTransport(
          connectOverride: (_, __) async {
            connectCalls++;
            return fakeConn;
          },
        );
        addTearDown(transport.dispose);

        final c1 = await transport.readRange(
          endpoint,
          '/episode.mkv',
          offset: 0,
          length: 8000,
        );
        final c2 = await transport.readRange(
          endpoint,
          '/episode.mkv',
          offset: 8000,
          length: 8000,
        );
        final c3 = await transport.readRange(
          endpoint,
          '/episode.mkv',
          offset: 16000,
          length: 10000,
        );

        expect(c1.isOk, isTrue);
        expect(c2.isOk, isTrue);
        expect(c3.isOk, isTrue);
        expect(c1.valueOrNull!.bytes, payload.sublist(0, 8000));
        expect(c2.valueOrNull!.bytes, payload.sublist(8000, 16000));
        expect(c3.valueOrNull!.bytes, payload.sublist(16000));
        expect(connectCalls, 1);
        expect(fakeConn.fileCalls, 1);
        expect(fakeConn.openCalls, 1);
      },
    );

    test(
      'non-sequential seek reuses warm SMB session while reopening file handle cleanly',
      () async {
        final payload = Uint8List.fromList(
          List<int>.generate(30000, (i) => (i * 13 + 5) & 0xFF),
        );
        var connectCalls = 0;
        final fakeConn = _BufferedFakeSmbConnect(payload);
        final transport = SmbConnectTransport(
          connectOverride: (_, __) async {
            connectCalls++;
            return fakeConn;
          },
        );
        addTearDown(transport.dispose);

        final first = await transport.readRange(
          endpoint,
          '/seek.mkv',
          offset: 0,
          length: 4096,
        );
        // Forward seek within 64 KiB window must reopen handle to avoid
        // smb_connect SmbRandomAccessFile forward-buffer cursor bug.
        final jumped = await transport.readRange(
          endpoint,
          '/seek.mkv',
          offset: 10000,
          length: 4096,
        );
        final backward = await transport.readRange(
          endpoint,
          '/seek.mkv',
          offset: 512,
          length: 2048,
        );

        expect(first.valueOrNull!.bytes, payload.sublist(0, 4096));
        expect(jumped.valueOrNull!.bytes, payload.sublist(10000, 14096));
        expect(backward.valueOrNull!.bytes, payload.sublist(512, 2560));
        expect(connectCalls, 1);
        expect(fakeConn.openCalls, 3);
      },
    );

    test(
      'stale pooled SMB session automatically reconnects once and recovers',
      () async {
        final payload = Uint8List.fromList(
          List<int>.generate(16000, (i) => (i * 7 + 1) & 0xFF),
        );
        var connectCalls = 0;
        final firstConn = _BufferedFakeSmbConnect(payload);
        final secondConn = _BufferedFakeSmbConnect(payload);
        final transport = SmbConnectTransport(
          connectOverride: (_, __) async {
            connectCalls++;
            return connectCalls == 1 ? firstConn : secondConn;
          },
        );
        addTearDown(transport.dispose);

        final ok1 = await transport.readRange(
          endpoint,
          '/drop.mkv',
          offset: 0,
          length: 4096,
        );
        expect(ok1.isOk, isTrue);

        // Simulate TCP/SMB server dropping the pooled connection.
        firstConn.failReadsWith = const SocketException('Connection reset');

        final ok2 = await transport.readRange(
          endpoint,
          '/drop.mkv',
          offset: 4096,
          length: 4096,
        );
        expect(ok2.isOk, isTrue);
        expect(ok2.valueOrNull!.bytes, payload.sublist(4096, 8192));
        expect(connectCalls, 2);
        expect(firstConn.closeCalls, 1);
      },
    );

    test(
      'distinct credentials never share a pooled SMB session',
      () async {
        final payload = Uint8List.fromList(List<int>.generate(4096, (i) => i & 0xFF));
        var connectCalls = 0;
        final transport = SmbConnectTransport(
          connectOverride: (_, __) async {
            connectCalls++;
            return _BufferedFakeSmbConnect(payload);
          },
        );
        addTearDown(transport.dispose);

        await transport.readRange(
          endpoint,
          '/a.mkv',
          offset: 0,
          length: 1024,
          credentials: const VfsCredentials(username: 'alice', password: 'p1'),
        );
        await transport.readRange(
          endpoint,
          '/a.mkv',
          offset: 0,
          length: 1024,
          credentials: const VfsCredentials(username: 'bob', password: 'p2'),
        );
        expect(connectCalls, 2);
      },
    );

    test(
      'idle pooled SMB session and open file handle are automatically closed after sessionIdleTimeout without any subsequent calls',
      () async {
        final payload = Uint8List.fromList(
          List<int>.generate(16000, (i) => i & 0xFF),
        );
        final fakeConn = _BufferedFakeSmbConnect(payload);
        final transport = SmbConnectTransport(
          sessionIdleTimeout: const Duration(milliseconds: 60),
          connectOverride: (_, __) async => fakeConn,
        );
        addTearDown(transport.dispose);

        final res = await transport.readRange(
          endpoint,
          '/idle.mkv',
          offset: 0,
          length: 4096,
        );
        expect(res.isOk, isTrue);
        expect(fakeConn.openCalls, 1);
        expect(fakeConn.rafCloseCalls, 0);
        expect(fakeConn.closeCalls, 0);
        expect(transport.pooledSessionCount, 1);
        expect(transport.hasScheduledIdleSweep, isTrue);

        // No further calls are made; idle timer must reclaim both openRaf & conn.
        await Future<void>.delayed(const Duration(milliseconds: 140));

        expect(fakeConn.rafCloseCalls, 1);
        expect(fakeConn.closeCalls, 1);
        expect(transport.pooledSessionCount, 0);
        expect(transport.hasScheduledIdleSweep, isFalse);
      },
    );

    test(
      'active and queued reads spanning longer than sessionIdleTimeout are never closed mid-flight, then reclaim once idle',
      () async {
        final payload = Uint8List.fromList(
          List<int>.generate(24000, (i) => (i * 5 + 3) & 0xFF),
        );
        final firstReadGate = Completer<void>();
        final firstReadStarted = Completer<void>();
        final fakeConn = _BufferedFakeSmbConnect(
          payload,
          onBeforeRead: (callIndex) async {
            if (callIndex == 1) {
              firstReadStarted.complete();
              await firstReadGate.future;
            }
          },
        );
        final transport = SmbConnectTransport(
          sessionIdleTimeout: const Duration(milliseconds: 50),
          connectOverride: (_, __) async => fakeConn,
        );
        addTearDown(transport.dispose);

        final fut1 = transport.readRange(
          endpoint,
          '/slow.mkv',
          offset: 0,
          length: 4096,
        );
        await firstReadStarted.future;

        // Queue a second sequential read behind the active read.
        final fut2 = transport.readRange(
          endpoint,
          '/slow.mkv',
          offset: 4096,
          length: 4096,
        );

        // Wait well past sessionIdleTimeout while call #1 is active & call #2 is queued.
        await Future<void>.delayed(const Duration(milliseconds: 110));
        expect(fakeConn.closeCalls, 0);
        expect(fakeConn.rafCloseCalls, 0);

        firstReadGate.complete();
        final res1 = await fut1;
        final res2 = await fut2;
        expect(res1.isOk, isTrue);
        expect(res2.isOk, isTrue);
        expect(res1.valueOrNull!.bytes, payload.sublist(0, 4096));
        expect(res2.valueOrNull!.bytes, payload.sublist(4096, 8192));
        expect(fakeConn.openCalls, 1);
        expect(fakeConn.closeCalls, 0);

        // Once both reads finish and remain idle past sessionIdleTimeout, close cleanly.
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(fakeConn.rafCloseCalls, 1);
        expect(fakeConn.closeCalls, 1);
        expect(transport.pooledSessionCount, 0);
        expect(transport.hasScheduledIdleSweep, isFalse);
      },
    );

    test(
      'evictEndpoint immediately closes matching idle host sessions, drains in-flight reads before closing, and preserves other hosts',
      () async {
        final payload = Uint8List.fromList(
          List<int>.generate(16000, (i) => (i * 3) & 0xFF),
        );
        const hostA = endpoint;
        const hostB = SmbEndpoint(
          host: '192.168.1.50',
          port: 445,
          share: 'Other',
          basePath: '/',
        );
        final readGateA = Completer<void>();
        final readStartedA = Completer<void>();
        final connA1 = _BufferedFakeSmbConnect(
          payload,
          onBeforeRead: (callIndex) async {
            if (callIndex == 2) {
              readStartedA.complete();
              await readGateA.future;
            }
          },
        );
        final connA2 = _BufferedFakeSmbConnect(payload);
        final connB = _BufferedFakeSmbConnect(payload);
        var aConnects = 0;

        final transport = SmbConnectTransport(
          sessionIdleTimeout: const Duration(seconds: 30),
          connectOverride: (ep, _) async {
            if (ep.host == hostB.host) return connB;
            aConnects++;
            return aConnects == 1 ? connA1 : connA2;
          },
        );
        addTearDown(transport.dispose);

        expect(
          (await transport.readRange(hostA, '/a.mkv', offset: 0, length: 4096))
              .isOk,
          isTrue,
        );
        expect(
          (await transport.readRange(hostB, '/b.mkv', offset: 0, length: 4096))
              .isOk,
          isTrue,
        );

        // Start a second read on hostA and evict hostA while it is in-flight.
        final inFlightA = transport.readRange(
          hostA,
          '/a.mkv',
          offset: 4096,
          length: 4096,
        );
        await readStartedA.future;

        final evictFuture = transport.evictEndpoint(
          host: hostA.host,
          port: hostA.port,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        // Must not yank connA1 while in-flight read is still running.
        expect(connA1.closeCalls, 0);
        expect(connB.closeCalls, 0);

        readGateA.complete();
        final inFlightRes = await inFlightA;
        await evictFuture;

        expect(inFlightRes.isOk, isTrue);
        expect(inFlightRes.valueOrNull!.bytes, payload.sublist(4096, 8192));
        expect(connA1.rafCloseCalls, 1);
        expect(connA1.closeCalls, 1);
        // Host B remains warm and untouched.
        expect(connB.closeCalls, 0);

        // Next read on hostA opens a fresh session (connA2).
        final afterEvict = await transport.readRange(
          hostA,
          '/a.mkv',
          offset: 0,
          length: 2048,
        );
        expect(afterEvict.isOk, isTrue);
        expect(aConnects, 2);
      },
    );

    test(
      'CompositeSmbTransport forwards dispose/evictEndpoint and rejects post-dispose reads without leaking connections or timers',
      () async {
        final payload = Uint8List.fromList(
          List<int>.generate(8192, (i) => i & 0xFF),
        );
        var connectCalls = 0;
        final fakeConn = _BufferedFakeSmbConnect(payload);
        final inner = SmbConnectTransport(
          sessionIdleTimeout: const Duration(seconds: 30),
          connectOverride: (_, __) async {
            connectCalls++;
            return fakeConn;
          },
        );
        final composite = CompositeSmbTransport(primary: inner);

        final ok = await composite.readRange(
          endpoint,
          '/c.mkv',
          offset: 0,
          length: 2048,
        );
        expect(ok.isOk, isTrue);
        expect(inner.pooledSessionCount, 1);

        await composite.dispose();
        expect(fakeConn.rafCloseCalls, 1);
        expect(fakeConn.closeCalls, 1);
        expect(inner.pooledSessionCount, 0);
        expect(inner.hasScheduledIdleSweep, isFalse);

        final afterDispose = await composite.readRange(
          endpoint,
          '/c.mkv',
          offset: 2048,
          length: 2048,
        );
        expect(afterDispose.isErr, isTrue);
        expect(afterDispose.errorOrNull!.code, EchoErrorCode.cancelled);
        expect(connectCalls, 1);
        expect(inner.hasScheduledIdleSweep, isFalse);
      },
    );

    test(
      'bounded pool eviction prefers idle sessions over active in-flight sessions',
      () async {
        final payload = Uint8List.fromList(
          List<int>.generate(8192, (i) => i & 0xFF),
        );
        const ep1 = SmbEndpoint(host: '10.0.0.1', port: 445, share: 'S', basePath: '/');
        const ep2 = SmbEndpoint(host: '10.0.0.2', port: 445, share: 'S', basePath: '/');
        const ep3 = SmbEndpoint(host: '10.0.0.3', port: 445, share: 'S', basePath: '/');

        final gate1 = Completer<void>();
        final started1 = Completer<void>();
        final conn1 = _BufferedFakeSmbConnect(
          payload,
          onBeforeRead: (n) async {
            if (n == 2) {
              started1.complete();
              await gate1.future;
            }
          },
        );
        final conn2 = _BufferedFakeSmbConnect(payload);
        final conn3 = _BufferedFakeSmbConnect(payload);

        final transport = SmbConnectTransport(
          maxPooledSessions: 2,
          sessionIdleTimeout: const Duration(seconds: 30),
          connectOverride: (ep, _) async {
            if (ep.host == ep1.host) return conn1;
            if (ep.host == ep2.host) return conn2;
            return conn3;
          },
        );
        addTearDown(transport.dispose);

        await transport.readRange(ep1, '/1.mkv', offset: 0, length: 2048);
        await transport.readRange(ep2, '/2.mkv', offset: 0, length: 2048);

        // Make ep1 (oldest in LRU) active while ep2 is idle.
        final active1 = transport.readRange(ep1, '/1.mkv', offset: 2048, length: 2048);
        await started1.future;

        // Bringing in ep3 exceeds maxPooledSessions=2 -> must evict idle ep2, not active ep1.
        final res3 = await transport.readRange(ep3, '/3.mkv', offset: 0, length: 2048);
        expect(res3.isOk, isTrue);
        expect(conn2.closeCalls, 1);
        expect(conn1.closeCalls, 0);

        gate1.complete();
        expect((await active1).isOk, isTrue);
      },
    );

    test(
      'hung SMB readInto hits ioTimeout, closes stale pooled session, reconnects once, and does not deadlock queue (#128/#263)',
      () async {
        final payload = Uint8List.fromList(
          List<int>.generate(16384, (i) => i & 0xFF),
        );
        var connects = 0;
        final conn1 = _BufferedFakeSmbConnect(
          payload,
          onBeforeRead: (n) async {
            if (n == 2) {
              // Simulate a half-open Wi-Fi SMB socket hanging indefinitely.
              await Completer<void>().future;
            }
          },
        );
        final conn2 = _BufferedFakeSmbConnect(payload);

        final transport = SmbConnectTransport(
          ioTimeout: const Duration(milliseconds: 120),
          sessionIdleTimeout: const Duration(seconds: 30),
          connectOverride: (_, __) async {
            connects++;
            return connects == 1 ? conn1 : conn2;
          },
        );
        addTearDown(transport.dispose);

        // Warm up conn1 with first read.
        final r1 = await transport.readRange(endpoint, '/ep.mkv', offset: 0, length: 4096);
        expect(r1.isOk, isTrue);
        expect(connects, 1);

        // Second read hangs on conn1 -> ioTimeout tears down conn1 and
        // transparently reconnects on conn2, completing successfully.
        final sw = Stopwatch()..start();
        final r2 = await transport.readRange(endpoint, '/ep.mkv', offset: 4096, length: 4096);
        sw.stop();
        expect(r2.isOk, isTrue);
        expect(r2.valueOrNull!.bytes, payload.sublist(4096, 8192));
        expect(connects, 2);
        expect(conn1.closeCalls, greaterThanOrEqualTo(1));
        expect(sw.elapsedMilliseconds, lessThan(2000));
      },
    );

    test(
      'persistent SMB read stall returns finite networkError without deadlocking subsequent reads (#128/#263)',
      () async {
        final payload = Uint8List.fromList(
          List<int>.generate(8192, (i) => i & 0xFF),
        );
        var connects = 0;
        final hungConn = _BufferedFakeSmbConnect(
          payload,
          onBeforeRead: (_) => Completer<void>().future,
        );
        final healthyConn = _BufferedFakeSmbConnect(payload);

        final transport = SmbConnectTransport(
          ioTimeout: const Duration(milliseconds: 100),
          sessionIdleTimeout: const Duration(seconds: 30),
          connectOverride: (_, __) async {
            connects++;
            return connects <= 1 ? hungConn : healthyConn;
          },
        );
        addTearDown(transport.dispose);

        final first = await transport.readRange(endpoint, '/stalled.mkv', offset: 0, length: 2048);
        expect(first.isErr, isTrue);
        expect(first.errorOrNull!.code, EchoErrorCode.networkError);
        expect(hungConn.closeCalls, greaterThanOrEqualTo(1));

        // Queue is unblocked and subsequent read recovers cleanly.
        final second = await transport.readRange(endpoint, '/stalled.mkv', offset: 0, length: 2048);
        expect(second.isOk, isTrue);
        expect(second.valueOrNull!.bytes, payload.sublist(0, 2048));
      },
    );

    test(
      'hung raf.close() and conn.close() are bounded by closeTimeout and do not stall reconnect (#128/#263)',
      () async {
        final payload = Uint8List.fromList(
          List<int>.generate(16384, (i) => i & 0xFF),
        );
        var connects = 0;
        final hungConn = _BufferedFakeSmbConnect(
          payload,
          hangClose: true,
          onBeforeRead: (n) async {
            if (n == 2) {
              await Completer<void>().future;
            }
          },
        );
        final freshConn = _BufferedFakeSmbConnect(payload);

        final transport = SmbConnectTransport(
          ioTimeout: const Duration(milliseconds: 100),
          closeTimeout: const Duration(milliseconds: 80),
          sessionIdleTimeout: const Duration(seconds: 30),
          connectOverride: (_, __) async {
            connects++;
            return connects == 1 ? hungConn : freshConn;
          },
        );
        addTearDown(transport.dispose);

        final r1 = await transport.readRange(endpoint, '/ep.mkv', offset: 0, length: 4096);
        expect(r1.isOk, isTrue);

        final sw = Stopwatch()..start();
        final r2 = await transport.readRange(endpoint, '/ep.mkv', offset: 4096, length: 4096);
        sw.stop();
        expect(r2.isOk, isTrue);
        expect(r2.valueOrNull!.bytes, payload.sublist(4096, 8192));
        expect(connects, 2);
        // Must skip hung raf.close() on TimeoutException and bound conn.close().
        expect(hungConn.rafCloseCalls, 0);
        expect(hungConn.closeCalls, 1);
        expect(sw.elapsedMilliseconds, lessThan(1500));
      },
    );

    test(
      'evictIdleSessions drops idle suspended sockets within closeTimeout without interrupting active reads (#128)',
      () async {
        final payload = Uint8List.fromList(
          List<int>.generate(8192, (i) => i & 0xFF),
        );
        const epIdle = SmbEndpoint(host: '10.0.0.10', port: 445, share: 'S', basePath: '/');
        const epActive = SmbEndpoint(host: '10.0.0.11', port: 445, share: 'S', basePath: '/');
        final activeStarted = Completer<void>();
        final activeGate = Completer<void>();
        var idleConnects = 0;
        final idleConn1 = _BufferedFakeSmbConnect(payload, hangClose: true);
        final idleConn2 = _BufferedFakeSmbConnect(payload);
        final activeConn = _BufferedFakeSmbConnect(
          payload,
          onBeforeRead: (n) async {
            if (n == 2) {
              activeStarted.complete();
              await activeGate.future;
            }
          },
        );

        final transport = SmbConnectTransport(
          closeTimeout: const Duration(milliseconds: 80),
          sessionIdleTimeout: const Duration(seconds: 30),
          connectOverride: (ep, _) async {
            if (ep.host == epIdle.host) {
              idleConnects++;
              return idleConnects == 1 ? idleConn1 : idleConn2;
            }
            return activeConn;
          },
        );
        addTearDown(transport.dispose);

        expect((await transport.readRange(epIdle, '/a.mkv', offset: 0, length: 2048)).isOk, isTrue);
        expect((await transport.readRange(epActive, '/b.mkv', offset: 0, length: 2048)).isOk, isTrue);

        final activeFuture = transport.readRange(epActive, '/b.mkv', offset: 2048, length: 2048);
        await activeStarted.future;

        final sw = Stopwatch()..start();
        await transport.evictIdleSessions();
        sw.stop();

        // Idle session evicted promptly (even with hung close), active session untouched.
        expect(idleConn1.closeCalls, 1);
        expect(activeConn.closeCalls, 0);
        expect(transport.pooledSessionCount, 1);
        expect(sw.elapsedMilliseconds, lessThan(1000));

        activeGate.complete();
        expect((await activeFuture).isOk, isTrue);

        // Next read on epIdle opens a fresh TCP connection immediately.
        expect((await transport.readRange(epIdle, '/a.mkv', offset: 0, length: 2048)).isOk, isTrue);
        expect(idleConnects, 2);
      },
    );

    test(
      '#263 concurrent interleaved sequential readers on same SMB file reuse 2-slot handle LRU without thrashing open()',
      () async {
        final payload = Uint8List.fromList(
          List<int>.generate(65536, (i) => (i * 37 + 13) & 0xFF),
        );
        final fakeConn = _BufferedFakeSmbConnect(payload);
        final transport = SmbConnectTransport(
          connectOverride: (_, __) async => fakeConn,
        );
        addTearDown(transport.dispose);

        // Simulate active player reading sequentially from offset 32768 while
        // auto-align extractor reads sequentially from offset 0.
        var alignOffset = 0;
        var playerOffset = 32768;
        const step = 4096;
        for (var i = 0; i < 6; i++) {
          final alignRes = await transport.readRange(
            endpoint,
            '/Shameless.S01E01.mkv',
            offset: alignOffset,
            length: step,
          );
          final playerRes = await transport.readRange(
            endpoint,
            '/Shameless.S01E01.mkv',
            offset: playerOffset,
            length: step,
          );
          expect(alignRes.isOk, isTrue);
          expect(playerRes.isOk, isTrue);
          expect(
            alignRes.valueOrNull!.bytes,
            payload.sublist(alignOffset, alignOffset + step),
          );
          expect(
            playerRes.valueOrNull!.bytes,
            payload.sublist(playerOffset, playerOffset + step),
          );
          alignOffset += step;
          playerOffset += step;
        }

        // Only 2 handles opened (one per reader), NOT 12!
        expect(fakeConn.openCalls, 2);
        expect(fakeConn.rafCloseCalls, 0);

        await transport.dispose();
        expect(fakeConn.rafCloseCalls, 2);
        expect(fakeConn.closeCalls, 1);
      },
    );
  });

  group('SmbConnectTransport handshake budget & error mapping (#228/#263)', () {
    const endpoint = SmbEndpoint(host: '127.0.0.1', port: 445, share: 'echo');

    test(
      'default handshake budgets keep TCP/negotiate bounded at 6s and give session setup 12s',
      () {
        final transport = SmbConnectTransport();
        expect(transport.connectTimeout, const Duration(seconds: 6));
        expect(transport.sessionSetupTimeout, const Duration(seconds: 12));
        expect(transport.handshakeTimeout, const Duration(seconds: 18));
      },
    );

    test(
      'slow authenticated handshake exceeding connectTimeout succeeds within handshakeTimeout',
      () async {
        final fakeConn = _BufferedFakeSmbConnect(Uint8List(0));
        final diags = <String>[];
        final transport = SmbConnectTransport(
          connectTimeout: const Duration(milliseconds: 60),
          sessionSetupTimeout: const Duration(milliseconds: 250),
          onDiagnostic: diags.add,
          connectOverride: (_, __) async {
            await Future<void>.delayed(const Duration(milliseconds: 120));
            return fakeConn;
          },
        );
        addTearDown(transport.dispose);

        final res = await transport.probe(
          endpoint,
          credentials: const VfsCredentials(username: 'echouser', password: 'secret'),
        );
        expect(res.isOk, isTrue, reason: res.errorOrNull?.message);
        expect(fakeConn.fileCalls, 1);
        expect(fakeConn.closeCalls, 1);
      },
    );

    test(
      'true handshake timeout returns honest TimeoutException message without hiding behind generic unreachable error',
      () async {
        final transport = SmbConnectTransport(
          connectTimeout: const Duration(milliseconds: 50),
          sessionSetupTimeout: const Duration(milliseconds: 80),
          connectOverride: (_, __) => Completer<SmbConnect>().future,
        );
        addTearDown(transport.dispose);

        final res = await transport.probe(endpoint);
        expect(res.isErr, isTrue);
        final err = res.errorOrNull!;
        expect(err.code, EchoErrorCode.networkError);
        expect(err.cause, 'TimeoutException');
        expect(err.message, contains('超时'));
      },
    );

    test(
      'session setup timeout message distinguishes auth handshake phase from TCP unreachable',
      () async {
        final transport = SmbConnectTransport(
          connectTimeout: const Duration(milliseconds: 50),
          sessionSetupTimeout: const Duration(milliseconds: 50),
          connectOverride: (_, __) async {
            throw TimeoutException(
              'SMB session setup/auth timed out after 50ms',
              const Duration(milliseconds: 50),
            );
          },
        );
        addTearDown(transport.dispose);

        final res = await transport.probe(
          endpoint,
          credentials: const VfsCredentials(username: 'echouser', password: 'secret'),
        );
        expect(res.isErr, isTrue);
        final err = res.errorOrNull!;
        expect(err.code, EchoErrorCode.networkError);
        expect(err.cause, 'TimeoutException');
        expect(err.message, contains('认证握手超时'));
        expect(err.message, isNot(contains('secret')));
        expect(err.message, isNot(contains('echouser')));
      },
    );

    test(
      'wrong credentials (STATUS_LOGON_FAILURE) immediately maps to authFailed and never masquerades as timeout',
      () async {
        final transport = SmbConnectTransport(
          connectTimeout: const Duration(milliseconds: 50),
          sessionSetupTimeout: const Duration(milliseconds: 300),
          connectOverride: (_, __) async {
            throw StateError('STATUS_LOGON_FAILURE');
          },
        );
        addTearDown(transport.dispose);

        final res = await transport.probe(
          endpoint,
          credentials: const VfsCredentials(username: 'echouser', password: 'wrong'),
        );
        expect(res.isErr, isTrue);
        expect(res.errorOrNull!.code, EchoErrorCode.authFailed);
      },
    );
  });
}

final class _BufferedFakeSmbConnect implements SmbConnect {
  _BufferedFakeSmbConnect(
    this._bytes, {
    this.onBeforeRead,
    this.hangClose = false,
  });

  final Uint8List _bytes;
  final Future<void> Function(int readCallIndex)? onBeforeRead;
  final bool hangClose;
  int fileCalls = 0;
  int openCalls = 0;
  int openReadCalls = 0;
  int readIntoCalls = 0;
  int rafCloseCalls = 0;
  int closeCalls = 0;
  Object? failReadsWith;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<SmbFile> file(String path) async {
    fileCalls++;
    return SmbFile(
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
  }

  @override
  Future<RandomAccessFile> open(
    SmbFile file, {
    FileMode mode = FileMode.read,
  }) async {
    openCalls++;
    return _InMemoryRandomAccessFile(
      _bytes,
      () => failReadsWith,
      onRead: () async {
        readIntoCalls++;
        final cb = onBeforeRead;
        if (cb != null) await cb(readIntoCalls);
      },
      onClose: () async {
        rafCloseCalls++;
        if (hangClose) {
          await Completer<void>().future;
        }
      },
    );
  }

  @override
  Future<void> close() async {
    closeCalls++;
    if (hangClose) {
      await Completer<void>().future;
    }
  }
}

final class _InMemoryRandomAccessFile implements RandomAccessFile {
  _InMemoryRandomAccessFile(
    this._bytes,
    this._readError, {
    this.onRead,
    this.onClose,
  });

  final Uint8List _bytes;
  final Object? Function() _readError;
  final Future<void> Function()? onRead;
  final Future<void> Function()? onClose;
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
    final cb = onRead;
    if (cb != null) await cb();
    final err = _readError();
    if (err != null) throw err;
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
  Future<void> close() async {
    final cb = onClose;
    if (cb != null) await cb();
  }
}
