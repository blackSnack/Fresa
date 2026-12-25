import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_storage/src/database_connection_pool.dart';
import 'package:adapter_storage/src/sqlite_asset_ledger_adapter.dart';
import 'package:adapter_storage/src/sqlite_learning_record_adapter.dart';
import 'package:adapter_storage/src/sqlite_media_library_adapter.dart';
import 'package:adapter_storage/src/sqlite_smart_delete_adapter.dart';
import 'package:adapter_storage/src/storage_paths.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:engine_library/engine_library.dart';
import 'package:test/test.dart';

Uint8List _sampleM4aBytes([int seed = 1]) {
  final data = Uint8List(256);
  const header = <int>[
    0x00, 0x00, 0x00, 0x18,
    0x66, 0x74, 0x79, 0x70,
    0x4D, 0x34, 0x41, 0x20,
    0x00, 0x00, 0x00, 0x00,
    0x4D, 0x34, 0x41, 0x20,
    0x6D, 0x70, 0x34, 0x32,
  ];
  data.setRange(0, header.length, header);
  for (var i = header.length; i < data.length; i++) {
    data[i] = (i * 13 + seed) & 0xFF;
  }
  return data;
}

AtomicClipCommitRequest _buildRequest({
  required StudyLibraryId libraryId,
  required String mediaId,
  required String clipId,
  required String cardId,
  required String dictationId,
  required Uint8List audioBytes,
  String audioBlobHash = '',
  String? languageCodeOverride,
  int startMs = 1000,
  int endMs = 4000,
  int nowMs = 1700000000000,
}) {
  final lang = languageCodeOverride ?? libraryId.value;
  return AtomicClipCommitRequest(
    audioBytes: audioBytes,
    mimeType: 'audio/mp4',
    extension: 'm4a',
    clip: ClipRecord(
      id: clipId,
      mediaId: mediaId,
      languageCode: lang,
      title: 'Test Clip $clipId',
      startMs: startMs,
      endMs: endMs,
      transcriptJson: '{"text":"Hello","translation":"你好"}',
      audioBlobHash: audioBlobHash,
      createdAt: nowMs,
      updatedAt: nowMs,
    ),
    flashcard: FlashcardRecord(
      id: cardId,
      languageCode: lang,
      cardType: 'clip',
      frontText: 'Test Clip $clipId',
      backMeaning: '你好',
      contextSentence: 'Hello',
      contextTrans: '你好',
      mediaId: mediaId,
      clipId: clipId,
      timestampMs: startMs,
      audioBlobHash: audioBlobHash,
      dueAt: nowMs,
      updatedAt: nowMs,
    ),
    dictationItem: DictationItemRecord(
      id: dictationId,
      languageCode: lang,
      sourceKind: 'intensive',
      mediaId: mediaId,
      clipId: clipId,
      sentenceText: 'Hello',
      translationText: '你好',
      audioBlobHash: audioBlobHash,
      updatedAt: nowMs,
    ),
  );
}

void main() {
  late Directory tempDir;
  late StorageDatabasePool pool;
  late SqliteMediaLibraryAdapter mediaLibrary;
  late SqliteLearningRecordAdapter learningRecords;
  late SqliteAssetLedgerAdapter assetLedger;
  late SqliteSmartDeleteAdapter smartDelete;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_atomic_clip_test_');
    pool = StorageDatabasePool(rootDir: tempDir);
    mediaLibrary = SqliteMediaLibraryAdapter(pool: pool);
    learningRecords = SqliteLearningRecordAdapter(pool: pool);
    assetLedger = SqliteAssetLedgerAdapter(pool: pool);
    smartDelete = SqliteSmartDeleteAdapter(pool: pool);
  });

  tearDown(() async {
    await pool.closeAll();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<MediaItemRecord> seedMedia(StudyLibraryId libraryId) async {
    final res = await mediaLibrary.importMediaItem(
      libraryId,
      const NewMediaItemRequest(
        mediaType: 'video',
        title: 'Lesson',
        sourceScheme: MediaSourceScheme.webdav,
        sourceUri: 'https://dav.example.com/lesson.mkv',
      ),
    );
    expect(res.isOk, isTrue);
    return res.valueOrNull!;
  }

  group('SqliteLearningRecordAdapter.saveClipBundleAtomically (#154)', () {
    test(
      'commits blob, 3 independent asset_blob_refs, and all 3 rows in one transaction; releasing refs cleans disk only at zero',
      () async {
        final media = await seedMedia(StudyLibraryId.ja);
        final audio = _sampleM4aBytes(7);
        final expectedHash = sha256.convert(audio).toString();
        final req = _buildRequest(
          libraryId: StudyLibraryId.ja,
          mediaId: media.id,
          clipId: 'clip-ja-1',
          cardId: 'card-ja-1',
          dictationId: 'dict-ja-1',
          audioBytes: audio,
        );

        final res = await learningRecords.saveClipBundleAtomically(
          StudyLibraryId.ja,
          req,
        );
        expect(res.isOk, isTrue);
        final committed = res.valueOrNull!;
        expect(committed.assetBlob.sha256, expectedHash);
        expect(committed.clip.audioBlobHash, expectedHash);
        expect(committed.flashcard.audioBlobHash, expectedHash);
        expect(committed.dictationItem.audioBlobHash, expectedHash);

        final blobFile = pool.paths.resolveRelativeFile(
          committed.assetBlob.localRelPath,
        );
        expect(committed.assetBlob.localRelPath,
            startsWith('PersistentAssets/ja/'));
        expect(await blobFile.exists(), isTrue);

        final refs = (await assetLedger.listAssetRefs(
          StudyLibraryId.ja,
          expectedHash,
        ))
            .valueOrNull!;
        expect(refs, hasLength(3));
        expect(
          refs.map((r) => (r.ownerKind, r.ownerId)).toSet(),
          <(AssetOwnerKind, String)>{
            (AssetOwnerKind.clip, 'clip-ja-1'),
            (AssetOwnerKind.flashcard, 'card-ja-1'),
            (AssetOwnerKind.dictation, 'dict-ja-1'),
          },
        );

        // Business rows persisted.
        expect(
          (await learningRecords.getClip(StudyLibraryId.ja, 'clip-ja-1'))
              .valueOrNull,
          isNotNull,
        );
        expect(
          (await learningRecords.getFlashcard(StudyLibraryId.ja, 'card-ja-1'))
              .valueOrNull,
          isNotNull,
        );
        expect(
          (await learningRecords.getDictationItem(
            StudyLibraryId.ja,
            'dict-ja-1',
          ))
              .valueOrNull,
          isNotNull,
        );

        // Releasing clip ref leaves flashcard & dictation refs and disk file alive.
        final rem1 = (await assetLedger.releaseAssetRef(
          StudyLibraryId.ja,
          AssetBlobRef.create(
            libraryId: StudyLibraryId.ja,
            blobSha256: expectedHash,
            ownerKind: AssetOwnerKind.clip,
            ownerId: 'clip-ja-1',
          ).valueOrNull!,
        ))
            .valueOrNull!;
        expect(rem1, 2);
        expect(await blobFile.exists(), isTrue);

        // Releasing flashcard ref leaves dictation ref and disk file alive.
        final rem2 = (await assetLedger.releaseAssetRef(
          StudyLibraryId.ja,
          AssetBlobRef.create(
            libraryId: StudyLibraryId.ja,
            blobSha256: expectedHash,
            ownerKind: AssetOwnerKind.flashcard,
            ownerId: 'card-ja-1',
          ).valueOrNull!,
        ))
            .valueOrNull!;
        expect(rem2, 1);
        expect(await blobFile.exists(), isTrue);

        // Attempting to release the final ref while the clips row still exists
        // is blocked by ON DELETE RESTRICT FK (no premature physical deletion).
        final restricted = await assetLedger.releaseAssetRef(
          StudyLibraryId.ja,
          AssetBlobRef.create(
            libraryId: StudyLibraryId.ja,
            blobSha256: expectedHash,
            ownerKind: AssetOwnerKind.dictation,
            ownerId: 'dict-ja-1',
          ).valueOrNull!,
        );
        expect(restricted.isErr, isTrue);
        expect(await blobFile.exists(), isTrue);

        // Smart Delete with deleteWithRecords drops clips/flashcards/dictation,
        // clears all remaining refs, deletes asset_blobs, and unlinks the file.
        final deleteRes = await smartDelete.deleteMedia(
          StudyLibraryId.ja,
          media.id,
          SmartDeleteMode.deleteWithRecords,
        );
        expect(deleteRes.isOk, isTrue);
        expect(await blobFile.exists(), isFalse);
        expect(
          (await assetLedger.getAssetBlob(StudyLibraryId.ja, expectedHash))
              .valueOrNull,
          isNull,
        );
        expect(
          (await assetLedger.listAssetRefs(StudyLibraryId.ja, expectedHash))
              .valueOrNull,
          isEmpty,
        );
      },
    );

    test(
      'rolls back transaction and deletes newly written M4A file when SQLite trigger aborts after blob/clip/card inserts',
      () async {
        final media = await seedMedia(StudyLibraryId.en);
        final audio = _sampleM4aBytes(42);
        final expectedHash = sha256.convert(audio).toString();
        final expectedRelPath = StoragePaths.buildLibraryAssetRelPath(
          libraryId: StudyLibraryId.en,
          sha256: expectedHash,
          extension: 'm4a',
        );
        final expectedFile = pool.paths.resolveRelativeFile(expectedRelPath);

        // Install a real SQLite trigger on dictation_items so asset_blobs, clips,
        // and flashcards have already executed inside the tx before aborting.
        await pool.withLibraryDb(
          StudyLibraryId.en,
          (StudyLibraryDatabase db) => db.customStatement(
            "CREATE TRIGGER fail_dictation_insert BEFORE INSERT ON dictation_items "
            "BEGIN SELECT RAISE(ABORT, 'simulated dictation write failure'); END;",
          ),
        );

        final res = await learningRecords.saveClipBundleAtomically(
          StudyLibraryId.en,
          _buildRequest(
            libraryId: StudyLibraryId.en,
            mediaId: media.id,
            clipId: 'clip-rollback-1',
            cardId: 'card-rollback-1',
            dictationId: 'dict-rollback-1',
            audioBytes: audio,
          ),
        );
        expect(res.isErr, isTrue);

        // Newly materialized M4A file MUST be removed cleanly.
        expect(await expectedFile.exists(), isFalse);

        // Ledger and all 3 business tables MUST have zero dirty rows.
        expect(
          (await assetLedger.getAssetBlob(StudyLibraryId.en, expectedHash))
              .valueOrNull,
          isNull,
        );
        expect(
          (await assetLedger.listAssetRefs(StudyLibraryId.en, expectedHash))
              .valueOrNull,
          isEmpty,
        );
        expect(
          (await learningRecords.listClips(StudyLibraryId.en)).valueOrNull,
          isEmpty,
        );
        expect(
          (await learningRecords.listFlashcards(StudyLibraryId.en)).valueOrNull,
          isEmpty,
        );
        expect(
          (await learningRecords.listDictationItems(StudyLibraryId.en))
              .valueOrNull,
          isEmpty,
        );
      },
    );

    test(
      'rolls back and removes new M4A file on D24 staleTarget mismatch and preserves existing blob on deduplicated rollback',
      () async {
        final media = await seedMedia(StudyLibraryId.en);
        final staleAudio = _sampleM4aBytes(99);
        final staleHash = sha256.convert(staleAudio).toString();
        final staleFile = pool.paths.resolveRelativeFile(
          StoragePaths.buildLibraryAssetRelPath(
            libraryId: StudyLibraryId.en,
            sha256: staleHash,
            extension: 'm4a',
          ),
        );

        final staleRes = await learningRecords.saveClipBundleAtomically(
          StudyLibraryId.en,
          _buildRequest(
            libraryId: StudyLibraryId.en,
            mediaId: media.id,
            clipId: 'clip-stale',
            cardId: 'card-stale',
            dictationId: 'dict-stale',
            audioBytes: staleAudio,
          ),
          expectation: MediaTaskExpectation(
            libraryId: StudyLibraryId.en,
            mediaId: media.id,
            sourceScheme: MediaSourceScheme.webdav,
            sourceUri: 'https://dav.example.com/other.mkv',
          ),
        );
        expect(staleRes.errorOrNull?.code, EchoErrorCode.staleTarget);
        expect(await staleFile.exists(), isFalse);
        expect(
          (await assetLedger.getAssetBlob(StudyLibraryId.en, staleHash))
              .valueOrNull,
          isNull,
        );

        // First commit succeeds -> physical file exists with 3 refs.
        final sharedAudio = _sampleM4aBytes(55);
        final sharedHash = sha256.convert(sharedAudio).toString();
        final first = await learningRecords.saveClipBundleAtomically(
          StudyLibraryId.en,
          _buildRequest(
            libraryId: StudyLibraryId.en,
            mediaId: media.id,
            clipId: 'clip-ok-1',
            cardId: 'card-ok-1',
            dictationId: 'dict-ok-1',
            audioBytes: sharedAudio,
          ),
        );
        expect(first.isOk, isTrue);
        final sharedFile =
            pool.paths.resolveRelativeFile(first.valueOrNull!.assetBlob.localRelPath);
        expect(await sharedFile.exists(), isTrue);

        // Second commit with same bytes fails (duplicate dictationId) ->
        // rolls back new rows/refs WITHOUT deleting the pre-existing live file!
        final dupFail = await learningRecords.saveClipBundleAtomically(
          StudyLibraryId.en,
          _buildRequest(
            libraryId: StudyLibraryId.en,
            mediaId: media.id,
            clipId: 'clip-fail-2',
            cardId: 'card-fail-2',
            dictationId: 'dict-ok-1', // collides!
            audioBytes: sharedAudio,
          ),
        );
        expect(dupFail.isErr, isTrue);
        expect(await sharedFile.exists(), isTrue);
        expect(
          (await assetLedger.listAssetRefs(StudyLibraryId.en, sharedHash))
              .valueOrNull,
          hasLength(3),
        );
        expect(
          (await learningRecords.getClip(StudyLibraryId.en, 'clip-fail-2'))
              .valueOrNull,
          isNull,
        );
        expect(
          (await learningRecords.getFlashcard(StudyLibraryId.en, 'card-fail-2'))
              .valueOrNull,
          isNull,
        );

        // Second commit with same bytes succeeds -> shares 1 blob, 6 independent refs.
        final second = await learningRecords.saveClipBundleAtomically(
          StudyLibraryId.en,
          _buildRequest(
            libraryId: StudyLibraryId.en,
            mediaId: media.id,
            clipId: 'clip-ok-2',
            cardId: 'card-ok-2',
            dictationId: 'dict-ok-2',
            audioBytes: sharedAudio,
          ),
        );
        expect(second.isOk, isTrue);
        expect(
          (await assetLedger.listAssetRefs(StudyLibraryId.en, sharedHash))
              .valueOrNull,
          hasLength(6),
        );
      },
    );

    test(
      'rejects cross-library language mismatch and mismatched caller hash before writing files',
      () async {
        final media = await seedMedia(StudyLibraryId.ja);
        final audio = _sampleM4aBytes(11);
        final hash = sha256.convert(audio).toString();
        final file = pool.paths.resolveRelativeFile(
          StoragePaths.buildLibraryAssetRelPath(
            libraryId: StudyLibraryId.ja,
            sha256: hash,
            extension: 'm4a',
          ),
        );

        final langMismatch = await learningRecords.saveClipBundleAtomically(
          StudyLibraryId.ja,
          _buildRequest(
            libraryId: StudyLibraryId.ja,
            mediaId: media.id,
            clipId: 'clip-bad-lang',
            cardId: 'card-bad-lang',
            dictationId: 'dict-bad-lang',
            audioBytes: audio,
            languageCodeOverride: 'en',
          ),
        );
        expect(langMismatch.errorOrNull?.code, EchoErrorCode.invalidInput);
        expect(await file.exists(), isFalse);

        final hashMismatch = await learningRecords.saveClipBundleAtomically(
          StudyLibraryId.ja,
          _buildRequest(
            libraryId: StudyLibraryId.ja,
            mediaId: media.id,
            clipId: 'clip-bad-hash',
            cardId: 'card-bad-hash',
            dictationId: 'dict-bad-hash',
            audioBytes: audio,
            audioBlobHash: '0' * 64,
          ),
        );
        expect(hashMismatch.errorOrNull?.code, EchoErrorCode.invalidInput);
        expect(await file.exists(), isFalse);

        final baseReq = _buildRequest(
          libraryId: StudyLibraryId.ja,
          mediaId: media.id,
          clipId: 'clip-bad-meta',
          cardId: 'card-bad-meta',
          dictationId: 'dict-bad-meta',
          audioBytes: audio,
        );
        final blankMime = await learningRecords.saveClipBundleAtomically(
          StudyLibraryId.ja,
          AtomicClipCommitRequest(
            audioBytes: audio,
            mimeType: '   ',
            extension: 'm4a',
            clip: baseReq.clip,
            flashcard: baseReq.flashcard,
            dictationItem: baseReq.dictationItem,
          ),
        );
        expect(blankMime.errorOrNull?.code, EchoErrorCode.invalidInput);
        expect(await file.exists(), isFalse);

        final wrongMediaCard = FlashcardRecord(
          id: 'card-wrong-media',
          languageCode: 'ja',
          cardType: 'clip',
          frontText: 'Wrong media',
          mediaId: 'other-media-id',
          clipId: baseReq.clip.id,
          dueAt: 1,
          updatedAt: 1,
        );
        final mediaMismatch = await learningRecords.saveClipBundleAtomically(
          StudyLibraryId.ja,
          AtomicClipCommitRequest(
            audioBytes: audio,
            mimeType: 'audio/mp4',
            extension: 'm4a',
            clip: baseReq.clip,
            flashcard: wrongMediaCard,
            dictationItem: baseReq.dictationItem,
          ),
        );
        expect(mediaMismatch.errorOrNull?.code, EchoErrorCode.invalidInput);
        expect(await file.exists(), isFalse);

        final crossLibExpectation = await learningRecords.saveClipBundleAtomically(
          StudyLibraryId.ja,
          baseReq,
          expectation: MediaTaskExpectation(
            libraryId: StudyLibraryId.en,
            mediaId: media.id,
            sourceScheme: MediaSourceScheme.webdav,
            sourceUri: media.sourceUri,
          ),
        );
        expect(crossLibExpectation.errorOrNull?.code, EchoErrorCode.invalidInput);
        expect(await file.exists(), isFalse);
      },
    );
  });
}
