import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:test/test.dart';

void main() {
  group('EchoDatabase write ops, FTS5 & CasAssetStore', () {
    late EchoDatabase db;

    setUp(() {
      db = EchoDatabase.inMemory();
    });

    tearDown(() async {
      await db.close();
    });

    test('persists app_settings via adapter_storage write extension', () async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.setSetting('dictation.batch_size', '10', updatedAtMs: now);
      await db.setSetting('dictation.batch_size', '20', updatedAtMs: now + 1);
      expect(await db.getSetting('dictation.batch_size'), '20');
    });

    test('searches 10,000 FTS5 subtitle cues accurately and quickly', () async {
      final entries = List<SubtitleFtsEntry>.generate(
        10000,
        (i) => SubtitleFtsEntry(
          mediaId: 'm_${i % 10}',
          cueIndex: i,
          languageCode: 'en',
          cueText: i == 5432
              ? 'To take on board our new dark matter cartographer.'
              : 'Ordinary dialogue sentence number $i for indexing benchmark.',
          cueTrans: i == 5432 ? '欢迎新来的暗物质制图师登船。' : '普通对话第 $i 句。',
        ),
      );

      await db.insertSubtitleFtsCues(entries);

      final sw = Stopwatch()..start();
      final matches = await db.searchSubtitleFts('cartographer');
      sw.stop();

      expect(matches, hasLength(1));
      expect(matches.single.cueIndex, 5432);
      expect(matches.single.mediaId, 'm_2');
      // ignore: avoid_print
      print('FTS5 10k-cue query elapsed: ${sw.elapsedMilliseconds}ms');
      expect(sw.elapsedMilliseconds, lessThan(250));
    });

    test('deduplicates identical CAS bytes and manages ref_count lifecycle', () async {
      final store = CasAssetStore(db: db);
      final bytes = Uint8List.fromList(List<int>.generate(128, (i) => i % 256));

      final first = (await store.putBytes(
        bytes: bytes,
        mimeType: 'audio/mp4',
        extension: 'm4a',
      ))
          .valueOrNull!;
      expect(first.byteSize, 128);
      expect(first.localRelPath, startsWith('PersistentAssets/'));
      expect((await db.select(db.assetBlobs).get()).single.refCount, 1);

      final second = (await store.putBytes(
        bytes: bytes,
        mimeType: 'audio/mp4',
        extension: 'm4a',
      ))
          .valueOrNull!;
      expect(second.sha256, first.sha256);
      final blobs = await db.select(db.assetBlobs).get();
      expect(blobs, hasLength(1));
      expect(blobs.single.refCount, 2);

      expect((await store.releaseRef(first.sha256)).valueOrNull, 1);
      expect(await db.select(db.assetBlobs).get(), hasLength(1));

      expect((await store.releaseRef(first.sha256)).valueOrNull, 0);
      expect(await db.select(db.assetBlobs).get(), isEmpty);
    });

    test('openFile persists media & settings across database close and reopen',
        () async {
      final tempDir = Directory.systemTemp.createTempSync('echo_db_file_test_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final dbFile = File('${tempDir.path}${Platform.pathSeparator}echo.sqlite');
      final first = EchoDatabase.openFile(dbFile);
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await first.setSetting('app.themeMode', '"dark"', updatedAtMs: now);
      await first.into(first.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'persist-m1',
              mediaType: 'video',
              title: 'Persisted Video',
              sourceScheme: 'local',
              sourceUri: '/tmp/persist.mp4',
              updatedAt: now,
            ),
          );
      await first.close();

      final second = EchoDatabase.openFile(dbFile);
      addTearDown(second.close);
      expect(await second.getSetting('app.themeMode'), '"dark"');
      final rows = await second.select(second.mediaItems).get();
      expect(rows, hasLength(1));
      expect(rows.single.id, 'persist-m1');
      expect(rows.single.title, 'Persisted Video');
    });
  });
}
