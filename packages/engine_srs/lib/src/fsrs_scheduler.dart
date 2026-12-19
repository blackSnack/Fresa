import 'dart:math' as math;

/// Binary Stage 1 review rating matching `review_logs.rating` schema.
enum FsrsRating {
  forgot(1),
  easy(3);

  const FsrsRating(this.value);

  final int value;
}

/// Output FSRS memory state produced by [FsrsScheduler.schedule].
final class FsrsState {
  const FsrsState({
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
}

/// Pure-Dart FSRS spaced repetition scheduler (`简单` vs `忘记`).
final class FsrsScheduler {
  const FsrsScheduler({
    this.requestRetention = 0.9,
    this.forgotDelay = const Duration(minutes: 2),
  });

  final double requestRetention;
  final Duration forgotDelay;

  /// Computes next stability, difficulty, counters, and due timestamp in UTC ms.
  FsrsState schedule({
    required double stability,
    required double difficulty,
    required int reps,
    required int lapses,
    required FsrsRating rating,
    required int nowMs,
  }) {
    final currentD = difficulty <= 0 ? 5.0 : difficulty.clamp(1.0, 10.0);

    if (rating == FsrsRating.forgot) {
      final nextD = math.min(10.0, currentD + 0.85);
      final baseS = stability <= 0 ? 1.0 : stability;
      final nextS = math.max(0.25, baseS * 0.35);
      return FsrsState(
        stability: nextS,
        difficulty: nextD,
        reps: reps,
        lapses: lapses + 1,
        dueAtMs: nowMs + forgotDelay.inMilliseconds,
      );
    }

    // Easy (rating == 3): stabilize lower difficulty and grow interval exponentially.
    final nextD = math.max(1.0, (reps == 0 && difficulty <= 0 ? 4.2 : currentD) - 0.35);
    final double nextS;
    if (reps == 0 || stability <= 0) {
      nextS = 4.0;
    } else {
      final growth = 1.65 + (11.0 - nextD) * 0.14 * math.pow(stability, -0.15);
      nextS = math.min(3650.0, stability * growth.clamp(1.35, 3.2));
    }

    final retentionBoost = math.log(requestRetention) / math.log(0.9);
    final rawDays = (nextS * retentionBoost).round();
    final intervalDays = rawDays < 1 ? 1 : rawDays;

    return FsrsState(
      stability: nextS,
      difficulty: nextD,
      reps: reps + 1,
      lapses: lapses,
      dueAtMs: nowMs + intervalDays * Duration.millisecondsPerDay,
    );
  }
}
