import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:test/test.dart';

void main() {
  test('public barrel exposes SqliteStorageBundle returning pure ports only',
      () async {
    final tempDir =
        await Directory.systemTemp.createTemp('echo_storage_bundle_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final bundle = SqliteStorageBundle.open(rootDir: tempDir);
    addTearDown(bundle.closeAll);

    expect(bundle.globalStorage, isA<GlobalStoragePort>());
    expect(bundle.lifecycle, isA<StudyLibraryLifecyclePort>());
    expect(bundle.mediaLibrary, isA<MediaLibraryPort>());
    expect(bundle.containerAndGroup, isA<ContainerAndGroupPort>());
    expect(bundle.learningRecords, isA<LearningRecordPort>());
    expect(bundle.assetLedger, isA<AssetLedgerPort>());
    expect(bundle.smartDelete, isA<SmartDeletePort>());
    expect(
      (await bundle.globalStorage.setActiveLibraryId(StudyLibraryId.en)).isOk,
      isTrue,
    );
    expect(
      (await bundle.globalStorage.getActiveLibraryId()).valueOrNull,
      StudyLibraryId.en,
    );
  });
}
