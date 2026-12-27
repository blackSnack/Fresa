import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/cue_audio_playback.dart';
import '../application/player_subtitle_facades.dart';
import '../application/player_subtitle_ops.dart';
import 'echo_audio_wave_widgets.dart';

/// Streamlined shadowing control panel reusing the main player's circular
/// record button and 3-bar [EchoLiveWaveBars] (#272).
///
/// Advanced knobs (repeat count, echo auto-pause, skip silence, Bluetooth
/// anti-HFP protection) live exclusively in Settings -> 跟读体验 so the active
/// study sheet stays focused on the core loop: 原声对比 / 录音 / 自录回放.
class ShadowingStudioPanel extends ConsumerStatefulWidget {
  const ShadowingStudioPanel({
    super.key,
    required this.cueIndex,
    required this.cueText,
    this.originalAudioState,
    this.onToggleRecording,
    this.onPlayOriginal,
    this.onPlaySelfRecording,
    this.onResumeEcho,
    this.onClose,
  });

  final int cueIndex;
  final String cueText;

  /// Real playback state for the isolated current-cue original audio (#270).
  /// When provided, `原声对比` reflects live loading/playing/paused/completed/error
  /// states without starting or moving the main player.
  final CueAudioPlaybackState? originalAudioState;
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

  Future<void> _handlePlayOriginal() async {
    if (widget.onPlayOriginal != null) {
      await widget.onPlayOriginal!();
      return;
    }
    ref.read(playerShadowFacadeProvider).playOriginal(widget.cueIndex);
  }

  Future<void> _handlePlaySelfRecording() async {
    if (widget.onPlaySelfRecording != null) {
      await widget.onPlaySelfRecording!();
      return;
    }
    ref.read(playerShadowFacadeProvider).playSelfRecording(widget.cueIndex);
  }

  String _statusLabel({
    required bool isRecording,
    required bool isOriginalPlaying,
    required bool isOriginalLoading,
    required bool isOriginalPaused,
    required bool isSelfPlaying,
    required bool hasTake,
  }) {
    if (isRecording) return '录音中，点击按钮停止';
    if (isOriginalLoading) return '正在加载当前句原声…';
    if (isOriginalPlaying) return '正在播放原声，点击暂停';
    if (isSelfPlaying) return '正在回放你的录音';
    if (isOriginalPaused) return '原声已暂停，点击继续播放';
    if (hasTake) return '已录好，可点右侧回放对比';
    return '点击麦克风开始跟读';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final engine = ref.watch(playerShadowFacadeProvider);
    final take = _shadowState.takeForCue(widget.cueIndex);
    final isRecording = _shadowState.isRecording;
    final isComparingSelf =
        _shadowState.comparisonTarget == ShadowComparisonTarget.selfRecording;
    final isComparingOriginalLegacy =
        _shadowState.comparisonTarget == ShadowComparisonTarget.originalCue;

    final originalState = widget.originalAudioState;
    final isOriginalLoading = originalState?.isLoading ?? false;
    final isOriginalPlaying =
        (originalState?.isPlaying ?? false) || isComparingOriginalLegacy;
    final isOriginalPaused = originalState?.isPaused ?? false;
    final originalError = originalState?.hasError == true
        ? originalState?.errorMessage
        : null;

    final errorMessage = _shadowState.lastErrorMessage ?? originalError;
    final waveBars = isComparingSelf
        ? (take?.waveformBars ?? const <double>[])
        : (isRecording ? _shadowState.liveBars : const <double>[]);
    final micShowsWave = isRecording || isComparingSelf;
    final micBackground = isRecording
        ? tokens.danger
        : (isComparingSelf ? tokens.danger : tokens.accentPrimary);

    final statusText = _statusLabel(
      isRecording: isRecording,
      isOriginalPlaying: isOriginalPlaying,
      isOriginalLoading: isOriginalLoading,
      isOriginalPaused: isOriginalPaused,
      isSelfPlaying: isComparingSelf,
      hasTake: take != null,
    );

    final pillStyle = OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      minimumSize: const Size(0, 40),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.pillRadius),
      ),
      side: tokens.subtleBorderSide,
      foregroundColor: tokens.textPrimary,
      textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
    );

    return Padding(
      key: const ValueKey<String>('shadowing_studio_panel'),
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (errorMessage != null && errorMessage.isNotEmpty) ...<Widget>[
            Container(
              key: const ValueKey<String>('shadow_error_banner'),
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: tokens.bgElevated,
                borderRadius: BorderRadius.circular(tokens.controlRadius),
                border: Border.all(
                  color: tokens.danger,
                  width: tokens.borderWidth,
                ),
              ),
              child: Text(
                errorMessage,
                style: TextStyle(color: tokens.danger, fontSize: 12, height: 1.35),
              ),
            ),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Flexible(
                child: Semantics(
                  button: true,
                  label: isOriginalPlaying
                      ? '暂停原声对比'
                      : (isOriginalPaused ? '继续原声对比' : '原声对比'),
                  child: OutlinedButton(
                    key: const ValueKey<String>('shadow_play_original_btn'),
                    onPressed: () => unawaited(_handlePlayOriginal()),
                    style: pillStyle.copyWith(
                      backgroundColor: WidgetStatePropertyAll<Color?>(
                        isOriginalPlaying ? tokens.accentPrimarySoft : tokens.bgSurface,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (isOriginalLoading)
                          SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                tokens.accentPrimary,
                              ),
                            ),
                          )
                        else if (isOriginalPlaying)
                          EchoLiveWaveBars(
                            key: const ValueKey<String>(
                              'shadow_original_waveform',
                            ),
                            color: tokens.accentPrimary,
                            isPlaybackPulse: true,
                            barWidth: 2.5,
                            barSpacing: 2.5,
                            minSideHeight: 5,
                            minCenterHeight: 7,
                            maxSideHeight: 12,
                            maxCenterHeight: 15,
                          )
                        else
                          EchoV6Icon(
                            EchoV6IconKind.vol,
                            size: 16,
                            color: tokens.textPrimary,
                          ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            isOriginalPlaying ? '暂停原声' : '原声对比',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Semantics(
                button: true,
                label: isRecording
                    ? '停止跟读录音'
                    : (isComparingSelf ? '停止自录回放' : '开始跟读录音'),
                child: Material(
                  color: micBackground,
                  shape: const CircleBorder(),
                  elevation: 0,
                  child: InkWell(
                    key: const ValueKey<String>('shadow_record_btn'),
                    customBorder: const CircleBorder(),
                    onTap: () => unawaited(_handleToggleRecord()),
                    child: SizedBox.square(
                      dimension: 56,
                      child: Center(
                        child: micShowsWave
                            ? EchoLiveWaveBars(
                                key: const ValueKey<String>(
                                  'shadow_recording_waveform',
                                ),
                                color: tokens.onAccentPrimary,
                                bars: waveBars,
                                isPlaybackPulse: isComparingSelf,
                                barWidth: 3.5,
                                barSpacing: 4.0,
                                minSideHeight: 6.0,
                                minCenterHeight: 8.0,
                                maxSideHeight: 18.0,
                                maxCenterHeight: 23.0,
                              )
                            : EchoV6Icon(
                                EchoV6IconKind.mic,
                                size: 22,
                                color: tokens.onAccentPrimary,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Flexible(
                child: Semantics(
                  button: true,
                  enabled: take != null,
                  label: take == null ? '暂无自录回放' : '播放自录回放',
                  child: OutlinedButton(
                    key: const ValueKey<String>('shadow_play_recording_btn'),
                    onPressed: take == null
                        ? null
                        : () => unawaited(_handlePlaySelfRecording()),
                    style: pillStyle.copyWith(
                      backgroundColor: WidgetStatePropertyAll<Color?>(
                        isComparingSelf
                            ? tokens.accentAcousticSoft
                            : tokens.bgSurface,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (isComparingSelf)
                          EchoLiveWaveBars(
                            key: const ValueKey<String>(
                              'shadow_self_waveform',
                            ),
                            color: tokens.accentAcoustic,
                            bars: take?.waveformBars ?? const <double>[],
                            isPlaybackPulse: true,
                            barWidth: 2.5,
                            barSpacing: 2.5,
                            minSideHeight: 5,
                            minCenterHeight: 7,
                            maxSideHeight: 12,
                            maxCenterHeight: 15,
                          )
                        else
                          EchoV6Icon(
                            EchoV6IconKind.play,
                            size: 15,
                            color: take == null
                                ? tokens.textSecondary
                                : tokens.textPrimary,
                          ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            take == null
                                ? '自录回放'
                                : '回放 ${(take.durationMs / 1000).toStringAsFixed(1)}s',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            statusText,
            key: const ValueKey<String>('shadow_status_caption'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: tokens.textSecondary,
              fontSize: 11.5,
              height: 1.3,
            ),
          ),
          if (_shadowState.isWaitingForEcho) ...<Widget>[
            const SizedBox(height: 14),
            Center(
              child: FilledButton.tonalIcon(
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
                  size: 16,
                  color: tokens.onAccentPrimary,
                ),
                label: const Text('继续下一句'),
              ),
            ),
          ],
          if (widget.onClose != null) ...<Widget>[
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                key: const ValueKey<String>('shadow_close_btn'),
                onPressed: widget.onClose,
                child: const Text('收起'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
