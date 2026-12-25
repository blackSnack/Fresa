import 'package:engine_srs/engine_srs.dart';
import 'package:test/test.dart';

void main() {
  group('FsrsScheduler pure math', () {
    const scheduler = FsrsScheduler();
    final baseNow = DateTime.utc(2026, 5, 1, 9, 0).millisecondsSinceEpoch;

    test(
        'Easy (rating 3) increases stability exponentially and schedules days ahead',
        () {
      final first = scheduler.schedule(
        stability: 0,
        difficulty: 0,
        reps: 0,
        lapses: 0,
        rating: FsrsRating.easy,
        nowMs: baseNow,
      );
      expect(first.reps, 1);
      expect(first.lapses, 0);
      expect(first.stability, greaterThan(1.0));
      expect(
        first.dueAtMs - baseNow,
        greaterThanOrEqualTo(const Duration(days: 1).inMilliseconds),
      );

      final second = scheduler.schedule(
        stability: first.stability,
        difficulty: first.difficulty,
        reps: first.reps,
        lapses: first.lapses,
        rating: FsrsRating.easy,
        nowMs: first.dueAtMs,
      );
      expect(second.reps, 2);
      expect(second.stability, greaterThan(first.stability));
      expect(
        second.dueAtMs - first.dueAtMs,
        greaterThan(first.dueAtMs - baseNow),
      );
    });

    test(
        'Forgot (rating 1) schedules 1-3 minute retry, increments lapses, raises difficulty',
        () {
      final res = scheduler.schedule(
        stability: 6.0,
        difficulty: 4.5,
        reps: 3,
        lapses: 0,
        rating: FsrsRating.forgot,
        nowMs: baseNow,
      );
      expect(res.lapses, 1);
      expect(res.stability, lessThan(6.0));
      expect(res.difficulty, greaterThan(4.5));
      final deltaMs = res.dueAtMs - baseNow;
      expect(deltaMs,
          greaterThanOrEqualTo(const Duration(minutes: 1).inMilliseconds));
      expect(deltaMs,
          lessThanOrEqualTo(const Duration(minutes: 3).inMilliseconds));
    });
  });
}
