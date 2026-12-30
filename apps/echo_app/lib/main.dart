import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'src/adapters/media_kit_bootstrap.dart';
import 'src/composition_root.dart';
import 'src/device_identity_source.dart';
import 'src/echo_app.dart';
import 'src/platform_video_capabilities.dart';
import 'src/startup_storage_root.dart';

const String _kBaseEnLexiconAssetPath = 'assets/dict/en_base_lexicon.sqlite';
const String _kIsolatedOctanoveAssetPath =
    'assets/dict/isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv';
const String _kIsolatedOctanoveRelPath =
    'isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  ensureMediaKitInitialized();

  final hostOs = detectHostOperatingSystem();
  final hostFormFactor = await resolveHostDeviceFormFactor(osOverride: hostOs);
  final debugDeviceOverride = initialDebugDeviceOverrideFromEnvironment();
  final enableVideoHardwareAcceleration =
      await resolveVideoHardwareAcceleration();

  final resolvedStorageRoot = await resolveStartupStorageRoot(
    args: args,
    environment: Platform.environment,
    defaultSupportDirProvider: getApplicationSupportDirectory,
  );
  final supportDir = resolvedStorageRoot.directory;
  final baseEnLexicon = await loadBundledBaseEnLexicon(supportDir);

  // Open ONLY global.sqlite + active study_<lang>.sqlite, hydrate first-frame
  // preferences, mount all port overrides, and fail fast on any unbound port.
  final root = await bootstrapEchoCompositionRoot(
    storageRoot: supportDir,
    baseEnLexicon: baseEnLexicon,
    hostOs: hostOs,
    hostFormFactor: hostFormFactor,
    initialDebugDeviceOverride: debugDeviceOverride,
    enableVideoHardwareAcceleration: enableVideoHardwareAcceleration,
  );

  runApp(
    UncontrolledProviderScope(
      container: root.container,
      child: const EchoApp(),
    ),
  );

  // Defer unused legacy demo cleanup, level mirror backfill, and orphan CAS
  // sweep until strictly after the first frame is rendered.
  root.schedulePostFrameMaintenance();
}

/// Extracts bundled English base lexicon assets into [supportDir] when missing
/// or outdated and opens the SQLite backend strictly from that directory.
Future<SqliteBaseEnLexiconBackend> loadBundledBaseEnLexicon(
  Directory supportDir, {
  AssetBundle? bundle,
}) async {
  final effectiveBundle = bundle ?? rootBundle;
  final dictFile = File(
    '${supportDir.path}${Platform.pathSeparator}en_base_lexicon.sqlite',
  );
  final data = await effectiveBundle.load(_kBaseEnLexiconAssetPath);
  final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  final needsExtract =
      !await dictFile.exists() || await dictFile.length() != bytes.length;
  if (needsExtract) {
    final tmpFile = File('${dictFile.path}.${UuidV4.generate()}.tmp');
    try {
      await tmpFile.writeAsBytes(bytes, flush: true);
      await tmpFile.rename(dictFile.path);
    } catch (_) {
      if (await tmpFile.exists()) {
        await tmpFile.delete();
      }
      rethrow;
    }
  }
  final octanovePath = await _extractBundledIsolatedOctanoveOverlay(
    supportDir,
    bundle: effectiveBundle,
  );
  return openBaseEnLexiconFile(
    dictFile.path,
    isolatedOctanoveCsvPath: octanovePath,
  );
}

Future<String?> _extractBundledIsolatedOctanoveOverlay(
  Directory supportDir, {
  required AssetBundle bundle,
}) async {
  try {
    final sep = Platform.pathSeparator;
    final targetFile = File(
      '${supportDir.path}$sep${_kIsolatedOctanoveRelPath.replaceAll('/', sep)}',
    );
    final data = await bundle.load(_kIsolatedOctanoveAssetPath);
    final bytes =
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    final needsExtract =
        !await targetFile.exists() || await targetFile.length() != bytes.length;
    if (needsExtract) {
      if (!await targetFile.parent.exists()) {
        await targetFile.parent.create(recursive: true);
      }
      final tmpFile = File('${targetFile.path}.${UuidV4.generate()}.tmp');
      try {
        await tmpFile.writeAsBytes(bytes, flush: true);
        await tmpFile.rename(targetFile.path);
      } catch (_) {
        if (await tmpFile.exists()) {
          await tmpFile.delete();
        }
        rethrow;
      }
    }
    return targetFile.path;
  } catch (_) {
    // Missing or unreadable optional CC BY-SA C1/C2 sidecar degrades cleanly
    // to SQLite A1-B2 + UNRATED without blocking startup.
    return null;
  }
}
