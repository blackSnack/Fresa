import 'dart:async';
import 'dart:typed_data';

import 'package:core_style/core_style.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'import_providers.dart';
import 'import_repository.dart';
import 'local_media_scanner.dart';
import 'natural_sort.dart';

/// L2 Unified Breadcrumb Remote File Browser (`last_browse_dir` memory,
/// single import with same-stem subtitle fetch, folder-as-series, and multi-select).
class RemoteBrowserView extends ConsumerStatefulWidget {
  const RemoteBrowserView({
    super.key,
    required this.connection,
    required this.onBack,
    this.onSingleImported,
    this.onCreateSeries,
    this.onEpisodesPicked,
  });

  final VfsConnectionConfig connection;
  final VoidCallback onBack;
  final ValueChanged<String>? onSingleImported;
  final void Function({
    required String suggestedTitle,
    required List<SeriesEpisodeDraft> episodes,
    required String browseDir,
  })? onCreateSeries;

  /// When non-null, puts the browser in episode-picking mode for `AddEpisodesSheet`.
  final ValueChanged<List<SeriesEpisodeDraft>>? onEpisodesPicked;

  @override
  ConsumerState<RemoteBrowserView> createState() => _RemoteBrowserViewState();
}

class _RemoteBrowserViewState extends ConsumerState<RemoteBrowserView> {
  late String _currentDir;
  List<VfsEntry> _entries = const <VfsEntry>[];
  VfsAdapter? _adapter;
  bool _loading = true;
  bool _busyAction = false;
  bool _multiSelect = false;
  final Set<String> _selectedPaths = <String>{};
  String? _statusMessage;
  bool _isError = false;

  bool get _isPickMode => widget.onEpisodesPicked != null;

  @override
  void initState() {
    super.initState();
    _currentDir = normalizeRemotePath(widget.connection.lastBrowseDir ?? '/');
    if (_isPickMode) {
      _multiSelect = true;
    }
    unawaited(_initAndLoad(_currentDir, persistLastDir: false));
  }

  Future<VfsAdapter?> _ensureAdapter() async {
    if (_adapter != null) return _adapter;
    final repo = ref.read(remoteConnectionRepositoryProvider);
    final credsRes = await repo.loadCredentials(widget.connection.id);
    if (!mounted) return null;
    if (credsRes.isErr) {
      setState(() {
        _loading = false;
        _statusMessage = credsRes.errorOrNull!.message;
        _isError = true;
      });
      return null;
    }
    _adapter = ref.read(vfsAdapterFactoryProvider)(
      widget.connection,
      credsRes.valueOrNull,
    );
    return _adapter;
  }

  Future<void> _initAndLoad(
    String dirPath, {
    required bool persistLastDir,
  }) async {
    final norm = normalizeRemotePath(dirPath);
    setState(() {
      _currentDir = norm;
      _loading = true;
      _statusMessage = null;
      _isError = false;
      _selectedPaths.clear();
    });

    if (persistLastDir) {
      await ref
          .read(remoteConnectionRepositoryProvider)
          .updateLastBrowseDir(widget.connection.id, norm);
    }

    final adapter = await _ensureAdapter();
    if (adapter == null || !mounted) return;

    final listRes = await adapter.listDirectory(norm);
    if (!mounted) return;
    listRes.fold(
      onOk: (items) => setState(() {
        _entries = items;
        _loading = false;
      }),
      onErr: (err) => setState(() {
        _entries = const <VfsEntry>[];
        _loading = false;
        _statusMessage = err.message;
        _isError = true;
      }),
    );
  }

  List<VfsEntry> _mediaEntriesInDir() {
    return _entries
        .where(
          (e) =>
              !e.isDirectory && LocalMediaScanner.classifyMediaType(e.name) != null,
        )
        .toList(growable: false);
  }

  VfsEntry? _findMatchingRemoteSubtitle(VfsEntry mediaEntry) {
    final mediaStem = _stemOf(mediaEntry.name).toLowerCase();
    for (final candidate in _entries) {
      if (candidate.isDirectory) continue;
      if (!LocalMediaScanner.isSubtitleFile(candidate.name)) continue;
      if (_stemOf(candidate.name).toLowerCase() == mediaStem) {
        return candidate;
      }
    }
    return null;
  }

  Future<({Uint8List? bytes, String? fileName})> _fetchSidecarBytes(
    VfsAdapter adapter,
    VfsEntry mediaEntry,
  ) async {
    final subEntry = _findMatchingRemoteSubtitle(mediaEntry);
    if (subEntry == null) return (bytes: null, fileName: null);
    final res = await adapter.readFileBytes(subEntry.path);
    return res.fold(
      onOk: (bytes) => (bytes: bytes, fileName: subEntry.name),
      onErr: (_) => (bytes: null, fileName: null),
    );
  }

  Future<void> _importSingleRemoteFile(VfsEntry entry) async {
    final mediaType = LocalMediaScanner.classifyMediaType(entry.name);
    if (mediaType == null) {
      setState(() {
        _statusMessage = '不支持作为独立音频/视频导入的文件类型';
        _isError = true;
      });
      return;
    }

    final adapter = await _ensureAdapter();
    if (adapter == null || !mounted) return;

    setState(() {
      _busyAction = true;
      _statusMessage = null;
    });

    try {
      final sub = await _fetchSidecarBytes(adapter, entry);
      if (!mounted) return;
      final repo = ref.read(importRepositoryProvider);
      final sourceUri =
          entry.downloadUri?.toString() ?? '${widget.connection.endpointUrl}${entry.path}';
      final res = await repo.importRemoteMedia(
        sourceScheme: widget.connection.protocol.dbValue,
        sourceUri: sourceUri,
        title: _stemOf(entry.name),
        mediaType: mediaType,
        sourceConnId: widget.connection.id,
        sidecarSubtitleBytes: sub.bytes,
        sidecarSubtitleFileName: sub.fileName,
      );
      if (!mounted) return;
      res.fold(
        onOk: (mediaId) {
          final subNote = sub.fileName != null ? '（已自动绑定字幕 ${sub.fileName}）' : '';
          setState(() {
            _statusMessage = '已导入「${entry.name}」$subNote';
            _isError = false;
          });
          widget.onSingleImported?.call(mediaId);
        },
        onErr: (err) => setState(() {
          _statusMessage = err.message;
          _isError = true;
        }),
      );
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<List<SeriesEpisodeDraft>> _buildDrafts(List<VfsEntry> mediaEntries) async {
    final adapter = await _ensureAdapter();
    if (adapter == null) return const <SeriesEpisodeDraft>[];

    final sorted = List<VfsEntry>.from(mediaEntries)
      ..sort((a, b) => NaturalSort.compare(a.name, b.name));

    final drafts = <SeriesEpisodeDraft>[];
    for (final ep in sorted) {
      final type = LocalMediaScanner.classifyMediaType(ep.name) ?? 'video';
      final sub = await _fetchSidecarBytes(adapter, ep);
      final uri = ep.downloadUri?.toString() ??
          '${widget.connection.endpointUrl}${ep.path}';
      drafts.add(
        SeriesEpisodeDraft(
          filePath: uri,
          title: _stemOf(ep.name),
          mediaType: type,
          sourceScheme: widget.connection.protocol.dbValue,
          sourceConnId: widget.connection.id,
          preloadedSubtitleBytes: sub.bytes,
          preloadedSubtitleFileName: sub.fileName,
        ),
      );
    }
    return drafts;
  }

  Future<void> _handleFolderSeriesImport() async {
    final mediaEntries = _mediaEntriesInDir();
    if (mediaEntries.isEmpty) {
      setState(() {
        _statusMessage = '当前目录没有可导入的音视频文件';
        _isError = true;
      });
      return;
    }

    setState(() => _busyAction = true);
    try {
      final drafts = await _buildDrafts(mediaEntries);
      if (!mounted || drafts.isEmpty) return;
      final dirSegments =
          _currentDir.split('/').where((s) => s.isNotEmpty).toList();
      final folderName = dirSegments.isEmpty ? widget.connection.name : dirSegments.last;
      final title = NaturalSort.inferSeriesTitle(
        drafts.map((e) => e.title).toList(growable: false),
        folderName: folderName,
      );
      widget.onCreateSeries?.call(
        suggestedTitle: title,
        episodes: drafts,
        browseDir: _currentDir,
      );
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _handleSelectedDrafts(bool isPick) async {
    final chosen = _entries
        .where((e) => !e.isDirectory && _selectedPaths.contains(e.path))
        .toList(growable: false);
    if (chosen.isEmpty) return;

    setState(() => _busyAction = true);
    try {
      final drafts = await _buildDrafts(chosen);
      if (!mounted || drafts.isEmpty) return;
      if (isPick) {
        widget.onEpisodesPicked?.call(drafts);
      } else {
        final dirSegments =
            _currentDir.split('/').where((s) => s.isNotEmpty).toList();
        final title = NaturalSort.inferSeriesTitle(
          drafts.map((e) => e.title).toList(growable: false),
          folderName: dirSegments.isNotEmpty ? dirSegments.last : null,
        );
        widget.onCreateSeries?.call(
          suggestedTitle: title,
          episodes: drafts,
          browseDir: _currentDir,
        );
      }
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  static String _stemOf(String fileName) {
    final dot = fileName.lastIndexOf('.');
    return dot > 0 ? fileName.substring(0, dot) : fileName;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final segments = _currentDir == '/'
        ? const <String>[]
        : _currentDir.substring(1).split('/');

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  OutlinedButton.icon(
                    key: const ValueKey<String>('remote_browser_back_btn'),
                    onPressed: widget.onBack,
                    icon: const Icon(Icons.arrow_back, size: 16),
                    label: const Text('返回'),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      widget.connection.name,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _isPickMode
                    ? <Widget>[
                        FilledButton.icon(
                          key: const ValueKey<String>(
                            'remote_browser_confirm_pick_btn',
                          ),
                          onPressed: _busyAction || _selectedPaths.isEmpty
                              ? null
                              : () => _handleSelectedDrafts(true),
                          icon: const Icon(Icons.check, size: 16),
                          label: Text('确认添加 (${_selectedPaths.length})'),
                        ),
                      ]
                    : <Widget>[
                        OutlinedButton.icon(
                          key: const ValueKey<String>(
                            'remote_browser_import_folder_btn',
                          ),
                          onPressed: _busyAction || _loading
                              ? null
                              : _handleFolderSeriesImport,
                          icon: const Icon(Icons.playlist_add_outlined, size: 16),
                          label: const Text('整目录导入剧集'),
                        ),
                        OutlinedButton(
                          key: const ValueKey<String>(
                            'remote_browser_multiselect_btn',
                          ),
                          onPressed: _busyAction
                              ? null
                              : () => setState(() {
                                    _multiSelect = !_multiSelect;
                                    _selectedPaths.clear();
                                  }),
                          child: Text(_multiSelect ? '取消多选' : '多选建剧集'),
                        ),
                        if (_multiSelect && _selectedPaths.isNotEmpty)
                          FilledButton(
                            key: const ValueKey<String>(
                              'remote_browser_create_series_btn',
                            ),
                            onPressed: _busyAction
                                ? null
                                : () => _handleSelectedDrafts(false),
                            child: Text('创建剧集 (${_selectedPaths.length})'),
                          ),
                      ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Breadcrumb path navigation
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                ActionChip(
                  key: const ValueKey<String>('remote_breadcrumb_root'),
                  label: const Text('根目录'),
                  onPressed: () =>
                      _initAndLoad('/', persistLastDir: true),
                ),
                for (var i = 0; i < segments.length; i++) ...<Widget>[
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(Icons.chevron_right, size: 16),
                  ),
                  ActionChip(
                    key: ValueKey<String>('remote_breadcrumb_$i'),
                    label: Text(segments[i]),
                    onPressed: () {
                      final target = '/${segments.take(i + 1).join('/')}';
                      unawaited(_initAndLoad(target, persistLastDir: true));
                    },
                  ),
                ],
              ],
            ),
          ),
          if (_statusMessage != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _statusMessage!,
              key: const ValueKey<String>('remote_browser_status'),
              style: TextStyle(
                color: _isError ? tokens.danger : tokens.accentPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _entries.isEmpty
                    ? Center(
                        child: Text(
                          '当前目录为空',
                          style: TextStyle(color: tokens.textSecondary),
                        ),
                      )
                    : ListView.separated(
                        itemCount: _entries.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (_, idx) {
                          final entry = _entries[idx];
                          final mediaType = LocalMediaScanner.classifyMediaType(
                            entry.name,
                          );
                          final isSub = LocalMediaScanner.isSubtitleFile(entry.name);

                          if (entry.isDirectory) {
                            return Card(
                              child: ListTile(
                                key: ValueKey<String>('remote_entry_${entry.name}'),
                                leading: Icon(
                                  Icons.folder_outlined,
                                  color: tokens.accentPrimary,
                                ),
                                title: Text(entry.name),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => _initAndLoad(
                                  entry.path,
                                  persistLastDir: true,
                                ),
                              ),
                            );
                          }

                          final canCheck = _multiSelect && mediaType != null;
                          final selected = _selectedPaths.contains(entry.path);
                          return Card(
                            child: ListTile(
                              key: ValueKey<String>('remote_entry_${entry.name}'),
                              leading: canCheck
                                  ? Checkbox(
                                      value: selected,
                                      onChanged: (_) => setState(() {
                                        if (selected) {
                                          _selectedPaths.remove(entry.path);
                                        } else {
                                          _selectedPaths.add(entry.path);
                                        }
                                      }),
                                    )
                                  : Icon(
                                      mediaType == 'video'
                                          ? Icons.movie_outlined
                                          : (mediaType == 'audio'
                                              ? Icons.audiotrack_outlined
                                              : Icons.subtitles_outlined),
                                      color: mediaType != null
                                          ? tokens.accentPrimary
                                          : tokens.textSecondary,
                                    ),
                              title: Text(entry.name),
                              subtitle: Text(
                                mediaType != null
                                    ? (_findMatchingRemoteSubtitle(entry) != null
                                        ? '音视频 · 含同名外挂字幕'
                                        : (entry.sizeBytes != null
                                            ? '${(entry.sizeBytes! / 1024).toStringAsFixed(0)} KB'
                                            : '远程媒体文件'))
                                    : (isSub ? '外挂字幕文件（导入媒体时自动匹配）' : '其他文件'),
                                style: TextStyle(
                                  color: tokens.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                              trailing: (!canCheck && mediaType != null && !_isPickMode)
                                  ? const Icon(Icons.download_outlined, size: 18)
                                  : null,
                              onTap: _busyAction || mediaType == null
                                  ? null
                                  : () {
                                      if (canCheck) {
                                        setState(() {
                                          if (selected) {
                                            _selectedPaths.remove(entry.path);
                                          } else {
                                            _selectedPaths.add(entry.path);
                                          }
                                        });
                                      } else {
                                        unawaited(_importSingleRemoteFile(entry));
                                      }
                                    },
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
