import 'dart:convert';
import 'dart:io';

import 'result.dart';

/// Callback returning an optional concise diagnostic summary line/block to
/// append during sanitized diagnostic log export.
typedef DiagnosticSummaryProvider = String? Function();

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
  static const String diagnosticSummaryHeader = '--- DIAGNOSTIC SUMMARY ---';

  final Map<String, DiagnosticSummaryProvider> _diagnosticSummaryProviders =
      <String, DiagnosticSummaryProvider>{};

  /// Registers (or replaces) a concise diagnostic summary provider exported
  /// alongside sanitized logs under [name]. Providers must return plain text.
  void registerDiagnosticSummaryProvider(
    String name,
    DiagnosticSummaryProvider provider,
  ) {
    _diagnosticSummaryProviders[name] = provider;
  }

  /// Removes a previously registered diagnostic summary provider.
  void unregisterDiagnosticSummaryProvider(String name) {
    _diagnosticSummaryProviders.remove(name);
  }

  static final RegExp _bearerPattern = RegExp(
    r'\bBearer\s+[A-Za-z0-9._\-+/=]+',
    caseSensitive: false,
  );
  static final RegExp _keyValueSecretPattern = RegExp(
    r'\b(token|password|passwd|secret|api[_-]?key|authorization)\s*[:=]\s*[^\s,;]+',
    caseSensitive: false,
  );
  static final RegExp _homePathPattern = RegExp(
    r'([A-Za-z]:\\Users\\[^\\\s]+|/Users/[^/\s]+|/home/[^/\s]+)',
  );
  static final RegExp _loopbackProxyUrlPattern = RegExp(
    r'''http://127\.0\.0\.1:(\d+)/[0-9a-fA-F]{16,}/(\d+|__health)(/[^\s"'<>]*)?''',
  );
  static final RegExp _httpUserinfoPattern = RegExp(
    r'\b(https?://)[^/\s@]+@',
    caseSensitive: false,
  );
  static final RegExp _smbUrlPattern = RegExp(
    r'''smb://[^\s"'<>]+''',
    caseSensitive: false,
  );
  static final RegExp _uncPathPattern = RegExp(
    r'\\\\[^\s\\]+\\[^\r\n"' "'" r'<>]+',
  );

  bool _disposed = false;

  /// Sanitizes sensitive tokens, passwords, loopback proxy tokens/filenames,
  /// SMB/UNC paths, and OS user profile paths.
  static String sanitize(String input) {
    var out = input.replaceAll(_bearerPattern, 'Bearer [REDACTED]');
    out = out.replaceAllMapped(
      _keyValueSecretPattern,
      (m) => '${m.group(1)}=[REDACTED]',
    );
    out = out.replaceAllMapped(
      _loopbackProxyUrlPattern,
      (m) => m.group(3) != null
          ? 'http://127.0.0.1:${m.group(1)}/[REDACTED_TOKEN]/${m.group(2)}/[REDACTED_PATH]'
          : 'http://127.0.0.1:${m.group(1)}/[REDACTED_TOKEN]/${m.group(2)}',
    );
    out = out.replaceAllMapped(
      _httpUserinfoPattern,
      (m) => '${m.group(1)}[REDACTED_CREDS]@',
    );
    out = out.replaceAll(_smbUrlPattern, 'smb://[REDACTED_SMB]');
    out = out.replaceAll(_uncPathPattern, r'\\[REDACTED_UNC]');
    out = out.replaceAll(_homePathPattern, '[REDACTED_USER]');
    return out;
  }

  Future<void> info(String message) => _enqueue('INFO', message);
  Future<void> warn(String message) => _enqueue('WARN', message);
  Future<void> error(String message, [Object? cause]) =>
      _enqueue('ERROR', cause == null ? message : '$message | cause=$cause');

  Future<void> _enqueue(String level, String message) {
    if (_disposed) return Future<void>.value();
    _writeLineSync(level, message);
    return Future<void>.value();
  }

  void _writeLineSync(String level, String message) {
    if (!logDirectory.existsSync()) {
      logDirectory.createSync(recursive: true);
    }
    final file = File(_join(logDirectory.path, _primaryFileName));
    final sanitized = sanitize(message);
    final line =
        '${DateTime.now().toUtc().toIso8601String()} [$level] $sanitized\n';
    final lineBytes = utf8.encode(line);

    if (file.existsSync()) {
      final size = file.lengthSync();
      if (size + lineBytes.length > maxFileBytes) {
        _rotateSync();
      }
    }
    file.writeAsBytesSync(lineBytes, mode: FileMode.append, flush: true);
  }

  void _rotateSync() {
    for (var i = maxBackupFiles; i >= 1; i--) {
      final srcName = i == 1 ? _primaryFileName : '$_primaryFileName.${i - 1}';
      final dstName = '$_primaryFileName.$i';
      final src = File(_join(logDirectory.path, srcName));
      final dst = File(_join(logDirectory.path, dstName));
      if (src.existsSync()) {
        if (i == maxBackupFiles && dst.existsSync()) {
          dst.deleteSync();
        }
        src.renameSync(dst.path);
      }
    }
  }

  /// Reads all active and rotated sanitized log files in chronological order.
  Future<String> readRecentLogs() async {
    final buffer = StringBuffer();
    for (var i = maxBackupFiles; i >= 1; i--) {
      final f = File(_join(logDirectory.path, '$_primaryFileName.$i'));
      if (f.existsSync()) {
        buffer.write(f.readAsStringSync());
      }
    }
    final primary = File(_join(logDirectory.path, _primaryFileName));
    if (primary.existsSync()) {
      buffer.write(primary.readAsStringSync());
    }
    return buffer.toString();
  }

  /// Writes a gzipped sanitized log archive into [destinationDir], appending
  /// any registered diagnostic summary block.
  Future<Result<String, EchoError>> exportSanitizedArchive(
    Directory destinationDir,
  ) async {
    try {
      final logContents = await readRecentLogs();
      final summary = _renderDiagnosticSummary();
      final contents = summary.isEmpty
          ? logContents
          : (logContents.isEmpty
              ? summary
              : (logContents.endsWith('\n')
                  ? '$logContents$summary'
                  : '$logContents\n$summary'));
      if (!destinationDir.existsSync()) {
        destinationDir.createSync(recursive: true);
      }
      final stamp =
          DateTime.now().toUtc().toIso8601String().replaceAll(':', '-');
      final outPath = _join(
        destinationDir.path,
        'echo_logs_$stamp.log.gz',
      );
      final compressed = gzip.encode(utf8.encode(contents));
      File(outPath).writeAsBytesSync(compressed, flush: true);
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

  String _renderDiagnosticSummary() {
    if (_diagnosticSummaryProviders.isEmpty) return '';
    final names = _diagnosticSummaryProviders.keys.toList()..sort();
    final lines = <String>[];
    for (final name in names) {
      final provider = _diagnosticSummaryProviders[name];
      if (provider == null) continue;
      try {
        final raw = provider();
        if (raw == null) continue;
        for (final line in const LineSplitter().convert(raw)) {
          final trimmed = line.trim();
          if (trimmed.isNotEmpty) {
            lines.add(sanitize(trimmed));
          }
        }
      } catch (e) {
        lines.add(sanitize('$name: unavailable (${e.runtimeType})'));
      }
    }
    if (lines.isEmpty) return '';
    return '$diagnosticSummaryHeader\n${lines.join('\n')}\n';
  }

  Future<void> dispose() async {
    _disposed = true;
  }

  static String _join(String dir, String name) {
    final sep = Platform.pathSeparator;
    return dir.endsWith(sep) ? '$dir$name' : '$dir$sep$name';
  }
}
