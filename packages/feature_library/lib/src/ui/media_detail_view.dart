import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/library_providers.dart';
import '../application/library_view_models.dart';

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
    this.onSpeakWord,
  });

  final String mediaId;
  final VoidCallback onBack;
  final OpenPlayerFromDetailCallback onOpenPlayer;
  final ValueChanged<String>? onRelinkSource;
  final ValueChanged<String>? onSmartDelete;
  final ValueChanged<String>? onSpeakWord;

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
          onSpeakWord: onSpeakWord,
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
    this.onSpeakWord,
  });

  final MediaDetailVm detail;
  final VoidCallback onBack;
  final OpenPlayerFromDetailCallback onOpenPlayer;
  final ValueChanged<String>? onRelinkSource;
  final ValueChanged<String>? onSmartDelete;
  final ValueChanged<String>? onSpeakWord;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final isMissing = detail.sourceStatus != LibrarySourceStatusVm.available;
    final tabLabels = <String>[
      '字幕 (${detail.cues.length})',
      '单词 (${detail.words.length})',
      '切片 (${detail.clips.length})',
    ];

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
                    key: const ValueKey<String>('detail_back_btn'),
                    onPressed: onBack,
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        detail.title,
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
                  if (onSmartDelete != null)
                    TextButton(
                      key: const ValueKey<String>('detail_delete_btn'),
                      onPressed: () => onSmartDelete!(detail.id),
                      style: TextButton.styleFrom(
                        foregroundColor: tokens.danger,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: const Text('删除'),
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Consumer(
                                builder: (context, ref, _) {
                                  final coverHash = detail.coverBlobHash;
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
                                      'detail_cover_art',
                                    ),
                                    borderRadius: radius,
                                    child: SizedBox(
                                      width: 80,
                                      height: 96,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient:
                                              EchoV6Palettes.coverGradient(0),
                                        ),
                                        child: coverBytes == null
                                            ? null
                                            : Image.memory(
                                                coverBytes,
                                                key: const ValueKey<String>(
                                                  'detail_cover_image',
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
                                        detail.isHostedOnRemotePeer
                                            ? '${_typeLabel(detail.mediaType)} · 位于电脑端'
                                            : '${_typeLabel(detail.mediaType)} · ${detail.sourceLabel}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: tokens.textSecondary,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      detail.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: tokens.textPrimary,
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 9),
                                    if (isMissing && onRelinkSource != null)
                                      _DetailChip(
                                        label: switch (detail.sourceStatus) {
                                          LibrarySourceStatusVm.missing => '重新定位',
                                          LibrarySourceStatusVm.sourceUnavailable =>
                                            '重新关联',
                                          _ => '重试连接',
                                        },
                                        onTap: () =>
                                            onRelinkSource!(detail.id),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (isMissing) ...<Widget>[
                            const SizedBox(height: 12),
                            Container(
                              key: const ValueKey<String>(
                                'detail_missing_banner',
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.dangerSoft,
                                borderRadius: BorderRadius.circular(
                                  tokens.controlRadius,
                                ),
                                border: Border.fromBorderSide(
                                  tokens.subtleBorderSide,
                                ),
                              ),
                              child: Row(
                                children: <Widget>[
                                  EchoV6Icon(
                                    EchoV6IconKind.info,
                                    size: 16,
                                    color: tokens.danger,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      switch (detail.sourceStatus) {
                                        LibrarySourceStatusVm.missing =>
                                          '原文件已移动或丢失（单词与已剥离切片依然可用）',
                                        LibrarySourceStatusVm.sourceUnavailable =>
                                          '来源不可用：关联的全局连接已移除（单词与已剥离切片依然可用）',
                                        _ => '无法连接服务器（单词与已剥离切片依然可用）',
                                      },
                                      style: TextStyle(
                                        color: tokens.textPrimary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (detail.isPrimaryLanguageMismatch) ...<Widget>[
                            const SizedBox(height: 12),
                            Container(
                              key: const ValueKey<String>(
                                'detail_language_mismatch_banner',
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.accentAcousticSoft,
                                borderRadius: BorderRadius.circular(
                                  tokens.controlRadius,
                                ),
                                border: Border.fromBorderSide(
                                  tokens.subtleBorderSide,
                                ),
                              ),
                              child: Row(
                                children: <Widget>[
                                  EchoV6Icon(
                                    EchoV6IconKind.info,
                                    size: 16,
                                    color: tokens.accentAcoustic,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '主字幕语种${_mismatchLangSuffix(detail.primaryLanguageCode)}与当前学习语库不一致：播放、字幕与 AB 循环仍可正常使用；词汇分析、闪卡创建与听写生成已暂停，语种匹配后自动恢复。',
                                      style: TextStyle(
                                        color: tokens.textPrimary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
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
                      for (final label in tabLabels) Tab(text: label),
                    ],
                  ),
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
                      _WordsTab(
                        words: detail.words,
                        onSpeakWord: onSpeakWord,
                      ),
                      _ClipsTab(clips: detail.clips),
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
                      width: double.infinity,
                      height: 46,
                      child: FilledButton(
                        key: const ValueKey<String>('detail_play_cta'),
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
                        onPressed: detail.canPlay
                            ? () => onOpenPlayer(
                                  detail.id,
                                  initialPositionMs: detail.lastPositionMs,
                                )
                            : null,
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

class _CuesTab extends StatelessWidget {
  const _CuesTab({
    required this.cues,
    required this.canPlay,
    required this.onTapCue,
  });

  final List<LibrarySubtitleCueVm> cues;
  final bool canPlay;
  final ValueChanged<LibrarySubtitleCueVm> onTapCue;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    if (cues.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            '暂无字幕内容，可在播放器内挂载外挂字幕',
            textAlign: TextAlign.center,
            style: TextStyle(color: tokens.textSecondary),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      itemCount: cues.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final cue = cues[idx];
        return _DetailSurface(
          key: ValueKey<String>('detail_cue_$idx'),
          onTap: canPlay ? () => onTapCue(cue) : null,
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      cue.text,
                      style: TextStyle(
                        color: canPlay
                            ? tokens.textPrimary
                            : tokens.textTertiary,
                        fontSize: 13,
                      ),
                    ),
                    if (cue.translation.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 3),
                      Text(
                        cue.translation,
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                _DetailBody._fmtMs(cue.startMs),
                style: TextStyle(
                  color: tokens.accentPrimary,
                  fontFamily: tokens.monoFontFamily,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _WordsTab extends StatelessWidget {
  const _WordsTab({
    required this.words,
    this.onSpeakWord,
  });

  final List<MediaVocabItemVm> words;
  final ValueChanged<String>? onSpeakWord;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    if (words.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            '暂无已收藏生词，可在精听点词时手动收入闪卡',
            textAlign: TextAlign.center,
            style: TextStyle(color: tokens.textSecondary),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      itemCount: words.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final word = words[idx];
        return _DetailSurface(
          key: ValueKey<String>('detail_word_${word.id}'),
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
                        fontSize: 14,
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
              if (word.cefrLevel != null) ...<Widget>[
                _DetailBadge(
                  text: word.cefrLevel!,
                  bgColor: tokens.accentPrimarySoft,
                  fgColor: tokens.accentPrimary,
                ),
                const SizedBox(width: 6),
              ],
              if (onSpeakWord != null)
                IconButton(
                  key: ValueKey<String>('detail_word_speak_${word.id}'),
                  tooltip: '朗读 ${word.word}',
                  onPressed: () => onSpeakWord!(word.word),
                  icon: EchoV6Icon(
                    EchoV6IconKind.vol,
                    size: 17,
                    color: tokens.accentPrimary,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ClipsTab extends StatelessWidget {
  const _ClipsTab({required this.clips});

  final List<MediaClipSummaryVm> clips;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    if (clips.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            '暂无切片，在播放器中点击 ◄▢► 即可截取',
            textAlign: TextAlign.center,
            style: TextStyle(color: tokens.textSecondary),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      itemCount: clips.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final clip = clips[idx];
        return _DetailSurface(
          key: ValueKey<String>('detail_clip_${clip.id}'),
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
                      '${_DetailBody._fmtMs(clip.startMs)} - ${_DetailBody._fmtMs(clip.endMs)}',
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
              _DetailBadge(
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

class _DetailSurface extends StatelessWidget {
  const _DetailSurface({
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

class _DetailChip extends StatelessWidget {
  const _DetailChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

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
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(tokens.controlRadius),
            border: Border.fromBorderSide(tokens.subtleBorderSide),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: tokens.textPrimary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _DetailBadge extends StatelessWidget {
  const _DetailBadge({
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
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

String _typeLabel(String mediaType) => switch (mediaType) {
      'series' => '剧集',
      'podcast' => '播客',
      'audio' => '音频',
      _ => '视频',
    };

String _mismatchLangSuffix(String? code) {
  final trimmed = code?.trim();
  if (trimmed == null ||
      trimmed.isEmpty ||
      trimmed.toLowerCase() == 'und' ||
      trimmed.toLowerCase() == 'unknown') {
    return '';
  }
  return '（$trimmed）';
}
