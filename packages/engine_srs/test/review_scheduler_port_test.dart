import 'package:core_foundation/core_foundation.dart';
import 'package:engine_srs/engine_srs.dart';
import 'package:riverpod/riverpod.dart';
import 'package:test/test.dart';

void _registerSchedulerContractSuite(
  String name,
  ReviewSchedulerPort Function() createScheduler,
) {
  group('ReviewSchedulerPort contract: $name', () {
    final baseNow = DateTime.utc(2026, 5, 1, 9, 0).millisecondsSinceEpoch;

    test('exposes a non-empty algorithmId', () {
      expect(createScheduler().algorithmId.trim(), isNotEmpty);
    });

    test('describes a brand-new card as isNew with a non-empty badge label', () {
      final scheduler = createScheduler();
      final display = scheduler.describeState(
        ReviewCardState(
          stability: 0,
          difficulty: 0,
          reps: 0,
          lapses: 0,
          dueAtMs: baseNow,
        ),
      );
      expect(display.isNew, isTrue);
      expect(display.badgeLabel, isNotEmpty);
      expect(display.queueLabel, isNotEmpty);
      expect(display.dueAtMs, baseNow);
    });

    test('Easy advances dueAt into the future and transitions out of new state',
        () {
      final scheduler = createScheduler();
      final initial = ReviewCardState(
        stability: 0,
        difficulty: 0,
        reps: 0,
        lapses: 0,
        dueAtMs: baseNow,
      );
      final firstRes = scheduler.schedule(
        ReviewScheduleRequest(
          currentState: initial,
          rating: ReviewRating.easy,
          nowMs: baseNow,
        ),
      );
      expect(firstRes.isOk, isTrue);
      final first = firstRes.valueOrNull!;
      expect(first.algorithmId, scheduler.algorithmId);
      expect(first.nextState.reps, greaterThan(initial.reps));
      expect(first.nextState.lapses, initial.lapses);
      expect(
        first.nextState.dueAtMs - baseNow,
        greaterThanOrEqualTo(const Duration(days: 1).inMilliseconds),
      );
      expect(first.displayState.isNew, isFalse);
      expect(first.displayState.dueAtMs, first.nextState.dueAtMs);
      expect(first.displayState, scheduler.describeState(first.nextState));

      final secondRes = scheduler.schedule(
        ReviewScheduleRequest(
          currentState: first.nextState,
          rating: ReviewRating.easy,
          nowMs: first.nextState.dueAtMs,
        ),
      );
      expect(secondRes.isOk, isTrue);
      final second = secondRes.valueOrNull!;
      expect(second.nextState.reps, greaterThan(first.nextState.reps));
      expect(
        second.nextState.dueAtMs - first.nextState.dueAtMs,
        greaterThan(first.nextState.dueAtMs - baseNow),
      );
    });

    test('Forgot increments lapses and schedules a short retry window', () {
      final scheduler = createScheduler();
      final reviewed = ReviewCardState(
        stability: 4.0,
        difficulty: 4.5,
        reps: 2,
        lapses: 0,
        dueAtMs: baseNow,
      );
      final resultRes = scheduler.schedule(
        ReviewScheduleRequest(
          currentState: reviewed,
          rating: ReviewRating.forgot,
          nowMs: baseNow,
        ),
      );
      expect(resultRes.isOk, isTrue);
      final result = resultRes.valueOrNull!;
      expect(result.algorithmId, scheduler.algorithmId);
      expect(result.nextState.lapses, 1);
      expect(result.nextState.dueAtMs, greaterThan(baseNow));
      expect(
        result.nextState.dueAtMs - baseNow,
        lessThan(const Duration(hours: 1).inMilliseconds),
      );
      expect(result.displayState, scheduler.describeState(result.nextState));
      expect(result.displayState.isNew, isFalse);
    });
  });
}

void main() {
  test('reviewSchedulerPortProvider throws UnboundPortError when unbound', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      () => container.read(reviewSchedulerPortProvider),
      throwsA(
        isA<UnboundPortError>().having(
          (e) => e.portName,
          'portName',
          'reviewSchedulerPort',
        ),
      ),
    );
  });

  _registerSchedulerContractSuite(
    'FsrsReviewScheduler',
    () => const FsrsReviewScheduler(),
  );

  _registerSchedulerContractSuite(
    'FixedIntervalReviewScheduler',
    () => const FixedIntervalReviewScheduler(),
  );

  test(
      'FsrsReviewScheduler and FixedIntervalReviewScheduler produce distinct intervals and labels while matching legacy FSRS math',
      () {
    final now = DateTime.utc(2026, 5, 1, 9, 0).millisecondsSinceEpoch;
    const legacy = FsrsScheduler();
    const fsrsPort = FsrsReviewScheduler();
    const fixedPort = FixedIntervalReviewScheduler();

    final legacyNext = legacy.schedule(
      stability: 0,
      difficulty: 0,
      reps: 0,
      lapses: 0,
      rating: FsrsRating.easy,
      nowMs: now,
    );
    final req = ReviewScheduleRequest(
      currentState: ReviewCardState(
        stability: 0,
        difficulty: 0,
        reps: 0,
        lapses: 0,
        dueAtMs: now,
      ),
      rating: ReviewRating.easy,
      nowMs: now,
    );

    final fsrsRes = fsrsPort.schedule(req).valueOrNull!;
    final fixedRes = fixedPort.schedule(req).valueOrNull!;

    // Exact equivalence with legacy FSRS math.
    expect(fsrsRes.nextState.stability, legacyNext.stability);
    expect(fsrsRes.nextState.difficulty, legacyNext.difficulty);
    expect(fsrsRes.nextState.reps, legacyNext.reps);
    expect(fsrsRes.nextState.lapses, legacyNext.lapses);
    expect(fsrsRes.nextState.dueAtMs, legacyNext.dueAtMs);
    expect(fsrsRes.displayState.badgeLabel, '4 天');
    expect(fsrsRes.displayState.queueLabel, '4天');

    // Distinct alternative scheduling contract.
    expect(fixedRes.algorithmId, isNot(fsrsRes.algorithmId));
    expect(fixedRes.nextState.dueAtMs, isNot(fsrsRes.nextState.dueAtMs));
    expect(
      fixedRes.nextState.dueAtMs - now,
      const Duration(days: 1).inMilliseconds,
    );
    expect(fixedRes.displayState.badgeLabel, '固定 1 天');
    expect(fixedRes.displayState.queueLabel, '1天');
  });

  test('FixedIntervalReviewScheduler handles repeat forgot without looking new',
      () {
    final now = DateTime.utc(2026, 5, 1, 9, 0).millisecondsSinceEpoch;
    const fixedPort = FixedIntervalReviewScheduler();
    final forgotNew = fixedPort.schedule(
      ReviewScheduleRequest(
        currentState: ReviewCardState(
          stability: 0,
          difficulty: 0,
          reps: 0,
          lapses: 0,
          dueAtMs: now,
        ),
        rating: ReviewRating.forgot,
        nowMs: now,
      ),
    ).valueOrNull!;
    expect(forgotNew.nextState.lapses, 1);
    expect(forgotNew.displayState.isNew, isFalse);
    expect(forgotNew.displayState.badgeLabel, '重学');
    expect(forgotNew.displayState.queueLabel, '重学');

    const emptySteps = FixedIntervalReviewScheduler(intervalStepsDays: <int>[]);
    final errRes = emptySteps.schedule(
      ReviewScheduleRequest(
        currentState: ReviewCardState(
          stability: 0,
          difficulty: 0,
          reps: 0,
          lapses: 0,
          dueAtMs: now,
        ),
        rating: ReviewRating.easy,
        nowMs: now,
      ),
    );
    expect(errRes.isErr, isTrue);
    expect(errRes.errorOrNull!.code, EchoErrorCode.invalidInput);
  });
}
