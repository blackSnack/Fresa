import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/flashcard_models.dart';
import '../application/flashcard_providers.dart';
import 'flashcard_settings_sheet.dart';

/// Host callback retained for compatibility with the shell integration.
///
/// The review area no longer exposes a source-jump control; card audio remains
/// available through [PlayAudioBytesCallback] and pronunciation.
typedef JumpToSourceCallback = void Function(String mediaId, int timestampMs);

/// Signature invoked to play extracted M4A clip audio bytes at [speed].
typedef PlayAudioBytesCallback = Future<void> Function(
  Uint8List m4aBytes,
  double speed,
);

/// Tab 3 Flashcards review workspace with focused flip/rating controls.
class FlashcardsView extends ConsumerStatefulWidget {
  const FlashcardsView({
    super.key,
    this.onJumpToSource,
    this.onPlayAudioBytes,
    this.audioPlaying,
    this.onStopAudio,
  });

  final JumpToSourceCallback? onJumpToSource;
  final PlayAudioBytesCallback? onPlayAudioBytes;
  final ValueListenable<bool>? audioPlaying;
  final VoidCallback? onStopAudio;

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
  String? _currentCardId;
  String? _playingCardId;
  int _audioRequestGen = 0;

  @override
  void initState() {
    super.initState();
    _flipController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    widget.audioPlaying?.addListener(_handleAudioPlayingChanged);
  }

  @override
  void didUpdateWidget(covariant FlashcardsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.audioPlaying != widget.audioPlaying) {
      oldWidget.audioPlaying?.removeListener(_handleAudioPlayingChanged);
      widget.audioPlaying?.addListener(_handleAudioPlayingChanged);
      if (!(widget.audioPlaying?.value ?? false)) {
        _playingCardId = null;
      }
    }
  }

  @override
  void dispose() {
    widget.audioPlaying?.removeListener(_handleAudioPlayingChanged);
    _flipController.dispose();
    super.dispose();
  }

  void _handleAudioPlayingChanged() {
    if (!mounted) return;
    if (!(widget.audioPlaying?.value ?? false) && _playingCardId != null) {
      setState(() => _playingCardId = null);
    }
  }

  void _stopCardAudio() {
    _audioRequestGen++;
    if (_playingCardId != null && mounted) {
      setState(() => _playingCardId = null);
    } else {
      _playingCardId = null;
    }
    widget.onStopAudio?.call();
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
    FlashcardQueueItem item,
    FlashcardSettings settings,
  ) async {
    final reqGen = ++_audioRequestGen;
    final cardId = item.card.id;
    final actions = ref.read(flashcardActionsProvider);
    final hash = item.card.audioBlobHash;
    if (hash != null && hash.isNotEmpty) {
      final bytes = await actions.readCardAudioBytes(hash);
      if (!mounted || reqGen != _audioRequestGen || _currentCardId != cardId) {
        return;
      }
      if (bytes != null && bytes.isNotEmpty) {
        if (widget.onPlayAudioBytes != null) {
          if (_playingCardId != cardId) {
            setState(() => _playingCardId = cardId);
          }
          try {
            await widget.onPlayAudioBytes!(bytes, settings.audioSpeed);
          } catch (_) {
            if (mounted && reqGen == _audioRequestGen) {
              setState(() => _playingCardId = null);
            }
            return;
          }
          if (mounted &&
              reqGen == _audioRequestGen &&
              widget.audioPlaying != null &&
              !widget.audioPlaying!.value &&
              _playingCardId == cardId) {
            setState(() => _playingCardId = null);
          }
        }
        return;
      }
    }

    if (!mounted || reqGen != _audioRequestGen || _currentCardId != cardId) {
      return;
    }
    if (_playingCardId == cardId) {
      setState(() => _playingCardId = null);
    }
    final accent = settings.englishAccentTag == 'en-US'
        ? PronunciationAccent.us
        : PronunciationAccent.uk;
    await actions.speakText(item.card.frontText, accent: accent);
  }

  Future<void> _deleteCard(FlashcardQueueItem item) async {
    final result =
        await ref.read(flashcardActionsProvider).deleteCard(item.card.id);
    if (!mounted) return;
    result.fold(
      onOk: (_) {
        if (_playingCardId == item.card.id) {
          _stopCardAudio();
        }
        setState(() {
          _selectedListIndex = 0;
          _isFlipped = false;
          _flipController.value = 0;
        });
        ref.read(flashcardRefreshTickProvider.notifier).state++;
      },
      onErr: (err) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      ),
    );
  }

  Future<void> _submitRating(
    FlashcardQueueItem item,
    ReviewRating rating,
  ) async {
    final elapsedMs = DateTime.now().difference(_cardShownAt).inMilliseconds;
    final result = await ref.read(flashcardActionsProvider).reviewCard(
          cardId: item.card.id,
          rating: rating,
          elapsedMs: elapsedMs < 0 ? 0 : elapsedMs,
        );
    if (!mounted) return;
    result.fold(
      onOk: (_) {
        if (_playingCardId == item.card.id) {
          _stopCardAudio();
        }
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
                    _currentCardId = null;
                    return _EmptyQueueState(statusFilter: statusFilter);
                  }
                  if (_selectedListIndex >= items.length) {
                    _selectedListIndex = 0;
                  }
                  final activeItem = items[_selectedListIndex];
                  _currentCardId = activeItem.card.id;
                  return LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth > _splitBreakpoint;
                      if (isWide) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 640),
                              child: SingleChildScrollView(
                                child: _buildCardStage(
                                  tokens: tokens,
                                  item: activeItem,
                                  settings: settings,
                                  positionLabel:
                                      '${_selectedListIndex + 1} / ${items.length}',
                                ),
                              ),
                            ),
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
                                  statusFilter: statusFilter,
                                  selectedIndex: _selectedListIndex,
                                  onSelect: (index) {
                                    setState(() {
                                      _selectedListIndex = index;
                                      _resetFlipForCardChanged(items.length);
                                      ref
                                          .read(
                                            flashcardIsCardModeProvider
                                                .notifier,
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
              child: Center(
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: tokens.bgElevated,
                    borderRadius: BorderRadius.circular(tokens.pillRadius),
                    border: Border.fromBorderSide(tokens.subtleBorderSide),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _buildCategoryTab(
                        tokens: tokens,
                        key: const ValueKey<String>('fc_cat_word'),
                        label: '单词',
                        selected: category == FlashcardCategory.word,
                        onTap: () => _selectCategory(FlashcardCategory.word),
                      ),
                      _buildCategoryTab(
                        tokens: tokens,
                        key: const ValueKey<String>('fc_cat_subtitle'),
                        label: '字幕',
                        selected: category == FlashcardCategory.subtitle,
                        onTap: () => _selectCategory(FlashcardCategory.subtitle),
                      ),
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
              ),
            ),
            const SizedBox(width: 12),
            Material(
              color: tokens.bgSurface,
              shape: CircleBorder(side: tokens.subtleBorderSide),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey<String>('flashcard_settings_btn'),
                customBorder: const CircleBorder(),
                onTap: () => showFlashcardSettingsSheet(context, ref),
                child: SizedBox.square(
                  dimension: 32,
                  child: Center(
                    child: EchoV6Icon(
                      EchoV6IconKind.more,
                      size: 16,
                      color: tokens.textPrimary,
                    ),
                  ),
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
    final radius = BorderRadius.circular(tokens.controlRadius);
    return Material(
      color: tokens.bgSurface,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey<String>('fc_filter_menu'),
        borderRadius: radius,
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
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: radius,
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
    final radius = BorderRadius.circular(tokens.pillRadius);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? tokens.bgSurface : Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: key,
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Text(
              label,
              style: TextStyle(
                color: selected ? tokens.textPrimary : tokens.textSecondary,
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCardStage({
    required EchoStyleTokens tokens,
    required FlashcardQueueItem item,
    required FlashcardSettings settings,
    required String positionLabel,
  }) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 500),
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
            onFlip: _toggleFlip,
            onEasy: () => _submitRating(item, ReviewRating.easy),
            onForgot: () => _submitRating(item, ReviewRating.forgot),
          ),
        ],
      ),
    );
  }

  Widget _buildCardHeaderRow({
    required EchoStyleTokens tokens,
    required FlashcardQueueItem item,
    required String positionLabel,
  }) {
    final pillRadius = BorderRadius.circular(tokens.pillRadius);
    return SizedBox(
      height: 32,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: tokens.bgElevated,
              borderRadius: pillRadius,
            ),
            child: Text(
              positionLabel,
              style: TextStyle(
                color: tokens.textSecondary,
                fontFamily: tokens.monoFontFamily,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const Spacer(),
          Container(
            key: const ValueKey<String>('flashcard_due_badge'),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: tokens.bgElevated,
              borderRadius: pillRadius,
            ),
            child: Text(
              '待复习 · ${item.badgeLabel}',
              style: TextStyle(
                color: tokens.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
          _buildDeleteButton(tokens, item),
        ],
      ),
    );
  }

  Widget _buildDeleteButton(
    EchoStyleTokens tokens,
    FlashcardQueueItem item,
  ) {
    return Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: IconButton(
        key: const ValueKey<String>('flashcard_action_delete'),
        tooltip: '删除闪卡',
        hoverColor: tokens.dangerSoft,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 32, height: 32),
        onPressed: () => _deleteCard(item),
        icon: Icon(
          Icons.delete_outline,
          size: 17,
          color: tokens.danger,
        ),
      ),
    );
  }

  Widget _buildFlipCard({
    required EchoStyleTokens tokens,
    required FlashcardQueueItem item,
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
                child: _buildBackFace(tokens, item, settings, positionLabel),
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
              height: 304,
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.fromBorderSide(tokens.subtleBorderSide),
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 20),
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
    FlashcardQueueItem item,
    FlashcardSettings settings,
    String positionLabel,
  ) {
    final card = item.card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildCardHeaderRow(
          tokens: tokens,
          item: item,
          positionLabel: positionLabel,
        ),
        Expanded(
          child: Center(
            child: card.cardType == 'word'
                ? _buildWordFront(tokens, item, settings)
                : _buildMediaFront(tokens, item, settings),
          ),
        ),
        Text(
          '点击卡片或按空格翻转',
          textAlign: TextAlign.center,
          style: TextStyle(color: tokens.textTertiary, fontSize: 11.5),
        ),
      ],
    );
  }

  Widget _buildWordFront(
    EchoStyleTokens tokens,
    FlashcardQueueItem item,
    FlashcardSettings settings,
  ) {
    final cefr = item.card.cefrLevel?.trim();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          item.card.frontText,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: 30,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.6,
          ),
        ),
        if (cefr != null && cefr.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: tokens.accentPrimarySoft,
              borderRadius: BorderRadius.circular(tokens.pillRadius),
            ),
            child: Text(
              cefr,
              style: TextStyle(
                color: tokens.accentPrimary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        const SizedBox(height: 18),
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
            const SizedBox(width: 10),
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
    final radius = BorderRadius.circular(tokens.controlRadius);
    return Material(
      color: tokens.bgElevated,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.fromBorderSide(tokens.subtleBorderSide),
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
      ),
    );
  }

  Widget _buildMediaFront(
    EchoStyleTokens tokens,
    FlashcardQueueItem item,
    FlashcardSettings settings,
  ) {
    final caption =
        item.card.cardType == 'subtitle' ? '盲听单句 · 点击翻转核对' : '连续片段 · 点击翻转看全文';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (widget.audioPlaying == null)
          _buildMediaPlayButton(tokens, item, settings, isPlaying: false)
        else
          ValueListenableBuilder<bool>(
            valueListenable: widget.audioPlaying!,
            builder: (context, isPlaying, _) => _buildMediaPlayButton(
              tokens,
              item,
              settings,
              isPlaying: isPlaying && _playingCardId == item.card.id,
            ),
          ),
        const SizedBox(height: 14),
        Text(
          caption,
          textAlign: TextAlign.center,
          style: TextStyle(color: tokens.textSecondary, fontSize: 12.5),
        ),
      ],
    );
  }

  Widget _buildBackFace(
    EchoStyleTokens tokens,
    FlashcardQueueItem item,
    FlashcardSettings settings,
    String positionLabel,
  ) {
    final meaning = item.card.backMeaning?.trim();
    final contextSentence = item.card.contextSentence?.trim();
    final isClipCard = item.card.cardType == 'clip';
    final clipSegments = item.clipSegments;
    return Column(
      key: const ValueKey<String>('flashcard_back_meaning'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildCardHeaderRow(
          tokens: tokens,
          item: item,
          positionLabel: positionLabel,
        ),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    item.card.frontText,
                    textAlign: TextAlign.center,
                    maxLines: isClipCard ? 2 : null,
                    overflow: isClipCard ? TextOverflow.ellipsis : null,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: 28,
                    height: 2,
                    decoration: BoxDecoration(
                      color: tokens.accentPrimarySoft,
                      borderRadius: BorderRadius.circular(tokens.pillRadius),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (isClipCard && clipSegments.isNotEmpty)
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        for (var i = 0; i < clipSegments.length; i++) ...<Widget>[
                          if (i > 0) const SizedBox(height: 10),
                          if (clipSegments[i].text.isNotEmpty)
                            Text(
                              clipSegments[i].text,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: tokens.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                height: 1.5,
                              ),
                            ),
                          if (clipSegments[i].translation.isNotEmpty) ...<Widget>[
                            if (clipSegments[i].text.isNotEmpty)
                              const SizedBox(height: 3),
                            Text(
                              clipSegments[i].translation,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: tokens.textSecondary,
                                fontSize: 13,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ],
                      ],
                    )
                  else ...<Widget>[
                    Text(
                      meaning?.isNotEmpty == true ? meaning! : '（暂无释义）',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        height: 1.55,
                      ),
                    ),
                    if (settings.showContextSentence &&
                        contextSentence != null &&
                        contextSentence.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.bgElevated,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          contextSentence,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: tokens.textSecondary,
                            fontSize: 12.5,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMediaPlayButton(
    EchoStyleTokens tokens,
    FlashcardQueueItem item,
    FlashcardSettings settings, {
    required bool isPlaying,
  }) {
    return Material(
      color: isPlaying ? tokens.danger : tokens.accentPrimary,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey<String>('flashcard_play_audio_btn'),
        customBorder: const CircleBorder(),
        onTap: isPlaying && widget.onStopAudio != null
            ? _stopCardAudio
            : () => _playCardAudio(item, settings),
        child: SizedBox.square(
          dimension: 60,
          child: Center(
            child: EchoV6Icon(
              isPlaying ? EchoV6IconKind.pause : EchoV6IconKind.play,
              size: 19,
              color: tokens.onAccentPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _FlashcardActionBar extends StatelessWidget {
  const _FlashcardActionBar({
    required this.onFlip,
    required this.onEasy,
    required this.onForgot,
  });

  final VoidCallback onFlip;
  final VoidCallback onEasy;
  final VoidCallback onForgot;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);

    return Row(
      key: const ValueKey<String>('flashcard_footer_bar'),
      children: <Widget>[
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
        const SizedBox(width: 12),
        Material(
          color: tokens.bgSurface,
          shape: CircleBorder(side: tokens.subtleBorderSide),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey<String>('flashcard_action_flip'),
            customBorder: const CircleBorder(),
            onTap: onFlip,
            child: SizedBox.square(
              dimension: 48,
              child: Center(
                child: EchoV6Icon(
                  EchoV6IconKind.flip,
                  size: 17,
                  color: tokens.textPrimary,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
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
    final radius = BorderRadius.circular(12);
    return Material(
      color: background,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: key,
        borderRadius: radius,
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: foreground,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QueueListPanel extends StatelessWidget {
  const _QueueListPanel({
    required this.items,
    required this.statusFilter,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<FlashcardQueueItem> items;
  final FlashcardStatusFilter statusFilter;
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
    final queueTitle = statusFilter == FlashcardStatusFilter.dueToday
        ? '今日复习队列'
        : '全部闪卡队列';
    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        border: Border.fromBorderSide(tokens.subtleBorderSide),
      ),
      child: Column(
        children: <Widget>[
          SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: <Widget>[
                  Text(
                    queueTitle,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.bgElevated,
                      borderRadius: BorderRadius.circular(tokens.pillRadius),
                    ),
                    child: Text(
                      '${items.length} 张',
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontFamily: tokens.monoFontFamily,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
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
              padding: const EdgeInsets.all(8),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 4),
              itemBuilder: (context, index) {
                final entry = items[index];
                final selected = index == selectedIndex;
                final itemRadius = BorderRadius.circular(10);
                return Material(
                  color: selected
                      ? tokens.accentPrimarySoft
                      : Colors.transparent,
                  borderRadius: itemRadius,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: ValueKey<String>('fc_queue_item_${entry.card.id}'),
                    borderRadius: itemRadius,
                    onTap: () => onSelect(index),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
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
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  entry.card.backMeaning?.trim().isNotEmpty ==
                                          true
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
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? tokens.bgSurface
                                  : tokens.bgElevated,
                              borderRadius: BorderRadius.circular(
                                tokens.pillRadius,
                              ),
                            ),
                            child: Text(
                              entry.queueLabel,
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
