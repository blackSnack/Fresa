import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'application/import_port.dart';
import 'import_providers.dart';

/// Confirmation screen for creating a virtual series from scanned local files,
/// enforcing real-time duplicate name protection and natural/custom episode order.
class NewSeriesConfirmView extends ConsumerStatefulWidget {
  const NewSeriesConfirmView({
    super.key,
    required this.initialTitle,
    required this.initialEpisodes,
    required this.onCancel,
    required this.onCreated,
    this.onAppended,
    this.browseDirectory,
  });

  final String initialTitle;
  final List<SeriesEpisodeDraft> initialEpisodes;
  final VoidCallback onCancel;
  final ValueChanged<String> onCreated;
  final void Function(
    String containerId,
    String title,
    AppendEpisodesResult result,
  )? onAppended;
  final String? browseDirectory;

  @override
  ConsumerState<NewSeriesConfirmView> createState() =>
      _NewSeriesConfirmViewState();
}

class _NewSeriesConfirmViewState extends ConsumerState<NewSeriesConfirmView> {
  late final TextEditingController _titleController;
  late List<SeriesEpisodeDraft> _episodes;
  List<ExistingSeriesSummary> _existingSeries = const <ExistingSeriesSummary>[];
  bool _appendMode = false;
  String? _selectedSeriesId;
  String? _duplicateError;
  String? _submitError;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.initialTitle);
    _episodes = List<SeriesEpisodeDraft>.from(widget.initialEpisodes);
    unawaited(_validateTitle(widget.initialTitle));
    unawaited(_loadExistingSeries());
  }

  Future<void> _loadExistingSeries() async {
    final items = await ref.read(importDataPortProvider).listExistingSeries();
    if (!mounted) return;
    setState(() {
      _existingSeries = items;
      if (_selectedSeriesId == null && items.isNotEmpty) {
        _selectedSeriesId = items.first.id;
      }
    });
  }

  ExistingSeriesSummary? get _selectedSeries {
    for (final s in _existingSeries) {
      if (s.id == _selectedSeriesId) return s;
    }
    return null;
  }

  bool _isEpisodeDuplicateInSelected(SeriesEpisodeDraft ep) {
    final target = _selectedSeries;
    if (!_appendMode || target == null) return false;
    return target.sourceKeys.contains('${ep.sourceScheme}|${ep.filePath}');
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _validateTitle(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      if (!mounted) return;
      setState(() => _duplicateError = '剧集名称不能为空');
      return;
    }
    final port = ref.read(importDataPortProvider);
    final taken = await port.isContainerNameTaken(trimmed, kind: 'series');
    if (!mounted || _titleController.text.trim() != trimmed) return;
    setState(() {
      _duplicateError = taken ? '已存在同名剧集，请修改名称' : null;
    });
  }

  Future<void> _submit() async {
    if (_submitting || _episodes.isEmpty) return;
    if (_appendMode) {
      final target = _selectedSeries;
      if (target == null) return;
      setState(() {
        _submitting = true;
        _submitError = null;
      });
      final port = ref.read(importDataPortProvider);
      final res = await port.appendEpisodesToSeries(
        containerId: target.id,
        candidates: _episodes,
        lastBrowseDir: widget.browseDirectory,
        deferMetadataProbe: true,
      );
      if (!mounted) return;
      res.fold(
        onOk: (result) {
          setState(() => _submitting = false);
          if (widget.onAppended != null) {
            widget.onAppended!(target.id, target.title, result);
          } else {
            widget.onCreated(target.id);
          }
        },
        onErr: (err) => setState(() {
          _submitting = false;
          _submitError = err.message;
        }),
      );
      return;
    }

    if (_duplicateError != null) return;
    setState(() {
      _submitting = true;
      _submitError = null;
    });

    final port = ref.read(importDataPortProvider);
    final res = await port.createVirtualSeries(
      title: _titleController.text,
      episodes: _episodes,
      lastBrowseDir: widget.browseDirectory,
      deferMetadataProbe: true,
    );
    if (!mounted) return;
    res.fold(
      onOk: (containerId) {
        setState(() => _submitting = false);
        widget.onCreated(containerId);
      },
      onErr: (err) => setState(() {
        _submitting = false;
        _submitError = err.message;
        if (err.code == EchoErrorCode.duplicateSeriesName) {
          _duplicateError = err.message;
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final activeLangCode = ref.watch(importActiveLanguageCodeProvider);
    final activePack = BaseLanguagePacks.requireByCode(activeLangCode);
    final dupCount = _appendMode
        ? _episodes.where(_isEpisodeDuplicateInSelected).length
        : 0;
    final newCount = _episodes.length - dupCount;
    final canSubmit = !_submitting &&
        _episodes.isNotEmpty &&
        (_appendMode
            ? _selectedSeries != null
            : (_duplicateError == null &&
                _titleController.text.trim().isNotEmpty));
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      borderSide: tokens.subtleBorderSide,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: 52,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: <Widget>[
                EchoNavButton.back(
                  key: const ValueKey<String>('series_back_btn'),
                  onPressed: widget.onCancel,
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      _appendMode ? '添加到已有剧集' : '新建剧集确认',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                FilledButton(
                  key: const ValueKey<String>('series_confirm_btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.accentPrimary,
                    foregroundColor: tokens.onAccentPrimary,
                    disabledBackgroundColor: tokens.bgElevated,
                    disabledForegroundColor: tokens.textTertiary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(tokens.pillRadius),
                    ),
                  ),
                  onPressed: canSubmit ? _submit : null,
                  child: Text(
                    _submitting
                        ? (_appendMode ? '追加中...' : '创建中...')
                        : (_appendMode ? '追加分集' : '完成导入'),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    EchoSegmentedControl<bool>(
                      value: _appendMode,
                      options: const <EchoSegmentOption<bool>>[
                        EchoSegmentOption<bool>(
                          key: ValueKey<String>('series_mode_create_btn'),
                          value: false,
                          label: '创建新剧集',
                        ),
                        EchoSegmentOption<bool>(
                          key: ValueKey<String>('series_mode_append_btn'),
                          value: true,
                          label: '添加到已有剧集',
                        ),
                      ],
                      onChanged: (append) => setState(() {
                        _appendMode = append;
                        _submitError = null;
                      }),
                    ),
                    const SizedBox(height: 14),
                    if (!_appendMode) ...<Widget>[
                      TextField(
                        key: const ValueKey<String>('series_title_input'),
                        controller: _titleController,
                        onChanged: (value) => unawaited(_validateTitle(value)),
                        decoration: InputDecoration(
                          labelText: '剧集名称',
                          hintText: '输入虚拟剧集名称',
                          filled: true,
                          fillColor: tokens.bgSurface,
                          border: fieldBorder,
                          enabledBorder: fieldBorder,
                          focusedBorder: fieldBorder.copyWith(
                            borderSide: BorderSide(color: tokens.accentPrimary),
                          ),
                        ),
                      ),
                      if (_duplicateError != null) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(
                          _duplicateError!,
                          key: const ValueKey<String>('series_duplicate_error'),
                          style: TextStyle(
                            color: tokens.danger,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ] else if (_existingSeries.isEmpty)
                      EchoSectionCard(
                        padding: const EdgeInsets.all(14),
                        child: Text(
                          '资料库中暂无已有剧集，请切换回「创建新剧集」完成导入。',
                          style: TextStyle(
                            color: tokens.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      )
                    else ...<Widget>[
                      EchoSectionCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: Row(
                          children: <Widget>[
                            Text(
                              '目标剧集',
                              style: TextStyle(
                                color: tokens.textSecondary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  key: const ValueKey<String>(
                                    'series_append_target_dropdown',
                                  ),
                                  value: _selectedSeries?.id,
                                  isExpanded: true,
                                  isDense: true,
                                  dropdownColor: tokens.bgSurface,
                                  borderRadius: BorderRadius.circular(
                                    tokens.controlRadius,
                                  ),
                                  style: TextStyle(
                                    color: tokens.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  items: <DropdownMenuItem<String>>[
                                    for (final s in _existingSeries)
                                      DropdownMenuItem<String>(
                                        value: s.id,
                                        child: Text(
                                          '${s.title}（${s.episodeCount} 集）',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (nextId) => setState(
                                    () => _selectedSeriesId = nextId,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '预计新增 $newCount 集，自动去重跳过 $dupCount 集',
                        key: const ValueKey<String>('series_append_dedup_hint'),
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    if (_submitError != null &&
                        _submitError != _duplicateError) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        _submitError!,
                        style: TextStyle(color: tokens.danger, fontSize: 12.5),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '分集预览（已按自然数字顺序排序，可上下调整或移除）',
                            style: TextStyle(
                              color: tokens.textSecondary,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                        Text(
                          '${_episodes.length} 集',
                          style: TextStyle(
                            color: tokens.textTertiary,
                            fontFamily: tokens.monoFontFamily,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: _episodes.isEmpty
                          ? Center(
                              child: Text(
                                '暂无可导入的分集',
                                style:
                                    TextStyle(color: tokens.textSecondary),
                              ),
                            )
                          : ReorderableListView.builder(
                              buildDefaultDragHandles: false,
                              itemCount: _episodes.length,
                              onReorderItem: (oldIndex, newIndex) {
                                setState(() {
                                  final moved = _episodes.removeAt(oldIndex);
                                  _episodes.insert(newIndex, moved);
                                });
                              },
                              itemBuilder: (_, idx) {
                                final ep = _episodes[idx];
                                final isDup = _isEpisodeDuplicateInSelected(ep);
                                final subName = ep.preloadedSubtitleFileName ??
                                    ep.sidecarSubtitlePath;
                                final subLang = subName == null
                                    ? null
                                    : BaseLanguagePacks
                                        .inferKnownLanguageTagFromFileName(
                                        subName,
                                      );
                                final subMatched = subLang != null &&
                                    activePack.matchesSubtitleTag(subLang);
                                final hasSub = subName != null &&
                                    subName.trim().isNotEmpty;
                                return Container(
                                  key: ValueKey<String>('series_ep_${ep.filePath}'),
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    10,
                                    8,
                                    10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: tokens.bgSurface,
                                    borderRadius: BorderRadius.circular(
                                      tokens.cardRadius,
                                    ),
                                    border: Border.fromBorderSide(
                                      tokens.subtleBorderSide,
                                    ),
                                  ),
                                  child: Row(
                                    children: <Widget>[
                                      SizedBox(
                                        width: 28,
                                        child: Text(
                                          '#${idx + 1}',
                                          style: TextStyle(
                                            color: tokens.textSecondary,
                                            fontFamily: tokens.monoFontFamily,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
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
                                              isDup
                                                  ? '已存在 · 追加时自动去重跳过'
                                                  : (subMatched
                                                      ? '音轨：默认音轨 · 主字幕已匹配（$subLang）'
                                                      : (hasSub
                                                          ? '音轨：默认音轨 · 外挂字幕语种未匹配，稍后可确认或添加'
                                                          : '音轨：默认音轨 · 主字幕未匹配（稍后可添加）')),
                                              style: TextStyle(
                                                color: isDup
                                                    ? tokens.textTertiary
                                                    : (subMatched
                                                        ? tokens.accentAcoustic
                                                        : tokens.textSecondary),
                                                fontSize: 11,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      IconButton(
                                        key: ValueKey<String>(
                                          'series_ep_remove_$idx',
                                        ),
                                        tooltip: '移除此集',
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints.tightFor(
                                          width: 32,
                                          height: 32,
                                        ),
                                        splashRadius: 16,
                                        onPressed: () {
                                          setState(() => _episodes.removeAt(idx));
                                        },
                                        icon: EchoV6Icon(
                                          EchoV6IconKind.close,
                                          size: 16,
                                          color: tokens.textTertiary,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      ReorderableDragStartListener(
                                        key: ValueKey<String>(
                                          'series_ep_drag_$idx',
                                        ),
                                        index: idx,
                                        child: Tooltip(
                                          message: '拖拽排序',
                                          child: MouseRegion(
                                            cursor: SystemMouseCursors.grab,
                                            child: SizedBox(
                                              width: 28,
                                              height: 32,
                                              child: Center(
                                                child: Column(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: <Widget>[
                                                    Container(
                                                      width: 14,
                                                      height: 1.8,
                                                      decoration: BoxDecoration(
                                                        color: tokens.textTertiary,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                          tokens.pillRadius,
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(height: 4),
                                                    Container(
                                                      width: 14,
                                                      height: 1.8,
                                                      decoration: BoxDecoration(
                                                        color: tokens.textTertiary,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                          tokens.pillRadius,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

