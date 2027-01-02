import 'package:feature_player/feature_player.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  FullscreenGestureContext makeContext({
    double stageWidth = 844,
    double stageHeight = 390,
    double safeLeft = 59,
    double safeRight = 59,
    double safeTop = 0,
    double bottomReservedHeight = 70,
    int currentPositionMs = 120000,
    int durationMs = 1200000,
    double currentRate = 1.0,
    bool isTouchPointer = true,
    bool isRecording = false,
    bool hasL3Popover = false,
    bool hasL4Panel = false,
    bool supportsVolumeControl = true,
    bool supportsBrightnessControl = true,
    double initialVolume = 0.60,
    double initialBrightness = 0.70,
  }) {
    return FullscreenGestureContext(
      stageWidth: stageWidth,
      stageHeight: stageHeight,
      safeLeft: safeLeft,
      safeRight: safeRight,
      safeTop: safeTop,
      bottomReservedHeight: bottomReservedHeight,
      currentPositionMs: currentPositionMs,
      durationMs: durationMs,
      currentRate: currentRate,
      isTouchPointer: isTouchPointer,
      isRecording: isRecording,
      hasL3Popover: hasL3Popover,
      hasL4Panel: hasL4Panel,
      supportsVolumeControl: supportsVolumeControl,
      supportsBrightnessControl: supportsBrightnessControl,
      initialVolume: initialVolume,
      initialBrightness: initialBrightness,
    );
  }

  group('FullscreenGestureStateMachine — Hot-zones & Hard Blocks (ADR-0011/0013)', () {
    test('enforces left/right edge guards max(24, safeInset + 16) and top/bottom guards', () {
      expect(FullscreenGestureStateMachine.edgeGuardInset(0), 24.0);
      expect(FullscreenGestureStateMachine.edgeGuardInset(5), 24.0);
      expect(FullscreenGestureStateMachine.edgeGuardInset(20), 36.0);
      expect(FullscreenGestureStateMachine.edgeGuardInset(59), 75.0);

      final sm = FullscreenGestureStateMachine();
      // Left edge guard hit (safeLeft=59 -> guard=75)
      final leftEdge = sm.onPointerDown(x: 40, y: 180, context: makeContext());
      expect(sm.state.mode, FullscreenGestureMode.idle);
      expect(leftEdge.whereType<NotifyEdgeGuardHit>(), hasLength(1));

      // Right edge guard hit (844 - 75 = 769)
      final rightEdge = sm.onPointerDown(x: 800, y: 180, context: makeContext());
      expect(sm.state.mode, FullscreenGestureMode.idle);
      expect(rightEdge.whereType<NotifyEdgeGuardHit>(), hasLength(1));

      // Top bar guard hit (safeTop=0 -> 48)
      final topHit = sm.onPointerDown(x: 422, y: 30, context: makeContext());
      expect(sm.state.mode, FullscreenGestureMode.idle);
      expect(topHit, isEmpty);

      // Bottom bar guard hit (390 - 70 = 320)
      final bottomHit = sm.onPointerDown(x: 422, y: 350, context: makeContext());
      expect(sm.state.mode, FullscreenGestureMode.idle);
      expect(bottomHit, isEmpty);
    });

    test('partitions effective width strictly into 35% volume / 30% buffer / 35% brightness', () {
      // stageWidth=1000, safeLeft=0, safeRight=0 -> guard=24 on both sides -> effWidth=952 (24..976)
      // left 35%: 24..357.2, mid 30%: 357.2..642.8, right 35%: 642.8..976
      expect(
        FullscreenGestureStateMachine.resolveVerticalZone(
          x: 200,
          stageWidth: 1000,
          safeLeft: 0,
          safeRight: 0,
        ),
        FullscreenVerticalZone.volume,
      );
      expect(
        FullscreenGestureStateMachine.resolveVerticalZone(
          x: 500,
          stageWidth: 1000,
          safeLeft: 0,
          safeRight: 0,
        ),
        FullscreenVerticalZone.buffer,
      );
      expect(
        FullscreenGestureStateMachine.resolveVerticalZone(
          x: 800,
          stageWidth: 1000,
          safeLeft: 0,
          safeRight: 0,
        ),
        FullscreenVerticalZone.brightness,
      );
    });

    test('hard-blocks gestures for non-touch pointer, recording, L3 popover, or L4 panel', () {
      final sm = FullscreenGestureStateMachine();
      for (final ctx in <FullscreenGestureContext>[
        makeContext(isTouchPointer: false),
        makeContext(isRecording: true),
        makeContext(hasL3Popover: true),
        makeContext(hasL4Panel: true),
      ]) {
        final effects = sm.onPointerDown(x: 422, y: 180, context: ctx);
        expect(sm.state.mode, FullscreenGestureMode.idle);
        expect(effects, isEmpty);
      }
    });
  });

  group('FullscreenGestureStateMachine — Arbitration & Seek / Volume / Brightness', () {
    test('horizontal drag past 16pt with aspect >=1.5 cancels long-press and commits once on release', () {
      final sm = FullscreenGestureStateMachine();
      final downEffects = sm.onPointerDown(x: 422, y: 180, context: makeContext());
      final timerEffect = downEffects.whereType<ScheduleLongPressTimer>().single;
      expect(timerEffect.durationMs, 350);

      // Move horizontally 96pt (+20s)
      final moveEffects = sm.onPointerMove(x: 422 + 96, y: 185);
      expect(sm.state.mode, FullscreenGestureMode.seeking);
      expect(moveEffects.whereType<CancelLongPressTimer>(), hasLength(1));
      expect(moveEffects.whereType<CommitSeek>(), isEmpty); // 0 seeks during drag!
      expect(sm.state.seekPreview?.deltaMs, closeTo(20000, 100));

      // Stale timer fire after direction lock is ignored
      expect(sm.onLongPressTimerFired(timerEffect.generation), isEmpty);
      expect(sm.state.mode, FullscreenGestureMode.seeking);

      // Release commits once
      final upEffects = sm.onPointerUp();
      final commit = upEffects.whereType<CommitSeek>().single;
      expect(commit.targetPositionMs, closeTo(140000, 100));
      expect(sm.state.mode, FullscreenGestureMode.idle);
    });

    test('upward swipe past -56pt during seek cancels commit on release', () {
      final sm = FullscreenGestureStateMachine();
      sm.onPointerDown(x: 422, y: 200, context: makeContext());
      sm.onPointerMove(x: 522, y: 200);
      expect(sm.state.mode, FullscreenGestureMode.seeking);

      sm.onPointerMove(x: 522, y: 140); // dy = -60 < -56
      expect(sm.state.seekPreview?.isCancelled, isTrue);

      final upEffects = sm.onPointerUp();
      expect(upEffects.whereType<CommitSeek>(), isEmpty);
      expect(upEffects.whereType<SeekCancelled>(), hasLength(1));
    });

    test('left 35% vertical drag adjusts volume [0..1], right 35% adjusts brightness [0.1..1], center 30% yields', () {
      final sm = FullscreenGestureStateMachine();
      // Left 35% (x=150 on width=844, safe=59 -> guard=75, eff=694, relX=(150-75)/694=0.108)
      sm.onPointerDown(
        x: 150,
        y: 200,
        context: makeContext(initialVolume: 0.50),
      );
      final volEffects = sm.onPointerMove(x: 150, y: 150); // dy=-50 -> volume up
      expect(sm.state.mode, FullscreenGestureMode.volume);
      final appliedVol = volEffects.whereType<ApplyVolume>().single;
      expect(appliedVol.level, greaterThan(0.50));
      expect(appliedVol.level, lessThanOrEqualTo(1.0));
      sm.onPointerUp();

      // Right 35% (x=700, relX=(700-75)/694=0.90)
      sm.onPointerDown(
        x: 700,
        y: 200,
        context: makeContext(initialBrightness: 0.20),
      );
      final briEffects = sm.onPointerMove(x: 700, y: 380); // huge down drag -> clamps at 0.10
      expect(sm.state.mode, FullscreenGestureMode.brightness);
      final appliedBri = briEffects.whereType<ApplyBrightness>().single;
      expect(appliedBri.level, closeTo(0.10, 1e-6));
      sm.onPointerUp();

      // Center 30% (x=422, relX=0.50) -> vertical drag yields cleanly
      sm.onPointerDown(x: 422, y: 200, context: makeContext());
      sm.onPointerMove(x: 422, y: 140);
      expect(sm.state.mode, FullscreenGestureMode.idle);
    });

    test('volume/brightness gestures yield safely when platform capability is unsupported', () {
      final sm = FullscreenGestureStateMachine();
      sm.onPointerDown(
        x: 150,
        y: 200,
        context: makeContext(supportsVolumeControl: false),
      );
      sm.onPointerMove(x: 150, y: 140);
      expect(sm.state.mode, FullscreenGestureMode.idle);

      sm.onPointerDown(
        x: 700,
        y: 200,
        context: makeContext(supportsBrightnessControl: false),
      );
      sm.onPointerMove(x: 700, y: 140);
      expect(sm.state.mode, FullscreenGestureMode.idle);
    });
  });

  group('FullscreenGestureStateMachine — Scheme C Tiered Speed & Unified Up-Swipe Lock (ADR-0013)', () {
    test('350ms hold enters 2x temp speed; horizontal drag every 44pt switches 1x/1.5x/2x/3x; direct release restores prior speed', () {
      final sm = FullscreenGestureStateMachine();
      final down = sm.onPointerDown(x: 422, y: 200, context: makeContext(currentRate: 1.0));
      final gen = down.whereType<ScheduleLongPressTimer>().single.generation;

      // Subtle jitter (<12pt) does not block long press
      sm.onPointerMove(x: 428, y: 204);
      final fired = sm.onLongPressTimerFired(gen);
      expect(sm.state.mode, FullscreenGestureMode.speed);
      expect(sm.state.activeSpeedRate, 2.0);
      expect(sm.state.speedLockPhase, SchemeCLockVisualPhase.idle);
      expect(fired.whereType<TriggerHapticTick>(), hasLength(1));
      expect(fired.whereType<ApplyPlaybackRate>().single.rate, 2.0);

      // Slide right +44pt -> 3.0x
      final to3x = sm.onPointerMove(x: 422 + 44, y: 200);
      expect(sm.state.activeSpeedRate, 3.0);
      expect(to3x.whereType<ApplyPlaybackRate>().single.rate, 3.0);
      expect(to3x.whereType<TriggerHapticTick>(), hasLength(1));

      // Slide left -44pt from origin -> 1.5x
      final to15x = sm.onPointerMove(x: 422 - 44, y: 200);
      expect(sm.state.activeSpeedRate, 1.5);
      expect(to15x.whereType<ApplyPlaybackRate>().single.rate, 1.5);

      // Direct release without upward swipe -> restores 1.0x, stays unlocked
      final release = sm.onPointerUp();
      expect(sm.state.mode, FullscreenGestureMode.idle);
      expect(sm.state.isSpeedLocked, isFalse);
      expect(sm.state.persistentRate, 1.0);
      expect(sm.state.showWhisperBadge, isFalse);
      final restore = release.whereType<ApplyPlaybackRate>().single;
      expect(restore.rate, 1.0);
    });

    test('upward swipe >=48pt locks selected non-1x rate and shows whisper badge', () {
      final sm = FullscreenGestureStateMachine();
      final down = sm.onPointerDown(x: 422, y: 220, context: makeContext(currentRate: 1.0));
      sm.onLongPressTimerFired(down.whereType<ScheduleLongPressTimer>().single.generation);

      // Select 2.0x and swipe up past -48pt
      final arm = sm.onPointerMove(x: 422, y: 220 - 50);
      expect(sm.state.speedLockArmed, isTrue);
      expect(sm.state.speedLockPhase, SchemeCLockVisualPhase.armed);
      expect(arm.whereType<TriggerHapticTick>(), hasLength(1));

      final release = sm.onPointerUp();
      expect(sm.state.mode, FullscreenGestureMode.idle);
      expect(sm.state.isSpeedLocked, isTrue);
      expect(sm.state.persistentRate, 2.0);
      expect(sm.state.showWhisperBadge, isTrue);
      final commit = release.whereType<ApplyPlaybackRate>().single;
      expect(commit.rate, 2.0);
      expect(commit.persistent, isTrue);
    });

    test('when locked at 2x, re-long-press recalls 2x; sliding to 1x WITHOUT upward swipe keeps 2x lock; sliding to 1x WITH upward swipe restores 1x normal speed and hides whisper badge', () {
      final sm = FullscreenGestureStateMachine();
      // First lock at 2x
      var down = sm.onPointerDown(x: 422, y: 220, context: makeContext(currentRate: 1.0));
      sm.onLongPressTimerFired(down.whereType<ScheduleLongPressTimer>().single.generation);
      sm.onPointerMove(x: 422, y: 160);
      sm.onPointerUp();
      expect(sm.state.isSpeedLocked, isTrue);
      expect(sm.state.persistentRate, 2.0);

      // Second long-press: recalls 2x in locked phase
      down = sm.onPointerDown(x: 422, y: 220, context: makeContext(currentRate: 2.0));
      sm.onLongPressTimerFired(down.whereType<ScheduleLongPressTimer>().single.generation);
      expect(sm.state.activeSpeedRate, 2.0);
      expect(sm.state.speedLockPhase, SchemeCLockVisualPhase.locked);

      // Slide to 1x (-88pt) but release WITHOUT swiping up -> restores locked 2x!
      sm.onPointerMove(x: 422 - 88, y: 220);
      expect(sm.state.activeSpeedRate, 1.0);
      expect(sm.state.speedLockArmed, isFalse);
      final tempRelease = sm.onPointerUp();
      expect(sm.state.isSpeedLocked, isTrue);
      expect(sm.state.persistentRate, 2.0);
      expect(sm.state.showWhisperBadge, isTrue);
      expect(tempRelease.whereType<ApplyPlaybackRate>().single.rate, 2.0);

      // Third long-press: slide to 1x AND swipe up -50pt -> commits 1x, unlocks, hides whisper badge!
      down = sm.onPointerDown(x: 422, y: 220, context: makeContext(currentRate: 2.0));
      sm.onLongPressTimerFired(down.whereType<ScheduleLongPressTimer>().single.generation);
      sm.onPointerMove(x: 422 - 88, y: 165);
      expect(sm.state.activeSpeedRate, 1.0);
      expect(sm.state.speedLockArmed, isTrue);
      expect(sm.state.speedLockPhase, SchemeCLockVisualPhase.armed);

      final restoreNormal = sm.onPointerUp();
      expect(sm.state.isSpeedLocked, isFalse);
      expect(sm.state.persistentRate, 1.0);
      expect(sm.state.showWhisperBadge, isFalse);
      final commit = restoreNormal.whereType<ApplyPlaybackRate>().single;
      expect(commit.rate, 1.0);
      expect(commit.persistent, isTrue);
    });

    test('cancelActiveGesture (background/call/episode-switch) increments generation, commits 0 seek, and restores prior speed', () {
      final sm = FullscreenGestureStateMachine();
      final down = sm.onPointerDown(x: 422, y: 220, context: makeContext(currentRate: 1.0));
      final gen = down.whereType<ScheduleLongPressTimer>().single.generation;
      sm.onLongPressTimerFired(gen);
      sm.onPointerMove(x: 422 + 44, y: 220); // 3x temp
      expect(sm.state.activeSpeedRate, 3.0);

      final cancelEffects = sm.cancelActiveGesture();
      expect(sm.state.mode, FullscreenGestureMode.idle);
      expect(sm.generation, greaterThan(gen));
      expect(cancelEffects.whereType<CancelLongPressTimer>(), hasLength(1));
      expect(cancelEffects.whereType<ApplyPlaybackRate>().single.rate, 1.0);
      expect(cancelEffects.whereType<CommitSeek>(), isEmpty);

      // Stale timer firing from prior generation is ignored
      expect(sm.onLongPressTimerFired(gen), isEmpty);
    });
  });
}
