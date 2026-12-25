import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/library_providers.dart';
import '../application/library_view_models.dart';

/// Series Detail screen displaying ordered episodes (`分集`), aggregated
/// captured vocabulary (`单词`), aggregated clips (`切片`), `+ 添加分集`, and
/// RSS podcast `刷新更新` when bound to a podcast feed.
class SeriesDetailView extends ConsumerWidget {
  const SeriesDetailView({
    super.key,
    required this.containerId,
    required this.onBack,
    required this.onOpenEpisode,
    this.onAddEpisodes,
    this.onScrapeCover,
    this.onRefreshPodcast,
    this.onRelinkRssConnection,
    this.onSmartDelete,
  });

  final String containerId;
  final VoidCallback onBack;
  final ValueChanged<String> onOpenEpisode;
  final VoidCallback? onAddEpisodes;
  final VoidCallback? onScrapeCover;
  final Future<Result<int, EchoError>> Function(String containerId)?
      onRefreshPodcast;
  final ValueChanged<String>? onRelinkRssConnection;
  final ValueChanged<String>? onSmartDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = EchoStyleTokens.of(context);
    final seriesAsync = ref.watch(seriesDetailProvider(containerId));

    return seriesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(
        child: Text(
          '加载剧集详情失败: $err',
          style: TextStyle(color: tokens.danger),
        ),
      ),
      data: (res) => res.fold(
        onErr: (err) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(err.message, style: TextStyle(color: tokens.danger)),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: onBack,
                child: const Text('返回资料库'),
              ),
            ],
          ),
        ),
        onOk: (series) => _SeriesDetailBody(
          series: series,
          onBack: onBack,
          onOpenEpisode: onOpenEpisode,
          onAddEpisodes: onAddEpisodes,
          onScrapeCover: onScrapeCover,
          onRefreshPodcast: onRefreshPodcast,
          onRelinkRssConnection: onRelinkRssConnection,
          onSmartDelete: onSmartDelete,
        ),
      ),
    );
  }
}

class _SeriesDetailBody extends StatefulWidget {
  const _SeriesDetailBody({
    required this.series,
    required this.onBack,
    required this.onOpenEpisode,
    this.onAddEpisodes,
    this.onScrapeCover,
    this.onRefreshPodcast,
    this.onRelinkRssConnection,
    this.onSmartDelete,
  });

  final SeriesDetailVm series;
  final VoidCallback onBack;
  final ValueChanged<String> onOpenEpisode;
  final VoidCallback? onAddEpisodes;
  final VoidCallback? onScrapeCover;
  final Future<Result<int, EchoError>> Function(String containerId)?
      onRefreshPodcast;
  final ValueChanged<String>? onRelinkRssConnection;
  final ValueChanged<String>? onSmartDelete;

  @override
  State<_SeriesDetailBody> createState() => _SeriesDetailBodyState();
}

class _SeriesDetailBodyState extends State<_SeriesDetailBody> {
  bool _refreshing = false;

  bool get _canRefreshPodcast =>
      widget.series.kind == 'podcast' &&
      widget.series.rssConnId != null &&
      !widget.series.isRssConnectionMissing &&
      widget.onRefreshPodcast != null;

  Future<void> _handleRefreshPodcast() async {
    if (_refreshing || !_canRefreshPodcast) return;
    setState(() => _refreshing = true);
    try {
      final res = await widget.onRefreshPodcast!(widget.series.id);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.clearSnackBars();
      res.fold(
        onOk: (added) => messenger?.showSnackBar(
          SnackBar(
            content: Text(added > 0 ? '已更新新增 $added 集' : '已是最新，暂无新分集'),
          ),
        ),
        onErr: (err) => messenger?.showSnackBar(
          SnackBar(content: Text(err.message)),
        ),
      );
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final series = widget.series;
    final tokens = EchoStyleTokens.of(context);
    final hasEpisodes = series.episodes.isNotEmpty;
    final resumeIndex = hasEpisodes
        ? series.resumeEpisodeIndex
            .clamp(0, series.episodes.length - 1)
            .toInt()
        : 0;
    final resumeEp = hasEpisodes ? series.episodes[resumeIndex] : null;
    final sourceLabel = series.episodes
            .map((episode) => episode.sourceLabel)
            .firstWhere(
              (label) => label.isNotEmpty,
              orElse: () => series.kind == 'podcast' ? 'RSS' : '本地',
            );
    final typeLabel = series.kind == 'podcast' ? '播客' : '剧集';

    final episodeList = ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      itemCount: series.episodes.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final ep = series.episodes[idx];
        final episodeNumber = ep.episodeOrder > 0 ? ep.episodeOrder : idx + 1;
        final progressPct = ep.durationMs <= 0
            ? 0
            : ((ep.lastPositionMs / ep.durationMs) * 100).clamp(0, 100).round();
        final source = ep.sourceLabel.isEmpty ? sourceLabel : ep.sourceLabel;
        final isMissing = ep.sourceStatus != LibrarySourceStatusVm.available;
        final statusSuffix = switch (ep.sourceStatus) {
          LibrarySourceStatusVm.available => '',
          LibrarySourceStatusVm.missing => ' · 文件缺失',
          LibrarySourceStatusVm.offline => ' · 离线',
          LibrarySourceStatusVm.sourceUnavailable => ' · 来源不可用',
        };
        return _SeriesSurface(
          key: ValueKey<String>('series_episode_${ep.id}'),
          onTap: () => widget.onOpenEpisode(ep.id),
          child: Row(
            children: <Widget>[
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tokens.accentPrimarySoft,
                  borderRadius: BorderRadius.circular(tokens.controlRadius),
                ),
                child: Text(
                  '$episodeNumber',
                  style: TextStyle(
                    color: tokens.accentPrimary,
                    fontFamily: tokens.monoFontFamily,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      ep.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$source · ${_fmtMs(ep.durationMs)}$statusSuffix',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isMissing ? tokens.danger : tokens.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _SeriesProgressBadge(
                percent: progressPct,
                isMissing: isMissing,
              ),
            ],
          ),
        );
      },
    );

    return DefaultTabController(
      length: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            height: 52,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: <Widget>[
                  EchoNavButton.back(
                    key: const ValueKey<String>('series_detail_back_btn'),
                    onPressed: widget.onBack,
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        series.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  if (widget.onSmartDelete != null)
                    Container(
                      key: const ValueKey<String>('series_delete_btn'),
                      child: TextButton(
                        key: const ValueKey<String>('detail_delete_btn'),
                        onPressed: () => widget.onSmartDelete!(series.id),
                        style: TextButton.styleFrom(
                          foregroundColor: tokens.danger,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text('删除'),
                      ),
                    )
                  else
                    const SizedBox(width: 32),
                ],
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Consumer(
                            builder: (context, ref, _) {
                              final coverHash = series.coverBlobHash;
                              final coverBytes = coverHash == null ||
                                      coverHash.isEmpty
                                  ? null
                                  : ref
                                      .watch(
                                        libraryCoverBytesProvider(coverHash),
                                      )
                                      .valueOrNull;
                              final radius = BorderRadius.circular(
                                tokens.controlRadius,
                              );
                              return ClipRRect(
                                key: const ValueKey<String>(
                                  'series_detail_cover_art',
                                ),
                                borderRadius: radius,
                                child: SizedBox(
                                  width: 80,
                                  height: 96,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: EchoV6Palettes.coverGradient(0),
                                    ),
                                    child: coverBytes == null
                                        ? null
                                        : Image.memory(
                                            coverBytes,
                                            key: const ValueKey<String>(
                                              'series_detail_cover_image',
                                            ),
                                            fit: BoxFit.cover,
                                            gaplessPlayback: true,
                                          ),
                                  ),
                                ),
                              );
                            },
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: tokens.bgElevated,
                                    borderRadius: BorderRadius.circular(
                                      tokens.pillRadius,
                                    ),
                                  ),
                                  child: Text(
                                    series.kind == 'podcast' ? '播客订阅 · 共 ${series.episodes.length} 集' : '$typeLabel · $sourceLabel',
                                    style: TextStyle(
                                      color: tokens.textSecondary,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  series.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: tokens.textPrimary,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '共 ${series.episodes.length} 集',
                                  style: TextStyle(
                                    color: tokens.textSecondary,
                                    fontSize: 11,
                                  ),
                                ),
                                const SizedBox(height: 9),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: <Widget>[
                                    if (_canRefreshPodcast)
                                      _SeriesActionChip(
                                        key: const ValueKey<String>(
                                          'series_refresh_podcast_btn',
                                        ),
                                        label: _refreshing ? '刷新中...' : '刷新更新',
                                        icon: EchoV6IconKind.refresh,
                                        onTap: _refreshing
                                            ? null
                                            : _handleRefreshPodcast,
                                      ),
                                    if (series.isRssConnectionMissing &&
                                        widget.onRelinkRssConnection != null)
                                      _SeriesActionChip(
                                        key: const ValueKey<String>(
                                          'series_relink_rss_btn',
                                        ),
                                        label: '重新关联连接',
                                        icon: EchoV6IconKind.refresh,
                                        onTap: () => widget
                                            .onRelinkRssConnection!(series.id),
                                      ),
                                    if (series.isRssConnectionMissing)
                                      Container(
                                        key: const ValueKey<String>(
                                          'series_source_unavailable_badge',
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: tokens.dangerSoft,
                                          borderRadius: BorderRadius.circular(
                                            tokens.pillRadius,
                                          ),
                                        ),
                                        child: Text(
                                          '来源不可用',
                                          style: TextStyle(
                                            color: tokens.danger,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    if (widget.onAddEpisodes != null &&
                                        series.kind != 'podcast')
                                      _SeriesActionChip(
                                        key: const ValueKey<String>(
                                          'series_add_episodes_btn',
                                        ),
                                        label: '+ 添加分集',
                                        icon: EchoV6IconKind.folderStack,
                                        onTap: widget.onAddEpisodes,
                                      ),
                                    if (widget.onScrapeCover != null &&
                                        series.kind == 'series')
                                      _SeriesActionChip(
                                        key: const ValueKey<String>(
                                          'series_scrape_cover_btn',
                                        ),
                                        label: '刮削封面',
                                        icon: EchoV6IconKind.refresh,
                                        onTap: widget.onScrapeCover,
                                      ),
                                    if (resumeEp != null)
                                      Text(
                                        '第 ${resumeIndex + 1} 集待续',
                                        style: TextStyle(
                                          color: tokens.textSecondary,
                                          fontSize: 11,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: 40,
                  child: TabBar(
                    labelColor: tokens.textPrimary,
                    unselectedLabelColor: tokens.textSecondary,
                    labelStyle: TextStyle(
                      color: tokens.textPrimary,
                      fontFamily: tokens.uiFontFamily,
                      fontFamilyFallback: tokens.uiFontFamilyFallback,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                    unselectedLabelStyle: TextStyle(
                      color: tokens.textSecondary,
                      fontFamily: tokens.uiFontFamily,
                      fontFamilyFallback: tokens.uiFontFamilyFallback,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 12),
                    indicator: UnderlineTabIndicator(
                      borderSide: BorderSide(
                        color: tokens.accentPrimary,
                        width: 2,
                      ),
                    ),
                    indicatorSize: TabBarIndicatorSize.label,
                    dividerColor: tokens.borderSubtle,
                    dividerHeight: tokens.borderWidth,
                    splashFactory: NoSplash.splashFactory,
                    overlayColor: WidgetStatePropertyAll<Color>(
                      tokens.accentPrimarySoft.withValues(alpha: 0.08),
                    ),
                    tabs: <Widget>[
                      Tab(text: '分集 (${series.episodes.length})'),
                      Tab(text: '单词 (${series.words.length})'),
                      Tab(text: '切片 (${series.clips.length})'),
                    ],
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    children: <Widget>[
                      _canRefreshPodcast
                          ? RefreshIndicator(
                              onRefresh: _handleRefreshPodcast,
                              child: episodeList,
                            )
                          : episodeList,
                      _SeriesWordsTab(words: series.words),
                      _SeriesClipsTab(clips: series.clips),
                    ],
                  ),
                ),
              ],
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  tokens.bgCanvas.withValues(alpha: 0),
                  tokens.bgCanvas,
                ],
              ),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: SizedBox(
                      key: const ValueKey<String>('series_resume_btn'),
                      width: double.infinity,
                      height: 46,
                      child: FilledButton(
                        key: const ValueKey<String>('series_play_cta'),
                        style: FilledButton.styleFrom(
                          backgroundColor: tokens.accentPrimary,
                          foregroundColor: tokens.onAccentPrimary,
                          disabledBackgroundColor: tokens.bgElevated,
                          disabledForegroundColor: tokens.textTertiary,
                          minimumSize: Size.zero,
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          textStyle: TextStyle(
                            fontFamily: tokens.uiFontFamily,
                            fontFamilyFallback: tokens.uiFontFamilyFallback,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: resumeEp == null ||
                                resumeEp.sourceStatus !=
                                    LibrarySourceStatusVm.available
                            ? null
                            : () => widget.onOpenEpisode(resumeEp.id),
                        child: const Text('继续学习'),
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
  }

  static String _fmtMs(int ms) {
    final totalSec = (ms / 1000).floor();
    final mins = (totalSec ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSec % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }
}

class _SeriesWordsTab extends StatelessWidget {
  const _SeriesWordsTab({required this.words});

  final List<MediaVocabItemVm> words;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    if (words.isEmpty) {
      return Center(
        child: Text(
          '暂无剧集词汇，点词收藏后将汇总于此',
          style: TextStyle(color: tokens.textSecondary),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      itemCount: words.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final word = words[idx];
        return _SeriesSurface(
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      word.word,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      word.meaning,
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (word.cefrLevel != null)
                _SeriesBadge(
                  text: word.cefrLevel!,
                  bgColor: tokens.accentPrimarySoft,
                  fgColor: tokens.accentPrimary,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _SeriesClipsTab extends StatelessWidget {
  const _SeriesClipsTab({required this.clips});

  final List<MediaClipSummaryVm> clips;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    if (clips.isEmpty) {
      return Center(
        child: Text(
          '暂无剧集切片，精听剪辑后将汇总于此',
          style: TextStyle(color: tokens.textSecondary),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      itemCount: clips.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final clip = clips[idx];
        return _SeriesSurface(
          child: Row(
            children: <Widget>[
              EchoV6Icon(
                EchoV6IconKind.wave,
                size: 18,
                color: tokens.accentAcoustic,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      clip.title,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${_SeriesDetailBodyState._fmtMs(clip.startMs)} - ${_SeriesDetailBodyState._fmtMs(clip.endMs)}',
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontFamily: tokens.monoFontFamily,
                     fontFamilyFallback: tokens.monoFontFamilyFallback,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              _SeriesBadge(
                text: '独立音频',
                bgColor: tokens.accentAcousticSoft,
                fgColor: tokens.accentAcoustic,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SeriesSurface extends StatelessWidget {
  const _SeriesSurface({
    super.key,
    required this.child,
    this.onTap,
  });

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final radius = BorderRadius.circular(tokens.cardRadius);
    return Material(
      color: tokens.bgSurface,
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.fromBorderSide(tokens.subtleBorderSide),
            boxShadow: tokens.cardShadows,
          ),
          child: child,
        ),
      ),
    );
  }
}

class _SeriesActionChip extends StatelessWidget {
  const _SeriesActionChip({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final EchoV6IconKind icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Material(
      color: tokens.bgElevated,
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(tokens.controlRadius),
            border: Border.fromBorderSide(tokens.subtleBorderSide),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              EchoV6Icon(icon, size: 14, color: tokens.textSecondary),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SeriesProgressBadge extends StatelessWidget {
  const _SeriesProgressBadge({
    required this.percent,
    required this.isMissing,
  });

  final int percent;
  final bool isMissing;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return _SeriesBadge(
      text: '$percent%',
      bgColor: isMissing ? tokens.bgElevated : tokens.accentPrimarySoft,
      fgColor: isMissing ? tokens.danger : tokens.accentPrimary,
    );
  }
}

class _SeriesBadge extends StatelessWidget {
  const _SeriesBadge({
    required this.text,
    required this.bgColor,
    required this.fgColor,
  });

  final String text;
  final Color bgColor;
  final Color fgColor;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: fgColor,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          fontFamily: tokens.monoFontFamily,
        ),
      ),
    );
  }
}
