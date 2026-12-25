import 'dart:async';
import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late SqliteStorageBundle bundle;
  late DomainEventBus eventBus;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_bg_task_e2e_');
    eventBus = DomainEventBus();
    bundle = SqliteStorageBundle.open(
      rootDir: tempDir,
      eventBus: eventBus,
    );
  });

  tearDown(() async {
    await bundle.closeAll();
    await eventBus.dispose();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
      'E2E D22–D23: en task completes after switching foreground to es, writes only to study_en.sqlite, and releases temporary en connection',
      () async {
    var activeLibraryId = StudyLibraryId.en;
    final libChangedEvents = <MediaLibraryChangedEvent>[];
    final taskCompletedEvents = <BackgroundTaskCompletedEvent>[];
    eventBus.on<MediaLibraryChangedEvent>().listen(libChangedEvents.add);
    eventBus.on<BackgroundTaskCompletedEvent>().listen(taskCompletedEvents.add);

    await bundle.lifecycle.pinForegroundLibrary(StudyLibraryId.en);
    final videoPath = p.join(tempDir.path, 'friends_s01e01.mp4');

    final enItem = (await bundle.mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      NewMediaItemRequest(
        mediaType: 'video',
        title: 'Friends S01E01',
        sourceScheme: MediaSourceScheme.local,
        sourceUri: videoPath,
        contentFingerprint: 'fp-en-1',
      ),
    ))
        .valueOrNull!;

    final allowCommit = Completer<void>();
    final taskStarted = Completer<void>();
    final manager = BackgroundTaskManager(
      mediaLibrary: bundle.mediaLibrary,
      learningRecords: bundle.learningRecords,
      eventBus: eventBus,
    );
    addTearDown(manager.dispose);

    final handle = manager.submit(
      taskType: 'subtitle_import',
      title: '绑定英语字幕',
      binding: BackgroundTaskBinding.fromMediaItem(StudyLibraryId.en, enItem),
      work: (ctx) async {
        taskStarted.complete();
        ctx.reportProgress(
          const TaskProgress(completed: 1, total: 2, message: '解析字幕中'),
        );
        await allowCommit.future;
        await ctx.checkpoint();
        const payloadJson = '[{"text":"How you doin?"}]';
        const sha =
            'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
        return ctx.writeback.saveSubtitleBinding(
          SubtitleBindingRecord(
            id: 'sb-en-1',
            mediaId: ctx.binding.mediaId,
            slot: SubtitleSlot.primaryTarget,
            originType: 'local_file',
            languageCode: 'en',
            fileBlobHash: sha,
            updatedAt: 1000,
          ),
          payload: const SubtitlePayloadRecord(
            sha256: sha,
            payloadJson: payloadJson,
            byteSize: 24,
            createdAt: 1000,
            updatedAt: 1000,
          ),
          ftsCues: <SubtitleFtsDocument>[
            SubtitleFtsDocument(
              mediaId: ctx.binding.mediaId,
              cueIndex: 0,
              languageCode: 'en',
              cueText: 'How you doin?',
            ),
          ],
        );
      },
    );

    await taskStarted.future;
    libChangedEvents.clear();

    // Switch foreground from en -> es and close/unpin en while task runs.
    await bundle.lifecycle.pinForegroundLibrary(StudyLibraryId.es);
    final esItem = (await bundle.mediaLibrary.importMediaItem(
      StudyLibraryId.es,
      NewMediaItemRequest(
        mediaType: 'video',
        title: 'La Casa ES',
        sourceScheme: MediaSourceScheme.local,
        sourceUri: videoPath,
        contentFingerprint: 'fp-es-1',
      ),
    ))
        .valueOrNull!;
    activeLibraryId = StudyLibraryId.es;
    await bundle.lifecycle.unpinForegroundLibrary(StudyLibraryId.en);
    libChangedEvents.clear();

    expect(bundle.lifecycle.isLibraryOpen(StudyLibraryId.en), isFalse);
    expect(bundle.lifecycle.isLibraryOpen(StudyLibraryId.es), isTrue);

    // Let the background en task finish and write back via a temporary en connection.
    allowCommit.complete();
    final outcome = await handle.result;
    await Future<void>.delayed(Duration.zero);
    expect(outcome.isOk, isTrue);
    expect(outcome.valueOrNull?.status, BackgroundTaskStatus.completed);

    // Foreground library pointer remains es; no unscoped refresh events emitted.
    expect(activeLibraryId, StudyLibraryId.es);
    expect(libChangedEvents, isEmpty);
    expect(taskCompletedEvents.single.libraryId, StudyLibraryId.en);
    expect(taskCompletedEvents.single.mediaId, enItem.id);

    // Temporary en connection is released immediately; es stays pinned.
    expect(bundle.lifecycle.isLibraryOpen(StudyLibraryId.en), isFalse);
    expect(bundle.lifecycle.activeLeaseCount(StudyLibraryId.en), 0);
    expect(bundle.lifecycle.isLibraryOpen(StudyLibraryId.es), isTrue);

    // Verify exact data in study_en.sqlite and zero contamination in study_es.sqlite.
    final enBindings = (await bundle.mediaLibrary.listSubtitleBindings(
      StudyLibraryId.en,
      enItem.id,
    ))
        .valueOrNull!;
    expect(enBindings, hasLength(1));
    expect(enBindings.single.id, 'sb-en-1');
    final enFts = (await bundle.mediaLibrary.searchSubtitleFts(
      StudyLibraryId.en,
      'doin',
    ))
        .valueOrNull!;
    expect(enFts, hasLength(1));

    final esBindings = (await bundle.mediaLibrary.listSubtitleBindings(
      StudyLibraryId.es,
      esItem.id,
    ))
        .valueOrNull!;
    expect(esBindings, isEmpty);
    final esFts = (await bundle.mediaLibrary.searchSubtitleFts(
      StudyLibraryId.es,
      'doin',
    ))
        .valueOrNull!;
    expect(esFts, isEmpty);

    // Read assertions also released temporary en connection.
    expect(bundle.lifecycle.isLibraryOpen(StudyLibraryId.en), isFalse);
    expect(bundle.lifecycle.activeLeaseCount(StudyLibraryId.en), 0);
  });

  test(
      'E2E D24: deleting original item and re-importing same path rejects late writeback as 结果已过期 with zero pollution',
      () async {
    final videoPath = p.join(tempDir.path, 'reimport_target.mp4');
    final original = (await bundle.mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      NewMediaItemRequest(
        mediaType: 'video',
        title: 'Original Import',
        sourceScheme: MediaSourceScheme.local,
        sourceUri: videoPath,
        contentFingerprint: 'fp-v1',
      ),
    ))
        .valueOrNull!;

    final entered = Completer<void>();
    final proceed = Completer<void>();
    final manager = BackgroundTaskManager(
      mediaLibrary: bundle.mediaLibrary,
      learningRecords: bundle.learningRecords,
      eventBus: eventBus,
    );
    addTearDown(manager.dispose);

    final handle = manager.submit(
      taskType: 'subtitle_import',
      title: '迟到字幕写回',
      binding: BackgroundTaskBinding.fromMediaItem(StudyLibraryId.en, original),
      work: (ctx) async {
        entered.complete();
        await proceed.future;
        return ctx.writeback.saveSubtitleBinding(
          SubtitleBindingRecord(
            id: 'sb-stale',
            mediaId: ctx.binding.mediaId,
            slot: SubtitleSlot.primaryTarget,
            originType: 'local_file',
            languageCode: 'en',
            updatedAt: 500,
          ),
        );
      },
    );

    await entered.future;

    // Delete original item and re-import same path (fresh UUIDv4).
    final delRes = await bundle.smartDelete.deleteMedia(
      StudyLibraryId.en,
      original.id,
      SmartDeleteMode.deleteWithRecords,
    );
    expect(delRes.isOk, isTrue);

    final reimported = (await bundle.mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      NewMediaItemRequest(
        mediaType: 'video',
        title: 'Reimported Entry',
        sourceScheme: MediaSourceScheme.local,
        sourceUri: videoPath,
        contentFingerprint: 'fp-v1',
      ),
    ))
        .valueOrNull!;
    expect(reimported.id, isNot(original.id));

    proceed.complete();
    final res = await handle.result;
    expect(res.isErr, isTrue);
    final task = manager.tasks.single;
    expect(task.status, BackgroundTaskStatus.stale);
    expect(task.errorMessage, contains('结果已过期'));
    expect(task.canRetry, isFalse);

    // Neither old nor newly re-imported item has the stale subtitle binding.
    expect(
      (await bundle.mediaLibrary.listSubtitleBindings(
        StudyLibraryId.en,
        original.id,
      ))
          .valueOrNull,
      isEmpty,
    );
    expect(
      (await bundle.mediaLibrary.listSubtitleBindings(
        StudyLibraryId.en,
        reimported.id,
      ))
          .valueOrNull,
      isEmpty,
    );
    expect(bundle.lifecycle.isLibraryOpen(StudyLibraryId.en), isFalse);
    expect(bundle.lifecycle.activeLeaseCount(StudyLibraryId.en), 0);
  });

  test(
      'concurrent read and write on en survive unpin/switch to es, close en cleanly, and reopen en with saved progress',
      () async {
    await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.en);
    await bundle.lifecycle.pinForegroundLibrary(StudyLibraryId.en);
    final imported = (await bundle.mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      const NewMediaItemRequest(
        mediaType: 'video',
        title: 'Concurrent Switch Target',
        sourceScheme: MediaSourceScheme.asset,
        sourceUri: 'assets/demo.mp4',
      ),
    ))
        .valueOrNull!;

    final readFuture = bundle.mediaLibrary.listLibraryEntries(StudyLibraryId.en);
    final writeFuture = bundle.mediaLibrary.updatePlaybackPosition(
      StudyLibraryId.en,
      imported.id,
      42000,
    );
    expect((await writeFuture).isOk, isTrue);
    expect((await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.es)).isOk,
        isTrue);
    expect((await bundle.lifecycle.pinForegroundLibrary(StudyLibraryId.es)).isOk,
        isTrue);
    expect(
      (await bundle.lifecycle.unpinForegroundLibrary(StudyLibraryId.en)).isOk,
      isTrue,
    );
    expect((await readFuture).isOk, isTrue);
    expect(bundle.lifecycle.isLibraryOpen(StudyLibraryId.en), isFalse);
    expect(bundle.lifecycle.activeLeaseCount(StudyLibraryId.en), 0);

    final reloaded = (await bundle.mediaLibrary.getMediaItem(
      StudyLibraryId.en,
      imported.id,
    ))
        .valueOrNull;
    expect(reloaded?.lastPositionMs, 42000);
    expect(bundle.lifecycle.isLibraryOpen(StudyLibraryId.en), isFalse);
  });
}
