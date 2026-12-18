import 'dart:async';

import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'magnetic_clipper_panel.dart';
import 'media_kit_engine_adapter.dart';
import 'online_subtitle_search_dialog.dart';
import 'player_models.dart';
import 'player_providers.dart';
import 'sentence_study_sheet.dart';
import 'subtitle_track_manager_sheet.dart';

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
    this.onOpenLocalSubtitleImport,
    this.onOpenOnlineSubtitleNotice,
    this.onOpenAiSubtitleNotice,
    this.onTrackUpdated,
    this.onTapWord,
    this.customWordLookupBuilder,
  });

  final PlayerLaunchRequest request;
  final VoidCallback onBack;
  final VoidCallback? onOpenTrackManager;
  final VoidCallback? onOpenLocalSubtitleImport;
  final VoidCallback? onOpenOnlineSubtitleNotice;
  final VoidCallback? onOpenAiSubtitleNotice;
  final ValueChanged<AlignedSubtitleTrack>? onTrackUpdated;
  final ValueChanged<String>? onTapWord;
  final Widget Function(
    BuildContext context,
    String? selectedWord,
    PlayerCueItem? cue,
  )? customWordLookupBuilder;

  @override
  ConsumerState<IntensivePlayerView> createState() =>
      _IntensivePlayerViewState();
}

class _IntensivePlayerViewState extends ConsumerState<IntensivePlayerView> {
  final FocusNode _shortcutFocusNode = FocusNode(debugLabel: 'player_focus');

  @override
  void dispose() {
    _shortcutFocusNode.dispose();
    super.dispose();
  }

  void _showSnack(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openSentenceStudy(PlayerUiState uiState) async {
    final cue = uiState.activeCue;
    if (cue == null) return;
    final tokens = EchoStyleTokens.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: tokens.bgCanvas,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(tokens.sheetRadius),
        ),
      ),
      builder: (_) => SentenceStudySheet(
        cue: cue,
        mediaId: uiState.launchRequest.mediaId,
        languageCode: uiState.launchRequest.primaryLanguageCode ?? 'en',
      ),
    );
  }

  void _applyAlignedTrack(
    IntensivePlayerController controller,
    PlayerLaunchRequest currentRequest,
    AlignedSubtitleTrack aligned,
  ) {
    controller.updateCues(
      PlayerLaunchRequest(
        mediaId: currentRequest.mediaId,
        title: currentRequest.title,
        sourceScheme: currentRequest.sourceScheme,
        sourceUri: currentRequest.sourceUri,
        initialPositionMs: currentRequest.initialPositionMs,
        primaryLanguageCode: aligned.primaryLanguageCode,
        primarySlotLabel: aligned.primaryLanguageCode != null
            ? '主字幕 · ${aligned.primaryLanguageCode}'
            : '未绑定主字幕',
        secondarySlotLabel: aligned.secondaryLanguageCode != null
            ? '副字幕 · ${aligned.secondaryLanguageCode}'
            : '未绑定副字幕',
        secondaryOffsetMs: aligned.secondaryOffsetMs,
        httpHeaders: currentRequest.httpHeaders,
        cues: aligned.cues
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
  }

  Future<void> _openDefaultOnlineSearch(
    IntensivePlayerController controller,
    PlayerLaunchRequest currentRequest,
  ) async {
    final repo = ref.read(subtitleRepositoryProvider);
    if (repo == null) {
      _showSnack('当前环境未挂载字幕仓库');
      return;
    }
    final gateway = ref.read(subtitleGatewayClientProvider);
    await showDialog<AlignedSubtitleTrack>(
      context: context,
      builder: (_) => OnlineSubtitleSearchDialog(
        mediaId: currentRequest.mediaId,
        repository: repo,
        initialQuery: currentRequest.title,
        gatewayClient: gateway,
        onBound: (aligned) => _applyAlignedTrack(
          controller,
          currentRequest,
          aligned,
        ),
      ),
    );
  }

  Future<void> _openDefaultTrackManager(
    IntensivePlayerController controller,
    PlayerLaunchRequest currentRequest,
  ) async {
    final repo = ref.read(subtitleRepositoryProvider);
    if (repo == null) {
      _showSnack('当前环境未挂载字幕仓库');
      return;
    }
    final picker = ref.read(localSubtitlePickerProvider);
    final tokens = EchoStyleTokens.of(context);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: tokens.bgCanvas,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(tokens.sheetRadius),
        ),
      ),
      builder: (_) => SubtitleTrackManagerSheet(
        mediaId: currentRequest.mediaId,
        repository: repo,
        pickLocalSubtitle: picker,
        initialSearchQuery: currentRequest.title,
        onTrackUpdated: (aligned) => _applyAlignedTrack(
          controller,
          currentRequest,
          aligned,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final engine = ref.watch(playerMediaEngineProvider);
    final subtitleRepo = ref.watch(subtitleRepositoryProvider);
    final uiState =
        ref.watch(intensivePlayerControllerProvider(widget.request));
    final controller =
        ref.read(intensivePlayerControllerProvider(widget.request).notifier);

    final effectiveTrackManager = widget.onOpenTrackManager ??
        (subtitleRepo == null
            ? null
            : () =>
                _openDefaultTrackManager(controller, uiState.launchRequest));
    final effectiveLocalSubImport =
        widget.onOpenLocalSubtitleImport ?? effectiveTrackManager;
    final effectiveOnlineSubNotice = widget.onOpenOnlineSubtitleNotice ??
        (subtitleRepo == null
            ? () => _showSnack('当前环境未挂载字幕仓库')
            : () =>
                _openDefaultOnlineSearch(controller, uiState.launchRequest));
    final effectiveAiSubNotice = widget.onOpenAiSubtitleNotice ??
        () => _showSnack('AI 生成字幕将在端侧离线识别引擎接入后开始');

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
                onBack: () {
                  unawaited(
                    controller.handleExitPlayer().then((_) {
                      if (mounted) widget.onBack();
                    }),
                  );
                },
                onOpenTrackManager: effectiveTrackManager,
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    if (width > 1024) {
                      return _DesktopPlayerLayout(
                        engine: engine,
                        uiState: uiState,
                        controller: controller,
                        player: widget,
                        onOpenTrackManager: effectiveTrackManager,
                        onOpenLocalSubtitleImport: effectiveLocalSubImport,
                        onOpenOnlineSubtitleNotice: effectiveOnlineSubNotice,
                        onOpenAiSubtitleNotice: effectiveAiSubNotice,
                        onOpenSentenceStudy: () => _openSentenceStudy(uiState),
                      );
                    }
                    if (width >= 600) {
                      return _TabletPortraitLayout(
                        engine: engine,
                        uiState: uiState,
                        controller: controller,
                        player: widget,
                        onOpenTrackManager: effectiveTrackManager,
                        onOpenLocalSubtitleImport: effectiveLocalSubImport,
                        onOpenOnlineSubtitleNotice: effectiveOnlineSubNotice,
                        onOpenAiSubtitleNotice: effectiveAiSubNotice,
                        onOpenSentenceStudy: () => _openSentenceStudy(uiState),
                      );
                    }
                    return _PhonePortraitLayout(
                      engine: engine,
                      uiState: uiState,
                      controller: controller,
                      player: widget,
                      onOpenTrackManager: effectiveTrackManager,
                      onOpenLocalSubtitleImport: effectiveLocalSubImport,
                      onOpenOnlineSubtitleNotice: effectiveOnlineSubNotice,
                      onOpenAiSubtitleNotice: effectiveAiSubNotice,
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

class _PlayerHeader extends StatelessWidget {
  const _PlayerHeader({
    required this.title,
    required this.onBack,
    this.onOpenTrackManager,
  });

  final String title;
  final VoidCallback onBack;
  final VoidCallback? onOpenTrackManager;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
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
                  padding: const EdgeInsets.symmetric(horizontal: 88),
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
              child: _HeaderCircleButton(
                key: const ValueKey<String>('player_back_btn'),
                onPressed: onBack,
                child: EchoV6Icon(
                  EchoV6IconKind.back,
                  size: 16,
                  color: tokens.textPrimary,
                ),
              ),
            ),
            Positioned(
              right: 16,
              top: 8,
              child: Material(
                key: const ValueKey<String>('player_subtitle_mgr_btn'),
                color: tokens.bgElevated,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(tokens.controlRadius),
                  side: tokens.subtleBorderSide,
                ),
                child: InkWell(
                  onTap: onOpenTrackManager,
                  borderRadius: BorderRadius.circular(tokens.controlRadius),
                  child: const SizedBox(
                    height: 32,
                    width: 52,
                    child: Center(
                      child: Text(
                        '字幕',
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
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
    );
  }
}

class _HeaderCircleButton extends StatelessWidget {
  const _HeaderCircleButton({
    super.key,
    required this.onPressed,
    required this.child,
  });

  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Material(
      color: tokens.bgElevated,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: SizedBox.square(dimension: 32, child: Center(child: child)),
      ),
    );
  }
}

class _DesktopPlayerLayout extends StatelessWidget {
  const _DesktopPlayerLayout({
    required this.engine,
    required this.uiState,
    required this.controller,
    required this.player,
    this.onOpenTrackManager,
    this.onOpenLocalSubtitleImport,
    this.onOpenOnlineSubtitleNotice,
    this.onOpenAiSubtitleNotice,
    this.onOpenSentenceStudy,
  });

  final IMediaEngine engine;
  final PlayerUiState uiState;
  final IntensivePlayerController controller;
  final IntensivePlayerView player;
  final VoidCallback? onOpenTrackManager;
  final VoidCallback? onOpenLocalSubtitleImport;
  final VoidCallback? onOpenOnlineSubtitleNotice;
  final VoidCallback? onOpenAiSubtitleNotice;
  final VoidCallback? onOpenSentenceStudy;

  Widget _bottomOrClipper() {
    if (uiState.isClipperExpanded) {
      return MagneticClipperPanel(
        request: uiState.launchRequest,
        activeCue: uiState.activeCue,
        totalDurationMs: uiState.playback.duration.inMilliseconds,
        onClose: controller.toggleClipperExpanded,
      );
    }
    return _PlayerBottomArea(
      uiState: uiState,
      controller: controller,
      onOpenSentenceStudy: onOpenSentenceStudy,
    );
  }

  Widget _leftWorkspace() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 280),
            child: _LockedVideoStage(
              engine: engine,
              uiState: uiState,
              desktop: true,
              onTogglePlay: controller.togglePlayPause,
              onSeek: (position) => unawaited(
                controller.seekToPosition(position),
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
          onOpenLocalSubtitleImport: onOpenLocalSubtitleImport,
          onOpenOnlineSubtitleNotice: onOpenOnlineSubtitleNotice,
          onOpenAiSubtitleNotice: onOpenAiSubtitleNotice,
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
          const SizedBox(width: 16),
          SizedBox(width: 1, child: ColoredBox(color: tokens.borderSubtle)),
          SizedBox(
            width: 330,
            child: Padding(
              padding: const EdgeInsets.only(left: 16),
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
    required this.engine,
    required this.uiState,
    required this.controller,
    required this.player,
    this.onOpenTrackManager,
    this.onOpenLocalSubtitleImport,
    this.onOpenOnlineSubtitleNotice,
    this.onOpenAiSubtitleNotice,
    this.onOpenSentenceStudy,
  });

  final IMediaEngine engine;
  final PlayerUiState uiState;
  final IntensivePlayerController controller;
  final IntensivePlayerView player;
  final VoidCallback? onOpenTrackManager;
  final VoidCallback? onOpenLocalSubtitleImport;
  final VoidCallback? onOpenOnlineSubtitleNotice;
  final VoidCallback? onOpenAiSubtitleNotice;
  final VoidCallback? onOpenSentenceStudy;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _LockedVideoStage(
            engine: engine,
            uiState: uiState,
            onTogglePlay: controller.togglePlayPause,
            onSeek: (position) => unawaited(
              controller.seekToPosition(position),
            ),
          ),
          const SizedBox(height: 10),
          _SubtitleStageCard(
            uiState: uiState,
            controller: controller,
            player: player,
            isPhone: false,
            onOpenLocalSubtitleImport: onOpenLocalSubtitleImport,
            onOpenOnlineSubtitleNotice: onOpenOnlineSubtitleNotice,
            onOpenAiSubtitleNotice: onOpenAiSubtitleNotice,
          ),
          const SizedBox(height: 10),
          if (uiState.isClipperExpanded)
            MagneticClipperPanel(
              request: uiState.launchRequest,
              activeCue: uiState.activeCue,
              totalDurationMs: uiState.playback.duration.inMilliseconds,
              onClose: controller.toggleClipperExpanded,
            )
          else
            _PlayerBottomArea(
              uiState: uiState,
              controller: controller,
              onOpenSentenceStudy: onOpenSentenceStudy,
            ),
          const SizedBox(height: 10),
          Expanded(
            key: const ValueKey<String>('tablet_two_col_inspector'),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: SingleChildScrollView(
                    child: _DictionaryInspectorCard(
                      uiState: uiState,
                      customBuilder: player.customWordLookupBuilder,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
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
        ],
      ),
    );
  }
}

class _PhonePortraitLayout extends StatelessWidget {
  const _PhonePortraitLayout({
    required this.engine,
    required this.uiState,
    required this.controller,
    required this.player,
    this.onOpenTrackManager,
    this.onOpenLocalSubtitleImport,
    this.onOpenOnlineSubtitleNotice,
    this.onOpenAiSubtitleNotice,
    this.onOpenSentenceStudy,
  });

  final IMediaEngine engine;
  final PlayerUiState uiState;
  final IntensivePlayerController controller;
  final IntensivePlayerView player;
  final VoidCallback? onOpenTrackManager;
  final VoidCallback? onOpenLocalSubtitleImport;
  final VoidCallback? onOpenOnlineSubtitleNotice;
  final VoidCallback? onOpenAiSubtitleNotice;
  final VoidCallback? onOpenSentenceStudy;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _LockedVideoStage(
            engine: engine,
            uiState: uiState,
            onTogglePlay: controller.togglePlayPause,
            onSeek: (position) => unawaited(
              controller.seekToPosition(position),
            ),
          ),
          const SizedBox(height: 8),
          _SubtitleStageCard(
            uiState: uiState,
            controller: controller,
            player: player,
            isPhone: true,
            onOpenLocalSubtitleImport: onOpenLocalSubtitleImport,
            onOpenOnlineSubtitleNotice: onOpenOnlineSubtitleNotice,
            onOpenAiSubtitleNotice: onOpenAiSubtitleNotice,
          ),
          const SizedBox(height: 10),
          if (uiState.isClipperExpanded)
            MagneticClipperPanel(
              request: uiState.launchRequest,
              activeCue: uiState.activeCue,
              totalDurationMs: uiState.playback.duration.inMilliseconds,
              onClose: controller.toggleClipperExpanded,
            )
          else
            _PlayerBottomArea(
              uiState: uiState,
              controller: controller,
              onOpenSentenceStudy: onOpenSentenceStudy,
            ),
        ],
      ),
    );
  }
}

Widget _buildMediaKitVideoControls(VideoState state) {
  if (!state.isFullscreen()) return const SizedBox.shrink();
  final tokens = EchoStyleTokens.of(state.context);
  return Focus(
    autofocus: true,
    onKeyEvent: (_, event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape) {
        unawaited(state.exitFullscreen());
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            unawaited(state.exitFullscreen()),
      },
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Semantics(
                  button: true,
                  label: '退出全屏',
                  onTap: () => unawaited(state.exitFullscreen()),
                  child: Material(
                    color: tokens.overlayScrim,
                    shape: const CircleBorder(),
                    child: IconButton(
                      key: const ValueKey<String>('player_fullscreen_exit_btn'),
                      tooltip: '退出全屏',
                      onPressed: () => unawaited(state.exitFullscreen()),
                      color: tokens.mediaOverlayForeground,
                      icon: const Icon(Icons.fullscreen_exit),
                    ),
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

/// Locked desktop viewport and aspect-video tablet/phone stage.
class _LockedVideoStage extends StatefulWidget {
  const _LockedVideoStage({
    required this.engine,
    required this.uiState,
    required this.onTogglePlay,
    required this.onSeek,
    this.desktop = false,
  });

  final IMediaEngine engine;
  final PlayerUiState uiState;
  final Future<void> Function() onTogglePlay;
  final ValueChanged<Duration> onSeek;
  final bool desktop;

  @override
  State<_LockedVideoStage> createState() => _LockedVideoStageState();
}

class _LockedVideoStageState extends State<_LockedVideoStage> {
  final GlobalKey _videoKey = GlobalKey();
  bool _hovering = false;
  bool _touchControlsVisible = false;

  bool get _showBottomControls =>
      widget.desktop ? _hovering : _touchControlsVisible;

  void _onStageTap() {
    if (!widget.desktop) {
      setState(() => _touchControlsVisible = true);
    }
    unawaited(widget.onTogglePlay());
  }

  void _toggleFullscreen() {
    final videoState = _videoKey.currentState;
    if (videoState is VideoState) {
      unawaited(videoState.toggleFullscreen());
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final engine = widget.engine;
    final uiState = widget.uiState;
    final onTogglePlay = widget.onTogglePlay;
    final desktop = widget.desktop;
    final stage = DecoratedBox(
      decoration: BoxDecoration(
        gradient: EchoV6Palettes.coverGradient(0),
        border: Border.all(
          color: tokens.borderSubtle,
          width: tokens.borderWidth,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (engine is MediaKitEngineAdapter)
            Video(
              key: _videoKey,
              controller: engine.videoController,
              controls: _buildMediaKitVideoControls,
              subtitleViewConfiguration: const SubtitleViewConfiguration(
                visible: false,
              ),
            )
          else
            Center(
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
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              ignoring: !_showBottomControls,
              child: AnimatedOpacity(
                opacity: _showBottomControls ? 1 : 0,
                duration: const Duration(milliseconds: 160),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  // Consume blank control-bar taps so they cannot bubble into
                  // the stage-level play/pause gesture.
                  onTap: () {},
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
                      child: Row(
                        children: <Widget>[
                          InkWell(
                            key: const ValueKey<String>(
                                'player_scrubber_play_btn'),
                            onTap: () => unawaited(onTogglePlay()),
                            child: EchoV6Icon(
                              uiState.playback.isPlaying
                                  ? EchoV6IconKind.pause
                                  : EchoV6IconKind.play,
                              size: 14,
                              color: tokens.mediaOverlayForeground,
                            ),
                          ),
                          const SizedBox(width: 7),
                          Text(
                            _fmtDur(uiState.playback.position),
                            style: TextStyle(
                              color: tokens.mediaOverlayForeground,
                              fontFamily: tokens.monoFontFamily,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _ScrubberProgress(
                              uiState: uiState,
                              onSeek: widget.onSeek,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _fmtDur(uiState.playback.duration),
                            style: TextStyle(
                              color: tokens.mediaOverlayForeground,
                              fontFamily: tokens.monoFontFamily,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Semantics(
                            button: true,
                            label: '全屏',
                            onTap: _toggleFullscreen,
                            child: IconButton(
                              key: const ValueKey<String>(
                                  'player_fullscreen_btn'),
                              tooltip: '全屏',
                              onPressed: _toggleFullscreen,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 36,
                                minHeight: 36,
                              ),
                              icon: Icon(
                                Icons.fullscreen,
                                size: 19,
                                color: tokens.mediaOverlayForeground,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    final interactive = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        if (desktop) setState(() => _hovering = true);
      },
      onExit: (_) {
        if (desktop) setState(() => _hovering = false);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _onStageTap,
        child: stage,
      ),
    );

    final clipped = ClipRRect(
      key: const ValueKey<String>('player_video_stage'),
      borderRadius: BorderRadius.circular(tokens.cardRadius),
      child: desktop
          ? ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 280),
              child: interactive,
            )
          : ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 210),
              child: AspectRatio(aspectRatio: 16 / 9, child: interactive),
            ),
    );
    return clipped;
  }
}

class _ScrubberProgress extends StatefulWidget {
  const _ScrubberProgress({
    required this.uiState,
    required this.onSeek,
  });

  final PlayerUiState uiState;
  final ValueChanged<Duration> onSeek;

  @override
  State<_ScrubberProgress> createState() => _ScrubberProgressState();
}

class _ScrubberProgressState extends State<_ScrubberProgress> {
  static const _seekInterval = Duration(milliseconds: 40);

  bool _hovering = false;
  bool _dragging = false;
  Timer? _seekTimer;
  double? _pendingFraction;

  bool get _showHandle => _hovering || _dragging;

  void _queueSeek(Offset localPosition, double width, {bool flush = false}) {
    final durationMs = widget.uiState.playback.duration.inMilliseconds;
    if (durationMs <= 0 || width <= 0) return;
    _pendingFraction = (localPosition.dx / width).clamp(0.0, 1.0).toDouble();
    if (flush) {
      _flushPendingSeek();
      return;
    }
    _seekTimer ??= Timer(_seekInterval, () {
      _seekTimer = null;
      _flushPendingSeek();
    });
  }

  void _flushPendingSeek() {
    _seekTimer?.cancel();
    _seekTimer = null;
    final fraction = _pendingFraction;
    _pendingFraction = null;
    if (fraction == null) return;
    final durationMs = widget.uiState.playback.duration.inMilliseconds;
    widget.onSeek(Duration(milliseconds: (durationMs * fraction).round()));
  }

  void _setDragging(bool value) {
    if (!mounted || _dragging == value) return;
    setState(() => _dragging = value);
  }

  @override
  void dispose() {
    _seekTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final duration = widget.uiState.playback.duration.inMilliseconds;
    final position = widget.uiState.playback.position.inMilliseconds;
    final fraction =
        duration <= 0 ? 0.0 : (position / duration).clamp(0.0, 1.0).toDouble();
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
          cursor: SystemMouseCursors.resizeLeftRight,
          onEnter: (_) {
            if (mounted) setState(() => _hovering = true);
          },
          onExit: (_) {
            if (mounted && !_dragging) setState(() => _hovering = false);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            // Consume taps so the ancestor video stage does not toggle play.
            onTap: () {},
            onTapDown: (details) {
              _setDragging(true);
              _queueSeek(details.localPosition, width);
            },
            onTapUp: (details) {
              _queueSeek(details.localPosition, width, flush: true);
              _setDragging(false);
            },
            onHorizontalDragStart: (details) {
              _setDragging(true);
              _queueSeek(details.localPosition, width);
            },
            onHorizontalDragUpdate: (details) =>
                _queueSeek(details.localPosition, width),
            onHorizontalDragEnd: (_) {
              _flushPendingSeek();
              _setDragging(false);
            },
            onHorizontalDragCancel: () {
              _flushPendingSeek();
              _setDragging(false);
            },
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
    this.onOpenLocalSubtitleImport,
    this.onOpenOnlineSubtitleNotice,
    this.onOpenAiSubtitleNotice,
  });

  final PlayerUiState uiState;
  final IntensivePlayerController controller;
  final IntensivePlayerView player;
  final bool isPhone;
  final VoidCallback? onOpenLocalSubtitleImport;
  final VoidCallback? onOpenOnlineSubtitleNotice;
  final VoidCallback? onOpenAiSubtitleNotice;

  @override
  ConsumerState<_SubtitleStageCard> createState() => _SubtitleStageCardState();
}

class _SubtitleStageCardState extends ConsumerState<_SubtitleStageCard> {
  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final cue = widget.uiState.activeCue;
    final cuesEmpty = widget.uiState.launchRequest.cues.isEmpty;
    final showPopover =
        widget.isPhone && widget.uiState.popoverWord != null && cue != null;
    final card = GestureDetector(
      key: const ValueKey<String>('player_subtitle_stage'),
      onTap: widget.controller.clearWordPopover,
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
        constraints: const BoxConstraints(minHeight: 116),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          border: Border.fromBorderSide(tokens.subtleBorderSide),
          boxShadow: tokens.cardShadows,
        ),
        child: cuesEmpty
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
                        displayMode: widget.uiState.displayMode,
                        selectedWord: widget.uiState.selectedWord,
                        onTapWord: (word) {
                          widget.controller.selectWord(word);
                          widget.player.onTapWord?.call(word);
                        },
                      ),
                      if (widget.uiState.displayMode ==
                              PlayerSubtitleDisplayMode.bilingual &&
                          (cue?.translation ?? '').isNotEmpty) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(
                          cue!.translation,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: tokens.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ],
                  ),
      ),
    );

    if (!showPopover) return card;
    return Padding(
      padding: const EdgeInsets.only(top: 112),
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          card,
          Positioned(
            left: 0,
            right: 0,
            top: -104,
            child: Center(
              child: _PhoneWordPopover(
                word: widget.uiState.popoverWord!,
                onDismiss: widget.controller.clearWordPopover,
                mediaId: widget.uiState.launchRequest.mediaId,
                languageCode:
                    widget.uiState.launchRequest.primaryLanguageCode ?? 'en',
                cue: cue,
              ),
            ),
          ),
        ],
      ),
    );
  }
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
  });

  final String text;
  final PlayerSubtitleDisplayMode displayMode;
  final String? selectedWord;
  final ValueChanged<String> onTapWord;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = EchoStyleTokens.of(context);
    final analyzer = ref.watch(cefrAnalyzerProvider);
    final userLevel = ref.watch(activeCefrLevelProvider);
    final prefs = ref.watch(vocabRecognitionPrefsProvider);
    final analyzedTokens = analyzer.analyzeCue(
      text,
      userLevel: userLevel,
      prefs: prefs,
    );

    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 4,
      runSpacing: 5,
      children: analyzedTokens.map((tok) {
        final isSelected = selectedWord != null &&
            tok.normalized.isNotEmpty &&
            tok.normalized == selectedWord!.toLowerCase();
        final revealInBlind =
            prefs.blindRevealUnfamiliarOnly && tok.isUnfamiliar;
        final masked = displayMode == PlayerSubtitleDisplayMode.blind &&
            tok.isWord &&
            !revealInBlind;
        final highlighted = !masked && tok.isUnfamiliar;
        final label = tok.cefr?.label ?? '';
        final surface = tok.surface;
        final parts = _splitTrailingPunctuation(surface);

        if (masked) {
          return InkWell(
            onTap:
                tok.normalized.isEmpty ? null : () => onTapWord(tok.normalized),
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Container(
                    width: (parts.word.length * 11.0).clamp(24.0, 150.0),
                    height: 27,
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
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        height: 1.55,
                      ),
                    ),
                ],
              ),
            ),
          );
        }

        final wordRow = Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              surface,
              style: TextStyle(
                color: tokens.textPrimary,
                fontFamily: tokens.subtitleFontFamily,
                fontSize: 20,
                fontWeight: highlighted || isSelected
                    ? FontWeight.w600
                    : FontWeight.w500,
                height: 1.55,
              ),
            ),
            if (highlighted && label.isNotEmpty)
              Transform.translate(
                offset: const Offset(0, -4),
                child: Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: tokens.accentAcoustic,
                      fontFamily: tokens.monoFontFamily,
                      fontSize: 9,
                      fontWeight: FontWeight.w600,
                      height: 1,
                    ),
                  ),
                ),
              ),
          ],
        );

        Widget tokenChild = wordRow;
        EdgeInsets padding =
            const EdgeInsets.symmetric(horizontal: 2, vertical: 1);
        BoxDecoration? decoration;
        List<Widget>? bracketChildren;
        if (isSelected) {
          decoration = BoxDecoration(
            color: tokens.accentPrimarySoft,
            borderRadius: BorderRadius.circular(4),
          );
        } else if (highlighted) {
          switch (tokens.vocabHighlightStyle) {
            case VocabHighlightStyle.underline:
              decoration = BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: tokens.accentAcoustic, width: 2),
                ),
              );
            case VocabHighlightStyle.brush:
              padding = const EdgeInsets.symmetric(horizontal: 5, vertical: 1);
              decoration = BoxDecoration(
                color: tokens.accentAcousticSoft,
                borderRadius: BorderRadius.circular(6),
              );
            case VocabHighlightStyle.bracket:
              padding = const EdgeInsets.symmetric(horizontal: 3, vertical: 1);
              decoration = BoxDecoration(
                color: tokens.bgElevated,
                border: Border.all(color: tokens.borderSubtle, width: 1),
                borderRadius: BorderRadius.circular(4),
              );
              bracketChildren = <Widget>[
                Text(
                  '[',
                  style: TextStyle(
                    color: tokens.accentAcoustic,
                    fontFamily: tokens.monoFontFamily,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                wordRow,
                Text(
                  ']',
                  style: TextStyle(
                    color: tokens.accentAcoustic,
                    fontFamily: tokens.monoFontFamily,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ];
          }
        }

        if (bracketChildren != null) {
          tokenChild = Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: bracketChildren,
          );
        }

        return InkWell(
          onTap:
              tok.normalized.isEmpty ? null : () => onTapWord(tok.normalized),
          borderRadius: BorderRadius.circular(6),
          child: Container(
            padding: padding,
            decoration: decoration,
            child: tokenChild,
          ),
        );
      }).toList(growable: false),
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
  });

  final String word;
  final VoidCallback onDismiss;
  final String mediaId;
  final String languageCode;
  final PlayerCueItem cue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = EchoStyleTokens.of(context);
    final analyzer = ref.watch(cefrAnalyzerProvider);
    final speaker = ref.watch(pronunciationSpeakerProvider);
    final profileService = ref.watch(languageProfileServiceProvider);
    final entry = analyzer.lookup(word) ??
        DictEntry(
          lemma: analyzer.lemmatize(word),
          cefr: CefrLevel.c1,
          ipaUk: '',
          ipaUs: '',
          pos: 'word',
          meaningZh: '离线词库暂无详释',
          meaningEn: '',
        );
    final chipStyle = OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: tokens.textPrimary,
      backgroundColor: tokens.bgElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.pillRadius),
        side: tokens.subtleBorderSide,
      ),
    );

    return Material(
      key: const ValueKey<String>('player_word_popover'),
      color: tokens.bgSurface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        side: tokens.subtleBorderSide,
      ),
      child: Container(
        width: 248,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(tokens.cardRadius),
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
                    entry.lemma,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  entry.cefr.label,
                  style: TextStyle(
                    color: tokens.accentAcoustic,
                    fontFamily: tokens.monoFontFamily,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Row(
              children: <Widget>[
                OutlinedButton.icon(
                  key: const ValueKey<String>('phone_pronounce_uk_btn'),
                  onPressed: () => unawaited(
                    speaker.speak(entry.lemma, accent: PronunciationAccent.uk),
                  ),
                  style: chipStyle,
                  icon: EchoV6Icon(
                    EchoV6IconKind.vol,
                    size: 13,
                    color: tokens.textSecondary,
                  ),
                  label: const Text('UK'),
                ),
                const SizedBox(width: 5),
                OutlinedButton.icon(
                  key: const ValueKey<String>('phone_pronounce_us_btn'),
                  onPressed: () => unawaited(
                    speaker.speak(entry.lemma, accent: PronunciationAccent.us),
                  ),
                  style: chipStyle,
                  icon: EchoV6Icon(
                    EchoV6IconKind.vol,
                    size: 13,
                    color: tokens.textSecondary,
                  ),
                  label: const Text('US'),
                ),
                const Spacer(),
                FilledButton(
                  key: const ValueKey<String>('phone_add_word_flashcard_btn'),
                  onPressed: () async {
                    if (profileService == null) {
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        const SnackBar(content: Text('当前环境未挂载闪卡仓库')),
                      );
                      return;
                    }
                    final result = await profileService.saveWordToFlashcard(
                      languageCode: languageCode,
                      entry: entry,
                      contextSentence: cue.text,
                      contextTrans: cue.translation,
                      mediaId: mediaId,
                      timestampMs: cue.startMs,
                    );
                    if (!context.mounted) return;
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      SnackBar(
                        content: Text(
                          result.isOk
                              ? '已收入单词闪卡：${entry.lemma}'
                              : result.errorOrNull!.message,
                        ),
                      ),
                    );
                  },
                  style: FilledButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: tokens.accentPrimary,
                    foregroundColor: tokens.onAccentPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(tokens.pillRadius),
                    ),
                  ),
                  child: const Text('+ 闪卡', style: TextStyle(fontSize: 10)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${entry.pos} ${entry.meaningZh}',
              style: TextStyle(color: tokens.textSecondary, fontSize: 12),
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
    this.onOpenSentenceStudy,
  });

  final PlayerUiState uiState;
  final IntensivePlayerController controller;
  final VoidCallback? onOpenSentenceStudy;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            _RoundActionButton(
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
            ),
            const SizedBox(width: 28),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _RoundActionButton(
                  key: const ValueKey<String>('player_shadow_toggle_btn'),
                  size: 48,
                  background: uiState.shadowingState.isRecording
                      ? tokens.danger
                      : tokens.accentPrimary,
                  onPressed: () =>
                      unawaited(controller.toggleShadowRecording()),
                  child: EchoV6Icon(
                    EchoV6IconKind.mic,
                    size: 18,
                    color: tokens.onAccentPrimary,
                  ),
                ),
                if (uiState.shadowingState.isRecording) ...<Widget>[
                  const SizedBox(width: 8),
                  const _LiveWaveBars(),
                ],
              ],
            ),
            const SizedBox(width: 28),
            _RoundActionButton(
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
            ),
          ],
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
                    color: uiState.isSingleLoopEnabled
                        ? tokens.accentPrimary
                        : tokens.textSecondary,
                    child: EchoV6Icon(
                      EchoV6IconKind.loop,
                      size: 16,
                      color: uiState.isSingleLoopEnabled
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
                    key: const ValueKey<String>('player_clipper_toggle_btn'),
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
                    onSelected: (rate) => unawaited(controller.setSpeed(rate)),
                    itemBuilder: (_) =>
                        const <double>[0.6, 0.8, 1, 1.2, 1.4, 1.6]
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

class _LiveWaveBars extends StatefulWidget {
  const _LiveWaveBars();

  @override
  State<_LiveWaveBars> createState() => _LiveWaveBarsState();
}

class _LiveWaveBarsState extends State<_LiveWaveBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  )..repeat();

  static const List<double> _heights = <double>[10, 18, 24, 14, 22, 16];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, __) => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: List<Widget>.generate(_heights.length, (index) {
          final wave = 0.78 +
              0.22 * (((_controller.value + index / _heights.length) * 2) % 1);
          return Container(
            width: 3,
            height: _heights[index] * wave,
            margin: const EdgeInsets.only(right: 3),
            decoration: BoxDecoration(
              color: tokens.accentAcoustic,
              borderRadius: BorderRadius.circular(4),
            ),
          );
        }),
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
  });

  final VoidCallback? onPressed;
  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        height: 36,
        child: Center(
            child: IconTheme(data: IconThemeData(color: color), child: child)),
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
    final analyzer = ref.watch(cefrAnalyzerProvider);
    final speaker = ref.watch(pronunciationSpeakerProvider);
    final profileService = ref.watch(languageProfileServiceProvider);
    final activeLevel = ref.watch(activeCefrLevelProvider);
    final entry = selected == null
        ? null
        : (analyzer.lookup(selected) ??
            DictEntry(
              lemma: analyzer.lemmatize(selected),
              cefr: CefrLevel.c1,
              ipaUk: '',
              ipaUs: '',
              pos: 'word',
              meaningZh: '离线词库暂无详释',
              meaningEn: '',
            ));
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
              Text(
                entry?.cefr.label ?? activeLevel.label,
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
          if (entry == null)
            Text(
              '点击字幕中的任意单词查看释义与双口音发音',
              style: TextStyle(color: tokens.textSecondary, fontSize: 12),
            )
          else ...<Widget>[
            Text(
              entry.lemma,
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                OutlinedButton.icon(
                  key: const ValueKey<String>('pronounce_uk_btn'),
                  onPressed: () => unawaited(
                    speaker.speak(entry.lemma, accent: PronunciationAccent.uk),
                  ),
                  style: compactButtonStyle,
                  icon: EchoV6Icon(
                    EchoV6IconKind.vol,
                    size: 13,
                    color: tokens.textSecondary,
                  ),
                  label: const Text('UK'),
                ),
                const SizedBox(width: 6),
                OutlinedButton.icon(
                  key: const ValueKey<String>('pronounce_us_btn'),
                  onPressed: () => unawaited(
                    speaker.speak(entry.lemma, accent: PronunciationAccent.us),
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
              '${entry.pos} ${entry.meaningZh}',
              style: TextStyle(color: tokens.textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey<String>('add_word_flashcard_btn'),
                onPressed: () async {
                  if (profileService == null) {
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      const SnackBar(content: Text('当前环境未挂载闪卡仓库')),
                    );
                    return;
                  }
                  final result = await profileService.saveWordToFlashcard(
                    languageCode:
                        uiState.launchRequest.primaryLanguageCode ?? 'en',
                    entry: entry,
                    contextSentence: uiState.activeCue?.text,
                    contextTrans: uiState.activeCue?.translation,
                    mediaId: uiState.launchRequest.mediaId,
                    timestampMs: uiState.activeCue?.startMs,
                  );
                  if (!context.mounted) return;
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    SnackBar(
                      content: Text(
                        result.isOk
                            ? '已收入单词闪卡：${entry.lemma}'
                            : result.errorOrNull!.message,
                      ),
                    ),
                  );
                },
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.accentPrimary,
                  foregroundColor: tokens.onAccentPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(tokens.controlRadius),
                  ),
                ),
                child: const Text('+ 收入闪卡'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SyncedTranscriptCard extends StatelessWidget {
  const _SyncedTranscriptCard({
    required this.cues,
    required this.activeIndex,
    required this.onTapCue,
  });

  final List<PlayerCueItem> cues;
  final int activeIndex;
  final ValueChanged<int> onTapCue;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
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
                : ListView.separated(
                    padding: EdgeInsets.zero,
                    itemCount: cues.length,
                    separatorBuilder: (_, __) => Divider(
                      height: 1,
                      thickness: 1,
                      color: tokens.borderSubtle,
                    ),
                    itemBuilder: (_, index) {
                      final cue = cues[index];
                      final active = index == activeIndex;
                      return Stack(
                        children: <Widget>[
                          if (active)
                            Positioned(
                              left: 0,
                              top: 0,
                              bottom: 0,
                              child: SizedBox(
                                width: 2.5,
                                child: ColoredBox(color: tokens.accentPrimary),
                              ),
                            ),
                          Material(
                            color: active
                                ? tokens.accentPrimarySoft
                                : tokens.bgSurface,
                            child: InkWell(
                              key: ValueKey<String>('player_cue_row_$index'),
                              onTap: () => onTapCue(index),
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(14, 10, 12, 10),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Text(
                                            cue.text,
                                            style: TextStyle(
                                              color: tokens.textPrimary,
                                              fontSize: 12.5,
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
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: tokens.textSecondary,
                                                fontSize: 11,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      _fmtDur(
                                          Duration(milliseconds: cue.startMs)),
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
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
