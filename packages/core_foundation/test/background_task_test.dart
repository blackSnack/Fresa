import 'package:core_foundation/core_foundation.dart';
import 'package:test/test.dart';

void main() {
  group('MediaSourceIdentity & BackgroundTaskBinding', () {
    test('captures scheme, uri, contentFingerprint, and sourceConnId from MediaItemRecord',
        () {
      const item = MediaItemRecord(
        id: '11111111-1111-4111-8111-111111111111',
        mediaType: 'video',
        title: 'Episode 1',
        sourceScheme: MediaSourceScheme.webdav,
        sourceUri: 'https://dav.example.com/ep1.mp4',
        sourceConnId: 'conn-1',
        contentFingerprint: 'fp-abc',
        createdAt: 100,
        updatedAt: 200,
      );

      final binding = BackgroundTaskBinding.fromMediaItem(
        StudyLibraryId.en,
        item,
      );

      expect(binding.libraryId, StudyLibraryId.en);
      expect(binding.mediaId, item.id);
      expect(binding.sourceIdentity.scheme, MediaSourceScheme.webdav);
      expect(binding.sourceIdentity.uri, item.sourceUri);
      expect(binding.sourceIdentity.sourceConnId, 'conn-1');
      expect(binding.sourceIdentity.contentFingerprint, 'fp-abc');

      final expectation = binding.toExpectation();
      expect(expectation.libraryId, StudyLibraryId.en);
      expect(expectation.mediaId, item.id);
      expect(expectation.sourceScheme, MediaSourceScheme.webdav);
      expect(expectation.sourceUri, item.sourceUri);
      expect(expectation.expectedContentFingerprint, 'fp-abc');
      expect(expectation.enforceContentFingerprint, isTrue);
      expect(expectation.expectedSourceConnId, 'conn-1');
      expect(expectation.enforceSourceConnId, isTrue);
    });

    test('distinguishes changed contentFingerprint including null vs non-null',
        () {
      const a = MediaSourceIdentity(
        scheme: MediaSourceScheme.local,
        uri: '/media/ep1.mp4',
      );
      const b = MediaSourceIdentity(
        scheme: MediaSourceScheme.local,
        uri: '/media/ep1.mp4',
        contentFingerprint: 'fp-v2',
      );
      const c = MediaSourceIdentity(
        scheme: MediaSourceScheme.local,
        uri: '/media/ep1.mp4',
        sourceConnId: 'conn-2',
      );

      expect(a, isNot(equals(b)));
      expect(a, isNot(equals(c)));
      expect(a.matches(b), isFalse);
      expect(a.matches(c), isFalse);
      expect(
        a.matches(
          const MediaSourceIdentity(
            scheme: MediaSourceScheme.local,
            uri: '/media/ep1.mp4',
          ),
        ),
        isTrue,
      );
    });
  });

  group('BackgroundTaskSnapshot state & control capabilities', () {
    BackgroundTaskSnapshot build(BackgroundTaskStatus status,
        {int completed = 0, int total = 10}) {
      return BackgroundTaskSnapshot(
        id: 'task-1',
        taskType: 'metadata_backfill',
        title: '补全元数据',
        binding: const BackgroundTaskBinding(
          libraryId: StudyLibraryId.en,
          mediaId: 'm-1',
          sourceIdentity: MediaSourceIdentity(
            scheme: MediaSourceScheme.local,
            uri: '/tmp/a.mp4',
          ),
        ),
        status: status,
        completed: completed,
        total: total,
        createdAtMs: 1,
        updatedAtMs: 2,
      );
    }

    test('exposes exact allowed actions and terminal flags for each status', () {
      final queued = build(BackgroundTaskStatus.queued);
      expect(queued.isActive, isTrue);
      expect(queued.isFinished, isFalse);
      expect(queued.canStart, isTrue);
      expect(queued.canPause, isFalse);
      expect(queued.canResume, isFalse);
      expect(queued.canRetry, isFalse);
      expect(queued.canCancel, isTrue);

      final running = build(BackgroundTaskStatus.running, completed: 3, total: 10);
      expect(running.isActive, isTrue);
      expect(running.canStart, isFalse);
      expect(running.canPause, isTrue);
      expect(running.canResume, isFalse);
      expect(running.canRetry, isFalse);
      expect(running.canCancel, isTrue);
      expect(running.fraction, closeTo(0.3, 1e-9));

      final paused = build(BackgroundTaskStatus.paused);
      expect(paused.isActive, isTrue);
      expect(paused.canPause, isFalse);
      expect(paused.canResume, isTrue);
      expect(paused.canRetry, isFalse);
      expect(paused.canCancel, isTrue);

      final failed = build(BackgroundTaskStatus.failed);
      expect(failed.isFinished, isTrue);
      expect(failed.canRetry, isTrue);
      expect(failed.canCancel, isFalse);

      final cancelled = build(BackgroundTaskStatus.cancelled);
      expect(cancelled.isFinished, isTrue);
      expect(cancelled.canRetry, isTrue);
      expect(cancelled.canCancel, isFalse);

      final completed = build(BackgroundTaskStatus.completed, completed: 10, total: 10);
      expect(completed.isFinished, isTrue);
      expect(completed.canStart, isFalse);
      expect(completed.canPause, isFalse);
      expect(completed.canResume, isFalse);
      expect(completed.canRetry, isFalse);
      expect(completed.canCancel, isFalse);

      final stale = build(BackgroundTaskStatus.stale);
      expect(stale.isFinished, isTrue);
      expect(stale.status.labelZh, '结果已过期');
      expect(stale.canStart, isFalse);
      expect(stale.canPause, isFalse);
      expect(stale.canResume, isFalse);
      expect(stale.canRetry, isFalse);
      expect(stale.canCancel, isFalse);
    });

    test('BackgroundTaskCompletedEvent scopes completion to originating libraryId',
        () {
      final event = BackgroundTaskCompletedEvent(
        taskId: 'task-99',
        libraryId: StudyLibraryId.en,
        mediaId: 'media-99',
        status: BackgroundTaskStatus.completed,
      );

      expect(event.taskId, 'task-99');
      expect(event.libraryId, StudyLibraryId.en);
      expect(event.mediaId, 'media-99');
      expect(event.status, BackgroundTaskStatus.completed);
    });
  });
}
