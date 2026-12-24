import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  group('GlobalDatabase & StudyLibraryDatabase schema (D25 fresh v1)', () {
    test('opens file-backed databases in background isolate with WAL pragmas',
        () async {
      final tempDir =
          await Directory.systemTemp.createTemp('echo_split_wal_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final globalDb = await GlobalDatabase.openFile(
        File('${tempDir.path}${Platform.pathSeparator}global.sqlite'),
      );
      final studyDb = await StudyLibraryDatabase.openFile(
        File('${tempDir.path}${Platform.pathSeparator}study_en.sqlite'),
      );
      addTearDown(() async {
        await globalDb.close();
        await studyDb.close();
      });

      expect(globalDb.schemaVersion, 1);
      expect(studyDb.schemaVersion, 1);

      for (final db in <GeneratedDatabase>[globalDb, studyDb]) {
        final mode =
            (await db.customSelect('PRAGMA journal_mode;').getSingle())
                .data
                .values
                .first
                .toString()
                .toLowerCase();
        final sync =
            (await db.customSelect('PRAGMA synchronous;').getSingle())
                .data
                .values
                .first;
        final timeout =
            (await db.customSelect('PRAGMA busy_timeout;').getSingle())
                .data
                .values
                .first;
        final fk = (await db.customSelect('PRAGMA foreign_keys;').getSingle())
            .data
            .values
            .first;

        expect(mode, 'wal');
        expect(sync, 1); // NORMAL
        expect(timeout, 5000);
        expect(fk, 1); // ON
      }

      // Ensure media_items no longer has is_deleted column and asset_blobs no longer has ref_count.
      final mediaCols = (await studyDb
              .customSelect('PRAGMA table_info(media_items);')
              .get())
          .map((r) => r.read<String>('name'))
          .toSet();
      expect(mediaCols, isNot(contains('is_deleted')));
      expect(mediaCols, contains('skip_intro_ms'));
      expect(mediaCols, contains('skip_outro_ms'));
      expect(mediaCols, contains('selected_audio_track_id'));
      expect(mediaCols, contains('bookmark_ref'));

      final blobCols = (await studyDb
              .customSelect('PRAGMA table_info(asset_blobs);')
              .get())
          .map((r) => r.read<String>('name'))
          .toSet();
      expect(blobCols, isNot(contains('ref_count')));
    });

    test('enforces (kind, title) uniqueness and source uniqueness without soft delete',
        () async {
      final db = StudyLibraryDatabase.inMemory();
      addTearDown(db.close);

      // Same title allowed for series vs podcast (D26/D27).
      await db.into(db.studyMediaContainers).insert(
            StudyMediaContainersCompanion.insert(
              id: 'c1',
              kind: 'series',
              title: 'Science Hour',
              createdAt: 1,
              updatedAt: 1,
            ),
          );
      await db.into(db.studyMediaContainers).insert(
            StudyMediaContainersCompanion.insert(
              id: 'c2',
              kind: 'podcast',
              title: 'Science Hour',
              createdAt: 1,
              updatedAt: 1,
            ),
          );

      // Duplicate series title rejected.
      await expectLater(
        () => db.into(db.studyMediaContainers).insert(
              StudyMediaContainersCompanion.insert(
                id: 'c3',
                kind: 'series',
                title: 'Science Hour',
                createdAt: 1,
                updatedAt: 1,
              ),
            ),
        throwsA(isA<SqliteException>()),
      );

      // source_conn_id has no cross-DB FK constraint.
      await db.into(db.studyMediaItems).insert(
            StudyMediaItemsCompanion.insert(
              id: 'm1',
              mediaType: 'video',
              title: 'Ep1',
              sourceScheme: 'webdav',
              sourceUri: 'https://dav.example/ep1.mp4',
              sourceConnId: const Value('missing-global-conn-id'),
              createdAt: 1,
              updatedAt: 1,
            ),
          );

      // Duplicate (source_scheme, source_uri) blocked.
      await expectLater(
        () => db.into(db.studyMediaItems).insert(
              StudyMediaItemsCompanion.insert(
                id: 'm2',
                mediaType: 'video',
                title: 'Ep1 Dup',
                sourceScheme: 'webdav',
                sourceUri: 'https://dav.example/ep1.mp4',
                createdAt: 2,
                updatedAt: 2,
              ),
            ),
        throwsA(isA<SqliteException>()),
      );

      // Hard delete frees unique source path immediately.
      await (db.delete(db.studyMediaItems)..where((t) => t.id.equals('m1')))
          .go();
      await db.into(db.studyMediaItems).insert(
            StudyMediaItemsCompanion.insert(
              id: 'm3',
              mediaType: 'video',
              title: 'Ep1 Reimport',
              sourceScheme: 'webdav',
              sourceUri: 'https://dav.example/ep1.mp4',
              createdAt: 3,
              updatedAt: 3,
            ),
          );
    });

    test('enforces audio track bounds, asset_blob_refs restrict FK, and decoupled review_logs CHECK',
        () async {
      final db = StudyLibraryDatabase.inMemory();
      addTearDown(db.close);

      await db.into(db.studyMediaItems).insert(
            StudyMediaItemsCompanion.insert(
              id: 'm1',
              mediaType: 'video',
              title: 'Ep1',
              sourceScheme: 'local',
              sourceUri: '/tmp/ep1.mp4',
              createdAt: 1,
              updatedAt: 1,
            ),
          );

      await expectLater(
        () => db.into(db.studyMediaAudioTrackSettings).insert(
              StudyMediaAudioTrackSettingsCompanion.insert(
                mediaId: 'm1',
                trackId: 't1',
                delayMs: const Value(12000),
                updatedAt: 1,
              ),
            ),
        throwsA(isA<SqliteException>()),
      );
      await expectLater(
        () => db.into(db.studyMediaAudioTrackSettings).insert(
              StudyMediaAudioTrackSettingsCompanion.insert(
                mediaId: 'm1',
                trackId: 't1',
                gainDb: const Value(-25),
                updatedAt: 1,
              ),
            ),
        throwsA(isA<SqliteException>()),
      );

      const sha =
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
      await db.into(db.studyAssetBlobs).insert(
            StudyAssetBlobsCompanion.insert(
              sha256: sha,
              mimeType: 'audio/mp4',
              byteSize: 1024,
              localRelPath: 'PersistentAssets/en/aa/$sha.m4a',
              createdAt: 1,
            ),
          );
      await db.into(db.studyAssetBlobRefs).insert(
            StudyAssetBlobRefsCompanion.insert(
              blobSha256: sha,
              ownerKind: 'clip',
              ownerId: 'clip-1',
            ),
          );
      // Deleting asset_blobs row while referenced must fail (ON DELETE RESTRICT).
      await expectLater(
        () => (db.delete(db.studyAssetBlobs)..where((t) => t.sha256.equals(sha)))
            .go(),
        throwsA(isA<SqliteException>()),
      );

      // Pure dictation review log without fake flashcard anchor row.
      await db.into(db.studyDictationItems).insert(
            StudyDictationItemsCompanion.insert(
              id: 'dict-1',
              languageCode: 'en',
              sourceKind: 'mistake',
              sentenceText: 'Hello world',
              updatedAt: 1,
            ),
          );
      await db.into(db.studyReviewLogs).insert(
            StudyReviewLogsCompanion.insert(
              id: 'rl-dict',
              targetKind: 'dictation',
              dictationItemId: const Value('dict-1'),
              sourceModule: 'dictation',
              rating: 1,
              reviewedAt: 10,
            ),
          );
      // Invalid pairing fails CHECK constraint.
      await expectLater(
        () => db.into(db.studyReviewLogs).insert(
              StudyReviewLogsCompanion.insert(
                id: 'rl-bad',
                targetKind: 'dictation',
                sourceModule: 'dictation',
                rating: 1,
                reviewedAt: 10,
              ),
            ),
        throwsA(isA<SqliteException>()),
      );
      expect(await db.select(db.studyFlashcards).get(), isEmpty);
    });

    test('GlobalDatabase enforces shared_download_refs restrict FK', () async {
      final db = GlobalDatabase.inMemory();
      addTearDown(db.close);

      await db.into(db.sharedDownloads).insert(
            SharedDownloadsCompanion.insert(
              id: 'dl-1',
              downloadKey: 'webdav:file1',
              localRelPath: 'SharedDownloads/file1.mp4',
              byteSize: 2048,
              mimeType: 'video/mp4',
              sourceUri: 'https://dav.example/file1.mp4',
              createdAt: 1,
              updatedAt: 1,
            ),
          );
      await db.into(db.sharedDownloadRefs).insert(
            SharedDownloadRefsCompanion.insert(
              downloadId: 'dl-1',
              libraryId: 'en',
              ownerId: 'm1',
              createdAt: 1,
            ),
          );
      await expectLater(
        () => (db.delete(db.sharedDownloads)..where((t) => t.id.equals('dl-1')))
            .go(),
        throwsA(isA<SqliteException>()),
      );
    });
  });
}
