import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_storage/src/database_connection_pool.dart';
import 'package:adapter_storage/src/sqlite_asset_ledger_adapter.dart';
import 'package:adapter_storage/src/sqlite_learning_record_adapter.dart';
import 'package:adapter_storage/src/sqlite_media_library_adapter.dart';
import 'package:adapter_storage/src/sqlite_smart_delete_adapter.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late StorageDatabasePool pool;
  late SqliteMediaLibraryAdapter mediaLibrary;
  late SqliteLearningRecordAdapter learningRecords;
  late SqliteAssetLedgerAdapter assetLedger;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_d24_writeback_');
    pool = StorageDatabasePool(rootDir: tempDir);
    mediaLibrary = SqliteMediaLibraryAdapter(pool: pool);
    learningRecords = SqliteLearningRecordAdapter(pool: pool);
    assetLedger = SqliteAssetLedgerAdapter(pool: pool);
  });

  tearDown(() async {
    await pool.closeAll();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('rejects null->non-null contentFingerprint and sourceConnId drift under strict D24 expectation',
      () async {
    final originalPath = p.join(tempDir.path, 'lesson.mp4');
    final imported = (await mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      NewMediaItemRequest(
        mediaType: 'video',
        title: 'Lesson',
        sourceScheme: MediaSourceScheme.webdav,
        sourceUri: originalPath,
        sourceConnId: 'conn-1',
      ),
    ))
        .valueOrNull!;

    final strictExpectation = BackgroundTaskBinding.fromMediaItem(
      StudyLibraryId.en,
      imported,
    ).toExpectation();

    // Mutate contentFingerprint from null -> 'fp-v2'.
    final updateFp = await mediaLibrary.updateMediaItem(
      StudyLibraryId.en,
      imported.copyWith(contentFingerprint: 'fp-v2', updatedAt: 10),
    );
    expect(updateFp.isOk, isTrue);

    final rejectedFp = await mediaLibrary.validateTaskTarget(
      StudyLibraryId.en,
      strictExpectation,
    );
    expect(rejectedFp.errorOrNull?.code, EchoErrorCode.staleTarget);
    expect(rejectedFp.errorOrNull?.message, contains('结果已过期'));

    // Restore fingerprint, mutate sourceConnId from 'conn-1' -> 'conn-2'.
    await mediaLibrary.updateMediaItem(
      StudyLibraryId.en,
      imported.copyWith(
        clearContentFingerprint: true,
        sourceConnId: 'conn-2',
        updatedAt: 20,
      ),
    );
    final rejectedConn = await mediaLibrary.validateTaskTarget(
      StudyLibraryId.en,
      strictExpectation,
    );
    expect(rejectedConn.errorOrNull?.code, EchoErrorCode.staleTarget);
    expect(rejectedConn.errorOrNull?.message, contains('结果已过期'));
  });

  test('rejects mismatched expectation.mediaId across media, subtitle, clip, and FTS writes',
      () async {
    final first = (await mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      const NewMediaItemRequest(
        mediaType: 'video',
        title: 'First',
        sourceScheme: MediaSourceScheme.local,
        sourceUri: '/tmp/first.mp4',
      ),
    ))
        .valueOrNull!;
    final second = (await mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      const NewMediaItemRequest(
        mediaType: 'video',
        title: 'Second',
        sourceScheme: MediaSourceScheme.local,
        sourceUri: '/tmp/second.mp4',
      ),
    ))
        .valueOrNull!;
    final firstExpectation = BackgroundTaskBinding.fromMediaItem(
      StudyLibraryId.en,
      first,
    ).toExpectation();

    final updateMismatch = await mediaLibrary.updateMediaItem(
      StudyLibraryId.en,
      second.copyWith(title: 'Hijacked', updatedAt: 99),
      expectation: firstExpectation,
    );
    expect(updateMismatch.errorOrNull?.code, EchoErrorCode.invalidInput);
    expect(
      (await mediaLibrary.getMediaItem(StudyLibraryId.en, second.id))
          .valueOrNull
          ?.title,
      'Second',
    );

    final subMismatch = await mediaLibrary.saveSubtitleBinding(
      StudyLibraryId.en,
      SubtitleBindingRecord(
        id: 'sub-hijack',
        mediaId: second.id,
        slot: SubtitleSlot.primaryTarget,
        originType: 'local_file',
        languageCode: 'en',
        updatedAt: 99,
      ),
      expectation: firstExpectation,
    );
    expect(subMismatch.errorOrNull?.code, EchoErrorCode.invalidInput);

    final clipBlob = (await assetLedger.putAssetBytes(
      StudyLibraryId.en,
      bytes: List<int>.filled(8, 7).toUint8List(),
      mimeType: 'audio/mp4',
      extension: 'm4a',
      ownerKind: AssetOwnerKind.clip,
      ownerId: 'clip-mismatch',
    ))
        .valueOrNull!;
    final clipMismatch = await learningRecords.saveClip(
      StudyLibraryId.en,
      ClipRecord(
        id: 'clip-mismatch',
        mediaId: second.id,
        languageCode: 'en',
        title: 'Bad',
        startMs: 0,
        endMs: 1000,
        transcriptJson: '[]',
        audioBlobHash: clipBlob.sha256,
        createdAt: 1,
        updatedAt: 1,
      ),
      expectation: firstExpectation,
    );
    expect(clipMismatch.errorOrNull?.code, EchoErrorCode.invalidInput);

    final ftsMismatch = await mediaLibrary.replaceSubtitleFtsCues(
      StudyLibraryId.en,
      second.id,
      const <SubtitleFtsDocument>[],
      expectation: firstExpectation,
    );
    expect(ftsMismatch.errorOrNull?.code, EchoErrorCode.invalidInput);
  });

  test('rejects stale replaceSubtitleFtsCues without polluting re-imported item',
      () async {
    final first = (await mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      const NewMediaItemRequest(
        mediaType: 'video',
        title: 'Original',
        sourceScheme: MediaSourceScheme.local,
        sourceUri: '/tmp/same.mp4',
      ),
    ))
        .valueOrNull!;
    final expectation = BackgroundTaskBinding.fromMediaItem(
      StudyLibraryId.en,
      first,
    ).toExpectation();

    // Delete original and re-import same path (allocates fresh UUIDv4).
    final smartDelete = SqliteSmartDeleteAdapter(pool: pool);
    final delRes = await smartDelete.deleteMedia(
      StudyLibraryId.en,
      first.id,
      SmartDeleteMode.deleteWithRecords,
    );
    expect(delRes.isOk, isTrue);

    final second = (await mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      const NewMediaItemRequest(
        mediaType: 'video',
        title: 'Reimported',
        sourceScheme: MediaSourceScheme.local,
        sourceUri: '/tmp/same.mp4',
      ),
    ))
        .valueOrNull!;
    expect(second.id, isNot(first.id));

    final staleFts = await mediaLibrary.replaceSubtitleFtsCues(
      StudyLibraryId.en,
      first.id,
      <SubtitleFtsDocument>[
        SubtitleFtsDocument(
          mediaId: first.id,
          cueIndex: 0,
          languageCode: 'en',
          cueText: 'Stale phantom subtitle line',
        ),
      ],
      expectation: expectation,
    );
    expect(staleFts.errorOrNull?.code, EchoErrorCode.notFound);
    expect(staleFts.errorOrNull?.message, contains('结果已过期'));

    final hits = (await mediaLibrary.searchSubtitleFts(
      StudyLibraryId.en,
      'phantom',
    ))
        .valueOrNull!;
    expect(hits, isEmpty);
  });
}

extension on List<int> {
  Uint8List toUint8List() => Uint8List.fromList(this);
}
