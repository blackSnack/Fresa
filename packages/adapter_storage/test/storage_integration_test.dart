import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:adapter_storage/src/database_connection_pool.dart';
import 'package:adapter_storage/src/sqlite_asset_ledger_adapter.dart';
import 'package:adapter_storage/src/sqlite_container_group_adapter.dart';
import 'package:adapter_storage/src/sqlite_global_storage_adapter.dart';
import 'package:adapter_storage/src/sqlite_learning_record_adapter.dart';
import 'package:adapter_storage/src/sqlite_media_library_adapter.dart';
import 'package:adapter_storage/src/sqlite_smart_delete_adapter.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late Directory userMediaDir;
  late File userOriginalVideo;
  late StorageDatabasePool pool;
  late SqliteGlobalStorageAdapter globalStorage;
  late SqliteStudyLibraryLifecycleAdapter lifecycle;
  late SqliteMediaLibraryAdapter mediaLibrary;
  late SqliteContainerGroupAdapter containerGroup;
  late SqliteLearningRecordAdapter learningRecords;
  late SqliteAssetLedgerAdapter assetLedger;
  late SqliteSmartDeleteAdapter smartDelete;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_adapter_storage_');
    userMediaDir =
        await Directory.systemTemp.createTemp('echo_user_original_media_');
    userOriginalVideo = File(p.join(userMediaDir.path, 'episode_01.mp4'));
    await userOriginalVideo.writeAsBytes(Uint8List.fromList(<int>[1, 2, 3, 4]));

    pool = StorageDatabasePool(rootDir: tempDir);
    globalStorage = SqliteGlobalStorageAdapter(pool: pool);
    lifecycle = SqliteStudyLibraryLifecycleAdapter(pool: pool);
    mediaLibrary = SqliteMediaLibraryAdapter(pool: pool);
    containerGroup = SqliteContainerGroupAdapter(pool: pool);
    learningRecords = SqliteLearningRecordAdapter(pool: pool);
    assetLedger = SqliteAssetLedgerAdapter(pool: pool);
    smartDelete = SqliteSmartDeleteAdapter(pool: pool);
  });

  tearDown(() async {
    await pool.closeAll();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
    if (await userMediaDir.exists()) {
      await userMediaDir.delete(recursive: true);
    }
  });

  group('Real temp-dir SQLite/WAL split storage & lifecycle', () {
    test('isolates en and es physical databases and reclaims unpinned connections',
        () async {
      await lifecycle.pinForegroundLibrary(StudyLibraryId.en);
      expect(lifecycle.isLibraryOpen(StudyLibraryId.en), isTrue);
      expect(lifecycle.isLibraryOpen(StudyLibraryId.es), isFalse);

      // Import the same original file into BOTH en and es libraries.
      final enImport = (await mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Friends EN',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: userOriginalVideo.path,
        ),
      ))
          .valueOrNull!;
      final esImport = (await mediaLibrary.importMediaItem(
        StudyLibraryId.es,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Friends ES',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: userOriginalVideo.path,
        ),
      ))
          .valueOrNull!;

      expect(UuidV4.isValid(enImport.id), isTrue);
      expect(UuidV4.isValid(esImport.id), isTrue);
      expect(enImport.id, isNot(esImport.id));

      // Unpinned es temporary connection closes immediately after operation finishes.
      expect(lifecycle.isLibraryOpen(StudyLibraryId.en), isTrue);
      expect(lifecycle.isLibraryOpen(StudyLibraryId.es), isFalse);
      expect(lifecycle.activeLeaseCount(StudyLibraryId.es), 0);

      // Physical DB files are independent.
      expect(await pool.paths.studyDbFile(StudyLibraryId.en).exists(), isTrue);
      expect(await pool.paths.studyDbFile(StudyLibraryId.es).exists(), isTrue);

      // Delete en with records; es and user original file remain intact.
      final enClipBytes = Uint8List.fromList(List<int>.generate(200, (i) => i));
      final esClipBytes = Uint8List.fromList(List<int>.generate(200, (i) => i));
      final enBlob = (await assetLedger.putAssetBytes(
        StudyLibraryId.en,
        bytes: enClipBytes,
        mimeType: 'audio/mp4',
        extension: 'm4a',
        ownerKind: AssetOwnerKind.clip,
        ownerId: 'clip-en',
      ))
          .valueOrNull!;
      final esBlob = (await assetLedger.putAssetBytes(
        StudyLibraryId.es,
        bytes: esClipBytes,
        mimeType: 'audio/mp4',
        extension: 'm4a',
        ownerKind: AssetOwnerKind.clip,
        ownerId: 'clip-es',
      ))
          .valueOrNull!;
      expect(enBlob.localRelPath, startsWith('PersistentAssets/en/'));
      expect(esBlob.localRelPath, startsWith('PersistentAssets/es/'));

      await learningRecords.saveClip(
        StudyLibraryId.en,
        ClipRecord(
          id: 'clip-en',
          mediaId: enImport.id,
          languageCode: 'en',
          title: 'EN Clip',
          startMs: 0,
          endMs: 2000,
          transcriptJson: '[]',
          audioBlobHash: enBlob.sha256,
          createdAt: 1,
          updatedAt: 1,
        ),
      );
      await learningRecords.saveClip(
        StudyLibraryId.es,
        ClipRecord(
          id: 'clip-es',
          mediaId: esImport.id,
          languageCode: 'es',
          title: 'ES Clip',
          startMs: 0,
          endMs: 2000,
          transcriptJson: '[]',
          audioBlobHash: esBlob.sha256,
          createdAt: 1,
          updatedAt: 1,
        ),
      );

      final delRes = await smartDelete.deleteMedia(
        StudyLibraryId.en,
        enImport.id,
        SmartDeleteMode.deleteWithRecords,
      );
      expect(delRes.isOk, isTrue);
      expect(
        await pool.paths.resolveRelativeFile(enBlob.localRelPath).exists(),
        isFalse,
      );
      expect(
        await pool.paths.resolveRelativeFile(esBlob.localRelPath).exists(),
        isTrue,
      );
      expect(
        (await mediaLibrary.getMediaItem(StudyLibraryId.es, esImport.id))
            .valueOrNull,
        isNotNull,
      );
      expect(await userOriginalVideo.exists(), isTrue);
    });

    test('handles concurrent background-isolate writes across libraries without lock conflicts',
        () async {
      await lifecycle.pinForegroundLibrary(StudyLibraryId.en);

      final futures = <Future<Result<MediaItemRecord, EchoError>>>[];
      for (var i = 0; i < 20; i++) {
        final lib = i.isEven ? StudyLibraryId.en : StudyLibraryId.es;
        futures.add(
          mediaLibrary.importMediaItem(
            lib,
            NewMediaItemRequest(
              mediaType: 'audio',
              title: 'Concurrent Item $i',
              sourceScheme: MediaSourceScheme.stream,
              sourceUri: 'https://cdn.example/item_$i.mp3',
            ),
          ),
        );
      }

      final results = await Future.wait(futures);
      for (final r in results) {
        expect(r.isOk, isTrue, reason: 'Unexpected error: ${r.errorOrNull}');
      }

      // Parallel FTS updates and reads on pinned en library.
      final enFirstId = results.first.valueOrNull!.id;
      await Future.wait(<Future<Object?>>[
        mediaLibrary.updatePlaybackPosition(StudyLibraryId.en, enFirstId, 1234),
        mediaLibrary.replaceSubtitleFtsCues(
          StudyLibraryId.en,
          enFirstId,
          <SubtitleFtsDocument>[
            SubtitleFtsDocument(
              mediaId: enFirstId,
              cueIndex: 0,
              languageCode: 'en',
              cueText: 'Quantum entanglement explained simply.',
            ),
          ],
        ),
        lifecycle.setLibrarySetting(StudyLibraryId.en, 'k1', '{"ok":true}'),
        lifecycle.setLibrarySetting(StudyLibraryId.es, 'k1', '{"ok":false}'),
      ]);

      final hits = (await mediaLibrary.searchSubtitleFts(
        StudyLibraryId.en,
        'entanglement',
      ))
          .valueOrNull!;
      expect(hits, hasLength(1));
      expect(
        (await lifecycle.getLibrarySetting(StudyLibraryId.es, 'k1'))
            .valueOrNull,
        '{"ok":false}',
      );
      expect(lifecycle.isLibraryOpen(StudyLibraryId.es), isFalse);
    });

    test('protects shared series cover, detaches clips with playable audio, and removes zero-ref subtitle payloads',
        () async {
      final coverBytes = Uint8List.fromList(<int>[7, 8, 9, 10, 11]);
      final clipAudioBytes =
          Uint8List.fromList(List<int>.generate(800, (i) => i % 251));

      final coverBlob = (await assetLedger.putAssetBytes(
        StudyLibraryId.en,
        bytes: coverBytes,
        mimeType: 'image/jpeg',
        extension: 'jpg',
        ownerKind: AssetOwnerKind.container,
        ownerId: 'placeholder',
      ))
          .valueOrNull!;

      final series = (await containerGroup.createContainer(
        StudyLibraryId.en,
        kind: MediaContainerKind.series,
        title: 'Shared Cover Series',
        coverBlobHash: coverBlob.sha256,
      ))
          .valueOrNull!;

      // Remove temporary bootstrap ref after container owns it.
      await assetLedger.releaseAssetRef(
        StudyLibraryId.en,
        AssetBlobRef.create(
          libraryId: StudyLibraryId.en,
          blobSha256: coverBlob.sha256,
          ownerKind: AssetOwnerKind.container,
          ownerId: 'placeholder',
        ).valueOrNull!,
      );

      final ep1 = (await mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Ep 1',
          containerId: series.id,
          episodeOrder: 1,
          sourceScheme: MediaSourceScheme.local,
          sourceUri: userOriginalVideo.path,
          coverBlobHash: coverBlob.sha256,
        ),
      ))
          .valueOrNull!;

      // Shared cover now has 2 explicit ledger rows: container + ep1.
      final refsBefore = (await assetLedger.listAssetRefs(
        StudyLibraryId.en,
        coverBlob.sha256,
      ))
          .valueOrNull!;
      expect(refsBefore, hasLength(2));

      // Attach inline subtitle payload (stored in subtitle_payloads, NOT app_settings).
      const payloadSha =
          'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc';
      final payloadJson = jsonEncode(<String, Object?>{
        'cues': <Object?>[
          <String, Object?>{'index': 0, 'text': 'Hello there'}
        ],
      });
      await mediaLibrary.saveSubtitleBinding(
        StudyLibraryId.en,
        SubtitleBindingRecord(
          id: 'bind-ep1',
          mediaId: ep1.id,
          slot: SubtitleSlot.primaryTarget,
          originType: 'local_file',
          languageCode: 'en',
          fileBlobHash: payloadSha,
          offsetMs: 0,
          updatedAt: 10,
        ),
        payload: SubtitlePayloadRecord(
          sha256: payloadSha,
          payloadJson: payloadJson,
          byteSize: payloadJson.length,
          createdAt: 10,
          updatedAt: 10,
        ),
      );

      final clipBlob = (await assetLedger.putAssetBytes(
        StudyLibraryId.en,
        bytes: clipAudioBytes,
        mimeType: 'audio/mp4',
        extension: 'm4a',
        ownerKind: AssetOwnerKind.clip,
        ownerId: 'clip-1',
      ))
          .valueOrNull!;
      await learningRecords.saveClip(
        StudyLibraryId.en,
        ClipRecord(
          id: 'clip-1',
          mediaId: ep1.id,
          languageCode: 'en',
          title: 'Detachable Clip',
          startMs: 1000,
          endMs: 3000,
          transcriptJson: '[]',
          audioBlobHash: clipBlob.sha256,
          createdAt: 10,
          updatedAt: 10,
        ),
      );
      await learningRecords.saveFlashcard(
        StudyLibraryId.en,
        FlashcardRecord(
          id: 'card-clip-only',
          languageCode: 'en',
          cardType: 'clip',
          frontText: 'Detachable',
          clipId: 'clip-1',
          audioBlobHash: clipBlob.sha256,
          dueAt: 999,
          updatedAt: 10,
        ),
      );
      await learningRecords.saveDictationItem(
        StudyLibraryId.en,
        DictationItemRecord(
          id: 'dict-1',
          languageCode: 'en',
          sourceKind: 'mistake',
          mediaId: ep1.id,
          clipId: 'clip-1',
          sentenceText: 'Hello there',
          updatedAt: 10,
        ),
      );
      await learningRecords.appendReviewLog(
        StudyLibraryId.en,
        ReviewLogRecord(
          id: 'rl-dict-1',
          targetKind: ReviewTargetKind.dictation,
          dictationItemId: 'dict-1',
          sourceModule: 'dictation',
          rating: 1,
          reviewedAt: 20,
        ),
      );

      // Keep-mode Smart Delete on ep1:
      // - hard deletes ep1 media_items row
      // - keeps series cover file & container ledger ref alive!
      // - cleans zero-ref subtitle_payloads row!
      // - keeps detached clip & ~80KB audio playable offline!
      final keepReport = (await smartDelete.deleteMedia(
        StudyLibraryId.en,
        ep1.id,
        SmartDeleteMode.keepLearningRecords,
      ))
          .valueOrNull!;
      expect(keepReport.removedMediaCount, 1);
      expect(keepReport.detachedClipCount, 1);
      expect(keepReport.deletedClipCount, 0);
      expect(
        (await mediaLibrary.getMediaItem(StudyLibraryId.en, ep1.id))
            .valueOrNull,
        isNull,
      );
      expect(
        await pool.paths.resolveRelativeFile(coverBlob.localRelPath).exists(),
        isTrue,
      );
      expect(
        (await mediaLibrary.getSubtitlePayload(StudyLibraryId.en, payloadSha))
            .valueOrNull,
        isNull,
      );

      final detachedClip = (await learningRecords.getClip(
        StudyLibraryId.en,
        'clip-1',
      ))
          .valueOrNull!;
      expect(detachedClip.isSourceDetached, isTrue);
      expect(detachedClip.mediaId, isNull);
      expect(
        (await assetLedger.readAssetBytes(StudyLibraryId.en, clipBlob.sha256))
            .valueOrNull,
        clipAudioBytes,
      );

      // Releasing only clip ref must NOT delete audio while flashcard still holds a ref.
      final remainingAfterClipRelease = (await assetLedger.releaseAssetRef(
        StudyLibraryId.en,
        AssetBlobRef.create(
          libraryId: StudyLibraryId.en,
          blobSha256: clipBlob.sha256,
          ownerKind: AssetOwnerKind.clip,
          ownerId: 'clip-1',
        ).valueOrNull!,
      ))
          .valueOrNull!;
      expect(remainingAfterClipRelease, 1);
      expect(
        await pool.paths.resolveRelativeFile(clipBlob.localRelPath).exists(),
        isTrue,
      );

      // Deleting the series container removes the last cover ref and cleans the file.
      final seriesDel = (await smartDelete.deleteSeries(
        StudyLibraryId.en,
        series.id,
        SmartDeleteMode.deleteWithRecords,
      ))
          .valueOrNull!;
      expect(seriesDel.deletedFileCount, 1);
      expect(
        await pool.paths.resolveRelativeFile(coverBlob.localRelPath).exists(),
        isFalse,
      );
      expect(await userOriginalVideo.exists(), isTrue);
    });

    test('deletes entire series with episodes and learning records in a single transaction',
        () async {
      final series = (await containerGroup.createContainer(
        StudyLibraryId.en,
        kind: MediaContainerKind.series,
        title: 'Full Purge Series',
      ))
          .valueOrNull!;
      final ep1 = (await mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Ep 1',
          containerId: series.id,
          episodeOrder: 1,
          sourceScheme: MediaSourceScheme.local,
          sourceUri: userOriginalVideo.path,
        ),
      ))
          .valueOrNull!;
      final ep2File = File(p.join(userMediaDir.path, 'episode_02.mp4'));
      await ep2File.writeAsBytes(Uint8List.fromList(<int>[5, 6, 7]));
      final ep2 = (await mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Ep 2',
          containerId: series.id,
          episodeOrder: 2,
          sourceScheme: MediaSourceScheme.local,
          sourceUri: ep2File.path,
        ),
      ))
          .valueOrNull!;

      final audio1 = (await assetLedger.putAssetBytes(
        StudyLibraryId.en,
        bytes: Uint8List.fromList(<int>[11, 22, 33]),
        mimeType: 'audio/mp4',
        extension: 'm4a',
        ownerKind: AssetOwnerKind.clip,
        ownerId: 'c1',
      ))
          .valueOrNull!;
      await learningRecords.saveClip(
        StudyLibraryId.en,
        ClipRecord(
          id: 'c1',
          mediaId: ep1.id,
          languageCode: 'en',
          title: 'Clip 1',
          startMs: 0,
          endMs: 1000,
          transcriptJson: '[]',
          audioBlobHash: audio1.sha256,
          createdAt: 1,
          updatedAt: 1,
        ),
      );
      await learningRecords.saveFlashcard(
        StudyLibraryId.en,
        FlashcardRecord(
          id: 'fc-clip-only',
          languageCode: 'en',
          cardType: 'clip',
          frontText: 'Word',
          clipId: 'c1',
          audioBlobHash: audio1.sha256,
          dueAt: 100,
          updatedAt: 1,
        ),
      );
      await learningRecords.saveDictationItem(
        StudyLibraryId.en,
        DictationItemRecord(
          id: 'di-ep2',
          languageCode: 'en',
          sourceKind: 'intensive',
          mediaId: ep2.id,
          sentenceText: 'Test line',
          updatedAt: 1,
        ),
      );

      final report = (await smartDelete.deleteSeries(
        StudyLibraryId.en,
        series.id,
        SmartDeleteMode.deleteWithRecords,
      ))
          .valueOrNull!;
      expect(report.removedMediaCount, 2);
      expect(report.deletedClipCount, 1);
      expect(report.deletedFlashcardCount, 1);
      expect(report.deletedDictationCount, 1);
      expect(report.deletedFileCount, 1);
      expect(
        (await containerGroup.getContainer(StudyLibraryId.en, series.id))
            .valueOrNull,
        isNull,
      );
      expect(
        (await learningRecords.listFlashcards(StudyLibraryId.en)).valueOrNull,
        isEmpty,
      );
      expect(
        await pool.paths.resolveRelativeFile(audio1.localRelPath).exists(),
        isFalse,
      );
      expect(await userOriginalVideo.exists(), isTrue);
      expect(await ep2File.exists(), isTrue);
    });

    test('assigns fresh UUIDv4 on same-path re-import and rejects stale D24 writes',
        () async {
      final first = (await mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'First Import',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: userOriginalVideo.path,
          contentFingerprint: 'fp-v1',
        ),
      ))
          .valueOrNull!;

      // Duplicate active import is blocked.
      final dup = await mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Duplicate',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: userOriginalVideo.path,
        ),
      );
      expect(dup.errorOrNull?.code, EchoErrorCode.duplicatePath);

      final staleExpectation = MediaTaskExpectation(
        libraryId: StudyLibraryId.en,
        mediaId: first.id,
        sourceScheme: MediaSourceScheme.local,
        sourceUri: userOriginalVideo.path,
        expectedContentFingerprint: 'fp-v1',
      );

      // Hard-delete and re-import the exact same path -> brand-new UUIDv4.
      await smartDelete.deleteMedia(
        StudyLibraryId.en,
        first.id,
        SmartDeleteMode.deleteWithRecords,
      );
      final second = (await mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Second Import',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: userOriginalVideo.path,
          contentFingerprint: 'fp-v2',
        ),
      ))
          .valueOrNull!;

      expect(UuidV4.isValid(second.id), isTrue);
      expect(second.id, isNot(first.id));

      // Stale task targeting old UUIDv4 is rejected without touching new item.
      final staleRes = await mediaLibrary.saveSubtitleBinding(
        StudyLibraryId.en,
        SubtitleBindingRecord(
          id: 'stale-bind',
          mediaId: first.id,
          slot: SubtitleSlot.primaryTarget,
          originType: 'ai_asr',
          languageCode: 'en',
          updatedAt: 99,
        ),
        expectation: staleExpectation,
      );
      expect(staleRes.errorOrNull?.code, EchoErrorCode.notFound);
      expect(
        (await mediaLibrary.listSubtitleBindings(StudyLibraryId.en, second.id))
            .valueOrNull,
        isEmpty,
      );

      // Stale fingerprint on live UUIDv4 returns staleTarget ("结果已过期").
      final mismatchedFpRes = await mediaLibrary.validateTaskTarget(
        StudyLibraryId.en,
        MediaTaskExpectation(
          libraryId: StudyLibraryId.en,
          mediaId: second.id,
          sourceScheme: MediaSourceScheme.local,
          sourceUri: userOriginalVideo.path,
          expectedContentFingerprint: 'fp-v1',
        ),
      );
      expect(mismatchedFpRes.errorOrNull?.code, EchoErrorCode.staleTarget);
    });

    test('protects global shared downloads across libraries and marks deleted connections unavailable on read',
        () async {
      await globalStorage.saveRemoteConnection(
        RemoteConnectionRecord(
          id: 'dav-home',
          protocol: RemoteProtocol.webdav,
          name: 'Home WebDAV',
          endpointUrl: 'https://dav.home.local/',
          updatedAt: 1,
        ),
      );
      final enItem = (await mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        const NewMediaItemRequest(
          mediaType: 'audio',
          title: 'Remote Podcast',
          sourceScheme: MediaSourceScheme.webdav,
          sourceUri: 'https://dav.home.local/pod1.mp3',
          sourceConnId: 'dav-home',
        ),
      ))
          .valueOrNull!;

      final sharedFile = File(p.join(tempDir.path, 'SharedDownloads', 'pod1.mp3'));
      await sharedFile.parent.create(recursive: true);
      await sharedFile.writeAsBytes(Uint8List.fromList(<int>[9, 9, 9, 9]));

      await globalStorage.upsertSharedDownloadWithRef(
        download: const SharedDownloadRecord(
          id: 'dl-pod1',
          downloadKey: 'webdav:dav-home:pod1.mp3',
          localRelPath: 'SharedDownloads/pod1.mp3',
          byteSize: 4,
          mimeType: 'audio/mpeg',
          sourceConnId: 'dav-home',
          sourceUri: 'https://dav.home.local/pod1.mp3',
          createdAt: 1,
          updatedAt: 1,
        ),
        libraryId: StudyLibraryId.en,
        ownerId: enItem.id,
      );
      await globalStorage.upsertSharedDownloadWithRef(
        download: const SharedDownloadRecord(
          id: 'dl-pod1',
          downloadKey: 'webdav:dav-home:pod1.mp3',
          localRelPath: 'SharedDownloads/pod1.mp3',
          byteSize: 4,
          mimeType: 'audio/mpeg',
          sourceConnId: 'dav-home',
          sourceUri: 'https://dav.home.local/pod1.mp3',
          createdAt: 1,
          updatedAt: 1,
        ),
        libraryId: StudyLibraryId.es,
        ownerId: 'es-item-1',
      );

      // Delete global connection: does NOT scan/open es DB and does NOT delete shared download.
      await globalStorage.deleteRemoteConnection('dav-home');
      expect(lifecycle.isLibraryOpen(StudyLibraryId.es), isFalse);
      expect(await sharedFile.exists(), isTrue);

      // Read-time availability check reports sourceUnavailable.
      final detail = (await mediaLibrary.loadMediaDetail(
        StudyLibraryId.en,
        enItem.id,
      ))
          .valueOrNull!;
      expect(detail.sourceAvailability, MediaSourceAvailability.sourceUnavailable);

      // Deleting en media item via Smart Delete does NOT delete global shared download.
      await smartDelete.deleteMedia(
        StudyLibraryId.en,
        enItem.id,
        SmartDeleteMode.deleteWithRecords,
      );
      expect(await sharedFile.exists(), isTrue);

      // Release en ref -> es still owns one ref, file stays on disk.
      final rem1 = (await globalStorage.releaseSharedDownloadRef(
        downloadId: 'dl-pod1',
        libraryId: StudyLibraryId.en,
        ownerId: enItem.id,
      ))
          .valueOrNull!;
      expect(rem1, 1);
      expect(await sharedFile.exists(), isTrue);

      // Release last (es) ref -> file is asynchronously deleted.
      final rem2 = (await globalStorage.releaseSharedDownloadRef(
        downloadId: 'dl-pod1',
        libraryId: StudyLibraryId.es,
        ownerId: 'es-item-1',
      ))
          .valueOrNull!;
      expect(rem2, 0);
      expect(await sharedFile.exists(), isFalse);
    });

    test('sweeps orphan CAS files safely and guards against path traversal',
        () async {
      final active = (await assetLedger.putAssetBytes(
        StudyLibraryId.en,
        bytes: Uint8List.fromList(<int>[1, 1, 2, 3, 5]),
        mimeType: 'audio/mp4',
        extension: 'm4a',
        ownerKind: AssetOwnerKind.clip,
        ownerId: 'live-clip',
      ))
          .valueOrNull!;

      final orphanFile = File(
        p.join(
          pool.paths.libraryAssetsDir(StudyLibraryId.en).path,
          'ff',
          'orphan_residual.m4a',
        ),
      );
      await orphanFile.parent.create(recursive: true);
      await orphanFile.writeAsBytes(Uint8List.fromList(<int>[9, 8, 7]));

      // Respect minAge grace window.
      final skippedSweep = (await assetLedger.sweepOrphanAssetFiles(
        StudyLibraryId.en,
        minAge: const Duration(minutes: 5),
      ))
          .valueOrNull!;
      expect(skippedSweep.skippedRecentFileCount, 1);
      expect(await orphanFile.exists(), isTrue);

      // Deterministic cleanup with minAge: Duration.zero removes orphan only.
      final sweep = (await assetLedger.sweepOrphanAssetFiles(
        StudyLibraryId.en,
        minAge: Duration.zero,
      ))
          .valueOrNull!;
      expect(sweep.deletedOrphanFileCount, 1);
      expect(sweep.preservedActiveBlobCount, 1);
      expect(await orphanFile.exists(), isFalse);
      expect(
        await pool.paths.resolveRelativeFile(active.localRelPath).exists(),
        isTrue,
      );

      // Sibling prefix and traversal checks.
      final enDir = pool.paths.libraryAssetsDir(StudyLibraryId.en);
      expect(
        StoragePaths.isStrictlyInside(
          enDir,
          File(p.join(enDir.path, '..', 'en2', 'a.m4a')),
        ),
        isFalse,
      );
      expect(
        StoragePaths.isStrictlyInside(
          enDir,
          File(p.join(enDir.path, '..', 'es', 'a.m4a')),
        ),
        isFalse,
      );
    });

    test('persists encrypted global secrets, active library pointer, and level mirrors',
        () async {
      await globalStorage.setActiveLibraryId(StudyLibraryId.ja);
      expect(
        (await globalStorage.getActiveLibraryId()).valueOrNull,
        StudyLibraryId.ja,
      );
      await globalStorage.upsertLevelMirror(
        const LanguageLevelMirrorRecord(
          languageCode: 'ja',
          levelLabel: 'N5',
          updatedAt: 42,
        ),
      );
      expect(
        (await globalStorage.listLevelMirrors()).valueOrNull!.single.levelLabel,
        'N5',
      );

      final ref = (await globalStorage.putSecret(plaintext: 'sk-test-secret'))
          .valueOrNull!;
      expect((await globalStorage.getSecret(ref)).valueOrNull, 'sk-test-secret');
      await globalStorage.deleteSecret(ref);
      expect((await globalStorage.getSecret(ref)).valueOrNull, isNull);
    });

    test('enforces D26/D27 container uniqueness, D38/D39 batch updates, cover replacement, and D24 clip rejection',
        () async {
      final s1 = (await containerGroup.createContainer(
        StudyLibraryId.en,
        kind: MediaContainerKind.series,
        title: 'Overlap Title',
      ))
          .valueOrNull!;
      final p1 = await containerGroup.createContainer(
        StudyLibraryId.en,
        kind: MediaContainerKind.podcast,
        title: 'Overlap Title',
      );
      expect(p1.isOk, isTrue);

      final sDup = await containerGroup.createContainer(
        StudyLibraryId.en,
        kind: MediaContainerKind.series,
        title: 'Overlap Title',
      );
      expect(sDup.errorOrNull?.code, EchoErrorCode.duplicateSeriesName);

      final ep1 = (await mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Ep1',
          containerId: s1.id,
          episodeOrder: 1,
          sourceScheme: MediaSourceScheme.local,
          sourceUri: userOriginalVideo.path,
        ),
      ))
          .valueOrNull!;
      final ep2File = File(p.join(userMediaDir.path, 'ep2_batch.mp4'));
      await ep2File.writeAsBytes(Uint8List.fromList(<int>[4, 5, 6]));
      final ep2 = (await mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Ep2',
          containerId: s1.id,
          episodeOrder: 2,
          sourceScheme: MediaSourceScheme.local,
          sourceUri: ep2File.path,
        ),
      ))
          .valueOrNull!;

      final skipReport = (await mediaLibrary.applySeriesSkipConfig(
        StudyLibraryId.en,
        s1.id,
        SkipIntroOutroConfig(introDurationMs: 45000, outroDurationMs: 90000),
      ))
          .valueOrNull!;
      expect(skipReport.updatedEpisodeCount, 2);
      expect(
        (await mediaLibrary.getMediaItem(StudyLibraryId.en, ep2.id))
            .valueOrNull!
            .skipOutroMs,
        90000,
      );

      final audioApply = (await mediaLibrary.applySeriesAudioTrackConfig(
        StudyLibraryId.en,
        s1.id,
        trackId: 'track-en-2',
        delayMs: 500,
        gainDb: 3,
        matchingEpisodeIds: <String>{ep1.id},
      ))
          .valueOrNull!;
      expect(audioApply.updatedEpisodeCount, 1);
      expect(audioApply.skippedEpisodeCount, 1);
      expect(
        (await mediaLibrary.listAudioTrackSettings(StudyLibraryId.en, ep1.id))
            .valueOrNull!
            .single
            .delayMs,
        500,
      );
      expect(
        (await mediaLibrary.listAudioTrackSettings(StudyLibraryId.en, ep2.id))
            .valueOrNull,
        isEmpty,
      );

      // Cover replacement cleans zero-ref old cover file asynchronously.
      final oldCover = (await assetLedger.putAssetBytes(
        StudyLibraryId.en,
        bytes: Uint8List.fromList(<int>[1, 2, 3, 40]),
        mimeType: 'image/jpeg',
        extension: 'jpg',
        ownerKind: AssetOwnerKind.media,
        ownerId: ep1.id,
      ))
          .valueOrNull!;
      await mediaLibrary.updateMediaCover(
        StudyLibraryId.en,
        ep1.id,
        oldCover.sha256,
      );
      final newCover = (await assetLedger.putAssetBytes(
        StudyLibraryId.en,
        bytes: Uint8List.fromList(<int>[5, 6, 7, 80]),
        mimeType: 'image/jpeg',
        extension: 'jpg',
        ownerKind: AssetOwnerKind.media,
        ownerId: ep1.id,
      ))
          .valueOrNull!;
      await mediaLibrary.updateMediaCover(
        StudyLibraryId.en,
        ep1.id,
        newCover.sha256,
      );
      expect(
        await pool.paths.resolveRelativeFile(oldCover.localRelPath).exists(),
        isFalse,
      );
      expect(
        await pool.paths.resolveRelativeFile(newCover.localRelPath).exists(),
        isTrue,
      );

      // saveSubtitleBinding rejects mismatched fileBlobHash vs payload.sha256.
      const mismatchSha =
          'dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd';
      const otherSha =
          'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';
      final mismatchRes = await mediaLibrary.saveSubtitleBinding(
        StudyLibraryId.en,
        SubtitleBindingRecord(
          id: 'b-mismatch',
          mediaId: ep1.id,
          slot: SubtitleSlot.primaryTarget,
          originType: 'local_file',
          languageCode: 'en',
          fileBlobHash: mismatchSha,
          updatedAt: 1,
        ),
        payload: const SubtitlePayloadRecord(
          sha256: otherSha,
          payloadJson: '{"cues":[]}',
          byteSize: 11,
          createdAt: 1,
          updatedAt: 1,
        ),
      );
      expect(mismatchRes.errorOrNull?.code, EchoErrorCode.invalidInput);

      // Stale D24 saveClip rolls back without persisting clip or asset ref.
      final clipBlob = (await assetLedger.putAssetBytes(
        StudyLibraryId.en,
        bytes: Uint8List.fromList(<int>[21, 22, 23]),
        mimeType: 'audio/mp4',
        extension: 'm4a',
        ownerKind: AssetOwnerKind.clip,
        ownerId: 'bootstrap-owner',
      ))
          .valueOrNull!;
      final staleClipRes = await learningRecords.saveClip(
        StudyLibraryId.en,
        ClipRecord(
          id: 'stale-clip',
          mediaId: ep1.id,
          languageCode: 'en',
          title: 'Stale',
          startMs: 0,
          endMs: 1000,
          transcriptJson: '[]',
          audioBlobHash: clipBlob.sha256,
          createdAt: 1,
          updatedAt: 1,
        ),
        expectation: MediaTaskExpectation(
          libraryId: StudyLibraryId.en,
          mediaId: ep1.id,
          sourceScheme: MediaSourceScheme.local,
          sourceUri: '/different/path.mp4',
        ),
      );
      expect(staleClipRes.errorOrNull?.code, EchoErrorCode.staleTarget);
      expect(
        (await learningRecords.getClip(StudyLibraryId.en, 'stale-clip'))
            .valueOrNull,
        isNull,
      );
      expect(
        (await assetLedger.listAssetRefsByOwner(
          StudyLibraryId.en,
          AssetOwnerKind.clip,
          'stale-clip',
        ))
            .valueOrNull,
        isEmpty,
      );
    });

    test('contains zero deleteSync calls in core_database, adapter_storage, and storage_maintenance_service',
        () async {
      final roots = <Directory>[
        Directory(p.join('..', 'core_database', 'lib')),
        Directory('lib'),
      ];
      for (final dir in roots) {
        expect(await dir.exists(), isTrue, reason: 'Missing ${dir.path}');
        await for (final entity in dir.list(recursive: true)) {
          if (entity is! File || !entity.path.endsWith('.dart')) continue;
          final content = await entity.readAsString();
          expect(
            content.contains('deleteSync'),
            isFalse,
            reason: 'Found forbidden deleteSync in ${entity.path}',
          );
        }
      }
      final maintenanceFile = File(
        p.join('lib', 'src', 'drift_storage_maintenance_service.dart'),
      );
      expect(await maintenanceFile.exists(), isTrue);
      expect(
        (await maintenanceFile.readAsString()).contains('deleteSync'),
        isFalse,
        reason: 'Found forbidden deleteSync in drift_storage_maintenance_service.dart',
      );
    });

    test('handles FTS5 punctuation, createdAt added sort, shared secrets, uppercase hashes, cancel sweep, pin/unpin race, and concurrent same-SHA puts',
        () async {
      // 1. Shared credentialRef survives deleting one provider instance.
      final secretRef = (await globalStorage.putSecret(plaintext: 'shared-key'))
          .valueOrNull!;
      await globalStorage.saveServiceProvider(
        ServiceProviderInstance(
          instanceId: 'p1',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.subdlOfficial,
          displayName: 'P1',
          enabled: true,
          credentialRef: secretRef,
        ),
      );
      await globalStorage.saveServiceProvider(
        ServiceProviderInstance(
          instanceId: 'p2',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.subdlOfficial,
          displayName: 'P2',
          enabled: true,
          credentialRef: secretRef,
        ),
      );
      await globalStorage.deleteServiceProvider('p1');
      expect((await globalStorage.getSecret(secretRef)).valueOrNull, 'shared-key');
      await globalStorage.deleteServiceProvider('p2');
      expect((await globalStorage.getSecret(secretRef)).valueOrNull, isNull);

      // 2. FTS5 special characters never trigger syntax errors.
      final older = (await mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        const NewMediaItemRequest(
          mediaType: 'video',
          title: 'Older Item',
          sourceScheme: MediaSourceScheme.stream,
          sourceUri: 'https://cdn.example/older.mp4',
        ),
      ))
          .valueOrNull!;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final newer = (await mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        const NewMediaItemRequest(
          mediaType: 'video',
          title: 'Newer Item',
          sourceScheme: MediaSourceScheme.stream,
          sourceUri: 'https://cdn.example/newer.mp4',
        ),
      ))
          .valueOrNull!;
      await mediaLibrary.replaceSubtitleFtsCues(
        StudyLibraryId.en,
        newer.id,
        <SubtitleFtsDocument>[
          SubtitleFtsDocument(
            mediaId: newer.id,
            cueIndex: 0,
            languageCode: 'en',
            cueText: 'Check out foo-bar: (quoted "test")!',
          ),
        ],
      );
      final punctHits = await mediaLibrary.searchSubtitleFts(
        StudyLibraryId.en,
        'foo-bar: (quoted "test")',
      );
      expect(punctHits.isOk, isTrue);
      expect(punctHits.valueOrNull!.single.mediaId, newer.id);

      // 3. LibrarySort.added orders by createdAt DESC rather than random UUIDv4.
      final byAdded = (await mediaLibrary.listLibraryEntries(
        StudyLibraryId.en,
        sort: LibrarySort.added,
      ))
          .valueOrNull!;
      expect(byAdded.map((e) => e.id).toList(), <String>[newer.id, older.id]);

      // 4. listLibraryEntries picks first episode by (episodeOrder ASC, title ASC).
      final series = (await containerGroup.createContainer(
        StudyLibraryId.en,
        kind: MediaContainerKind.series,
        title: 'Ordered Series',
      ))
          .valueOrNull!;
      await mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Episode 10',
          containerId: series.id,
          episodeOrder: 10,
          sourceScheme: MediaSourceScheme.stream,
          sourceUri: 'https://cdn.example/ep10.mp4',
        ),
      );
      await mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Episode 2',
          containerId: series.id,
          episodeOrder: 2,
          sourceScheme: MediaSourceScheme.stream,
          sourceUri: 'https://cdn.example/ep2.mp4',
        ),
      );
      final seriesEntries = (await mediaLibrary.listLibraryEntries(
        StudyLibraryId.en,
        filter: MediaFilter.series,
      ))
          .valueOrNull!;
      expect(seriesEntries.single.sourceUri, 'https://cdn.example/ep2.mp4');

      // 5. Uppercase SHA-256 hashes normalize cleanly in subtitle bindings & covers.
      const upperSha =
          'FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF';
      final bindRes = await mediaLibrary.saveSubtitleBinding(
        StudyLibraryId.en,
        SubtitleBindingRecord(
          id: 'bind-upper',
          mediaId: newer.id,
          slot: SubtitleSlot.primaryTarget,
          originType: 'local_file',
          languageCode: 'en',
          fileBlobHash: upperSha,
          updatedAt: 1,
        ),
        payload: const SubtitlePayloadRecord(
          sha256: upperSha,
          payloadJson: '{"cues":[]}',
          byteSize: 11,
          createdAt: 1,
          updatedAt: 1,
        ),
      );
      expect(bindRes.isOk, isTrue, reason: '${bindRes.errorOrNull}');
      expect(
        (await mediaLibrary.getSubtitlePayload(StudyLibraryId.en, upperSha))
            .valueOrNull
            ?.sha256,
        upperSha.toLowerCase(),
      );

      // 6. Concurrent same-SHA putAssetBytes serialize cleanly with durable file.
      final sharedBytes = Uint8List.fromList(List<int>.generate(64, (i) => i + 3));
      final puts = await Future.wait(
        List<Future<Result<AssetBlobRecord, EchoError>>>.generate(
          6,
          (i) => assetLedger.putAssetBytes(
            StudyLibraryId.en,
            bytes: sharedBytes,
            mimeType: 'audio/mp4',
            extension: 'm4a',
            ownerKind: AssetOwnerKind.clip,
            ownerId: 'concurrent-clip-$i',
          ),
        ),
      );
      for (final res in puts) {
        expect(res.isOk, isTrue);
      }
      final sharedSha = puts.first.valueOrNull!.sha256;
      expect(
        (await assetLedger.listAssetRefs(StudyLibraryId.en, sharedSha))
            .valueOrNull,
        hasLength(6),
      );
      expect(
        (await assetLedger.readAssetBytes(StudyLibraryId.en, sharedSha))
            .valueOrNull,
        sharedBytes,
      );

      // 7. sweepOrphanAssetFiles honors CancelToken.
      final cancelled = CancelToken()..cancel();
      final cancelRes = await assetLedger.sweepOrphanAssetFiles(
        StudyLibraryId.en,
        cancelToken: cancelled,
      );
      expect(cancelRes.errorOrNull?.code, EchoErrorCode.cancelled);

      // 8. Concurrent pin/unpin during open does not leak an unpinned connection.
      final pinFuture = lifecycle.pinForegroundLibrary(StudyLibraryId.ko);
      final unpinFuture = lifecycle.unpinForegroundLibrary(StudyLibraryId.ko);
      await Future.wait(<Future<Object?>>[pinFuture, unpinFuture]);
      expect(lifecycle.isLibraryOpen(StudyLibraryId.ko), isFalse);
    });

    test(
      'saveDictationAttemptAtomically rolls back dictation upsert on log failure and replays idempotently by reviewLog.id',
      () async {
        final now = DateTime.utc(2026, 12, 26, 4, 0).millisecondsSinceEpoch;
        final mistakeBlob = (await assetLedger.putAssetBytes(
          StudyLibraryId.en,
          bytes: Uint8List.fromList(List<int>.generate(24, (i) => i + 9)),
          mimeType: 'audio/mp4',
          extension: 'm4a',
          ownerKind: AssetOwnerKind.clip,
          ownerId: 'clip-seed-owner',
        ))
            .valueOrNull!;

        // 1. Failing review log FK rolls back dictation_items upsert & refs.
        final rollbackRes = await learningRecords.saveDictationAttemptAtomically(
          StudyLibraryId.en,
          dictationItem: DictationItemRecord(
            id: 'mistake-rollback-1',
            languageCode: 'en',
            sourceKind: 'mistake',
            sentenceText: 'Rollback me.',
            audioBlobHash: mistakeBlob.sha256,
            mistakeCount: 1,
            lastPracticedAt: now,
            updatedAt: now,
          ),
          reviewLog: ReviewLogRecord(
            id: 'attempt-rollback-1',
            targetKind: ReviewTargetKind.flashcard,
            cardId: 'missing-card-id',
            sourceModule: 'dictation',
            rating: 1,
            elapsedMs: 120,
            reviewedAt: now,
          ),
        );
        expect(rollbackRes.isErr, isTrue);
        expect(
          (await learningRecords.getDictationItem(
            StudyLibraryId.en,
            'mistake-rollback-1',
          ))
              .valueOrNull,
          isNull,
        );
        expect(
          (await learningRecords.listReviewLogs(StudyLibraryId.en)).valueOrNull,
          isEmpty,
        );
        final refsAfterRollback =
            (await assetLedger.listAssetRefs(StudyLibraryId.en, mistakeBlob.sha256))
                .valueOrNull!;
        expect(
          refsAfterRollback.where((r) => r.ownerId == 'mistake-rollback-1'),
          isEmpty,
        );

        // 2. Successful commit followed by retry with same reviewLog.id is idempotent.
        final firstOk = await learningRecords.saveDictationAttemptAtomically(
          StudyLibraryId.en,
          dictationItem: DictationItemRecord(
            id: 'mistake-idem-1',
            languageCode: 'en',
            sourceKind: 'mistake',
            sentenceText: 'Stay atomic.',
            audioBlobHash: mistakeBlob.sha256,
            mistakeCount: 1,
            lastPracticedAt: now,
            updatedAt: now,
          ),
          reviewLog: ReviewLogRecord(
            id: 'attempt-idem-1',
            targetKind: ReviewTargetKind.dictation,
            dictationItemId: 'mistake-idem-1',
            sourceModule: 'dictation',
            rating: 1,
            elapsedMs: 250,
            reviewedAt: now,
          ),
        );
        expect(firstOk.isOk, isTrue);

        final replayOk = await learningRecords.saveDictationAttemptAtomically(
          StudyLibraryId.en,
          dictationItem: DictationItemRecord(
            id: 'mistake-idem-1',
            languageCode: 'en',
            sourceKind: 'mistake',
            sentenceText: 'Stay atomic.',
            audioBlobHash: mistakeBlob.sha256,
            mistakeCount: 99,
            lastPracticedAt: now + 1000,
            updatedAt: now + 1000,
          ),
          reviewLog: ReviewLogRecord(
            id: 'attempt-idem-1',
            targetKind: ReviewTargetKind.dictation,
            dictationItemId: 'mistake-idem-1',
            sourceModule: 'dictation',
            rating: 1,
            elapsedMs: 250,
            reviewedAt: now + 1000,
          ),
        );
        expect(replayOk.isOk, isTrue);
        expect(
          (await learningRecords.getDictationItem(
            StudyLibraryId.en,
            'mistake-idem-1',
          ))
              .valueOrNull!
              .mistakeCount,
          1,
        );
        final logs = (await learningRecords.listReviewLogs(
          StudyLibraryId.en,
          targetKind: ReviewTargetKind.dictation,
          targetId: 'mistake-idem-1',
        ))
            .valueOrNull!;
        expect(logs, hasLength(1));

        // 3. Rejects mismatched languageCode / dictationItemId before touching DB.
        final langMismatch =
            await learningRecords.saveDictationAttemptAtomically(
          StudyLibraryId.en,
          dictationItem: DictationItemRecord(
            id: 'mistake-ja-bad',
            languageCode: 'ja',
            sourceKind: 'mistake',
            sentenceText: 'Wrong lib.',
            mistakeCount: 1,
            updatedAt: now,
          ),
          reviewLog: ReviewLogRecord(
            id: 'attempt-bad-lang',
            targetKind: ReviewTargetKind.dictation,
            dictationItemId: 'mistake-ja-bad',
            sourceModule: 'dictation',
            rating: 1,
            reviewedAt: now,
          ),
        );
        expect(langMismatch.errorOrNull?.code, EchoErrorCode.invalidInput);

        // 4. Rejects contradictory replay payload sharing the same reviewLog.id.
        final conflictReplay =
            await learningRecords.saveDictationAttemptAtomically(
          StudyLibraryId.en,
          dictationItem: DictationItemRecord(
            id: 'mistake-idem-1',
            languageCode: 'en',
            sourceKind: 'mistake',
            sentenceText: 'Stay atomic.',
            audioBlobHash: mistakeBlob.sha256,
            mistakeCount: 2,
            updatedAt: now + 2000,
          ),
          reviewLog: ReviewLogRecord(
            id: 'attempt-idem-1',
            targetKind: ReviewTargetKind.dictation,
            dictationItemId: 'mistake-idem-1',
            sourceModule: 'dictation',
            rating: 4,
            elapsedMs: 250,
            reviewedAt: now + 2000,
          ),
        );
        expect(conflictReplay.errorOrNull?.code, EchoErrorCode.invalidInput);

        // 5. Real clip flashcard wrong attempt commits mistake row + flashcard log atomically and replays idempotently.
        await learningRecords.saveFlashcard(
          StudyLibraryId.en,
          FlashcardRecord(
            id: 'card-real-clip-idem',
            languageCode: 'en',
            cardType: 'clip',
            frontText: 'Real clip',
            dueAt: now,
            updatedAt: now,
          ),
        );
        final cardMistake = DictationItemRecord(
          id: 'mistake-for-card-1',
          languageCode: 'en',
          sourceKind: 'mistake',
          sentenceText: 'Real clip sentence.',
          mistakeCount: 1,
          updatedAt: now,
        );
        final cardLog = ReviewLogRecord(
          id: 'attempt-card-idem-1',
          targetKind: ReviewTargetKind.flashcard,
          cardId: 'card-real-clip-idem',
          sourceModule: 'dictation',
          rating: 1,
          elapsedMs: 400,
          reviewedAt: now,
        );
        expect(
          (await learningRecords.saveDictationAttemptAtomically(
            StudyLibraryId.en,
            dictationItem: cardMistake,
            reviewLog: cardLog,
          ))
              .isOk,
          isTrue,
        );
        expect(
          (await learningRecords.saveDictationAttemptAtomically(
            StudyLibraryId.en,
            dictationItem: DictationItemRecord(
              id: 'mistake-for-card-1',
              languageCode: 'en',
              sourceKind: 'mistake',
              sentenceText: 'Real clip sentence.',
              mistakeCount: 7,
              updatedAt: now + 500,
            ),
            reviewLog: cardLog,
          ))
              .isOk,
          isTrue,
        );
        expect(
          (await learningRecords.getDictationItem(
            StudyLibraryId.en,
            'mistake-for-card-1',
          ))
              .valueOrNull!
              .mistakeCount,
          1,
        );
        expect(
          (await learningRecords.listReviewLogs(
            StudyLibraryId.en,
            targetKind: ReviewTargetKind.flashcard,
            targetId: 'card-real-clip-idem',
          ))
              .valueOrNull,
          hasLength(1),
        );

        // 6. Rejects untrimmed reviewLog.id.
        final untrimmed = await learningRecords.saveDictationAttemptAtomically(
          StudyLibraryId.en,
          reviewLog: ReviewLogRecord(
            id: ' attempt-card-idem-1 ',
            targetKind: ReviewTargetKind.flashcard,
            cardId: 'card-real-clip-idem',
            sourceModule: 'dictation',
            rating: 1,
            reviewedAt: now,
          ),
        );
        expect(untrimmed.errorOrNull?.code, EchoErrorCode.invalidInput);
      },
    );
  });
}
