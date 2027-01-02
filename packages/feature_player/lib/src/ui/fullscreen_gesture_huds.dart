import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:core_style/core_style.dart';
import 'package:material_ui/material_ui.dart';

import '../application/fullscreen_gesture_state_machine.dart';
import '../application/swipe_seek_calculator.dart';

/// Fixed-width zero-jitter swipe-seek feedback HUD (ADR-0011, #354).
///
/// Width is strictly locked (`280px` landscape/desktop, `252px` phone portrait)
/// and cue preview is locked to a single truncated line so subtitle changes
/// never cause horizontal or vertical jitter during a swipe.
class FullscreenSeekHud extends StatelessWidget {
  const FullscreenSeekHud({
    super.key,
    required this.preview,
    required this.isPhonePortrait,
    this.cuePreviewText,
  });

  final SwipeSeekPreview preview;
  final bool isPhonePortrait;
  final String? cuePreviewText;

  static String _fmtMs(int ms) {
    final totalSec = math.max(0, (ms / 1000.0).round());
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final isCancel = preview.isCancelled;
    final isFwd = preview.isForward;
    final width = isPhonePortrait ? 252.0 : 280.0;
    final startFrac = preview.startFraction;
    final targetFrac = preview.targetFraction;
    final spanLo = math.min(startFrac, targetFrac);
    final spanWidth = (targetFrac - startFrac).abs();
    final cueText = (!isCancel && cuePreviewText != null)
        ? cuePreviewText!.trim()
        : '';

    return IgnorePointer(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Container(
            key: const ValueKey<String>('fullscreen_seek_hud'),
            width: width,
            padding: isPhonePortrait
                ? const EdgeInsets.fromLTRB(14, 11, 14, 12)
                : const EdgeInsets.fromLTRB(18, 12, 18, 13),
            decoration: BoxDecoration(
              color: isCancel
                  ? Color.alphaBlend(
                      tokens.dangerSoft.withValues(alpha: 0.35),
                      tokens.overlayScrim.withValues(alpha: 0.88),
                    )
                  : tokens.overlayScrim.withValues(alpha: 0.86),
              borderRadius: BorderRadius.circular(tokens.cardRadius),
              border: Border.all(
                color: isCancel
                    ? tokens.danger
                    : tokens.mediaOverlayTrack.withValues(alpha: 0.7),
                width: tokens.borderWidth,
              ),
              boxShadow: tokens.cardShadows,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                SizedBox(
                  height: 26,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Icon(
                        isCancel
                            ? Icons.close_rounded
                            : (isFwd
                                ? Icons.fast_forward_rounded
                                : Icons.fast_rewind_rounded),
                        size: isCancel ? 17 : 22,
                        color: isCancel
                            ? tokens.danger
                            : (isFwd
                                ? tokens.accentPrimary
                                : tokens.accentAcoustic),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        isCancel
                            ? '松手取消'
                            : SwipeSeekCalculator.formatDeltaMs(
                                preview.deltaMs,
                              ),
                        key: const ValueKey<String>('fullscreen_seek_hud_delta'),
                        style: TextStyle(
                          color: isCancel
                              ? tokens.danger
                              : tokens.mediaOverlayForeground,
                          fontFamily:
                              isCancel ? null : tokens.monoFontFamily,
                          fontFamilyFallback: isCancel
                              ? null
                              : tokens.monoFontFamilyFallback,
                          fontSize: isCancel ? 15 : 21,
                          fontWeight: FontWeight.w700,
                          letterSpacing: isCancel ? 0 : -0.4,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final barW = constraints.maxWidth;
                    return SizedBox(
                      height: 10,
                      width: barW,
                      child: Stack(
                        alignment: Alignment.centerLeft,
                        clipBehavior: Clip.none,
                        children: <Widget>[
                          Container(
                            height: 3,
                            width: barW,
                            decoration: BoxDecoration(
                              color: tokens.mediaOverlayTrack,
                              borderRadius:
                                  BorderRadius.circular(tokens.pillRadius),
                            ),
                          ),
                          Container(
                            height: 3,
                            width: barW * startFrac,
                            decoration: BoxDecoration(
                              color: isCancel
                                  ? tokens.danger.withValues(alpha: 0.45)
                                  : tokens.accentPrimary,
                              borderRadius:
                                  BorderRadius.circular(tokens.pillRadius),
                            ),
                          ),
                          Positioned(
                            left: barW * spanLo,
                            width: math.max(0, barW * spanWidth),
                            child: Container(
                              height: 3,
                              decoration: BoxDecoration(
                                color: isCancel
                                    ? tokens.danger.withValues(alpha: 0.45)
                                    : tokens.accentAcoustic
                                        .withValues(alpha: 0.92),
                                borderRadius:
                                    BorderRadius.circular(tokens.pillRadius),
                              ),
                            ),
                          ),
                          Positioned(
                            left: (barW * startFrac - 1).clamp(0.0, barW - 2),
                            child: Container(
                              width: 2,
                              height: 9,
                              decoration: BoxDecoration(
                                color: tokens.mediaOverlayForeground
                                    .withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          if (!isCancel)
                            Positioned(
                              left:
                                  (barW * targetFrac - 4).clamp(0.0, barW - 8),
                              child: Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: tokens.mediaOverlayForeground,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 17,
                  child: Text.rich(
                    TextSpan(
                      children: <InlineSpan>[
                        if (isCancel)
                          TextSpan(
                            text: '保持 ',
                            style: TextStyle(
                              color: tokens.mediaOverlayForeground
                                  .withValues(alpha: 0.62),
                            ),
                          ),
                        TextSpan(
                          text: _fmtMs(
                            isCancel
                                ? preview.startPositionMs
                                : preview.targetPositionMs,
                          ),
                          style: TextStyle(
                            color: tokens.mediaOverlayForeground,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        TextSpan(
                          text: ' / ${_fmtMs(preview.durationMs)}',
                          style: TextStyle(
                            color: tokens.mediaOverlayForeground
                                .withValues(alpha: 0.62),
                          ),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: tokens.monoFontFamily,
                      fontFamilyFallback: tokens.monoFontFamilyFallback,
                      fontSize: 12,
                      height: 1.25,
                    ),
                  ),
                ),
                if (cueText.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    height: 16,
                    child: Text(
                      cueText,
                      key: const ValueKey<String>('fullscreen_seek_hud_cue'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: tokens.mediaOverlayForeground
                            .withValues(alpha: 0.76),
                        fontSize: 11,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact fixed-width volume / brightness gesture HUD (ADR-0013, #366).
class FullscreenMeterHud extends StatelessWidget {
  const FullscreenMeterHud({
    super.key,
    required this.isBrightness,
    required this.level,
  });

  final bool isBrightness;
  final double level;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final clamped = level.clamp(0.0, 1.0);
    final pct = (clamped * 100).round();
    final IconData iconData = isBrightness
        ? Icons.wb_sunny_rounded
        : (pct == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded);
    final fillColor =
        isBrightness ? tokens.accentAcoustic : tokens.accentPrimary;

    return IgnorePointer(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(tokens.pillRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Container(
            key: const ValueKey<String>('fullscreen_meter_hud'),
            width: 196,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: tokens.overlayScrim.withValues(alpha: 0.82),
              borderRadius: BorderRadius.circular(tokens.pillRadius),
              border: Border.all(
                color: tokens.mediaOverlayTrack.withValues(alpha: 0.7),
                width: tokens.borderWidth,
              ),
              boxShadow: tokens.cardShadows,
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  iconData,
                  size: 16,
                  color: tokens.mediaOverlayForeground,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(tokens.pillRadius),
                    child: Container(
                      height: 4,
                      color: tokens.mediaOverlayTrack,
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: clamped,
                        child: Container(
                          height: 4,
                          color: fillColor,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 36,
                  child: Text(
                    '$pct%',
                    key: const ValueKey<String>('fullscreen_meter_hud_value'),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: tokens.mediaOverlayForeground,
                      fontFamily: tokens.monoFontFamily,
                      fontFamilyFallback: tokens.monoFontFamilyFallback,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Scheme C zero-shift fixed-grid speed bar anchored at the top safe area
/// (ADR-0013, #366).
///
/// Strict geometry: `300×32px` (phone portrait `278×30px`).
/// Fixed grid: `[ 1× | 1.5× | 2× | 3× | 锁定 ]`.
/// The lock slot label is permanently `"锁定"` in every state (0px shift).
class FullscreenSchemeCSpeedBar extends StatelessWidget {
  const FullscreenSchemeCSpeedBar({
    super.key,
    required this.activeRate,
    required this.lockPhase,
    required this.isPhonePortrait,
  });

  final double activeRate;
  final SchemeCLockVisualPhase lockPhase;
  final bool isPhonePortrait;

  static String formatSpeedStop(double rate) {
    if ((rate - 1.5).abs() < 0.01) return '1.5×';
    return '${rate.round()}×';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final barWidth = isPhonePortrait ? 278.0 : 300.0;
    final barHeight = isPhonePortrait ? 30.0 : 32.0;
    final lockSlotWidth = isPhonePortrait ? 58.0 : 62.0;
    final cellFontSize = isPhonePortrait ? 11.0 : 11.5;
    final lockFontSize = isPhonePortrait ? 10.0 : 10.5;

    final Color lockBg = switch (lockPhase) {
      SchemeCLockVisualPhase.armed =>
        tokens.accentAcoustic.withValues(alpha: 0.78),
      SchemeCLockVisualPhase.locked =>
        tokens.mediaOverlayForeground.withValues(alpha: 0.18),
      SchemeCLockVisualPhase.idle => Colors.transparent,
    };
    final Color lockFg = switch (lockPhase) {
      SchemeCLockVisualPhase.armed => tokens.onAccentAcoustic,
      SchemeCLockVisualPhase.locked => tokens.mediaOverlayForeground,
      SchemeCLockVisualPhase.idle =>
        tokens.mediaOverlayForeground.withValues(alpha: 0.68),
    };
    final IconData lockIcon = lockPhase == SchemeCLockVisualPhase.idle
        ? Icons.lock_open_rounded
        : Icons.lock_rounded;

    final textShadows = <Shadow>[
      Shadow(
        color: tokens.overlayScrim.withValues(alpha: 0.55),
        blurRadius: 2,
        offset: const Offset(0, 1),
      ),
    ];

    return IgnorePointer(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(tokens.pillRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            key: const ValueKey<String>('fullscreen_scheme_c_speed_bar'),
            width: barWidth,
            height: barHeight,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: tokens.overlayScrim.withValues(alpha: 0.40),
              borderRadius: BorderRadius.circular(tokens.pillRadius),
              border: Border.all(
                color: tokens.mediaOverlayForeground.withValues(alpha: 0.16),
                width: 1,
              ),
            ),
            child: Row(
              children: <Widget>[
                for (final stop in FullscreenGestureStateMachine.speedStops)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 110),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: (activeRate - stop).abs() < 0.01
                              ? tokens.accentPrimary.withValues(alpha: 0.78)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(tokens.pillRadius),
                        ),
                        child: Text(
                          formatSpeedStop(stop),
                          style: TextStyle(
                            color: (activeRate - stop).abs() < 0.01
                                ? tokens.onAccentPrimary
                                : tokens.mediaOverlayForeground
                                    .withValues(alpha: 0.68),
                            fontFamily: tokens.monoFontFamily,
                            fontFamilyFallback: tokens.monoFontFamilyFallback,
                            fontSize: cellFontSize,
                            fontWeight: FontWeight.w700,
                            shadows: textShadows,
                          ),
                        ),
                      ),
                    ),
                  ),
                Container(
                  width: 1,
                  height: 14,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  color: tokens.mediaOverlayForeground.withValues(alpha: 0.18),
                ),
                AnimatedContainer(
                  key: const ValueKey<String>('fullscreen_scheme_c_lock_slot'),
                  duration: const Duration(milliseconds: 110),
                  width: lockSlotWidth,
                  height: double.infinity,
                  decoration: BoxDecoration(
                    color: lockBg,
                    borderRadius: BorderRadius.circular(tokens.pillRadius),
                  ),
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Icon(lockIcon, size: 11, color: lockFg),
                      const SizedBox(width: 3),
                      Text(
                        '锁定',
                        style: TextStyle(
                          color: lockFg,
                          fontSize: lockFontSize,
                          fontWeight: FontWeight.w600,
                          shadows: textShadows,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ultra-faint passive locked speed whisper indicator (ADR-0013, #366).
///
/// Shown ONLY when locked at a non-1x rate while top chrome and Scheme C speed
/// bar are hidden. Strictly non-clickable (`IgnorePointer`).
class FullscreenSpeedWhisperBadge extends StatelessWidget {
  const FullscreenSpeedWhisperBadge({
    super.key,
    required this.rate,
  });

  final double rate;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return IgnorePointer(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(tokens.pillRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
          child: Container(
            key: const ValueKey<String>('fullscreen_speed_whisper_badge'),
            height: 22,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: tokens.mediaOverlayForeground.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(tokens.pillRadius),
              border: Border.all(
                color: tokens.mediaOverlayForeground.withValues(alpha: 0.16),
                width: 0.5,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.lock_rounded,
                  size: 10,
                  color: tokens.mediaOverlayForeground.withValues(alpha: 0.62),
                ),
                const SizedBox(width: 4),
                Text(
                  FullscreenSchemeCSpeedBar.formatSpeedStop(rate),
                  style: TextStyle(
                    color:
                        tokens.mediaOverlayForeground.withValues(alpha: 0.62),
                    fontFamily: tokens.monoFontFamily,
                    fontFamilyFallback: tokens.monoFontFamilyFallback,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    shadows: <Shadow>[
                      Shadow(
                        color: tokens.overlayScrim.withValues(alpha: 0.58),
                        blurRadius: 3,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
