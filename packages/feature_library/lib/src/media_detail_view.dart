import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'library_models.dart';
import 'library_providers.dart';

typedef OpenPlayerFromDetailCallback = void Function(
  String mediaId, {
  int initialPositionMs,
});

/// Single Media Detail view displaying overview, source-missing recovery,
/// subtitle transcript stream (jump-to-cue), captured vocabulary, and clips.
class MediaDetailView extends ConsumerWidget {
  const MediaDetailView({
    super.key,
    required this.mediaId,
    required this.onBack,
    required this.onOpenPlayer,
    this.onRelinkSource,
    this.onSmartDelete,
  });

  final String mediaId;
  final VoidCallback onBack;
  final OpenPlayerFromDetailCallback onOpenPlayer;
  final ValueChanged<String>? onRelinkSource;
  final ValueChanged<String>? onSmartDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = EchoStyleTokens.of(context);
    final detailAsync = ref.watch(mediaDetailProvider(mediaId));

    return detailAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(
        child: Text(
          '加载详情失败: $err',
          style: TextStyle(color: tokens.danger),
        ),
      ),
      data: (result) => result.fold(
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
        onOk: (detail) => _DetailBody(
          detail: detail,
          onBack: onBack,
          onOpenPlayer: onOpenPlayer,
          onRelinkSource: onRelinkSource,
          onSmartDelete: onSmartDelete,
        ),
      ),
    );
  }
}

class _DetailBody extends StatelessWidget {
  const _DetailBody({
    required this.detail,
    required this.onBack,
    required this.onOpenPlayer,
    this.onRelinkSource,
    this.onSmartDelete,
  });

  final MediaDetailSnapshot detail;
  final VoidCallback onBack;
  final OpenPlayerFromDetailCallback onOpenPlayer;
  final ValueChanged<String>? onRelinkSource;
  final ValueChanged<String>? onSmartDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final progressPct = detail.durationMs <= 0
        ? 0
        : ((detail.lastPositionMs / detail.durationMs) * 100)
            .clamp(0, 100)
            .round();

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
                  key: const ValueKey<String>('detail_back_btn'),
                  onPressed: onBack,
                  icon: const Icon(Icons.arrow_back, size: 16),
                  label: const Text('返回资料库'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    detail.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (onSmartDelete != null)
                  TextButton(
                    key: const ValueKey<String>('detail_delete_btn'),
                    onPressed: () => onSmartDelete!(detail.id),
                    style: TextButton.styleFrom(foregroundColor: tokens.danger),
                    child: const Text('删除'),
                  ),
              ],
            ),
          ),
          if (detail.sourceStatus != MediaSourceStatus.available)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Container(
                key: const ValueKey<String>('detail_missing_banner'),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: tokens.bgElevated,
                  borderRadius: BorderRadius.circular(tokens.cardRadius),
                  border: Border.all(
                    color: tokens.danger,
                    width: tokens.borderWidth,
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.warning_amber_rounded, color: tokens.danger),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        detail.sourceStatus == MediaSourceStatus.missing
                            ? '原文件已移动或丢失（单词与已剥离切片依然可用）'
                            : '无法连接服务器（单词与已剥离切片依然可用）',
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    TextButton(
                      key: const ValueKey<String>('detail_relink_btn'),
                      onPressed: onRelinkSource == null
                          ? null
                          : () => onRelinkSource!(detail.id),
                      child: Text(
                        detail.sourceStatus == MediaSourceStatus.missing
                            ? '重新定位'
                            : '重试',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: tokens.bgElevated,
                        borderRadius: BorderRadius.circular(tokens.cardRadius),
                      ),
                      child: Icon(
                        detail.mediaType == 'audio'
                            ? Icons.headphones
                            : Icons.movie_outlined,
                        color: tokens.accentPrimary,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            detail.title,
                            style: TextStyle(
                              color: tokens.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '来源：${detail.sourceLabel} · 时长：${_fmtMs(detail.durationMs)} · 进度 $progressPct%',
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
              ),
            ),
          ),
          TabBar(
            labelColor: tokens.accentPrimary,
            unselectedLabelColor: tokens.textSecondary,
            indicatorColor: tokens.accentPrimary,
            tabs: <Widget>[
              Tab(text: '字幕 (${detail.cues.length})'),
              Tab(text: '单词 (${detail.words.length})'),
              Tab(text: '切片 (${detail.clips.length})'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: <Widget>[
                _CuesTab(
                  cues: detail.cues,
                  canPlay: detail.canPlay,
                  onTapCue: (cue) => onOpenPlayer(
                    detail.id,
                    initialPositionMs: cue.startMs,
                  ),
                ),
                _WordsTab(words: detail.words),
                _ClipsTab(clips: detail.clips),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton(
                key: const ValueKey<String>('detail_play_cta'),
                onPressed: detail.canPlay
                    ? () => onOpenPlayer(
                          detail.id,
                          initialPositionMs: detail.lastPositionMs,
                        )
                    : null,
                child: Text(detail.hasProgress ? '继续学习' : '开始学习'),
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

class _CuesTab extends StatelessWidget {
  const _CuesTab({
    required this.cues,
    required this.canPlay,
    required this.onTapCue,
  });

  final List<LibrarySubtitleCue> cues;
  final bool canPlay;
  final ValueChanged<LibrarySubtitleCue> onTapCue;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    if (cues.isEmpty) {
      return Center(
        child: Text(
          '暂无字幕内容，可在播放器内挂载外挂字幕',
          style: TextStyle(color: tokens.textSecondary),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: cues.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final cue = cues[idx];
        return Card(
          key: ValueKey<String>('detail_cue_$idx'),
          child: ListTile(
            enabled: canPlay,
            onTap: canPlay ? () => onTapCue(cue) : null,
            title: Text(cue.text),
            subtitle: cue.translation.isNotEmpty
                ? Text(
                    cue.translation,
                    style: TextStyle(color: tokens.textSecondary),
                  )
                : null,
            trailing: Text(
              _DetailBody._fmtMs(cue.startMs),
              style: TextStyle(
                color: tokens.textSecondary,
                fontFamily: tokens.monoFontFamily,
                fontSize: 12,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WordsTab extends StatelessWidget {
  const _WordsTab({required this.words});

  final List<MediaVocabItem> words;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    if (words.isEmpty) {
      return Center(
        child: Text(
          '暂无已收藏生词，可在精听点词时手动收入闪卡',
          style: TextStyle(color: tokens.textSecondary),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: words.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final w = words[idx];
        return Card(
          key: ValueKey<String>('detail_word_${w.id}'),
          child: ListTile(
            title: Text(w.word),
            subtitle: Text(w.meaning),
            trailing: w.cefrLevel != null
                ? Chip(label: Text(w.cefrLevel!))
                : null,
          ),
        );
      },
    );
  }
}

class _ClipsTab extends StatelessWidget {
  const _ClipsTab({required this.clips});

  final List<MediaClipSummary> clips;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    if (clips.isEmpty) {
      return Center(
        child: Text(
          '暂无已保存切片',
          style: TextStyle(color: tokens.textSecondary),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: clips.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final c = clips[idx];
        return Card(
          key: ValueKey<String>('detail_clip_${c.id}'),
          child: ListTile(
            leading: Icon(Icons.graphic_eq, color: tokens.accentAcoustic),
            title: Text(c.title),
            subtitle: Text(
              '${_DetailBody._fmtMs(c.startMs)} - ${_DetailBody._fmtMs(c.endMs)}',
            ),
            trailing: Text(
              c.isSourceDetached ? '独立切片' : '已剥离 80KB',
              style: TextStyle(
                color: tokens.textSecondary,
                fontSize: 12,
              ),
            ),
          ),
        );
      },
    );
  }
}
