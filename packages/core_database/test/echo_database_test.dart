import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  late EchoDatabase db;

  setUp(() {
    db = EchoDatabase.inMemory();
  });

  tearDown(() async {
    await db.close();
  });

  group('EchoDatabase schema & constraints', () {
    test('enforces foreign keys and cascades deletes cleanly', () async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm1',
              mediaType: 'video',
              title: 'Demo',
              sourceScheme: 'local',
              sourceUri: '/tmp/demo.mp4',
              updatedAt: now,
            ),
          );

      await db.into(db.subtitleBindings).insert(
            SubtitleBindingsCompanion.insert(
              id: 'sb1',
              mediaId: 'm1',
              slot: 'primary_target',
              originType: 'local_file',
              languageCode: 'en',
              updatedAt: now,
            ),
          );

      // Foreign key violation on non-existent media_id must fail
      await expectLater(
        () => db.into(db.subtitleBindings).insert(
              SubtitleBindingsCompanion.insert(
                id: 'sb_bad',
                mediaId: 'missing_media',
                slot: 'primary_target',
                originType: 'local_file',
                languageCode: 'en',
                updatedAt: now,
              ),
            ),
        throwsA(isA<SqliteException>()),
      );

      // Cascade delete removes subtitle bindings when parent media item is deleted
      await (db.delete(db.mediaItems)..where((t) => t.id.equals('m1'))).go();
      final bindings = await db.select(db.subtitleBindings).get();
      expect(bindings, isEmpty);
    });

    test('enforces partial unique index on active source path and unique series title', () async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm1',
              mediaType: 'video',
              title: 'Episode 1',
              sourceScheme: 'local',
              sourceUri: 'C:/videos/ep1.mp4',
              updatedAt: now,
            ),
          );

      // Duplicate active source is blocked
      await expectLater(
        () => db.into(db.mediaItems).insert(
              MediaItemsCompanion.insert(
                id: 'm2',
                mediaType: 'video',
                title: 'Episode 1 Duplicate',
                sourceScheme: 'local',
                sourceUri: 'C:/videos/ep1.mp4',
                updatedAt: now,
              ),
            ),
        throwsA(isA<SqliteException>()),
      );

      // Soft-deleting m1 frees active uniqueness so re-importing works
      await (db.update(db.mediaItems)..where((t) => t.id.equals('m1'))).write(
        const MediaItemsCompanion(isDeleted: Value(true)),
      );
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm3',
              mediaType: 'video',
              title: 'Episode 1 Reimported',
              sourceScheme: 'local',
              sourceUri: 'C:/videos/ep1.mp4',
              updatedAt: now,
            ),
          );

      // Series titles are strictly unique (no silent merge)
      await db.into(db.mediaContainers).insert(
            MediaContainersCompanion.insert(
              id: 'ser1',
              kind: 'series',
              title: 'Friends S01',
              createdAt: now,
              updatedAt: now,
            ),
          );
      await expectLater(
        () => db.into(db.mediaContainers).insert(
              MediaContainersCompanion.insert(
                id: 'ser2',
                kind: 'series',
                title: 'Friends S01',
                createdAt: now,
                updatedAt: now,
              ),
            ),
        throwsA(isA<SqliteException>()),
      );
    });

    test('supports custom groups for both single items and virtual series plus dictation & settings', () async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.customGroups).insert(
            CustomGroupsCompanion.insert(
              id: 'grp1',
              title: '美剧精听',
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.customGroupMembers).insert(
            CustomGroupMembersCompanion.insert(
              id: 'gm1',
              groupId: 'grp1',
              memberKind: 'container',
              memberId: 'ser1',
              createdAt: now,
            ),
          );
      await db.into(db.customGroupMembers).insert(
            CustomGroupMembersCompanion.insert(
              id: 'gm2',
              groupId: 'grp1',
              memberKind: 'media_item',
              memberId: 'm1',
              createdAt: now,
            ),
          );

      final members = await db.select(db.customGroupMembers).get();
      expect(members, hasLength(2));

      await db.into(db.dictationItems).insert(
            DictationItemsCompanion.insert(
              id: 'di1',
              languageCode: 'en',
              sourceKind: 'mistake',
              sentenceText: "I don't think that's right.",
              mistakeCount: const Value(2),
              updatedAt: now,
            ),
          );
      final dictationRows = await db.select(db.dictationItems).get();
      expect(dictationRows.single.mistakeCount, 2);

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
      // Log exact latency and guard against slow regressions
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
      expect(first.refCount, 1);
      expect(first.byteSize, 128);
      expect(first.localRelPath, startsWith('PersistentAssets/'));

      final second = (await store.putBytes(
        bytes: bytes,
        mimeType: 'audio/mp4',
        extension: 'm4a',
      ))
          .valueOrNull!;
      expect(second.sha256, first.sha256);
      expect(second.refCount, 2);
      expect(await db.select(db.assetBlobs).get(), hasLength(1));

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
