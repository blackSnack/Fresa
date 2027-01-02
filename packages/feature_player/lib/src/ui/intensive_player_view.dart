import 'dart:async';
import 'dart:math' as math;

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/blind_gloss_view_model.dart';
import '../application/player_models.dart';
import '../application/player_providers.dart';
import '../application/player_subtitle_facades.dart';
import '../application/player_subtitle_ops.dart';
import 'anchored_word_popover.dart';
import 'blind_gloss_hint.dart';
import 'echo_audio_wave_widgets.dart';
import 'fullscreen_player_overlay.dart';
import 'magnetic_clipper_panel.dart';
import 'player_episode_selector.dart';
import 'sentence_study_sheet.dart';
import 'skip_intro_outro_dialog.dart';
import 'track_manager_shell.dart';
import 'video_surface_builder.dart';

class _TogglePlayIntent extends Intent {
  const _TogglePlayIntent();
}

class _PrevCueIntent extends Intent {
  const _PrevCueIntent();
}

class _NextCueIntent extends Intent {
  const _NextCueIntent();
}

class _ToggleLoopIntent extends Intent {
  const _ToggleLoopIntent();
}

class _ToggleBlindIntent extends Intent {
  const _ToggleBlindIntent();
}

class _ToggleShadowingIntent extends Intent {
  const _ToggleShadowingIntent();
}

String _fmtDur(Duration duration) {
  final total = duration.inSeconds;
  final mins = (total ~/ 60).toString().padLeft(2, '0');
  final secs = (total % 60).toString().padLeft(2, '0');
  return '$mins:$secs';
}

/// Collapse-free V6 intensive listening player shell.
class IntensivePlayerView extends ConsumerStatefulWidget {
  const IntensivePlayerView({
    super.key,
    required this.request,
    required this.onBack,
    this.onOpenTrackManager,
    this.onTrackUpdated,
    this.onRetryPlayback,
    this.onTapWord,
    this.customWordLookupBuilder,
    this.onAdvanceToNextEpisode,
    this.onSelectEpisode,
  });

  final PlayerLaunchRequest request;
  final VoidCallback onBack;
  final VoidCallback? onOpenTrackManager;
  final ValueChanged<AlignedSubtitleTrack>? onTrackUpdated;
  final VoidCallback? onRetryPlayback;
  final ValueChanged<String>? onTapWord;
  final Widget Function(
    BuildContext context,
    String? selectedWord,
    PlayerCueItem? cue,
  )? customWordLookupBuilder;
  final VoidCallback? onAdvanceToNextEpisode;
  final ValueChanged<String>? onSelectEpisode;

  @override
  ConsumerState<IntensivePlayerView> createState() =>
      _IntensivePlayerViewState();
}

class _IntensivePlayerViewState extends ConsumerState<IntensivePlayerView> {
  final FocusNode _shortcutFocusNode = FocusNode(debugLabel: 'player_focus');
  final GlobalKey _clipperHostKey = GlobalKey(debugLabel: 'clipper_panel_host');
  final Set<ValueNotifier<PlayerLaunchRequest>> _modalRequestNotifiers =
      <ValueNotifier<PlayerLaunchRequest>>{};
  late _ClipperPanelHost _clipperPanelHost;
  int _snapshotLoadGeneration = 0;

  @override
  void initState() {
    super.initState();
    // Keep the clipper subtree identity stable while playback ticks update the
    // surrounding player or keyboard/viewport resizes switch layout branches
    // (e.g., _PhonePortraitLayout pinning vs SingleChildScrollView, #131).
    _clipperPanelHost = _ClipperPanelHost(
      key: _clipperHostKey,
      request: widget.request,
    );
  }

  @override
  void didUpdateWidget(covariant IntensivePlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.request != widget.request) {
      _clipperPanelHost = _ClipperPanelHost(
        key: _clipperHostKey,
        request: widget.request,
      );
      // Invalidate any in-flight subtitle snapshot reload started against the
      // previous request/controller (including same-media SMB proxy rebinds
      // where the old autoDispose controller is disposed while this view stays
      // mounted under its stable key).
      _snapshotLoadGeneration++;
      if (_modalRequestNotifiers.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final latest = widget.request;
          for (final notifier
              in List<ValueNotifier<PlayerLaunchRequest>>.of(
                _modalRequestNotifiers,
              )) {
            notifier.value = latest;
          }
        });
      }
    }
  }

  IntensivePlayerController? _liveControllerForMedia(String mediaId) {
    if (!mounted || widget.request.mediaId != mediaId) return null;
    final liveController = ref.read(
      intensivePlayerControllerProvider(widget.request).notifier,
    );
    return liveController.mounted ? liveController : null;
  }
  @override
  void dispose() {
    _shortcutFocusNode.dispose();
    super.dispose();
  }

  void _showSnack(
    String message, {
    EchoToastTone tone = EchoToastTone.warning,
  }) {
    if (!mounted) return;
    showEchoToast(context, message, tone: tone);
  }

  Future<void> _openSentenceStudy(PlayerUiState uiState) async {
    final cue = uiState.activeCue;
    if (cue == null) return;
    final originMediaId = uiState.launchRequest.mediaId;
    final activeRevision = ref.read(
      playerSubtitleRevisionProvider(uiState.launchRequest),
    );
    final originLibraryId = ref.read(playerActiveLibraryIdProvider);
    await showEchoModal<void>(
      context: context,
      maxWidth: 480,
      maxHeightFactor: 0.88,
      builder: (_) => SentenceStudySheet(
        cue: cue,
        mediaId: originMediaId,
        languageCode: originLibraryId.value,
        libraryId: originLibraryId,
        sourceScheme: uiState.launchRequest.sourceScheme,
        sourceUri: uiState.launchRequest.sourceUri,
        httpHeaders: uiState.launchRequest.httpHeaders,
        audioTrackConfig: ref.read(playerActiveAudioTrackConfigProvider),
        isPrimaryLanguageMismatch:
            uiState.launchRequest.isPrimaryLanguageMismatch,
        subtitleRevision: activeRevision,
        onToggleShadowRecording: () async {
          final live = _liveControllerForMedia(originMediaId);
          if (live == null) return;
          await live.toggleShadowRecording();
        },
        onPlaySelfRecording: () async {
          final live = _liveControllerForMedia(originMediaId);
          if (live == null) return;
          await live.playSelfRecordingForShadowComparison();
        },
        onResumeEcho: () async {
          final live = _liveControllerForMedia(originMediaId);
          if (live == null) return;
          await live.resumeAfterEchoPause();
        },
      ),
    );
  }

  static String _formatSlotLabel({
    required String prefix,
    required String emptyLabel,
    required String? bindingId,
    required String? languageCode,
  }) {
    if (bindingId == null || bindingId.trim().isEmpty) {
      return emptyLabel;
    }
    final trimmed = languageCode?.trim() ?? '';
    final normalized = trimmed.toLowerCase();
    if (normalized.isEmpty || normalized == 'und' || normalized == 'unknown') {
      return '$prefix · 未知语种';
    }
    return '$prefix · $trimmed';
  }

  Future<void> _applyAlignedTrack(
    AlignedSubtitleTrack aligned,
  ) async {
    if (!mounted || widget.request.mediaId != aligned.mediaId) return;
    final gen = ++_snapshotLoadGeneration;
    final snapshotPort = ref.read(playerSubtitleSnapshotPortProvider);
    final libraryId = ref.read(playerActiveLibraryIdProvider);
    final cefrLevel = ref.read(activeCefrLevelProvider).label;

    if (snapshotPort != null) {
      final snapRes = await snapshotPort.loadEffectiveSnapshot(
        libraryId,
        aligned.mediaId,
        cefrLevel: cefrLevel,
      );
      if (!mounted || gen != _snapshotLoadGeneration) return;
      if (snapRes.isErr) {
        _showSnack(snapRes.errorOrNull!.message, tone: EchoToastTone.error);
        return;
      }
      final liveController = _liveControllerForMedia(aligned.mediaId);
      if (liveController == null) return;
      final latestRequest = ref
          .read(intensivePlayerControllerProvider(widget.request))
          .launchRequest;
      final snap = snapRes.valueOrNull!;
      liveController.updateCues(
        PlayerLaunchRequest(
          mediaId: latestRequest.mediaId,
          title: latestRequest.title,
          sourceScheme: latestRequest.sourceScheme,
          sourceUri: latestRequest.sourceUri,
          initialPositionMs: latestRequest.initialPositionMs,
          primaryLanguageCode: snap.primaryLanguageCode,
          primaryTrackBindingId: snap.primaryBindingId,
          effectiveSubtitleDigest: computePlayerEffectiveSubtitleDigest(snap),
          primarySlotLabel: snap.primarySlotLabel,
          secondarySlotLabel: snap.secondarySlotLabel,
          secondaryOffsetMs: snap.secondaryOffsetMs,
          primaryLanguageMatchStatus: snap.primaryLanguageMatchStatus,
          httpHeaders: latestRequest.httpHeaders,
          containerId: latestRequest.containerId,
          skipIntroMs: latestRequest.skipIntroMs,
          skipOutroMs: latestRequest.skipOutroMs,
          nextEpisodeId: latestRequest.nextEpisodeId,
          autoAdvanceFromPreviousOutro:
              latestRequest.autoAdvanceFromPreviousOutro,
          seriesTitle: latestRequest.seriesTitle,
          seriesEpisodes: latestRequest.seriesEpisodes,
          cues: snap.cues
              .map(
                (c) => PlayerCueItem(
                  index: c.index,
                  startMs: c.startMs,
                  endMs: c.endMs,
                  text: c.text,
                  translation: c.translation,
                ),
              )
              .toList(growable: false),
        ),
      );
      widget.onTrackUpdated?.call(aligned);
      return;
    }

    final liveController = _liveControllerForMedia(aligned.mediaId);
    if (liveController == null) return;
    final latestRequest = ref
        .read(intensivePlayerControllerProvider(widget.request))
        .launchRequest;
    final res = segmentAndMatchAlignedTrack(
      aligned: aligned,
      libraryId: libraryId,
      cefrLevel: cefrLevel,
    );
    liveController.updateCues(
      PlayerLaunchRequest(
        mediaId: latestRequest.mediaId,
        title: latestRequest.title,
        sourceScheme: latestRequest.sourceScheme,
        sourceUri: latestRequest.sourceUri,
        initialPositionMs: latestRequest.initialPositionMs,
        primaryLanguageCode: aligned.primaryLanguageCode,
        primarySlotLabel: _formatSlotLabel(
          prefix: '主字幕',
          emptyLabel: '未绑定主字幕',
          bindingId: aligned.primaryBindingId,
          languageCode: aligned.primaryLanguageCode,
        ),
        secondarySlotLabel: _formatSlotLabel(
          prefix: '副字幕',
          emptyLabel: '未绑定副字幕',
          bindingId: aligned.secondaryBindingId,
          languageCode: aligned.secondaryLanguageCode,
        ),
        secondaryOffsetMs: aligned.secondaryOffsetMs,
        primaryLanguageMatchStatus: res.matchStatus,
        httpHeaders: latestRequest.httpHeaders,
        containerId: latestRequest.containerId,
        skipIntroMs: latestRequest.skipIntroMs,
        skipOutroMs: latestRequest.skipOutroMs,
        nextEpisodeId: latestRequest.nextEpisodeId,
        autoAdvanceFromPreviousOutro: latestRequest.autoAdvanceFromPreviousOutro,
        seriesTitle: latestRequest.seriesTitle,
        seriesEpisodes: latestRequest.seriesEpisodes,
        cues: res.cues,
      ),
    );
    widget.onTrackUpdated?.call(aligned);
  }

  Future<void> _openDefaultTrackManager(
    IntensivePlayerController controller,
    PlayerLaunchRequest currentRequest,
  ) async {
    final repo = ref.read(playerSubtitleTrackFacadeProvider);
    if (repo == null) {
      _showSnack('当前环境未挂载字幕仓库');
      return;
    }
    final picker = ref.read(localSubtitlePickerProvider);
    final externalTrackNotifier =
        ref.read(playerExternalTrackUpdateProvider.notifier);
    final hostOnTrackUpdated = widget.onTrackUpdated;

    final modalRequestNotifier =
        ValueNotifier<PlayerLaunchRequest>(currentRequest);
    _modalRequestNotifiers.add(modalRequestNotifier);
    try {
      await showEchoModal<void>(
        context: context,
        maxWidth: 480,
        maxHeightFactor: 0.90,
        builder: (_) => ValueListenableBuilder<PlayerLaunchRequest>(
          valueListenable: modalRequestNotifier,
          builder: (_, activeReq, __) {
            final sameMedia = activeReq.mediaId == currentRequest.mediaId;
            final effectiveReq = sameMedia ? activeReq : currentRequest;
            final liveController =
                _liveControllerForMedia(currentRequest.mediaId);
            return UnifiedTrackManagerHost(
              mediaId: currentRequest.mediaId,
              title: effectiveReq.title,
              sourceScheme: effectiveReq.sourceScheme,
              sourceUri: effectiveReq.sourceUri,
              httpHeaders: effectiveReq.httpHeaders,
              repository: repo,
              pickLocalSubtitle: picker,
              audioController: liveController?.audioTrackController ??
                  controller.audioTrackController,
              isSeriesEpisode: effectiveReq.isSeriesEpisode,
              onTrackUpdated: (aligned) {
                if (mounted) {
                  if (widget.request.mediaId == aligned.mediaId) {
                    unawaited(_applyAlignedTrack(aligned));
                  } else {
                    // Active media changed while this modal stayed open: avoid
                    // clobbering the new media's cues, but still notify host.
                    hostOnTrackUpdated?.call(aligned);
                  }
                } else {
                  // Player view remounted (e.g., SMB loopback proxy rebind)
                  // while this modal remained open: forward to live player.
                  if (externalTrackNotifier.mounted) {
                    final nextSeq = (externalTrackNotifier.state?.seq ?? 0) + 1;
                    externalTrackNotifier.state = (
                      mediaId: aligned.mediaId,
                      track: aligned,
                      seq: nextSeq,
                    );
                  }
                  hostOnTrackUpdated?.call(aligned);
                }
              },
            );
          },
        ),
      );
    } finally {
      _modalRequestNotifiers.remove(modalRequestNotifier);
      modalRequestNotifier.dispose();
    }
  }

  Future<void> _openSkipIntroOutroDialog(
    PlayerUiState uiState,
  ) async {
    final originMediaId = uiState.launchRequest.mediaId;
    await showSkipIntroOutroDialog(
      context: context,
      initialConfig: uiState.skipConfig,
      currentPositionMs: uiState.playback.position.inMilliseconds,
      totalDurationMs: uiState.playback.duration.inMilliseconds,
      readCurrentPositionMs: () => ref
          .read(intensivePlayerControllerProvider(widget.request))
          .playback
          .position
          .inMilliseconds,
      readTotalDurationMs: () => ref
          .read(intensivePlayerControllerProvider(widget.request))
          .playback
          .duration
          .inMilliseconds,
      isSeriesEpisode: uiState.launchRequest.isSeriesEpisode,
      onSaveCurrentEpisode: (cfg) {
        final live = _liveControllerForMedia(originMediaId);
        if (live == null) return;
        unawaited(
          live.updateSkipConfig(cfg).then((res) {
            final err = res.errorOrNull;
            if (err != null && mounted) {
              showEchoToast(context, err.message, isError: true);
            }
          }),
        );
      },
      onApplyToSeries: uiState.launchRequest.isSeriesEpisode
          ? (cfg) {
              final live = _liveControllerForMedia(originMediaId);
              if (live == null) {
                return Future<Result<int, EchoError>>.value(
                  const Err<int, EchoError>(
                    EchoError(
                      code: EchoErrorCode.staleTarget,
                      message: '播放会话已切换，请重新打开设置',
                    ),
                  ),
                );
              }
              return live.applySkipConfigToSeries(cfg);
            }
          : null,
    );
  }

  Future<void> _openEpisodeSelectorModal(PlayerUiState uiState) async {
    if (!uiState.launchRequest.canSelectEpisodes) return;
    if (uiState.shadowingState.isRecording) return;
    final deviceClass = EchoDeviceClassScope.of(context);
    final isPhone = deviceClass.formFactor == DeviceFormFactor.phone;
    await showEchoModal<void>(
      context: context,
      maxWidth: 440,
      maxHeightFactor: isPhone ? 0.74 : 0.82,
      builder: (modalContext) => SizedBox(
        height:
            MediaQuery.sizeOf(modalContext).height * (isPhone ? 0.68 : 0.72),
        child: PlayerEpisodeSelectorPanel(
          key: const ValueKey<String>('normal_player_episode_selector'),
          seriesTitle: uiState.launchRequest.seriesTitle ?? '选集',
          episodes: uiState.launchRequest.seriesEpisodes,
          currentMediaId: uiState.launchRequest.mediaId,
          isPlaying: uiState.playback.isPlaying,
          showGrabHandle: false,
          onClose: () => Navigator.of(modalContext).pop(),
          onSelectEpisode: (episodeId) {
            widget.onSelectEpisode?.call(episodeId);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final subtitleRepo = ref.watch(subtitleRepositoryProvider);
    final uiState =
        ref.watch(intensivePlayerControllerProvider(widget.request));
    final controller =
        ref.read(intensivePlayerControllerProvider(widget.request).notifier);
    controller.setAdvanceToNextEpisodeHandler(widget.onAdvanceToNextEpisode);

    ref.listen<String?>(
      intensivePlayerControllerProvider(widget.request)
          .select((s) => s.shadowingState.lastErrorMessage),
      (prev, next) {
        if (next != null && next.isNotEmpty && next != prev) {
          _showSnack(
            next,
            tone: next.contains('未检测到有效录音')
                ? EchoToastTone.warning
                : EchoToastTone.error,
          );
        }
      },
    );

    ref.listen<({String mediaId, AlignedSubtitleTrack track, int seq})?>(
      playerExternalTrackUpdateProvider,
      (prev, next) {
        if (next == null || next.seq == prev?.seq) return;
        if (next.mediaId != widget.request.mediaId) return;
        unawaited(_applyAlignedTrack(next.track));
      },
    );

    final effectiveTrackManager = widget.onOpenTrackManager ??
        (subtitleRepo == null
            ? null
            : () =>
                _openDefaultTrackManager(controller, uiState.launchRequest));

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.space): _TogglePlayIntent(),
        SingleActivator(LogicalKeyboardKey.arrowLeft): _PrevCueIntent(),
        SingleActivator(LogicalKeyboardKey.arrowRight): _NextCueIntent(),
        SingleActivator(LogicalKeyboardKey.keyR): _ToggleLoopIntent(),
        SingleActivator(LogicalKeyboardKey.keyM): _ToggleBlindIntent(),
        SingleActivator(LogicalKeyboardKey.keyV): _ToggleShadowingIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _TogglePlayIntent: CallbackAction<_TogglePlayIntent>(
            onInvoke: (_) {
              controller.togglePlayPause();
              return null;
            },
          ),
          _PrevCueIntent: CallbackAction<_PrevCueIntent>(
            onInvoke: (_) {
              controller.stepCue(-1);
              return null;
            },
          ),
          _NextCueIntent: CallbackAction<_NextCueIntent>(
            onInvoke: (_) {
              controller.stepCue(1);
              return null;
            },
          ),
          _ToggleLoopIntent: CallbackAction<_ToggleLoopIntent>(
            onInvoke: (_) {
              controller.toggleSingleCueLoop();
              return null;
            },
          ),
          _ToggleBlindIntent: CallbackAction<_ToggleBlindIntent>(
            onInvoke: (_) {
              controller.toggleBlindModeShortcut();
              return null;
            },
          ),
          _ToggleShadowingIntent: CallbackAction<_ToggleShadowingIntent>(
            onInvoke: (_) {
              unawaited(controller.toggleShadowRecording());
              return null;
            },
          ),
        },
        child: Focus(
          focusNode: _shortcutFocusNode,
          autofocus: !uiState.isClipperExpanded,
          canRequestFocus: !uiState.isClipperExpanded,
          descendantsAreFocusable: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _PlayerHeader(
                title: uiState.launchRequest.title,
                skipConfig: uiState.skipConfig,
                onOpenSkipIntroOutro: () =>
                    _openSkipIntroOutroDialog(uiState),
                onBack: widget.onBack,
                episodeCountLabel: uiState.launchRequest.canSelectEpisodes
                    ? '${uiState.launchRequest.currentEpisodeIndex1Based}/${uiState.launchRequest.seriesEpisodes.length}'
                    : null,
                onOpenEpisodes: uiState.launchRequest.canSelectEpisodes
                    ? () => unawaited(_openEpisodeSelectorModal(uiState))
                    : null,
              ),
              if (uiState.launchRequest.isPrimaryLanguageMismatch)
                const _LanguageMismatchBanner(
                  key: ValueKey<String>('player_language_mismatch_banner'),
                ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final deviceClass = EchoDeviceClassScope.of(context);
                    final isDesktopDevice =
                        deviceClass.formFactor == DeviceFormFactor.desktop;
                    final isPhoneDevice =
                        deviceClass.formFactor == DeviceFormFactor.phone;
                    final width = constraints.maxWidth;
                    final height = constraints.maxHeight;
                    // Responsive two-column side-rail threshold (#290):
                    // decided purely by real available content space, NOT by OS
                    // or device name. When space cannot comfortably hold both
                    // columns, fall back to single-column + anchored word
                    // popover + floating transcript trigger (ADR-0005).
                    const sideRailMinWidth = 800.0;
                    const sideRailMinHeight = 520.0;
                    final canShowSideRail = width >= sideRailMinWidth &&
                        (!height.isFinite || height >= sideRailMinHeight);
                    if (canShowSideRail) {
                      return _DesktopPlayerLayout(
                        uiState: uiState,
                        controller: controller,
                        player: widget,
                        clipperPanel: _clipperPanelHost,
                        desktop: isDesktopDevice,
                        onOpenTrackManager: effectiveTrackManager,
                        onOpenSentenceStudy: () => _openSentenceStudy(uiState),
                      );
                    }
                    if (isPhoneDevice) {
                      return _PhonePortraitLayout(
                        uiState: uiState,
                        controller: controller,
                        player: widget,
                        clipperPanel: _clipperPanelHost,
                        onOpenTrackManager: effectiveTrackManager,
                        onOpenSentenceStudy: () => _openSentenceStudy(uiState),
                      );
                    }
                    return _TabletPortraitLayout(
                      uiState: uiState,
                      controller: controller,
                      player: widget,
                      clipperPanel: _clipperPanelHost,
                      desktop: isDesktopDevice,
                      onOpenTrackManager: effectiveTrackManager,
                      onOpenSentenceStudy: () => _openSentenceStudy(uiState),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LanguageMismatchBanner extends StatelessWidget {
  const _LanguageMismatchBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.accentAcousticSoft,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        border: Border.fromBorderSide(tokens.subtleBorderSide),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.info_outline,
            size: 16,
            color: tokens.accentAcoustic,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '主字幕语种与当前学习语库不匹配：播放、字幕与 AB 循环仍可用，基于该字幕的词汇分析、新建闪卡与听写生成已暂停，语种匹配后恢复。',
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayerHeader extends StatelessWidget {
  const _PlayerHeader({
    required this.title,
    required this.onBack,
    required this.skipConfig,
    required this.onOpenSkipIntroOutro,
    this.episodeCountLabel,
    this.onOpenEpisodes,
  });

  final String title;
  final VoidCallback onBack;
  final SkipIntroOutroConfig skipConfig;
  final VoidCallback onOpenSkipIntroOutro;
  final String? episodeCountLabel;
  final VoidCallback? onOpenEpisodes;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final hasEpisodes = episodeCountLabel != null && onOpenEpisodes != null;
    return SizedBox(
      height: 48,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          border: Border(bottom: tokens.subtleBorderSide),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Positioned.fill(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.only(
                    left: 56,
                    right: hasEpisodes ? 148 : 56,
                  ),
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 16,
              top: 8,
              child: EchoNavButton.back(
                key: const ValueKey<String>('player_back_btn'),
                onPressed: onBack,
              ),
            ),
            Positioned(
              right: 16,
              top: 7,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (hasEpisodes) ...<Widget>[
                    InkWell(
                      key: const ValueKey<String>('player_header_episodes_btn'),
                      borderRadius: BorderRadius.circular(tokens.pillRadius),
                      onTap: onOpenEpisodes,
                      child: Container(
                        height: 30,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: tokens.bgElevated,
                          borderRadius:
                              BorderRadius.circular(tokens.pillRadius),
                          border:
                              Border.fromBorderSide(tokens.subtleBorderSide),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            EchoV6Icon(
                              EchoV6IconKind.episodes,
                              size: 13,
                              color: tokens.textPrimary,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '选集',
                              style: TextStyle(
                                color: tokens.textPrimary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              episodeCountLabel!,
                              style: TextStyle(
                                color: tokens.textSecondary,
                                fontFamily: tokens.monoFontFamily,
                                fontFamilyFallback:
                                    tokens.monoFontFamilyFallback,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  PlayerMoreMenuButton(
                    skipConfig: skipConfig,
                    onOpenSkipIntroOutro: onOpenSkipIntroOutro,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Stable boundary for the expensive clipper subtree. The surrounding player
/// consumes high-frequency playback ticks, while this host only selects values
/// that can actually change the clipper's input (cue, media request, duration).
class _ClipperPanelHost extends ConsumerWidget {
  const _ClipperPanelHost({super.key, required this.request});

  final PlayerLaunchRequest request;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = intensivePlayerControllerProvider(request);
    final launchRequest = ref.watch(
      provider.select((state) => state.launchRequest),
    );
    final activeCue = ref.watch(provider.select((state) => state.activeCue));
    final duration = ref.watch(
      provider.select((state) => state.playback.duration),
    );
    final controller = ref.read(provider.notifier);
    return MagneticClipperPanel(
      request: launchRequest,
      activeCue: activeCue,
      totalDurationMs: duration.inMilliseconds,
      onClose: controller.toggleClipperExpanded,
      onClipRangeChanged: controller.updateClipSelection,
      onPreviewSeekWithResult: controller.previewClipSeek,
    );
  }
}

class _DesktopPlayerLayout extends StatelessWidget {
  const _DesktopPlayerLayout({
    required this.uiState,
    required this.controller,
    required this.player,
    required this.clipperPanel,
    this.desktop = true,
    this.onOpenTrackManager,
    this.onOpenSentenceStudy,
  });

  final PlayerUiState uiState;
  final IntensivePlayerController controller;
  final IntensivePlayerView player;
  final Widget clipperPanel;
  final bool desktop;
  final VoidCallback? onOpenTrackManager;
  final VoidCallback? onOpenSentenceStudy;

  Widget _bottomOrClipper() {
    if (uiState.isClipperExpanded) {
      return clipperPanel;
    }
    return _PlayerBottomArea(
      uiState: uiState,
      controller: controller,
      onOpenTrackManager: onOpenTrackManager,
      onOpenSentenceStudy: onOpenSentenceStudy,
    );
  }

  Widget _leftWorkspace() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 140),
            child: _LockedVideoStage(
              uiState: uiState,
              controllerRequest: player.request,
              onTrackUpdated: player.onTrackUpdated,
              onSelectEpisode: player.onSelectEpisode,
              onRetryPlayback: player.onRetryPlayback,
              desktop: desktop,
              onTogglePlay: controller.togglePlayPause,
              onSeek: (position) => unawaited(
                controller.seekToPosition(position),
              ),
              onRateSelected: (rate) => unawaited(
                controller.setSpeed(rate),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _SubtitleStageCard(
          uiState: uiState,
          controller: controller,
          player: player,
          isPhone: false,
          useAnchoredPopover: false,
          desktopInline: desktop,
          onOpenTrackManager: onOpenTrackManager,
        ),
        const SizedBox(height: 10),
        _bottomOrClipper(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(child: _leftWorkspace()),
          const SizedBox(width: 12),
          SizedBox(width: 1, child: ColoredBox(color: tokens.borderSubtle)),
          SizedBox(
            width: 268,
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _DictionaryInspectorCard(
                    uiState: uiState,
                    customBuilder: player.customWordLookupBuilder,
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: _SyncedTranscriptCard(
                      cues: uiState.launchRequest.cues,
                      activeIndex: uiState.activeCueIndex,
                      onTapCue: controller.jumpToCue,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabletPortraitLayout extends StatelessWidget {
  const _TabletPortraitLayout({
    required this.uiState,
    required this.controller,
    required this.player,
    required this.clipperPanel,
    this.desktop = false,
    this.onOpenTrackManager,
    this.onOpenSentenceStudy,
  });

  final PlayerUiState uiState;
  final IntensivePlayerController controller;
  final IntensivePlayerView player;
  final Widget clipperPanel;
  final bool desktop;
  final VoidCallback? onOpenTrackManager;
  final VoidCallback? onOpenSentenceStudy;

  @override
  Widget build(BuildContext context) {
    final videoStage = _LockedVideoStage(
      uiState: uiState,
      controllerRequest: player.request,
      onTrackUpdated: player.onTrackUpdated,
      onSelectEpisode: player.onSelectEpisode,
      onRetryPlayback: player.onRetryPlayback,
      desktop: desktop,
      onTogglePlay: controller.togglePlayPause,
      onSeek: (position) => unawaited(
        controller.seekToPosition(position),
      ),
      onRateSelected: (rate) => unawaited(
        controller.setSpeed(rate),
      ),
    );
    final bottomArea = uiState.isClipperExpanded
        ? clipperPanel
        : _PlayerBottomArea(
            uiState: uiState,
            controller: controller,
            onOpenTrackManager: onOpenTrackManager,
            onOpenSentenceStudy: onOpenSentenceStudy,
          );
    return LayoutBuilder(
      builder: (context, constraints) {
        final minPinnedHeight = uiState.isClipperExpanded ? 600.0 : 460.0;
        final canPinBottom = constraints.maxHeight.isFinite &&
            constraints.maxHeight >= minPinnedHeight;
        if (canPinBottom) {
          // Anchor bottom controls to the bottom safe area and let the subtitle
          // card consume remaining vertical space instead of leaving dead void
          // below a fixed 128pt box (#325).
          return Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                videoStage,
                const SizedBox(height: 10),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Expanded(
                        child: _SubtitleStageCard(
                          uiState: uiState,
                          controller: controller,
                          player: player,
                          isPhone: false,
                          useAnchoredPopover: true,
                          expandToSlot: true,
                          desktopInline: desktop,
                          onOpenTrackManager: onOpenTrackManager,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Center(
                        child: _TabletTranscriptFloatingButton(
                          uiState: uiState,
                          controller: controller,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                bottomArea,
              ],
            ),
          );
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              videoStage,
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(
                    child: _SubtitleStageCard(
                      uiState: uiState,
                      controller: controller,
                      player: player,
                      isPhone: false,
                      useAnchoredPopover: true,
                      desktopInline: desktop,
                      onOpenTrackManager: onOpenTrackManager,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _TabletTranscriptFloatingButton(
                    uiState: uiState,
                    controller: controller,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              bottomArea,
            ],
          ),
        );
      },
    );
  }
}

class _TabletTranscriptFloatingButton extends StatelessWidget {
  const _TabletTranscriptFloatingButton({
    required this.uiState,
    required this.controller,
  });

  final PlayerUiState uiState;
  final IntensivePlayerController controller;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Material(
      color: tokens.bgSurface,
      elevation: 3,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: const ValueKey<String>('tablet_transcript_floating_btn'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => showEchoModal<void>(
          context: context,
          maxWidth: 460,
          maxHeightFactor: 0.68,
          builder: (modalContext) => SizedBox(
            height:
                math.min(460, MediaQuery.sizeOf(modalContext).height * 0.62),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
              child: _SyncedTranscriptCard(
                cues: uiState.launchRequest.cues,
                activeIndex: uiState.activeCueIndex,
                onTapCue: (index) {
                  Navigator.of(modalContext).pop();
                  controller.jumpToCue(index);
                },
              ),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: RotatedBox(
            quarterTurns: 3,
            child: Text(
              '字幕流',
              style: TextStyle(
                color: tokens.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

double _resolvePhoneVideoAspectRatio(double? raw) {
  if (raw == null || !raw.isFinite || raw <= 0) {
    return 16 / 9;
  }
  return raw.clamp(9 / 16, 2.5).toDouble();
}

class _PhonePortraitLayout extends StatelessWidget {
  const _PhonePortraitLayout({
    required this.uiState,
    required this.controller,
    required this.player,
    required this.clipperPanel,
    this.onOpenTrackManager,
    this.onOpenSentenceStudy,
  });

  final PlayerUiState uiState;
  final IntensivePlayerController controller;
  final IntensivePlayerView player;
  final Widget clipperPanel;
  final VoidCallback? onOpenTrackManager;
  final VoidCallback? onOpenSentenceStudy;

  static const double _outerHPad = 6.0;
  static const double _topPad = 8.0;
  static const double _bottomPad = 10.0;
  static const double _videoExtraHInset = 4.0;
  static const double _gapAfterVideo = 8.0;
  static const double _gapBeforeControls = 10.0;
  static const double _controlsReserve = 104.0;
  static const double _clipperMinReserve = 264.0;
  static const double _minPinnedVideoHeight = 120.0;
  static const double _minPinnedSubtitleHeight = 104.0;

  @override
  Widget build(BuildContext context) {
    void openTranscript() => showEchoModal<void>(
          context: context,
          maxWidth: 460,
          maxHeightFactor: 0.68,
          builder: (modalContext) => SizedBox(
            height:
                math.min(420, MediaQuery.sizeOf(modalContext).height * 0.62),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
              child: _SyncedTranscriptCard(
                cues: uiState.launchRequest.cues,
                activeIndex: uiState.activeCueIndex,
                onTapCue: (index) {
                  Navigator.of(modalContext).pop();
                  controller.jumpToCue(index);
                },
              ),
            ),
          ),
        );

    return LayoutBuilder(
      builder: (context, constraints) {
        // Fixed-frame Option A v2 (#262/#269):
        // - Video sits on top at its natural display aspect ratio (clamped on
        //   tall ratios so small phones keep enough vertical room for 4-5
        //   bilingual subtitle lines), eliminating artificial black bars.
        // - Subtitle card absorbs the exact fixed vertical remainder and spans
        //   maximum horizontal width; cue length / bilingual toggles / word
        //   popovers NEVER shift the bottom controls by even 0.1pt.
        // - When the magnetic clipper is expanded, reserve its real height
        //   budget (scaled for accessibility text size) and use the scrollable
        //   fallback on compact viewports so nothing ever overflows.
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final clipperReserve =
            _clipperMinReserve + math.max(0.0, textScale - 1.0) * 44.0;
        const chromeVertical =
            _topPad + _bottomPad + _gapAfterVideo + _gapBeforeControls;
        final effectiveControlsReserve =
            uiState.isClipperExpanded ? clipperReserve : _controlsReserve;
        final minPinnedHeight = uiState.isClipperExpanded
            ? chromeVertical +
                _minPinnedVideoHeight +
                _minPinnedSubtitleHeight +
                clipperReserve
            : 420.0;
        final canPinBottom = constraints.maxHeight.isFinite &&
            constraints.maxHeight >= minPinnedHeight;
        final isLandscapeCompact = !canPinBottom &&
            constraints.maxHeight.isFinite &&
            constraints.maxWidth > constraints.maxHeight;
        final aspectRatio =
            _resolvePhoneVideoAspectRatio(uiState.playback.videoAspectRatio);
        final videoStage = _LockedVideoStage(
          uiState: uiState,
          controllerRequest: player.request,
          onTrackUpdated: player.onTrackUpdated,
          onSelectEpisode: player.onSelectEpisode,
          onRetryPlayback: player.onRetryPlayback,
          fillHeight: canPinBottom || isLandscapeCompact,
          mediaAspectRatio: isLandscapeCompact ? aspectRatio : null,
          onTogglePlay: controller.togglePlayPause,
          onSeek: (position) => unawaited(
            controller.seekToPosition(position),
          ),
          onRateSelected: (rate) => unawaited(
            controller.setSpeed(rate),
          ),
        );
        final bottomArea = uiState.isClipperExpanded
            ? clipperPanel
            : _PlayerBottomArea(
                uiState: uiState,
                controller: controller,
                onOpenTrackManager: onOpenTrackManager,
                onOpenSentenceStudy: onOpenSentenceStudy,
                onOpenTranscript: openTranscript,
              );

        if (!canPinBottom) {
          final fallbackVideoWidth = math.max(
            1.0,
            constraints.maxWidth - (_outerHPad + _videoExtraHInset) * 2,
          );
          final fallbackVideoWidget = isLandscapeCompact
              ? SizedBox(
                  height: math.min(
                    fallbackVideoWidth / aspectRatio,
                    math.max(
                      120.0,
                      constraints.maxHeight - _topPad - _bottomPad - 8.0,
                    ),
                  ),
                  child: videoStage,
                )
              : AspectRatio(
                  aspectRatio: aspectRatio,
                  child: videoStage,
                );
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              _outerHPad,
              _topPad,
              _outerHPad,
              _bottomPad,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: _videoExtraHInset,
                  ),
                  child: fallbackVideoWidget,
                ),
                const SizedBox(height: _gapAfterVideo),
                _SubtitleStageCard(
                  uiState: uiState,
                  controller: controller,
                  player: player,
                  isPhone: true,
                  onOpenTrackManager: onOpenTrackManager,
                ),
                const SizedBox(height: _gapBeforeControls),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: bottomArea,
                ),
              ],
            ),
          );
        }

        final videoWidth = math.max(
          1.0,
          constraints.maxWidth - (_outerHPad + _videoExtraHInset) * 2,
        );
        final naturalVideoHeight = videoWidth / aspectRatio;
        final availableForMediaAndSubs = math.max(
          200.0,
          constraints.maxHeight - chromeVertical - effectiveControlsReserve,
        );
        final maxVideoHeight = uiState.isClipperExpanded
            ? math.max(
                _minPinnedVideoHeight,
                availableForMediaAndSubs - _minPinnedSubtitleHeight,
              )
            : math.max(_minPinnedVideoHeight, availableForMediaAndSubs * 0.52);
        final videoHeight = math.min(naturalVideoHeight, maxVideoHeight);

        return Padding(
          padding: const EdgeInsets.fromLTRB(
            _outerHPad,
            _topPad,
            _outerHPad,
            _bottomPad,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: _videoExtraHInset,
                ),
                child: SizedBox(
                  height: videoHeight,
                  child: videoStage,
                ),
              ),
              const SizedBox(height: _gapAfterVideo),
              Expanded(
                child: _SubtitleStageCard(
                  uiState: uiState,
                  controller: controller,
                  player: player,
                  isPhone: true,
                  fixedFrame: true,
                  onOpenTrackManager: onOpenTrackManager,
                ),
              ),
              const SizedBox(height: _gapBeforeControls),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: bottomArea,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Fullscreen controls live in a route pushed by the render-surface host, so
/// they cannot rely on the player page's gesture or hover state. This widget
/// owns its keyboard handling, click-to-toggle behaviour and 3s auto-hide timer.
class _FullscreenPlayerControls extends ConsumerWidget {
  const _FullscreenPlayerControls({
    required this.onExitFullscreen,
    required this.request,
    required this.desktop,
    this.onTrackUpdated,
    this.onSelectEpisode,
  });

  final VoidCallback onExitFullscreen;
  final PlayerLaunchRequest request;
  final bool desktop;
  final ValueChanged<AlignedSubtitleTrack>? onTrackUpdated;
  final ValueChanged<String>? onSelectEpisode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uiState = ref.watch(intensivePlayerControllerProvider(request));
    if (uiState.isClipperExpanded) {
      return Material(
        type: MaterialType.transparency,
        child: _ClipPreviewProgressBar(
          uiState: uiState,
          onSeek: (position) => unawaited(
            ref
                .read(intensivePlayerControllerProvider(request).notifier)
                .previewClipSeek(position.inMilliseconds),
          ),
        ),
      );
    }
    return FullscreenPlayerOverlay(
      request: request,
      desktop: desktop,
      onExitFullscreen: onExitFullscreen,
      onTrackUpdated: onTrackUpdated,
      onSelectEpisode: onSelectEpisode,
    );
  }
}

/// Shared bottom control row used by both the inline stage and fullscreen.
/// Keeping one implementation guarantees the play button, scrubber and
/// fullscreen toggle stay on the same horizontal line in both modes.
class _PlayerBottomBar extends StatelessWidget {
  const _PlayerBottomBar({
    required this.uiState,
    required this.onTogglePlay,
    required this.onSeek,
    required this.isFullscreen,
    required this.onFullscreenToggle,
    this.onInteraction,
    this.onRateSelected,
  });

  final PlayerUiState uiState;
  final VoidCallback onTogglePlay;
  final ValueChanged<Duration> onSeek;
  final bool isFullscreen;
  final VoidCallback onFullscreenToggle;
  final VoidCallback? onInteraction;
  final ValueChanged<double>? onRateSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    // The fullscreen route pushed by the render-surface host has no Material
    // ancestor, so an unadorned InkWell here threw "No Material widget found" and the
    // whole fullscreen surface turned into a red ErrorWidget. Providing our
    // own transparent Material keeps the controls valid in both the inline
    // stage and the fullscreen route.
    return Material(
      type: MaterialType.transparency,
      child: Listener(
        onPointerDown: (_) => onInteraction?.call(),
        onPointerMove: (_) => onInteraction?.call(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          // Consume blank control-bar taps so they cannot bubble into the
          // stage-level play/pause gesture.
          onTap: () {},
          child: Row(
            children: <Widget>[
              Semantics(
                container: true,
                button: true,
                label: uiState.playback.isPlaying ? '暂停' : '播放',
                child: InkWell(
                  key: const ValueKey<String>('player_scrubber_play_btn'),
                  borderRadius: BorderRadius.circular(6),
                  onTap: () {
                    onInteraction?.call();
                    onTogglePlay();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 8,
                    ),
                    child: EchoV6Icon(
                      uiState.playback.isPlaying
                          ? EchoV6IconKind.pause
                          : EchoV6IconKind.play,
                      size: 14,
                      color: tokens.mediaOverlayForeground,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Semantics(
                container: true,
                child: Text(
                  _fmtDur(uiState.playback.position),
                  style: TextStyle(
                    color: tokens.mediaOverlayForeground,
                    fontFamily: tokens.monoFontFamily,
                    fontSize: 11,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ScrubberProgress(
                  uiState: uiState,
                  onSeek: onSeek,
                  onInteraction: onInteraction,
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                container: true,
                child: Text(
                  _fmtDur(uiState.playback.duration),
                  style: TextStyle(
                    color: tokens.mediaOverlayForeground,
                    fontFamily: tokens.monoFontFamily,
                    fontSize: 11,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              if (onRateSelected != null)
                PopupMenuButton<double>(
                  key: ValueKey<String>(
                    isFullscreen
                        ? 'fullscreen_rate_menu'
                        : 'player_bar_rate_menu',
                  ),
                  tooltip: '播放速度',
                  padding: EdgeInsets.zero,
                  onSelected: (rate) {
                    onInteraction?.call();
                    onRateSelected!(rate);
                  },
                  itemBuilder: (_) => const <double>[0.5, 1.0, 1.2, 1.5, 2.0]
                      .map(
                        (rate) => PopupMenuItem<double>(
                          value: rate,
                          child: Text('${rate.toStringAsFixed(1)}x'),
                        ),
                      )
                      .toList(growable: false),
                  child: SizedBox(
                    height: 36,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          '${uiState.playback.rate.toStringAsFixed(1)}x',
                          style: TextStyle(
                            color: tokens.mediaOverlayForeground,
                            fontFamily: tokens.monoFontFamily,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Semantics(
                button: true,
                label: isFullscreen ? '退出全屏' : '全屏',
                onTap: onFullscreenToggle,
                child: IconButton(
                  key: ValueKey<String>(
                    isFullscreen
                        ? 'player_fullscreen_exit_btn'
                        : 'player_fullscreen_btn',
                  ),
                  tooltip: isFullscreen ? '退出全屏' : '全屏',
                  onPressed: () {
                    onInteraction?.call();
                    onFullscreenToggle();
                  },
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  icon: Icon(
                    isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                    size: 19,
                    color: tokens.mediaOverlayForeground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Locked desktop viewport and aspect-video tablet/phone stage.
class _ClipPreviewProgressBar extends StatelessWidget {
  const _ClipPreviewProgressBar({
    required this.uiState,
    required this.onSeek,
  });

  final PlayerUiState uiState;
  final ValueChanged<Duration> onSeek;

  @override
  Widget build(BuildContext context) {
    final start = uiState.clipStartMs;
    final end = uiState.clipEndMs;
    if (start == null || end == null || end <= start) {
      return const SizedBox.shrink();
    }
    final tokens = EchoStyleTokens.of(context);
    return Positioned(
      left: 12,
      right: 12,
      bottom: 10,
      child: LayoutBuilder(
        builder: (context, barConstraints) {
          final span = math.max(1, end - start);
          final fraction = (uiState.clipPosition.inMilliseconds / span)
              .clamp(0.0, 1.0)
              .toDouble();
          void seekFraction(double f) {
            if (barConstraints.maxWidth <= 0) return;
            final absolute = start + (f.clamp(0.0, 1.0) * span).round();
            onSeek(Duration(milliseconds: absolute));
          }

          return GestureDetector(
            key: const ValueKey<String>('clip_progress_bar'),
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (details) => seekFraction(
              details.localPosition.dx / barConstraints.maxWidth,
            ),
            onHorizontalDragUpdate: (details) => seekFraction(
              details.localPosition.dx / barConstraints.maxWidth,
            ),
            onTapDown: (details) => seekFraction(
              details.localPosition.dx / barConstraints.maxWidth,
            ),
            child: SizedBox(
              height: 18,
              child: Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: Stack(
                    children: <Widget>[
                      Container(
                        height: 4,
                        color: tokens.mediaOverlayTrack,
                      ),
                      FractionallySizedBox(
                        widthFactor: fraction,
                        child: Container(
                          height: 4,
                          color: tokens.accentPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _LockedVideoStage extends ConsumerStatefulWidget {
  const _LockedVideoStage({
    required this.uiState,
    required this.onTogglePlay,
    required this.onSeek,
    this.controllerRequest,
    this.onTrackUpdated,
    this.onSelectEpisode,
    this.onRetryPlayback,
    this.onRateSelected,
    this.fillHeight = false,
    this.mediaAspectRatio,
    this.desktop = false,
  });

  final PlayerUiState uiState;
  final PlayerLaunchRequest? controllerRequest;
  final ValueChanged<AlignedSubtitleTrack>? onTrackUpdated;
  final ValueChanged<String>? onSelectEpisode;
  final VoidCallback? onRetryPlayback;
  final Future<void> Function() onTogglePlay;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<double>? onRateSelected;

  /// Tall phone windows: the stage fills all leftover vertical height so the
  /// player surface grows instead of leaving blank space above the bottom dock.
  final bool fillHeight;

  /// When non-null (phone landscape fallback), fits only the inner media frame
  /// to this aspect ratio so transport controls retain full stage width.
  final double? mediaAspectRatio;
  final bool desktop;

  @override
  ConsumerState<_LockedVideoStage> createState() => _LockedVideoStageState();
}

class _LockedVideoStageState extends ConsumerState<_LockedVideoStage> {
  Timer? _hideTimer;
  bool _controlsVisible = false;
  String? _dismissedErrorMessage;
  late final ValueNotifier<PlayerLaunchRequest> _liveRequestNotifier;

  @override
  void initState() {
    super.initState();
    _liveRequestNotifier = ValueNotifier<PlayerLaunchRequest>(
      widget.controllerRequest ?? widget.uiState.launchRequest,
    );
  }

  @override
  void didUpdateWidget(covariant _LockedVideoStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextReq = widget.controllerRequest ?? widget.uiState.launchRequest;
    if (_liveRequestNotifier.value != nextReq) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final latestReq =
            widget.controllerRequest ?? widget.uiState.launchRequest;
        if (_liveRequestNotifier.value != latestReq) {
          _liveRequestNotifier.value = latestReq;
        }
      });
    }
    final nextErr = widget.uiState.playback.errorMessage;
    if (nextErr != oldWidget.uiState.playback.errorMessage) {
      _dismissedErrorMessage = null;
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _liveRequestNotifier.dispose();
    super.dispose();
  }

  void _restartHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      setState(() => _controlsVisible = false);
    });
  }

  void _revealControls() {
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _restartHideTimer();
  }

  /// The mouse left the player: keep the current visibility rather than
  /// hiding at once, and stop the pending timer so it cannot flip later.
  void _freezeControls() {
    _hideTimer?.cancel();
  }

  void _togglePlay() {
    _restartHideTimer();
    unawaited(widget.onTogglePlay());
  }

  void _toggleFullscreen() {
    final surface = ref.read(playerVideoRenderSurfaceProvider);
    if (surface != null) {
      unawaited(surface.toggleFullscreen());
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final renderSurface = ref.watch(playerVideoRenderSurfaceProvider);
    final surfaceBuilder = ref.watch(videoSurfaceWidgetBuilderProvider);
    final uiState = widget.uiState;
    final desktop = widget.desktop;
    final fillHeight = widget.fillHeight;
    final mediaAspectRatio = widget.mediaAspectRatio;
    final mediaSurface = (renderSurface != null && surfaceBuilder != null)
        ? surfaceBuilder(
            context,
            renderSurface,
            (context, onExitFullscreen) =>
                ValueListenableBuilder<PlayerLaunchRequest>(
              valueListenable: _liveRequestNotifier,
              builder: (context, liveRequest, _) => _FullscreenPlayerControls(
                onExitFullscreen: onExitFullscreen,
                request: liveRequest,
                desktop: desktop,
                onTrackUpdated: widget.onTrackUpdated,
                onSelectEpisode: widget.onSelectEpisode,
              ),
            ),
          )
        : Center(
            child: Text(
              uiState.launchRequest.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: tokens.mediaOverlayForeground,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          );
    final stage = DecoratedBox(
      decoration: BoxDecoration(
        color: mediaAspectRatio != null ? tokens.overlayScrim : null,
        gradient:
            mediaAspectRatio == null ? EchoV6Palettes.coverGradient(0) : null,
        border: Border.all(
          color: tokens.borderSubtle,
          width: tokens.borderWidth,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (mediaAspectRatio != null)
            Center(
              child: AspectRatio(
                key: const ValueKey<String>('player_video_media_frame'),
                aspectRatio: mediaAspectRatio,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: EchoV6Palettes.coverGradient(0),
                  ),
                  child: mediaSurface,
                ),
              ),
            )
          else
            mediaSurface,
          if ((uiState.playback.errorMessage ?? '').isNotEmpty &&
              uiState.playback.errorMessage != _dismissedErrorMessage)
            Positioned(
              key: const ValueKey<String>('player_media_error_banner'),
              left: 12,
              right: 12,
              top: 12,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: tokens.overlayScrim,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: tokens.mediaOverlayForeground),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          uiState.playback.errorMessage!,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tokens.mediaOverlayForeground,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (widget.onRetryPlayback != null) ...<Widget>[
                        InkWell(
                          key: const ValueKey<String>(
                            'player_media_error_retry_btn',
                          ),
                          borderRadius:
                              BorderRadius.circular(tokens.pillRadius),
                          onTap: () {
                            setState(() => _dismissedErrorMessage = null);
                            widget.onRetryPlayback!.call();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            child: Text(
                              '重试',
                              style: TextStyle(
                                color: tokens.mediaOverlayForeground,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                      ],
                      InkWell(
                        key: const ValueKey<String>(
                          'player_media_error_dismiss_btn',
                        ),
                        borderRadius: BorderRadius.circular(tokens.pillRadius),
                        onTap: () => setState(
                          () => _dismissedErrorMessage =
                              uiState.playback.errorMessage,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: tokens.mediaOverlayForeground,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (uiState.isClipperExpanded && uiState.activeCue != null)
            Positioned(
              key: const ValueKey<String>('clip_preview_overlay'),
              left: 12,
              top: 12,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: tokens.overlayScrim,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: tokens.mediaOverlayForeground),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 6,
                  ),
                  child: Text(
                    '切片预览  ${_fmtDur(uiState.clipPosition)} / '
                    '${_fmtDur(uiState.clipDuration ?? Duration.zero)}',
                    style: TextStyle(
                      color: tokens.mediaOverlayForeground,
                      fontFamily: tokens.monoFontFamily,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          // Clip preview owns the transport controls. Do not keep the
          // full-video scrubber mounted underneath it: both bars were at the
          // same bottom edge and visually overlapped when the clipper opened.
          if (!uiState.isClipperExpanded)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                ignoring: !_controlsVisible,
                child: AnimatedOpacity(
                  opacity: _controlsVisible ? 1 : 0,
                  duration: const Duration(milliseconds: 160),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: <Color>[
                          tokens.overlayScrim,
                          tokens.overlayScrim.withValues(alpha: 0),
                        ],
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 18, 12, 8),
                      child: _PlayerBottomBar(
                        uiState: uiState,
                        onTogglePlay: _togglePlay,
                        onSeek: widget.onSeek,
                        isFullscreen: false,
                        onFullscreenToggle: _toggleFullscreen,
                        onInteraction: _revealControls,
                        onRateSelected: widget.onRateSelected,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (uiState.isClipperExpanded)
            _ClipPreviewProgressBar(
              uiState: uiState,
              onSeek: widget.onSeek,
            ),
        ],
      ),
    );

    final interactive = MouseRegion(
      key: const ValueKey<String>('player_video_stage_mouse_region'),
      cursor: SystemMouseCursors.basic,
      onEnter: (_) {
        if (desktop) _revealControls();
      },
      onHover: (_) {
        if (desktop) _revealControls();
      },
      onExit: (_) {
        if (desktop) _freezeControls();
      },
      child: Listener(
        onPointerDown: (_) {
          if (!desktop) _revealControls();
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) {
            if (!desktop) _revealControls();
          },
          onTap: desktop ? _togglePlay : null,
          onDoubleTap: desktop ? null : _togglePlay,
          child: stage,
        ),
      ),
    );

    final clipped = ClipRRect(
      key: const ValueKey<String>('player_video_stage'),
      borderRadius: BorderRadius.circular(tokens.cardRadius),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (desktop && constraints.hasBoundedHeight) {
            return ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 140),
              child: interactive,
            );
          }
          if (fillHeight && constraints.hasBoundedHeight) {
            return interactive;
          }
          return ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 210),
            child: AspectRatio(aspectRatio: 16 / 9, child: interactive),
          );
        },
      ),
    );
    return clipped;
  }
}

class _ScrubberProgress extends StatefulWidget {
  const _ScrubberProgress({
    required this.uiState,
    required this.onSeek,
    this.onInteraction,
  });

  final PlayerUiState uiState;
  final ValueChanged<Duration> onSeek;
  final VoidCallback? onInteraction;

  @override
  State<_ScrubberProgress> createState() => _ScrubberProgressState();
}

class _ScrubberProgressState extends State<_ScrubberProgress> {
  bool _hovering = false;
  bool _dragging = false;

  /// While dragging, the handle follows the pointer locally and the engine is
  /// only seeked once on release. Seeking mpv every 40 ms during a drag made
  /// scrubbing feel extremely laggy because each seek triggers a full decode
  /// + whole-player rebuild.
  double? _dragFraction;

  bool get _showHandle => _hovering || _dragging;

  double _fractionFor(Offset localPosition, double width) {
    if (width <= 0) return 0;
    return (localPosition.dx / width).clamp(0.0, 1.0).toDouble();
  }

  void _beginDrag(Offset localPosition, double width) {
    widget.onInteraction?.call();
    setState(() {
      _dragging = true;
      _dragFraction = _fractionFor(localPosition, width);
    });
  }

  void _updateDrag(Offset localPosition, double width) {
    widget.onInteraction?.call();
    final next = _fractionFor(localPosition, width);
    if (next == _dragFraction) return;
    setState(() => _dragFraction = next);
  }

  void _cancelTap() {
    if (!mounted) return;
    setState(() {
      _dragFraction = null;
      _dragging = false;
    });
  }

  void _commitDrag() {
    final fraction = _dragFraction;
    if (fraction != null) {
      final durationMs = widget.uiState.playback.duration.inMilliseconds;
      if (durationMs > 0) {
        widget.onSeek(
          Duration(milliseconds: (durationMs * fraction).round()),
        );
      }
    }
    if (!mounted) return;
    setState(() {
      _dragFraction = null;
      _dragging = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final duration = widget.uiState.playback.duration.inMilliseconds;
    final position = widget.uiState.playback.position.inMilliseconds;
    final playbackFraction =
        duration <= 0 ? 0.0 : (position / duration).clamp(0.0, 1.0).toDouble();
    final fraction = _dragFraction ?? playbackFraction;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 0.0;
        const handleDiameter = 16.0;
        final maxHandleLeft =
            width <= handleDiameter ? 0.0 : width - handleDiameter;
        final handleLeft = (width * fraction - handleDiameter / 2)
            .clamp(0.0, maxHandleLeft)
            .toDouble();
        return MouseRegion(
          key: const ValueKey<String>('player_scrubber_progress'),
          // A seek bar is clickable/draggable, not a panel splitter: the old
          // resizeLeftRight arrow cursor made users think it resized the
          // window instead of scrubbing playback.
          cursor: SystemMouseCursors.click,
          onEnter: (_) {
            if (mounted) setState(() => _hovering = true);
            widget.onInteraction?.call();
          },
          onExit: (_) {
            if (mounted && !_dragging) setState(() => _hovering = false);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            // Consume taps so the ancestor video stage does not toggle play.
            onTap: () {},
            onTapDown: (details) {
              _beginDrag(details.localPosition, width);
            },
            onTapUp: (details) => _commitDrag(),
            onTapCancel: _cancelTap,
            onHorizontalDragStart: (details) {
              _beginDrag(details.localPosition, width);
            },
            onHorizontalDragUpdate: (details) {
              _updateDrag(details.localPosition, width);
            },
            onHorizontalDragEnd: (_) => _commitDrag(),
            onHorizontalDragCancel: _commitDrag,
            child: Semantics(
              label: '播放进度',
              value: '${(fraction * 100).round()}%',
              child: SizedBox(
                height: 32,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 14,
                      child: SizedBox(
                        height: 5,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: Stack(
                            fit: StackFit.expand,
                            children: <Widget>[
                              ColoredBox(color: tokens.mediaOverlayTrack),
                              FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: fraction,
                                child: ColoredBox(color: tokens.accentPrimary),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      key: const ValueKey<String>('player_scrubber_thumb'),
                      left: handleLeft,
                      top: 8,
                      child: AnimatedOpacity(
                        opacity: _showHandle ? 1 : 0,
                        duration: const Duration(milliseconds: 100),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: tokens.accentPrimary,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: tokens.onAccentPrimary,
                              width: 2,
                            ),
                            boxShadow: <BoxShadow>[
                              BoxShadow(
                                color:
                                    tokens.accentPrimary.withValues(alpha: 0.4),
                                blurRadius: 4,
                              ),
                            ],
                          ),
                          child:
                              const SizedBox.square(dimension: handleDiameter),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SubtitleStageCard extends ConsumerStatefulWidget {
  const _SubtitleStageCard({
    required this.uiState,
    required this.controller,
    required this.player,
    required this.isPhone,
    this.useAnchoredPopover,
    this.fixedFrame = false,
    this.expandToSlot = false,
    this.desktopInline = false,
    this.onOpenTrackManager,
  });

  final PlayerUiState uiState;
  final IntensivePlayerController controller;
  final IntensivePlayerView player;
  final bool isPhone;

  /// Whether tapping a word displays the word-anchored arrow popover (#290).
  /// Defaults to [isPhone] when omitted.
  final bool? useAnchoredPopover;

  /// When `true` (pinned phone portrait layout, #262/#269), fills the exact
  /// parent-allocated height and width so cue changes never shift the dock.
  final bool fixedFrame;

  /// When `true` (pinned non-phone narrow layout, #325), fills the exact
  /// parent-allocated height and reuses the shared overflow scroll cues.
  final bool expandToSlot;

  /// When `true` (desktop inline wide & narrow, #325), vertically top-aligns
  /// active cues closer to the video edge while keeping text horizontally
  /// centered and reusing the shared overflow scroll cues.
  final bool desktopInline;

  /// Track manager has no dedicated header button anymore; tapping the empty
  /// subtitle stage or secondary-tapping it opens the track manager.
  final VoidCallback? onOpenTrackManager;

  @override
  ConsumerState<_SubtitleStageCard> createState() => _SubtitleStageCardState();
}

class _SubtitleStageCardState extends ConsumerState<_SubtitleStageCard> {
  final OverlayPortalController _popoverController = OverlayPortalController();
  final ScrollController _fixedScrollController = ScrollController();
  final GlobalKey _stageCardKey = GlobalKey(debugLabel: 'subtitle_stage_card');
  final GlobalKey _activeWordKey = GlobalKey(debugLabel: 'inline_active_word');
  Rect? _anchorRect;
  bool _canScroll = false;
  bool _isAtBottom = false;
  int? _lastFixedCueIndex;
  bool _scrollSyncScheduled = false;
  bool _anchorSyncScheduled = false;
  int? _activeTokenIndex;
  int? _activeTokenCueIndex;

  @override
  void initState() {
    super.initState();
    _popoverController.show();
  }

  @override
  void dispose() {
    _fixedScrollController.dispose();
    super.dispose();
  }

  void _syncScrollIndicators() {
    if (!mounted || !_fixedScrollController.hasClients) return;
    if (_fixedScrollController.positions.length != 1) return;
    final pos = _fixedScrollController.position;
    final nextCanScroll = pos.maxScrollExtent > 0.5;
    final nextAtBottom =
        nextCanScroll && pos.pixels >= pos.maxScrollExtent - 1.5;
    if (nextCanScroll != _canScroll || nextAtBottom != _isAtBottom) {
      setState(() {
        _canScroll = nextCanScroll;
        _isAtBottom = nextAtBottom;
      });
    }
  }

  void _scheduleScrollSync({bool resetToTop = false}) {
    if (_scrollSyncScheduled && !resetToTop) return;
    _scrollSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollSyncScheduled = false;
      if (!mounted) return;
      if (resetToTop &&
          _fixedScrollController.hasClients &&
          _fixedScrollController.positions.length == 1 &&
          _fixedScrollController.offset != 0.0) {
        _fixedScrollController.jumpTo(0.0);
      }
      _syncScrollIndicators();
    });
  }

  void _scheduleAnchorSync() {
    if (_anchorSyncScheduled || widget.uiState.popoverWord == null) return;
    _anchorSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _anchorSyncScheduled = false;
      _syncActiveWordAnchor();
    });
  }

  RenderBox? _overlayBox() {
    final overlay = Overlay.maybeOf(context);
    final renderObject = overlay?.context.findRenderObject();
    return renderObject is RenderBox && renderObject.hasSize
        ? renderObject
        : null;
  }

  Rect? _rectInOverlay(RenderBox box) {
    if (!box.hasSize) return null;
    final overlayBox = _overlayBox();
    final origin = box.localToGlobal(Offset.zero, ancestor: overlayBox);
    return origin & box.size;
  }

  void _syncActiveWordAnchor() {
    if (!mounted) return;
    final wordBox = _activeWordKey.currentContext?.findRenderObject();
    Rect? next;
    if (wordBox is RenderBox && wordBox.hasSize) {
      next = _rectInOverlay(wordBox);
    } else {
      final cardBox = _stageCardKey.currentContext?.findRenderObject();
      if (cardBox is RenderBox && cardBox.hasSize) {
        next = _rectInOverlay(cardBox);
      }
    }
    if (next == null) return;
    final prev = _anchorRect;
    if (prev == null ||
        (prev.left - next.left).abs() > 0.5 ||
        (prev.top - next.top).abs() > 0.5 ||
        (prev.width - next.width).abs() > 0.5 ||
        (prev.height - next.height).abs() > 0.5) {
      setState(() => _anchorRect = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final cue = widget.uiState.activeCue;
    final cuesEmpty = widget.uiState.launchRequest.cues.isEmpty;
    final showAnchoredPopover = widget.useAnchoredPopover ?? widget.isPhone;
    final showPopover =
        showAnchoredPopover && widget.uiState.popoverWord != null && cue != null;
    if (showPopover) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _syncActiveWordAnchor();
      });
    }
    final tracksScrollCues =
        widget.fixedFrame || widget.expandToSlot || widget.desktopInline;
    if (tracksScrollCues) {
      final cueChanged = cue?.index != _lastFixedCueIndex;
      _lastFixedCueIndex = cue?.index;
      _scheduleScrollSync(resetToTop: cueChanged);
    }
    final card = LayoutBuilder(
      builder: (context, cardConstraints) {
        final fillsSlot = widget.fixedFrame || widget.expandToSlot;
        final stageHeight = fillsSlot
            ? null
            : (widget.isPhone && cardConstraints.maxWidth < 300 ? null : 128.0);
        final usesSharedScrollCueFrame =
            fillsSlot || (widget.desktopInline && stageHeight != null);
        final content = cuesEmpty
            ? const _EmptySubtitleGuide()
            : widget.uiState.isSubtitleHidden
                ? Text(
                    '字幕已隐藏',
                    style: TextStyle(
                      color: tokens.textTertiary,
                      fontSize: 14,
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _InteractiveCueText(
                        text: cue?.text ?? '',
                        cueIndex: cue?.index,
                        subtitleRevision: ref.watch(
                          playerSubtitleRevisionProvider(
                            widget.uiState.launchRequest,
                          ),
                        ),
                        displayMode: widget.uiState.displayMode,
                        selectedWord: widget.uiState.selectedWord,
                        activeTokenKey: _activeWordKey,
                        activeTokenIndex: _activeTokenCueIndex == cue?.index
                            ? _activeTokenIndex
                            : null,
                        isPrimaryLanguageMismatch: widget
                            .uiState.launchRequest.isPrimaryLanguageMismatch,
                        compactPhone: widget.isPhone,
                        onTapWordAnchor: (word, anchorRect, tokenIndex) {
                          if (mounted) {
                            setState(() {
                              _anchorRect = anchorRect;
                              _activeTokenIndex = tokenIndex;
                              _activeTokenCueIndex = cue?.index;
                            });
                          }
                        },
                        onTapWord: (word) {
                          widget.controller.selectWord(word);
                          final hostCallback = widget.player.onTapWord;
                          if (hostCallback != null) {
                            hostCallback(word);
                            return;
                          }
                          // No host override: tapping a subtitle word speaks
                          // it immediately. The dictionary card's UK/US
                          // buttons remain for explicit accent switching.
                          final speaker =
                              ref.read(pronunciationSpeakerProvider);
                          final speakTarget = widget.uiState.launchRequest
                                  .isPrimaryLanguageMismatch
                              ? word
                              : ref.read(manualLemmaNormalizerProvider)(word);
                          unawaited(
                            speaker.speak(
                              speakTarget,
                              accent: PronunciationAccent.uk,
                            ),
                          );
                        },
                      ),
                      if (widget.uiState.displayMode ==
                              PlayerSubtitleDisplayMode.bilingual &&
                          (cue?.translation ?? '').isNotEmpty) ...<Widget>[
                        SizedBox(height: widget.isPhone ? 8 : 6),
                        if (widget.isPhone) ...<Widget>[
                          _DashedHorizontalDivider(
                            key: const ValueKey<String>(
                              'subtitle_bilingual_dashed_divider',
                            ),
                            color: tokens.borderSubtle,
                          ),
                          const SizedBox(height: 6),
                        ],
                        SizedBox(
                          width: double.infinity,
                          child: Text(
                            cue!.translation,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: tokens.textSecondary,
                              fontSize: widget.isPhone ? 13.5 : 13.0,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ],
                  );
        final isPlaceholder = cuesEmpty || widget.uiState.isSubtitleHidden;
        final scrollPad = widget.fixedFrame
            ? const EdgeInsets.fromLTRB(10, 10, 10, 12)
            : const EdgeInsets.fromLTRB(18, 12, 18, 12);
        final contentAlignment =
            ((widget.desktopInline || widget.fixedFrame) && !isPlaceholder) ||
                    _canScroll
                ? Alignment.topCenter
                : Alignment.center;
        final cardPadding = usesSharedScrollCueFrame
            ? EdgeInsets.zero
            : EdgeInsets.symmetric(
                horizontal: 18,
                vertical: stageHeight == null ? 16 : 12,
              );
        final bodyChild = usesSharedScrollCueFrame
            ? ClipRRect(
                borderRadius: BorderRadius.circular(tokens.cardRadius),
                child: LayoutBuilder(
                  builder: (context, inner) {
                    final minH = inner.maxHeight.isFinite
                        ? math.max(0.0, inner.maxHeight - scrollPad.vertical)
                        : 0.0;
                    final minW = inner.maxWidth.isFinite
                        ? math.max(0.0, inner.maxWidth - scrollPad.horizontal)
                        : 0.0;
                    return Stack(
                      children: <Widget>[
                        NotificationListener<ScrollMetricsNotification>(
                          onNotification: (_) {
                            _scheduleScrollSync();
                            if (showPopover) _scheduleAnchorSync();
                            return false;
                          },
                          child: NotificationListener<ScrollNotification>(
                            onNotification: (_) {
                              _syncScrollIndicators();
                              if (showPopover) _scheduleAnchorSync();
                              return false;
                            },
                            child: Scrollbar(
                              controller: _fixedScrollController,
                              child: SingleChildScrollView(
                                controller: _fixedScrollController,
                                padding: scrollPad,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minHeight: minH,
                                    minWidth: minW,
                                  ),
                                  child: Align(
                                    alignment: contentAlignment,
                                    child: content,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (_canScroll && !_isAtBottom)
                          Positioned(
                            key: const ValueKey<String>('subtitle_scroll_fade'),
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: 34,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    stops: const <double>[0.0, 0.55, 1.0],
                                    colors: <Color>[
                                      tokens.bgSurface.withValues(alpha: 0.0),
                                      tokens.bgSurface.withValues(alpha: 0.88),
                                      tokens.bgSurface,
                                    ],
                                  ),
                                ),
                                child: Align(
                                  alignment: Alignment.bottomRight,
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      0,
                                      0,
                                      10,
                                      4,
                                    ),
                                    child: DecoratedBox(
                                      key: const ValueKey<String>(
                                        'subtitle_scroll_hint_pill',
                                      ),
                                      decoration: BoxDecoration(
                                        color: tokens.bgElevated,
                                        borderRadius: BorderRadius.circular(
                                          tokens.pillRadius,
                                        ),
                                        border: Border.fromBorderSide(
                                          tokens.subtleBorderSide,
                                        ),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1,
                                        ),
                                        child: Text(
                                          '内部滚动 ↕ · 点词保留',
                                          style: TextStyle(
                                            color: tokens.textSecondary,
                                            fontFamily: tokens.monoFontFamily,
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              )
            : (stageHeight == null
                ? content
                : Scrollbar(child: SingleChildScrollView(child: content)));

        return GestureDetector(
          key: const ValueKey<String>('player_subtitle_stage'),
      onTap: () {
        if (cuesEmpty && widget.onOpenTrackManager != null) {
          widget.onOpenTrackManager!.call();
          return;
        }
        widget.controller.clearWordPopover();
      },
      // Right-clicking the subtitle card is the non-visual shortcut to the
      // track manager; it never competes with word taps or double-taps.
      onSecondaryTap: widget.onOpenTrackManager,
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity < -150) {
          widget.controller.stepCue(1);
        } else if (velocity > 150) {
          widget.controller.stepCue(-1);
        }
      },
      // On phones this card lives inside a vertical ScrollView. Let that
      // scroll gesture win instead of claiming the arena and appearing frozen.
      onVerticalDragEnd: widget.isPhone
          ? null
          : (details) {
              if ((details.primaryVelocity ?? 0).abs() > 150) {
                widget.controller.cycleDisplayMode();
              }
            },
      onLongPressStart: (_) => widget.controller.beginTempSlowSpeed(),
      onLongPressEnd: (_) => widget.controller.endTempSlowSpeed(),
      child: Container(
        // Lock inline subtitle card height so multi-line or bilingual cues
        // scroll inside instead of pushing/shrinking the video stage (#130).
        // On pinned phone portrait layouts (#262/#269), `fixedFrame` fills the
        // exact parent-allocated slot so bottom controls never shift.
        height: stageHeight,
        constraints: fillsSlot
            ? null
            : (stageHeight == null
                ? const BoxConstraints(minHeight: 116)
                : null),
        alignment: usesSharedScrollCueFrame ? null : Alignment.center,
        padding: cardPadding,
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          border: Border.fromBorderSide(tokens.subtleBorderSide),
          boxShadow: tokens.cardShadows,
        ),
        child: bodyChild,
      ),
        );
      },
    );

    if (!showAnchoredPopover) return card;
    final overlayBox = _overlayBox();
    final viewportSize = overlayBox?.size ?? MediaQuery.sizeOf(context);
    final safePadding = MediaQuery.paddingOf(context);
    final preferredWidth = (viewportSize.width - safePadding.left - safePadding.right - 24.0)
        .clamp(156.0, 300.0)
        .toDouble();
    final fallbackCardBox = _stageCardKey.currentContext?.findRenderObject();
    final effectiveAnchor = _anchorRect ??
        (fallbackCardBox is RenderBox && fallbackCardBox.hasSize
            ? _rectInOverlay(fallbackCardBox)
            : null);
    return OverlayPortal(
      controller: _popoverController,
      overlayChildBuilder: (_) {
        if (!showPopover || effectiveAnchor == null) {
          return const SizedBox.shrink();
        }
        final placement = computeAnchoredWordPopoverPlacement(
          anchorRect: effectiveAnchor,
          viewportSize: viewportSize,
          safePadding: safePadding,
          preferredWidth: preferredWidth,
        );
        return Stack(
          children: <Widget>[
            Positioned(
              left: placement.left,
              top: placement.top,
              bottom: placement.bottom,
              width: placement.width,
              child: AnchoredWordPopoverFrame(
                placement: placement,
                child: _PhoneWordPopover(
                  word: widget.uiState.popoverWord!,
                  onDismiss: widget.controller.clearWordPopover,
                  mediaId: widget.uiState.launchRequest.mediaId,
                  languageCode: ref.watch(playerActiveLibraryIdProvider).value,
                  isPrimaryLanguageMismatch:
                      widget.uiState.launchRequest.isPrimaryLanguageMismatch,
                  cue: cue,
                  maxWidth: placement.width,
                ),
              ),
            ),
          ],
        );
      },
      child: KeyedSubtree(
        key: _stageCardKey,
        child: card,
      ),
    );
  }
}

class _DashedHorizontalDivider extends StatelessWidget {
  const _DashedHorizontalDivider({
    super.key,
    required this.color,
  });

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 1.0,
      child: CustomPaint(
        painter: _DashedHorizontalDividerPainter(color: color),
      ),
    );
  }
}

class _DashedHorizontalDividerPainter extends CustomPainter {
  const _DashedHorizontalDividerPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const dashWidth = 4.0;
    const gapWidth = 3.0;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.0;
    var x = 0.0;
    while (x < size.width) {
      final endX = math.min(x + dashWidth, size.width);
      canvas.drawLine(Offset(x, 0.5), Offset(endX, 0.5), paint);
      x += dashWidth + gapWidth;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedHorizontalDividerPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _EmptySubtitleGuide extends StatelessWidget {
  const _EmptySubtitleGuide();

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Text(
      '当前资源尚未绑定字幕',
      textAlign: TextAlign.center,
      style: TextStyle(color: tokens.textTertiary, fontSize: 13),
    );
  }
}

class _InteractiveCueText extends ConsumerWidget {
  const _InteractiveCueText({
    required this.text,
    required this.displayMode,
    required this.selectedWord,
    required this.onTapWord,
    this.onTapWordAnchor,
    this.activeTokenKey,
    this.activeTokenIndex,
    this.cueIndex,
    this.subtitleRevision,
    this.isPrimaryLanguageMismatch = false,
    this.compactPhone = false,
  });

  final String text;
  final PlayerSubtitleDisplayMode displayMode;
  final String? selectedWord;
  final ValueChanged<String> onTapWord;
  final void Function(String word, Rect anchorRect, int tokenIndex)?
      onTapWordAnchor;
  final Key? activeTokenKey;
  final int? activeTokenIndex;
  final int? cueIndex;
  final SubtitleRevision? subtitleRevision;
  final bool isPrimaryLanguageMismatch;
  final bool compactPhone;

  static const double _cefrFontSize = 9.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = EchoStyleTokens.of(context);
    final cefrSlotHeight = math.max(
      10.0,
      MediaQuery.textScalerOf(context).scale(_cefrFontSize) + 1.5,
    );
    final activeLibraryId = ref.watch(playerActiveLibraryIdProvider);
    final prefs = ref.watch(vocabRecognitionPrefsProvider);
    final appearancePrefs = ref.watch(subtitleAppearancePrefsProvider);
    final cueAnalysis = ref.watch(
      playerCueAnalysisProvider((
        text: text,
        cueIndex: cueIndex,
        subtitleRevision: subtitleRevision,
        isPrimaryLanguageMismatch: isPrimaryLanguageMismatch,
        studyLanguage: activeLibraryId,
      )),
    );
    final cueGlossSnapshot = cueAnalysis.snapshot;
    final blindGlossAvailable = cueAnalysis.hasSnapshot;
    final analyzedTokens = cueAnalysis.tokens;
    final matchedGlossEntries = matchCueGlossEntriesForChunks(
      text: text,
      snapshot: cueGlossSnapshot,
    );

    final isBlind = displayMode == PlayerSubtitleDisplayMode.blind;
    final primaryFontSize = compactPhone ? 17.5 : 19.0;
    final primaryLineHeight = compactPhone ? (22.0 / 17.5) : 1.15;
    final blankSlotHeight = primaryFontSize * primaryLineHeight;

    var anchorKeyAssigned = false;

    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.start,
      spacing: 4,
      runSpacing: isBlind ? 6 : (compactPhone ? 5 : 3),
      children: List<Widget>.generate(analyzedTokens.length, (index) {
        final tok = analyzedTokens[index];
        final snapshotEntry = index < matchedGlossEntries.length
            ? matchedGlossEntries[index]
            : null;
        final isSelected = selectedWord != null &&
            tok.normalized.isNotEmpty &&
            tok.normalized == selectedWord!.toLowerCase();
        // Attach the single GlobalKey to at most one token occurrence so cues
        // with repeated words (e.g. "you ... you") never trigger a duplicate
        // GlobalKey exception (#290).
        final attachAnchorKey = !anchorKeyAssigned &&
            isSelected &&
            (activeTokenIndex == null || index == activeTokenIndex);
        if (attachAnchorKey) anchorKeyAssigned = true;
        final revealInBlind = !isPrimaryLanguageMismatch &&
            prefs.blindRevealUnfamiliarOnly &&
            (snapshotEntry != null ? snapshotEntry.isRevealed : tok.isUnfamiliar);
        final masked = displayMode == PlayerSubtitleDisplayMode.blind &&
            tok.isWord &&
            !revealInBlind;
        final highlighted = !isPrimaryLanguageMismatch &&
            !masked &&
            (snapshotEntry != null
                ? (snapshotEntry.isRevealed && prefs.highlightUnfamiliar)
                : tok.isUnfamiliar);
        final label = snapshotEntry != null
            ? (snapshotEntry.layer0Difficulty?.label ?? '')
            : (tok.cefr?.label ?? '');
        final surface = tok.surface;
        final parts = _splitTrailingPunctuation(surface);

        if (masked) {
          return Builder(
            builder: (tokenContext) => InkWell(
              key: attachAnchorKey ? activeTokenKey : null,
              onTap: tok.normalized.isEmpty
                  ? null
                  : () {
                      final box = tokenContext.findRenderObject();
                      if (box is RenderBox && box.hasSize && onTapWordAnchor != null) {
                        final overlay = Overlay.maybeOf(tokenContext);
                        final overlayObj = overlay?.context.findRenderObject();
                        final ancestor = overlayObj is RenderBox && overlayObj.hasSize
                            ? overlayObj
                            : null;
                        final rect = box.localToGlobal(Offset.zero, ancestor: ancestor) &
                            box.size;
                        onTapWordAnchor!(tok.normalized, rect, index);
                      }
                      onTapWord(tok.normalized);
                    },
              borderRadius: BorderRadius.circular(4),
              child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SizedBox(height: cefrSlotHeight),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: <Widget>[
                      Container(
                        width: (parts.word.length * (compactPhone ? 9.5 : 10.5))
                            .clamp(22.0, 140.0),
                        height: blankSlotHeight,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: tokens.textTertiary,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                      if (parts.punctuation.isNotEmpty)
                        Text(
                          parts.punctuation,
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontFamily: tokens.subtitleFontFamily,
                            fontSize: primaryFontSize,
                            fontWeight: FontWeight.w600,
                            height: primaryLineHeight,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          );
        }

        final hasCefrLabel = highlighted && label.isNotEmpty;
        final wordTextStyle = TextStyle(
          color: tokens.textPrimary,
          fontFamily: tokens.subtitleFontFamily,
          fontSize: primaryFontSize,
          fontWeight:
              highlighted || isSelected ? FontWeight.w600 : FontWeight.w500,
          height: primaryLineHeight,
        );

        Widget wordLine = Text(surface, style: wordTextStyle);
        EdgeInsets padding =
            const EdgeInsets.fromLTRB(2, 0, 2, 1.5);
        BoxDecoration? decoration;
        if (highlighted) {
          // Keep the active vocabulary skin (underline / brush / bracket)
          // visible after the word is tapped; selection only layers a tint.
          switch (tokens.vocabHighlightStyle) {
            case VocabHighlightStyle.underline:
              decoration = BoxDecoration(
                color: isSelected ? tokens.accentPrimarySoft : null,
                borderRadius: isSelected ? BorderRadius.circular(4) : null,
                border: Border(
                  bottom: BorderSide(color: tokens.accentAcoustic, width: 2),
                ),
              );
            case VocabHighlightStyle.brush:
              padding = const EdgeInsets.symmetric(horizontal: 4, vertical: 1);
              decoration = BoxDecoration(
                color: tokens.accentAcousticSoft,
                borderRadius: BorderRadius.circular(6),
                border: isSelected
                    ? Border.all(color: tokens.accentPrimary, width: 1.5)
                    : null,
              );
            case VocabHighlightStyle.bracket:
              padding = const EdgeInsets.symmetric(horizontal: 3, vertical: 1);
              decoration = BoxDecoration(
                color: tokens.bgElevated,
                border: Border.all(
                  color:
                      isSelected ? tokens.accentPrimary : tokens.borderSubtle,
                  width: isSelected ? 1.5 : 1,
                ),
                borderRadius: BorderRadius.circular(4),
              );
              wordLine = Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Text(
                    '[',
                    style: TextStyle(
                      color: tokens.accentAcoustic,
                      fontFamily: tokens.monoFontFamily,
                      fontSize: primaryFontSize - 2,
                      fontWeight: FontWeight.w600,
                      height: primaryLineHeight,
                    ),
                  ),
                  Text(surface, style: wordTextStyle),
                  Text(
                    ']',
                    style: TextStyle(
                      color: tokens.accentAcoustic,
                      fontFamily: tokens.monoFontFamily,
                      fontSize: primaryFontSize - 2,
                      fontWeight: FontWeight.w600,
                      height: primaryLineHeight,
                    ),
                  ),
                ],
              );
          }
        } else if (isSelected) {
          decoration = BoxDecoration(
            color: tokens.accentPrimarySoft,
            borderRadius: BorderRadius.circular(4),
          );
        }

        // Reserve real vertical headroom above every word so CEFR labels
        // (e.g. A2/B1) never escape the token bounds, clip at row 1, or
        // collide with the underline of the previous row (#262).
        final tokenButton = Builder(
          builder: (tokenContext) => InkWell(
            key: attachAnchorKey ? activeTokenKey : null,
            onTap: tok.normalized.isEmpty
                ? null
                : () {
                    final box = tokenContext.findRenderObject();
                    if (box is RenderBox && box.hasSize && onTapWordAnchor != null) {
                      final overlay = Overlay.maybeOf(tokenContext);
                      final overlayObj = overlay?.context.findRenderObject();
                      final ancestor = overlayObj is RenderBox && overlayObj.hasSize
                          ? overlayObj
                          : null;
                      final rect = box.localToGlobal(Offset.zero, ancestor: ancestor) &
                          box.size;
                      onTapWordAnchor!(tok.normalized, rect, index);
                    }
                    onTapWord(tok.normalized);
                  },
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: padding,
              decoration: decoration,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  SizedBox(
                    height: cefrSlotHeight,
                    child: hasCefrLabel
                        ? Text(
                            label,
                            maxLines: 1,
                            style: TextStyle(
                              color: tokens.accentAcoustic,
                              fontFamily: tokens.monoFontFamily,
                              fontSize: _cefrFontSize,
                              fontWeight: FontWeight.w700,
                              height: 1.0,
                            ),
                          )
                        : null,
                  ),
                  wordLine,
                ],
              ),
            ),
          ),
        );

        if (isBlind &&
            revealInBlind &&
            blindGlossAvailable &&
            appearancePrefs.blindShowGloss &&
            snapshotEntry != null &&
            snapshotEntry.isRevealed) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              tokenButton,
              BlindGlossHint(
                key: ValueKey<String>(
                  'blind_gloss_${blindGlossTokenKeySuffix(snapshotEntry, tok.normalized)}',
                ),
                entry: snapshotEntry,
                color: tokens.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w500,
                height: 1.2,
                topGap: 2,
              ),
            ],
          );
        }
        return tokenButton;
      }, growable: false),
    );
  }
}

({String word, String punctuation}) _splitTrailingPunctuation(String surface) {
  final match = RegExp(r'^(.*?)([.,!?;:]+)?$').firstMatch(surface);
  if (match == null) return (word: surface, punctuation: '');
  return (
    word: match.group(1) ?? surface,
    punctuation: match.group(2) ?? '',
  );
}

class _PhoneWordPopover extends ConsumerWidget {
  const _PhoneWordPopover({
    required this.word,
    required this.onDismiss,
    required this.mediaId,
    required this.languageCode,
    required this.cue,
    required this.maxWidth,
    this.isPrimaryLanguageMismatch = false,
  });

  final String word;
  final VoidCallback onDismiss;
  final String mediaId;
  final String languageCode;
  final PlayerCueItem cue;
  final double maxWidth;
  final bool isPrimaryLanguageMismatch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = EchoStyleTokens.of(context);
    final speaker = ref.watch(pronunciationSpeakerProvider);
    final profileService = ref.watch(languageProfileServiceProvider);
    final activeLibraryId = ref.watch(playerActiveLibraryIdProvider);
    final ManualWordLookupView? view = isPrimaryLanguageMismatch
        ? ManualWordLookupView(
            status: ManualWordLookupStatus.mismatch,
            lemma: word,
            studyLanguage: activeLibraryId,
          )
        : ref
            .watch(
              manualWordLookupProvider(
                (
                  studyLanguage: activeLibraryId,
                  surfaceWord: word,
                  isMismatch: isPrimaryLanguageMismatch,
                ),
              ),
            )
            .when(
              data: (data) => data,
              loading: () => null,
              error: (_, __) => ManualWordLookupView(
                status: ManualWordLookupStatus.unavailable,
                lemma: word,
                studyLanguage: activeLibraryId,
                unavailableMessage: '当前学习语种离线词典暂不可用',
              ),
            );
    final isLoading = view == null;
    final isUnavailable = view?.isUnavailable ?? false;
    final activeLanguageCode =
        view?.studyLanguage.value ?? activeLibraryId.value;
    final displayLemma = view?.lemma ?? word;
    final displayCefr =
        (!isPrimaryLanguageMismatch && !isUnavailable) ? view?.cefrLevel : null;
    final displayMeaning = isLoading
        ? '正在查询词典…'
        : view.isMismatch
            ? '主字幕语种与当前学习语库不匹配，已暂停词汇分析与新建闪卡'
            : view.isUnavailable
                ? (view.unavailableMessage ?? '当前学习语种离线词典暂不可用')
                : view.isFound
                    ? view.meaningPrimary
                    : '离线词库暂无详释';
    final canSaveFlashcard =
        !isLoading && !isPrimaryLanguageMismatch && !isUnavailable;
    final savedFlashcard = !canSaveFlashcard
        ? false
        : (ref
                .watch(
                  wordFlashcardSavedProvider(
                    (languageCode: activeLanguageCode, lemma: displayLemma),
                  ),
                )
                .valueOrNull ??
            false);
    final isUltraNarrow = maxWidth < 210;
    final showIpa = maxWidth >= 235;
    final ukIpa = view?.isFound == true ? view!.ipaUk.trim() : '';
    final usIpa = view?.isFound == true ? view!.ipaUs.trim() : '';
    final ukLabel = showIpa && ukIpa.isNotEmpty ? 'UK $ukIpa' : 'UK';
    final usLabel = showIpa && usIpa.isNotEmpty ? 'US $usIpa' : 'US';
    final posLabel = view?.isFound == true ? view!.pos.trim() : '';
    final enGloss = view?.isFound == true ? view!.meaningEn.trim() : '';

    final accentChipStyle = OutlinedButton.styleFrom(
      padding: EdgeInsets.symmetric(
        horizontal: isUltraNarrow ? 7 : 9,
        vertical: 5,
      ),
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: tokens.textPrimary,
      backgroundColor: tokens.bgElevated,
      side: BorderSide.none,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.pillRadius),
      ),
    );

    return Container(
      key: const ValueKey<String>('player_word_popover'),
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        isUltraNarrow ? 10 : 14,
        isUltraNarrow ? 10 : 12,
        isUltraNarrow ? 10 : 14,
        isUltraNarrow ? 10 : 12,
      ),
      color: tokens.bgSurface,
      child: Material(
        color: Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          displayLemma,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontSize: isUltraNarrow ? 14 : 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      if (displayCefr != null) ...<Widget>[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.accentAcousticSoft,
                            borderRadius:
                                BorderRadius.circular(tokens.pillRadius),
                          ),
                          child: Text(
                            displayCefr.label,
                            style: TextStyle(
                              color: tokens.accentAcoustic,
                              fontFamily: tokens.monoFontFamily,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (!isUltraNarrow) ...<Widget>[
                  const SizedBox(width: 6),
                  EchoNavButton.close(
                    size: 26,
                    iconSize: 12,
                    onPressed: onDismiss,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                OutlinedButton.icon(
                  key: const ValueKey<String>('phone_pronounce_uk_btn'),
                  onPressed: () => unawaited(
                    speaker.speak(displayLemma, accent: PronunciationAccent.uk),
                  ),
                  style: accentChipStyle,
                  icon: EchoV6Icon(
                    EchoV6IconKind.vol,
                    size: 12,
                    color: tokens.textSecondary,
                  ),
                  label: Text(
                    ukLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: tokens.monoFontFamily,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('phone_pronounce_us_btn'),
                  onPressed: () => unawaited(
                    speaker.speak(displayLemma, accent: PronunciationAccent.us),
                  ),
                  style: accentChipStyle,
                  icon: EchoV6Icon(
                    EchoV6IconKind.vol,
                    size: 12,
                    color: tokens.textSecondary,
                  ),
                  label: Text(
                    usLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: tokens.monoFontFamily,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text.rich(
                      TextSpan(
                        children: <InlineSpan>[
                          if (posLabel.isNotEmpty)
                            TextSpan(
                              text: '$posLabel  ',
                              style: TextStyle(
                                color: tokens.accentPrimary,
                                fontFamily: tokens.monoFontFamily,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          TextSpan(
                            text: displayMeaning,
                            style: TextStyle(
                              color: tokens.textPrimary,
                              fontSize: isUltraNarrow ? 12 : 13,
                              fontWeight: FontWeight.w500,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (enGloss.isNotEmpty && !isUltraNarrow) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        enGloss,
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 11.5,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: Tooltip(
                message: isPrimaryLanguageMismatch
                    ? '主字幕语种与当前学习语库不匹配，已暂停新建闪卡'
                    : (isUnavailable ? (view?.unavailableMessage ?? '') : ''),
                child: FilledButton(
                  key: const ValueKey<String>('phone_add_word_flashcard_btn'),
                  onPressed: !canSaveFlashcard
                      ? null
                      : () async {
                          if (profileService == null) {
                            showEchoToast(
                              context,
                              '当前环境未挂载闪卡仓库',
                              isError: true,
                            );
                            return;
                          }
                          final result = savedFlashcard
                              ? await profileService.deleteWordFromFlashcard(
                                  languageCode: activeLanguageCode,
                                  lemma: displayLemma,
                                )
                              : await saveManualWordFlashcard(
                                  profileService: profileService,
                                  view: view,
                                  contextSentence: cue.text,
                                  contextTrans: cue.translation,
                                  mediaId: mediaId,
                                  timestampMs: cue.startMs,
                                );
                          if (!context.mounted) return;
                          if (result.isOk) {
                            ref.invalidate(
                              wordFlashcardSavedProvider(
                                (
                                  languageCode: activeLanguageCode,
                                  lemma: displayLemma,
                                ),
                              ),
                            );
                          }
                          showEchoToast(
                            context,
                            result.isOk
                                ? (savedFlashcard
                                    ? '已移出闪卡：$displayLemma'
                                    : '已加入闪卡：$displayLemma')
                                : result.errorOrNull!.message,
                            isError: result.isErr,
                          );
                        },
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: savedFlashcard
                        ? tokens.dangerSoft
                        : tokens.accentPrimary,
                    foregroundColor:
                        savedFlashcard ? tokens.danger : tokens.onAccentPrimary,
                    disabledBackgroundColor: tokens.bgElevated,
                    disabledForegroundColor: tokens.textTertiary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(tokens.controlRadius),
                    ),
                  ),
                  child: Text(
                    isPrimaryLanguageMismatch
                        ? '已暂停加入闪卡'
                        : isUnavailable
                            ? '词典暂不可用'
                            : (savedFlashcard ? '移出闪卡' : '+ 加入闪卡'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayerBottomArea extends StatelessWidget {
  const _PlayerBottomArea({
    required this.uiState,
    required this.controller,
    this.onOpenTrackManager,
    this.onOpenSentenceStudy,
    this.onOpenTranscript,
  });

  final PlayerUiState uiState;
  final IntensivePlayerController controller;
  final VoidCallback? onOpenTrackManager;
  final VoidCallback? onOpenSentenceStudy;
  final VoidCallback? onOpenTranscript;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final infoButton = _RoundActionButton(
      key: const ValueKey<String>('player_sentence_info_btn'),
      size: 40,
      background: tokens.bgSurface,
      border: tokens.borderSubtle,
      onPressed: onOpenSentenceStudy,
      child: EchoV6Icon(
        EchoV6IconKind.info,
        size: 16,
        color: tokens.textPrimary,
      ),
    );
    final shadow = uiState.shadowingState;
    final isComparingOriginal =
        shadow.comparisonTarget == ShadowComparisonTarget.originalCue;
    final isComparingSelf =
        shadow.comparisonTarget == ShadowComparisonTarget.selfRecording;
    final isComparing = isComparingOriginal || isComparingSelf;
    final showWaveform = shadow.isRecording || isComparing;
    final activeTake = shadow.takeForCue(uiState.activeCueIndex);
    final waveBars = isComparingSelf
        ? (activeTake?.waveformBars ?? const <double>[])
        : (shadow.isRecording ? shadow.liveBars : const <double>[]);
    final micBackground = shadow.isRecording
        ? tokens.danger
        : (isComparingOriginal
            ? tokens.accentPrimary
            : (isComparingSelf ? tokens.danger : tokens.accentPrimary));
    final micButton = _RoundActionButton(
      key: const ValueKey<String>('player_shadow_toggle_btn'),
      size: 48,
      background: micBackground,
      onPressed: () => unawaited(controller.toggleShadowRecording()),
      child: showWaveform
          ? EchoLiveWaveBars(
              key: const ValueKey<String>('player_recording_waveform'),
              color: tokens.onAccentPrimary,
              bars: waveBars,
              isPlaybackPulse: isComparing,
            )
          : EchoV6Icon(
              EchoV6IconKind.mic,
              size: 18,
              color: tokens.onAccentPrimary,
            ),
    );
    final bookmarkButton = _RoundActionButton(
      key: const ValueKey<String>('player_bookmark_btn'),
      size: 40,
      background: tokens.bgSurface,
      border: tokens.borderSubtle,
      onPressed: controller.toggleCurrentCueBookmark,
      child: EchoV6Icon(
        uiState.isCurrentCueBookmarked
            ? EchoV6IconKind.bookmarkOn
            : EchoV6IconKind.bookmark,
        size: 16,
        color: uiState.isCurrentCueBookmarked
            ? tokens.accentPrimary
            : tokens.textPrimary,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        LayoutBuilder(
          builder: (context, constraints) {
            final transcriptPill = onOpenTranscript == null
                ? null
                : Material(
                    color: tokens.bgSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(tokens.pillRadius),
                      side: tokens.subtleBorderSide,
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: const ValueKey<String>(
                        'phone_transcript_floating_btn',
                      ),
                      onTap: onOpenTranscript,
                      borderRadius: BorderRadius.circular(tokens.pillRadius),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        child: Text(
                          '字幕流',
                          style: TextStyle(
                            color: tokens.textSecondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  );

            if (transcriptPill != null && constraints.maxWidth >= 310) {
              return SizedBox(
                height: 48,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        infoButton,
                        const SizedBox(width: 22),
                        micButton,
                        const SizedBox(width: 22),
                        bookmarkButton,
                      ],
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: transcriptPill,
                    ),
                  ],
                ),
              );
            }

            if (constraints.maxWidth < 280) {
              return Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: <Widget>[
                  infoButton,
                  micButton,
                  bookmarkButton,
                  if (transcriptPill != null) transcriptPill,
                ],
              );
            }
            if (transcriptPill != null) {
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: <Widget>[
                  infoButton,
                  micButton,
                  bookmarkButton,
                  transcriptPill,
                ],
              );
            }
            return Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                infoButton,
                const SizedBox(width: 28),
                micButton,
                const SizedBox(width: 28),
                bookmarkButton,
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        DecoratedBox(
          key: const ValueKey<String>('player_control_dock'),
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            borderRadius: BorderRadius.circular(tokens.cardRadius),
            border: Border.fromBorderSide(tokens.subtleBorderSide),
            boxShadow: tokens.cardShadows,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: _DockButton(
                    key: const ValueKey<String>('player_loop_btn'),
                    onPressed: controller.toggleSingleCueLoop,
                    color: uiState.cueLoopMode != PlayerCueLoopMode.off
                        ? tokens.accentPrimary
                        : tokens.textSecondary,
                    child: EchoV6Icon(
                      EchoV6IconKind.loop,
                      size: 16,
                      color: uiState.cueLoopMode != PlayerCueLoopMode.off
                          ? tokens.accentPrimary
                          : tokens.textSecondary,
                    ),
                  ),
                ),
                Expanded(
                  child: _DockButton(
                    key: const ValueKey<String>('player_sub_hide_btn'),
                    onPressed: controller.toggleSubtitleHidden,
                    color: uiState.isSubtitleHidden
                        ? tokens.accentAcoustic
                        : tokens.textSecondary,
                    child: EchoV6Icon(
                      uiState.isSubtitleHidden
                          ? EchoV6IconKind.eyeOff
                          : EchoV6IconKind.eye,
                      size: 16,
                      color: uiState.isSubtitleHidden
                          ? tokens.accentAcoustic
                          : tokens.textSecondary,
                    ),
                  ),
                ),
                Expanded(
                  child: _DockButton(
                    key: const ValueKey<String>('player_sub_mode_btn'),
                    onPressed: controller.cycleDisplayMode,
                    color: tokens.textPrimary,
                    child: Text(
                      uiState.displayMode.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: _DockButton(
                    key: const ValueKey<String>('player_subtitle_mgr_btn'),
                    semanticLabel: '字幕设置',
                    onPressed: onOpenTrackManager,
                    color: onOpenTrackManager == null
                        ? tokens.textTertiary
                        : tokens.textSecondary,
                    child: EchoV6Icon(
                      EchoV6IconKind.subtitles,
                      size: 16,
                      color: onOpenTrackManager == null
                          ? tokens.textTertiary
                          : tokens.textSecondary,
                    ),
                  ),
                ),
                Expanded(
                  child: _DockButton(
                    key: const ValueKey<String>('player_clipper_toggle_btn'),
                    semanticLabel: '打开切片器',
                    onPressed: controller.toggleClipperExpanded,
                    color: tokens.textSecondary,
                    child: EchoV6Icon(
                      EchoV6IconKind.slice,
                      size: 16,
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
                Expanded(
                  child: PopupMenuButton<double>(
                    key: const ValueKey<String>('player_rate_menu'),
                    tooltip: '播放速度',
                    padding: EdgeInsets.zero,
                    onSelected: (rate) => unawaited(controller.setSpeed(rate)),
                    itemBuilder: (_) => const <double>[0.5, 1.0, 1.2, 1.5, 2.0]
                        .map(
                          (rate) => PopupMenuItem<double>(
                            value: rate,
                            child: Text('${rate.toStringAsFixed(1)}x'),
                          ),
                        )
                        .toList(growable: false),
                    child: SizedBox(
                      height: 36,
                      width: double.infinity,
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${uiState.playback.rate.toStringAsFixed(1)}x',
                            style: TextStyle(
                              color: tokens.textSecondary,
                              fontFamily: tokens.monoFontFamily,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _RoundActionButton extends StatelessWidget {
  const _RoundActionButton({
    super.key,
    required this.size,
    required this.background,
    required this.onPressed,
    required this.child,
    this.border,
  });

  final double size;
  final Color background;
  final Color? border;
  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Material(
      color: background,
      shape: CircleBorder(
        side: border == null
            ? BorderSide.none
            : BorderSide(color: border!, width: tokens.borderWidth),
      ),
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: SizedBox.square(
          dimension: size,
          child: Center(child: child),
        ),
      ),
    );
  }
}

class _DockButton extends StatelessWidget {
  const _DockButton({
    super.key,
    required this.onPressed,
    required this.child,
    required this.color,
    this.semanticLabel,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final Color color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      onTap: onPressed,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          height: 36,
          child: Center(
              child:
                  IconTheme(data: IconThemeData(color: color), child: child)),
        ),
      ),
    );
  }
}

class _DictionaryInspectorCard extends ConsumerWidget {
  const _DictionaryInspectorCard({
    required this.uiState,
    this.customBuilder,
  });

  final PlayerUiState uiState;
  final Widget Function(
    BuildContext context,
    String? selectedWord,
    PlayerCueItem? cue,
  )? customBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = EchoStyleTokens.of(context);
    if (customBuilder != null) {
      return customBuilder!(context, uiState.selectedWord, uiState.activeCue);
    }

    final selected = uiState.selectedWord;
    final isMismatch = uiState.launchRequest.isPrimaryLanguageMismatch;
    final speaker = ref.watch(pronunciationSpeakerProvider);
    final profileService = ref.watch(languageProfileServiceProvider);
    final activeLevel = ref.watch(activeCefrLevelProvider);
    final activeLibraryId = ref.watch(playerActiveLibraryIdProvider);
    final ManualWordLookupView? view = selected == null
        ? null
        : isMismatch
            ? ManualWordLookupView(
                status: ManualWordLookupStatus.mismatch,
                lemma: selected,
                studyLanguage: activeLibraryId,
              )
            : ref
                .watch(
                  manualWordLookupProvider(
                    (
                      studyLanguage: activeLibraryId,
                      surfaceWord: selected,
                      isMismatch: isMismatch,
                    ),
                  ),
                )
                .when(
                  data: (data) => data,
                  loading: () => null,
                  error: (_, __) => ManualWordLookupView(
                    status: ManualWordLookupStatus.unavailable,
                    lemma: selected,
                    studyLanguage: activeLibraryId,
                    unavailableMessage: '当前学习语种离线词典暂不可用',
                  ),
                );
    final isLoading = selected != null && view == null;
    final isUnavailable = view?.isUnavailable ?? false;
    final languageCode = view?.studyLanguage.value ?? activeLibraryId.value;
    final displayLemma = view?.lemma ?? selected;
    final displayCefr = selected == null
        ? activeLevel
        : (!isMismatch && !isUnavailable ? view?.cefrLevel : null);
    final displayPos = view?.isFound == true
        ? view!.pos.trim()
        : (view?.isNotFound == true ? 'word' : '');
    final displayMeaning = isLoading
        ? '正在查询词典…'
        : view?.isMismatch == true
            ? '主字幕语种与当前学习语库不匹配，已暂停词汇分析与新建闪卡'
            : isUnavailable
                ? (view?.unavailableMessage ?? '当前学习语种离线词典暂不可用')
                : view?.isFound == true
                    ? view!.meaningPrimary
                    : '离线词库暂无详释';
    final canSaveFlashcard =
        selected != null && !isLoading && !isMismatch && !isUnavailable;
    final savedFlashcard = (!canSaveFlashcard || displayLemma == null)
        ? false
        : (ref
                .watch(
                  wordFlashcardSavedProvider(
                    (languageCode: languageCode, lemma: displayLemma),
                  ),
                )
                .valueOrNull ??
            false);
    final compactButtonStyle = OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: tokens.textPrimary,
      backgroundColor: tokens.bgElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.pillRadius),
        side: tokens.subtleBorderSide,
      ),
    );

    return Container(
      key: const ValueKey<String>('player_dict_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        border: Border.fromBorderSide(tokens.subtleBorderSide),
        boxShadow: tokens.cardShadows,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '词典精析',
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (displayCefr != null)
                Text(
                  displayCefr.label,
                  style: TextStyle(
                    color: tokens.accentAcoustic,
                    fontFamily: tokens.monoFontFamily,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 9),
          if (selected == null || displayLemma == null)
            Text(
              '点击字幕中的任意单词查看释义与双口音发音',
              style: TextStyle(color: tokens.textSecondary, fontSize: 12),
            )
          else ...<Widget>[
            Text(
              displayLemma,
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                OutlinedButton.icon(
                  key: const ValueKey<String>('pronounce_uk_btn'),
                  onPressed: () => unawaited(
                    speaker.speak(displayLemma, accent: PronunciationAccent.uk),
                  ),
                  style: compactButtonStyle,
                  icon: EchoV6Icon(
                    EchoV6IconKind.vol,
                    size: 13,
                    color: tokens.textSecondary,
                  ),
                  label: const Text('UK'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('pronounce_us_btn'),
                  onPressed: () => unawaited(
                    speaker.speak(displayLemma, accent: PronunciationAccent.us),
                  ),
                  style: compactButtonStyle,
                  icon: EchoV6Icon(
                    EchoV6IconKind.vol,
                    size: 13,
                    color: tokens.textSecondary,
                  ),
                  label: const Text('US'),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              displayPos.isEmpty
                  ? displayMeaning
                  : '$displayPos $displayMeaning',
              style: TextStyle(color: tokens.textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: Tooltip(
                message: isMismatch
                    ? '主字幕语种与当前学习语库不匹配，已暂停新建闪卡'
                    : (isUnavailable ? (view?.unavailableMessage ?? '') : ''),
                child: FilledButton(
                  key: const ValueKey<String>('add_word_flashcard_btn'),
                  onPressed: !canSaveFlashcard
                      ? null
                      : () async {
                          if (profileService == null) {
                            showEchoToast(
                              context,
                              '当前环境未挂载闪卡仓库',
                              tone: EchoToastTone.warning,
                            );
                            return;
                          }
                          final result = savedFlashcard
                              ? await profileService.deleteWordFromFlashcard(
                                  languageCode: languageCode,
                                  lemma: displayLemma,
                                )
                              : await saveManualWordFlashcard(
                                  profileService: profileService,
                                  view: view!,
                                  contextSentence: uiState.activeCue?.text,
                                  contextTrans: uiState.activeCue?.translation,
                                  mediaId: uiState.launchRequest.mediaId,
                                  timestampMs: uiState.activeCue?.startMs,
                                );
                          if (!context.mounted) return;
                          if (result.isOk) {
                            ref.invalidate(
                              wordFlashcardSavedProvider(
                                (
                                  languageCode: languageCode,
                                  lemma: displayLemma,
                                ),
                              ),
                            );
                          }
                          showEchoToast(
                            context,
                            result.isOk
                                ? (savedFlashcard
                                    ? '已删除单词闪卡：$displayLemma'
                                    : '已收入单词闪卡：$displayLemma')
                                : result.errorOrNull!.message,
                            tone: result.isOk
                                ? EchoToastTone.success
                                : EchoToastTone.error,
                          );
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: savedFlashcard
                        ? tokens.dangerSoft
                        : tokens.accentPrimary,
                    foregroundColor:
                        savedFlashcard ? tokens.danger : tokens.onAccentPrimary,
                    disabledBackgroundColor: tokens.bgElevated,
                    disabledForegroundColor: tokens.textTertiary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(tokens.controlRadius),
                    ),
                  ),
                  child: Text(
                    isMismatch
                        ? '已暂停收入闪卡'
                        : isUnavailable
                            ? '词典暂不可用'
                            : (savedFlashcard ? '删除闪卡' : '+ 收入闪卡'),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SyncedTranscriptCard extends StatefulWidget {
  const _SyncedTranscriptCard({
    required this.cues,
    required this.activeIndex,
    required this.onTapCue,
  });

  final List<PlayerCueItem> cues;
  final int activeIndex;
  final ValueChanged<int> onTapCue;

  @override
  State<_SyncedTranscriptCard> createState() => _SyncedTranscriptCardState();
}

class _SyncedTranscriptCardState extends State<_SyncedTranscriptCard> {
  static const double _textRowExtent = 56;
  static const double _translationRowExtent = 74;
  static const double _separatorExtent = 1;

  final ScrollController _controller = ScrollController();
  int _lastRevealedIndex = -1;

  /// While the user scrolls the transcript by hand (drag or wheel) we stop
  /// auto-following until playback actually advances to another cue.
  bool _userScrolling = false;

  @override
  void initState() {
    super.initState();
    _scheduleReveal(initial: true);
  }

  @override
  void didUpdateWidget(covariant _SyncedTranscriptCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeIndex != widget.activeIndex ||
        oldWidget.cues.length != widget.cues.length) {
      // A new cue arrived: resume following it.
      _userScrolling = false;
      _lastRevealedIndex = -1;
      _scheduleReveal();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _beginManualScroll() {
    _userScrolling = true;
  }

  double _extentAt(int index) {
    final cue = widget.cues[index];
    return cue.translation.isEmpty ? _textRowExtent : _translationRowExtent;
  }

  double _offsetForIndex(int index) {
    var offset = 0.0;
    for (var i = 0; i < index; i++) {
      offset += _extentAt(i);
    }
    return offset;
  }

  void _scheduleReveal({bool initial = false}) {
    if (!initial && _userScrolling) return;
    final index = widget.activeIndex;
    if (index < 0 || index >= widget.cues.length) return;
    if (!initial && index == _lastRevealedIndex) return;
    _lastRevealedIndex = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _userScrolling) return;
      if (!_controller.hasClients) {
        _lastRevealedIndex = -1;
        return;
      }
      if (index >= widget.cues.length) return;
      final position = _controller.position;
      final itemStart = _offsetForIndex(index);
      final itemEnd = itemStart + _extentAt(index);
      final viewport = position.viewportDimension;
      final current = position.pixels;
      // Already comfortably inside the visible window: don't jitter.
      if (itemStart >= current + viewport * 0.12 &&
          itemEnd <= current + viewport * 0.88) {
        return;
      }
      final target = (itemStart - viewport * 0.32)
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      if ((target - current).abs() < 0.5) return;
      _controller.animateTo(
        target,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final cues = widget.cues;
    final activeIndex = widget.activeIndex;
    return Container(
      key: const ValueKey<String>('player_transcript_card'),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        border: Border.fromBorderSide(tokens.subtleBorderSide),
        boxShadow: tokens.cardShadows,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            decoration: BoxDecoration(
              border: Border(bottom: tokens.subtleBorderSide),
            ),
            child: Text(
              '同步字幕流',
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: cues.isEmpty
                ? Center(
                    child: Text(
                      '暂无字幕轨道',
                      style: TextStyle(color: tokens.textTertiary),
                    ),
                  )
                : Listener(
                    onPointerDown: (_) => _beginManualScroll(),
                    onPointerSignal: (event) {
                      if (event is PointerScrollEvent) {
                        _beginManualScroll();
                      }
                    },
                    child: Scrollbar(
                      controller: _controller,
                      child: ListView.builder(
                        key: const ValueKey<String>('player_transcript_list'),
                        controller: _controller,
                        padding: EdgeInsets.zero,
                        // Fixed per-row extents keep 1000+ cue tracks cheap to
                        // lay out and allow deterministic active-cue reveal.
                        itemExtentBuilder: (index, _) => _extentAt(index),
                        itemCount: cues.length,
                        itemBuilder: (_, index) {
                          final cue = cues[index];
                          final active = index == activeIndex;
                          return RepaintBoundary(
                            child: Stack(
                              children: <Widget>[
                                if (active)
                                  Positioned(
                                    left: 0,
                                    top: 0,
                                    bottom: 0,
                                    child: SizedBox(
                                      width: 2.5,
                                      child: ColoredBox(
                                        color: tokens.accentPrimary,
                                      ),
                                    ),
                                  ),
                                Material(
                                  color: active
                                      ? tokens.accentPrimarySoft
                                      : tokens.bgSurface,
                                  child: InkWell(
                                    key: ValueKey<String>(
                                      'player_cue_row_$index',
                                    ),
                                    onTap: () => widget.onTapCue(index),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        border: Border(
                                          bottom: BorderSide(
                                            color: tokens.borderSubtle,
                                            width: _separatorExtent,
                                          ),
                                        ),
                                      ),
                                      padding: const EdgeInsets.fromLTRB(
                                        14,
                                        10,
                                        12,
                                        10,
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: <Widget>[
                                                Text(
                                                  cue.text,
                                                  maxLines:
                                                      cue.translation.isEmpty
                                                          ? 2
                                                          : 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: tokens.textPrimary,
                                                    fontSize: 12.5,
                                                    height: 1.3,
                                                    fontWeight: active
                                                        ? FontWeight.w600
                                                        : FontWeight.w400,
                                                  ),
                                                ),
                                                if (cue.translation
                                                    .isNotEmpty) ...<Widget>[
                                                  const SizedBox(height: 3),
                                                  Text(
                                                    cue.translation,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color:
                                                          tokens.textSecondary,
                                                      fontSize: 11,
                                                      height: 1.25,
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            _fmtDur(
                                              Duration(
                                                milliseconds: cue.startMs,
                                              ),
                                            ),
                                            style: TextStyle(
                                              color: tokens.textTertiary,
                                              fontFamily: tokens.monoFontFamily,
                                              fontSize: 10,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
