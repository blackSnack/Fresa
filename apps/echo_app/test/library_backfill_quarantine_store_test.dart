import 'dart:io';

import 'package:echo_app/src/library_backfill_quarantine_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
      'FileLibraryBackfillQuarantineStore atomically promotes inFlight to quarantine and isolates libraries',
      () async {
    final tempDir = Directory.systemTemp.createTempSync('echo_quarantine_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    final store1 = FileLibraryBackfillQuarantineStore(storageRoot: tempDir);
    expect(store1.isHealthy, isTrue);
    expect(await store1.markInFlight('en', 'bad_asset_1'), isTrue);
    await store1.quarantine('es', 'es_bad_1');

    final store2 = FileLibraryBackfillQuarantineStore(storageRoot: tempDir);
    final promoted = await store2.promoteInFlightToQuarantine('en');
    expect(promoted, <String>{'bad_asset_1'});

    final store3 = FileLibraryBackfillQuarantineStore(storageRoot: tempDir);
    expect(store3.readInFlightKeys('en'), isEmpty);
    expect(store3.readQuarantinedKeys('en'), <String>{'bad_asset_1'});
    expect(store3.readQuarantinedKeys('es'), <String>{'es_bad_1'});

    await store3.remove('en', 'bad_asset_1');
    final store4 = FileLibraryBackfillQuarantineStore(storageRoot: tempDir);
    expect(store4.readQuarantinedKeys('en'), isEmpty);
    expect(store4.readQuarantinedKeys('es'), <String>{'es_bad_1'});
  });

  test('concurrent writes are strictly serialized without losing keys or leaving temp files',
      () async {
    final tempDir = Directory.systemTemp.createTempSync('echo_quarantine_conc_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    final store = FileLibraryBackfillQuarantineStore(storageRoot: tempDir);
    await Future.wait<Object?>(<Future<Object?>>[
      store.markInFlight('en', 'k1'),
      store.markInFlight('en', 'k2'),
      store.quarantine('en', 'q1'),
      store.quarantine('es', 'es_q1'),
      store.markInFlight('ja', 'ja_k1'),
    ]);

    final reloaded = FileLibraryBackfillQuarantineStore(storageRoot: tempDir);
    expect(reloaded.isHealthy, isTrue);
    expect(reloaded.readInFlightKeys('en'), <String>{'k1', 'k2'});
    expect(reloaded.readQuarantinedKeys('en'), <String>{'q1'});
    expect(reloaded.readQuarantinedKeys('es'), <String>{'es_q1'});
    expect(reloaded.readInFlightKeys('ja'), <String>{'ja_k1'});

    final leftoverTmp = tempDir
        .listSync()
        .where((e) => e.path.endsWith('.tmp') || e.path.endsWith('.bak'));
    expect(leftoverTmp, isEmpty);
  });

  test('disk write failure returns false/null and rolls back in-memory state',
      () async {
    final tempDir = Directory.systemTemp.createTempSync('echo_quarantine_io_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    final store = FileLibraryBackfillQuarantineStore(
      storageRoot: tempDir,
      fileWriterOverride: (_, __) async =>
          throw const FileSystemException('ENOSPC'),
    );

    expect(await store.markInFlight('en', 'bad_key'), isFalse);
    expect(store.readInFlightKeys('en'), isEmpty);

    // Seed a valid existing file, then verify promote failure rolls back.
    final seed = FileLibraryBackfillQuarantineStore(storageRoot: tempDir);
    expect(await seed.markInFlight('en', 'stale_key'), isTrue);

    final failingReload = FileLibraryBackfillQuarantineStore(
      storageRoot: tempDir,
      fileWriterOverride: (_, __) async =>
          throw const FileSystemException('EIO'),
    );
    expect(await failingReload.promoteInFlightToQuarantine('en'), isNull);
    expect(failingReload.readInFlightKeys('en'), <String>{'stale_key'});
    expect(failingReload.readQuarantinedKeys('en'), isEmpty);
  });

  test('corrupt JSON marks store unhealthy (fail-closed) without overwriting file',
      () async {
    final tempDir = Directory.systemTemp.createTempSync('echo_quarantine_bad_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });
    final file = File(
      '${tempDir.path}${Platform.pathSeparator}backfill_quarantine.json',
    )..writeAsStringSync('{corrupt json');

    final store = FileLibraryBackfillQuarantineStore(storageRoot: tempDir);
    expect(store.isHealthy, isFalse);
    expect(await store.markInFlight('en', 'new_key'), isFalse);
    expect(await store.promoteInFlightToQuarantine('en'), isNull);
    expect(file.readAsStringSync(), '{corrupt json');
  });

  test('valid JSON with invalid schema marks store unhealthy and preserves file',
      () async {
    const invalidPayloads = <String>[
      '{}',
      '{"inFlight":{}}',
      '{"inFlight":"bad","quarantined":{}}',
      '{"inFlight":{},"quarantined":[]}',
      '{"inFlight":{"en":"not-a-list"},"quarantined":{}}',
      '{"inFlight":{"en":[123]},"quarantined":{}}',
      '{"inFlight":{"en":[""]},"quarantined":{}}',
      '{"inFlight":{" ":["k1"]},"quarantined":{}}',
    ];
    for (var i = 0; i < invalidPayloads.length; i++) {
      final tempDir =
          Directory.systemTemp.createTempSync('echo_quarantine_schema_${i}_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final payload = invalidPayloads[i];
      final file = File(
        '${tempDir.path}${Platform.pathSeparator}backfill_quarantine.json',
      )..writeAsStringSync(payload);

      final store = FileLibraryBackfillQuarantineStore(storageRoot: tempDir);
      expect(store.isHealthy, isFalse, reason: 'payload=$payload');
      expect(store.readInFlightKeys('en'), isEmpty);
      expect(store.readQuarantinedKeys('en'), isEmpty);
      expect(await store.markInFlight('en', 'k1'), isFalse);
      expect(await store.promoteInFlightToQuarantine('en'), isNull);
      expect(file.readAsStringSync(), payload, reason: 'must preserve file');
    }
  });

  test('recovers durable state from .bak when interrupted between swap steps',
      () async {
    final tempDir = Directory.systemTemp.createTempSync('echo_quarantine_bak_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });
    File('${tempDir.path}${Platform.pathSeparator}backfill_quarantine.json.bak')
        .writeAsStringSync('{"inFlight":{"en":["crashed_1"]},"quarantined":{}}');

    final store = FileLibraryBackfillQuarantineStore(storageRoot: tempDir);
    expect(store.isHealthy, isTrue);
    expect(store.readInFlightKeys('en'), <String>{'crashed_1'});
  });
}
