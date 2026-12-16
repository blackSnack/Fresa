import 'dart:typed_data';

import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_srs/engine_srs.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'flashcard_providers.dart';
import 'flashcard_settings_sheet.dart';

/// Signature invoked when tapping the circular source thumbnail on an attached card.
typedef JumpToSourceCallback = void Function(String mediaId, int timestampMs);

/// Signature invoked to play extracted M4A clip audio bytes at [speed].
typedef PlayAudioBytesCallback = Future<void> Function(
  Uint8List m4aBytes,
  double speed,
);

/// Tab 3 Flashcards review workspace with frozen 5-control footer bar
/// (`...`, `简单`, `翻转`, `忘记`, original media circular thumbnail).
class FlashcardsView extends ConsumerStatefulWidget {
  const FlashcardsView({
    super.key,
    this.onJumpToSource,
    this.onPlayAudioBytes,
  });

  final JumpToSourceCallback? onJumpToSource;
  final PlayAudioBytesCallback? onPlayAudioBytes;

  @override
  ConsumerState<FlashcardsView> createState() => _FlashcardsViewState();
}

class _FlashcardsViewState extends ConsumerState<FlashcardsView> {
  static const double _splitBreakpoint = 900.0;

  bool _isFlipped = false;
  int _selectedListIndex = 0;
  DateTime _cardShownAt = DateTime.now();
  String? _lastPlayedSummary;

  void _resetFlipForCardChanged(int queueLength) {
    if (_selectedListIndex >= queueLength && queueLength > 0) {
      _selectedListIndex = 0;
    }
    _isFlipped = false;
    _cardShownAt = DateTime.now();
  }

  Future<void> _playCardAudio(
    FlashcardViewItem item,
    FlashcardSettings settings,
  ) async {
    final hash = item.card.audioBlobHash;
    if (hash != null && hash.isNotEmpty) {
      final bytes = await ref.read(flashcardsCasAssetStoreProvider).readBytes(hash);
      if (bytes != null && bytes.isNotEmpty) {
        if (widget.onPlayAudioBytes != null) {
          await widget.onPlayAudioBytes!(bytes, settings.audioSpeed);
        }
        if (mounted) {
          setState(() {
            _lastPlayedSummary = '已播放离线切片音频 (${bytes.length} B)';
          });
        }
        return;
      }
    }

    final speaker = ref.read(flashcardsPronunciationProvider);
    final accent = settings.englishAccentTag == 'en-US'
        ? PronunciationAccent.us
        : PronunciationAccent.uk;
    await speaker.speak(item.card.frontText, accent: accent);
    if (mounted) {
      setState(() {
        _lastPlayedSummary =
            '已朗读（${accent == PronunciationAccent.us ? 'US' : 'UK'}）';
      });
    }
  }

  Future<void> _submitRating(
    FlashcardViewItem item,
    FsrsRating rating,
  ) async {
    final elapsedMs = DateTime.now().difference(_cardShownAt).inMilliseconds;
    final repo = ref.read(flashcardRepositoryProvider);
    final res = await repo.reviewCard(
      cardId: item.card.id,
      rating: rating,
      elapsedMs: elapsedMs < 0 ? 0 : elapsedMs,
    );
    if (!mounted) return;
    res.fold(
      onOk: (_) {
        setState(() {
          _isFlipped = false;
          _cardShownAt = DateTime.now();
          _lastPlayedSummary = null;
        });
        ref.read(flashcardRefreshTickProvider.notifier).state++;
      },
      onErr: (err) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      ),
    );
  }

  Future<void> _handleMoreAction(FlashcardViewItem item, String action) async {
    final repo = ref.read(flashcardRepositoryProvider);
    if (action == 'edit_note') {
      final controller = TextEditingController(text: item.card.backMeaning ?? '');
      final edited = await showDialog<String>(
        context: context,
        builder: (dialogCtx) => AlertDialog(
          title: const Text('编辑闪卡笔记'),
          content: TextField(
            key: const ValueKey<String>('fc_edit_note_field'),
            controller: controller,
            maxLines: 3,
            decoration: const InputDecoration(hintText: '输入释义或笔记'),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              key: const ValueKey<String>('fc_edit_note_save_btn'),
              onPressed: () => Navigator.of(dialogCtx).pop(controller.text),
              child: const Text('保存'),
            ),
          ],
        ),
      );
      controller.dispose();
      if (edited == null || !mounted) return;
      await repo.editCardNote(item.card.id, edited);
      if (mounted) ref.read(flashcardRefreshTickProvider.notifier).state++;
    } else if (action == 'toggle_archive') {
      final isArchived = item.card.status == 'archived';
      await repo.setArchived(item.card.id, archived: !isArchived);
      if (mounted) {
        setState(() => _isFlipped = false);
        ref.read(flashcardRefreshTickProvider.notifier).state++;
      }
    } else if (action == 'delete') {
      await repo.deleteCard(item.card.id);
      if (mounted) {
        setState(() => _isFlipped = false);
        ref.read(flashcardRefreshTickProvider.notifier).state++;
      }
    }
  }

  void _handleThumbnailTap(FlashcardViewItem item) {
    if (item.isSourceDetached || item.card.mediaId == null) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            content: Text('原资源已从资料库移除，已保留离线切片音频'),
          ),
        );
      return;
    }
    final ts = item.card.timestampMs ?? item.clipStartMs ?? 0;
    widget.onJumpToSource?.call(item.card.mediaId!, ts);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final statusFilter = ref.watch(flashcardStatusFilterProvider);
    final category = ref.watch(flashcardCategoryProvider);
    final isCardMode = ref.watch(flashcardIsCardModeProvider);
    final settings = ref.watch(flashcardSettingsProvider).valueOrNull ??
        const FlashcardSettings();
    final cardsAsync = ref.watch(flashcardsListProvider);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.space): () {
          setState(() => _isFlipped = !_isFlipped);
        },
      },
      child: Focus(
        autofocus: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _buildHeaderBar(
              context,
              tokens: tokens,
              statusFilter: statusFilter,
              category: category,
              isCardMode: isCardMode,
            ),
            Expanded(
              child: cardsAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (err, _) => Center(
                  child: Text(
                    '加载闪卡失败: $err',
                    style: TextStyle(color: tokens.danger),
                  ),
                ),
                data: (items) {
                  if (items.isEmpty) {
                    return _EmptyQueueState(statusFilter: statusFilter);
                  }
                  if (_selectedListIndex >= items.length) {
                    _selectedListIndex = 0;
                  }
                  final activeItem = items[_selectedListIndex];

                  return LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth > _splitBreakpoint;
                      if (isWide) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                flex: 3,
                                child: _buildCardStage(
                                  tokens: tokens,
                                  item: activeItem,
                                  settings: settings,
                                  positionLabel:
                                      '${_selectedListIndex + 1} / ${items.length}',
                                ),
                              ),
                              const SizedBox(width: 16),
                              SizedBox(
                                width: 290,
                                child: _QueueListPanel(
                                  items: items,
                                  selectedIndex: _selectedListIndex,
                                  onSelect: (idx) {
                                    setState(() {
                                      _selectedListIndex = idx;
                                      _resetFlipForCardChanged(items.length);
                                    });
                                  },
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      return Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                        child: isCardMode
                            ? _buildCardStage(
                                tokens: tokens,
                                item: activeItem,
                                settings: settings,
                                positionLabel:
                                    '${_selectedListIndex + 1} / ${items.length}',
                              )
                            : _QueueListPanel(
                                items: items,
                                selectedIndex: _selectedListIndex,
                                onSelect: (idx) {
                                  setState(() {
                                    _selectedListIndex = idx;
                                    _resetFlipForCardChanged(items.length);
                                    ref
                                        .read(
                                          flashcardIsCardModeProvider.notifier,
                                        )
                                        .state = true;
                                  });
                                },
                              ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderBar(
    BuildContext context, {
    required EchoStyleTokens tokens,
    required FlashcardStatusFilter statusFilter,
    required FlashcardCategory? category,
    required bool isCardMode,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Row(
        children: <Widget>[
          PopupMenuButton<FlashcardStatusFilter>(
            key: const ValueKey<String>('fc_filter_menu'),
            initialValue: statusFilter,
            tooltip: '筛选',
            padding: EdgeInsets.zero,
            onSelected: (next) {
              setState(() {
                _selectedListIndex = 0;
                _isFlipped = false;
              });
              ref.read(flashcardStatusFilterProvider.notifier).state = next;
            },
            itemBuilder: (_) => <PopupMenuEntry<FlashcardStatusFilter>>[
              PopupMenuItem<FlashcardStatusFilter>(
                key: const ValueKey<String>('fc_filter_due'),
                value: FlashcardStatusFilter.dueToday,
                child: Text(
                  '${statusFilter == FlashcardStatusFilter.dueToday ? '✓ ' : ''}今日待复习',
                ),
              ),
              PopupMenuItem<FlashcardStatusFilter>(
                key: const ValueKey<String>('fc_filter_all'),
                value: FlashcardStatusFilter.all,
                child: Text(
                  '${statusFilter == FlashcardStatusFilter.all ? '✓ ' : ''}全部',
                ),
              ),
              PopupMenuItem<FlashcardStatusFilter>(
                key: const ValueKey<String>('fc_filter_archived'),
                value: FlashcardStatusFilter.archived,
                child: Text(
                  '${statusFilter == FlashcardStatusFilter.archived ? '✓ ' : ''}已归档',
                ),
              ),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: tokens.bgElevated,
                borderRadius: BorderRadius.circular(tokens.pillRadius),
                border: Border.all(
                  color: tokens.borderSubtle,
                  width: tokens.borderWidth,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '筛选',
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.expand_more,
                    size: 16,
                    color: tokens.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _buildCategoryPill(
                    tokens: tokens,
                    key: const ValueKey<String>('fc_cat_all'),
                    label: '全部',
                    selected: category == null,
                    onTap: () {
                      setState(() {
                        _selectedListIndex = 0;
                        _isFlipped = false;
                      });
                      ref.read(flashcardCategoryProvider.notifier).state = null;
                    },
                  ),
                  const SizedBox(width: 6),
                  _buildCategoryPill(
                    tokens: tokens,
                    key: const ValueKey<String>('fc_cat_word'),
                    label: '单词',
                    selected: category == FlashcardCategory.word,
                    onTap: () {
                      setState(() {
                        _selectedListIndex = 0;
                        _isFlipped = false;
                      });
                      ref.read(flashcardCategoryProvider.notifier).state =
                          FlashcardCategory.word;
                    },
                  ),
                  const SizedBox(width: 6),
                  _buildCategoryPill(
                    tokens: tokens,
                    key: const ValueKey<String>('fc_cat_subtitle'),
                    label: '字幕',
                    selected: category == FlashcardCategory.subtitle,
                    onTap: () {
                      setState(() {
                        _selectedListIndex = 0;
                        _isFlipped = false;
                      });
                      ref.read(flashcardCategoryProvider.notifier).state =
                          FlashcardCategory.subtitle;
                    },
                  ),
                  const SizedBox(width: 6),
                  _buildCategoryPill(
                    tokens: tokens,
                    key: const ValueKey<String>('fc_cat_clip'),
                    label: '片段',
                    selected: category == FlashcardCategory.clip,
                    onTap: () {
                      setState(() {
                        _selectedListIndex = 0;
                        _isFlipped = false;
                      });
                      ref.read(flashcardCategoryProvider.notifier).state =
                          FlashcardCategory.clip;
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            key: const ValueKey<String>('flashcard_view_mode_toggle'),
            tooltip: isCardMode ? '切换列表视图' : '切换卡片视图',
            padding: EdgeInsets.zero,
            onPressed: () {
              ref.read(flashcardIsCardModeProvider.notifier).state = !isCardMode;
            },
            icon: Icon(
              isCardMode ? Icons.view_list_outlined : Icons.style_outlined,
              color: tokens.textPrimary,
            ),
          ),
          IconButton(
            key: const ValueKey<String>('flashcard_settings_btn'),
            tooltip: '闪卡设置',
            padding: EdgeInsets.zero,
            onPressed: () => showFlashcardSettingsSheet(context, ref),
            icon: Icon(Icons.more_horiz, color: tokens.textPrimary),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryPill({
    required EchoStyleTokens tokens,
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? tokens.accentPrimarySoft : tokens.bgElevated,
            borderRadius: BorderRadius.circular(tokens.pillRadius),
            border: Border.all(
              color: selected ? tokens.accentPrimary : tokens.borderSubtle,
              width: tokens.borderWidth,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? tokens.accentPrimary : tokens.textSecondary,
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  String _formatFsrsInterval(FlashcardViewItem item) {
    final card = item.card;
    if (card.reps == 0) return '新卡';
    final days = card.fsrsStability.round();
    return days <= 0 ? '<1 天' : '$days 天';
  }

  Widget _buildCardStage({
    required EchoStyleTokens tokens,
    required FlashcardViewItem item,
    required FlashcardSettings settings,
    required String positionLabel,
  }) {
    final card = item.card;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: GestureDetector(
            onTap: () => setState(() => _isFlipped = !_isFlipped),
            child: Card(
              key: const ValueKey<String>('flashcard_stage_card'),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(tokens.cardRadius),
                side: BorderSide(
                  color: tokens.borderSubtle,
                  width: tokens.borderWidth,
                ),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 340),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 28,
                  ),
                  child: SingleChildScrollView(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: <Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.accentPrimarySoft,
                              borderRadius:
                                  BorderRadius.circular(tokens.pillRadius),
                            ),
                            child: Text(
                              'FSRS 间隔 · ${_formatFsrsInterval(item)}',
                              style: TextStyle(
                                color: tokens.accentPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            card.frontText,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: tokens.textPrimary,
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 18),
                          OutlinedButton.icon(
                            key: const ValueKey<String>(
                              'flashcard_play_audio_btn',
                            ),
                            onPressed: () => _playCardAudio(item, settings),
                            icon: const Icon(
                              Icons.volume_up_outlined,
                              size: 18,
                            ),
                            label: const Text('🔊 播放剥离原声'),
                          ),
                          if (_lastPlayedSummary != null) ...<Widget>[
                            const SizedBox(height: 8),
                            Text(
                              _lastPlayedSummary!,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: tokens.accentPrimary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                          if (item.isSourceDetached) ...<Widget>[
                            const SizedBox(height: 6),
                            Text(
                              '离线切片音频已保留',
                              style: TextStyle(
                                color: tokens.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                          if (_isFlipped || settings.showTranslationOnFront) ...<Widget>[
                            const Divider(height: 28),
                            Text(
                              card.backMeaning?.trim().isNotEmpty == true
                                  ? card.backMeaning!
                                  : '（暂无释义）',
                              key: const ValueKey<String>(
                                'flashcard_back_meaning',
                              ),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: tokens.accentPrimary,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (settings.showContextSentence &&
                                card.contextSentence != null &&
                                card.contextSentence!.trim().isNotEmpty) ...<Widget>[
                              const SizedBox(height: 10),
                              Text(
                                card.contextSentence!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: tokens.textPrimary,
                                  fontFamily: tokens.subtitleFontFamily,
                                  fontSize: 15,
                                ),
                              ),
                            ],
                            if (card.contextTrans != null &&
                                card.contextTrans!.trim().isNotEmpty) ...<Widget>[
                              const SizedBox(height: 6),
                              Text(
                                card.contextTrans!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: tokens.textSecondary,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ] else
                            Padding(
                              padding: const EdgeInsets.only(top: 14),
                              child: Text(
                                '点击卡片或下方「翻转」核对释义与语境',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: tokens.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          const SizedBox(height: 10),
                          Text(
                            positionLabel,
                            style: TextStyle(
                              color: tokens.textSecondary,
                              fontSize: 12,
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
        ),
        const SizedBox(height: 12),
        // FROZEN 5-CONTROL FOOTER BAR: `...`, `简单`, `翻转`, `忘记`, media thumbnail
        _FlashcardFooterBar(
          item: item,
          isFlipped: _isFlipped,
          onFlip: () => setState(() => _isFlipped = !_isFlipped),
          onEasy: () => _submitRating(item, FsrsRating.easy),
          onForgot: () => _submitRating(item, FsrsRating.forgot),
          onMoreSelected: (action) => _handleMoreAction(item, action),
          onThumbnailTap: () => _handleThumbnailTap(item),
        ),
      ],
    );
  }
}

class _FlashcardFooterBar extends StatelessWidget {
  const _FlashcardFooterBar({
    required this.item,
    required this.isFlipped,
    required this.onFlip,
    required this.onEasy,
    required this.onForgot,
    required this.onMoreSelected,
    required this.onThumbnailTap,
  });

  final FlashcardViewItem item;
  final bool isFlipped;
  final VoidCallback onFlip;
  final VoidCallback onEasy;
  final VoidCallback onForgot;
  final ValueChanged<String> onMoreSelected;
  final VoidCallback onThumbnailTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final isArchived = item.card.status == 'archived';

    return Container(
      key: const ValueKey<String>('flashcard_footer_bar'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        border: Border.all(
          color: tokens.borderSubtle,
          width: tokens.borderWidth,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          PopupMenuButton<String>(
            key: const ValueKey<String>('flashcard_action_more'),
            tooltip: '更多操作',
            onSelected: onMoreSelected,
            icon: Icon(Icons.more_horiz, color: tokens.textPrimary),
            itemBuilder: (_) => <PopupMenuEntry<String>>[
              const PopupMenuItem<String>(
                value: 'edit_note',
                child: Text('编辑笔记 / 释义'),
              ),
              PopupMenuItem<String>(
                value: 'toggle_archive',
                child: Text(isArchived ? '恢复至待复习' : '归档此闪卡'),
              ),
              PopupMenuItem<String>(
                value: 'delete',
                child: Text(
                  '删除闪卡',
                  style: TextStyle(color: tokens.danger),
                ),
              ),
            ],
          ),
          OutlinedButton(
            key: const ValueKey<String>('flashcard_action_easy'),
            onPressed: onEasy,
            style: OutlinedButton.styleFrom(
              foregroundColor: tokens.success,
              side: BorderSide(color: tokens.success, width: tokens.borderWidth),
            ),
            child: const Text('简单'),
          ),
          FilledButton(
            key: const ValueKey<String>('flashcard_action_flip'),
            onPressed: onFlip,
            child: Text(isFlipped ? '翻回' : '翻转'),
          ),
          OutlinedButton(
            key: const ValueKey<String>('flashcard_action_forgot'),
            onPressed: onForgot,
            style: OutlinedButton.styleFrom(
              foregroundColor: tokens.danger,
              side: BorderSide(color: tokens.danger, width: tokens.borderWidth),
            ),
            child: const Text('忘记'),
          ),
          InkWell(
            key: const ValueKey<String>('flashcard_action_source_thumb'),
            customBorder: const CircleBorder(),
            onTap: onThumbnailTap,
            child: CircleAvatar(
              radius: 20,
              backgroundColor: item.isSourceDetached
                  ? tokens.bgElevated
                  : tokens.accentPrimarySoft,
              child: Icon(
                item.isSourceDetached
                    ? Icons.inventory_2_outlined
                    : Icons.play_circle_outline,
                size: 20,
                color: item.isSourceDetached
                    ? tokens.textSecondary
                    : tokens.accentPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QueueListPanel extends StatelessWidget {
  const _QueueListPanel({
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<FlashcardViewItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        side: BorderSide(
          color: tokens.borderSubtle,
          width: tokens.borderWidth,
        ),
      ),
      child: ListView.separated(
        padding: const EdgeInsets.all(10),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 6),
        itemBuilder: (_, idx) {
          final entry = items[idx];
          final intervalLabel = entry.card.reps == 0
              ? '新卡'
              : '${entry.card.fsrsStability.round()} 天';
          final selected = idx == selectedIndex;
          return ListTile(
            key: ValueKey<String>('fc_queue_item_${entry.card.id}'),
            selected: selected,
            selectedTileColor: tokens.accentPrimarySoft,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(tokens.cardRadius),
            ),
            title: Text(
              entry.card.frontText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '$intervalLabel · ${entry.card.backMeaning ?? '待复习'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: tokens.textSecondary, fontSize: 12),
            ),
            trailing: entry.isSourceDetached
                ? Icon(
                    Icons.inventory_2_outlined,
                    size: 16,
                    color: tokens.textSecondary,
                  )
                : null,
            onTap: () => onSelect(idx),
          );
        },
      ),
    );
  }
}

class _EmptyQueueState extends StatelessWidget {
  const _EmptyQueueState({required this.statusFilter});

  final FlashcardStatusFilter statusFilter;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final headline = switch (statusFilter) {
      FlashcardStatusFilter.dueToday => '今日复习已完成，知识已扎根',
      FlashcardStatusFilter.all => '暂无闪卡记录',
      FlashcardStatusFilter.archived => '暂无已归档闪卡',
    };
    return Center(
      child: Column(
        key: const ValueKey<String>('flashcard_empty_state'),
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.auto_awesome,
            size: 44,
            color: tokens.accentPrimary,
          ),
          const SizedBox(height: 12),
          Text(
            headline,
            style: TextStyle(
              color: tokens.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '在精听播放器点词或剪辑片段后可手动收入闪卡',
            style: TextStyle(color: tokens.textSecondary, fontSize: 13),
          ),
        ],
      ),
    );
  }
}
