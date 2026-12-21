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
    this.onSwitchConnection,
    this.onSingleImported,
    this.onCreateSeries,
    this.onEpisodesPicked,
  });

  final VfsConnectionConfig connection;
  final VoidCallback onBack;
  final ValueChanged<VfsConnectionConfig>? onSwitchConnection;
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
  String? _busyEntryPath;
  bool _multiSelect = false;
  final Set<String> _selectedPaths = <String>{};
  String? _loadError;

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

  @override
  void didUpdateWidget(covariant RemoteBrowserView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connection.id != widget.connection.id) {
      _adapter = null;
      _currentDir = normalizeRemotePath(widget.connection.lastBrowseDir ?? '/');
      unawaited(_initAndLoad(_currentDir, persistLastDir: false));
    }
  }

  Future<VfsAdapter?> _ensureAdapter() async {
    if (_adapter != null) return _adapter;
    final repo = ref.read(remoteConnectionRepositoryProvider);
    final credsRes = await repo.loadCredentials(widget.connection.id);
    if (!mounted) return null;
    if (credsRes.isErr) {
      setState(() {
        _loading = false;
        _loadError = credsRes.errorOrNull!.message;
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
      _loadError = null;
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
        _loadError = err.message;
      }),
    );
  }

  List<VfsEntry> _mediaEntriesInDir() {
    return _entries
        .where(
          (e) =>
              !e.isDirectory &&
              LocalMediaScanner.classifyMediaType(e.name) != null,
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
      showEchoToast(context, '不支持作为独立音频/视频导入的文件类型', isError: true);
      return;
    }

    final adapter = await _ensureAdapter();
    if (adapter == null || !mounted) return;

    setState(() {
      _busyAction = true;
      _busyEntryPath = entry.path;
    });

    try {
      final sub = await _fetchSidecarBytes(adapter, entry);
      if (!mounted) return;
      final repo = ref.read(importRepositoryProvider);
      final sourceUri = entry.downloadUri?.toString() ??
          '${widget.connection.endpointUrl}${entry.path}';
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
          final subNote =
              sub.fileName != null ? '（已绑定 ${sub.fileName}）' : '';
          showEchoToast(context, '已导入「${entry.name}」$subNote');
          widget.onSingleImported?.call(mediaId);
        },
        onErr: (err) => showEchoToast(context, err.message, isError: true),
      );
    } finally {
      if (mounted) {
        setState(() {
          _busyAction = false;
          _busyEntryPath = null;
        });
      }
    }
  }

  Future<List<SeriesEpisodeDraft>> _buildDrafts(
    List<VfsEntry> mediaEntries,
  ) async {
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
      showEchoToast(context, '当前目录没有可导入的音视频文件', isError: true);
      return;
    }

    setState(() => _busyAction = true);
    try {
      final drafts = await _buildDrafts(mediaEntries);
      if (!mounted || drafts.isEmpty) return;
      final dirSegments =
          _currentDir.split('/').where((s) => s.isNotEmpty).toList();
      final folderName =
          dirSegments.isEmpty ? widget.connection.name : dirSegments.last;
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
    if (sizeBytes >= 1024 * 1024 * 1024) {
      return '${(sizeBytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
    }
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
    final siblingConns = ref
            .watch(remoteConnectionsProvider(widget.connection.protocol))
            .valueOrNull ??
        const <VfsConnectionConfig>[];
    final canSwitchConn =
        widget.onSwitchConnection != null && siblingConns.length > 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: 54,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: <Widget>[
                EchoNavButton.back(
                  key: const ValueKey<String>('remote_browser_back_btn'),
                  onPressed: widget.onBack,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (canSwitchConn)
                        DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            key: const ValueKey<String>(
                              'remote_browser_conn_switcher',
                            ),
                            value: siblingConns
                                    .any((c) => c.id == widget.connection.id)
                                ? widget.connection.id
                                : null,
                            isDense: true,
                            dropdownColor: tokens.bgSurface,
                            borderRadius: BorderRadius.circular(
                              tokens.controlRadius,
                            ),
                            style: TextStyle(
                              color: tokens.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                            items: <DropdownMenuItem<String>>[
                              for (final conn in siblingConns)
                                DropdownMenuItem<String>(
                                  value: conn.id,
                                  child: Text(
                                    conn.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (nextId) {
                              if (nextId == null ||
                                  nextId == widget.connection.id) {
                                return;
                              }
                              for (final c in siblingConns) {
                                if (c.id == nextId) {
                                  widget.onSwitchConnection?.call(c);
                                  break;
                                }
                              }
                            },
                          ),
                        )
                      else
                        Text(
                          widget.connection.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      Text(
                        '$_protocolLabel 远程浏览',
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
                EchoPillButton(
                  key: const ValueKey<String>('remote_browser_multiselect_btn'),
                  label: _multiSelect ? '取消多选' : '多选',
                  primary: _multiSelect,
                  compact: true,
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
        if (_busyAction && _busyEntryPath == null)
          LinearProgressIndicator(
            minHeight: 2,
            color: tokens.accentPrimary,
            backgroundColor: tokens.bgElevated,
          ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 660),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Unified single-row breadcrumb + refresh + folder series action
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.bgSurface,
                        borderRadius: BorderRadius.circular(
                          tokens.controlRadius,
                        ),
                        border: Border.fromBorderSide(tokens.subtleBorderSide),
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: <Widget>[
                                  _BreadcrumbChip(
                                    key: const ValueKey<String>(
                                      'remote_breadcrumb_root',
                                    ),
                                    label: '根目录',
                                    active: segments.isEmpty,
                                    onTap: () => unawaited(
                                      _initAndLoad('/', persistLastDir: true),
                                    ),
                                  ),
                                  for (var i = 0;
                                      i < segments.length;
                                      i++) ...<Widget>[
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 2,
                                      ),
                                      child: Icon(
                                        Icons.chevron_right_rounded,
                                        size: 14,
                                        color: tokens.textTertiary,
                                      ),
                                    ),
                                    _BreadcrumbChip(
                                      key: ValueKey<String>(
                                        'remote_breadcrumb_$i',
                                      ),
                                      label: segments[i],
                                      active: i == segments.length - 1,
                                      onTap: () {
                                        final target =
                                            '/${segments.take(i + 1).join('/')}';
                                        unawaited(
                                          _initAndLoad(
                                            target,
                                            persistLastDir: true,
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: '刷新目录',
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints.tightFor(
                              width: 30,
                              height: 30,
                            ),
                            padding: EdgeInsets.zero,
                            onPressed: _loading || _busyAction
                                ? null
                                : () => unawaited(
                                      _initAndLoad(
                                        _currentDir,
                                        persistLastDir: false,
                                      ),
                                    ),
                            icon: EchoV6Icon(
                              EchoV6IconKind.refresh,
                              size: 14,
                              color: tokens.textSecondary,
                            ),
                          ),
                          if (!_isPickMode) ...<Widget>[
                            const SizedBox(width: 4),
                            EchoPillButton(
                              key: const ValueKey<String>(
                                'remote_browser_import_folder_btn',
                              ),
                              label: '导入为剧集',
                              compact: true,
                              onTap: _busyAction || _loading
                                  ? null
                                  : _handleFolderSeriesImport,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: _loading
                          ? const Center(child: CircularProgressIndicator())
                          : _loadError != null
                              ? Center(
                                  child: ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 360),
                                    child: EchoSectionCard(
                                      padding: const EdgeInsets.all(20),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          Text(
                                            _loadError!,
                                            key: const ValueKey<String>(
                                              'remote_browser_status',
                                            ),
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: tokens.danger,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                          const SizedBox(height: 12),
                                          EchoPillButton(
                                            label: '重试',
                                            compact: true,
                                            icon: EchoV6IconKind.refresh,
                                            onTap: () => unawaited(
                                              _initAndLoad(
                                                _currentDir,
                                                persistLastDir: false,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                )
                              : _entries.isEmpty
                                  ? Center(
                                      child: Text(
                                        '当前目录为空',
                                        style: TextStyle(
                                          color: tokens.textSecondary,
                                          fontSize: 13,
                                        ),
                                      ),
                                    )
                                  : ListView.separated(
                                      padding:
                                          const EdgeInsets.only(bottom: 16),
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
                                        final isEntryBusy =
                                            _busyEntryPath == entry.path;

                                        final iconKind = entry.isDirectory
                                            ? EchoV6IconKind.folderStack
                                            : mediaType == 'video'
                                                ? EchoV6IconKind.film
                                                : mediaType == 'audio'
                                                    ? EchoV6IconKind.wave
                                                    : isSub
                                                        ? EchoV6IconKind
                                                            .subtitles
                                                        : EchoV6IconKind.info;
                                        final iconTint = entry.isDirectory
                                            ? tokens.accentPrimary
                                            : mediaType != null
                                                ? tokens.accentAcoustic
                                                : tokens.textSecondary;
                                        final iconBg = entry.isDirectory
                                            ? tokens.accentPrimarySoft
                                            : mediaType != null
                                                ? tokens.accentAcousticSoft
                                                : tokens.bgElevated;

                                        final detail = entry.isDirectory
                                            ? '文件夹'
                                            : mediaType != null
                                                ? (_findMatchingRemoteSubtitle(
                                                          entry,
                                                        ) !=
                                                        null
                                                    ? '含同名外挂字幕 · ${_sizeLabel(entry.sizeBytes)}'
                                                    : _sizeLabel(
                                                        entry.sizeBytes,
                                                      ))
                                                : (isSub
                                                    ? '字幕文件 · ${_sizeLabel(entry.sizeBytes)}'
                                                    : _sizeLabel(
                                                        entry.sizeBytes,
                                                      ));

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
                                                _selectedPaths
                                                    .remove(entry.path);
                                              } else {
                                                _selectedPaths.add(entry.path);
                                              }
                                            });
                                          } else if (mediaType != null) {
                                            await _importSingleRemoteFile(
                                              entry,
                                            );
                                          }
                                        }

                                        return Material(
                                          key: ValueKey<String>(
                                            'remote_entry_${entry.name}',
                                          ),
                                          color: selected
                                              ? tokens.accentPrimarySoft
                                              : tokens.bgSurface,
                                          clipBehavior: Clip.antiAlias,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              tokens.cardRadius,
                                            ),
                                            side: selected
                                                ? BorderSide(
                                                    color: tokens.accentPrimary,
                                                  )
                                                : tokens.subtleBorderSide,
                                          ),
                                          child: InkWell(
                                            onTap: activate,
                                            borderRadius: BorderRadius.circular(
                                              tokens.cardRadius,
                                            ),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 12,
                                                vertical: 11,
                                              ),
                                              child: Row(
                                                children: <Widget>[
                                                  if (canSelect)
                                                    Container(
                                                      width: 20,
                                                      height: 20,
                                                      margin:
                                                          const EdgeInsets.only(
                                                        right: 10,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: selected
                                                            ? tokens
                                                                .accentPrimary
                                                            : tokens.bgElevated,
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(6),
                                                        border: selected
                                                            ? null
                                                            : Border
                                                                .fromBorderSide(
                                                                tokens
                                                                    .subtleBorderSide,
                                                              ),
                                                      ),
                                                      child: selected
                                                          ? Center(
                                                              child: EchoV6Icon(
                                                                EchoV6IconKind
                                                                    .check,
                                                                size: 12,
                                                                color: tokens
                                                                    .onAccentPrimary,
                                                              ),
                                                            )
                                                          : null,
                                                    ),
                                                  Container(
                                                    width: 34,
                                                    height: 34,
                                                    decoration: BoxDecoration(
                                                      color: iconBg,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                        tokens.controlRadius,
                                                      ),
                                                    ),
                                                    child: Center(
                                                      child: EchoV6Icon(
                                                        iconKind,
                                                        size: 16,
                                                        color: iconTint,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 12),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: <Widget>[
                                                        Text(
                                                          entry.name,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            color: tokens
                                                                .textPrimary,
                                                            fontSize: 13.5,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          height: 2,
                                                        ),
                                                        Text(
                                                          detail,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            color: tokens
                                                                .textSecondary,
                                                            fontSize: 11.5,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  if (!entry.isDirectory &&
                                                      mediaType != null &&
                                                      !_multiSelect &&
                                                      !_isPickMode)
                                                    EchoPillButton(
                                                      label: isEntryBusy
                                                          ? '导入中'
                                                          : '+ 导入',
                                                      primary: true,
                                                      compact: true,
                                                      loading: isEntryBusy,
                                                      onTap: _busyAction
                                                          ? null
                                                          : () =>
                                                              _importSingleRemoteFile(
                                                                entry,
                                                              ),
                                                    )
                                                  else if (entry.isDirectory)
                                                    EchoV6Icon(
                                                      EchoV6IconKind.chev,
                                                      size: 14,
                                                      color:
                                                          tokens.textTertiary,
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
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: EchoPillButton(
                    key: ValueKey<String>(
                      _isPickMode
                          ? 'remote_browser_confirm_pick_btn'
                          : 'remote_browser_create_series_btn',
                    ),
                    label: _isPickMode
                        ? '添加选中 (${_selectedPaths.length})'
                        : '创建剧集 (${_selectedPaths.length})',
                    primary: true,
                    expand: true,
                    loading: _busyAction,
                    onTap: _busyAction
                        ? null
                        : () => _handleSelectedDrafts(_isPickMode),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _BreadcrumbChip extends StatelessWidget {
  const _BreadcrumbChip({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Material(
      color: active ? tokens.bgElevated : Colors.transparent,
      borderRadius: BorderRadius.circular(tokens.pillRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text(
            label,
            style: TextStyle(
              color: active ? tokens.textPrimary : tokens.textSecondary,
              fontSize: 12,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
