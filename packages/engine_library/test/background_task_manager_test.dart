import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:riverpod/riverpod.dart';
import 'package:test/test.dart';

void main() {
  group('BackgroundTaskManager contract & lifecycle', () {
    test('backgroundTaskCenterProvider placeholder fails fast without override',
        () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        () => container.read(backgroundTaskCenterProvider),
        throwsA(isA<UnboundPortError>()),
      );
    });

    test('supports manual start, pause, resume, progress stream, and completion',
        () async {
      final gate1 = Completer<void>();
      final gate2 = Completer<void>();
      final emitted = <TaskProgress>[];
      final events = <BackgroundTaskCompletedEvent>[];
      final bus = DomainEventBus();
      addTearDown(bus.dispose);
      final eventSub = bus.on<BackgroundTaskCompletedEvent>().listen(events.add);
      addTearDown(eventSub.cancel);

      final manager = BackgroundTaskManager(
        mediaLibrary: _NoopMediaLibraryPort(),
        learningRecords: _NoopLearningRecordPort(),
        eventBus: bus,
      );
      addTearDown(manager.dispose);

      final handle = manager.submit(
        taskType: 'metadata_backfill',
        title: '英语剧集元数据整理',
        binding: const BackgroundTaskBinding(
          libraryId: StudyLibraryId.en,
          mediaId: 'm-1',
          sourceIdentity: MediaSourceIdentity(
            scheme: MediaSourceScheme.local,
            uri: '/media/ep1.mp4',
          ),
        ),
        autoStart: false,
        work: (ctx) async {
          ctx.reportProgress(
            const TaskProgress(completed: 1, total: 3, message: 'step 1'),
          );
          await gate1.future;
          await ctx.checkpoint();
          if (ctx.cancelToken.isCancelled) {
            return const Err<void, EchoError>(
              EchoError(code: EchoErrorCode.cancelled, message: 'cancelled'),
            );
          }
          ctx.reportProgress(
            const TaskProgress(completed: 2, total: 3, message: 'step 2'),
          );
          await gate2.future;
          await ctx.checkpoint();
          return const Ok<void, EchoError>(null);
        },
      );
      handle.progress.listen(emitted.add);

      final taskId = manager.tasks.single.id;
      expect(manager.tasks.single.status, BackgroundTaskStatus.queued);
      expect(manager.tasks.single.canStart, isTrue);

      expect(manager.start(taskId).isOk, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(manager.snapshotOf(taskId)?.status, BackgroundTaskStatus.running);

      expect(manager.pause(taskId).isOk, isTrue);
      expect(manager.snapshotOf(taskId)?.status, BackgroundTaskStatus.paused);
      expect(manager.snapshotOf(taskId)?.canResume, isTrue);

      gate1.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(emitted.map((e) => e.completed), contains(1));
      expect(emitted.map((e) => e.completed), isNot(contains(2)));

      expect(manager.resume(taskId).isOk, isTrue);
      expect(manager.snapshotOf(taskId)?.status, BackgroundTaskStatus.running);
      gate2.complete();

      final result = await handle.result;
      await Future<void>.delayed(Duration.zero);
      expect(result.isOk, isTrue);
      expect(result.valueOrNull?.status, BackgroundTaskStatus.completed);
      expect(emitted.last.isDone, isTrue);
      expect(events.single.libraryId, StudyLibraryId.en);
      expect(events.single.mediaId, 'm-1');
      expect(events.single.status, BackgroundTaskStatus.completed);
    });

    test('cancel unblocks paused task and retry preserves original binding',
        () async {
      var attempts = 0;
      final enteredRun1 = Completer<void>();
      final manager = BackgroundTaskManager(
        mediaLibrary: _NoopMediaLibraryPort(),
        learningRecords: _NoopLearningRecordPort(),
      );
      addTearDown(manager.dispose);

      final handle1 = manager.submit(
        taskType: 'subtitle_import',
        title: '字幕索引',
        binding: const BackgroundTaskBinding(
          libraryId: StudyLibraryId.en,
          mediaId: 'm-retry',
          sourceIdentity: MediaSourceIdentity(
            scheme: MediaSourceScheme.local,
            uri: '/media/ep2.mp4',
            contentFingerprint: 'fp-1',
          ),
        ),
        work: (ctx) async {
          attempts++;
          if (attempts == 1) {
            enteredRun1.complete();
            await ctx.checkpoint();
            if (ctx.cancelToken.isCancelled) {
              return const Err<void, EchoError>(
                EchoError(code: EchoErrorCode.cancelled, message: '已取消'),
              );
            }
          }
          expect(ctx.binding.libraryId, StudyLibraryId.en);
          expect(ctx.binding.mediaId, 'm-retry');
          expect(ctx.binding.sourceIdentity.contentFingerprint, 'fp-1');
          return const Ok<void, EchoError>(null);
        },
      );

      final taskId = manager.tasks.single.id;
      await enteredRun1.future;
      expect(manager.pause(taskId).isOk, isTrue);
      expect(manager.cancel(taskId, '用户取消').isOk, isTrue);

      final res1 = await handle1.result;
      expect(res1.errorOrNull?.code, EchoErrorCode.cancelled);
      expect(manager.snapshotOf(taskId)?.status, BackgroundTaskStatus.cancelled);
      expect(manager.snapshotOf(taskId)?.canRetry, isTrue);

      final retryRes = manager.retry(taskId);
      expect(retryRes.isOk, isTrue);
      final res2 = await retryRes.valueOrNull!.result;
      expect(res2.isOk, isTrue);
      expect(res2.valueOrNull?.status, BackgroundTaskStatus.completed);
      expect(attempts, 2);
    });

    test('enforces concurrency limit and keeps overflow tasks queued', () async {
      final gates = <Completer<void>>[Completer<void>(), Completer<void>()];
      var started = 0;
      final manager = BackgroundTaskManager(
        mediaLibrary: _NoopMediaLibraryPort(),
        learningRecords: _NoopLearningRecordPort(),
        maxConcurrentTasks: 1,
      );
      addTearDown(manager.dispose);

      BackgroundTaskBinding makeBinding(String id) => BackgroundTaskBinding(
            libraryId: StudyLibraryId.en,
            mediaId: id,
            sourceIdentity: MediaSourceIdentity(
              scheme: MediaSourceScheme.local,
              uri: '/media/$id.mp4',
            ),
          );

      final h1 = manager.submit(
        taskType: 'generic',
        title: 'Task 1',
        binding: makeBinding('m1'),
        work: (ctx) async {
          final idx = started++;
          await gates[idx].future;
          return const Ok<void, EchoError>(null);
        },
      );
      final h2 = manager.submit(
        taskType: 'generic',
        title: 'Task 2',
        binding: makeBinding('m2'),
        work: (ctx) async {
          final idx = started++;
          await gates[idx].future;
          return const Ok<void, EchoError>(null);
        },
      );

      await Future<void>.delayed(Duration.zero);
      expect(started, 1);
      final statuses = manager.tasks.map((t) => t.status).toSet();
      expect(statuses, containsAll(<BackgroundTaskStatus>[
        BackgroundTaskStatus.running,
        BackgroundTaskStatus.queued,
      ]));

      gates[0].complete();
      await h1.result;
      await Future<void>.delayed(Duration.zero);
      expect(started, 2);

      gates[1].complete();
      await h2.result;
      expect(
        manager.tasks.every((t) => t.status == BackgroundTaskStatus.completed),
        isTrue,
      );
    });

    test('rejects duplicate taskId without corrupting order', () async {
      final manager = BackgroundTaskManager(
        mediaLibrary: _NoopMediaLibraryPort(),
        learningRecords: _NoopLearningRecordPort(),
      );
      addTearDown(manager.dispose);

      const binding = BackgroundTaskBinding(
        libraryId: StudyLibraryId.en,
        mediaId: 'm-dup',
        sourceIdentity: MediaSourceIdentity(
          scheme: MediaSourceScheme.local,
          uri: '/media/dup.mp4',
        ),
      );
      final first = manager.submit(
        taskId: 'dup-id',
        taskType: 'generic',
        title: 'Original',
        binding: binding,
        work: (_) async => const Ok<void, EchoError>(null),
      );
      final duplicate = manager.submit(
        taskId: 'dup-id',
        taskType: 'generic',
        title: 'Duplicate',
        binding: binding,
        work: (_) async => const Ok<void, EchoError>(null),
      );

      expect((await first.result).isOk, isTrue);
      expect(
        (await duplicate.result).errorOrNull?.code,
        EchoErrorCode.invalidInput,
      );
      expect(manager.tasks, hasLength(1));
      expect(manager.tasks.single.title, 'Original');
    });

    test('unrelated work-phase notFound stays failed and retryable (not stale)',
        () async {
      final manager = BackgroundTaskManager(
        mediaLibrary: _NoopMediaLibraryPort(),
        learningRecords: _NoopLearningRecordPort(),
      );
      addTearDown(manager.dispose);

      final handle = manager.submit(
        taskType: 'subtitle_import',
        title: '缺失源文件',
        binding: const BackgroundTaskBinding(
          libraryId: StudyLibraryId.en,
          mediaId: 'm-live',
          sourceIdentity: MediaSourceIdentity(
            scheme: MediaSourceScheme.local,
            uri: '/media/live.mp4',
          ),
        ),
        work: (_) async => const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: '外部字幕文件缺失'),
        ),
      );

      final res = await handle.result;
      expect(res.errorOrNull?.code, EchoErrorCode.notFound);
      final snap = manager.tasks.single;
      expect(snap.status, BackgroundTaskStatus.failed);
      expect(snap.canRetry, isTrue);
    });

    test('dispose completes handle.result even while writeback is in flight',
        () async {
      final writeEntered = Completer<void>();
      final releaseWrite = Completer<void>();
      final manager = BackgroundTaskManager(
        mediaLibrary: _BlockingWriteMediaLibraryPort(
          writeEntered: writeEntered,
          releaseWrite: releaseWrite,
        ),
        learningRecords: _NoopLearningRecordPort(),
      );

      final handle = manager.submit(
        taskType: 'subtitle_import',
        title: '写入中释放测试',
        binding: const BackgroundTaskBinding(
          libraryId: StudyLibraryId.en,
          mediaId: 'm-inflight',
          sourceIdentity: MediaSourceIdentity(
            scheme: MediaSourceScheme.local,
            uri: '/media/inflight.mp4',
          ),
        ),
        work: (ctx) => ctx.writeback.saveSubtitleBinding(
          const SubtitleBindingRecord(
            id: 'sb-inflight',
            mediaId: 'm-inflight',
            slot: SubtitleSlot.primaryTarget,
            originType: 'local_file',
            languageCode: 'en',
            updatedAt: 1,
          ),
        ),
      );

      await writeEntered.future;
      await manager.dispose();
      final res = await handle.result.timeout(const Duration(seconds: 2));
      expect(res.errorOrNull?.code, EchoErrorCode.cancelled);
      releaseWrite.complete();
    });

    test('rejects writeback targeting a different mediaId than binding', () async {
      final manager = BackgroundTaskManager(
        mediaLibrary: _NoopMediaLibraryPort(),
        learningRecords: _NoopLearningRecordPort(),
      );
      addTearDown(manager.dispose);

      final handle = manager.submit(
        taskType: 'subtitle_import',
        title: '错误目标测试',
        binding: const BackgroundTaskBinding(
          libraryId: StudyLibraryId.en,
          mediaId: 'm-original',
          sourceIdentity: MediaSourceIdentity(
            scheme: MediaSourceScheme.local,
            uri: '/media/original.mp4',
          ),
        ),
        work: (ctx) => ctx.writeback.saveSubtitleBinding(
          const SubtitleBindingRecord(
            id: 'sb-bad',
            mediaId: 'm-other',
            slot: SubtitleSlot.primaryTarget,
            originType: 'local_file',
            languageCode: 'en',
            updatedAt: 1,
          ),
        ),
      );

      final result = await handle.result;
      expect(result.errorOrNull?.code, EchoErrorCode.invalidInput);
    });

    test('stale writeback result cannot be retried', () async {
      final manager = BackgroundTaskManager(
        mediaLibrary: _StaleMediaLibraryPort(),
        learningRecords: _NoopLearningRecordPort(),
      );
      addTearDown(manager.dispose);

      final handle = manager.submit(
        taskType: 'subtitle_import',
        title: '过期任务',
        binding: const BackgroundTaskBinding(
          libraryId: StudyLibraryId.en,
          mediaId: 'm-gone',
          sourceIdentity: MediaSourceIdentity(
            scheme: MediaSourceScheme.local,
            uri: '/media/gone.mp4',
          ),
        ),
        work: (ctx) => ctx.writeback.saveSubtitleBinding(
          const SubtitleBindingRecord(
            id: 'sb-1',
            mediaId: 'm-gone',
            slot: SubtitleSlot.primaryTarget,
            originType: 'local_file',
            languageCode: 'en',
            updatedAt: 1,
          ),
        ),
      );

      final res = await handle.result;
      expect(res.isErr, isTrue);
      final taskId = manager.tasks.single.id;
      final snap = manager.snapshotOf(taskId)!;
      expect(snap.status, BackgroundTaskStatus.stale);
      expect(snap.errorMessage, contains('结果已过期'));
      expect(snap.canRetry, isFalse);
      expect(manager.retry(taskId).errorOrNull?.code, EchoErrorCode.staleTarget);
    });
  });
}

final class _NoopMediaLibraryPort implements MediaLibraryPort {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
        'Unexpected MediaLibraryPort call: ${invocation.memberName}',
      );
}

final class _StaleMediaLibraryPort implements MediaLibraryPort {
  @override
  Future<Result<void, EchoError>> saveSubtitleBinding(
    StudyLibraryId libraryId,
    SubtitleBindingRecord binding, {
    SubtitlePayloadRecord? payload,
    List<SubtitleFtsDocument>? ftsCues,
    MediaTaskExpectation? expectation,
  }) async {
    return const Err<void, EchoError>(
      EchoError(
        code: EchoErrorCode.staleTarget,
        message: '结果已过期：目标媒体来源已变化',
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
        'Unexpected MediaLibraryPort call: ${invocation.memberName}',
      );
}

final class _BlockingWriteMediaLibraryPort implements MediaLibraryPort {
  _BlockingWriteMediaLibraryPort({
    required this.writeEntered,
    required this.releaseWrite,
  });

  final Completer<void> writeEntered;
  final Completer<void> releaseWrite;

  @override
  Future<Result<void, EchoError>> saveSubtitleBinding(
    StudyLibraryId libraryId,
    SubtitleBindingRecord binding, {
    SubtitlePayloadRecord? payload,
    List<SubtitleFtsDocument>? ftsCues,
    MediaTaskExpectation? expectation,
  }) async {
    writeEntered.complete();
    await releaseWrite.future;
    return const Ok<void, EchoError>(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
        'Unexpected MediaLibraryPort call: ${invocation.memberName}',
      );
}

final class _NoopLearningRecordPort implements LearningRecordPort {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
        'Unexpected LearningRecordPort call: ${invocation.memberName}',
      );
}
