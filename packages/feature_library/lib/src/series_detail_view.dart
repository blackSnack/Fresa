import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'library_models.dart';
import 'library_providers.dart';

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
    this.onRefreshPodcast,
    this.onSmartDelete,
  });

  final String containerId;
  final VoidCallback onBack;
  final ValueChanged<String> onOpenEpisode;
  final VoidCallback? onAddEpisodes;
  final Future<Result<int, EchoError>> Function(String containerId)?
      onRefreshPodcast;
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
          onRefreshPodcast: onRefreshPodcast,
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
    this.onRefreshPodcast,
    this.onSmartDelete,
  });

  final SeriesDetailSnapshot series;
  final VoidCallback onBack;
  final ValueChanged<String> onOpenEpisode;
  final VoidCallback? onAddEpisodes;
  final Future<Result<int, EchoError>> Function(String containerId)?
      onRefreshPodcast;
  final ValueChanged<String>? onSmartDelete;

  @override
  State<_SeriesDetailBody> createState() => _SeriesDetailBodyState();
}

class _SeriesDetailBodyState extends State<_SeriesDetailBody> {
  bool _refreshing = false;

  bool get _canRefreshPodcast =>
      widget.series.kind == 'podcast' &&
      widget.series.rssConnId != null &&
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
    final resumeEp =
        hasEpisodes ? series.episodes[series.resumeEpisodeIndex] : null;
    final resumeLabelNum = series.resumeEpisodeIndex + 1;
    final subtitleMeta = series.kind == 'podcast'
        ? '播客订阅 · 共 ${series.episodes.length} 集'
        : '共 ${series.episodes.length} 集';

    final episodeList = ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      itemCount: series.episodes.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final ep = series.episodes[idx];
        return Card(
          child: ListTile(
            key: ValueKey<String>('series_episode_${ep.id}'),
            leading: CircleAvatar(
              backgroundColor: tokens.accentPrimarySoft,
              child: Text(
                '${idx + 1}',
                style: TextStyle(
                  color: tokens.accentPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            title: Text(ep.title),
            subtitle: Text(
              ep.primaryLanguageCode != null
                  ? '字幕语种：${ep.primaryLanguageCode}'
                  : '未绑定主字幕',
              style: TextStyle(
                color: tokens.textSecondary,
                fontSize: 12,
              ),
            ),
            trailing: ep.sourceStatus == MediaSourceStatus.missing
                ? Chip(
                    label: Text(
                      '源文件丢失',
                      style: TextStyle(color: tokens.danger),
                    ),
                  )
                : const Icon(Icons.chevron_right),
            onTap: () => widget.onOpenEpisode(ep.id),
          ),
        );
      },
    );

    return DefaultTabController(
      length: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    OutlinedButton.icon(
                      key: const ValueKey<String>('series_detail_back_btn'),
                      onPressed: widget.onBack,
                      icon: const Icon(Icons.arrow_back, size: 16),
                      label: const Text('返回资料库'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            series.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: tokens.textPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            subtitleMeta,
                            style: TextStyle(
                              color: tokens.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (_canRefreshPodcast ||
                    widget.onAddEpisodes != null ||
                    widget.onSmartDelete != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: <Widget>[
                      if (_canRefreshPodcast)
                        OutlinedButton.icon(
                          key: const ValueKey<String>(
                            'series_refresh_podcast_btn',
                          ),
                          onPressed:
                              _refreshing ? null : _handleRefreshPodcast,
                          icon: Icon(
                            _refreshing ? Icons.sync : Icons.refresh,
                            size: 16,
                          ),
                          label: Text(_refreshing ? '刷新中...' : '刷新更新'),
                        ),
                      if (widget.onAddEpisodes != null)
                        OutlinedButton.icon(
                          key: const ValueKey<String>(
                            'series_add_episodes_btn',
                          ),
                          onPressed: widget.onAddEpisodes,
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('+ 添加分集'),
                        ),
                      if (widget.onSmartDelete != null)
                        TextButton(
                          key: const ValueKey<String>('series_delete_btn'),
                          onPressed: () => widget.onSmartDelete!(series.id),
                          style: TextButton.styleFrom(
                            foregroundColor: tokens.danger,
                          ),
                          child: const Text('删除剧集'),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (resumeEp != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: FilledButton.icon(
                key: const ValueKey<String>('series_resume_btn'),
                onPressed: resumeEp.sourceStatus == MediaSourceStatus.available
                    ? () => widget.onOpenEpisode(resumeEp.id)
                    : null,
                icon: const Icon(Icons.play_arrow),
                label: Text('继续学习（第 $resumeLabelNum 集）'),
              ),
            ),
          const SizedBox(height: 10),
          TabBar(
            tabs: <Tab>[
              Tab(text: '分集 (${series.episodes.length})'),
              Tab(text: '单词 (${series.words.length})'),
              Tab(text: '切片 (${series.clips.length})'),
            ],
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
                series.words.isEmpty
                    ? Center(
                        child: Text(
                          '暂无剧集词汇，点词收藏后将汇总于此',
                          style: TextStyle(color: tokens.textSecondary),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: series.words.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final w = series.words[idx];
                          return Card(
                            child: ListTile(
                              title: Text(w.word),
                              subtitle: Text(w.meaning),
                              trailing: w.cefrLevel == null
                                  ? null
                                  : Chip(label: Text(w.cefrLevel!)),
                            ),
                          );
                        },
                      ),
                series.clips.isEmpty
                    ? Center(
                        child: Text(
                          '暂无剧集切片，精听剪辑后将汇总于此',
                          style: TextStyle(color: tokens.textSecondary),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: series.clips.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final c = series.clips[idx];
                          return Card(
                            child: ListTile(
                              title: Text(c.title),
                              subtitle: Text(
                                '${(c.startMs / 1000).toStringAsFixed(1)}s - '
                                '${(c.endMs / 1000).toStringAsFixed(1)}s',
                              ),
                            ),
                          );
                        },
                      ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
