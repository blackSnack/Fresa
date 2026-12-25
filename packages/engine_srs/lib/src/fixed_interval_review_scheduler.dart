import 'dart:math' as math;

import 'package:core_foundation/core_foundation.dart';

import 'review_scheduler_port.dart';

/// Deterministic fixed-interval [ReviewSchedulerPort] implementation used to
/// prove dual-implementation substitutability without changing UI or dictation
/// code (ADR-0007, #155).
final class FixedIntervalReviewScheduler implements ReviewSchedulerPort {
  const FixedIntervalReviewScheduler({
    this.intervalStepsDays = defaultStepsDays,
    this.forgotDelay = const Duration(minutes: 5),
  });

  static const String id = 'fixed_interval';
  static const List<int> defaultStepsDays = <int>[1, 3, 7, 14, 30];

  final List<int> intervalStepsDays;
  final Duration forgotDelay;

  @override
  String get algorithmId => id;

  @override
  Result<ReviewScheduleResult, EchoError> schedule(
    ReviewScheduleRequest request,
  ) {
    final current = request.currentState;
    final currentDifficulty = current.difficulty <= 0
        ? 5.0
        : current.difficulty.clamp(1.0, 10.0);

    final ReviewCardState nextState;
    if (request.rating == ReviewRating.forgot) {
      nextState = ReviewCardState(
        stability: 0.0,
        difficulty: math.min(10.0, currentDifficulty + 0.5),
        reps: current.reps,
        lapses: current.lapses + 1,
        dueAtMs: request.nowMs + forgotDelay.inMilliseconds,
      );
    } else {
      if (intervalStepsDays.isEmpty) {
        return const Err<ReviewScheduleResult, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'intervalStepsDays must contain at least one interval',
          ),
        );
      }
      final stepIndex = (current.reps == 0 || current.stability <= 0)
          ? 0
          : _findNextStepIndex(current.stability);
      final rawDays = intervalStepsDays[stepIndex];
      final intervalDays = rawDays < 1 ? 1 : rawDays;
      nextState = ReviewCardState(
        stability: intervalDays.toDouble(),
        difficulty: math.max(1.0, currentDifficulty - 0.2),
        reps: current.reps + 1,
        lapses: current.lapses,
        dueAtMs: request.nowMs + intervalDays * Duration.millisecondsPerDay,
      );
    }

    return Ok<ReviewScheduleResult, EchoError>(
      ReviewScheduleResult(
        algorithmId: algorithmId,
        nextState: nextState,
        displayState: describeState(nextState),
      ),
    );
  }

  int _findNextStepIndex(double currentStability) {
    for (var i = 0; i < intervalStepsDays.length; i++) {
      if (intervalStepsDays[i] > currentStability) {
        return i;
      }
    }
    return intervalStepsDays.length - 1;
  }

  @override
  ReviewScheduleDisplayState describeState(ReviewCardState state) {
    if (state.reps == 0 && state.lapses == 0) {
      return ReviewScheduleDisplayState(
        isNew: true,
        dueAtMs: state.dueAtMs,
        badgeLabel: '新卡',
        queueLabel: '新卡',
      );
    }
    if (state.stability <= 0) {
      return ReviewScheduleDisplayState(
        isNew: false,
        intervalDays: 0,
        dueAtMs: state.dueAtMs,
        badgeLabel: '重学',
        queueLabel: '重学',
      );
    }
    final days = state.stability.round();
    return ReviewScheduleDisplayState(
      isNew: false,
      intervalDays: days,
      dueAtMs: state.dueAtMs,
      badgeLabel: '固定 $days 天',
      queueLabel: '$days天',
    );
  }
}
