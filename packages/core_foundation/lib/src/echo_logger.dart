import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'result.dart';

/// Rolling, credential-redacting file logger with gzip export for diagnostics.
final class EchoLogger {
  EchoLogger({
    required this.logDirectory,
    this.maxFileBytes = 10 * 1024 * 1024,
    this.maxBackupFiles = 3,
  });

  final Directory logDirectory;
  final int maxFileBytes;
  final int maxBackupFiles;

  static const String _primaryFileName = 'echo.log';

  static final RegExp _bearerPattern = RegExp(
    r'\bBearer\s+[A-Za-z0-9._\-+/=]+',
    caseSensitive: false,
  );
  static final RegExp _keyValueSecretPattern = RegExp(
    r'\b(token|password|passwd|secret|api_?key|authorization)\s*[:=]\s*[^\s,;]+',
    caseSensitive: false,
  );
  static final RegExp _homePathPattern = RegExp(
    r'([A-Za-z]:\\Users\\[^\\\s]+|/Users/[^/\s]+|/home/[^/\s]+)',
  );

  Future<void> _pendingWrite = Future<void>.value();
  bool _disposed = false;

  /// Sanitizes sensitive tokens, passwords, and OS user profile paths.
  static String sanitize(String input) {
    var out = input.replaceAll(_bearerPattern, 'Bearer [REDACTED]');
    out = out.replaceAllMapped(
      _keyValueSecretPattern,
      (m) => '${m.group(1)}=[REDACTED]',
    );
    out = out.replaceAll(_homePathPattern, '[REDACTED_USER]');
    return out;
  }

  Future<void> info(String message) => _enqueue('INFO', message);
  Future<void> warn(String message) => _enqueue('WARN', message);
  Future<void> error(String message, [Object? cause]) =>
      _enqueue('ERROR', cause == null ? message : '$message | cause=$cause');

  Future<void> _enqueue(String level, String message) {
    if (_disposed) return Future<void>.value();
    final next = _pendingWrite.then((_) => _writeLine(level, message));
    _pendingWrite = next.catchError((_) {});
    return next;
  }

  Future<void> _writeLine(String level, String message) async {
    if (!await logDirectory.exists()) {
      await logDirectory.create(recursive: true);
    }
    final file = File(_join(logDirectory.path, _primaryFileName));
    final sanitized = sanitize(message);
    final line = '${DateTime.now().toUtc().toIso8601String()} [$level] $sanitized\n';
    final lineBytes = utf8.encode(line);

    if (await file.exists()) {
      final size = await file.length();
      if (size + lineBytes.length > maxFileBytes) {
        await _rotate();
      }
    }
    await file.writeAsBytes(lineBytes, mode: FileMode.append, flush: true);
  }

  Future<void> _rotate() async {
    for (var i = maxBackupFiles; i >= 1; i--) {
      final srcName = i == 1 ? _primaryFileName : '$_primaryFileName.${i - 1}';
      final dstName = '$_primaryFileName.$i';
      final src = File(_join(logDirectory.path, srcName));
      final dst = File(_join(logDirectory.path, dstName));
      if (await src.exists()) {
        if (i == maxBackupFiles && await dst.exists()) {
          await dst.delete();
        }
        await src.rename(dst.path);
      }
    }
  }

  /// Reads all active and rotated sanitized log files in chronological order.
  Future<String> readRecentLogs() async {
    await _pendingWrite;
    final buffer = StringBuffer();
    for (var i = maxBackupFiles; i >= 1; i--) {
      final f = File(_join(logDirectory.path, '$_primaryFileName.$i'));
      if (await f.exists()) {
        buffer.write(await f.readAsString());
      }
    }
    final primary = File(_join(logDirectory.path, _primaryFileName));
    if (await primary.exists()) {
      buffer.write(await primary.readAsString());
    }
    return buffer.toString();
  }

  /// Writes a gzipped sanitized log archive into [destinationDir].
  Future<Result<String, EchoError>> exportSanitizedArchive(
    Directory destinationDir,
  ) async {
    try {
      final contents = await readRecentLogs();
      if (!await destinationDir.exists()) {
        await destinationDir.create(recursive: true);
      }
      final stamp = DateTime.now()
          .toUtc()
          .toIso8601String()
          .replaceAll(':', '-');
      final outPath = _join(
        destinationDir.path,
        'echo_logs_$stamp.log.gz',
      );
      final compressed = gzip.encode(utf8.encode(contents));
      await File(outPath).writeAsBytes(compressed, flush: true);
      return Ok<String, EchoError>(outPath);
    } catch (e) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to export sanitized logs',
          cause: e,
        ),
      );
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await _pendingWrite;
  }

  static String _join(String dir, String name) {
    final sep = Platform.pathSeparator;
    return dir.endsWith(sep) ? '$dir$name' : '$dir$sep$name';
  }
}
