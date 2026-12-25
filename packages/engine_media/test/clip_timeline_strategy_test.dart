import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:riverpod/riverpod.dart';
import 'package:test/test.dart';

void main() {
  test('clipTimelineStrategyProvider throws UnboundPortError without override', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      () => container.read(clipTimelineStrategyProvider),
      throwsA(isA<UnboundPortError>()),
    );
  });

  final implementations = <String, ClipTimelineStrategy>{
    'MagneticClipTimelineStrategy': const MagneticClipTimelineStrategy(),
    'IndexedClipTimelineStrategy': const IndexedClipTimelineStrategy(),
  };

  final cues = <CueTimeSpan>[
    const CueTimeSpan(startMs: 5000, endMs: 8200, label: 'Second'),
    const CueTimeSpan(startMs: 1000, endMs: 4200, label: 'First'),
    const CueTimeSpan(startMs: 4500, endMs: 4900, label: 'Bridge'),
  ];

  for (final entry in implementations.entries) {
    group('ClipTimelineStrategy dual-implementation contract: ${entry.key}', () {
      final strategy = entry.value;

      test('enforces ±150ms magnetic snap tolerance and tie breaking', () {
        expect(strategy.minSpanMs, 300);
        expect(strategy.defaultToleranceMs, 150);
        expect(strategy.snapPosition(1150, cues: cues), 1000);
        expect(strategy.snapPosition(850, cues: cues), 1000);
        expect(strategy.snapPosition(1151, cues: cues), 1151);
        expect(strategy.snapPosition(4350, cues: cues), 4200);
        expect(strategy.snapPosition(9000, cues: const <CueTimeSpan>[]), 9000);
      });

      test('enforces 300ms min span, max span cap, and pan clamping', () {
        final tightStart = strategy.adjustStart(
          current: const ClipSelection(startMs: 1000, endMs: 4200),
          rawStartMs: 4100,
          durationMs: 10000,
          cues: cues,
        );
        expect(tightStart.endMs - tightStart.startMs, greaterThanOrEqualTo(300));

        final cappedEnd = strategy.adjustEnd(
          current: const ClipSelection(startMs: 1000, endMs: 4200),
          rawEndMs: 9500,
          durationMs: 10000,
          cues: cues,
          maxSpanMs: 5000,
        );
        expect(cappedEnd.endMs, lessThanOrEqualTo(6000));

        final panned = strategy.panSelection(
          current: const ClipSelection(startMs: 8000, endMs: 9500),
          deltaMs: 3000,
          durationMs: 10000,
        );
        expect(panned.startMs, 8500);
        expect(panned.endMs, 10000);
      });

      test('zoom span <-> progress round-trips and stays monotonic', () {
        const durationMs = 120000;
        const maxClipMs = 20000;
        final fullSpan = strategy.spanForZoomProgress(
          durationMs: durationMs,
          maxClipDurationMs: maxClipMs,
          progress: 0.0,
        );
        final deepSpan = strategy.spanForZoomProgress(
          durationMs: durationMs,
          maxClipDurationMs: maxClipMs,
          progress: 1.0,
        );
        expect(fullSpan, durationMs);
        expect(deepSpan, strategy.deepestZoomSpanMs(
          durationMs: durationMs,
          maxClipDurationMs: maxClipMs,
        ));
        final midProgress = strategy.zoomProgressForSpan(
          durationMs: durationMs,
          maxClipDurationMs: maxClipMs,
          spanMs: 24000,
        );
        expect(midProgress, inInclusiveRange(0.0, 1.0));
        expect(
          strategy.spanForZoomProgress(
            durationMs: durationMs,
            maxClipDurationMs: maxClipMs,
            progress: midProgress,
          ),
          closeTo(24000, 150),
        );
      });

      test('computes bounded priority-first thumbnail samples', () {
        final samples = strategy.computeThumbnailSampleTimes(
          viewStartMs: 1000,
          viewEndMs: 13000,
          totalDurationMs: 20000,
          prioritySampleMs: 2500,
          sampleCount: 12,
        );
        expect(samples, hasLength(12));
        expect(samples.first, 2500);
        expect(samples.toSet(), hasLength(12));
        for (final ms in samples) {
          expect(ms, inInclusiveRange(1000, 20000));
        }
      });
    });
  }
}
