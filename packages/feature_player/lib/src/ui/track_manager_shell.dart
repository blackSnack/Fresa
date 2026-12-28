import 'dart:math' as math;

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:material_ui/material_ui.dart';

import '../application/audio_track_session_controller.dart';
import '../application/player_subtitle_facades.dart';
import '../application/subtitle_track_models.dart';
import '../application/track_and_skip_models.dart';
import 'audio_track_detail_page.dart';
import 'audio_track_tab_view.dart';
import 'subtitle_track_manager_sheet.dart';

/// Top-level tab inside the unified Track Manager (`轨道管理`, D30).
enum TrackManagerTab {
  subtitle('字幕轨道'),
  audio('音频轨道');

  const TrackManagerTab(this.label);
  final String label;
}

/// Unified Track Manager container upgrading `字幕轨道管理` to `轨道管理` (D30–D38).
///
/// Hosts two level-1 tabs (`字幕轨道` and `音频轨道`), neither of which displays
/// delay values or adjustment controls. Opening an audio track's settings icon
/// pushes [AudioTrackDetailPage] inside the same container without changing the
/// active playback track.
class TrackManagerShell extends StatefulWidget {
  const TrackManagerShell({
    super.key,
    required this.subtitleTabBuilder,
    required this.audioController,
    this.initialTab = TrackManagerTab.subtitle,
    this.isSeriesEpisode = false,
    this.embeddedInDrawer = false,
    this.onClose,
    this.subtitleHeaderTitleOverride,
    this.onSubtitleBack,
    this.subtitleLeadingKey,
    this.subtitleCloseKey,
  });

  final WidgetBuilder subtitleTabBuilder;
  final AudioTrackSessionController audioController;
  final TrackManagerTab initialTab;
  final bool isSeriesEpisode;
  final bool embeddedInDrawer;
  final VoidCallback? onClose;

  /// Optional title override when the embedded subtitle tab navigates to a
  /// nested view (e.g. `主轨字幕` / `副轨字幕`).
  final String? subtitleHeaderTitleOverride;
  final VoidCallback? onSubtitleBack;
  final Key? subtitleLeadingKey;
  final Key? subtitleCloseKey;

  @override
  State<TrackManagerShell> createState() => _TrackManagerShellState();
}

class _TrackManagerShellState extends State<TrackManagerShell> {
  final ScrollController _scrollController = ScrollController();
  late TrackManagerTab _activeTab;
  String? _editingAudioTrackId;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab;
  }

  @override
  void didUpdateWidget(covariant TrackManagerShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.subtitleHeaderTitleOverride !=
        widget.subtitleHeaderTitleOverride) {
      _resetScrollToTop();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _resetScrollToTop() {
    if (_scrollController.hasClients && _scrollController.offset != 0) {
      _scrollController.jumpTo(0);
    }
  }

  AudioTrackDescriptor? _findTrack(
    AudioTrackSessionState state,
    String? trackId,
  ) {
    if (trackId == null) return null;
    for (final track in state.tracks) {
      if (track.id == trackId) return track;
    }
    return null;
  }

  Future<void> _handleApplyAudioToSeries() async {
    final result = await widget.audioController.applyActiveTrackToSeries();
    if (!mounted) return;
    result.fold(
      onOk: (outcome) => showEchoToast(
        context,
        outcome.skippedEpisodeCount > 0
            ? '已应用到 ${outcome.updatedEpisodeCount} 集，跳过 ${outcome.skippedEpisodeCount} 集未匹配分集'
            : '已应用到 ${outcome.updatedEpisodeCount} 集',
      ),
      onErr: (error) => showEchoToast(context, error.message, isError: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final pad = widget.embeddedInDrawer
        ? const EdgeInsets.fromLTRB(12, 10, 12, 18)
        : const EdgeInsets.fromLTRB(16, 12, 16, 20);

    return StreamBuilder<AudioTrackSessionState>(
      stream: widget.audioController.stateStream,
      initialData: widget.audioController.state,
      builder: (context, snapshot) {
        final audioState = snapshot.data ?? widget.audioController.state;
        final editingTrack = _activeTab == TrackManagerTab.audio
            ? _findTrack(audioState, _editingAudioTrackId)
            : null;
        final showingSubtitleDetail =
            _activeTab == TrackManagerTab.subtitle &&
                widget.subtitleHeaderTitleOverride != null;
        final showingLevel2 = editingTrack != null || showingSubtitleDetail;

        final headerTitle = editingTrack != null
            ? editingTrack.title
            : (showingSubtitleDetail
                ? widget.subtitleHeaderTitleOverride!
                : '轨道管理');

        final VoidCallback? onBack = editingTrack != null
            ? () => setState(() => _editingAudioTrackId = null)
            : (showingSubtitleDetail ? widget.onSubtitleBack : null);

        final closeCallback = widget.onClose ??
            (!widget.embeddedInDrawer
                ? () => Navigator.of(context).pop()
                : null);

        final showAudioSeriesFooter = _activeTab == TrackManagerTab.audio &&
            editingTrack == null &&
            widget.isSeriesEpisode &&
            audioState.tracks.isNotEmpty;

        final content = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: EdgeInsets.fromLTRB(pad.left, pad.top, pad.right, 10),
              child: EchoModalHeader(
                title: headerTitle,
                leadingKey: _activeTab == TrackManagerTab.subtitle
                    ? (widget.subtitleLeadingKey ??
                        const ValueKey<String>('track_mgr_back_btn'))
                    : const ValueKey<String>('track_mgr_back_btn'),
                closeKey: _activeTab == TrackManagerTab.subtitle
                    ? (widget.subtitleCloseKey ??
                        const ValueKey<String>('track_mgr_close_btn'))
                    : const ValueKey<String>('track_mgr_close_btn'),
                onBack: onBack,
                onClose: widget.embeddedInDrawer ? null : closeCallback,
              ),
            ),
            if (!showingLevel2)
              Padding(
                padding: EdgeInsets.fromLTRB(pad.left, 0, pad.right, 12),
                child: EchoSegmentedControl<TrackManagerTab>(
                  value: _activeTab,
                  onChanged: (tab) {
                    if (tab == _activeTab && _editingAudioTrackId == null) {
                      return;
                    }
                    setState(() {
                      _activeTab = tab;
                      _editingAudioTrackId = null;
                    });
                    _resetScrollToTop();
                  },
                  options: const <EchoSegmentOption<TrackManagerTab>>[
                    EchoSegmentOption<TrackManagerTab>(
                      key: ValueKey<String>('track_tab_subtitle'),
                      value: TrackManagerTab.subtitle,
                      label: '字幕轨道',
                    ),
                    EchoSegmentOption<TrackManagerTab>(
                      key: ValueKey<String>('track_tab_audio'),
                      value: TrackManagerTab.audio,
                      label: '音频轨道',
                    ),
                  ],
                ),
              ),
            Expanded(
              child: SingleChildScrollView(
                controller: _scrollController,
                padding: EdgeInsets.fromLTRB(
                  pad.left,
                  showingSubtitleDetail ? 4 : 0,
                  pad.right,
                  showAudioSeriesFooter ? 12 : pad.bottom,
                ),
                child: switch ((_activeTab, editingTrack)) {
                  (TrackManagerTab.subtitle, _) =>
                    widget.subtitleTabBuilder(context),
                  (TrackManagerTab.audio, final AudioTrackDescriptor track) =>
                    AudioTrackDetailPage(
                      track: track,
                      config: audioState.configFor(track.id),
                      isActiveTrack: audioState.activeTrackId == track.id,
                      onDelayChanged: (delayMs) => widget.audioController
                          .updateTrackAdjustment(
                        trackId: track.id,
                        delayMs: delayMs,
                      ),
                      onGainChanged: (gainDb) => widget.audioController
                          .updateTrackAdjustment(
                        trackId: track.id,
                        gainDb: gainDb,
                      ),
                      onResetDelay: () =>
                          widget.audioController.resetTrackDelay(track.id),
                      onResetGain: () =>
                          widget.audioController.resetTrackGain(track.id),
                    ),
                  (TrackManagerTab.audio, null) => AudioTrackTabView(
                      tracks: audioState.tracks,
                      activeTrackId: audioState.activeTrackId,
                      isSeriesEpisode: widget.isSeriesEpisode,
                      isApplyingBatch: audioState.isApplyingBatch,
                      showSeriesFooter: false,
                      onSelectTrack: (trackId) =>
                          widget.audioController.selectTrack(trackId),
                      onOpenTrackSettings: (track) =>
                          setState(() => _editingAudioTrackId = track.id),
                      onApplyToSeries:
                          widget.isSeriesEpisode ? _handleApplyAudioToSeries : null,
                    ),
                },
              ),
            ),
            if (showAudioSeriesFooter)
              DecoratedBox(
                key: const ValueKey<String>('audio_series_footer'),
                decoration: BoxDecoration(
                  color: tokens.bgCanvas,
                  border: Border(top: tokens.subtleBorderSide),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    pad.left,
                    10,
                    pad.right,
                    math.max(10.0, pad.bottom - 6.0),
                  ),
                  child: AudioSeriesApplySwitchRow(
                    isApplyingBatch: audioState.isApplyingBatch,
                    onConfirmedApply: _handleApplyAudioToSeries,
                  ),
                ),
              ),
          ],
        );

        if (widget.embeddedInDrawer) {
          return content;
        }

        // Option 1 (#266): keep a steady height across subtitle/audio tabs
        // and level-2 details so switching never jumps the modal top edge.
        final deviceClass = EchoDeviceClassScope.of(context);
        final isPhone = deviceClass.formFactor == DeviceFormFactor.phone;
        final screenHeight = MediaQuery.sizeOf(context).height;
        final preferredHeight = isPhone
            ? (screenHeight * 0.62).clamp(420.0, 620.0)
            : (screenHeight * 0.68).clamp(420.0, 640.0);

        return Material(
          key: const ValueKey<String>('track_manager_shell_surface'),
          color: tokens.bgCanvas,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(tokens.sheetRadius),
          ),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final effectiveHeight = constraints.hasBoundedHeight
                    ? math.min(preferredHeight, constraints.maxHeight)
                    : preferredHeight;
                return SizedBox(
                  height: effectiveHeight,
                  child: content,
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// Shared host coordinating [TrackManagerShell] and embedded
/// [SubtitleTrackManagerSheet] across modal and fullscreen drawer surfaces.
class UnifiedTrackManagerHost extends StatefulWidget {
  const UnifiedTrackManagerHost({
    super.key,
    required this.mediaId,
    required this.title,
    required this.sourceScheme,
    required this.sourceUri,
    this.httpHeaders,
    required this.repository,
    required this.pickLocalSubtitle,
    required this.audioController,
    required this.isSeriesEpisode,
    required this.onTrackUpdated,
    this.embeddedInDrawer = false,
  });

  final String mediaId;
  final String title;
  final String sourceScheme;
  final String sourceUri;
  final Map<String, String>? httpHeaders;
  final PlayerSubtitleTrackFacade repository;
  final LocalSubtitlePicker pickLocalSubtitle;
  final AudioTrackSessionController audioController;
  final bool isSeriesEpisode;
  final ValueChanged<AlignedSubtitleTrack> onTrackUpdated;
  final bool embeddedInDrawer;

  @override
  State<UnifiedTrackManagerHost> createState() =>
      _UnifiedTrackManagerHostState();
}

class _UnifiedTrackManagerHostState extends State<UnifiedTrackManagerHost> {
  final ValueNotifier<SubtitleSlot?> _slotController =
      ValueNotifier<SubtitleSlot?>(null);
  String? _subtitleDetailTitle;

  @override
  void dispose() {
    _slotController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TrackManagerShell(
      audioController: widget.audioController,
      isSeriesEpisode: widget.isSeriesEpisode,
      embeddedInDrawer: widget.embeddedInDrawer,
      subtitleHeaderTitleOverride: _subtitleDetailTitle,
      subtitleLeadingKey: widget.embeddedInDrawer
          ? null
          : const ValueKey<String>('sub_mgr_close_btn'),
      subtitleCloseKey: widget.embeddedInDrawer
          ? null
          : (_subtitleDetailTitle != null
              ? const ValueKey<String>('track_mgr_close_btn')
              : const ValueKey<String>('sub_mgr_close_btn')),
      onSubtitleBack: () => _slotController.value = null,
      subtitleTabBuilder: (_) => SubtitleTrackManagerSheet(
        mediaId: widget.mediaId,
        repository: widget.repository,
        pickLocalSubtitle: widget.pickLocalSubtitle,
        initialSearchQuery: widget.title,
        sourceScheme: widget.sourceScheme,
        sourceUri: widget.sourceUri,
        httpHeaders: widget.httpHeaders,
        audioController: widget.audioController,
        embeddedInDrawer: widget.embeddedInDrawer,
        showOuterHeader: false,
        slotController: _slotController,
        onDetailTitleChanged: (nextTitle) {
          if (!mounted) return;
          setState(() => _subtitleDetailTitle = nextTitle);
        },
        onTrackUpdated: widget.onTrackUpdated,
      ),
    );
  }
}
