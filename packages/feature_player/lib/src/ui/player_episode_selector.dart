import 'dart:math' as math;

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:material_ui/material_ui.dart';

/// Distilled, pure-overlay episode selector list shared by the normal player
/// modal (`showEchoModal`) and fullscreen right drawer / portrait bottom sheet
/// (ADR-0012, #354).
///
/// Design spec E3 invariants:
/// - Preserves natural episode order (`Ep2` before `Ep10`).
/// - Renders ONLY episode order / equalizer, title, duration, source label
///   (`本地` / `SMB` / `WebDAV` / `RSS`), progress status, and in-progress bar.
/// - Zero subtitle-type labels, zero detached-source copy, zero auto-next toggle,
///   zero sort/search chrome.
/// - Offline SMB items are expressed exclusively via red-bordered `SMB` badge +
///   red `离线` status label (bound to `tokens.danger` / `tokens.dangerSoft`).
class PlayerEpisodeSelectorPanel extends StatefulWidget {
  const PlayerEpisodeSelectorPanel({
    super.key,
    required this.seriesTitle,
    required this.episodes,
    required this.currentMediaId,
    required this.isPlaying,
    required this.onSelectEpisode,
    required this.onClose,
    this.showGrabHandle = false,
  });

  final String seriesTitle;
  final List<PlayerEpisodeSummary> episodes;
  final String currentMediaId;
  final bool isPlaying;
  final ValueChanged<String> onSelectEpisode;
  final VoidCallback onClose;
  final bool showGrabHandle;

  @override
  State<PlayerEpisodeSelectorPanel> createState() =>
      _PlayerEpisodeSelectorPanelState();
}

class _PlayerEpisodeSelectorPanelState
    extends State<PlayerEpisodeSelectorPanel> {
  final ScrollController _scrollController = ScrollController();

  static const double _estimatedRowExtent = 62.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToCurrent());
  }

  @override
  void didUpdateWidget(covariant PlayerEpisodeSelectorPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentMediaId != widget.currentMediaId) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToCurrent());
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToCurrent() {
    if (!mounted || !_scrollController.hasClients) return;
    final idx =
        widget.episodes.indexWhere((ep) => ep.id == widget.currentMediaId);
    if (idx <= 0) return;
    final target = math.max(0.0, (idx - 1) * _estimatedRowExtent);
    final maxScroll = _scrollController.position.maxScrollExtent;
    _scrollController.jumpTo(target.clamp(0.0, maxScroll));
  }

  static String _formatDuration(int durationMs) {
    final totalSec = math.max(0, durationMs ~/ 1000);
    final hours = totalSec ~/ 3600;
    final mins = (totalSec % 3600) ~/ 60;
    final secs = totalSec % 60;
    final mm = mins.toString().padLeft(2, '0');
    final ss = secs.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final curIdx =
        widget.episodes.indexWhere((ep) => ep.id == widget.currentMediaId);
    final displayIndex = curIdx >= 0 ? curIdx + 1 : 1;

    return Column(
      mainAxisSize: MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (widget.showGrabHandle)
          Padding(
            padding: const EdgeInsets.only(top: 9, bottom: 2),
            child: Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: tokens.textTertiary.withValues(alpha: 0.42),
                  borderRadius: BorderRadius.circular(tokens.pillRadius),
                ),
              ),
            ),
          ),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 11),
          decoration: BoxDecoration(
            border: Border(bottom: tokens.subtleBorderSide),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      widget.seriesTitle.trim().isEmpty
                          ? '选集'
                          : widget.seriesTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$displayIndex / ${widget.episodes.length}',
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontFamily: tokens.monoFontFamily,
                        fontFamilyFallback: tokens.monoFontFamilyFallback,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              EchoNavButton.close(
                key: const ValueKey<String>('episode_selector_close_btn'),
                size: 28,
                iconSize: 13,
                onPressed: widget.onClose,
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 14),
            itemCount: widget.episodes.length,
            separatorBuilder: (_, __) => const SizedBox(height: 4),
            itemBuilder: (context, index) {
              final ep = widget.episodes[index];
              final isCurrent = ep.id == widget.currentMediaId;
              return _EpisodeRow(
                key: ValueKey<String>('episode_selector_row_${ep.id}'),
                episode: ep,
                displayOrder: ep.episodeOrder > 0 ? ep.episodeOrder : index + 1,
                isCurrent: isCurrent,
                isPlaying: widget.isPlaying,
                durationText: _formatDuration(ep.durationMs),
                onTap: () {
                  if (isCurrent) {
                    widget.onClose();
                    return;
                  }
                  if (ep.isOffline) {
                    final epNum =
                        ep.episodeOrder > 0 ? ep.episodeOrder : index + 1;
                    showEchoToast(
                      context,
                      'Ep$epNum 离线，已保持当前播放',
                      tone: EchoToastTone.error,
                    );
                    return;
                  }
                  widget.onClose();
                  widget.onSelectEpisode(ep.id);
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({
    super.key,
    required this.episode,
    required this.displayOrder,
    required this.isCurrent,
    required this.isPlaying,
    required this.durationText,
    required this.onTap,
  });

  final PlayerEpisodeSummary episode;
  final int displayOrder;
  final bool isCurrent;
  final bool isPlaying;
  final String durationText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final isOffline = episode.isOffline;
    final pct = episode.progressPercent;
    final isDone = episode.isCompleted;
    final showProgressBar = !isOffline && pct > 0 && !isDone;

    final String rightLabel;
    final Color rightColor;
    final bool rightUseMono;
    if (isCurrent) {
      rightLabel = isPlaying ? '播放中' : '已暂停';
      rightColor = tokens.accentPrimary;
      rightUseMono = false;
    } else if (isOffline) {
      rightLabel = '离线';
      rightColor = tokens.danger;
      rightUseMono = false;
    } else if (isDone) {
      rightLabel = '已播完';
      rightColor = tokens.success;
      rightUseMono = false;
    } else if (pct > 0) {
      rightLabel = '$pct%';
      rightColor = tokens.textTertiary;
      rightUseMono = true;
    } else {
      rightLabel = '未播';
      rightColor = tokens.textTertiary;
      rightUseMono = false;
    }

    final Color badgeBg = isCurrent
        ? tokens.accentPrimary
        : (isOffline ? tokens.dangerSoft : tokens.bgElevated);
    final Color badgeFg = isCurrent
        ? tokens.onAccentPrimary
        : (isOffline ? tokens.danger : tokens.textSecondary);

    final rowBg = isCurrent ? tokens.accentPrimarySoft : Colors.transparent;
    final rowBorder = isCurrent
        ? tokens.accentPrimary.withValues(alpha: 0.38)
        : Colors.transparent;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: rowBg,
            borderRadius: BorderRadius.circular(tokens.controlRadius),
            border: Border.all(color: rowBorder, width: tokens.borderWidth),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(tokens.controlRadius),
            child: Stack(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        alignment: Alignment.center,
                        child: isCurrent
                            ? _MiniEqualizerIcon(
                                color: badgeFg,
                                active: isPlaying,
                              )
                            : Text(
                                displayOrder.toString().padLeft(2, '0'),
                                style: TextStyle(
                                  color: badgeFg,
                                  fontFamily: tokens.monoFontFamily,
                                  fontFamilyFallback:
                                      tokens.monoFontFamilyFallback,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              episode.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: isOffline
                                    ? tokens.textSecondary
                                    : tokens.textPrimary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: <Widget>[
                                Text(
                                  durationText,
                                  style: TextStyle(
                                    color: tokens.textSecondary,
                                    fontFamily: tokens.monoFontFamily,
                                    fontFamilyFallback:
                                        tokens.monoFontFamilyFallback,
                                    fontSize: 11,
                                  ),
                                ),
                                if (episode.sourceLabel
                                    .trim()
                                    .isNotEmpty) ...<Widget>[
                                  const SizedBox(width: 6),
                                  Container(
                                    key: ValueKey<String>(
                                      'episode_source_badge_${episode.id}',
                                    ),
                                    height: 17,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: isOffline
                                          ? tokens.dangerSoft
                                          : tokens.bgElevated,
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(
                                        color: isOffline
                                            ? tokens.danger
                                            : tokens.borderSubtle,
                                        width: tokens.borderWidth,
                                      ),
                                    ),
                                    child: Text(
                                      episode.sourceLabel,
                                      style: TextStyle(
                                        color: isOffline
                                            ? tokens.danger
                                            : tokens.textSecondary,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        height: 1.0,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        rightLabel,
                        key: ValueKey<String>(
                          'episode_status_label_${episode.id}',
                        ),
                        style: TextStyle(
                          color: rightColor,
                          fontFamily:
                              rightUseMono ? tokens.monoFontFamily : null,
                          fontFamilyFallback: rightUseMono
                              ? tokens.monoFontFamilyFallback
                              : null,
                          fontSize: 11,
                          fontWeight:
                              isOffline ? FontWeight.w700 : FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (showProgressBar)
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: 0,
                    child: SizedBox(
                      height: 2,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: episode.progressFraction,
                          child: Container(
                            decoration: BoxDecoration(
                              color:
                                  tokens.accentPrimary.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(
                                tokens.pillRadius,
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
      ),
    );
  }
}

class _MiniEqualizerIcon extends StatelessWidget {
  const _MiniEqualizerIcon({
    required this.color,
    required this.active,
  });

  final Color color;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final heights = active
        ? const <double>[6.0, 11.0, 7.5]
        : const <double>[4.5, 4.5, 4.5];
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        for (var i = 0; i < heights.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 2),
          Container(
            width: 2,
            height: heights[i],
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ],
    );
  }
}
