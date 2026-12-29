import 'dart:io';

/// CLI flag name accepted by `main(List<String> args)` to override the runtime
/// storage root (supports both `--data-dir <path>` and `--data-dir=<path>`).
const String kStartupDataDirFlag = '--data-dir';

/// Environment variable name checked when `--data-dir` is not supplied or blank.
const String kStartupDataDirEnvVar = 'ECHO_SPEAK_DATA_DIR';

/// Source that provided the effective startup storage root.
enum StartupStorageRootSource {
  cliFlag,
  environmentVariable,
  defaultSupportDirectory,
}

/// Resolution result containing the ready-to-use [directory] and its [source].
final class ResolvedStartupStorageRoot {
  const ResolvedStartupStorageRoot({
    required this.directory,
    required this.source,
  });

  final Directory directory;
  final StartupStorageRootSource source;
}

/// Parses an explicit `--data-dir <path>` or `--data-dir=<path>` override from
/// command-line [args].
///
/// Contract:
/// - Trims surrounding whitespace; empty or whitespace-only values are ignored
///   so callers fall back cleanly to the next source in precedence.
/// - Stops scanning options after a standalone `--` separator.
/// - When `--data-dir` appears without a value (at the end of [args] or
///   immediately followed by another `--...` flag), it is safely ignored.
/// - When repeated with non-empty values, the last valid occurrence wins.
String? parseStartupDataDirArg(List<String> args) {
  String? resolved;
  const prefix = '$kStartupDataDirFlag=';

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--') {
      break;
    }
    if (arg == kStartupDataDirFlag) {
      if (i + 1 < args.length) {
        final next = args[i + 1];
        if (!next.startsWith('--')) {
          i++;
          final trimmed = next.trim();
          if (trimmed.isNotEmpty) {
            resolved = trimmed;
          }
        }
      }
      continue;
    }
    if (arg.startsWith(prefix)) {
      final trimmed = arg.substring(prefix.length).trim();
      if (trimmed.isNotEmpty) {
        resolved = trimmed;
      }
    }
  }
  return resolved;
}

/// Resolves the override path without touching the filesystem or invoking the
/// platform default provider.
///
/// Precedence:
/// 1. `--data-dir <path>` or `--data-dir=<path>` (trimmed, non-empty).
/// 2. `ECHO_SPEAK_DATA_DIR` environment variable (trimmed, non-empty).
/// 3. `null` when neither override is set or both are empty/whitespace-only.
({String path, StartupStorageRootSource source})? resolveStartupDataDirOverride({
  List<String> args = const <String>[],
  Map<String, String>? environment,
}) {
  final cliPath = parseStartupDataDirArg(args);
  if (cliPath != null) {
    return (path: cliPath, source: StartupStorageRootSource.cliFlag);
  }

  final envMap = environment ?? Platform.environment;
  final envPath = envMap[kStartupDataDirEnvVar]?.trim();
  if (envPath != null && envPath.isNotEmpty) {
    return (
      path: envPath,
      source: StartupStorageRootSource.environmentVariable,
    );
  }

  return null;
}

/// Resolves the runtime application storage root and ensures the target
/// directory exists (creating missing parent directories with `recursive: true`).
///
/// Precedence:
/// 1. Explicit CLI flag `--data-dir <path>` or `--data-dir=<path>`.
/// 2. Environment variable `ECHO_SPEAK_DATA_DIR`.
/// 3. [defaultSupportDirProvider] (e.g. `getApplicationSupportDirectory`).
///
/// When an override is active, [defaultSupportDirProvider] is NEVER invoked,
/// guaranteeing zero reads or writes to the host OS profile directory (such as
/// `%APPDATA%\app.echospeak\echo_app` on Windows).
Future<ResolvedStartupStorageRoot> resolveStartupStorageRoot({
  required Future<Directory> Function() defaultSupportDirProvider,
  List<String> args = const <String>[],
  Map<String, String>? environment,
}) async {
  final override = resolveStartupDataDirOverride(
    args: args,
    environment: environment,
  );

  final Directory targetDir;
  final StartupStorageRootSource source;
  if (override != null) {
    targetDir = Directory(override.path).absolute;
    source = override.source;
  } else {
    targetDir = await defaultSupportDirProvider();
    source = StartupStorageRootSource.defaultSupportDirectory;
  }

  if (!await targetDir.exists()) {
    await targetDir.create(recursive: true);
  }

  return ResolvedStartupStorageRoot(
    directory: targetDir,
    source: source,
  );
}
