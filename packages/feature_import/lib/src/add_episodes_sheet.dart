import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'import_providers.dart';
import 'import_repository.dart';
import 'local_media_scanner.dart';
import 'natural_sort.dart';

/// `+ 添加分集` modal offering active `本地文件` append with path deduplication
/// plus cleanly marked Stage 2 `SMB` / `WebDAV` sources.
class AddEpisodesSheet extends ConsumerStatefulWidget {
  const AddEpisodesSheet({
    super.key,
    required this.containerId,
    this.onCompleted,
  });

  final String containerId;
  final ValueChanged<AppendEpisodesResult>? onCompleted;

  @override
  ConsumerState<AddEpisodesSheet> createState() => _AddEpisodesSheetState();
}

class _AddEpisodesSheetState extends ConsumerState<AddEpisodesSheet> {
  String? _statusMessage;
  bool _isError = false;
  bool _busy = false;

  Future<void> _pickAndAppendLocalFiles() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final picker = ref.read(localMediaPickerProvider);
      final picked = await picker(mediaType: 'video', allowMultiple: true);
      if (picked == null || picked.filePaths.isEmpty || !mounted) return;

      final subPaths = picked.filePaths
          .where(LocalMediaScanner.isSubtitleFile)
          .toList(growable: false);
      final drafts = <SeriesEpisodeDraft>[];
      String? browseDir;

      for (final path in picked.filePaths) {
        if (LocalMediaScanner.isSubtitleFile(path)) continue;
        final type = LocalMediaScanner.classifyMediaType(path) ?? 'video';
        browseDir ??= p.dirname(path);
        drafts.add(
          SeriesEpisodeDraft(
            filePath: path,
            title: p.basenameWithoutExtension(path),
            mediaType: type,
            sidecarSubtitlePath: LocalMediaScanner.findMatchingSidecarSubtitle(
              path,
              companionSubtitlePaths: subPaths,
            ),
          ),
        );
      }

      if (drafts.isEmpty) {
        setState(() {
          _statusMessage = '未选择有效的媒体文件';
          _isError = true;
        });
        return;
      }

      drafts.sort((a, b) => NaturalSort.compare(a.title, b.title));
      final repo = ref.read(importRepositoryProvider);
      final res = await repo.appendEpisodesToSeries(
        containerId: widget.containerId,
        candidates: drafts,
        lastBrowseDir: browseDir,
      );
      if (!mounted) return;
      res.fold(
        onOk: (result) {
          setState(() {
            _statusMessage =
                '已新增 ${result.addedCount} 集，自动去重跳过 ${result.skippedDuplicateCount} 集';
            _isError = false;
          });
          widget.onCompleted?.call(result);
        },
        onErr: (err) => setState(() {
          _statusMessage = err.message;
          _isError = true;
        }),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '+ 添加分集',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('add_episodes_close_btn'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              if (_statusMessage != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _statusMessage!,
                  style: TextStyle(
                    color: _isError ? tokens.danger : tokens.accentPrimary,
                    fontSize: 13,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const ValueKey<String>('add_episodes_local_btn'),
                onPressed: _pickAndAppendLocalFiles,
                icon: const Icon(Icons.folder_open_outlined, size: 18),
                label: const Text('本地文件（自动去重与自然排序）'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => setState(() {
                  _statusMessage = 'SMB 剧集目录追加将在 Stage 2 接入';
                  _isError = false;
                }),
                icon: const Icon(Icons.dns_outlined, size: 18),
                label: const Text('SMB（Stage 2）'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => setState(() {
                  _statusMessage = 'WebDAV 剧集目录追加将在 Stage 2 接入';
                  _isError = false;
                }),
                icon: const Icon(Icons.cloud_queue_outlined, size: 18),
                label: const Text('WebDAV（Stage 2）'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
