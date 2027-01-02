import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:smb_connect/src/connect/impl/base_configuration.dart';
import 'package:smb_connect/src/connect/impl/smb2/create/smb2_close_request.dart';
import 'package:smb_connect/src/connect/impl/smb2/create/smb2_close_response.dart';
import 'package:smb_connect/src/connect/smb_transport.dart';
import 'package:smb_connect/src/connect/smb_util.dart';
import 'package:smb_connect/src/exceptions.dart';
import 'package:smb_connect/src/smb/authentication_type.dart';
import 'package:smb_connect/src/smb/ntlm_password_authenticator.dart';
import 'package:smb_connect/src/utils/socket/socket_reader.dart';
import 'package:smb_connect/src/utils/socket/socket_writer.dart';
import 'package:test/test.dart';

BaseConfiguration _testConfig() => BaseConfiguration(
      credentials: NtlmPasswordAuthenticator(
        type: AuthenticationType.USER,
        domain: '',
        username: 'u',
        password: 'p',
      ),
      username: 'u',
      password: 'p',
      domain: '',
      bufferCacheSize: 0x1FFF,
    );

/// Minimal framed SMB2_NEGOTIATE reply (dialect 0x0210) on raw loopback socket.
Uint8List _smb2NegoUpgradeOrFinal({
  required int messageId,
  required int dialect,
}) {
  final body = Uint8List(64 + 64 + 8);
  body[0] = 0xFE;
  body[1] = 0x53;
  body[2] = 0x4D;
  body[3] = 0x42;
  SMBUtil.writeInt2(64, body, 4);
  SMBUtil.writeInt2(1, body, 6);
  SMBUtil.writeInt4(0, body, 8);
  SMBUtil.writeInt2(0, body, 12); // NEGOTIATE
  SMBUtil.writeInt2(64, body, 14);
  SMBUtil.writeInt4(1, body, 16); // SERVER_TO_REDIR
  SMBUtil.writeInt8(messageId, body, 24);
  SMBUtil.writeInt2(65, body, 64);
  SMBUtil.writeInt2(1, body, 66); // SIGNING_ENABLED
  SMBUtil.writeInt2(dialect, body, 68);
  SMBUtil.writeInt4(65536, body, 92);
  SMBUtil.writeInt4(65536, body, 96);
  SMBUtil.writeInt4(65536, body, 100);
  SMBUtil.writeInt2(128, body, 120); // secOff
  SMBUtil.writeInt2(0, body, 122); // secLen
  final framed = Uint8List(4 + body.length);
  framed[1] = (body.length >> 16) & 0xFF;
  framed[2] = (body.length >> 8) & 0xFF;
  framed[3] = body.length & 0xFF;
  framed.setRange(4, framed.length, body);
  return framed;
}

/// Minimal framed SMB2_CLOSE OK response for a given messageId.
Uint8List _smb2CloseOkFrame(int messageId) {
  final body = Uint8List(64 + 60);
  body[0] = 0xFE;
  body[1] = 0x53;
  body[2] = 0x4D;
  body[3] = 0x42;
  SMBUtil.writeInt2(64, body, 4);
  SMBUtil.writeInt2(1, body, 6);
  SMBUtil.writeInt4(0, body, 8);
  SMBUtil.writeInt2(6, body, 12); // CLOSE
  SMBUtil.writeInt2(16, body, 14);
  SMBUtil.writeInt4(1, body, 16); // SERVER_TO_REDIR
  SMBUtil.writeInt8(messageId, body, 24);
  SMBUtil.writeInt2(60, body, 64); // StructureSize
  final framed = Uint8List(4 + body.length);
  framed[1] = (body.length >> 16) & 0xFF;
  framed[2] = (body.length >> 8) & 0xFF;
  framed[3] = body.length & 0xFF;
  framed.setRange(4, framed.length, body);
  return framed;
}

/// Minimal raw TCP SMB2 responder for testing SmbTransport socket edge cases.
Future<({ServerSocket server, List<Socket> peers})> _startRawSmb2Stub({
  required void Function(Socket peer, Uint8List frame, int command, int mid)
      onPostNegotiateFrame,
}) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final peers = <Socket>[];
  server.listen((Socket peer) {
    peers.add(peer);
    final rx = BytesBuilder(copy: false);
    peer.listen(
      (Uint8List chunk) {
        rx.add(chunk);
        while (true) {
          final buf = rx.toBytes();
          if (buf.length < 4) return;
          final len =
              ((buf[1] & 0xFF) << 16) | ((buf[2] & 0xFF) << 8) | (buf[3] & 0xFF);
          if (buf.length < 4 + len) return;
          final frame = Uint8List.sublistView(buf, 4, 4 + len);
          final rem = Uint8List.sublistView(buf, 4 + len);
          rx.clear();
          if (rem.isNotEmpty) rx.add(rem);

          if (frame.length >= 4 && frame[0] == 0xFF && frame[1] == 0x53) {
            peer.add(_smb2NegoUpgradeOrFinal(messageId: 0, dialect: 0x02FF));
            continue;
          }
          if (frame.length >= 64 && frame[0] == 0xFE && frame[1] == 0x53) {
            final cmd = SMBUtil.readInt2(frame, 12);
            final mid = SMBUtil.readInt8(frame, 24);
            if (cmd == 0) {
              peer.add(_smb2NegoUpgradeOrFinal(messageId: mid, dialect: 0x0210));
              continue;
            }
            onPostNegotiateFrame(peer, frame, cmd, mid);
          }
        }
      },
      onError: (_) {},
      cancelOnError: true,
    );
  });
  return (server: server, peers: peers);
}

void main() {
  group('SocketWriter / SocketReader2 disconnect fail-fast', () {
    test(
      'SocketWriter.write throws synchronously on a closed socket without leaking an unhandled async zone error',
      () async {
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);
        final accepted = server.first;
        final client =
            await Socket.connect(InternetAddress.loopbackIPv4, server.port);
        final peer = await accepted;
        addTearDown(() {
          peer.destroy();
          client.destroy();
        });

        final writer = SocketWriter(client);
        await client.close();

        final zoneErrors = <Object>[];
        Object? syncError;
        await runZonedGuarded(
          () async {
            try {
              writer.write(Uint8List.fromList(<int>[1, 2, 3, 4]), 0, 4);
            } catch (e) {
              syncError = e;
            }
            await Future<void>.delayed(const Duration(milliseconds: 20));
          },
          (error, _) => zoneErrors.add(error),
        );

        expect(syncError, isA<StateError>());
        expect(zoneErrors, isEmpty, reason: 'leaked zone errors: $zoneErrors');
      },
    );

    test(
      'SocketReader2 exits blocked read immediately on peer TCP reset with zero unhandled errors',
      () async {
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);
        final accepted = server.first;
        final client =
            await Socket.connect(InternetAddress.loopbackIPv4, server.port);
        final peer = await accepted;
        addTearDown(() {
          peer.destroy();
          client.destroy();
        });

        final reader = SocketReader2(client, () {});
        addTearDown(reader.close);

        final sw = Stopwatch()..start();
        final readFuture = reader.read(Uint8List(64), 0, 64);
        peer.destroy();

        await expectLater(readFuture, throwsA(anything));
        sw.stop();
        expect(
          sw.elapsedMilliseconds,
          lessThan(1000),
          reason: 'SocketReader2 stalled ${sw.elapsedMilliseconds}ms after reset',
        );
      },
    );
  });

  group('SmbTransport edge cases (timeout cleanup, early response, partial EOF, disconnect once, stale socket)', () {
    test(
      'timeout removes stale entry from responses map instead of leaking it',
      () async {
        // Server accepts negotiate, then silently drops post-negotiate requests.
        final stub = await _startRawSmb2Stub(
          onPostNegotiateFrame: (_, __, ___, ____) {},
        );
        addTearDown(() async {
          for (final p in stub.peers) {
            p.destroy();
          }
          await stub.server.close();
        });

        final config = _testConfig();
        final transport = SmbTransport(config, '127.0.0.1', stub.server.port);
        transport.waitResponseTimeout = const Duration(milliseconds: 60);
        addTearDown(transport.close);

        expect(await transport.ensureConnected(), isTrue);

        final req = Smb2CloseRequest(config, fileName: 'timeout.bin');
        await expectLater(
          transport.sendrecv<Smb2CloseResponse>(req),
          throwsA(isA<SmbException>()),
        );
        expect(
          transport.responses,
          isEmpty,
          reason: 'timed-out request leaked in responses map: ${transport.responses.keys}',
        );
      },
    );

    test(
      'partial/truncated packet EOF fails pending sendrecv cleanly without unhandled zone error or 3s stall',
      () async {
        final stub = await _startRawSmb2Stub(
          onPostNegotiateFrame: (peer, _, __, mid) {
            // Send a valid 4-byte NetBIOS header claiming 200 bytes + partial SMB2 header, then abruptly close!
            final truncated = Uint8List(4 + 40);
            truncated[0] = 0x00;
            truncated[1] = 0x00;
            truncated[2] = 0x00;
            truncated[3] = 200; // claims 200 bytes
            truncated[4] = 0xFE;
            truncated[5] = 0x53;
            truncated[6] = 0x4D;
            truncated[7] = 0x42;
            SMBUtil.writeInt2(64, truncated, 8);
            SMBUtil.writeInt2(6, truncated, 16); // CLOSE
            SMBUtil.writeInt8(mid, truncated, 28);
            peer.add(truncated);
            peer.destroy();
          },
        );
        addTearDown(() async {
          for (final p in stub.peers) {
            p.destroy();
          }
          await stub.server.close();
        });

        final config = _testConfig();
        final transport = SmbTransport(config, '127.0.0.1', stub.server.port);
        addTearDown(transport.close);
        expect(await transport.ensureConnected(), isTrue);

        final zoneErrors = <Object>[];
        Object? caught;
        final sw = Stopwatch()..start();
        await runZonedGuarded(
          () async {
            try {
              final req = Smb2CloseRequest(config, fileName: 'eof.bin');
              await transport.sendrecv<Smb2CloseResponse>(req);
            } catch (e) {
              caught = e;
            }
            await Future<void>.delayed(const Duration(milliseconds: 30));
          },
          (error, _) => zoneErrors.add(error),
        );
        sw.stop();

        expect(caught, isA<SmbIOException>());
        expect(zoneErrors, isEmpty, reason: 'leaked zone errors: $zoneErrors');
        expect(
          sw.elapsedMilliseconds,
          lessThan(1500),
          reason: 'partial-packet EOF stalled ${sw.elapsedMilliseconds}ms',
        );
        expect(transport.responses, isEmpty);
      },
    );

    test(
      'parallel pending sendrecv calls all fail fast on disconnect and onDisconnect fires at most once',
      () async {
        var disconnects = 0;
        final stub = await _startRawSmb2Stub(
          onPostNegotiateFrame: (peer, _, __, ___) {
            // Destroy peer on the first post-negotiate request.
            peer.destroy();
          },
        );
        addTearDown(() async {
          for (final p in stub.peers) {
            p.destroy();
          }
          await stub.server.close();
        });

        final config = _testConfig();
        final transport = SmbTransport(config, '127.0.0.1', stub.server.port);
        transport.onDisconnect = (_) => disconnects++;
        addTearDown(transport.close);
        expect(await transport.ensureConnected(), isTrue);

        final sw = Stopwatch()..start();
        final results = await Future.wait(
          List<Future<Object?>>.generate(4, (i) async {
            try {
              await transport.sendrecv<Smb2CloseResponse>(
                Smb2CloseRequest(config, fileName: 'p$i.bin'),
              );
              return null;
            } catch (e) {
              return e;
            }
          }),
        );
        sw.stop();

        for (final err in results) {
          expect(err, isA<SmbIOException>());
        }
        await transport.close();
        await transport.close();
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(disconnects, 1, reason: 'onDisconnect must fire exactly once');
        expect(transport.responses, isEmpty);
        expect(sw.elapsedMilliseconds, lessThan(1500));
      },
    );

    test(
      'immediate loopback response arriving during flush succeeds on first attempt without early-response drop',
      () async {
        var receivedRequests = 0;
        final stub = await _startRawSmb2Stub(
          onPostNegotiateFrame: (peer, _, __, mid) {
            receivedRequests++;
            peer.add(_smb2CloseOkFrame(mid));
          },
        );
        addTearDown(() async {
          for (final p in stub.peers) {
            p.destroy();
          }
          await stub.server.close();
        });

        final config = _testConfig();
        final transport = SmbTransport(config, '127.0.0.1', stub.server.port);
        addTearDown(transport.close);
        expect(await transport.ensureConnected(), isTrue);

        for (var i = 0; i < 20; i++) {
          final resp = await transport.sendrecv<Smb2CloseResponse>(
            Smb2CloseRequest(config, fileName: 'fast_$i.bin'),
          );
          expect(resp.status, 0);
        }
        expect(
          receivedRequests,
          20,
          reason: 'must not drop early responses and trigger retries',
        );
        expect(transport.responses, isEmpty);
      },
    );

    test(
      'responses[mid] is registered BEFORE doSend executes so early replies during flush are never dropped',
      () async {
        final stub = await _startRawSmb2Stub(
          onPostNegotiateFrame: (peer, _, __, mid) {
            peer.add(_smb2CloseOkFrame(mid));
          },
        );
        addTearDown(() async {
          for (final p in stub.peers) {
            p.destroy();
          }
          await stub.server.close();
        });

        final config = _testConfig();
        final transport =
            _AssertingRegistrationSmbTransport(config, '127.0.0.1', stub.server.port);
        addTearDown(transport.close);
        expect(await transport.ensureConnected(), isTrue);

        final resp = await transport.sendrecv<Smb2CloseResponse>(
          Smb2CloseRequest(config, fileName: 'early_order.bin'),
        );
        expect(resp.status, 0);
        expect(transport.sawRegisteredBeforeDoSend, isTrue);
        expect(transport.responses, isEmpty);
      },
    );

    test(
      'old socket late disconnect callback cannot affect a newer reconnected socket generation',
      () async {
        var disconnects = 0;
        final stub = await _startRawSmb2Stub(
          onPostNegotiateFrame: (peer, _, __, mid) {
            peer.add(_smb2CloseOkFrame(mid));
          },
        );
        addTearDown(() async {
          for (final p in stub.peers) {
            p.destroy();
          }
          await stub.server.close();
        });

        final config = _testConfig();
        final transport = SmbTransport(config, '127.0.0.1', stub.server.port);
        transport.onDisconnect = (_) => disconnects++;
        addTearDown(transport.close);

        // Generation 1 connect -> disconnect.
        expect(await transport.ensureConnected(), isTrue);
        final gen1 = transport.currentConnectionGeneration;
        await transport.disconnect(true);
        expect(disconnects, 1);

        // Generation 2 reconnect.
        expect(await transport.ensureConnected(), isTrue);
        final gen2 = transport.currentConnectionGeneration;
        expect(gen2, greaterThan(gen1));
        expect(transport.isDisconnected, isFalse);

        // Replay stale generation-1 socket close callback: MUST be ignored!
        transport.handleSocketClosedForGeneration(gen1, 'late stale socket done');
        expect(transport.isDisconnected, isFalse);
        expect(disconnects, 1, reason: 'stale socket callback must not fire onDisconnect');

        // Active generation-2 connection continues serving requests cleanly.
        final resp = await transport.sendrecv<Smb2CloseResponse>(
          Smb2CloseRequest(config, fileName: 'gen2_alive.bin'),
        );
        expect(resp.status, 0);
      },
    );

    test(
      'P2 repro (Case A): disconnect during in-flight doSend/flush leaks zero unhandled zone errors when doSend later throws and still propagates error to caller',
      () async {
        final stub = await _startRawSmb2Stub(
          onPostNegotiateFrame: (_, __, ___, ____) {},
        );
        addTearDown(() async {
          for (final p in stub.peers) {
            p.destroy();
          }
          await stub.server.close();
        });

        final config = _testConfig();
        final transport =
            _GatedDoSendSmbTransport(config, '127.0.0.1', stub.server.port);
        addTearDown(transport.close);
        expect(await transport.ensureConnected(), isTrue);

        final zoneErrors = <Object>[];
        Object? callerError;
        await runZonedGuarded(
          () async {
            final enteredDoSend = Completer<void>();
            final releaseDoSend = Completer<void>();
            transport.onDoSend = () async {
              if (!enteredDoSend.isCompleted) enteredDoSend.complete();
              await releaseDoSend.future;
            };
            final pending = transport.sendrecv<Smb2CloseResponse>(
              Smb2CloseRequest(config, fileName: 'p2_case_a.bin'),
            );
            // Wait until sendrecv has registered responses[mid] and paused inside doSend().
            await enteredDoSend.future.timeout(const Duration(seconds: 2));

            // Trigger disconnect while doSend()/flush() is still suspended.
            transport.handleSocketClosedForGeneration(
              transport.currentConnectionGeneration,
              'disconnect during doSend flush',
            );
            // Yield event-loop turns so any unattached completer error surfaces in zoneErrors.
            await Future<void>.delayed(const Duration(milliseconds: 30));

            // Now let doSend() fail with a write/flush error.
            releaseDoSend.completeError(
              SmbIOException('flush failed after disconnect'),
            );
            try {
              await pending;
            } catch (e) {
              callerError = e;
            }
            await Future<void>.delayed(const Duration(milliseconds: 20));
          },
          (error, _) => zoneErrors.add(error),
        );

        expect(
          zoneErrors,
          isEmpty,
          reason:
              'completer error completed before doSend returned leaked to zone: $zoneErrors',
        );
        expect(callerError, isA<SmbIOException>());
        expect(transport.responses, isEmpty);
      },
    );

    test(
      'P2 repro (Case B): disconnect during in-flight doSend/flush leaks zero zone errors and does NOT swallow real error when doSend completes normally',
      () async {
        final stub = await _startRawSmb2Stub(
          onPostNegotiateFrame: (_, __, ___, ____) {},
        );
        addTearDown(() async {
          for (final p in stub.peers) {
            p.destroy();
          }
          await stub.server.close();
        });

        final config = _testConfig();
        final transport =
            _GatedDoSendSmbTransport(config, '127.0.0.1', stub.server.port);
        addTearDown(transport.close);
        expect(await transport.ensureConnected(), isTrue);

        final zoneErrors = <Object>[];
        Object? callerError;
        await runZonedGuarded(
          () async {
            final enteredDoSend = Completer<void>();
            final releaseDoSend = Completer<void>();
            transport.onDoSend = () async {
              if (!enteredDoSend.isCompleted) enteredDoSend.complete();
              await releaseDoSend.future;
            };
            final pending = transport.sendrecv<Smb2CloseResponse>(
              Smb2CloseRequest(config, fileName: 'p2_case_b.bin'),
            );
            await enteredDoSend.future.timeout(const Duration(seconds: 2));

            // Disconnect completes the registered completer with SmbIOException while doSend is paused.
            transport.handleSocketClosedForGeneration(
              transport.currentConnectionGeneration,
              'disconnect before doSend resolves',
            );
            await Future<void>.delayed(const Duration(milliseconds: 30));

            // doSend completes normally; pre-attached error listener MUST NOT swallow the SmbIOException!
            releaseDoSend.complete();
            try {
              await pending;
            } catch (e) {
              callerError = e;
            }
            await Future<void>.delayed(const Duration(milliseconds: 20));
          },
          (error, _) => zoneErrors.add(error),
        );

        expect(
          zoneErrors,
          isEmpty,
          reason:
              'completer error completed before doSend resolved leaked to zone: $zoneErrors',
        );
        expect(
          callerError,
          isA<SmbIOException>(),
          reason: 'pre-attached error handler must NOT swallow caller error',
        );
        expect(
          callerError.toString(),
          contains('disconnect before doSend resolves'),
        );
        expect(transport.responses, isEmpty);
      },
    );

    test(
      'timeout on attempt 1 cleans up responses[mid] and retries cleanly to succeed on attempt 2',
      () async {
        var attempts = 0;
        final stub = await _startRawSmb2Stub(
          onPostNegotiateFrame: (peer, _, __, mid) {
            attempts++;
            if (attempts >= 2) {
              peer.add(_smb2CloseOkFrame(mid));
            }
          },
        );
        addTearDown(() async {
          for (final p in stub.peers) {
            p.destroy();
          }
          await stub.server.close();
        });

        final config = _testConfig();
        final transport = SmbTransport(config, '127.0.0.1', stub.server.port);
        transport.waitResponseTimeout = const Duration(milliseconds: 80);
        addTearDown(transport.close);
        expect(await transport.ensureConnected(), isTrue);

        final resp = await transport.sendrecv<Smb2CloseResponse>(
          Smb2CloseRequest(config, fileName: 'retry_after_timeout.bin'),
        );
        expect(resp.status, 0);
        expect(attempts, 2);
        expect(transport.responses, isEmpty);
      },
    );
  });
}

class _AssertingRegistrationSmbTransport extends SmbTransport {
  _AssertingRegistrationSmbTransport(super.config, super.host, super.port);

  bool sawRegisteredBeforeDoSend = false;

  @override
  Future<void> doSend(request, [params]) async {
    sawRegisteredBeforeDoSend =
        request.getMid() != 0 && responses.containsKey(request.getMid());
    await super.doSend(request, params);
  }
}

class _GatedDoSendSmbTransport extends SmbTransport {
  _GatedDoSendSmbTransport(super.config, super.host, super.port);

  Future<void> Function()? onDoSend;

  @override
  Future<void> doSend(request, [params]) async {
    final hook = onDoSend;
    if (hook != null) {
      await hook();
    } else {
      await super.doSend(request, params);
    }
  }
}
