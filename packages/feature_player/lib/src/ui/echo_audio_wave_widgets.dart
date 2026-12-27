import 'dart:async';
import 'dart:math' as math;

import 'package:core_style/core_style.dart';
import 'package:material_ui/material_ui.dart';

import '../application/cue_audio_playback.dart';

/// Shared 3-bar rounded vertical waveform indicator reused across:
/// - Main player shadow recording button (`IntensivePlayerView`)
/// - Fullscreen player shadow recording button (`FullscreenPlayerOverlay`)
/// - Sentence Study cue original playback button (`SentenceStudySheet`)
/// - Streamlined shadowing studio panel (`ShadowingStudioPanel`)
///
/// Rests as compact capsules (`[6, 8, 6]`) when quiet and animates ONLY while
/// [isPlaybackPulse] is true or live PCM [bars] are actively streaming.
class EchoLiveWaveBars extends StatefulWidget {
  const EchoLiveWaveBars({
    super.key,
    required this.color,
    this.bars = const <double>[],
    this.isPlaybackPulse = false,
    this.barWidth = 3.5,
    this.barSpacing = 4.0,
    this.minSideHeight = 6.0,
    this.minCenterHeight = 8.0,
    this.maxSideHeight = 18.0,
    this.maxCenterHeight = 23.0,
  });

  final Color color;
  final List<double> bars;
  final bool isPlaybackPulse;
  final double barWidth;
  final double barSpacing;
  final double minSideHeight;
  final double minCenterHeight;
  final double maxSideHeight;
  final double maxCenterHeight;

  @override
  State<EchoLiveWaveBars> createState() => _EchoLiveWaveBarsState();
}

class _EchoLiveWaveBarsState extends State<EchoLiveWaveBars> {
  Timer? _pulseTimer;
  int _phase = 0;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant EchoLiveWaveBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaybackPulse != widget.isPlaybackPulse) {
      _syncTimer();
    }
  }

  void _syncTimer() {
    _pulseTimer?.cancel();
    _pulseTimer = null;
    if (widget.isPlaybackPulse) {
      _pulseTimer = Timer.periodic(const Duration(milliseconds: 95), (_) {
        if (!mounted) return;
        setState(() => _phase++);
      });
    } else {
      _phase = 0;
    }
  }

  @override
  void dispose() {
    _pulseTimer?.cancel();
    super.dispose();
  }

  static const double _speechNoiseGate = 0.035;

  double _boost(double raw) {
    final clamped = raw.clamp(0.0, 1.0).toDouble();
    if (clamped <= _speechNoiseGate) return 0.0;
    final gated = ((clamped - _speechNoiseGate) / (1.0 - _speechNoiseGate))
        .clamp(0.0, 1.0);
    return math.pow(gated, 0.65).toDouble();
  }

  List<double> _computeHeights() {
    final minSide = widget.minSideHeight;
    final minCenter = widget.minCenterHeight;
    final maxSide = widget.maxSideHeight;
    final maxCenter = widget.maxCenterHeight;
    final sideRange = math.max(0.0, maxSide - minSide);
    final centerRange = math.max(0.0, maxCenter - minCenter);

    if (widget.isPlaybackPulse) {
      // Real recorded envelope bars drive amplitude during self-recording replay.
      if (widget.bars.isNotEmpty) {
        final len = widget.bars.length;
        final i0 = _phase % len;
        final i1 = (_phase + 1) % len;
        final i2 = (_phase + 2) % len;
        final b0 = _boost(widget.bars[i0]);
        final b1 = _boost(widget.bars[i1]);
        final b2 = _boost(widget.bars[i2]);
        final peak = math.max(b0, math.max(b1, b2));
        if (peak <= 0.0) {
          return <double>[minSide, minCenter, minSide];
        }
        return <double>[
          (minSide + (0.65 * b0 + 0.35 * peak) * sideRange)
              .clamp(minSide, maxSide),
          (minCenter + peak * centerRange).clamp(minCenter, maxCenter),
          (minSide + (0.65 * b2 + 0.35 * peak) * sideRange)
              .clamp(minSide, maxSide),
        ];
      }
      // Gentle playback activity rhythm shown strictly while real audio plays.
      final env = 0.32 + 0.45 * (0.5 + 0.5 * math.sin(_phase * 0.72));
      final leftWave = 0.78 + 0.22 * math.sin(_phase * 1.15);
      final rightWave = 0.78 + 0.22 * math.cos(_phase * 1.05 + 0.8);
      return <double>[
        (minSide + env * sideRange * 0.78 * leftWave).clamp(minSide, maxSide),
        (minCenter + env * centerRange * 0.86).clamp(minCenter, maxCenter),
        (minSide + env * sideRange * 0.78 * rightWave).clamp(minSide, maxSide),
      ];
    }

    if (widget.bars.isEmpty) {
      return <double>[minSide, minCenter, minSide];
    }
    final n = widget.bars.length;
    final b0 = _boost(n >= 3 ? widget.bars[n - 3] : widget.bars[n - 1]);
    final b1 = _boost(n >= 2 ? widget.bars[n - 2] : widget.bars[n - 1]);
    final b2 = _boost(widget.bars[n - 1]);
    final peak = math.max(b0, math.max(b1, b2));
    if (peak <= 0.0) {
      return <double>[minSide, minCenter, minSide];
    }
    return <double>[
      (minSide + (0.65 * b0 + 0.35 * peak) * sideRange).clamp(minSide, maxSide),
      (minCenter + peak * centerRange).clamp(minCenter, maxCenter),
      (minSide + (0.65 * b2 + 0.35 * peak) * sideRange).clamp(minSide, maxSide),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final heights = _computeHeights();
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: List<Widget>.generate(3, (index) {
        return AnimatedContainer(
          duration: const Duration(milliseconds: 85),
          curve: Curves.easeOutCubic,
          width: widget.barWidth,
          height: heights[index],
          margin: EdgeInsets.only(right: index == 2 ? 0 : widget.barSpacing),
          decoration: BoxDecoration(
            color: widget.color,
            borderRadius: BorderRadius.circular(999),
          ),
        );
      }),
    );
  }
}

/// Shared circular cue-playback button backed by real [CueAudioPlaybackStatus]
/// and [EchoLiveWaveBars] with consistent idle/loading/playing/paused/completed/error
/// states, accessibility semantics, and zero layout shift.
class EchoCuePlayButton extends StatelessWidget {
  const EchoCuePlayButton({
    super.key,
    required this.status,
    required this.onPressed,
    this.size = 36,
    this.bars = const <double>[],
    this.waveKey,
    this.errorTooltip,
  });

  final CueAudioPlaybackStatus status;
  final VoidCallback? onPressed;
  final double size;
  final List<double> bars;
  final Key? waveKey;
  final String? errorTooltip;

  String get _semanticLabel => switch (status) {
        CueAudioPlaybackStatus.idle => '播放当前句原声',
        CueAudioPlaybackStatus.loading => '正在加载当前句原声',
        CueAudioPlaybackStatus.playing => '暂停当前句原声',
        CueAudioPlaybackStatus.paused => '继续播放当前句原声',
        CueAudioPlaybackStatus.completed => '重播当前句原声',
        CueAudioPlaybackStatus.error => errorTooltip ?? '重试播放当前句原声',
      };

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final isError = status == CueAudioPlaybackStatus.error;
    final isPlaying = status == CueAudioPlaybackStatus.playing;
    final isLoading = status == CueAudioPlaybackStatus.loading;
    final background = isError ? tokens.danger : tokens.accentPrimary;
    final foreground = tokens.onAccentPrimary;

    final Widget icon;
    if (isLoading) {
      icon = SizedBox.square(
        dimension: 15,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          valueColor: AlwaysStoppedAnimation<Color>(foreground),
        ),
      );
    } else if (isPlaying) {
      icon = EchoLiveWaveBars(
        key: waveKey,
        color: foreground,
        bars: bars,
        isPlaybackPulse: true,
        barWidth: 2.5,
        barSpacing: 3.0,
        minSideHeight: 5.0,
        minCenterHeight: 7.0,
        maxSideHeight: 13.0,
        maxCenterHeight: 17.0,
      );
    } else if (isError) {
      icon = EchoV6Icon(
        EchoV6IconKind.info,
        size: 16,
        color: foreground,
      );
    } else {
      icon = EchoV6Icon(
        EchoV6IconKind.play,
        size: 15,
        color: foreground,
      );
    }

    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: _semanticLabel,
      child: Tooltip(
        message: _semanticLabel,
        child: Material(
          color: background,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onPressed,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: size,
              child: Center(child: icon),
            ),
          ),
        ),
      ),
    );
  }
}
