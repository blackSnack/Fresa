import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'swipe_seek_calculator.dart';

/// Active arbitration phase of the fullscreen touch gesture state machine.
enum FullscreenGestureMode {
  idle,
  pending,
  seeking,
  volume,
  brightness,
  speed,
}

/// Three-zone vertical partition on the effective fullscreen canvas (ADR-0013).
enum FullscreenVerticalZone {
  volume,
  buffer,
  brightness,
}

/// Visual lock slot phase of the Scheme C fixed-grid speed bar (ADR-0013).
///
/// The text label remains permanently "锁定" in every phase (0px shift).
enum SchemeCLockVisualPhase {
  idle,
  locked,
  armed,
}

/// Immutable snapshot of host geometry and guard flags passed on pointer down.
@immutable
final class FullscreenGestureContext {
  const FullscreenGestureContext({
    required this.stageWidth,
    required this.stageHeight,
    required this.safeLeft,
    required this.safeRight,
    required this.safeTop,
    required this.bottomReservedHeight,
    required this.currentPositionMs,
    required this.durationMs,
    required this.currentRate,
    required this.isTouchPointer,
    required this.isRecording,
    required this.hasL3Popover,
    required this.hasL4Panel,
    required this.supportsVolumeControl,
    required this.supportsBrightnessControl,
    this.initialVolume = 0.68,
    this.initialBrightness = 0.80,
  });

  final double stageWidth;
  final double stageHeight;
  final double safeLeft;
  final double safeRight;
  final double safeTop;
  final double bottomReservedHeight;
  final int currentPositionMs;
  final int durationMs;
  final double currentRate;
  final bool isTouchPointer;
  final bool isRecording;
  final bool hasL3Popover;
  final bool hasL4Panel;
  final bool supportsVolumeControl;
  final bool supportsBrightnessControl;
  final double initialVolume;
  final double initialBrightness;
}

/// Observable immutable state emitted by [FullscreenGestureStateMachine].
@immutable
final class FullscreenGestureState {
  const FullscreenGestureState({
    this.mode = FullscreenGestureMode.idle,
    this.generation = 0,
    this.seekPreview,
    this.volumeLevel = 0.68,
    this.brightnessLevel = 0.80,
    this.activeSpeedRate = 1.0,
    this.persistentRate = 1.0,
    this.isSpeedLocked = false,
    this.speedLockArmed = false,
    this.wasLockedOnSpeedEntry = false,
  });

  final FullscreenGestureMode mode;
  final int generation;
  final SwipeSeekPreview? seekPreview;
  final double volumeLevel;
  final double brightnessLevel;
  final double activeSpeedRate;
  final double persistentRate;
  final bool isSpeedLocked;
  final bool speedLockArmed;
  final bool wasLockedOnSpeedEntry;

  bool get isDraggingOverlay =>
      mode == FullscreenGestureMode.seeking ||
      mode == FullscreenGestureMode.volume ||
      mode == FullscreenGestureMode.brightness ||
      mode == FullscreenGestureMode.speed;

  SchemeCLockVisualPhase get speedLockPhase {
    if (speedLockArmed) return SchemeCLockVisualPhase.armed;
    if (wasLockedOnSpeedEntry) return SchemeCLockVisualPhase.locked;
    return SchemeCLockVisualPhase.idle;
  }

  /// Whisper indicator is shown ONLY when locked at a non-1x rate and not
  /// actively editing speed via the top Scheme C bar.
  bool get showWhisperBadge =>
      isSpeedLocked &&
      (persistentRate - 1.0).abs() > 0.01 &&
      mode != FullscreenGestureMode.speed;

  FullscreenGestureState copyWith({
    FullscreenGestureMode? mode,
    int? generation,
    SwipeSeekPreview? seekPreview,
    bool clearSeekPreview = false,
    double? volumeLevel,
    double? brightnessLevel,
    double? activeSpeedRate,
    double? persistentRate,
    bool? isSpeedLocked,
    bool? speedLockArmed,
    bool? wasLockedOnSpeedEntry,
  }) {
    return FullscreenGestureState(
      mode: mode ?? this.mode,
      generation: generation ?? this.generation,
      seekPreview:
          clearSeekPreview ? null : (seekPreview ?? this.seekPreview),
      volumeLevel: volumeLevel ?? this.volumeLevel,
      brightnessLevel: brightnessLevel ?? this.brightnessLevel,
      activeSpeedRate: activeSpeedRate ?? this.activeSpeedRate,
      persistentRate: persistentRate ?? this.persistentRate,
      isSpeedLocked: isSpeedLocked ?? this.isSpeedLocked,
      speedLockArmed: speedLockArmed ?? this.speedLockArmed,
      wasLockedOnSpeedEntry:
          wasLockedOnSpeedEntry ?? this.wasLockedOnSpeedEntry,
    );
  }
}

/// Side-effect commands returned synchronously by [FullscreenGestureStateMachine].
sealed class FullscreenGestureEffect {
  const FullscreenGestureEffect();
}

final class ScheduleLongPressTimer extends FullscreenGestureEffect {
  const ScheduleLongPressTimer({
    required this.generation,
    required this.durationMs,
  });

  final int generation;
  final int durationMs;
}

final class CancelLongPressTimer extends FullscreenGestureEffect {
  const CancelLongPressTimer();
}

final class TriggerHapticTick extends FullscreenGestureEffect {
  const TriggerHapticTick();
}

final class CommitSeek extends FullscreenGestureEffect {
  const CommitSeek({
    required this.targetPositionMs,
    required this.deltaMs,
  });

  final int targetPositionMs;
  final int deltaMs;
}

final class SeekCancelled extends FullscreenGestureEffect {
  const SeekCancelled();
}

final class ApplyVolume extends FullscreenGestureEffect {
  const ApplyVolume(this.level);

  final double level;
}

final class ApplyBrightness extends FullscreenGestureEffect {
  const ApplyBrightness(this.level);

  final double level;
}

final class ApplyPlaybackRate extends FullscreenGestureEffect {
  const ApplyPlaybackRate(
    this.rate, {
    required this.persistent,
  });

  final double rate;
  final bool persistent;
}

final class NotifyEdgeGuardHit extends FullscreenGestureEffect {
  const NotifyEdgeGuardHit();
}

/// Pure-Dart arbitration state machine coordinating ADR-0011 horizontal
/// swipe-seek and ADR-0013 mobile volume/brightness + Scheme C tiered speed.
final class FullscreenGestureStateMachine {
  static const List<double> speedStops = <double>[1.0, 1.5, 2.0, 3.0];
  static const int longPressDelayMs = 350;
  static const double longPressMaxMovePt = 12.0;
  static const double swipeDeadZonePt = SwipeSeekCalculator.deadZonePt;
  static const double directionAspectRatio =
      SwipeSeekCalculator.aspectRatioThreshold;
  static const double speedStepWidthPt = 44.0;
  static const double speedLockUpwardThresholdPt = -48.0;
  static const double minEdgeGuardPt = 24.0;
  static const double safeEdgeExtraPt = 16.0;
  static const double topBarGuardExtraPt = 48.0;
  static const double leftZoneRatio = 0.35;
  static const double rightZoneStartRatio = 0.65;
  static const double verticalControlDragFactor = 0.55;
  static const double minBrightnessLevel = 0.10;

  FullscreenGestureState _state = const FullscreenGestureState();
  FullscreenGestureState get state => _state;
  int get generation => _state.generation;

  FullscreenGestureContext? _activeContext;
  double _originX = 0;
  double _originY = 0;
  bool _exceededLongPressMove = false;
  FullscreenVerticalZone? _verticalZone;
  double _startVolume = 0.68;
  double _startBrightness = 0.80;
  double _rateBeforeLongPress = 1.0;
  int _speedStartIndex = 2; // 2.0x

  /// Left/right system edge guard width: `max(24pt, safeInset + 16pt)`.
  static double edgeGuardInset(double safeInset) {
    final safe = safeInset.isFinite && safeInset > 0 ? safeInset : 0.0;
    return math.max(minEdgeGuardPt, safe + safeEdgeExtraPt);
  }

  /// Resolves the 35% volume / 30% buffer / 35% brightness partition on the
  /// effective canvas between left and right edge guards.
  static FullscreenVerticalZone? resolveVerticalZone({
    required double x,
    required double stageWidth,
    required double safeLeft,
    required double safeRight,
  }) {
    final leftGuard = edgeGuardInset(safeLeft);
    final rightGuard = edgeGuardInset(safeRight);
    final effWidth = stageWidth - leftGuard - rightGuard;
    if (effWidth <= 0) return null;
    if (x < leftGuard || x > stageWidth - rightGuard) return null;
    final relX = (x - leftGuard) / effWidth;
    if (relX < leftZoneRatio) return FullscreenVerticalZone.volume;
    if (relX > rightZoneStartRatio) return FullscreenVerticalZone.brightness;
    return FullscreenVerticalZone.buffer;
  }

  static int _closestStopIndex(double rate) {
    var bestIdx = 0;
    var bestDiff = (speedStops[0] - rate).abs();
    for (var i = 1; i < speedStops.length; i++) {
      final diff = (speedStops[i] - rate).abs();
      if (diff < bestDiff) {
        bestDiff = diff;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  /// Handles touch pointer down inside the video canvas backdrop.
  List<FullscreenGestureEffect> onPointerDown({
    required double x,
    required double y,
    required FullscreenGestureContext context,
  }) {
    // Hard blocks: non-touch pointer (ADR-0005), shadowing recording, L3/L4 overlays.
    if (!context.isTouchPointer ||
        context.isRecording ||
        context.hasL3Popover ||
        context.hasL4Panel) {
      return const <FullscreenGestureEffect>[];
    }

    // Left/right edge protection (iOS/iPadOS back-swipe & Dynamic Island).
    final leftGuard = edgeGuardInset(context.safeLeft);
    final rightGuard = edgeGuardInset(context.safeRight);
    if (x < leftGuard || x > context.stageWidth - rightGuard) {
      return const <FullscreenGestureEffect>[NotifyEdgeGuardHit()];
    }

    // Top bar & bottom scrubber exclusion.
    final topGuard = context.safeTop + topBarGuardExtraPt;
    final bottomGuardY = context.stageHeight - context.bottomReservedHeight;
    if (y < topGuard || y > bottomGuardY) {
      return const <FullscreenGestureEffect>[];
    }

    final nextGen = _state.generation + 1;
    _activeContext = context;
    _originX = x;
    _originY = y;
    _exceededLongPressMove = false;
    _verticalZone = resolveVerticalZone(
      x: x,
      stageWidth: context.stageWidth,
      safeLeft: context.safeLeft,
      safeRight: context.safeRight,
    );
    _startVolume = context.initialVolume.clamp(0.0, 1.0);
    _startBrightness = context.initialBrightness.clamp(minBrightnessLevel, 1.0);
    _rateBeforeLongPress = context.currentRate;

    _state = _state.copyWith(
      mode: FullscreenGestureMode.pending,
      generation: nextGen,
      clearSeekPreview: true,
      volumeLevel: _startVolume,
      brightnessLevel: _startBrightness,
      persistentRate: context.currentRate,
      speedLockArmed: false,
    );

    return <FullscreenGestureEffect>[
      ScheduleLongPressTimer(
        generation: nextGen,
        durationMs: longPressDelayMs,
      ),
    ];
  }

  /// Syncs actual system volume/brightness read asynchronously right after down.
  void updateBaselineMediaLevels({double? volume, double? brightness}) {
    if (volume != null && volume.isFinite) {
      _startVolume = volume.clamp(0.0, 1.0);
      if (_state.mode == FullscreenGestureMode.pending) {
        _state = _state.copyWith(volumeLevel: _startVolume);
      }
    }
    if (brightness != null && brightness.isFinite) {
      _startBrightness = brightness.clamp(minBrightnessLevel, 1.0);
      if (_state.mode == FullscreenGestureMode.pending) {
        _state = _state.copyWith(brightnessLevel: _startBrightness);
      }
    }
  }

  /// Fires when the 350ms long-press timer completes for [timerGeneration].
  List<FullscreenGestureEffect> onLongPressTimerFired(int timerGeneration) {
    if (timerGeneration != _state.generation) {
      return const <FullscreenGestureEffect>[];
    }
    if (_state.mode != FullscreenGestureMode.pending ||
        _exceededLongPressMove) {
      return const <FullscreenGestureEffect>[];
    }

    final wasLocked = _state.isSpeedLocked;
    final entryRate = wasLocked ? _state.persistentRate : 2.0;
    _speedStartIndex = _closestStopIndex(entryRate);
    final snappedRate = speedStops[_speedStartIndex];

    _state = _state.copyWith(
      mode: FullscreenGestureMode.speed,
      activeSpeedRate: snappedRate,
      wasLockedOnSpeedEntry: wasLocked,
      speedLockArmed: false,
    );

    return <FullscreenGestureEffect>[
      const TriggerHapticTick(),
      ApplyPlaybackRate(snappedRate, persistent: false),
    ];
  }

  /// Handles touch pointer movement.
  List<FullscreenGestureEffect> onPointerMove({
    required double x,
    required double y,
  }) {
    final ctx = _activeContext;
    if (ctx == null || _state.mode == FullscreenGestureMode.idle) {
      return const <FullscreenGestureEffect>[];
    }

    final dx = x - _originX;
    final dy = y - _originY;
    final absDx = dx.abs();
    final absDy = dy.abs();

    if (_state.mode == FullscreenGestureMode.pending) {
      if (absDx >= longPressMaxMovePt || absDy >= longPressMaxMovePt) {
        _exceededLongPressMove = true;
      }
      if (absDx < swipeDeadZonePt && absDy < swipeDeadZonePt) {
        return const <FullscreenGestureEffect>[];
      }

      // Past 16pt dead zone -> cancel long-press timer and lock axis.
      final effects = <FullscreenGestureEffect>[const CancelLongPressTimer()];
      final horizontalRatio = absDx / math.max(absDy, 0.01);
      final verticalRatio = absDy / math.max(absDx, 0.01);

      if (horizontalRatio >= directionAspectRatio) {
        if (ctx.durationMs <= 0) {
          _resetToIdle();
          return effects;
        }
        final preview = SwipeSeekCalculator.evaluate(
          dx: dx,
          dy: dy,
          stageWidth: ctx.stageWidth,
          startPositionMs: ctx.currentPositionMs,
          durationMs: ctx.durationMs,
        );
        _state = _state.copyWith(
          mode: FullscreenGestureMode.seeking,
          seekPreview: preview,
        );
        return effects;
      }

      if (verticalRatio >= directionAspectRatio) {
        if (_verticalZone == FullscreenVerticalZone.volume &&
            ctx.supportsVolumeControl) {
          final nextVol = _computeVerticalLevel(
            start: _startVolume,
            dy: dy,
            stageHeight: ctx.stageHeight,
            minLevel: 0.0,
          );
          _state = _state.copyWith(
            mode: FullscreenGestureMode.volume,
            volumeLevel: nextVol,
          );
          effects.add(ApplyVolume(nextVol));
          return effects;
        }
        if (_verticalZone == FullscreenVerticalZone.brightness &&
            ctx.supportsBrightnessControl) {
          final nextBri = _computeVerticalLevel(
            start: _startBrightness,
            dy: dy,
            stageHeight: ctx.stageHeight,
            minLevel: minBrightnessLevel,
          );
          _state = _state.copyWith(
            mode: FullscreenGestureMode.brightness,
            brightnessLevel: nextBri,
          );
          effects.add(ApplyBrightness(nextBri));
          return effects;
        }
      }

      // Center 30% vertical buffer, diagonal ambiguity, or unsupported capability -> yield.
      _resetToIdle();
      return effects;
    }

    switch (_state.mode) {
      case FullscreenGestureMode.seeking:
        final preview = SwipeSeekCalculator.evaluate(
          dx: dx,
          dy: dy,
          stageWidth: ctx.stageWidth,
          startPositionMs: ctx.currentPositionMs,
          durationMs: ctx.durationMs,
        );
        _state = _state.copyWith(seekPreview: preview);
        return const <FullscreenGestureEffect>[];

      case FullscreenGestureMode.volume:
        final nextVol = _computeVerticalLevel(
          start: _startVolume,
          dy: dy,
          stageHeight: ctx.stageHeight,
          minLevel: 0.0,
        );
        _state = _state.copyWith(volumeLevel: nextVol);
        return <FullscreenGestureEffect>[ApplyVolume(nextVol)];

      case FullscreenGestureMode.brightness:
        final nextBri = _computeVerticalLevel(
          start: _startBrightness,
          dy: dy,
          stageHeight: ctx.stageHeight,
          minLevel: minBrightnessLevel,
        );
        _state = _state.copyWith(brightnessLevel: nextBri);
        return <FullscreenGestureEffect>[ApplyBrightness(nextBri)];

      case FullscreenGestureMode.speed:
        final stepOffset = (dx / speedStepWidthPt).round();
        final nextIdx =
            (_speedStartIndex + stepOffset).clamp(0, speedStops.length - 1);
        final nextRate = speedStops[nextIdx];
        final nextArmed = dy < speedLockUpwardThresholdPt;

        final rateChanged = (nextRate - _state.activeSpeedRate).abs() > 0.001;
        final armedChanged = nextArmed != _state.speedLockArmed;
        if (!rateChanged && !armedChanged) {
          return const <FullscreenGestureEffect>[];
        }

        _state = _state.copyWith(
          activeSpeedRate: nextRate,
          speedLockArmed: nextArmed,
        );
        final effects = <FullscreenGestureEffect>[];
        if (rateChanged) {
          effects.add(const TriggerHapticTick());
          effects.add(ApplyPlaybackRate(nextRate, persistent: false));
        } else if (nextArmed) {
          effects.add(const TriggerHapticTick());
        }
        return effects;

      case FullscreenGestureMode.idle:
      case FullscreenGestureMode.pending:
        return const <FullscreenGestureEffect>[];
    }
  }

  /// Handles touch pointer release.
  List<FullscreenGestureEffect> onPointerUp() {
    final mode = _state.mode;
    if (mode == FullscreenGestureMode.idle) {
      return const <FullscreenGestureEffect>[];
    }

    final effects = <FullscreenGestureEffect>[const CancelLongPressTimer()];

    switch (mode) {
      case FullscreenGestureMode.pending:
        _resetToIdle();
        return effects;

      case FullscreenGestureMode.seeking:
        final preview = _state.seekPreview;
        _resetToIdle();
        if (preview != null && preview.shouldCommit) {
          effects.add(
            CommitSeek(
              targetPositionMs: preview.targetPositionMs,
              deltaMs: preview.deltaMs,
            ),
          );
        } else {
          effects.add(const SeekCancelled());
        }
        return effects;

      case FullscreenGestureMode.volume:
      case FullscreenGestureMode.brightness:
        _resetToIdle();
        return effects;

      case FullscreenGestureMode.speed:
        final selected = _state.activeSpeedRate;
        final armed = _state.speedLockArmed;
        _activeContext = null;
        if (armed) {
          // Unified Scheme C rule: upward swipe confirms ANY stop including 1x.
          // Confirming 1x restores normal default speed and hides the whisper badge.
          final isNormal = (selected - 1.0).abs() <= 0.01;
          final committedRate = isNormal ? 1.0 : selected;
          _state = _state.copyWith(
            mode: FullscreenGestureMode.idle,
            clearSeekPreview: true,
            persistentRate: committedRate,
            activeSpeedRate: committedRate,
            isSpeedLocked: !isNormal,
            speedLockArmed: false,
            wasLockedOnSpeedEntry: false,
          );
          effects.add(ApplyPlaybackRate(committedRate, persistent: true));
        } else {
          // Direct release without upward swipe -> end temporary burst, keep prior rate.
          final priorRate = _rateBeforeLongPress;
          _state = _state.copyWith(
            mode: FullscreenGestureMode.idle,
            clearSeekPreview: true,
            activeSpeedRate: priorRate,
            speedLockArmed: false,
            wasLockedOnSpeedEntry: false,
          );
          effects.add(ApplyPlaybackRate(priorRate, persistent: false));
        }
        return effects;

      case FullscreenGestureMode.idle:
        return const <FullscreenGestureEffect>[];
    }
  }

  /// Aborts any in-flight gesture safely (background, call, episode switch, exit).
  /// Increments generation, commits zero seek, and restores prior rate if needed.
  List<FullscreenGestureEffect> cancelActiveGesture() {
    final prevMode = _state.mode;
    final nextGen = _state.generation + 1;
    _activeContext = null;

    if (prevMode == FullscreenGestureMode.idle) {
      _state = _state.copyWith(generation: nextGen);
      return const <FullscreenGestureEffect>[];
    }

    final effects = <FullscreenGestureEffect>[const CancelLongPressTimer()];
    if (prevMode == FullscreenGestureMode.speed) {
      final priorRate = _rateBeforeLongPress;
      _state = _state.copyWith(
        mode: FullscreenGestureMode.idle,
        generation: nextGen,
        clearSeekPreview: true,
        activeSpeedRate: priorRate,
        speedLockArmed: false,
        wasLockedOnSpeedEntry: false,
      );
      effects.add(ApplyPlaybackRate(priorRate, persistent: false));
    } else {
      _state = _state.copyWith(
        mode: FullscreenGestureMode.idle,
        generation: nextGen,
        clearSeekPreview: true,
        speedLockArmed: false,
        wasLockedOnSpeedEntry: false,
      );
    }
    return effects;
  }

  /// Synchronizes persistent rate changes initiated outside the gesture machine
  /// (e.g., bottom speed control panel or keyboard `[` / `]`).
  void syncExternalRate(double rate) {
    if (!rate.isFinite || rate <= 0) return;
    if (_state.mode == FullscreenGestureMode.speed) return;
    final isNormal = (rate - 1.0).abs() <= 0.01;
    _state = _state.copyWith(
      persistentRate: rate,
      activeSpeedRate: rate,
      isSpeedLocked: _state.isSpeedLocked && !isNormal,
    );
  }

  void _resetToIdle() {
    _activeContext = null;
    _state = _state.copyWith(
      mode: FullscreenGestureMode.idle,
      clearSeekPreview: true,
      speedLockArmed: false,
      wasLockedOnSpeedEntry: false,
    );
  }

  static double _computeVerticalLevel({
    required double start,
    required double dy,
    required double stageHeight,
    required double minLevel,
  }) {
    final dragSpan = math.max(120.0, stageHeight * verticalControlDragFactor);
    final delta = -dy / dragSpan;
    return (start + delta).clamp(minLevel, 1.0);
  }
}
