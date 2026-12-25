import 'package:core_foundation/core_foundation.dart';
import 'package:meta/meta.dart';
import 'package:riverpod/riverpod.dart';

/// Algorithm-agnostic binary review rating matching `review_logs.rating`.
enum ReviewRating {
  forgot(1),
  easy(3);

  const ReviewRating(this.value);

  final int value;
}

/// Persisted review-memory state passed across [ReviewSchedulerPort] without
/// exposing algorithm-specific names to UI callers.
@immutable
final class ReviewCardState {
  const ReviewCardState({
    required this.stability,
    required this.difficulty,
    required this.reps,
    required this.lapses,
    required this.dueAtMs,
  });

  final double stability;
  final double difficulty;
  final int reps;
  final int lapses;
  final int dueAtMs;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReviewCardState &&
          runtimeType == other.runtimeType &&
          stability == other.stability &&
          difficulty == other.difficulty &&
          reps == other.reps &&
          lapses == other.lapses &&
          dueAtMs == other.dueAtMs;

  @override
  int get hashCode =>
      Object.hash(stability, difficulty, reps, lapses, dueAtMs);
}

/// Algorithm-agnostic display projection rendered by flashcard UI surfaces.
///
/// Prevents widgets from inspecting internal scheduler fields such as
/// `fsrsStability` or `reps` (ADR-0007, #124 §5, #155).
@immutable
final class ReviewScheduleDisplayState {
  const ReviewScheduleDisplayState({
    required this.isNew,
    required this.dueAtMs,
    required this.badgeLabel,
    required this.queueLabel,
    this.intervalDays,
  });

  final bool isNew;
  final int? intervalDays;
  final int dueAtMs;
  final String badgeLabel;
  final String queueLabel;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReviewScheduleDisplayState &&
          runtimeType == other.runtimeType &&
          isNew == other.isNew &&
          intervalDays == other.intervalDays &&
          dueAtMs == other.dueAtMs &&
          badgeLabel == other.badgeLabel &&
          queueLabel == other.queueLabel;

  @override
  int get hashCode =>
      Object.hash(isNew, intervalDays, dueAtMs, badgeLabel, queueLabel);
}

/// Input payload passed to [ReviewSchedulerPort.schedule].
@immutable
final class ReviewScheduleRequest {
  const ReviewScheduleRequest({
    required this.currentState,
    required this.rating,
    required this.nowMs,
  });

  final ReviewCardState currentState;
  final ReviewRating rating;
  final int nowMs;
}

/// Next persisted state and UI projection returned by [ReviewSchedulerPort].
@immutable
final class ReviewScheduleResult {
  const ReviewScheduleResult({
    required this.algorithmId,
    required this.nextState,
    required this.displayState,
  });

  final String algorithmId;
  final ReviewCardState nextState;
  final ReviewScheduleDisplayState displayState;
}

/// Pure-Dart spaced-repetition scheduling port decoupling review algorithms
/// from storage and UI (ADR-0007, #124 §5, #155).
abstract interface class ReviewSchedulerPort {
  /// Stable identifier distinguishing scheduler implementations.
  String get algorithmId;

  /// Computes the next memory state and display projection for [request].
  Result<ReviewScheduleResult, EchoError> schedule(
    ReviewScheduleRequest request,
  );

  /// Projects persisted [state] into an algorithm-agnostic UI display model.
  ReviewScheduleDisplayState describeState(ReviewCardState state);
}

/// Fail-fast composition-root placeholder for [ReviewSchedulerPort] (ADR-0007).
final reviewSchedulerPortProvider = Provider<ReviewSchedulerPort>(
  (ref) => requirePortOverride('reviewSchedulerPort', moduleName: 'engine_srs'),
);
