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
import 'shadowing_studio_panel.dart';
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

/// Collapse-free 3-breakpoint intensive listening player shell.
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
  final Widget Function(BuildContext context, String? selectedWord, PlayerCueItem? cue)?
      customWordLookupBuilder;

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
    await showDialog<void>(
      context: context,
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
    if (repo == null) return;
    final picker = ref.read(localSubtitlePickerProvider);

    await showDialog<void>(
      context: context,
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
    final tokens = EchoStyleTokens.of(context);
    final engine = ref.watch(playerMediaEngineProvider);
    final subtitleRepo = ref.watch(subtitleRepositoryProvider);
    final uiState = ref.watch(intensivePlayerControllerProvider(widget.request));
    final controller =
        ref.read(intensivePlayerControllerProvider(widget.request).notifier);

    final effectiveTrackManager = widget.onOpenTrackManager ??
        (subtitleRepo == null
            ? null
            : () => _openDefaultTrackManager(controller, uiState.launchRequest));
    final effectiveLocalSubImport =
        widget.onOpenLocalSubtitleImport ?? effectiveTrackManager;
    final effectiveOnlineSubNotice = widget.onOpenOnlineSubtitleNotice ??
        (subtitleRepo == null
            ? () => _showSnack('当前环境未挂载字幕仓库')
            : () => _openDefaultOnlineSearch(controller, uiState.launchRequest));
    final effectiveAiSubNotice = widget.onOpenAiSubtitleNotice ??
        () => _showSnack('AI 生成字幕将在 Stage 3 接入端侧离线识别引擎');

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
              controller.toggleShadowingExpanded();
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
                activeCue: uiState.activeCue,
                onBack: widget.onBack,
                onOpenTrackManager: effectiveTrackManager,
                onOpenSentenceStudy: () => _openSentenceStudy(uiState),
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
                        widget: widget,
                        tokens: tokens,
                        maxVideoHeight: uiState.isClipperExpanded
                            ? (constraints.maxHeight * 0.28)
                                .clamp(150.0, 220.0)
                            : (constraints.maxHeight * 0.50)
                                .clamp(180.0, 460.0),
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
                        widget: widget,
                        tokens: tokens,
                        maxVideoHeight: uiState.isClipperExpanded
                            ? (constraints.maxHeight * 0.28)
                                .clamp(150.0, 220.0)
                            : (constraints.maxHeight * 0.42)
                                .clamp(180.0, 420.0),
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
                      widget: widget,
                      tokens: tokens,
                      maxVideoHeight:
                          (constraints.maxHeight * 0.34).clamp(150.0, 260.0),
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
    required this.activeCue,
    required this.onBack,
    this.onOpenTrackManager,
    this.onOpenSentenceStudy,
  });

  final String title;
  final PlayerCueItem? activeCue;
  final VoidCallback onBack;
  final VoidCallback? onOpenTrackManager;
  final VoidCallback? onOpenSentenceStudy;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(
          bottom: BorderSide(
            color: tokens.borderSubtle,
            width: tokens.borderWidth,
          ),
        ),
      ),
      child: Row(
        children: <Widget>[
          OutlinedButton.icon(
            key: const ValueKey<String>('player_back_btn'),
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back, size: 16),
            label: const Text('返回'),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
          ),
          Flexible(
            child: Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.end,
                children: <Widget>[
                  if (onOpenTrackManager != null)
                    OutlinedButton.icon(
                      key: const ValueKey<String>('player_subtitle_mgr_btn'),
                      onPressed: onOpenTrackManager,
                      icon: const Icon(Icons.subtitles_outlined, size: 16),
                      label: const Text('字幕轨道'),
                    ),
                  if (activeCue != null && onOpenSentenceStudy != null)
                    OutlinedButton.icon(
                      key: const ValueKey<String>(
                        'player_header_sentence_info_btn',
                      ),
                      onPressed: onOpenSentenceStudy,
                      icon: const Icon(Icons.info_outline, size: 16),
                      label: const Text('(i) 单句精学'),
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

class _DesktopPlayerLayout extends StatelessWidget {
  const _DesktopPlayerLayout({
    required this.engine,
    required this.uiState,
    required this.controller,
    required this.widget,
    required this.tokens,
    required this.maxVideoHeight,
    this.onOpenTrackManager,
    this.onOpenLocalSubtitleImport,
    this.onOpenOnlineSubtitleNotice,
    this.onOpenAiSubtitleNotice,
    this.onOpenSentenceStudy,
  });

  final IMediaEngine engine;
  final PlayerUiState uiState;
  final IntensivePlayerController controller;
  final IntensivePlayerView widget;
  final EchoStyleTokens tokens;
  final double maxVideoHeight;
  final VoidCallback? onOpenTrackManager;
  final VoidCallback? onOpenLocalSubtitleImport;
  final VoidCallback? onOpenOnlineSubtitleNotice;
  final VoidCallback? onOpenAiSubtitleNotice;
  final VoidCallback? onOpenSentenceStudy;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _LockedVideoStage(
                    engine: engine,
                    uiState: uiState,
                    maxHeight: maxVideoHeight,
                  ),
                  const SizedBox(height: 12),
                  _SubtitleStageCard(
                    uiState: uiState,
                    controller: controller,
                    widget: widget,
                    onOpenLocalSubtitleImport: onOpenLocalSubtitleImport,
                    onOpenOnlineSubtitleNotice: onOpenOnlineSubtitleNotice,
                    onOpenAiSubtitleNotice: onOpenAiSubtitleNotice,
                  ),
                  const SizedBox(height: 10),
                  _TransportToolbar(
                    uiState: uiState,
                    controller: controller,
                    onOpenTrackManager: onOpenTrackManager,
                    onOpenSentenceStudy: onOpenSentenceStudy,
                  ),
                  if (uiState.isClipperExpanded) ...<Widget>[
                    const SizedBox(height: 10),
                    MagneticClipperPanel(
                      request: uiState.launchRequest,
                      activeCue: uiState.activeCue,
                      totalDurationMs: uiState.playback.duration.inMilliseconds,
                      onClose: controller.toggleClipperExpanded,
                    ),
                  ],
                  if (uiState.isShadowingExpanded) ...<Widget>[
                    const SizedBox(height: 10),
                    ShadowingStudioPanel(
                      cueIndex: uiState.activeCueIndex,
                      cueText: uiState.activeCue?.text ?? '',
                      onToggleRecording: controller.toggleShadowRecording,
                      onPlayOriginal: controller.playOriginalForShadowComparison,
                      onResumeEcho: controller.resumeAfterEchoPause,
                      onClose: controller.toggleShadowingExpanded,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 16),
          SizedBox(
            width: 310,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _DictionaryInspectorCard(
                  uiState: uiState,
                  customBuilder: widget.customWordLookupBuilder,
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
    required this.widget,
    required this.tokens,
    required this.maxVideoHeight,
    this.onOpenTrackManager,
    this.onOpenLocalSubtitleImport,
    this.onOpenOnlineSubtitleNotice,
    this.onOpenAiSubtitleNotice,
    this.onOpenSentenceStudy,
  });

  final IMediaEngine engine;
  final PlayerUiState uiState;
  final IntensivePlayerController controller;
  final IntensivePlayerView widget;
  final EchoStyleTokens tokens;
  final double maxVideoHeight;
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
            maxHeight: maxVideoHeight,
          ),
          const SizedBox(height: 10),
          _SubtitleStageCard(
            uiState: uiState,
            controller: controller,
            widget: widget,
            onOpenLocalSubtitleImport: onOpenLocalSubtitleImport,
            onOpenOnlineSubtitleNotice: onOpenOnlineSubtitleNotice,
            onOpenAiSubtitleNotice: onOpenAiSubtitleNotice,
          ),
          const SizedBox(height: 8),
          _TransportToolbar(
            uiState: uiState,
            controller: controller,
            onOpenTrackManager: onOpenTrackManager,
            onOpenSentenceStudy: onOpenSentenceStudy,
          ),
          if (uiState.isClipperExpanded) ...<Widget>[
            const SizedBox(height: 8),
            MagneticClipperPanel(
              request: uiState.launchRequest,
              activeCue: uiState.activeCue,
              totalDurationMs: uiState.playback.duration.inMilliseconds,
              onClose: controller.toggleClipperExpanded,
            ),
          ],
          if (uiState.isShadowingExpanded) ...<Widget>[
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                child: ShadowingStudioPanel(
                  cueIndex: uiState.activeCueIndex,
                  cueText: uiState.activeCue?.text ?? '',
                  onToggleRecording: controller.toggleShadowRecording,
                  onPlayOriginal: controller.playOriginalForShadowComparison,
                  onResumeEcho: controller.resumeAfterEchoPause,
                  onClose: controller.toggleShadowingExpanded,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Expanded(
            key: const ValueKey<String>('tablet_two_col_inspector'),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: _DictionaryInspectorCard(
                    uiState: uiState,
                    customBuilder: widget.customWordLookupBuilder,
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
    required this.widget,
    required this.tokens,
    required this.maxVideoHeight,
    this.onOpenTrackManager,
    this.onOpenLocalSubtitleImport,
    this.onOpenOnlineSubtitleNotice,
    this.onOpenAiSubtitleNotice,
    this.onOpenSentenceStudy,
  });

  final IMediaEngine engine;
  final PlayerUiState uiState;
  final IntensivePlayerController controller;
  final IntensivePlayerView widget;
  final EchoStyleTokens tokens;
  final double maxVideoHeight;
  final VoidCallback? onOpenTrackManager;
  final VoidCallback? onOpenLocalSubtitleImport;
  final VoidCallback? onOpenOnlineSubtitleNotice;
  final VoidCallback? onOpenAiSubtitleNotice;
  final VoidCallback? onOpenSentenceStudy;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _LockedVideoStage(
            engine: engine,
            uiState: uiState,
            maxHeight: maxVideoHeight,
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                uiState.iphoneTranscriptMode ? '滚动字幕流视图' : '单句聚焦视图',
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              OutlinedButton.icon(
                key: const ValueKey<String>('iphone_view_mode_toggle'),
                onPressed: controller.toggleIphoneTranscriptMode,
                icon: Icon(
                  uiState.iphoneTranscriptMode
                      ? Icons.center_focus_strong_outlined
                      : Icons.view_list_outlined,
                  size: 16,
                ),
                label: Text(
                  uiState.iphoneTranscriptMode ? '切回单句聚焦' : '切至字幕流',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: uiState.iphoneTranscriptMode
                ? _SyncedTranscriptCard(
                    cues: uiState.launchRequest.cues,
                    activeIndex: uiState.activeCueIndex,
                    onTapCue: controller.jumpToCue,
                  )
                : SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _SubtitleStageCard(
                          uiState: uiState,
                          controller: controller,
                          widget: widget,
                          onOpenLocalSubtitleImport: onOpenLocalSubtitleImport,
                          onOpenOnlineSubtitleNotice:
                              onOpenOnlineSubtitleNotice,
                          onOpenAiSubtitleNotice: onOpenAiSubtitleNotice,
                        ),
                        const SizedBox(height: 8),
                        _TransportToolbar(
                          uiState: uiState,
                          controller: controller,
                          onOpenTrackManager: onOpenTrackManager,
                          onOpenSentenceStudy: onOpenSentenceStudy,
                        ),
                        if (uiState.isClipperExpanded) ...<Widget>[
                          const SizedBox(height: 8),
                          MagneticClipperPanel(
                            request: uiState.launchRequest,
                            activeCue: uiState.activeCue,
                            totalDurationMs:
                                uiState.playback.duration.inMilliseconds,
                            onClose: controller.toggleClipperExpanded,
                          ),
                        ],
                        if (uiState.isShadowingExpanded) ...<Widget>[
                          const SizedBox(height: 8),
                          ShadowingStudioPanel(
                            cueIndex: uiState.activeCueIndex,
                            cueText: uiState.activeCue?.text ?? '',
                            onToggleRecording: controller.toggleShadowRecording,
                            onPlayOriginal:
                                controller.playOriginalForShadowComparison,
                            onResumeEcho: controller.resumeAfterEchoPause,
                            onClose: controller.toggleShadowingExpanded,
                          ),
                        ],
                        const SizedBox(height: 10),
                        _DictionaryInspectorCard(
                          uiState: uiState,
                          customBuilder: widget.customWordLookupBuilder,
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

/// Strictly locked 16:9 video viewport whose height never jitters across cue or lookup updates.
class _LockedVideoStage extends StatelessWidget {
  const _LockedVideoStage({
    required this.engine,
    required this.uiState,
    required this.maxHeight,
  });

  final IMediaEngine engine;
  final PlayerUiState uiState;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final stageBackground = isDark ? tokens.bgCanvas : tokens.textPrimary;
    final stageForeground = isDark ? tokens.textPrimary : tokens.bgSurface;
    final inner = engine is MediaKitEngineAdapter
        ? Video(
            controller: (engine as MediaKitEngineAdapter).videoController,
          )
        : Container(
            color: stageBackground,
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  uiState.playback.isPlaying
                      ? Icons.pause_circle_outline
                      : Icons.play_circle_outline,
                  size: 42,
                  color: tokens.accentPrimary,
                ),
                const SizedBox(height: 6),
                Text(
                  uiState.launchRequest.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: stageForeground,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '16:9 硬件解码画面舞台 · 锁定防塌陷',
                  style: TextStyle(
                    color: stageForeground.withValues(alpha: 0.72),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          );

    return ClipRRect(
      key: const ValueKey<String>('player_video_stage'),
      borderRadius: BorderRadius.circular(tokens.cardRadius),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: stageBackground,
              border: Border.all(
                color: tokens.borderSubtle,
                width: tokens.borderWidth,
              ),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                Positioned.fill(child: inner),
                Positioned(
                  top: 10,
                  left: 12,
                  right: 12,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: stageBackground.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          child: Text(
                            '${uiState.launchRequest.sourceScheme} · '
                            '${uiState.playback.rate.toStringAsFixed(1)}x',
                            style: TextStyle(
                              color: stageForeground,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: stageBackground.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          child: Text(
                            '${_fmtDur(uiState.playback.position)} / '
                            '${_fmtDur(uiState.playback.duration)}',
                            style: TextStyle(
                              color: stageForeground,
                              fontFamily: tokens.monoFontFamily,
                              fontSize: 12,
                            ),
                          ),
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

class _SubtitleStageCard extends StatelessWidget {
  const _SubtitleStageCard({
    required this.uiState,
    required this.controller,
    required this.widget,
    this.onOpenLocalSubtitleImport,
    this.onOpenOnlineSubtitleNotice,
    this.onOpenAiSubtitleNotice,
  });

  final PlayerUiState uiState;
  final IntensivePlayerController controller;
  final IntensivePlayerView widget;
  final VoidCallback? onOpenLocalSubtitleImport;
  final VoidCallback? onOpenOnlineSubtitleNotice;
  final VoidCallback? onOpenAiSubtitleNotice;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final cue = uiState.activeCue;
    final cuesEmpty = uiState.launchRequest.cues.isEmpty;

    return GestureDetector(
      key: const ValueKey<String>('player_subtitle_stage'),
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v < -150) {
          controller.stepCue(1);
        } else if (v > 150) {
          controller.stepCue(-1);
        }
      },
      onVerticalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v.abs() > 150) {
          controller.cycleDisplayMode();
        }
      },
      onLongPressStart: (_) => controller.beginTempSlowSpeed(),
      onLongPressEnd: (_) => controller.endTempSlowSpeed(),
      child: Card(
        color: tokens.bgSurface,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          constraints: const BoxConstraints(minHeight: 126),
          alignment: Alignment.center,
          child: cuesEmpty
              ? Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: <Widget>[
                    OutlinedButton(
                      key: const ValueKey<String>('empty_sub_local_btn'),
                      onPressed: onOpenLocalSubtitleImport,
                      child: const Text('本地外挂字幕'),
                    ),
                    OutlinedButton(
                      key: const ValueKey<String>('empty_sub_online_btn'),
                      onPressed: onOpenOnlineSubtitleNotice,
                      child: const Text('在线检索字幕'),
                    ),
                    OutlinedButton(
                      key: const ValueKey<String>('empty_sub_ai_btn'),
                      onPressed: onOpenAiSubtitleNotice,
                      child: const Text('AI 生成字幕'),
                    ),
                  ],
                )
              : uiState.isSubtitleHidden
                  ? Text(
                      '字幕已隐藏（点击眼睛图标恢复）',
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 14,
                      ),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _InteractiveCueText(
                          text: cue?.text ?? '',
                          displayMode: uiState.displayMode,
                          selectedWord: uiState.selectedWord,
                          onTapWord: (word) {
                            controller.selectWord(word);
                            widget.onTapWord?.call(word);
                          },
                        ),
                        if (uiState.displayMode ==
                                PlayerSubtitleDisplayMode.bilingual &&
                            (cue?.translation ?? '').isNotEmpty) ...<Widget>[
                          const SizedBox(height: 6),
                          Text(
                            cue!.translation,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: tokens.textSecondary,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ],
                    ),
        ),
      ),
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
      spacing: 6,
      runSpacing: 6,
      children: analyzedTokens.map((tok) {
        final isSelected = selectedWord != null &&
            tok.normalized.isNotEmpty &&
            tok.normalized == selectedWord!.toLowerCase();
        final isBlind = displayMode == PlayerSubtitleDisplayMode.blind;
        final revealInBlind =
            prefs.blindRevealUnfamiliarOnly && tok.isUnfamiliar;
        final masked = isBlind && tok.isWord && !revealInBlind;
        final highlightUnfamiliar = !masked && tok.isUnfamiliar;

        var display = masked ? '' : tok.surface;
        var textColor = tokens.textPrimary;
        var textFamily = tokens.subtitleFontFamily;
        var textSize = 20.0;
        var textWeight = FontWeight.w600;
        var padding = const EdgeInsets.symmetric(horizontal: 2, vertical: 1);
        BoxDecoration? boxDeco;

        if (isSelected) {
          textColor = tokens.accentPrimary;
          boxDeco = BoxDecoration(
            color: tokens.accentPrimarySoft,
            borderRadius: BorderRadius.circular(4),
          );
        } else if (highlightUnfamiliar) {
          switch (tokens.vocabHighlightStyle) {
            case VocabHighlightStyle.underline:
              textColor = tokens.accentAcoustic;
              textWeight = FontWeight.w700;
            case VocabHighlightStyle.brush:
              textColor = tokens.accentPrimary;
              padding = const EdgeInsets.symmetric(horizontal: 5, vertical: 1);
              boxDeco = BoxDecoration(
                color: tokens.accentPrimarySoft,
                borderRadius: BorderRadius.circular(4),
              );
            case VocabHighlightStyle.bracket:
              textColor = tokens.accentAcoustic;
              textFamily = tokens.monoFontFamily;
              textSize = 15.5;
              display = '[$display]';
              boxDeco = BoxDecoration(
                color: tokens.accentAcousticSoft,
                borderRadius: BorderRadius.circular(4),
              );
          }
        }

        if (masked) {
          textColor = tokens.textPrimary.withValues(alpha: 0);
          textFamily = tokens.monoFontFamily;
          boxDeco = BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: tokens.textSecondary,
                width: tokens.borderWidth * 2,
              ),
            ),
          );
        }

        final useUnderline = highlightUnfamiliar &&
            tokens.vocabHighlightStyle == VocabHighlightStyle.underline;

        return InkWell(
          onTap: tok.normalized.isEmpty
              ? null
              : () => onTapWord(tok.normalized),
          borderRadius: BorderRadius.circular(4),
          child: Container(
            constraints: masked ? const BoxConstraints(minWidth: 44) : null,
            margin: masked ? const EdgeInsets.symmetric(horizontal: 2) : null,
            padding: padding,
            decoration: boxDeco,
            child: Text(
              display,
              style: TextStyle(
                color: textColor,
                fontFamily: textFamily,
                fontSize: textSize,
                fontWeight: textWeight,
                height: 1.55,
                decoration: useUnderline ? TextDecoration.underline : null,
                decorationColor:
                    useUnderline ? tokens.accentAcoustic : null,
                decorationThickness:
                    useUnderline ? tokens.borderWidth * 2 : null,
              ),
            ),
          ),
        );
      }).toList(growable: false),
    );
  }
}

class _TransportToolbar extends StatelessWidget {
  const _TransportToolbar({
    required this.uiState,
    required this.controller,
    this.onOpenTrackManager,
    this.onOpenSentenceStudy,
  });

  final PlayerUiState uiState;
  final IntensivePlayerController controller;
  final VoidCallback? onOpenTrackManager;
  final VoidCallback? onOpenSentenceStudy;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final pos = uiState.playback.position;
    final dur = uiState.playback.duration;
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(tokens.buttonRadius),
    );

    final loopButton = uiState.isSingleLoopEnabled
        ? FilledButton(
            key: const ValueKey<String>('player_loop_btn'),
            onPressed: controller.toggleSingleCueLoop,
            style: FilledButton.styleFrom(
              backgroundColor: tokens.accentPrimarySoft,
              foregroundColor: tokens.accentPrimary,
              shape: buttonShape,
            ),
            child: const Text('A-B 循环'),
          )
        : OutlinedButton(
            key: const ValueKey<String>('player_loop_btn'),
            onPressed: controller.toggleSingleCueLoop,
            style: OutlinedButton.styleFrom(
              foregroundColor: tokens.textPrimary,
              shape: buttonShape,
            ),
            child: const Text('A-B 循环'),
          );
    final shadowButton = uiState.isShadowingExpanded
        ? FilledButton.icon(
            key: const ValueKey<String>('player_shadow_toggle_btn'),
            onPressed: controller.toggleShadowingExpanded,
            style: FilledButton.styleFrom(
              backgroundColor: tokens.accentAcousticSoft,
              foregroundColor: tokens.accentAcoustic,
              shape: buttonShape,
            ),
            icon: const Icon(Icons.mic_none, size: 17),
            label: const Text('影子跟读'),
          )
        : OutlinedButton.icon(
            key: const ValueKey<String>('player_shadow_toggle_btn'),
            onPressed: controller.toggleShadowingExpanded,
            style: OutlinedButton.styleFrom(
              foregroundColor: tokens.textPrimary,
              shape: buttonShape,
            ),
            icon: const Icon(Icons.mic_none, size: 17),
            label: const Text('影子跟读'),
          );
    final clipperButton = uiState.isClipperExpanded
        ? FilledButton(
            key: const ValueKey<String>('player_clipper_toggle_btn'),
            onPressed: controller.toggleClipperExpanded,
            style: FilledButton.styleFrom(
              backgroundColor: tokens.accentAcousticSoft,
              foregroundColor: tokens.accentAcoustic,
              shape: buttonShape,
            ),
            child: const Text('◄▢►'),
          )
        : OutlinedButton(
            key: const ValueKey<String>('player_clipper_toggle_btn'),
            onPressed: controller.toggleClipperExpanded,
            style: OutlinedButton.styleFrom(
              foregroundColor: tokens.textPrimary,
              shape: buttonShape,
            ),
            child: const Text('◄▢►'),
          );

    return Card(
      color: tokens.bgSurface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IconButton(
                  key: const ValueKey<String>('player_prev_cue_btn'),
                  tooltip: '上一句 (←)',
                  onPressed: () => controller.stepCue(-1),
                  icon: const Icon(Icons.skip_previous),
                ),
                FilledButton.icon(
                  key: const ValueKey<String>('player_play_pause_btn'),
                  onPressed: controller.togglePlayPause,
                  icon: Icon(
                    uiState.playback.isPlaying ? Icons.pause : Icons.play_arrow,
                  ),
                  label: Text(uiState.playback.isPlaying ? '暂停' : '播放'),
                ),
                IconButton(
                  key: const ValueKey<String>('player_next_cue_btn'),
                  tooltip: '下一句 (→)',
                  onPressed: () => controller.stepCue(1),
                  icon: const Icon(Icons.skip_next),
                ),
              ],
            ),
            Text(
              '${_fmtDur(pos)} / ${_fmtDur(dur)}',
              style: TextStyle(
                color: tokens.textSecondary,
                fontFamily: tokens.monoFontFamily,
                fontSize: 12,
              ),
            ),
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                loopButton,
                PopupMenuButton<double>(
                  key: const ValueKey<String>('player_rate_menu'),
                  onSelected: controller.setSpeed,
                  itemBuilder: (_) => const <double>[
                    0.6,
                    0.8,
                    1.0,
                    1.2,
                    1.4,
                    1.6,
                  ]
                      .map(
                        (r) => PopupMenuItem<double>(
                          value: r,
                          child: Text('${r.toStringAsFixed(1)}x'),
                        ),
                      )
                      .toList(growable: false),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.bgElevated,
                      borderRadius: BorderRadius.circular(tokens.buttonRadius),
                      border: Border.all(
                        color: tokens.borderSubtle,
                        width: tokens.borderWidth,
                      ),
                    ),
                    child: Text(
                      '${uiState.playback.rate.toStringAsFixed(1)}x',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontFamily: tokens.monoFontFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                Tooltip(
                  message: '模式：${uiState.displayMode.label}',
                  child: OutlinedButton(
                    key: const ValueKey<String>('player_sub_mode_btn'),
                    onPressed: controller.cycleDisplayMode,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Text('模式：'),
                        Text(
                          uiState.displayMode.label,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('player_sub_hide_btn'),
                  tooltip: '隐藏/恢复字幕',
                  onPressed: controller.toggleSubtitleHidden,
                  icon: Icon(
                    uiState.isSubtitleHidden
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                ),
                if (uiState.activeCue != null)
                  IconButton(
                    key: const ValueKey<String>('player_sentence_info_btn'),
                    tooltip: '句型精讲 (i)',
                    onPressed: onOpenSentenceStudy,
                    icon: const Icon(Icons.info_outline),
                  ),
                shadowButton,
                clipperButton,
                if (onOpenTrackManager != null)
                  IconButton(
                    tooltip: '字幕轨道管理',
                    onPressed: onOpenTrackManager,
                    icon: const Icon(Icons.tune),
                  ),
              ],
            ),
          ],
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
  final Widget Function(BuildContext context, String? selectedWord, PlayerCueItem? cue)?
      customBuilder;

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
              meaningZh: '离线词库暂无详释（支持手动收入闪卡）',
              meaningEn: '',
            ));

    final compactButtonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(tokens.buttonRadius),
    );
    final compactButtonStyle = OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: tokens.textPrimary,
      shape: compactButtonShape,
      side: BorderSide(
        color: tokens.borderSubtle,
        width: tokens.borderWidth,
      ),
    );

    return Card(
      key: const ValueKey<String>('player_dict_card'),
      color: tokens.bgSurface,
      child: Padding(
        padding: const EdgeInsets.all(14),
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
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: tokens.accentPrimarySoft,
                    borderRadius: BorderRadius.circular(tokens.pillRadius),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    child: Text(
                      entry?.cefr.label ?? activeLevel.label,
                      style: TextStyle(
                        color: tokens.accentPrimary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (entry == null)
              Text(
                '点击字幕中的任意单词查看释义与双口音发音',
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 13,
                ),
              )
            else ...<Widget>[
              Text(
                entry.lemma,
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  OutlinedButton.icon(
                    key: const ValueKey<String>('pronounce_uk_btn'),
                    onPressed: () => unawaited(
                      speaker.speak(
                        entry.lemma,
                        accent: PronunciationAccent.uk,
                      ),
                    ),
                    style: compactButtonStyle,
                    icon: const Icon(Icons.volume_up, size: 15),
                    label: const Text('UK'),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey<String>('pronounce_us_btn'),
                    onPressed: () => unawaited(
                      speaker.speak(
                        entry.lemma,
                        accent: PronunciationAccent.us,
                      ),
                    ),
                    style: compactButtonStyle,
                    icon: const Icon(Icons.record_voice_over, size: 15),
                    label: const Text('US'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '${entry.lemma} · ${entry.pos} ${entry.meaningZh}',
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 13,
                ),
              ),
              if (profileService != null) ...<Widget>[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey<String>('add_word_flashcard_btn'),
                    onPressed: () async {
                      final res = await profileService.saveWordToFlashcard(
                        languageCode:
                            uiState.launchRequest.primaryLanguageCode ?? 'en',
                        entry: entry,
                        contextSentence: uiState.activeCue?.text,
                        contextTrans: uiState.activeCue?.translation,
                        mediaId: uiState.launchRequest.mediaId,
                        timestampMs: uiState.activeCue?.startMs,
                      );
                      if (!context.mounted) return;
                      final msg = res.isOk
                          ? '已收入单词闪卡：${entry.lemma}'
                          : res.errorOrNull!.message;
                      ScaffoldMessenger.maybeOf(context)
                          ?.showSnackBar(SnackBar(content: Text(msg)));
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: tokens.accentPrimary,
                      foregroundColor: tokens.onAccentPrimary,
                      shape: compactButtonShape,
                    ),
                    icon: const Icon(Icons.add, size: 15),
                    label: const Text('收入闪卡'),
                  ),
                ),
              ],
            ],
          ],
        ),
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
    return Card(
      key: const ValueKey<String>('player_transcript_card'),
      color: tokens.bgSurface,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '同步字幕流',
              style: TextStyle(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: cues.isEmpty
                  ? Center(
                      child: Text(
                        '暂无字幕轨道',
                        style: TextStyle(color: tokens.textSecondary),
                      ),
                    )
                  : ListView.separated(
                      itemCount: cues.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (_, idx) {
                        final c = cues[idx];
                        final active = idx == activeIndex;
                        final rowDecoration = BoxDecoration(
                          color: active
                              ? tokens.accentPrimarySoft
                              : tokens.bgElevated,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: active
                                ? tokens.accentPrimary
                                : tokens.borderSubtle,
                            width: tokens.borderWidth,
                          ),
                        );
                        return DecoratedBox(
                          decoration: rowDecoration,
                          child: Material(
                            color: tokens.bgSurface.withValues(alpha: 0),
                            borderRadius: BorderRadius.circular(8),
                            child: InkWell(
                              key: ValueKey<String>('player_cue_row_$idx'),
                              onTap: () => onTapCue(idx),
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Text(
                                            c.text,
                                            style: TextStyle(
                                              color: active
                                                  ? tokens.accentPrimary
                                                  : tokens.textPrimary,
                                              fontWeight: active
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              fontSize: 13,
                                            ),
                                          ),
                                          if (c.translation.isNotEmpty) ...<Widget>[
                                            const SizedBox(height: 3),
                                            Text(
                                              c.translation,
                                              style: TextStyle(
                                                color: tokens.textSecondary,
                                                fontSize: 11.5,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      _fmtDur(
                                        Duration(milliseconds: c.startMs),
                                      ),
                                      style: TextStyle(
                                        color: tokens.textSecondary,
                                        fontFamily: tokens.monoFontFamily,
                                        fontSize: 11,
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
            ),
          ],
        ),
      ),
    );
  }
}
