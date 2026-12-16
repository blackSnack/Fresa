import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'dictation_grader.dart';
import 'dictation_models.dart';
import 'dictation_providers.dart';

/// Optional audio playback hook invoked for stripped M4A clips during dictation.
typedef DictationAudioPlayerCallback = Future<void> Function(
  Uint8List m4aBytes,
  double speed,
);

/// Tab 2 Dictation entry + Zen Mode typewriter workspace + Completion Summary.
class DictationTabView extends ConsumerStatefulWidget {
  const DictationTabView({
    super.key,
    this.animateBreathing = true,
    this.onOpenLibrary,
    this.onOpenSettings,
    this.onPlayAudioBytes,
  });

  /// Gates the ambient breathing animation so off-screen tabs inside an
  /// [IndexedStack] do not block `tester.pumpAndSettle`.
  final bool animateBreathing;
  final VoidCallback? onOpenLibrary;
  final VoidCallback? onOpenSettings;
  final DictationAudioPlayerCallback? onPlayAudioBytes;

  @override
  ConsumerState<DictationTabView> createState() => _DictationTabViewState();
}

enum _DictationStage {
  entry,
  emptyHint,
  zen,
  summary,
}

class _DictationTabViewState extends ConsumerState<DictationTabView>
    with TickerProviderStateMixin {
  late final AnimationController _breathController;
  late final AnimationController _shakeController;
  final TextEditingController _wordController = TextEditingController();
  final TextEditingController _sentenceController = TextEditingController();
  final FocusNode _wordFocusNode = FocusNode();

  _DictationStage _stage = _DictationStage.entry;
  DictationInputMode _inputMode = DictationInputMode.wordByWord;
  List<DictationQueueItem> _batch = const <DictationQueueItem>[];
  int _itemIndex = 0;
  List<SentenceSlot> _slots = const <SentenceSlot>[];
  int _slotIndex = 0;
  int _hintLevel = 0;
  bool _wordError = false;
  bool _isSlowRate = false;
  DateTime _sessionStart = DateTime.now();
  DateTime _sentenceStart = DateTime.now();

  bool _currentSentenceHadError = false;
  int _cleanFirstTryCount = 0;
  final List<DictationQueueItem> _wrongItems = <DictationQueueItem>[];
  final Set<String> _missedWords = <String>{};
  List<WordDiffSegment>? _fullDiffSegments;

  @override
  void initState() {
    super.initState();
    _breathController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _syncBreathing();
  }

  @override
  void didUpdateWidget(covariant DictationTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animateBreathing != widget.animateBreathing) {
      _syncBreathing();
    }
  }

  void _syncBreathing() {
    if (widget.animateBreathing && _stage == _DictationStage.entry) {
      if (!_breathController.isAnimating) {
        unawaited(_breathController.repeat(reverse: true));
      }
    } else {
      _breathController.stop();
    }
  }

  @override
  void dispose() {
    _breathController.dispose();
    _shakeController.dispose();
    _wordController.dispose();
    _sentenceController.dispose();
    _wordFocusNode.dispose();
    super.dispose();
  }

  Future<void> _startSession() async {
    final lang = ref.read(dictationActiveLanguageProvider);
    final res = await ref.read(dictationSchedulerProvider).scheduleBatch(lang);
    if (!mounted) return;
    res.fold(
      onOk: (items) {
        if (items.isEmpty) {
          setState(() => _stage = _DictationStage.emptyHint);
          _syncBreathing();
          return;
        }
        _beginZenWithItems(items);
      },
      onErr: (err) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      ),
    );
  }

  void _beginZenWithItems(List<DictationQueueItem> items) {
    ref.read(dictationZenModeProvider.notifier).state = true;
    setState(() {
      _stage = _DictationStage.zen;
      _batch = items;
      _itemIndex = 0;
      _cleanFirstTryCount = 0;
      _wrongItems.clear();
      _missedWords.clear();
      _sessionStart = DateTime.now();
      _prepareCurrentSentence();
    });
    _syncBreathing();
    unawaited(_playCurrentSentenceAudio());
  }

  void _prepareCurrentSentence() {
    final item = _batch[_itemIndex];
    _slots = DictationGrader.tokenizeSentenceForSlots(item.sentenceText);
    _slotIndex = 0;
    _hintLevel = 0;
    _wordError = false;
    _currentSentenceHadError = false;
    _fullDiffSegments = null;
    _sentenceStart = DateTime.now();
    _wordController.clear();
    _sentenceController.clear();
  }

  Future<void> _playCurrentSentenceAudio() async {
    if (_itemIndex >= _batch.length) return;
    final item = _batch[_itemIndex];
    final speed = _isSlowRate ? 0.8 : 1.0;

    final hash = item.audioBlobHash;
    if (hash != null && hash.isNotEmpty) {
      final bytes =
          await ref.read(dictationCasAssetStoreProvider).readBytes(hash);
      if (bytes != null && bytes.isNotEmpty) {
        if (widget.onPlayAudioBytes != null) {
          await widget.onPlayAudioBytes!(bytes, speed);
        }
        return;
      }
    }

    await ref.read(dictationPronunciationProvider).speak(
          item.sentenceText,
          accent: PronunciationAccent.uk,
        );
  }

  void _triggerHint() {
    if (_inputMode != DictationInputMode.wordByWord ||
        _slotIndex >= _slots.length) {
      return;
    }
    setState(() {
      _hintLevel = (_hintLevel + 1).clamp(1, 2);
      _currentSentenceHadError = true;
      _missedWords.add(_slots[_slotIndex].word.toLowerCase());
      if (_hintLevel >= 2) {
        _wordController.text = _slots[_slotIndex].word;
      }
    });
  }

  void _onWordInputChanged(String raw) {
    if (_slotIndex >= _slots.length) return;
    if (raw.endsWith(' ')) {
      _evaluateWordInput(raw.trim(), submittedWithSpace: true);
    } else if (_wordError) {
      setState(() => _wordError = false);
    }
  }

  void _evaluateWordInput(String raw, {bool submittedWithSpace = false}) {
    if (_slotIndex >= _slots.length) return;
    final candidate = raw.trim();
    if (candidate.isEmpty) {
      _wordController.clear();
      return;
    }

    final expectedSlot = _slots[_slotIndex];
    if (DictationGrader.isWordMatchLoose(candidate, expectedSlot.word)) {
      _wordController.clear();
      setState(() {
        _wordError = false;
        _hintLevel = 0;
        _slotIndex++;
      });
      if (_slotIndex >= _slots.length) {
        unawaited(_completeCurrentSentence(wasCorrect: !_currentSentenceHadError));
      }
      return;
    }

    setState(() {
      _wordError = true;
      _currentSentenceHadError = true;
      _missedWords.add(expectedSlot.word.toLowerCase());
      if (submittedWithSpace) {
        _wordController.value = TextEditingValue(
          text: candidate,
          selection: TextSelection.collapsed(offset: candidate.length),
        );
      }
    });
    unawaited(_shakeController.forward(from: 0));
  }

  void _submitFullSentenceDiff() {
    if (_itemIndex >= _batch.length) return;
    final expected = _batch[_itemIndex].sentenceText;
    final segments = DictationGrader.diffFullSentence(
      _sentenceController.text,
      expected,
    );
    final anyError = segments.any((s) => s.status != WordDiffStatus.correct);
    for (final s in segments) {
      if (s.status != WordDiffStatus.correct && s.expected != null) {
        _missedWords.add(s.expected!.toLowerCase());
      }
    }
    setState(() {
      _fullDiffSegments = segments;
      _currentSentenceHadError = anyError;
    });
  }

  Future<void> _completeCurrentSentence({required bool wasCorrect}) async {
    final item = _batch[_itemIndex];
    final elapsedMs = DateTime.now().difference(_sentenceStart).inMilliseconds;
    await ref.read(dictationSchedulerProvider).recordAttempt(
          item: item,
          wasCorrect: wasCorrect,
          elapsedMs: elapsedMs < 0 ? 0 : elapsedMs,
        );
    if (!mounted) return;

    if (wasCorrect) {
      _cleanFirstTryCount++;
    } else {
      if (!_wrongItems.any((e) => e.sentenceText == item.sentenceText)) {
        _wrongItems.add(item);
      }
    }

    if (_itemIndex + 1 >= _batch.length) {
      setState(() {
        _stage = _DictationStage.summary;
      });
      return;
    }

    setState(() {
      _itemIndex++;
      _prepareCurrentSentence();
    });
    await _playCurrentSentenceAudio();
  }

  void _skipCurrentSentence() {
    if (_itemIndex >= _batch.length) return;
    for (var i = _slotIndex; i < _slots.length; i++) {
      _missedWords.add(_slots[i].word.toLowerCase());
    }
    unawaited(_completeCurrentSentence(wasCorrect: false));
  }

  void _exitZenMode() {
    ref.read(dictationZenModeProvider.notifier).state = false;
    setState(() => _stage = _DictationStage.entry);
    _syncBreathing();
  }

  Future<void> _saveMissedWords() async {
    if (_missedWords.isEmpty) return;
    final lang = ref.read(dictationActiveLanguageProvider);
    final res = await ref.read(dictationSchedulerProvider).saveMissedWordsToFlashcards(
          languageCode: lang,
          words: _missedWords.toList(growable: false),
        );
    if (!mounted) return;
    res.fold(
      onOk: (count) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已将 $count 个生词/错词收入闪卡')),
      ),
      onErr: (err) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final lang = ref.watch(dictationActiveLanguageProvider);
    final cefr = ref.watch(dictationCefrLevelProvider);
    final langName = lang == 'en' ? '英语' : lang.toUpperCase();

    final badgeLabel = '$langName · ${cefr.label} ${cefr.descriptorZh}';

    return switch (_stage) {
      _DictationStage.entry => _buildEntryView(tokens, badgeLabel),
      _DictationStage.emptyHint =>
        _buildEntryView(tokens, badgeLabel, showEmptyPrompt: true),
      _DictationStage.zen => _buildZenView(tokens),
      _DictationStage.summary => _buildSummaryView(tokens),
    };
  }

  Widget _buildEntryView(
    EchoStyleTokens tokens,
    String langBadgeText, {
    bool showEmptyPrompt = false,
  }) {
    return Container(
      color: tokens.bgCanvas,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            langBadgeText,
            style: TextStyle(
              color: tokens.textSecondary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 44),
          AnimatedBuilder(
            animation: _breathController,
            builder: (context, child) {
              final progress = widget.animateBreathing
                  ? _breathController.value
                  : 0.0;
              final haloScale = 1.0 + (progress * 0.18);
              final haloOpacity = 0.28 * (1.0 - progress);
              return SizedBox(
                width: 196,
                height: 196,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    if (widget.animateBreathing)
                      Transform.scale(
                        scale: haloScale,
                        child: Container(
                          width: 152,
                          height: 152,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: tokens.accentPrimarySoft
                                  .withValues(alpha: haloOpacity),
                              width: tokens.borderWidth,
                            ),
                          ),
                        ),
                      ),
                    child!,
                  ],
                ),
              );
            },
            child: InkWell(
              key: const ValueKey<String>('dictation_start_btn'),
              customBorder: const CircleBorder(),
              onTap: _startSession,
              child: Container(
                width: 152,
                height: 152,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tokens.accentPrimary,
                ),
                alignment: Alignment.center,
                child: Text(
                  '开始',
                  style: TextStyle(
                    color: tokens.onAccentPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                  ),
                ),
              ),
            ),
          ),
          if (showEmptyPrompt) ...<Widget>[
            const SizedBox(height: 28),
            Container(
              key: const ValueKey<String>('dictation_empty_hint'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                borderRadius: BorderRadius.circular(tokens.cardRadius),
                border: Border.all(
                  color: tokens.borderSubtle,
                  width: tokens.borderWidth,
                ),
              ),
              child: Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    '当前语言下暂无可听写句源',
                    style: TextStyle(color: tokens.textSecondary, fontSize: 13),
                  ),
                  if (widget.onOpenLibrary != null)
                    TextButton(
                      onPressed: widget.onOpenLibrary,
                      child: const Text('前往资料库'),
                    ),
                  if (widget.onOpenSettings != null)
                    TextButton(
                      onPressed: widget.onOpenSettings,
                      child: const Text('前往设置'),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildZenView(EchoStyleTokens tokens) {
    final item = _batch[_itemIndex];
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.tab):
            _playCurrentSentenceAudio,
        const SingleActivator(LogicalKeyboardKey.keyH, control: true):
            _triggerHint,
      },
      child: Focus(
        child: Container(
          color: tokens.bgCanvas,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Row(
                  children: <Widget>[
                    TextButton(
                      key: const ValueKey<String>('dictation_exit_zen_btn'),
                      onPressed: _exitZenMode,
                      child: Text(
                        '× 退出专注',
                        style: TextStyle(color: tokens.textPrimary),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '句 ${_itemIndex + 1} / ${_batch.length}',
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontFamily: tokens.monoFontFamily,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(width: 8),
                    PopupMenuButton<DictationInputMode>(
                      key: const ValueKey<String>('dictation_zen_more_btn'),
                      tooltip: '切换听写模式',
                      padding: EdgeInsets.zero,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            _inputMode == DictationInputMode.wordByWord
                                ? '逐词即时'
                                : '整句盲打',
                            style: TextStyle(
                              color: tokens.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Icon(
                            Icons.expand_more,
                            size: 18,
                            color: tokens.textSecondary,
                          ),
                        ],
                      ),
                      onSelected: (mode) => setState(() {
                        _inputMode = mode;
                        _fullDiffSegments = null;
                      }),
                      itemBuilder: (_) => <PopupMenuEntry<DictationInputMode>>[
                        PopupMenuItem<DictationInputMode>(
                          value: DictationInputMode.wordByWord,
                          child: Text(
                            _inputMode == DictationInputMode.wordByWord
                                ? '✓ 逐词即时听写（默认）'
                                : '逐词即时听写（默认）',
                          ),
                        ),
                        PopupMenuItem<DictationInputMode>(
                          value: DictationInputMode.fullSentence,
                          child: Text(
                            _inputMode == DictationInputMode.fullSentence
                                ? '✓ 整句盲打对比'
                                : '整句盲打对比',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 16,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          _buildReplayCta(tokens),
                          const SizedBox(height: 20),
                          _inputMode == DictationInputMode.wordByWord
                              ? _buildWordByWordStage(tokens, item)
                              : _buildFullSentenceStage(tokens, item),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              _buildZenToolbar(tokens),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Text(
                  '宽松判分已开启（忽略大小写与标点，容错 dont == don\'t） · 快捷键：Tab 重播 · Ctrl+H 提示',
                  key: const ValueKey<String>('dictation_loose_grading_hint'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: tokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildReplayCta(EchoStyleTokens tokens) {
    return FilledButton(
      key: const ValueKey<String>('dictation_replay_cta'),
      onPressed: _playCurrentSentenceAudio,
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.pillRadius),
        ),
      ),
      child: const Text('🔊 点击波形重播本句 (Tab)'),
    );
  }

  Widget _buildWordByWordStage(
    EchoStyleTokens tokens,
    DictationQueueItem item,
  ) {
    final activeSlot =
        _slotIndex < _slots.length ? _slots[_slotIndex] : null;
    final hintText = activeSlot == null || _hintLevel == 0
        ? null
        : DictationGrader.buildHint(activeSlot.word, level: _hintLevel);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Wrap(
          spacing: 10,
          runSpacing: 14,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            for (var i = 0; i < _slots.length; i++)
              if (i < _slotIndex)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: tokens.success,
                        width: tokens.borderWidth,
                      ),
                    ),
                  ),
                  child: Text(
                    '${_slots[i].leadingPunctuation}${_slots[i].word}${_slots[i].trailingPunctuation}',
                    style: TextStyle(
                      fontFamily: tokens.monoFontFamily,
                      fontSize: 20,
                      color: tokens.success,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                )
              else if (i == _slotIndex)
                AnimatedBuilder(
                  animation: _shakeController,
                  builder: (context, child) {
                    final offset = math.sin(_shakeController.value * math.pi * 4) * 6;
                    return Transform.translate(
                      offset: Offset(offset, 0),
                      child: child,
                    );
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (_slots[i].leadingPunctuation.isNotEmpty)
                        Text(
                          _slots[i].leadingPunctuation,
                          style: TextStyle(
                            fontFamily: tokens.monoFontFamily,
                            fontSize: 20,
                            color: tokens.textPrimary,
                          ),
                        ),
                      Container(
                        width: 140,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.accentPrimarySoft,
                          borderRadius: BorderRadius.circular(tokens.buttonRadius),
                          border: Border(
                            bottom: BorderSide(
                              color: _wordError
                                  ? tokens.danger
                                  : tokens.accentPrimary,
                              width: tokens.borderWidth,
                            ),
                          ),
                        ),
                        child: TextField(
                          key: const ValueKey<String>(
                            'dictation_word_input_field',
                          ),
                          controller: _wordController,
                          focusNode: _wordFocusNode,
                          autofocus: true,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: tokens.monoFontFamily,
                            fontSize: 20,
                            color: _wordError
                                ? tokens.danger
                                : tokens.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: hintText ?? '____',
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: EdgeInsets.zero,
                          ),
                          onChanged: _onWordInputChanged,
                          onSubmitted: (v) => _evaluateWordInput(v),
                        ),
                      ),
                      if (_slots[i].trailingPunctuation.isNotEmpty)
                        Text(
                          _slots[i].trailingPunctuation,
                          style: TextStyle(
                            fontFamily: tokens.monoFontFamily,
                            fontSize: 20,
                            color: tokens.textPrimary,
                          ),
                        ),
                    ],
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: tokens.borderSubtle,
                        width: tokens.borderWidth,
                      ),
                    ),
                  ),
                  child: Text(
                    '${_slots[i].leadingPunctuation}____${_slots[i].trailingPunctuation}',
                    style: TextStyle(
                      fontFamily: tokens.monoFontFamily,
                      fontSize: 20,
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
          ],
        ),
        if (item.translationText != null &&
            item.translationText!.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: 18),
          Text(
            item.translationText!,
            textAlign: TextAlign.center,
            style: TextStyle(color: tokens.textSecondary, fontSize: 14),
          ),
        ],
      ],
    );
  }

  Widget _buildFullSentenceStage(
    EchoStyleTokens tokens,
    DictationQueueItem item,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextField(
          key: const ValueKey<String>('dictation_full_sentence_field'),
          controller: _sentenceController,
          autofocus: true,
          textInputAction: TextInputAction.done,
          style: TextStyle(
            fontFamily: tokens.monoFontFamily,
            fontSize: 20,
            color: tokens.textPrimary,
          ),
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: '盲打整句后按 Enter 核对差异',
          ),
          onSubmitted: (_) => _submitFullSentenceDiff(),
        ),
        const SizedBox(height: 12),
        if (_fullDiffSegments == null)
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _submitFullSentenceDiff,
              child: const Text('核对整句'),
            ),
          )
        else ...<Widget>[
          Container(
            key: const ValueKey<String>('dictation_diff_result'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              borderRadius: BorderRadius.circular(tokens.cardRadius),
              border: Border.all(
                color: tokens.borderSubtle,
                width: tokens.borderWidth,
              ),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              children: <Widget>[
                for (final seg in _fullDiffSegments!)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: seg.status == WordDiffStatus.correct
                          ? tokens.bgElevated
                          : tokens.accentPrimarySoft,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: seg.status == WordDiffStatus.correct
                            ? tokens.success
                            : tokens.danger,
                        width: tokens.borderWidth,
                      ),
                    ),
                    child: Text(
                      switch (seg.status) {
                        WordDiffStatus.correct => seg.expected ?? '',
                        WordDiffStatus.wrong =>
                          '${seg.typed ?? ''} → ${seg.expected ?? ''}',
                        WordDiffStatus.missing => '+ ${seg.expected ?? ''}',
                        WordDiffStatus.extra => '× ${seg.typed ?? ''}',
                      },
                      style: TextStyle(
                        fontFamily: tokens.monoFontFamily,
                        color: seg.status == WordDiffStatus.correct
                            ? tokens.success
                            : tokens.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              key: const ValueKey<String>('dictation_next_sentence_btn'),
              onPressed: () =>
                  _completeCurrentSentence(wasCorrect: !_currentSentenceHadError),
              child: const Text('下一句'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildZenToolbar(EchoStyleTokens tokens) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(
          top: BorderSide(
            color: tokens.borderSubtle,
            width: tokens.borderWidth,
          ),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: <Widget>[
          TextButton.icon(
            key: const ValueKey<String>('dictation_tb_replay'),
            onPressed: _playCurrentSentenceAudio,
            icon: const Icon(Icons.replay, size: 18),
            label: const Text('重播'),
          ),
          TextButton(
            key: const ValueKey<String>('dictation_tb_slow'),
            onPressed: () => setState(() => _isSlowRate = !_isSlowRate),
            child: Text(
              _isSlowRate ? '0.8x ✓' : '0.8x',
              style: TextStyle(
                color:
                    _isSlowRate ? tokens.accentPrimary : tokens.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton.icon(
            key: const ValueKey<String>('dictation_tb_hint'),
            onPressed: _triggerHint,
            icon: const Icon(Icons.lightbulb_outline, size: 18),
            label: const Text('提示'),
          ),
          TextButton.icon(
            key: const ValueKey<String>('dictation_tb_skip'),
            onPressed: _skipCurrentSentence,
            icon: const Icon(Icons.skip_next, size: 18),
            label: const Text('跳过'),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryView(EchoStyleTokens tokens) {
    final total = _batch.length;
    final accuracyPct = total == 0
        ? 100
        : ((_cleanFirstTryCount / total) * 100).round().clamp(0, 100);
    final elapsedSec = DateTime.now().difference(_sessionStart).inSeconds;
    final missedList = _missedWords.toList(growable: false);

    return Center(
      key: const ValueKey<String>('dictation_summary_view'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    '听写完成总结',
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '完成句数：$total 句 · 一次准确率：$accuracyPct% · 用时：${elapsedSec}s',
                    style: TextStyle(color: tokens.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  if (missedList.isEmpty)
                    Text(
                      '本轮全部一次通过，太棒了！',
                      style: TextStyle(
                        color: tokens.success,
                        fontWeight: FontWeight.w600,
                      ),
                    )
                  else ...<Widget>[
                    Text(
                      '错词汇总',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: <Widget>[
                        for (final w in missedList) Chip(label: Text(w)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      key: const ValueKey<String>('dictation_save_missed_btn'),
                      onPressed: _saveMissedWords,
                      icon: const Icon(Icons.add),
                      label: const Text('+ 收入错词到闪卡'),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      if (_wrongItems.isNotEmpty) ...<Widget>[
                        OutlinedButton(
                          key: const ValueKey<String>(
                            'dictation_retry_wrong_btn',
                          ),
                          onPressed: () {
                            final retryList = List<DictationQueueItem>.from(
                              _wrongItems,
                            );
                            _beginZenWithItems(retryList);
                          },
                          child: const Text('重练错句'),
                        ),
                        const SizedBox(width: 10),
                      ],
                      FilledButton(
                        key: const ValueKey<String>('dictation_finish_btn'),
                        onPressed: _exitZenMode,
                        child: const Text('完成返回'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
