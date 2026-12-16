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

    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                key: const ValueKey<String>('mobile_pick_files_tile'),
                leading: const Icon(Icons.folder_open_outlined),
                title: const Text('从「文件」选择'),
                subtitle: const Text('支持同时多选视频与同名外挂字幕文件'),
                onTap: () => Navigator.of(sheetCtx).pop('files'),
              ),
              ListTile(
                key: const ValueKey<String>('mobile_pick_gallery_tile'),
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('从「相册」选择'),
                subtitle: const Text('从系统媒体相册选取视频'),
                onTap: () => Navigator.of(sheetCtx).pop('gallery'),
              ),
            ],
          ),
        ),
      ),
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

    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                key: const ValueKey<String>('series_pick_folder_tile'),
                leading: const Icon(Icons.folder_outlined),
                title: const Text('选择文件夹'),
                subtitle: const Text('仅扫描当前文件夹内音视频，自动按数字自然排序'),
                onTap: () => Navigator.of(ctx).pop('folder'),
              ),
              ListTile(
                key: const ValueKey<String>('series_pick_files_tile'),
                leading: const Icon(Icons.playlist_add_outlined),
                title: const Text('多选文件'),
                subtitle: const Text('直接勾选多集媒体文件与外挂字幕创建虚拟剧集'),
                onTap: () => Navigator.of(ctx).pop('files'),
              ),
            ],
          ),
        ),
      ),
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
    final repo = ref.read(importRepositoryProvider);
    final res = await repo.importPickedFiles(
      picked,
      fallbackMediaType: fallbackMediaType,
    );
    if (!mounted) return;
    res.fold(
      onOk: (summary) {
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
        onSingleImported: (_) => _showStatus('已从远程目录导入媒体至资料库'),
        onCreateSeries: ({
          required suggestedTitle,
          required episodes,
          required browseDir,
        }) {
          setState(() {
            _pendingSeriesTitle = suggestedTitle;
            _pendingSeriesEpisodes = episodes;
            // Keep browseDir only for local filesystem last_browse_dir; remote
            // browser already persists its directory per connection row.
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

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;
        final crossAxisCount = constraints.maxWidth > 960
            ? 4
            : (constraints.maxWidth >= 600 ? 2 : 1);

        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '导入中心',
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '零拷贝引用本地路径或安全直连远程源，所有学习资料自动由字幕语种归类。',
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 13,
                ),
              ),
              if (_statusMessage != null) ...<Widget>[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey<String>('import_status_banner'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: tokens.bgSurface,
                    borderRadius: BorderRadius.circular(tokens.cardRadius),
                    border: Border.all(
                      color: _isError ? tokens.danger : tokens.accentPrimary,
                      width: tokens.borderWidth,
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
              const SizedBox(height: 18),
              Text(
                '本地导入',
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: crossAxisCount == 4 ? 3 : crossAxisCount,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: isMobile ? 3.2 : 2.1,
                children: <Widget>[
                  _ImportActionCard(
                    key: const ValueKey<String>('import_video_card'),
                    icon: Icons.movie_outlined,
                    title: '导入视频',
                    subtitle: '支持 MP4 / MKV / MOV，自动关联同目录同名外挂字幕',
                    onTap: () => _handleVideoTap(isMobile),
                  ),
                  _ImportActionCard(
                    key: const ValueKey<String>('import_audio_card'),
                    icon: Icons.audiotrack_outlined,
                    title: '导入音频',
                    subtitle: '支持 MP3 / M4A / FLAC / WAV，直接选取本地文件',
                    onTap: () => _handleDesktopOrDirectPick(mediaType: 'audio'),
                  ),
                  _ImportActionCard(
                    key: const ValueKey<String>('import_series_card'),
                    icon: Icons.video_library_outlined,
                    title: '导入剧集',
                    subtitle: '从文件夹（仅当前层级）或多选文件创建虚拟剧集',
                    onTap: _handleSeriesTap,
                  ),
                ],
              ),
              const SizedBox(height: 22),
              Text(
                '远程挂载与流式媒体',
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: crossAxisCount,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: isMobile ? 3.2 : 2.1,
                children: <Widget>[
                  _ImportActionCard(
                    key: const ValueKey<String>('import_smb_card'),
                    icon: Icons.dns_outlined,
                    title: 'SMB',
                    subtitle: '局域网共享目录浏览与安全直连播放',
                    onTap: () => setState(
                      () => _activeRemoteManagerProtocol = VfsProtocol.smb,
                    ),
                  ),
                  _ImportActionCard(
                    key: const ValueKey<String>('import_webdav_card'),
                    icon: Icons.cloud_queue_outlined,
                    title: 'WebDAV',
                    subtitle: '网盘与个人 WebDAV 目录浏览、安全直连播放',
                    onTap: () => setState(
                      () => _activeRemoteManagerProtocol = VfsProtocol.webdav,
                    ),
                  ),
                  _ImportActionCard(
                    key: const ValueKey<String>('import_rss_card'),
                    icon: Icons.rss_feed_outlined,
                    title: 'RSS 播客',
                    subtitle: '订阅外语播客 RSS / Atom 与增量刷新单集',
                    onTap: () => setState(() => _showingRssView = true),
                  ),
                  _ImportActionCard(
                    key: const ValueKey<String>('import_url_card'),
                    icon: Icons.link_outlined,
                    title: '在线视频链接',
                    subtitle: '校验导入 .m3u8 / .mp4 等流媒体直链',
                    onTap: _openStreamUrlDialog,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ImportActionCard extends StatelessWidget {
  const _ImportActionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: <Widget>[
              Icon(icon, color: tokens.accentPrimary, size: 26),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
