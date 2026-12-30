import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

/// Host-side driver for executing prebuilt iOS Simulator `integration_test`
/// bundles via `flutter drive --use-application-binary=.../Runner.app` (Ref #313).
///
/// Why this driver subscribes directly to the VM Service `Stdout`/`Stderr`
/// WebSocket streams before calling `integrationDriver()`:
/// - In Flutter 3.50.3, `_IOSSimulatorLogReader.provideVmService()` is a no-op
///   (`packages/flutter_tools/lib/src/ios/simulators.dart`), so iOS Simulator
///   `flutter drive` drops Dart `print()` output (markers like
///   `ECHO_SIM_REC_START`, `ECHO_SIM_SHOT: ...`, `[IOS-E2E-*]`, `[E131DIAG]`).
/// - `VMServiceFlutterDriver.connect()` resumes the paused-at-start isolate, so
///   subscribing only after `connect()` could miss early startup `print()` calls.
/// - Opening a lightweight JSON-RPC WebSocket to `VM_SERVICE_URL` and awaiting
///   `streamListen` for `Stdout`/`Stderr` BEFORE `integrationDriver()` connects
///   captures every Dart `print()` line with zero race window, zero extra
///   dependencies, and mirrors each line to host stdout/stderr (plus optional
///   `ECHO_DRIVER_DEVICE_LOG_PATH` / `ECHO_DRIVER_LOG_STATS_PATH`).
class _VmServiceLogCapture {
  _VmServiceLogCapture({
    required this.vmServiceUrl,
    this.deviceLogPath,
    this.statsPath,
  });

  final String vmServiceUrl;
  final String? deviceLogPath;
  final String? statsPath;

  WebSocket? _socket;
  StreamSubscription<Object?>? _sub;
  final Map<int, Completer<void>> _pendingAcks = <int, Completer<void>>{};
  int _nextId = 1;
  bool _wsSubscribed = false;
  bool _closed = false;
  String? _error;
  String _stdoutRemainder = '';
  String _stderrRemainder = '';
  int _stdoutLines = 0;
  int _stderrLines = 0;
  File? _deviceLogFile;

  static _VmServiceLogCapture fromEnv() {
    final vmUrl = Platform.environment['VM_SERVICE_URL']?.trim() ?? '';
    final logPath = Platform.environment['ECHO_DRIVER_DEVICE_LOG_PATH']?.trim();
    final statsPath = Platform.environment['ECHO_DRIVER_LOG_STATS_PATH']?.trim();
    return _VmServiceLogCapture(
      vmServiceUrl: vmUrl,
      deviceLogPath: (logPath == null || logPath.isEmpty) ? null : logPath,
      statsPath: (statsPath == null || statsPath.isEmpty) ? null : statsPath,
    );
  }

  static Uri _toWebSocketUri(String rawUrl) {
    final parsed = Uri.parse(rawUrl);
    final scheme = switch (parsed.scheme) {
      'http' => 'ws',
      'https' => 'wss',
      'ws' || 'wss' => parsed.scheme,
      _ => throw FormatException('Unsupported VM_SERVICE_URL scheme: $rawUrl'),
    };
    final path = parsed.path.endsWith('/ws')
        ? parsed.path
        : parsed.path.endsWith('/')
            ? '${parsed.path}ws'
            : '${parsed.path}/ws';
    return parsed.replace(scheme: scheme, path: path, query: null, fragment: null);
  }

  Future<void> start() async {
    if (deviceLogPath != null) {
      final file = File(deviceLogPath!);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync('', flush: true);
      _deviceLogFile = file;
    }
    if (vmServiceUrl.isEmpty) {
      _error = 'VM_SERVICE_URL is empty';
      return;
    }
    try {
      final wsUri = _toWebSocketUri(vmServiceUrl);
      _socket = await WebSocket.connect(wsUri.toString())
          .timeout(const Duration(seconds: 10));
      _sub = _socket!.listen(
        _onMessage,
        onError: (Object err) {
          _error ??= 'ws_error: $err';
          _failPendingAcks(err);
        },
        onDone: () {
          _failPendingAcks(StateError('VM Service WebSocket closed'));
        },
      );
      await _streamListen('Stdout');
      await _streamListen('Stderr');
      _wsSubscribed = true;
    } on Object catch (err) {
      _error = 'ws_subscribe_failed: $err';
      await _sub?.cancel();
      _sub = null;
      await _socket?.close();
      _socket = null;
      stderr.writeln('[ECHO_DRIVER] WARNING: $_error');
    }
  }

  Future<void> _streamListen(String streamId) async {
    final id = _nextId++;
    final completer = Completer<void>();
    _pendingAcks[id] = completer;
    _socket!.add(
      jsonEncode(<String, Object?>{
        'jsonrpc': '2.0',
        'id': id,
        'method': 'streamListen',
        'params': <String, Object?>{'streamId': streamId},
      }),
    );
    await completer.future.timeout(const Duration(seconds: 10));
  }

  void _failPendingAcks(Object err) {
    for (final completer in _pendingAcks.values) {
      if (!completer.isCompleted) {
        completer.completeError(err);
      }
    }
    _pendingAcks.clear();
  }

  void _onMessage(Object? raw) {
    if (raw is! String) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return;
    }
    if (decoded is! Map<String, Object?>) return;

    final id = decoded['id'];
    if (id is int) {
      final completer = _pendingAcks.remove(id);
      if (completer != null && !completer.isCompleted) {
        final rpcError = decoded['error'];
        if (rpcError is Map<String, Object?> && rpcError['code'] != 103) {
          // 103 = Stream already subscribed (safe to treat as subscribed).
          completer.completeError(StateError('RPC error: $rpcError'));
        } else {
          completer.complete();
        }
      }
      return;
    }

    if (decoded['method'] != 'streamNotify') return;
    final params = decoded['params'];
    if (params is! Map<String, Object?>) return;
    final streamId = params['streamId'];
    final event = params['event'];
    if (event is! Map<String, Object?>) return;
    final b64 = event['bytes'];
    if (b64 is! String || b64.isEmpty) return;

    final chunk = utf8.decode(base64Decode(b64), allowMalformed: true);
    if (streamId == 'Stdout') {
      _handleChunk(chunk, isStderr: false);
    } else if (streamId == 'Stderr') {
      _handleChunk(chunk, isStderr: true);
    }
  }

  void _handleChunk(String chunk, {required bool isStderr}) {
    final normalized = chunk.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final combined =
        (isStderr ? _stderrRemainder : _stdoutRemainder) + normalized;
    final parts = combined.split('\n');
    final remainder = parts.removeLast();
    if (isStderr) {
      _stderrRemainder = remainder;
    } else {
      _stdoutRemainder = remainder;
    }
    for (final line in parts) {
      _emitLine(line, isStderr: isStderr);
    }
  }

  void _emitLine(String line, {required bool isStderr}) {
    if (isStderr) {
      _stderrLines += 1;
      stderr.writeln(line);
    } else {
      _stdoutLines += 1;
      stdout.writeln(line);
    }
    final logFile = _deviceLogFile;
    if (logFile != null) {
      logFile.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
    }
  }

  void _writeStats() {
    final target = statsPath;
    if (target == null) return;
    final file = File(target);
    file.parent.createSync(recursive: true);
    final payload = <String, Object?>{
      'vm_service_url_present': vmServiceUrl.isNotEmpty,
      'ws_subscribed': _wsSubscribed,
      'stdout_lines': _stdoutLines,
      'stderr_lines': _stderrLines,
      'error': _error,
    };
    file.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(payload)}\n',
      flush: true,
    );
  }

  Future<void> finish() async {
    if (_closed) return;
    _closed = true;
    // Allow a brief drain window for final trailing WriteEvents after requestData.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await _sub?.cancel();
    _sub = null;
    try {
      await _socket?.close();
    } on Object {
      // Ignore close race on exiting VM.
    }
    _socket = null;
    if (_stdoutRemainder.isNotEmpty) {
      _emitLine(_stdoutRemainder, isStderr: false);
      _stdoutRemainder = '';
    }
    if (_stderrRemainder.isNotEmpty) {
      _emitLine(_stderrRemainder, isStderr: true);
      _stderrRemainder = '';
    }
    _writeStats();
    try {
      await stdout.flush();
      await stderr.flush();
    } on Object {
      // Ignore broken pipe during shutdown.
    }
  }
}

Future<void> main() async {
  final capture = _VmServiceLogCapture.fromEnv();
  await capture.start();
  try {
    await integrationDriver(
      writeResponseOnFailure: true,
      responseDataCallback: (Map<String, dynamic>? data) async {
        // Flush captured device stdout/stderr and stats BEFORE integrationDriver
        // invokes exit(0|1).
        await capture.finish();
        await writeResponseData(data);
      },
    );
  } finally {
    await capture.finish();
  }
}
