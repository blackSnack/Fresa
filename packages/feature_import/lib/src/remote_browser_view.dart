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

  String get _protocolLabel => switch (widget.connection.protocol) {
        VfsProtocol.smb => 'SMB',
        VfsProtocol.webdav => 'WebDAV',
        VfsProtocol.rss => 'RSS 播客',
      };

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
    VfsEntry? best;
    var bestScore = 0;
    for (final candidate in _entries) {
      if (candidate.isDirectory) continue;
      final score = LocalMediaScanner.subtitleMatchPriority(
        mediaEntry.name,
        candidate.name,
      );
      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }
    return best;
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
          drafts.map((d) => d.title).toList(growable: false),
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

  static String _sizeLabel(int? sizeBytes) {
    if (sizeBytes == null) return '远程文件';
    if (sizeBytes >= 1024 * 1024) {
      return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(sizeBytes / 1024).toStringAsFixed(0)} KB';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final segments = _currentDir == '/'
        ? const <String>[]
        : _currentDir.substring(1).split('/');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: 52,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: <Widget>[
                _BrowserCircleButton(
                  key: const ValueKey<String>('remote_browser_back_btn'),
                  icon: EchoV6IconKind.back,
                  onTap: widget.onBack,
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      '$_protocolLabel 远程浏览',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                _BrowserPillButton(
                  key: const ValueKey<String>('remote_browser_multiselect_btn'),
                  label: _multiSelect ? '取消' : '多选',
                  primary: true,
                  onTap: _busyAction
                      ? null
                      : () => setState(() {
                            _multiSelect = !_multiSelect;
                            _selectedPaths.clear();
                          }),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          TextButton(
                            key: const ValueKey<String>('remote_breadcrumb_root'),
                            onPressed: () =>
                                _initAndLoad('/', persistLastDir: true),
                            child: Text(
                              '根目录',
                              style: TextStyle(
                                color: segments.isEmpty
                                    ? tokens.textPrimary
                                    : tokens.textSecondary,
                                fontSize: 12,
                                fontWeight: segments.isEmpty
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                          for (var i = 0; i < segments.length; i++) ...<Widget>[
                            Text(
                              '/',
                              style: TextStyle(color: tokens.textTertiary),
                            ),
                            TextButton(
                              key: ValueKey<String>('remote_breadcrumb_$i'),
                              onPressed: () {
                                final target =
                                    '/${segments.take(i + 1).join('/')}';
                                unawaited(
                                  _initAndLoad(
                                    target,
                                    persistLastDir: true,
                                  ),
                                );
                              },
                              child: Text(
                                segments[i],
                                style: TextStyle(
                                  color: i == segments.length - 1
                                      ? tokens.textPrimary
                                      : tokens.textSecondary,
                                  fontSize: 12,
                                  fontWeight: i == segments.length - 1
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (!_isPickMode) ...<Widget>[
                      Align(
                        alignment: Alignment.centerRight,
                        child: _BrowserPillButton(
                          key: const ValueKey<String>(
                            'remote_browser_import_folder_btn',
                          ),
                          label: '导入为剧集',
                          primary: false,
                          onTap: _busyAction || _loading
                              ? null
                              : _handleFolderSeriesImport,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (_statusMessage != null) ...<Widget>[
                      Container(
                        key: const ValueKey<String>('remote_browser_status'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: _isError
                              ? tokens.dangerSoft
                              : tokens.accentPrimarySoft,
                          borderRadius: BorderRadius.circular(
                            tokens.controlRadius,
                          ),
                        ),
                        child: Text(
                          _statusMessage!,
                          style: TextStyle(
                            color: _isError
                                ? tokens.danger
                                : tokens.textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Expanded(
                      child: _loading
                          ? const Center(child: CircularProgressIndicator())
                          : _entries.isEmpty
                              ? Center(
                                  child: Text(
                                    '当前目录为空',
                                    style: TextStyle(
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                )
                              : ListView.separated(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  itemCount: _entries.length,
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(height: 8),
                                  itemBuilder: (_, idx) {
                                    final entry = _entries[idx];
                                    final mediaType =
                                        LocalMediaScanner.classifyMediaType(
                                      entry.name,
                                    );
                                    final isSub =
                                        LocalMediaScanner.isSubtitleFile(
                                      entry.name,
                                    );
                                    final canSelect = _multiSelect &&
                                        !entry.isDirectory &&
                                        mediaType != null;
                                    final selected =
                                        _selectedPaths.contains(entry.path);
                                    final badge = entry.isDirectory
                                        ? 'DIR'
                                        : mediaType == 'video'
                                            ? 'VIDEO'
                                            : mediaType == 'audio'
                                                ? 'AUDIO'
                                                : 'FILE';
                                    final detail = entry.isDirectory
                                        ? '目录'
                                        : mediaType != null
                                            ? (_findMatchingRemoteSubtitle(
                                                      entry,
                                                    ) !=
                                                    null
                                                ? '含同名外挂字幕'
                                                : _sizeLabel(entry.sizeBytes))
                                            : (isSub
                                                ? '外挂字幕文件'
                                                : _sizeLabel(entry.sizeBytes));

                                    Future<void> activate() async {
                                      if (_busyAction) return;
                                      if (entry.isDirectory) {
                                        await _initAndLoad(
                                          entry.path,
                                          persistLastDir: true,
                                        );
                                      } else if (canSelect) {
                                        setState(() {
                                          if (selected) {
                                            _selectedPaths.remove(entry.path);
                                          } else {
                                            _selectedPaths.add(entry.path);
                                          }
                                        });
                                      } else if (mediaType != null) {
                                        await _importSingleRemoteFile(entry);
                                      }
                                    }

                                    return Container(
                                      key: ValueKey<String>(
                                        'remote_entry_${entry.name}',
                                      ),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? tokens.accentPrimarySoft
                                            : tokens.bgSurface,
                                        borderRadius: BorderRadius.circular(
                                          tokens.cardRadius,
                                        ),
                                        border: Border.fromBorderSide(
                                          tokens.subtleBorderSide,
                                        ),
                                      ),
                                      child: InkWell(
                                        onTap: activate,
                                        borderRadius: BorderRadius.circular(
                                          tokens.cardRadius,
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.all(12),
                                          child: Row(
                                            children: <Widget>[
                                              if (canSelect)
                                                Container(
                                                  width: 20,
                                                  height: 20,
                                                  margin: const EdgeInsets.only(
                                                    right: 10,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: selected
                                                        ? tokens.accentPrimary
                                                        : tokens.bgElevated,
                                                    borderRadius:
                                                        BorderRadius.circular(6),
                                                    border: Border.fromBorderSide(
                                                      tokens.subtleBorderSide,
                                                    ),
                                                  ),
                                                  child: selected
                                                      ? Center(
                                                          child: EchoV6Icon(
                                                            EchoV6IconKind.check,
                                                            size: 13,
                                                            color: tokens
                                                                .onAccentPrimary,
                                                          ),
                                                        )
                                                      : null,
                                                ),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 4,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: tokens.bgElevated,
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  badge,
                                                  style: TextStyle(
                                                    color:
                                                        tokens.textSecondary,
                                                    fontFamily:
                                                        tokens.monoFontFamily,
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: <Widget>[
                                                    Text(
                                                      entry.name,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        color:
                                                            tokens.textPrimary,
                                                        fontSize: 13,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 3),
                                                    Text(
                                                      detail,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        color:
                                                            tokens.textSecondary,
                                                        fontSize: 11,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              if (!entry.isDirectory &&
                                                  mediaType != null &&
                                                  !_multiSelect &&
                                                  !_isPickMode)
                                                _BrowserPillButton(
                                                  label: '+ 导入',
                                                  primary: true,
                                                  onTap: () =>
                                                      _importSingleRemoteFile(
                                                    entry,
                                                  ),
                                                )
                                              else if (entry.isDirectory)
                                                EchoV6Icon(
                                                  EchoV6IconKind.chev,
                                                  size: 14,
                                                  color: tokens.textTertiary,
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
              ),
            ),
          ),
        ),
        if (_multiSelect && _selectedPaths.isNotEmpty)
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                border: Border(top: tokens.subtleBorderSide),
                boxShadow: tokens.cardShadows,
              ),
              child: Center(
                child: _BrowserPillButton(
                  key: ValueKey<String>(
                    _isPickMode
                        ? 'remote_browser_confirm_pick_btn'
                        : 'remote_browser_create_series_btn',
                  ),
                  label: '创建剧集 (${_selectedPaths.length})',
                  primary: true,
                  onTap: _busyAction
                      ? null
                      : () => _handleSelectedDrafts(_isPickMode),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _BrowserCircleButton extends StatelessWidget {
  const _BrowserCircleButton({
    super.key,
    required this.icon,
    required this.onTap,
  });

  final EchoV6IconKind icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Material(
      color: tokens.bgElevated,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox.square(
          dimension: 32,
          child: Center(
            child: EchoV6Icon(icon, size: 16, color: tokens.textPrimary),
          ),
        ),
      ),
    );
  }
}

class _BrowserPillButton extends StatelessWidget {
  const _BrowserPillButton({
    super.key,
    required this.label,
    required this.onTap,
    required this.primary,
  });

  final String label;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Material(
      color: primary ? tokens.accentPrimary : tokens.bgElevated,
      borderRadius: BorderRadius.circular(tokens.pillRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(tokens.pillRadius),
            border: primary
                ? null
                : Border.fromBorderSide(tokens.subtleBorderSide),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: primary ? tokens.onAccentPrimary : tokens.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
