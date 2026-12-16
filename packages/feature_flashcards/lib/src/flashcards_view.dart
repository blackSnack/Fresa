import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_srs/engine_srs.dart' show FlashcardViewItem, FsrsRating;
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

/// Tab 3 Flashcards review workspace with the frozen V6 five-control footer.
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

class _FlashcardsViewState extends ConsumerState<FlashcardsView>
    with SingleTickerProviderStateMixin {
  static const double _splitBreakpoint = 1024.0;

  late final AnimationController _flipController;
  bool _isFlipped = false;
  int _selectedListIndex = 0;
  DateTime _cardShownAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    _flipController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
  }

  @override
  void dispose() {
    _flipController.dispose();
    super.dispose();
  }

  void _resetFlipForCardChanged(int queueLength) {
    if (_selectedListIndex >= queueLength && queueLength > 0) {
      _selectedListIndex = 0;
    }
    _isFlipped = false;
    _flipController.value = 0;
    _cardShownAt = DateTime.now();
  }

  void _toggleFlip() {
    final next = !_isFlipped;
    setState(() => _isFlipped = next);
    if (next) {
      unawaited(_flipController.forward());
    } else {
      unawaited(_flipController.reverse());
    }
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
        return;
      }
    }

    final speaker = ref.read(flashcardsPronunciationProvider);
    final accent = settings.englishAccentTag == 'en-US'
        ? PronunciationAccent.us
        : PronunciationAccent.uk;
    await speaker.speak(item.card.frontText, accent: accent);
  }

  Future<void> _submitRating(
    FlashcardViewItem item,
    FsrsRating rating,
  ) async {
    final elapsedMs = DateTime.now().difference(_cardShownAt).inMilliseconds;
    final result = await ref.read(flashcardRepositoryProvider).reviewCard(
          cardId: item.card.id,
          rating: rating,
          elapsedMs: elapsedMs < 0 ? 0 : elapsedMs,
        );
    if (!mounted) return;
    result.fold(
      onOk: (_) {
        setState(() {
          _isFlipped = false;
          _flipController.value = 0;
          _cardShownAt = DateTime.now();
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
        builder: (dialogContext) => AlertDialog(
          title: const Text('编辑闪卡笔记'),
          content: TextField(
            key: const ValueKey<String>('fc_edit_note_field'),
            controller: controller,
            maxLines: 3,
            decoration: const InputDecoration(hintText: '输入释义或笔记'),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              key: const ValueKey<String>('fc_edit_note_save_btn'),
              onPressed: () =>
                  Navigator.of(dialogContext).pop(controller.text),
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
      final archived = item.card.status == 'archived';
      await repo.setArchived(item.card.id, archived: !archived);
      if (mounted) {
        setState(() {
          _isFlipped = false;
          _flipController.value = 0;
        });
        ref.read(flashcardRefreshTickProvider.notifier).state++;
      }
    } else if (action == 'delete') {
      await repo.deleteCard(item.card.id);
      if (mounted) {
        setState(() {
          _isFlipped = false;
          _flipController.value = 0;
        });
        ref.read(flashcardRefreshTickProvider.notifier).state++;
      }
    }
  }

  void _handleThumbnailTap(FlashcardViewItem item) {
    if (item.isSourceDetached || item.card.mediaId == null) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(content: Text('原资源已移除，当前为独立音频')),
        );
      return;
    }
    final timestamp = item.card.timestampMs ?? item.clipStartMs ?? 0;
    widget.onJumpToSource?.call(item.card.mediaId!, timestamp);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final statusFilter = ref.watch(flashcardStatusFilterProvider);
    final category = ref.watch(flashcardCategoryProvider);
    final isCardMode = ref.watch(flashcardIsCardModeProvider);
    final settings =
        ref.watch(flashcardSettingsProvider).valueOrNull ??
            const FlashcardSettings();
    final cardsAsync = ref.watch(flashcardsListProvider);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.space): _toggleFlip,
      },
      child: Focus(
        autofocus: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _buildHeaderBar(
              tokens: tokens,
              statusFilter: statusFilter,
              category: category,
            ),
            Expanded(
              child: cardsAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => Center(
                  child: Text(
                    '加载闪卡失败: $error',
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
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              Expanded(
                                child: Center(
                                  child: _buildCardStage(
                                    tokens: tokens,
                                    item: activeItem,
                                    settings: settings,
                                    positionLabel:
                                        '${_selectedListIndex + 1} / ${items.length}',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 20),
                              SizedBox(
                                width: 300,
                                child: _QueueListPanel(
                                  items: items,
                                  selectedIndex: _selectedListIndex,
                                  onSelect: (index) {
                                    setState(() {
                                      _selectedListIndex = index;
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
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                        child: SingleChildScrollView(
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
                                  onSelect: (index) {
                                    setState(() {
                                      _selectedListIndex = index;
                                      _resetFlipForCardChanged(items.length);
                                      ref
                                          .read(
                                            flashcardIsCardModeProvider.notifier,
                                          )
                                          .state = true;
                                    });
                                  },
                                ),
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

  Widget _buildHeaderBar({
    required EchoStyleTokens tokens,
    required FlashcardStatusFilter statusFilter,
    required FlashcardCategory? category,
  }) {
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: <Widget>[
            _buildFilterButton(tokens, statusFilter),
            const SizedBox(width: 12),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _buildCategoryTab(
                    tokens: tokens,
                    key: const ValueKey<String>('fc_cat_word'),
                    label: '单词',
                    selected: category == FlashcardCategory.word,
                    onTap: () => _selectCategory(FlashcardCategory.word),
                  ),
                  const SizedBox(width: 18),
                  _buildCategoryTab(
                    tokens: tokens,
                    key: const ValueKey<String>('fc_cat_subtitle'),
                    label: '字幕',
                    selected: category == FlashcardCategory.subtitle,
                    onTap: () => _selectCategory(FlashcardCategory.subtitle),
                  ),
                  const SizedBox(width: 18),
                  _buildCategoryTab(
                    tokens: tokens,
                    key: const ValueKey<String>('fc_cat_clip'),
                    label: '片段',
                    selected: category == FlashcardCategory.clip,
                    onTap: () => _selectCategory(FlashcardCategory.clip),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            InkWell(
              key: const ValueKey<String>('flashcard_settings_btn'),
              customBorder: const CircleBorder(),
              onTap: () => showFlashcardSettingsSheet(context, ref),
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: tokens.bgSurface,
                  shape: BoxShape.circle,
                  border: Border.fromBorderSide(tokens.subtleBorderSide),
                ),
                alignment: Alignment.center,
                child: EchoV6Icon(
                  EchoV6IconKind.more,
                  size: 16,
                  color: tokens.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterButton(
    EchoStyleTokens tokens,
    FlashcardStatusFilter statusFilter,
  ) {
    final isDue = statusFilter == FlashcardStatusFilter.dueToday;
    return InkWell(
      key: const ValueKey<String>('fc_filter_menu'),
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      onTap: () {
        setState(() {
          _selectedListIndex = 0;
          _isFlipped = false;
          _flipController.value = 0;
        });
        ref.read(flashcardStatusFilterProvider.notifier).state = isDue
            ? FlashcardStatusFilter.all
            : FlashcardStatusFilter.dueToday;
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: BorderRadius.circular(tokens.controlRadius),
          border: Border.fromBorderSide(tokens.subtleBorderSide),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            EchoV6Icon(
              EchoV6IconKind.filter,
              size: 15,
              color: tokens.textSecondary,
            ),
            const SizedBox(width: 5),
            Text(
              isDue ? '今日' : '全部',
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _selectCategory(FlashcardCategory category) {
    setState(() {
      _selectedListIndex = 0;
      _isFlipped = false;
      _flipController.value = 0;
    });
    ref.read(flashcardCategoryProvider.notifier).state = category;
  }

  Widget _buildCategoryTab({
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
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? tokens.accentPrimary : tokens.textSecondary,
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  String _formatFsrsInterval(FlashcardViewItem item) {
    if (item.card.reps == 0) return '新卡';
    final days = item.card.fsrsStability.round();
    return days <= 0 ? '<1 天' : '$days 天';
  }

  Widget _buildCardStage({
    required EchoStyleTokens tokens,
    required FlashcardViewItem item,
    required FlashcardSettings settings,
    required String positionLabel,
  }) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _buildFlipCard(
            tokens: tokens,
            item: item,
            settings: settings,
            positionLabel: positionLabel,
          ),
          const SizedBox(height: 16),
          _FlashcardActionBar(
            item: item,
            isFlipped: _isFlipped,
            onFlip: _toggleFlip,
            onEasy: () => _submitRating(item, FsrsRating.easy),
            onForgot: () => _submitRating(item, FsrsRating.forgot),
            onMoreSelected: (action) => _handleMoreAction(item, action),
            onThumbnailTap: () => _handleThumbnailTap(item),
          ),
        ],
      ),
    );
  }

  Widget _buildFlipCard({
    required EchoStyleTokens tokens,
    required FlashcardViewItem item,
    required FlashcardSettings settings,
    required String positionLabel,
  }) {
    return AnimatedBuilder(
      animation: _flipController,
      builder: (context, _) {
        final angle = math.pi * _flipController.value;
        final showBack = angle >= math.pi / 2;
        final face = showBack
            ? Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()..rotateY(math.pi),
                child: _buildBackFace(tokens, item, settings),
              )
            : _buildFrontFace(tokens, item, settings, positionLabel);
        final transform = Matrix4.identity()
          ..setEntry(3, 2, 0.001)
          ..rotateY(angle);
        return GestureDetector(
          key: const ValueKey<String>('flashcard_stage_card'),
          onTap: _toggleFlip,
          child: Transform(
            alignment: Alignment.center,
            transform: transform,
            child: Container(
              height: 272,
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                borderRadius: BorderRadius.circular(24),
                border: Border.fromBorderSide(tokens.subtleBorderSide),
                boxShadow: tokens.cardShadows,
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: face,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFrontFace(
    EchoStyleTokens tokens,
    FlashcardViewItem item,
    FlashcardSettings settings,
    String positionLabel,
  ) {
    final card = item.card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(
              positionLabel,
              style: TextStyle(
                color: tokens.textTertiary,
                fontFamily: tokens.monoFontFamily,
                fontSize: 11,
              ),
            ),
            Text(
              'due · ${_formatFsrsInterval(item)}',
              style: TextStyle(
                color: tokens.textTertiary,
                fontFamily: tokens.monoFontFamily,
                fontSize: 11,
              ),
            ),
          ],
        ),
        const Spacer(),
        if (card.cardType == 'word')
          _buildWordFront(tokens, item, settings)
        else
          _buildMediaFront(tokens, item, settings),
        const Spacer(),
        Text(
          '点击卡片或下方翻转键核对',
          textAlign: TextAlign.center,
          style: TextStyle(color: tokens.textTertiary, fontSize: 11),
        ),
      ],
    );
  }

  Widget _buildWordFront(
    EchoStyleTokens tokens,
    FlashcardViewItem item,
    FlashcardSettings settings,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          item.card.frontText,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: 24,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _buildPronunciationChip(
              tokens: tokens,
              label: 'UK',
              onTap: () => _playCardAudio(
                item,
                settings.copyWith(englishAccentTag: 'en-GB'),
              ),
            ),
            const SizedBox(width: 8),
            _buildPronunciationChip(
              tokens: tokens,
              label: 'US',
              onTap: () => _playCardAudio(
                item,
                settings.copyWith(englishAccentTag: 'en-US'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPronunciationChip({
    required EchoStyleTokens tokens,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: tokens.bgElevated,
          borderRadius: BorderRadius.circular(tokens.controlRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              label,
              style: TextStyle(
                color: tokens.textSecondary,
                fontFamily: tokens.monoFontFamily,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 5),
            EchoV6Icon(
              EchoV6IconKind.vol,
              size: 13,
              color: tokens.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMediaFront(
    EchoStyleTokens tokens,
    FlashcardViewItem item,
    FlashcardSettings settings,
  ) {
    final caption = item.card.cardType == 'subtitle'
        ? '盲听单句 · 点击翻转核对'
        : '连续片段 · 点击翻转看全文';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        InkWell(
          key: const ValueKey<String>('flashcard_play_audio_btn'),
          customBorder: const CircleBorder(),
          onTap: () => _playCardAudio(item, settings),
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: tokens.accentPrimary,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: EchoV6Icon(
              EchoV6IconKind.play,
              size: 18,
              color: tokens.onAccentPrimary,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          caption,
          textAlign: TextAlign.center,
          style: TextStyle(color: tokens.textSecondary, fontSize: 12),
        ),
      ],
    );
  }

  Widget _buildBackFace(
    EchoStyleTokens tokens,
    FlashcardViewItem item,
    FlashcardSettings settings,
  ) {
    final meaning = item.card.backMeaning?.trim();
    final contextSentence = item.card.contextSentence?.trim();
    return Container(
      key: const ValueKey<String>('flashcard_back_meaning'),
      alignment: Alignment.center,
      child: SingleChildScrollView(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(
              item.card.frontText,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              meaning?.isNotEmpty == true ? meaning! : '（暂无释义）',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: tokens.textSecondary,
                fontSize: 14,
              ),
            ),
            if (settings.showContextSentence &&
                contextSentence != null &&
                contextSentence.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                contextSentence,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: tokens.textTertiary,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FlashcardActionBar extends StatelessWidget {
  const _FlashcardActionBar({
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

    return Row(
      key: const ValueKey<String>('flashcard_footer_bar'),
      children: <Widget>[
        SizedBox(
          width: 40,
          height: 40,
          child: PopupMenuButton<String>(
            key: const ValueKey<String>('flashcard_action_more'),
            tooltip: '更多操作',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 40, height: 40),
            onSelected: onMoreSelected,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                shape: BoxShape.circle,
                border: Border.fromBorderSide(tokens.subtleBorderSide),
              ),
              alignment: Alignment.center,
              child: EchoV6Icon(
                EchoV6IconKind.more,
                size: 16,
                color: tokens.textPrimary,
              ),
            ),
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
                child: Text('删除闪卡', style: TextStyle(color: tokens.danger)),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _barButton(
            key: const ValueKey<String>('flashcard_action_easy'),
            tokens: tokens,
            label: '简单',
            foreground: tokens.accentAcoustic,
            background: tokens.accentAcousticSoft,
            onTap: onEasy,
          ),
        ),
        const SizedBox(width: 8),
        InkWell(
          key: const ValueKey<String>('flashcard_action_flip'),
          customBorder: const CircleBorder(),
          onTap: onFlip,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              shape: BoxShape.circle,
              border: Border.fromBorderSide(tokens.subtleBorderSide),
            ),
            alignment: Alignment.center,
            child: EchoV6Icon(
              EchoV6IconKind.flip,
              size: 16,
              color: tokens.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _barButton(
            key: const ValueKey<String>('flashcard_action_forgot'),
            tokens: tokens,
            label: '忘记',
            foreground: tokens.danger,
            background: tokens.dangerSoft,
            onTap: onForgot,
          ),
        ),
        const SizedBox(width: 8),
        InkWell(
          key: const ValueKey<String>('flashcard_action_source_thumb'),
          customBorder: const CircleBorder(),
          onTap: onThumbnailTap,
          child: Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: EchoV6Palettes.flashcardSourceGradient,
            ),
            alignment: Alignment.center,
            child: item.isSourceDetached
                ? Text(
                    '音频',
                    style: TextStyle(
                      color: tokens.mediaOverlayForeground,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  )
                : EchoV6Icon(
                    EchoV6IconKind.play,
                    size: 15,
                    color: tokens.mediaOverlayForeground,
                  ),
          ),
        ),
      ],
    );
  }

  Widget _barButton({
    required Key key,
    required EchoStyleTokens tokens,
    required String label,
    required Color foreground,
    required Color background,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: foreground,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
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
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.hasBoundedHeight) {
          return _buildPanel(tokens);
        }
        return SizedBox(height: 420, child: _buildPanel(tokens));
      },
    );
  }

  Widget _buildPanel(EchoStyleTokens tokens) {
    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        border: Border.fromBorderSide(tokens.subtleBorderSide),
        boxShadow: tokens.cardShadows,
      ),
      child: Column(
        children: <Widget>[
          SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: <Widget>[
                  Text(
                    '今日复习队列',
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${items.length} 张',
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
          Divider(
            height: tokens.borderWidth,
            thickness: tokens.borderWidth,
            color: tokens.borderSubtle,
          ),
          Expanded(
            child: ListView.separated(
              padding: EdgeInsets.zero,
              itemCount: items.length,
              separatorBuilder: (_, __) => Divider(
                height: tokens.borderWidth,
                thickness: tokens.borderWidth,
                color: tokens.borderSubtle,
              ),
              itemBuilder: (context, index) {
                final entry = items[index];
                final selected = index == selectedIndex;
                return InkWell(
                  key: ValueKey<String>('fc_queue_item_${entry.card.id}'),
                  onTap: () => onSelect(index),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    color: selected ? tokens.accentPrimarySoft : null,
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                entry.card.frontText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: tokens.textPrimary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                entry.card.backMeaning?.trim().isNotEmpty == true
                                    ? entry.card.backMeaning!
                                    : '（暂无释义）',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: tokens.textSecondary,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.bgElevated,
                            borderRadius:
                                BorderRadius.circular(tokens.controlRadius),
                          ),
                          child: Text(
                            entry.card.reps == 0
                                ? '新卡'
                                : '${entry.card.fsrsStability.round()}天',
                            style: TextStyle(
                              color: tokens.textSecondary,
                              fontFamily: tokens.monoFontFamily,
                              fontSize: 10,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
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
          EchoV6Icon(
            EchoV6IconKind.check,
            size: 36,
            color: tokens.accentAcoustic,
          ),
          const SizedBox(height: 12),
          Text(
            headline,
            style: TextStyle(
              color: tokens.textPrimary,
              fontSize: 16,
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
