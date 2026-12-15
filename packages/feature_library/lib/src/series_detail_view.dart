import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'library_models.dart';
import 'library_providers.dart';

/// Series Detail screen displaying ordered episodes (`分集`), aggregated
/// captured vocabulary (`单词`), aggregated clips (`切片`), and `+ 添加分集`.
class SeriesDetailView extends ConsumerWidget {
  const SeriesDetailView({
    super.key,
    required this.containerId,
    required this.onBack,
    required this.onOpenEpisode,
    this.onAddEpisodes,
    this.onSmartDelete,
  });

  final String containerId;
  final VoidCallback onBack;
  final ValueChanged<String> onOpenEpisode;
  final VoidCallback? onAddEpisodes;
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
          onSmartDelete: onSmartDelete,
        ),
      ),
    );
  }
}

class _SeriesDetailBody extends StatelessWidget {
  const _SeriesDetailBody({
    required this.series,
    required this.onBack,
    required this.onOpenEpisode,
    this.onAddEpisodes,
    this.onSmartDelete,
  });

  final SeriesDetailSnapshot series;
  final VoidCallback onBack;
  final ValueChanged<String> onOpenEpisode;
  final VoidCallback? onAddEpisodes;
  final ValueChanged<String>? onSmartDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final hasEpisodes = series.episodes.isNotEmpty;
    final resumeEp =
        hasEpisodes ? series.episodes[series.resumeEpisodeIndex] : null;
    final resumeLabelNum = series.resumeEpisodeIndex + 1;

    return DefaultTabController(
      length: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: <Widget>[
                OutlinedButton.icon(
                  key: const ValueKey<String>('series_detail_back_btn'),
                  onPressed: onBack,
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
                        '共 ${series.episodes.length} 集',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onAddEpisodes != null)
                  OutlinedButton.icon(
                    key: const ValueKey<String>('series_add_episodes_btn'),
                    onPressed: onAddEpisodes,
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('+ 添加分集'),
                  ),
                if (onSmartDelete != null) ...<Widget>[
                  const SizedBox(width: 8),
                  TextButton(
                    key: const ValueKey<String>('series_delete_btn'),
                    onPressed: () => onSmartDelete!(series.id),
                    style: TextButton.styleFrom(foregroundColor: tokens.danger),
                    child: const Text('删除剧集'),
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
                    ? () => onOpenEpisode(resumeEp.id)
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
                ListView.separated(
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
                        onTap: () => onOpenEpisode(ep.id),
                      ),
                    );
                  },
                ),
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
