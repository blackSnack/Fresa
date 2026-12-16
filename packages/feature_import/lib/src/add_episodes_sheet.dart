import 'package:core_style/core_style.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'import_providers.dart';
import 'import_repository.dart';
import 'local_media_scanner.dart';
import 'natural_sort.dart';
import 'remote_browser_view.dart';

/// `+ 添加分集` modal offering deduplicated `本地文件`, `WebDAV`, and `SMB`
/// remote browsing append.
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
  VfsProtocol? _pickingProtocol;
  List<VfsConnectionConfig>? _remoteChoices;
  VfsConnectionConfig? _activeRemoteConn;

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

  Future<void> _openRemoteSelector(VfsProtocol protocol) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _pickingProtocol = protocol;
      _statusMessage = null;
      _isError = false;
    });
    final label = protocol == VfsProtocol.smb ? 'SMB' : 'WebDAV';
    try {
      final connRes = await ref
          .read(remoteConnectionRepositoryProvider)
          .listConnections(protocol: protocol);
      if (!mounted) return;
      connRes.fold(
        onErr: (err) => setState(() {
          _pickingProtocol = null;
          _statusMessage = err.message;
          _isError = true;
        }),
        onOk: (conns) {
          if (conns.isEmpty) {
            setState(() {
              _pickingProtocol = null;
              _statusMessage = '暂无已保存的 $label 连接，请先在「导入」页添加';
              _isError = true;
            });
          } else if (conns.length == 1) {
            setState(() => _activeRemoteConn = conns.first);
          } else {
            setState(() => _remoteChoices = conns);
          }
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _appendRemoteDrafts(List<SeriesEpisodeDraft> drafts) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final res = await ref.read(importRepositoryProvider).appendEpisodesToSeries(
            containerId: widget.containerId,
            candidates: drafts,
          );
      if (!mounted) return;
      res.fold(
        onOk: (result) {
          setState(() {
            _activeRemoteConn = null;
            _remoteChoices = null;
            _pickingProtocol = null;
            _statusMessage =
                '已新增 ${result.addedCount} 集，自动去重跳过 ${result.skippedDuplicateCount} 集';
            _isError = false;
          });
          widget.onCompleted?.call(result);
        },
        onErr: (err) => setState(() {
          _activeRemoteConn = null;
          _remoteChoices = null;
          _pickingProtocol = null;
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
    final activeConn = _activeRemoteConn;
    if (activeConn != null) {
      return Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680, maxHeight: 540),
          child: RemoteBrowserView(
            connection: activeConn,
            onBack: () => setState(() {
              _activeRemoteConn = null;
              _pickingProtocol = null;
            }),
            onEpisodesPicked: _appendRemoteDrafts,
          ),
        ),
      );
    }

    final choices = _remoteChoices;
    if (choices != null) {
      final label = _pickingProtocol == VfsProtocol.smb ? 'SMB' : 'WebDAV';
      return Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460, maxHeight: 420),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    OutlinedButton.icon(
                      onPressed: () => setState(() {
                        _remoteChoices = null;
                        _pickingProtocol = null;
                      }),
                      icon: const Icon(Icons.arrow_back, size: 16),
                      label: const Text('返回'),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '选择 $label 连接',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView.separated(
                    itemCount: choices.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final c = choices[idx];
                      return Card(
                        child: ListTile(
                          leading: Icon(
                            c.protocol == VfsProtocol.smb
                                ? Icons.dns_outlined
                                : Icons.cloud_queue_outlined,
                          ),
                          title: Text(c.name),
                          subtitle: Text(c.endpointUrl),
                          onTap: () => setState(() {
                            _remoteChoices = null;
                            _activeRemoteConn = c;
                          }),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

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
                key: const ValueKey<String>('add_episodes_webdav_btn'),
                onPressed:
                    _busy ? null : () => _openRemoteSelector(VfsProtocol.webdav),
                icon: const Icon(Icons.cloud_queue_outlined, size: 18),
                label: const Text('WebDAV（从已挂载源选择）'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey<String>('add_episodes_smb_btn'),
                onPressed:
                    _busy ? null : () => _openRemoteSelector(VfsProtocol.smb),
                icon: const Icon(Icons.dns_outlined, size: 18),
                label: const Text('SMB（从已挂载源选择）'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
