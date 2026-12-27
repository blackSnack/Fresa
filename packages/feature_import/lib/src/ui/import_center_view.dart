import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/import_actions.dart';
import '../application/import_providers.dart';
import '../application/import_view_models.dart';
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
  bool _busy = false;
  VoidCallback? _dismissImportToast;

  String? _pendingSeriesTitle;
  String? _pendingSeriesDir;
  List<SeriesEpisodeDraftVm>? _pendingSeriesEpisodes;

  VfsProtocol? _activeRemoteManagerProtocol;
  VfsConnectionConfig? _browsingConnection;
  bool _showingRssView = false;

  void _dismissToast() {
    final dismiss = _dismissImportToast;
    _dismissImportToast = null;
    dismiss?.call();
  }

  void _showToast(
    String msg, {
    EchoToastTone tone = EchoToastTone.success,
  }) {
    if (!mounted) return;
    _dismissImportToast = showEchoToast(context, msg, tone: tone);
  }

  void _showErrorToast(String rawMessage) {
    final message =
        rawMessage.startsWith('导入失败') ? rawMessage : '导入失败：$rawMessage';
    _showToast(message, tone: EchoToastTone.error);
  }

  @override
  void dispose() {
    _dismissToast();
    super.dispose();
  }

  Future<void> _handleDesktopOrDirectPick({
    required String mediaType,
  }) async {
    if (_busy) return;
    _dismissToast();
    setState(() => _busy = true);
    try {
      await _ingestPickedFiles(mediaType: mediaType);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleVideoTap(bool isMobile) async {
    if (!isMobile) {
      await _handleDesktopOrDirectPick(mediaType: 'video');
      return;
    }

    _dismissToast();
    final targetLang = ref.read(importActiveLanguageCodeProvider);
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
    if (!mounted ||
        choice == null ||
        ref.read(importActiveLanguageCodeProvider) != targetLang) {
      return;
    }
    if (choice == 'files') {
      await _handleDesktopOrDirectPick(mediaType: 'video');
    } else if (choice == 'gallery') {
      await _ingestPickedFiles(mediaType: 'video', useGallery: true);
    }
  }

  Future<void> _handleSeriesTap() async {
    _dismissToast();
    if (widget.onOpenSeriesImport != null) {
      widget.onOpenSeriesImport!();
      return;
    }

    final targetLang = ref.read(importActiveLanguageCodeProvider);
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
    if (!mounted ||
        choice == null ||
        ref.read(importActiveLanguageCodeProvider) != targetLang) {
      return;
    }

    final localActions = ref.read(importLocalActionsProvider);
    final selection = choice == 'folder'
        ? await localActions.pickSeriesFromFolder()
        : await localActions.pickSeriesFromFiles();
    if (!mounted ||
        selection.isCancelled ||
        ref.read(importActiveLanguageCodeProvider) != targetLang) {
      return;
    }
    if (selection.errorMessage != null) {
      _showErrorToast(selection.errorMessage!);
      return;
    }
    setState(() {
      _pendingSeriesTitle = selection.suggestedTitle;
      _pendingSeriesDir = selection.browseDirectory;
      _pendingSeriesEpisodes = selection.drafts;
    });
  }

  Future<void> _openStreamUrlDialog() async {
    _dismissToast();
    final targetLang = ref.read(importActiveLanguageCodeProvider);
    final importedId = await showEchoModal<String>(
      context: context,
      maxWidth: 420,
      builder: (_) => const StreamUrlImportDialog(),
    );
    if (!mounted ||
        importedId == null ||
        ref.read(importActiveLanguageCodeProvider) != targetLang) {
      return;
    }
    _showToast('已成功校验并导入在线流媒体链接');
  }

  Future<void> _ingestPickedFiles({
    required String mediaType,
    bool useGallery = false,
  }) async {
    final targetLang = ref.read(importActiveLanguageCodeProvider);
    final res = await ref.read(importLocalActionsProvider).pickAndIngestFiles(
          mediaType: mediaType,
          useGallery: useGallery,
        );
    if (!mounted || ref.read(importActiveLanguageCodeProvider) != targetLang) {
      return;
    }
    res.fold(
      onOk: (summary) {
        if (summary == null) return;
        final toast = buildBatchImportToast(summary);
        _showToast(toast.message, tone: toast.tone);
      },
      onErr: (err) => _showErrorToast(err.message),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String>(importActiveLanguageCodeProvider, (previous, next) {
      if (previous != next) {
        _dismissToast();
      }
    });

    final tokens = EchoStyleTokens.of(context);
    final activeLangName = ref.watch(importActiveLanguageNameProvider);
    final isPhoneDevice =
        EchoDeviceClassScope.of(context).formFactor == DeviceFormFactor.phone;

    final pendingEpisodes = _pendingSeriesEpisodes;
    final browsingConn = _browsingConnection;
    final managerProtocol = _activeRemoteManagerProtocol;

    final pages = <EchoNavPage>[
      EchoNavPage(
        key: const ValueKey<String>('import_route_home'),
        name: '/import',
        child: LayoutBuilder(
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
                        onTap: () {
                          _dismissToast();
                          setState(
                            () => _activeRemoteManagerProtocol = VfsProtocol.smb,
                          );
                        },
                      ),
                      _ImportActionCard(
                        key: const ValueKey<String>('import_webdav_card'),
                        kind: EchoImportTileKind.webdav,
                        title: 'WebDAV',
                        connectionCount: webdavCount,
                        connectionCountKey: const ValueKey<String>(
                          'import_webdav_conn_count',
                        ),
                        onTap: () {
                          _dismissToast();
                          setState(
                            () => _activeRemoteManagerProtocol =
                                VfsProtocol.webdav,
                          );
                        },
                      ),
                      _ImportActionCard(
                        key: const ValueKey<String>('import_rss_card'),
                        kind: EchoImportTileKind.rss,
                        title: 'RSS 播客',
                        onTap: () {
                          _dismissToast();
                          setState(() => _showingRssView = true);
                        },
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
      ),
      ),
      if (_showingRssView)
        EchoNavPage(
          key: const ValueKey<String>('import_route_rss'),
          name: '/import/rss',
          onPop: () {
            _dismissToast();
            setState(() => _showingRssView = false);
          },
          child: RssPodcastImportView(
            onBack: () {
              _dismissToast();
              setState(() => _showingRssView = false);
            },
            onSubscribed: (_) {
              setState(() => _showingRssView = false);
              _showToast('已成功订阅播客至资料库');
            },
            onImportedSingles: (ids) {
              setState(() => _showingRssView = false);
              _showToast('已导入 ${ids.length} 个播客单集');
            },
          ),
        ),
      if (managerProtocol != null)
        EchoNavPage(
          key: ValueKey<String>('import_route_conn_${managerProtocol.name}'),
          name: '/import/connections/${managerProtocol.name}',
          onPop: () {
            _dismissToast();
            setState(() => _activeRemoteManagerProtocol = null);
          },
          child: RemoteConnectionsView(
            protocol: managerProtocol,
            onBack: () {
              _dismissToast();
              setState(() => _activeRemoteManagerProtocol = null);
            },
            onSelectConnection: (conn) async {
              final fresh = (await ref
                          .read(importRemoteActionsProvider)
                          .getConnection(conn.id))
                      .valueOrNull ??
                  conn;
              if (!mounted) return;
              _dismissToast();
              setState(() => _browsingConnection = fresh);
            },
          ),
        ),
      if (browsingConn != null)
        EchoNavPage(
          key: ValueKey<String>('import_route_browse_${browsingConn.id}'),
          name: '/import/browse/${browsingConn.id}',
          onPop: () {
            _dismissToast();
            setState(() => _browsingConnection = null);
          },
          child: RemoteBrowserView(
            connection: browsingConn,
            onBack: () {
              _dismissToast();
              setState(() => _browsingConnection = null);
            },
            onSwitchConnection: (nextConn) async {
              final fresh = (await ref
                          .read(importRemoteActionsProvider)
                          .getConnection(nextConn.id))
                      .valueOrNull ??
                  nextConn;
              if (!mounted) return;
              _dismissToast();
              setState(() => _browsingConnection = fresh);
            },
            // RemoteBrowserView already emits a single filename-specific toast.
            onCreateSeries: ({
              required suggestedTitle,
              required episodes,
              required browseDir,
            }) {
              _dismissToast();
              setState(() {
                _pendingSeriesTitle = suggestedTitle;
                _pendingSeriesEpisodes = episodes;
                _pendingSeriesDir = null;
              });
            },
          ),
        ),
      if (pendingEpisodes != null)
        EchoNavPage(
          key: const ValueKey<String>('import_route_new_series'),
          name: '/import/series/confirm',
          onPop: () {
            _dismissToast();
            setState(() {
              _pendingSeriesEpisodes = null;
              _pendingSeriesTitle = null;
              _pendingSeriesDir = null;
            });
          },
          child: NewSeriesConfirmView(
            initialTitle: _pendingSeriesTitle ?? '新建虚拟剧集',
            initialEpisodes: pendingEpisodes,
            browseDirectory: _pendingSeriesDir,
            onCancel: () {
              _dismissToast();
              setState(() {
                _pendingSeriesEpisodes = null;
                _pendingSeriesTitle = null;
                _pendingSeriesDir = null;
              });
            },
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
              _showToast('已创建剧集「$title」（共 $count 集）');
            },
            onAppended: (_, title, result) {
              setState(() {
                _pendingSeriesEpisodes = null;
                _pendingSeriesTitle = null;
                _pendingSeriesDir = null;
                _browsingConnection = null;
                _activeRemoteManagerProtocol = null;
              });
              final toast = buildAppendEpisodesToast(
                title: title,
                result: result,
              );
              _showToast(toast.message, tone: toast.tone);
            },
          ),
        ),
    ];

    return EchoNavigationStack(pages: pages);
  }
}

/// Maps a local batch import summary into a single concise top-toast payload.
///
/// Reports duplicates, unmatched sidecar subtitles, and partial picker read
/// failures (e.g. Photos iCloud download failures) in one toast without hiding
/// successful imports.
@visibleForTesting
({String message, EchoToastTone tone}) buildBatchImportToast(
  BatchImportSummaryVm summary,
) {
  final importedCount = summary.importedMediaIds.length;
  final duplicateCount = summary.duplicatePaths.length;
  final pickerFailedCount = summary.pickerFailedCount;

  if (importedCount == 0 && duplicateCount > 0) {
    final buffer = StringBuffer('已跳过 $duplicateCount 个重复文件，未导入新内容');
    if (pickerFailedCount > 0) {
      buffer.write('，$pickerFailedCount 个读取失败');
    }
    return (
      message: buffer.toString(),
      tone: EchoToastTone.warning,
    );
  }
  if (importedCount == 0) {
    if (pickerFailedCount > 0) {
      return (
        message: summary.pickerFailureMessage ??
            '导入失败：$pickerFailedCount 个所选文件读取失败',
        tone: EchoToastTone.error,
      );
    }
    return (
      message: '导入失败：未识别到受支持的媒体文件格式',
      tone: EchoToastTone.error,
    );
  }

  if (importedCount == 1 && duplicateCount == 0 && pickerFailedCount == 0) {
    final preview =
        summary.matchPreviews.length == 1 ? summary.matchPreviews.first : null;
    if (preview != null && preview.primarySubtitleLabel != null) {
      if (preview.primarySubtitleMatched) {
        final lang = preview.primarySubtitleLanguageCode;
        final langNote = lang != null && lang.isNotEmpty ? '（$lang）' : '';
        return (
          message:
              '已导入「${preview.mediaTitle}」· 主字幕：${preview.primarySubtitleLabel}$langNote',
          tone: EchoToastTone.success,
        );
      }
      return (
        message: '已导入「${preview.mediaTitle}」· 外挂字幕语种未匹配，可在字幕管理确认',
        tone: EchoToastTone.warning,
      );
    }
    if (preview == null && summary.autoBoundSubtitleCount > 0) {
      return (
        message: '已导入 1 个媒体 · 自动绑定 ${summary.autoBoundSubtitleCount} 条字幕',
        tone: EchoToastTone.success,
      );
    }
    final target = preview != null ? '「${preview.mediaTitle}」' : ' 1 个媒体';
    return (
      message: '已导入$target · 暂未匹配字幕，稍后可添加',
      tone: EchoToastTone.success,
    );
  }

  final unmatchedCount = summary.matchPreviews
      .where((p) => p.primarySubtitleLabel != null && !p.primarySubtitleMatched)
      .length;
  final buffer = StringBuffer('已导入 $importedCount 个媒体');
  if (summary.autoBoundSubtitleCount > 0) {
    buffer.write('，自动绑定 ${summary.autoBoundSubtitleCount} 条字幕');
  }
  if (duplicateCount > 0) {
    buffer.write('（跳过 $duplicateCount 个重复）');
  }
  if (unmatchedCount > 0) {
    buffer.write('，$unmatchedCount 条字幕语种未匹配');
  }
  if (pickerFailedCount > 0) {
    buffer.write('，$pickerFailedCount 个读取失败');
  }
  return (
    message: buffer.toString(),
    tone: (duplicateCount > 0 || unmatchedCount > 0 || pickerFailedCount > 0)
        ? EchoToastTone.warning
        : EchoToastTone.success,
  );
}

/// Maps a series append result into a single concise top-toast payload.
@visibleForTesting
({String message, EchoToastTone tone}) buildAppendEpisodesToast({
  required String title,
  required AppendEpisodesResultVm result,
}) {
  if (result.addedCount == 0 && result.skippedDuplicateCount > 0) {
    return (
      message: '「$title」未新增分集，跳过 ${result.skippedDuplicateCount} 个已存在分集',
      tone: EchoToastTone.warning,
    );
  }
  if (result.addedCount > 0 && result.skippedDuplicateCount > 0) {
    return (
      message:
          '已向「$title」新增 ${result.addedCount} 集（跳过 ${result.skippedDuplicateCount} 个重复）',
      tone: EchoToastTone.warning,
    );
  }
  if (result.addedCount > 0) {
    return (
      message: '已向「$title」新增 ${result.addedCount} 集',
      tone: EchoToastTone.success,
    );
  }
  return (
    message: '「$title」未新增分集',
    tone: EchoToastTone.warning,
  );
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
