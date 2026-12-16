import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'import_providers.dart';
import 'import_repository.dart';

/// Confirmation screen for creating a virtual series from scanned local files,
/// enforcing real-time duplicate name protection and natural/custom episode order.
class NewSeriesConfirmView extends ConsumerStatefulWidget {
  const NewSeriesConfirmView({
    super.key,
    required this.initialTitle,
    required this.initialEpisodes,
    required this.onCancel,
    required this.onCreated,
    this.browseDirectory,
  });

  final String initialTitle;
  final List<SeriesEpisodeDraft> initialEpisodes;
  final VoidCallback onCancel;
  final ValueChanged<String> onCreated;
  final String? browseDirectory;

  @override
  ConsumerState<NewSeriesConfirmView> createState() =>
      _NewSeriesConfirmViewState();
}

class _NewSeriesConfirmViewState extends ConsumerState<NewSeriesConfirmView> {
  late final TextEditingController _titleController;
  late List<SeriesEpisodeDraft> _episodes;
  String? _duplicateError;
  String? _submitError;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.initialTitle);
    _episodes = List<SeriesEpisodeDraft>.from(widget.initialEpisodes);
    unawaited(_validateTitle(widget.initialTitle));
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
    final repo = ref.read(importRepositoryProvider);
    final taken = await repo.isSeriesNameTaken(trimmed);
    if (!mounted || _titleController.text.trim() != trimmed) return;
    setState(() {
      _duplicateError = taken ? '已存在同名剧集，请修改名称' : null;
    });
  }

  Future<void> _submit() async {
    if (_submitting || _duplicateError != null || _episodes.isEmpty) return;
    setState(() {
      _submitting = true;
      _submitError = null;
    });

    final repo = ref.read(importRepositoryProvider);
    final res = await repo.createVirtualSeries(
      title: _titleController.text,
      episodes: _episodes,
      lastBrowseDir: widget.browseDirectory,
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
    final canSubmit = !_submitting &&
        _duplicateError == null &&
        _titleController.text.trim().isNotEmpty &&
        _episodes.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              OutlinedButton.icon(
                key: const ValueKey<String>('series_back_btn'),
                onPressed: widget.onCancel,
                icon: const Icon(Icons.arrow_back, size: 16),
                label: const Text('返回'),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '新建剧集确认（共 ${_episodes.length} 集）',
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              FilledButton(
                key: const ValueKey<String>('series_confirm_btn'),
                onPressed: canSubmit ? _submit : null,
                child: Text(_submitting ? '创建中...' : '确认创建剧集'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey<String>('series_title_input'),
            controller: _titleController,
            onChanged: (value) => unawaited(_validateTitle(value)),
            decoration: const InputDecoration(
              labelText: '剧集名称',
              hintText: '输入虚拟剧集名称',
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
          if (_submitError != null && _submitError != _duplicateError) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              _submitError!,
              style: TextStyle(color: tokens.danger, fontSize: 12.5),
            ),
          ],
          const SizedBox(height: 14),
          Text(
            '分集预览（已按自然数字顺序排序，可上下调整或移除）：',
            style: TextStyle(
              color: tokens.textSecondary,
              fontSize: 12.5,
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _episodes.isEmpty
                ? Center(
                    child: Text(
                      '暂无可导入的分集',
                      style: TextStyle(color: tokens.textSecondary),
                    ),
                  )
                : ReorderableListView.builder(
                    itemCount: _episodes.length,
                    onReorderItem: (oldIndex, newIndex) {
                      setState(() {
                        final moved = _episodes.removeAt(oldIndex);
                        _episodes.insert(newIndex, moved);
                      });
                    },
                    itemBuilder: (_, idx) {
                      final ep = _episodes[idx];
                      final hasSub = ep.sidecarSubtitlePath != null ||
                          ep.preloadedSubtitleBytes != null;
                      return Card(
                        key: ValueKey<String>('series_ep_${ep.filePath}'),
                        child: ListTile(
                          leading: Text(
                            '#${idx + 1}',
                            style: TextStyle(
                              fontFamily: tokens.monoFontFamily,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          title: Text(ep.title),
                          subtitle: Text(
                            hasSub ? '已匹配同目录外挂字幕' : '未检测到同名外挂字幕',
                            style: TextStyle(
                              color: hasSub
                                  ? tokens.accentPrimary
                                  : tokens.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                          trailing: IconButton(
                            tooltip: '移除此集',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () {
                              setState(() => _episodes.removeAt(idx));
                            },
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
