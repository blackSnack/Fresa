import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'import_providers.dart';
import 'import_repository.dart';
import 'local_media_scanner.dart';
import 'natural_sort.dart';
import 'new_series_confirm_view.dart';
import 'remote_browser_view.dart';
import 'remote_connections_view.dart';
import 'rss_podcast_import_view.dart';
import 'stream_url_import_dialog.dart';

/// Import Center (`导入`) featuring the frozen 7-card structure with ZERO
/// language badges and strict `SMB` naming (never `"NAS"`).
class ImportCenterView extends ConsumerStatefulWidget {
  const ImportCenterView({
    super.key,
    this.onOpenSeriesImport,
    this.onDropFilePaths,
  });

  final VoidCallback? onOpenSeriesImport;
  final ValueChanged<List<String>>? onDropFilePaths;

  @override
  ConsumerState<ImportCenterView> createState() => _ImportCenterViewState();
}

class _ImportCenterViewState extends ConsumerState<ImportCenterView> {
  String? _statusMessage;
  bool _isError = false;
  bool _busy = false;
  List<ImportTrackMatchPreview> _lastMatchPreviews =
      const <ImportTrackMatchPreview>[];

  String? _pendingSeriesTitle;
  String? _pendingSeriesDir;
  List<SeriesEpisodeDraft>? _pendingSeriesEpisodes;

  VfsProtocol? _activeRemoteManagerProtocol;
  VfsConnectionConfig? _browsingConnection;
  bool _showingRssView = false;

  void _showStatus(String msg, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _statusMessage = msg;
      _isError = isError;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.clearSnackBars();
    messenger?.showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _handleDesktopOrDirectPick({
    required String mediaType,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final picker = ref.read(localMediaPickerProvider);
      final picked = await picker(
        mediaType: mediaType,
        allowMultiple: true,
      );
      if (picked == null || picked.filePaths.isEmpty || !mounted) return;
      await _ingestPickedFiles(picked, fallbackMediaType: mediaType);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleVideoTap(bool isMobile) async {
    if (!isMobile) {
      await _handleDesktopOrDirectPick(mediaType: 'video');
      return;
    }

    final choice = await showEchoModal<String>(
      context: context,
      maxWidth: 420,
      contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      builder: (sheetCtx) {
        final tokens = EchoStyleTokens.of(sheetCtx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            EchoModalHeader(
              title: '导入视频',
              centered: false,
              onClose: () => Navigator.of(sheetCtx).pop(),
            ),
            const SizedBox(height: 6),
            ListTile(
              key: const ValueKey<String>('mobile_pick_files_tile'),
              leading: EchoV6Icon(
                EchoV6IconKind.folderStack,
                size: 18,
                color: tokens.textSecondary,
              ),
              title: const Text('从「文件」选择'),
              subtitle: const Text('支持同时多选视频与同名外挂字幕文件'),
              onTap: () => Navigator.of(sheetCtx).pop('files'),
            ),
            ListTile(
              key: const ValueKey<String>('mobile_pick_gallery_tile'),
              leading: EchoV6Icon(
                EchoV6IconKind.film,
                size: 18,
                color: tokens.textSecondary,
              ),
              title: const Text('从「相册」选择'),
              subtitle: const Text('从系统媒体相册选取视频'),
              onTap: () => Navigator.of(sheetCtx).pop('gallery'),
            ),
          ],
        );
      },
    );
    if (!mounted || choice == null) return;
    if (choice == 'files') {
      await _handleDesktopOrDirectPick(mediaType: 'video');
    } else if (choice == 'gallery') {
      final galleryPicker = ref.read(localGalleryPickerProvider);
      final picked = await galleryPicker();
      if (picked == null || picked.filePaths.isEmpty || !mounted) return;
      await _ingestPickedFiles(picked, fallbackMediaType: 'video');
    }
  }

  Future<void> _handleSeriesTap() async {
    if (widget.onOpenSeriesImport != null) {
      widget.onOpenSeriesImport!();
      return;
    }

    final choice = await showEchoModal<String>(
      context: context,
      maxWidth: 420,
      contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      builder: (ctx) {
        final tokens = EchoStyleTokens.of(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            EchoModalHeader(
              title: '导入剧集',
              centered: false,
              onClose: () => Navigator.of(ctx).pop(),
            ),
            const SizedBox(height: 6),
            ListTile(
              key: const ValueKey<String>('series_pick_folder_tile'),
              leading: EchoV6Icon(
                EchoV6IconKind.folderStack,
                size: 18,
                color: tokens.textSecondary,
              ),
              title: const Text('选择文件夹'),
              subtitle: const Text('仅扫描当前文件夹内音视频，自动按数字自然排序'),
              onTap: () => Navigator.of(ctx).pop('folder'),
            ),
            ListTile(
              key: const ValueKey<String>('series_pick_files_tile'),
              leading: EchoV6Icon(
                EchoV6IconKind.library,
                size: 18,
                color: tokens.textSecondary,
              ),
              title: const Text('多选文件'),
              subtitle: const Text('直接勾选多集媒体文件与外挂字幕创建或追加剧集'),
              onTap: () => Navigator.of(ctx).pop('files'),
            ),
          ],
        );
      },
    );
    if (!mounted || choice == null) return;

    if (choice == 'folder') {
      final folderPicker = ref.read(localFolderPickerProvider);
      final dirPath = await folderPicker();
      if (dirPath == null || dirPath.isEmpty || !mounted) return;
      final scanned = LocalMediaScanner.scanDirectoryNonRecursive(dirPath);
      if (scanned.isEmpty) {
        _showStatus('该文件夹当前层级未发现受支持的视频或音频文件', isError: true);
        return;
      }
      final drafts = scanned
          .map(SeriesEpisodeDraft.fromScanned)
          .toList()
        ..sort((a, b) => NaturalSort.compare(a.title, b.title));
      setState(() {
        _pendingSeriesTitle = NaturalSort.inferSeriesTitle(
          drafts.map((d) => d.title).toList(growable: false),
          folderName: p.basename(dirPath),
        );
        _pendingSeriesDir = dirPath;
        _pendingSeriesEpisodes = drafts;
      });
      return;
    }

    final mediaPicker = ref.read(localMediaPickerProvider);
    final picked = await mediaPicker(mediaType: 'video', allowMultiple: true);
    if (picked == null || picked.filePaths.isEmpty || !mounted) return;
    final subPaths = picked.filePaths
        .where(LocalMediaScanner.isSubtitleFile)
        .toList(growable: false);
    final drafts = <SeriesEpisodeDraft>[];
    String? browseDir;
    for (final filePath in picked.filePaths) {
      if (LocalMediaScanner.isSubtitleFile(filePath)) continue;
      final type = LocalMediaScanner.classifyMediaType(filePath) ?? 'video';
      browseDir ??= p.dirname(filePath);
      drafts.add(
        SeriesEpisodeDraft(
          filePath: filePath,
          title: p.basenameWithoutExtension(filePath),
          mediaType: type,
          sidecarSubtitlePath: LocalMediaScanner.findMatchingSidecarSubtitle(
            filePath,
            companionSubtitlePaths: subPaths,
          ),
        ),
      );
    }
    if (drafts.isEmpty) {
      _showStatus('未选择有效的分集媒体文件', isError: true);
      return;
    }
    drafts.sort((a, b) => NaturalSort.compare(a.title, b.title));
    setState(() {
      _pendingSeriesTitle = NaturalSort.inferSeriesTitle(
        drafts.map((d) => d.title).toList(growable: false),
      );
      _pendingSeriesDir = browseDir;
      _pendingSeriesEpisodes = drafts;
    });
  }

  Future<void> _openStreamUrlDialog() async {
    final importedId = await showDialog<String>(
      context: context,
      builder: (_) => const StreamUrlImportDialog(),
    );
    if (!mounted || importedId == null) return;
    _showStatus('已成功校验并导入在线流媒体链接');
  }

  Future<void> _ingestPickedFiles(
    PickedLocalFiles picked, {
    String? fallbackMediaType,
  }) async {
    final port = ref.read(importDataPortProvider);
    final activeLangCode = ref.read(importActiveLanguageCodeProvider);
    final res = await port.importPickedFiles(
      picked,
      fallbackMediaType: fallbackMediaType,
      targetLanguageCode: activeLangCode,
    );
    if (!mounted) return;
    res.fold(
      onOk: (summary) {
        setState(() => _lastMatchPreviews = summary.matchPreviews);
        if (summary.importedMediaIds.isNotEmpty) {
          final subNote = summary.autoBoundSubtitleCount > 0
              ? '，并自动匹配绑定 ${summary.autoBoundSubtitleCount} 条同名外挂字幕'
              : '';
          final dupNote = summary.duplicatePaths.isNotEmpty
              ? '（跳过 ${summary.duplicatePaths.length} 个已存在条目）'
              : '';
          _showStatus(
            '已成功导入 ${summary.importedMediaIds.length} 个媒体$subNote$dupNote',
          );
        } else if (summary.duplicatePaths.isNotEmpty) {
          _showStatus('资料库中已存在相同路径媒体', isError: true);
        } else {
          _showStatus('未识别到受支持的媒体文件格式', isError: true);
        }
      },
      onErr: (err) => _showStatus(err.message, isError: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pendingEpisodes = _pendingSeriesEpisodes;
    if (pendingEpisodes != null) {
      return NewSeriesConfirmView(
        initialTitle: _pendingSeriesTitle ?? '新建虚拟剧集',
        initialEpisodes: pendingEpisodes,
        browseDirectory: _pendingSeriesDir,
        onCancel: () => setState(() {
          _pendingSeriesEpisodes = null;
          _pendingSeriesTitle = null;
          _pendingSeriesDir = null;
        }),
        onCreated: (_) {
          final count = pendingEpisodes.length;
          final title = _pendingSeriesTitle ?? '虚拟剧集';
          setState(() {
            _pendingSeriesEpisodes = null;
            _pendingSeriesTitle = null;
            _pendingSeriesDir = null;
            _browsingConnection = null;
            _activeRemoteManagerProtocol = null;
          });
          _showStatus('已创建剧集「$title」（共 $count 集）');
        },
        onAppended: (_, title, result) {
          setState(() {
            _pendingSeriesEpisodes = null;
            _pendingSeriesTitle = null;
            _pendingSeriesDir = null;
            _browsingConnection = null;
            _activeRemoteManagerProtocol = null;
          });
          _showStatus(
            '已向「$title」新增 ${result.addedCount} 集，去重跳过 ${result.skippedDuplicateCount} 集',
          );
        },
      );
    }

    if (_showingRssView) {
      return RssPodcastImportView(
        onBack: () => setState(() => _showingRssView = false),
        onSubscribed: (_) {
          setState(() => _showingRssView = false);
          _showStatus('已成功订阅播客至资料库');
        },
        onImportedSingles: (ids) {
          setState(() => _showingRssView = false);
          _showStatus('已导入 ${ids.length} 个播客单集');
        },
      );
    }

    final browsingConn = _browsingConnection;
    if (browsingConn != null) {
      return RemoteBrowserView(
        connection: browsingConn,
        onBack: () => setState(() => _browsingConnection = null),
        onSwitchConnection: (nextConn) async {
          final fresh = (await ref
                      .read(remoteConnectionRepositoryProvider)
                      .getConnection(nextConn.id))
                  .valueOrNull ??
              nextConn;
          if (!mounted) return;
          setState(() => _browsingConnection = fresh);
        },
        onSingleImported: (_) => _showStatus('已从远程目录导入媒体至资料库'),
        onCreateSeries: ({
          required suggestedTitle,
          required episodes,
          required browseDir,
        }) {
          setState(() {
            _pendingSeriesTitle = suggestedTitle;
            _pendingSeriesEpisodes = episodes;
            _pendingSeriesDir = null;
          });
        },
      );
    }

    final managerProtocol = _activeRemoteManagerProtocol;
    if (managerProtocol != null) {
      return RemoteConnectionsView(
        protocol: managerProtocol,
        onBack: () => setState(() => _activeRemoteManagerProtocol = null),
        onSelectConnection: (conn) async {
          final fresh = (await ref
                      .read(remoteConnectionRepositoryProvider)
                      .getConnection(conn.id))
                  .valueOrNull ??
              conn;
          if (!mounted) return;
          setState(() => _browsingConnection = fresh);
        },
      );
    }

    final tokens = EchoStyleTokens.of(context);
    final activeLangName = ref.watch(importActiveLanguageNameProvider);
    final isPhoneDevice =
        EchoDeviceClassScope.of(context).formFactor == DeviceFormFactor.phone;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final localColumns = width > 1024 ? 3 : (width >= 600 ? 3 : 2);
        final remoteColumns = width > 1024 ? 4 : (width >= 600 ? 2 : 2);
        final smbCount = ref
                .watch(remoteConnectionsProvider(VfsProtocol.smb))
                .valueOrNull
                ?.length ??
            0;
        final webdavCount = ref
                .watch(remoteConnectionsProvider(VfsProtocol.webdav))
                .valueOrNull
                ?.length ??
            0;

        SliverGridDelegate grid(int columns) {
          return SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            mainAxisExtent: 128,
          );
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text(
                        '导入',
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Container(
                          key: const ValueKey<String>(
                            'import_target_library_badge',
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.bgElevated,
                            borderRadius:
                                BorderRadius.circular(tokens.pillRadius),
                            border: Border.fromBorderSide(
                              tokens.subtleBorderSide,
                            ),
                          ),
                          child: Text(
                            '导入到：$activeLangName学习语库',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: tokens.textSecondary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '来源配置全局共享，导入内容仅加入当前学习语库',
                    key: const ValueKey<String>('import_target_library_hint'),
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  if (_statusMessage != null) ...<Widget>[
                    const SizedBox(height: 12),
                    Container(
                      key: const ValueKey<String>('import_status_banner'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: tokens.bgSurface,
                        borderRadius:
                            BorderRadius.circular(tokens.cardRadius),
                        border: Border.fromBorderSide(
                          _isError
                              ? BorderSide(color: tokens.danger)
                              : tokens.subtleBorderSide,
                        ),
                      ),
                      child: Text(
                        _statusMessage!,
                        style: TextStyle(
                          color: _isError ? tokens.danger : tokens.textPrimary,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                  if (_lastMatchPreviews.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    Container(
                      key: const ValueKey<String>('import_match_preview_card'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: tokens.bgSurface,
                        borderRadius:
                            BorderRadius.circular(tokens.cardRadius),
                        border: Border.fromBorderSide(tokens.subtleBorderSide),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Text(
                            '自动匹配结果',
                            style: TextStyle(
                              color: tokens.textPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          for (final preview in _lastMatchPreviews) ...<Widget>[
                            Text(
                              preview.mediaTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: tokens.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '音轨：${preview.selectedAudioLabel}',
                              style: TextStyle(
                                color: tokens.textSecondary,
                                fontSize: 11.5,
                              ),
                            ),
                            Text(
                              preview.primarySubtitleMatched &&
                                      preview.primarySubtitleLabel != null
                                  ? '主字幕：${preview.primarySubtitleLabel}（${preview.primarySubtitleLanguageCode ?? '已匹配'}）'
                                  : (preview.primarySubtitleLabel != null
                                      ? '外挂字幕：${preview.primarySubtitleLabel}（语种未匹配，稍后可在字幕管理确认）'
                                      : '主字幕：未匹配（稍后可添加）'),
                              style: TextStyle(
                                color: preview.primarySubtitleMatched
                                    ? tokens.accentAcoustic
                                    : tokens.textSecondary,
                                fontSize: 11.5,
                              ),
                            ),
                            const SizedBox(height: 6),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  Text(
                    '本地导入',
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  GridView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: grid(localColumns),
                    children: <Widget>[
                      _ImportActionCard(
                        key: const ValueKey<String>('import_video_card'),
                        kind: EchoImportTileKind.video,
                        title: '导入视频',
                        onTap: () => _handleVideoTap(isPhoneDevice),
                      ),
                      _ImportActionCard(
                        key: const ValueKey<String>('import_audio_card'),
                        kind: EchoImportTileKind.audio,
                        title: '导入音频',
                        onTap: () =>
                            _handleDesktopOrDirectPick(mediaType: 'audio'),
                      ),
                      _ImportActionCard(
                        key: const ValueKey<String>('import_series_card'),
                        kind: EchoImportTileKind.series,
                        title: '导入剧集',
                        onTap: _handleSeriesTap,
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Text(
                    '远程与流式',
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  GridView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: grid(remoteColumns),
                    children: <Widget>[
                      _ImportActionCard(
                        key: const ValueKey<String>('import_smb_card'),
                        kind: EchoImportTileKind.smb,
                        title: 'SMB',
                        connectionCount: smbCount,
                        connectionCountKey: const ValueKey<String>(
                          'import_smb_conn_count',
                        ),
                        onTap: () => setState(
                          () => _activeRemoteManagerProtocol = VfsProtocol.smb,
                        ),
                      ),
                      _ImportActionCard(
                        key: const ValueKey<String>('import_webdav_card'),
                        kind: EchoImportTileKind.webdav,
                        title: 'WebDAV',
                        connectionCount: webdavCount,
                        connectionCountKey: const ValueKey<String>(
                          'import_webdav_conn_count',
                        ),
                        onTap: () => setState(
                          () =>
                              _activeRemoteManagerProtocol = VfsProtocol.webdav,
                        ),
                      ),
                      _ImportActionCard(
                        key: const ValueKey<String>('import_rss_card'),
                        kind: EchoImportTileKind.rss,
                        title: 'RSS 播客',
                        onTap: () => setState(() => _showingRssView = true),
                      ),
                      _ImportActionCard(
                        key: const ValueKey<String>('import_url_card'),
                        kind: EchoImportTileKind.url,
                        title: '在线视频链接',
                        onTap: _openStreamUrlDialog,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ImportActionCard extends StatelessWidget {
  const _ImportActionCard({
    super.key,
    required this.kind,
    required this.title,
    required this.onTap,
    this.connectionCount,
    this.connectionCountKey,
  });

  final EchoImportTileKind kind;
  final String title;
  final VoidCallback onTap;
  final int? connectionCount;
  final Key? connectionCountKey;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final tile = EchoV6Palettes.importTile(kind, Theme.of(context).brightness);
    final radius = BorderRadius.circular(tokens.cardRadius);

    return Material(
      color: tokens.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: tokens.subtleBorderSide,
      ),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(gradient: tile.bg, borderRadius: radius),
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Stack(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: tile.emblem,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Center(
                        child: EchoV6Icon(
                          tile.icon,
                          size: 20,
                          color: tokens.mediaOverlayForeground,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (connectionCount != null)
                Positioned(
                  top: 12,
                  right: 12,
                  child: Container(
                    key: connectionCountKey,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: tile.emblem,
                      borderRadius: BorderRadius.circular(tokens.pillRadius),
                    ),
                    child: Text(
                      '$connectionCount',
                      style: TextStyle(
                        color: tokens.mediaOverlayForeground,
                        fontFamily: tokens.monoFontFamily,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
