import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'src/adapters/media_kit_bootstrap.dart';
import 'src/composition_root.dart';
import 'src/device_identity_source.dart';
import 'src/echo_app.dart';

const String _kCoreEnDictAssetPath = 'assets/dict/en_core_dict.sqlite';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ensureMediaKitInitialized();

  final hostOs = detectHostOperatingSystem();
  final hostFormFactor = await resolveHostDeviceFormFactor(osOverride: hostOs);
  final debugDeviceOverride = initialDebugDeviceOverrideFromEnvironment();

  final supportDir = await getApplicationSupportDirectory();
  if (!await supportDir.exists()) {
    await supportDir.create(recursive: true);
  }
  final coreDict = await _loadBundledEnDictionary(supportDir);

  // Open ONLY global.sqlite + active study_<lang>.sqlite, hydrate first-frame
  // preferences, mount all port overrides, and fail fast on any unbound port.
  final root = await bootstrapEchoCompositionRoot(
    storageRoot: supportDir,
    coreEnDictionary: coreDict,
    hostOs: hostOs,
    hostFormFactor: hostFormFactor,
    initialDebugDeviceOverride: debugDeviceOverride,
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

Future<CoreEnDictionary> _loadBundledEnDictionary(Directory supportDir) async {
  final dictFile = File(
    '${supportDir.path}${Platform.pathSeparator}en_core_dict.sqlite',
  );
  final data = await rootBundle.load(_kCoreEnDictAssetPath);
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
  return openCoreEnDictionaryFile(dictFile.path);
}
