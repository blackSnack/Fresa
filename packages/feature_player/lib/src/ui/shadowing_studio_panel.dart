import 'dart:async';
import 'dart:math' as math;

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/player_subtitle_facades.dart';
import '../application/player_subtitle_ops.dart';

/// Compact Anti-HFP Echo Shadowing Studio featuring live PCM waveform display,
/// original vs self-recording comparison, repeat N, echo auto-pause, and silence skipping.
class ShadowingStudioPanel extends ConsumerStatefulWidget {
  const ShadowingStudioPanel({
    super.key,
    required this.cueIndex,
    required this.cueText,
    this.onToggleRecording,
    this.onPlayOriginal,
    this.onPlaySelfRecording,
    this.onResumeEcho,
    this.onClose,
  });

  final int cueIndex;
  final String cueText;
  final Future<void> Function()? onToggleRecording;
  final Future<void> Function()? onPlayOriginal;
  final Future<void> Function()? onPlaySelfRecording;
  final Future<void> Function()? onResumeEcho;
  final VoidCallback? onClose;

  @override
  ConsumerState<ShadowingStudioPanel> createState() =>
      _ShadowingStudioPanelState();
}

class _ShadowingStudioPanelState extends ConsumerState<ShadowingStudioPanel> {
  StreamSubscription<PlayerShadowViewState>? _sub;
  late PlayerShadowViewState _shadowState;

  @override
  void initState() {
    super.initState();
    final engine = ref.read(playerShadowFacadeProvider);
    _shadowState = engine.state;
    _sub = engine.stateStream.listen((next) {
      if (!mounted) return;
      setState(() => _shadowState = next);
    });
  }

  @override
  void didUpdateWidget(covariant ShadowingStudioPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cueIndex != widget.cueIndex) {
      ref.read(playerShadowFacadeProvider).selectCue(widget.cueIndex);
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  List<double> _buildReferenceEnvelope() {
    final seed = widget.cueText.codeUnits.fold<int>(17, (a, b) => (a * 31 + b) & 0x7fff);
    return List<double>.generate(32, (i) {
      final wave = 0.28 + 0.58 * math.sin((i + 1) * 0.43 + seed % 11).abs();
      return wave.clamp(0.12, 0.95);
    }, growable: false);
  }

  Future<void> _handleToggleRecord() async {
    if (widget.onToggleRecording != null) {
      await widget.onToggleRecording!();
      return;
    }
    final engine = ref.read(playerShadowFacadeProvider);
    if (_shadowState.isRecording) {
      await engine.stopRecording();
    } else {
      await engine.startRecording(cueIndex: widget.cueIndex);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final engine = ref.watch(playerShadowFacadeProvider);
    final take = _shadowState.takeForCue(widget.cueIndex);
    final route = _shadowState.routeState;
    final refBars = _buildReferenceEnvelope();
    final selfBars = _shadowState.isRecording
        ? _shadowState.liveBars
        : (take?.waveformBars ?? const <double>[]);

    final routeText = route.hasHfpWarning
        ? '注意：当前麦克风 (${route.inputDeviceName}) 可能触发蓝牙 HFP 降质'
        : (route.isHfpProtected
            ? '蓝牙防降质 · ${route.inputDeviceName}'
            : route.mode.label);

    return Card(
      key: const ValueKey<String>('shadowing_studio_panel'),
      color: tokens.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        side: tokens.subtleBorderSide,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    EchoV6Icon(
                      EchoV6IconKind.wave,
                      color: tokens.accentAcoustic,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '回声影子跟读',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    DecoratedBox(
                      key: const ValueKey<String>('shadow_route_badge'),
                      decoration: BoxDecoration(
                        color: route.hasHfpWarning
                            ? tokens.bgElevated
                            : tokens.accentPrimarySoft,
                        borderRadius: BorderRadius.circular(tokens.pillRadius),
                        border: Border.all(
                          color: route.hasHfpWarning
                              ? tokens.danger
                              : tokens.borderSubtle,
                          width: tokens.borderWidth,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            EchoV6Icon(
                              route.hasHfpWarning
                                  ? EchoV6IconKind.info
                                  : EchoV6IconKind.wave,
                              size: 15,
                              color: route.hasHfpWarning
                                  ? tokens.danger
                                  : tokens.accentPrimary,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              routeText,
                              style: TextStyle(
                                color: route.hasHfpWarning
                                    ? tokens.danger
                                    : tokens.textSecondary,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (widget.onClose != null)
                      IconButton(
                        key: const ValueKey<String>('shadow_close_btn'),
                        tooltip: '收起跟读台',
                        onPressed: widget.onClose,
                        icon: EchoV6Icon(
                          EchoV6IconKind.close,
                          size: 18,
                          color: tokens.textPrimary,
                        ),
                      ),
                  ],
                ),
              ],
            ),
            if (_shadowState.lastErrorMessage != null) ...<Widget>[
              const SizedBox(height: 6),
              Container(
                key: const ValueKey<String>('shadow_error_banner'),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: tokens.bgElevated,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: tokens.danger,
                    width: tokens.borderWidth,
                  ),
                ),
                child: Text(
                  _shadowState.lastErrorMessage!,
                  style: TextStyle(color: tokens.danger, fontSize: 12),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Container(
              height: 76,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: tokens.bgElevated,
                borderRadius: BorderRadius.circular(tokens.cardRadius),
                border: Border.all(
                  color: tokens.borderSubtle,
                  width: tokens.borderWidth,
                ),
              ),
              child: CustomPaint(
                key: const ValueKey<String>('shadow_waveform_canvas'),
                painter: _DualWaveformPainter(
                  referenceBars: refBars,
                  selfBars: selfBars,
                  referenceColor: tokens.accentPrimary,
                  selfColor: tokens.accentAcoustic,
                  idleColor: tokens.borderSubtle,
                   lineWidth: tokens.borderWidth,
                ),
                child: const SizedBox.expand(),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                OutlinedButton.icon(
                  key: const ValueKey<String>('shadow_play_original_btn'),
                  onPressed: () {
                    if (widget.onPlayOriginal != null) {
                      unawaited(widget.onPlayOriginal!());
                    } else {
                      engine.playOriginal(widget.cueIndex);
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    backgroundColor: _shadowState.comparisonTarget ==
                            ShadowComparisonTarget.originalCue
                        ? tokens.accentPrimarySoft
                        : null,
                  ),
                  icon: EchoV6Icon(
                    EchoV6IconKind.vol,
                    size: 17,
                    color: tokens.textPrimary,
                  ),
                  label: const Text('原声对比'),
                ),
                FilledButton(
                  key: const ValueKey<String>('shadow_record_btn'),
                  onPressed: () => unawaited(_handleToggleRecord()),
                  style: FilledButton.styleFrom(
                    shape: const CircleBorder(),
                    padding: const EdgeInsets.all(16),
                    backgroundColor: _shadowState.isRecording
                        ? tokens.danger
                        : tokens.accentAcoustic,
                    foregroundColor: tokens.onAccentPrimary,
                  ),
                  child: EchoV6Icon(
                    _shadowState.isRecording
                        ? EchoV6IconKind.close
                        : EchoV6IconKind.mic,
                    size: 24,
                    color: tokens.onAccentPrimary,
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('shadow_play_recording_btn'),
                  onPressed: take == null
                      ? null
                      : () {
                          if (widget.onPlaySelfRecording != null) {
                            unawaited(widget.onPlaySelfRecording!());
                          } else {
                            engine.playSelfRecording(widget.cueIndex);
                          }
                        },
                  style: OutlinedButton.styleFrom(
                    backgroundColor: _shadowState.comparisonTarget ==
                            ShadowComparisonTarget.selfRecording
                        ? tokens.accentAcousticSoft
                        : null,
                  ),
                  icon: EchoV6Icon(
                    EchoV6IconKind.play,
                    size: 17,
                    color: tokens.textPrimary,
                  ),
                  label: Text(
                    take == null
                        ? '自录回放'
                        : '自录回放 (${(take.durationMs / 1000).toStringAsFixed(1)}s)',
                  ),
                ),
                if (_shadowState.isWaitingForEcho)
                  FilledButton.tonalIcon(
                    key: const ValueKey<String>('shadow_resume_echo_btn'),
                    onPressed: () {
                      if (widget.onResumeEcho != null) {
                        unawaited(widget.onResumeEcho!());
                      } else {
                        engine.resumeAfterEcho();
                      }
                    },
                    icon: EchoV6Icon(
                      EchoV6IconKind.chev,
                      size: 17,
                      color: tokens.onAccentPrimary,
                    ),
                    label: const Text('继续下一句'),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Divider(height: tokens.borderWidth, color: tokens.borderSubtle),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  '单句连读:',
                  style: TextStyle(
                    color: tokens.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                for (final count in const <int>[1, 2, 3, 5])
                  ChoiceChip(
                    key: ValueKey<String>('shadow_repeat_$count'),
                    label: Text('${count}x'),
                    selected: _shadowState.config.repeatCount == count,
                    onSelected: (_) => engine.updateConfig(
                      _shadowState.config.copyWith(repeatCount: count),
                    ),
                  ),
                FilterChip(
                  key: const ValueKey<String>('shadow_autopause_switch'),
                  label: const Text('回声自动暂停'),
                  selected: _shadowState.config.echoAutoPause,
                  onSelected: (v) => engine.updateConfig(
                    _shadowState.config.copyWith(echoAutoPause: v),
                  ),
                ),
                FilterChip(
                  key: const ValueKey<String>('shadow_skip_silence_switch'),
                  label: const Text('跳过静音空白'),
                  selected: _shadowState.config.skipSilence,
                  onSelected: (v) => engine.updateConfig(
                    _shadowState.config.copyWith(skipSilence: v),
                  ),
                ),
                FilterChip(
                  key: const ValueKey<String>('shadow_antihfp_switch'),
                  label: const Text('蓝牙防降质'),
                  selected: _shadowState.config.antiHfpEnabled,
                  onSelected: (v) => engine.updateConfig(
                    _shadowState.config.copyWith(antiHfpEnabled: v),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DualWaveformPainter extends CustomPainter {
  const _DualWaveformPainter({
    required this.referenceBars,
    required this.selfBars,
    required this.referenceColor,
    required this.selfColor,
    required this.idleColor,
    required this.lineWidth,
  });

  final List<double> referenceBars;
  final List<double> selfBars;
  final Color referenceColor;
  final Color selfColor;
  final Color idleColor;
  final double lineWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height / 2;
    final dividerPaint = Paint()
      ..color = idleColor
      ..strokeWidth = lineWidth;
    canvas.drawLine(Offset(0, midY), Offset(size.width, midY), dividerPaint);

    _paintBars(
      canvas: canvas,
      width: size.width,
      baseY: midY - 3,
      maxBarHeight: midY - 6,
      bars: referenceBars,
      upward: true,
      color: referenceColor,
    );

    if (selfBars.isNotEmpty) {
      _paintBars(
        canvas: canvas,
        width: size.width,
        baseY: midY + 3,
        maxBarHeight: midY - 6,
        bars: selfBars,
        upward: false,
        color: selfColor,
      );
    } else {
      _paintBars(
        canvas: canvas,
        width: size.width,
        baseY: midY + 3,
        maxBarHeight: 4,
        bars: const <double>[0.25, 0.25, 0.25, 0.25, 0.25, 0.25, 0.25, 0.25],
        upward: false,
        color: idleColor,
      );
    }
  }

  void _paintBars({
    required Canvas canvas,
    required double width,
    required double baseY,
    required double maxBarHeight,
    required List<double> bars,
    required bool upward,
    required Color color,
  }) {
    if (bars.isEmpty || width <= 0 || maxBarHeight <= 0) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = (width / (bars.length * 1.6))
          .clamp(lineWidth * 2, lineWidth * 6)
          .toDouble()
      ..strokeCap = StrokeCap.round;

    final step = width / bars.length;
    for (var i = 0; i < bars.length; i++) {
      final x = step * (i + 0.5);
      final h = (bars[i].clamp(0.05, 1.0)) * maxBarHeight;
      final endY = upward ? baseY - h : baseY + h;
      canvas.drawLine(Offset(x, baseY), Offset(x, endY), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DualWaveformPainter oldDelegate) =>
      oldDelegate.referenceBars != referenceBars ||
      oldDelegate.selfBars != selfBars ||
      oldDelegate.referenceColor != referenceColor ||
      oldDelegate.selfColor != selfColor;
}
