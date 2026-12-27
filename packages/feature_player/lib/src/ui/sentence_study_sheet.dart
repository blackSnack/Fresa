import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/blind_gloss_view_model.dart';
import '../application/cue_audio_playback.dart';
import '../application/player_models.dart';
import '../application/player_providers.dart';
import '../application/player_subtitle_facades.dart';
import 'blind_gloss_hint.dart';
import 'echo_audio_wave_widgets.dart';
import 'shadowing_studio_panel.dart';

/// V6 bottom sheet for sentence-level word, shadowing, and grammar study.
class SentenceStudySheet extends ConsumerStatefulWidget {
  const SentenceStudySheet({
    super.key,
    required this.cue,
    required this.mediaId,
    required this.languageCode,
    this.libraryId,
    this.sourceScheme = '',
    this.sourceUri = '',
    this.httpHeaders,
    this.audioTrackConfig,
    this.isPrimaryLanguageMismatch = false,
    this.subtitleRevision,
    this.onPlayCue,
    this.onToggleShadowRecording,
    this.onPlayOriginal,
    this.onPlaySelfRecording,
    this.onResumeEcho,
  });

  final PlayerCueItem cue;
  final String mediaId;
  final String languageCode;
  final StudyLibraryId? libraryId;
  final String sourceScheme;
  final String sourceUri;
  final Map<String, String>? httpHeaders;
  final AudioTrackConfig? audioTrackConfig;
  final bool isPrimaryLanguageMismatch;
  final SubtitleRevision? subtitleRevision;
  final Future<void> Function()? onPlayCue;
  final Future<void> Function()? onToggleShadowRecording;
  final Future<void> Function()? onPlayOriginal;
  final Future<void> Function()? onPlaySelfRecording;
  final Future<void> Function()? onResumeEcho;

  @override
  ConsumerState<SentenceStudySheet> createState() => _SentenceStudySheetState();
}

class _SentenceStudySheetState extends ConsumerState<SentenceStudySheet>
    with WidgetsBindingObserver {
  late final CueAudioPlaybackController _cueAudioController;
  CueAudioPlaybackState _cueAudioState = const CueAudioPlaybackState();
  void Function()? _cueAudioListenerRemover;
  String? _lastOriginalAudioError;

  CueAudioTarget _buildTarget() => CueAudioTarget(
        mediaId: widget.mediaId,
        sourceScheme: widget.sourceScheme,
        sourceUri: widget.sourceUri,
        cueIndex: widget.cue.index,
        startMs: widget.cue.startMs,
        endMs: widget.cue.endMs,
        httpHeaders: widget.httpHeaders,
        audioTrackConfig:
            widget.audioTrackConfig ?? ref.read(playerActiveAudioTrackConfigProvider),
      );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cueAudioController = CueAudioPlaybackController(
      audioExtractionPort: ref.read(playerAudioExtractionPortProvider),
      playAudioBytes: ref.read(playerPlayAudioBytesProvider),
      playAudioBytesWithResult: ref.read(playerPlayAudioBytesWithResultProvider),
      pauseAudioBytes: ref.read(playerPauseAudioBytesProvider),
      resumeAudioBytes: ref.read(playerResumeAudioBytesProvider),
      stopAudioBytes: ref.read(playerStopAudioBytesProvider),
      completedStream: ref.read(playerAudioBytesCompletedStreamProvider),
    );
    _cueAudioListenerRemover = _cueAudioController.addListener((next) {
      if (!mounted) return;
      final err = next.hasError ? next.errorMessage : null;
      if (err != null && err.isNotEmpty && err != _lastOriginalAudioError) {
        _lastOriginalAudioError = err;
        showEchoToast(context, err, tone: EchoToastTone.error);
      } else if (err == null || err.isEmpty) {
        _lastOriginalAudioError = null;
      }
      setState(() => _cueAudioState = next);
    });
  }

  @override
  void didUpdateWidget(covariant SentenceStudySheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaId != widget.mediaId ||
        oldWidget.sourceUri != widget.sourceUri ||
        oldWidget.cue.index != widget.cue.index ||
        oldWidget.cue.startMs != widget.cue.startMs ||
        oldWidget.cue.endMs != widget.cue.endMs) {
      unawaited(_cueAudioController.switchTarget(_buildTarget()));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(_cueAudioController.pause());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cueAudioListenerRemover?.call();
    _cueAudioListenerRemover = null;
    _cueAudioController.dispose();
    super.dispose();
  }

  Future<void> _handlePlayCueTap() async {
    final playCallback = widget.onPlayCue;
    if (playCallback != null) {
      await playCallback();
      return;
    }
    await _cueAudioController.toggle(_buildTarget());
  }

  Future<void> _handleToggleShadowRecording() async {
    await _cueAudioController.stop();
    if (widget.onToggleShadowRecording != null) {
      await widget.onToggleShadowRecording!();
      return;
    }
    final shadowFacade = ref.read(playerShadowFacadeProvider);
    if (shadowFacade.state.isRecording) {
      await shadowFacade.stopRecording();
    } else {
      await shadowFacade.startRecording(cueIndex: widget.cue.index);
    }
  }

  void _showMessage(BuildContext context, String message) {
    showEchoToast(context, message);
  }

  Future<void> _saveCueToFlashcard(BuildContext context, WidgetRef ref) async {
    final useCase = ref.read(sentenceFlashcardUseCaseProvider);
    if (useCase == null) {
      _showMessage(context, '当前环境未挂载闪卡存储，无法添加到闪卡');
      return;
    }
    final activeLibraryId = ref.read(playerActiveLibraryIdProvider);
    final originLibraryId = widget.libraryId ?? activeLibraryId;
    if (activeLibraryId != originLibraryId) {
      _showMessage(context, '当前学习语库已切换，未将原句子收入闪卡');
      return;
    }
    final result = await useCase.saveCueToFlashcard(
      libraryId: originLibraryId,
      mediaId: widget.mediaId,
      cue: widget.cue,
      isPrimaryLanguageMismatch: widget.isPrimaryLanguageMismatch,
    );
    if (!context.mounted) return;
    result.fold(
      onOk: (saved) => _showMessage(
        context,
        saved.alreadyExists ? '该句已在闪卡中' : '已添加到闪卡',
      ),
      onErr: (error) => _showMessage(context, error.message),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cue = widget.cue;
    final mediaId = widget.mediaId;
    final isPrimaryLanguageMismatch = widget.isPrimaryLanguageMismatch;
    final subtitleRevision = widget.subtitleRevision;
    final tokens = EchoStyleTokens.of(context);
    final StudyLibraryId originLibraryId =
        widget.libraryId ?? ref.watch(playerActiveLibraryIdProvider);
    final cueAnalysis = ref.watch(
      playerCueAnalysisProvider((
        text: cue.text,
        cueIndex: cue.index,
        subtitleRevision: subtitleRevision,
        isPrimaryLanguageMismatch: isPrimaryLanguageMismatch,
        studyLanguage: originLibraryId,
      )),
    );
    final activeSnapshot = cueAnalysis.snapshot;
    final unavailableNotice = cueAnalysis.unavailableNotice;

    final List<SentenceStudyWordRow> studyRows;
    if (cueAnalysis.isMismatch) {
      studyRows = const <SentenceStudyWordRow>[];
    } else if (activeSnapshot != null) {
      studyRows = buildSentenceStudyWordRows(activeSnapshot);
    } else if (cueAnalysis.isUnavailable && !cueAnalysis.isLanguageRegistered) {
      studyRows = const <SentenceStudyWordRow>[];
    } else {
      final seenLemmas = <String>{};
      final fallback = <SentenceStudyWordRow>[];
      var pos = 0;
      for (final token in cueAnalysis.tokens) {
        if (!token.isWord || token.lemma.isEmpty) continue;
        if (!seenLemmas.add(token.lemma)) continue;
        fallback.add(
          SentenceStudyWordRow(
            lemma: token.lemma,
            cefrLabel: cueAnalysis.isUnavailable ? null : token.cefr?.label,
            snapshotEntry: null,
            firstUtf16Start: pos++,
          ),
        );
      }
      studyRows = fallback;
    }
    const fallbackGrammar = '当前句子暂无额外语法注释。可结合上下文关注时态、搭配与语气。';

    return Material(
      color: tokens.bgCanvas,
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(tokens.sheetRadius),
      ),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Container(
          constraints: const BoxConstraints(maxHeight: 720),
          decoration: BoxDecoration(
            color: tokens.bgCanvas,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(tokens.sheetRadius),
            ),
          ),
          child: DefaultTabController(
            length: 3,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  SizedBox(
                    height: 36,
                    child: Stack(
                      alignment: Alignment.center,
                      children: <Widget>[
                        Text(
                          '单句精学 · #${cue.index + 1}',
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: EchoNavButton.close(
                            key: const ValueKey<String>('sentence_study_close_btn'),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: PopupMenuButton<String>(
                            key: const ValueKey<String>('sentence_more_menu'),
                            tooltip: '更多操作',
                            onSelected: (value) {
                              switch (value) {
                                case 'copy':
                                  final copyText = cue.translation.trim().isEmpty
                                      ? cue.text
                                      : '${cue.text}\n${cue.translation}';
                                  unawaited(
                                    Clipboard.setData(
                                      ClipboardData(text: copyText),
                                    ),
                                  );
                                  _showMessage(context, '已复制字幕到剪贴板');
                                case 'share':
                                  final shareText = cue.translation.trim().isEmpty
                                      ? cue.text
                                      : '${cue.text}\n${cue.translation}';
                                  unawaited(
                                    Clipboard.setData(
                                      ClipboardData(text: shareText),
                                    ),
                                  );
                                  _showMessage(context, '已复制分享内容');
                                case 'flashcard':
                                  unawaited(_saveCueToFlashcard(context, ref));
                              }
                            },
                            itemBuilder: (_) => const <PopupMenuEntry<String>>[
                              PopupMenuItem<String>(
                                value: 'copy',
                                child: Text('拷贝字幕'),
                              ),
                              PopupMenuItem<String>(
                                value: 'share',
                                child: Text('分享字幕'),
                              ),
                              PopupMenuItem<String>(
                                value: 'flashcard',
                                child: Text('添加到闪卡'),
                              ),
                            ],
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
                  const SizedBox(height: 4),
                  Container(
                    key: const ValueKey<String>('sentence_cue_card'),
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: tokens.bgSurface,
                      borderRadius: BorderRadius.circular(tokens.cardRadius),
                      border: Border.fromBorderSide(tokens.subtleBorderSide),
                      boxShadow: tokens.cardShadows,
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                cue.text,
                                style: TextStyle(
                                  color: tokens.textPrimary,
                                  fontFamily: tokens.subtitleFontFamily,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  height: 1.4,
                                ),
                              ),
                              if (cue.translation.isNotEmpty) ...<Widget>[
                                const SizedBox(height: 4),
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
                        EchoCuePlayButton(
                          key: const ValueKey<String>('sentence_cue_play_btn'),
                          waveKey: const ValueKey<String>(
                            'sentence_cue_play_waveform',
                          ),
                          size: 36,
                          status: _cueAudioState.status,
                          errorTooltip: _cueAudioState.errorMessage,
                          onPressed: () => unawaited(_handlePlayCueTap()),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  TabBar(
                    labelColor: tokens.textPrimary,
                    unselectedLabelColor: tokens.textSecondary,
                    labelStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    indicator: UnderlineTabIndicator(
                      borderSide: BorderSide(
                        color: tokens.accentPrimary,
                        width: 2,
                      ),
                    ),
                    indicatorSize: TabBarIndicatorSize.tab,
                    tabs: const <Widget>[
                      Tab(text: '单词'),
                      Tab(text: '跟读'),
                      Tab(text: '语法'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: TabBarView(
                      children: <Widget>[
                        isPrimaryLanguageMismatch
                            ? SingleChildScrollView(
                                padding: EdgeInsets.zero,
                                child: Container(
                                  key: const ValueKey<String>(
                                    'sentence_study_mismatch_notice',
                                  ),
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: tokens.accentAcousticSoft,
                                    borderRadius: BorderRadius.circular(
                                      tokens.cardRadius,
                                    ),
                                    border: Border.fromBorderSide(
                                      tokens.subtleBorderSide,
                                    ),
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Icon(
                                        Icons.info_outline,
                                        size: 16,
                                        color: tokens.accentAcoustic,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '主字幕语种与当前学习语库不匹配，已暂停词汇分析与新建闪卡。播放、字幕与 AB 循环仍可正常使用。',
                                          style: TextStyle(
                                            color: tokens.textPrimary,
                                            fontSize: 12.5,
                                            height: 1.45,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  if (unavailableNotice != null) ...<Widget>[
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: tokens.bgElevated,
                                        borderRadius: BorderRadius.circular(
                                          tokens.controlRadius,
                                        ),
                                        border: Border.fromBorderSide(
                                          tokens.subtleBorderSide,
                                        ),
                                      ),
                                      child: Text(
                                        unavailableNotice,
                                        style: TextStyle(
                                          color: tokens.textSecondary,
                                          fontSize: 11.5,
                                          height: 1.35,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                  ],
                                  Expanded(
                                    child: ListView.separated(
                                      padding: EdgeInsets.zero,
                                      itemCount: studyRows.length,
                                      separatorBuilder: (_, __) =>
                                          const SizedBox(height: 6),
                                      itemBuilder: (ctx, index) =>
                                          _SentenceStudyWordRowTile(
                                        row: studyRows[index],
                                        cue: cue,
                                        mediaId: mediaId,
                                        originLibraryId: originLibraryId,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                        SingleChildScrollView(
                          padding: EdgeInsets.zero,
                          child: ShadowingStudioPanel(
                            cueIndex: cue.index,
                            cueText: cue.text,
                            originalAudioState: _cueAudioState,
                            onToggleRecording: _handleToggleShadowRecording,
                            onPlayOriginal: widget.onPlayOriginal ??
                                () => _cueAudioController.toggle(_buildTarget()),
                            onPlaySelfRecording: widget.onPlaySelfRecording,
                            onResumeEcho: widget.onResumeEcho,
                          ),
                        ),
                        SingleChildScrollView(
                          padding: EdgeInsets.zero,
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: tokens.bgSurface,
                              borderRadius:
                                  BorderRadius.circular(tokens.cardRadius),
                              border: Border.fromBorderSide(tokens.subtleBorderSide),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'AI 句法与地道表达解析',
                                  style: TextStyle(
                                    color: tokens.accentAcoustic,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  cue.grammar ?? fallbackGrammar,
                                  style: TextStyle(
                                    color: tokens.textPrimary,
                                    fontSize: 13,
                                    height: 1.55,
                                  ),
                                ),
                              ],
                            ),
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
      ),
    );
  }
}

class _SentenceStudyWordRowTile extends ConsumerWidget {
  const _SentenceStudyWordRowTile({
    required this.row,
    required this.cue,
    required this.mediaId,
    required this.originLibraryId,
  });

  final SentenceStudyWordRow row;
  final PlayerCueItem cue;
  final String mediaId;
  final StudyLibraryId originLibraryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = EchoStyleTokens.of(context);
    final speaker = ref.watch(pronunciationSpeakerProvider);
    final profileService = ref.watch(languageProfileServiceProvider);
    // Manual channel lookup solely for UK/US/flashcard actions and manual-only
    // rows (never used as auto blind-gloss fallback when snapshotEntry != null).
    final lookupAsync = ref.watch(
      manualWordLookupProvider(
        (
          studyLanguage: originLibraryId,
          surfaceWord: row.lemma,
          isMismatch: false,
        ),
      ),
    );
    final ManualWordLookupView? view = lookupAsync.when(
      data: (data) => data,
      loading: () => null,
      error: (_, __) => ManualWordLookupView(
        status: ManualWordLookupStatus.unavailable,
        lemma: row.lemma,
        studyLanguage: originLibraryId,
        unavailableMessage: '当前学习语种离线词典暂不可用',
      ),
    );
    final isLoading = view == null;
    final meaning = isLoading
        ? '正在查询词典…'
        : view.isUnavailable
            ? (view.unavailableMessage ?? '当前学习语种离线词典暂不可用')
            : view.isFound
                ? (view.pos.trim().isEmpty
                    ? view.meaningPrimary
                    : '${view.pos.trim()} ${view.meaningPrimary}')
                : '离线基础词汇';
    final lemma = row.snapshotEntry != null
        ? row.lemma
        : (view?.isFound == true ? view!.lemma : row.lemma);
    final cefrLabel = row.cefrLabel;
    final canSave =
        !isLoading && view.isFound && profileService != null;
    final rowStyle = OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(
        horizontal: 7,
        vertical: 5,
      ),
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: tokens.textSecondary,
      backgroundColor: tokens.bgElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.pillRadius),
        side: tokens.subtleBorderSide,
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 11,
        vertical: 9,
      ),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        border: Border.fromBorderSide(tokens.subtleBorderSide),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(
                      lemma,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (cefrLabel != null && cefrLabel.isNotEmpty) ...<Widget>[
                      const SizedBox(width: 6),
                      Text(
                        cefrLabel,
                        style: TextStyle(
                          color: tokens.accentAcoustic,
                          fontFamily: tokens.monoFontFamily,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ],
                ),
                if (row.snapshotEntry != null) ...<Widget>[
                  BlindGlossHint(
                    key: ValueKey<String>(
                      'sentence_study_blind_gloss_${row.lemma}_${row.senseId ?? 'none'}',
                    ),
                    entry: row.snapshotEntry,
                    color: tokens.textSecondary,
                    fontSize: 11.5,
                    height: 1.2,
                    topGap: 2,
                  ),
                ] else ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    meaning,
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
          OutlinedButton(
            onPressed: () => unawaited(
              speaker.speak(
                lemma,
                accent: PronunciationAccent.uk,
              ),
            ),
            style: rowStyle,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Text('UK'),
                const SizedBox(width: 3),
                EchoV6Icon(
                  EchoV6IconKind.vol,
                  size: 13,
                  color: tokens.textSecondary,
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          OutlinedButton(
            onPressed: () => unawaited(
              speaker.speak(
                lemma,
                accent: PronunciationAccent.us,
              ),
            ),
            style: rowStyle,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Text('US'),
                const SizedBox(width: 3),
                EchoV6Icon(
                  EchoV6IconKind.vol,
                  size: 13,
                  color: tokens.textSecondary,
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          FilledButton(
            onPressed: !canSave
                ? null
                : () async {
                    if (ref.read(playerActiveLibraryIdProvider) !=
                        originLibraryId) {
                      showEchoToast(
                        context,
                        '当前学习语库已切换，未将原单词收入闪卡',
                      );
                      return;
                    }
                    final result = await saveManualWordFlashcard(
                      profileService: profileService,
                      view: view,
                      contextSentence: cue.text,
                      contextTrans: cue.translation,
                      mediaId: mediaId,
                      timestampMs: cue.startMs,
                    );
                    if (!context.mounted) return;
                    showEchoToast(
                      context,
                      result.isOk
                          ? '已收入单词闪卡：$lemma'
                          : result.errorOrNull!.message,
                      tone: result.isOk
                          ? EchoToastTone.success
                          : EchoToastTone.error,
                    );
                  },
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 5,
              ),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              backgroundColor: tokens.accentPrimary,
              foregroundColor: tokens.onAccentPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(tokens.pillRadius),
              ),
            ),
            child: const Text(
              '+ 闪卡',
              style: TextStyle(fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }
}
