import 'dart:io';

import 'package:echo_app/src/library_backfill_quarantine_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
      'FileLibraryBackfillQuarantineStore persists inFlight/quarantined across restarts and isolates libraries',
      () async {
    final tempDir = Directory.systemTemp.createTempSync('echo_quarantine_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    final store1 = FileLibraryBackfillQuarantineStore(storageRoot: tempDir);
    await store1.markInFlight('en', 'bad_asset_1');
    await store1.quarantine('es', 'es_bad_1');

    // Fresh instance simulates process restart reading durable JSON state.
    final store2 = FileLibraryBackfillQuarantineStore(storageRoot: tempDir);
    expect(store2.readInFlightKeys('en'), <String>{'bad_asset_1'});
    expect(store2.readQuarantinedKeys('en'), isEmpty);
    expect(store2.readQuarantinedKeys('es'), <String>{'es_bad_1'});

    // Promote bad_asset_1 from inFlight to quarantined.
    await store2.quarantine('en', 'bad_asset_1');
    await store2.clearInFlight('en', 'bad_asset_1');

    final store3 = FileLibraryBackfillQuarantineStore(storageRoot: tempDir);
    expect(store3.readInFlightKeys('en'), isEmpty);
    expect(store3.readQuarantinedKeys('en'), <String>{'bad_asset_1'});

    // Deleting/removing an entry clears it cleanly.
    await store3.remove('en', 'bad_asset_1');
    final store4 = FileLibraryBackfillQuarantineStore(storageRoot: tempDir);
    expect(store4.readQuarantinedKeys('en'), isEmpty);
    expect(store4.readQuarantinedKeys('es'), <String>{'es_bad_1'});
  });

  test('corrupt JSON degrades safely without crashing startup', () async {
    final tempDir = Directory.systemTemp.createTempSync('echo_quarantine_bad_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });
    File('${tempDir.path}${Platform.pathSeparator}backfill_quarantine.json')
        .writeAsStringSync('{corrupt json');

    final store = FileLibraryBackfillQuarantineStore(storageRoot: tempDir);
    expect(store.readInFlightKeys('en'), isEmpty);
    expect(store.readQuarantinedKeys('en'), isEmpty);

    await store.markInFlight('en', 'new_key');
    final reloaded = FileLibraryBackfillQuarantineStore(storageRoot: tempDir);
    expect(reloaded.readInFlightKeys('en'), <String>{'new_key'});
  });
}
