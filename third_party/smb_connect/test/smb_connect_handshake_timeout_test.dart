import 'dart:async';

import 'package:smb_connect/smb_connect.dart';
import 'package:test/test.dart';

void main() {
  group('SmbConnect.runHandshakePhases', () {
    test(
      'slow session setup exceeding connectTimeout succeeds within sessionSetupTimeout',
      () async {
        var closed = 0;
        final result = await SmbConnect.runHandshakePhases<String>(
          host: '127.0.0.1',
          connectTimeout: const Duration(milliseconds: 60),
          sessionSetupTimeout: const Duration(milliseconds: 300),
          ensureConnected: () async {
            await Future<void>.delayed(const Duration(milliseconds: 15));
            return true;
          },
          setupSession: () async {
            // Exceeds connectTimeout (60ms) but fits inside sessionSetupTimeout (300ms),
            // modeling heavy CPU/NTLMv2 signing setup completing after connect budget.
            await Future<void>.delayed(const Duration(milliseconds: 120));
            return 'authenticated';
          },
          closeOnFailure: () async {
            closed++;
          },
        );
        expect(result, 'authenticated');
        expect(closed, 0);
      },
    );

    test(
      'hung TCP/negotiate times out at connectTimeout and closes transport without waiting for sessionSetupTimeout',
      () async {
        var closed = 0;
        var setupCalled = false;
        final sw = Stopwatch()..start();
        Object? caught;
        try {
          await SmbConnect.runHandshakePhases<String>(
            host: '127.0.0.1',
            connectTimeout: const Duration(milliseconds: 70),
            sessionSetupTimeout: const Duration(milliseconds: 500),
            ensureConnected: () => Completer<bool>().future,
            setupSession: () async {
              setupCalled = true;
              return 'should_not_run';
            },
            closeOnFailure: () async {
              closed++;
            },
          );
        } catch (e) {
          caught = e;
        }
        sw.stop();
        expect(caught, isA<TimeoutException>());
        expect(caught.toString(), contains('connect/negotiate'));
        expect(setupCalled, isFalse);
        expect(closed, 1);
        expect(sw.elapsedMilliseconds, lessThan(350));
      },
    );

    test(
      'hung session setup/auth times out at sessionSetupTimeout and closes transport',
      () async {
        var closed = 0;
        final sw = Stopwatch()..start();
        Object? caught;
        try {
          await SmbConnect.runHandshakePhases<String>(
            host: '127.0.0.1',
            connectTimeout: const Duration(milliseconds: 80),
            sessionSetupTimeout: const Duration(milliseconds: 120),
            ensureConnected: () async => true,
            setupSession: () => Completer<String>().future,
            closeOnFailure: () async {
              closed++;
            },
          );
        } catch (e) {
          caught = e;
        }
        sw.stop();
        expect(caught, isA<TimeoutException>());
        expect(caught.toString(), contains('session setup/auth'));
        expect(closed, 1);
        expect(sw.elapsedMilliseconds, lessThan(500));
      },
    );

    test(
      'ensureConnected returning false fails immediately and closes transport',
      () async {
        var closed = 0;
        Object? caught;
        try {
          await SmbConnect.runHandshakePhases<String>(
            host: '127.0.0.1',
            connectTimeout: const Duration(milliseconds: 100),
            sessionSetupTimeout: const Duration(milliseconds: 100),
            ensureConnected: () async => false,
            setupSession: () async => 'should_not_run',
            closeOnFailure: () async {
              closed++;
            },
          );
        } catch (e) {
          caught = e;
        }
        expect(caught, isNotNull);
        expect(caught, isNot(isA<TimeoutException>()));
        expect(caught.toString(), contains("Can't connect to 127.0.0.1"));
        expect(closed, 1);
      },
    );

    test(
      'auth error during session setup propagates immediately and closes transport',
      () async {
        var closed = 0;
        Object? caught;
        try {
          await SmbConnect.runHandshakePhases<String>(
            host: '127.0.0.1',
            connectTimeout: const Duration(milliseconds: 100),
            sessionSetupTimeout: const Duration(milliseconds: 300),
            ensureConnected: () async => true,
            setupSession: () async => throw StateError('STATUS_LOGON_FAILURE'),
            closeOnFailure: () async {
              closed++;
            },
          );
        } catch (e) {
          caught = e;
        }
        expect(caught.toString(), contains('STATUS_LOGON_FAILURE'));
        expect(closed, 1);
      },
    );
  });
}
