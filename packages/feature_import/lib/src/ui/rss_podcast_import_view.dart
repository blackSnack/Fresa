import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/import_actions.dart';
import '../application/import_providers.dart';
import '../application/import_view_models.dart';

/// RSS 2.0 / Atom Podcast import view managing saved global RSS connections
/// (`protocol = 'rss'`) and strictly separating:
/// 1) `订阅为音频剧集` (`kind = 'podcast'` container linked to `rss_conn_id`)
/// 2) `导入选中 (N)` (standalone audio items, no container created)
class RssPodcastImportView extends ConsumerStatefulWidget {
  const RssPodcastImportView({
    super.key,
    required this.onBack,
    this.onSubscribed,
    this.onImportedSingles,
  });

  final VoidCallback onBack;
  final ValueChanged<String>? onSubscribed;
  final ValueChanged<List<String>>? onImportedSingles;

  @override
  ConsumerState<RssPodcastImportView> createState() =>
      _RssPodcastImportViewState();
}

class _RssPodcastImportViewState extends ConsumerState<RssPodcastImportView> {
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _titleController = TextEditingController();

  RemotePodcastFeedVm? _feed;
  final Set<String> _selectedUrls = <String>{};
  bool _fetching = false;
  bool _submitting = false;
  String? _statusMessage;
  bool _isError = false;

  @override
  void dispose() {
    _urlController.dispose();
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _parseFeed([String? overrideUrl]) async {
    if (_fetching) return;
    if (overrideUrl != null) {
      _urlController.text = overrideUrl;
    }
    setState(() {
      _fetching = true;
      _statusMessage = null;
      _isError = false;
    });

    final res = await ref
        .read(importRssActionsProvider)
        .fetchFeed(_urlController.text);
    if (!mounted) return;
    res.fold(
      onOk: (feed) {
        _titleController.text = feed.title;
        setState(() {
          _feed = feed;
          _selectedUrls
            ..clear()
            ..addAll(feed.episodes.map((e) => e.enclosureUrl));
          _fetching = false;
        });
      },
      onErr: (err) => setState(() {
        _feed = null;
        _fetching = false;
        _statusMessage = err.message;
        _isError = true;
      }),
    );
  }

  Future<void> _subscribePodcast() async {
    final feed = _feed;
    if (feed == null || _submitting) return;
    setState(() {
      _submitting = true;
      _statusMessage = null;
      _isError = false;
    });

    final res = await ref.read(importRssActionsProvider).subscribePodcast(
          feed,
          customTitle: _titleController.text,
        );
    if (!mounted) return;
    res.fold(
      onOk: (containerId) {
        ref.invalidate(remoteConnectionsProvider(VfsProtocol.rss));
        setState(() {
          _submitting = false;
          _statusMessage = '已订阅播客「${_titleController.text.trim()}」';
          _isError = false;
        });
        widget.onSubscribed?.call(containerId);
      },
      onErr: (err) => setState(() {
        _submitting = false;
        _statusMessage = err.message;
        _isError = true;
      }),
    );
  }

  Future<void> _importSelectedSingles() async {
    final feed = _feed;
    if (feed == null || _submitting || _selectedUrls.isEmpty) return;
    setState(() {
      _submitting = true;
      _statusMessage = null;
      _isError = false;
    });

    final res = await ref
        .read(importRssActionsProvider)
        .importSelectedEpisodes(
          feed,
          selectedEnclosureUrls: Set<String>.from(_selectedUrls),
        );
    if (!mounted) return;
    res.fold(
      onOk: (ids) {
        setState(() {
          _submitting = false;
          _statusMessage = ids.isEmpty
              ? '所选单集均已存在于资料库中'
              : '已导入 ${ids.length} 个选中播客单集';
          _isError = false;
        });
        if (ids.isNotEmpty) {
          widget.onImportedSingles?.call(ids);
        }
      },
      onErr: (err) => setState(() {
        _submitting = false;
        _statusMessage = err.message;
        _isError = true;
      }),
    );
  }

  Future<void> _confirmRemoveSavedSource(VfsConnectionConfig conn) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final tokens = EchoStyleTokens.of(dialogContext);
        return Dialog(
          backgroundColor: tokens.bgSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.sheetRadius),
            side: tokens.subtleBorderSide,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  EchoModalHeader(
                    title: '移除 RSS 订阅源',
                    centered: false,
                    onClose: () => Navigator.of(dialogContext).pop(false),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '确定移除全局 RSS 订阅源「${conn.name}」吗？此操作会影响所有学习语库中依赖该订阅源的播客刷新与未下载单集（读时将显示为「来源不可用」）；不会删除已下载文件或学习记录。',
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      EchoPillButton(
                        label: '取消',
                        compact: true,
                        onTap: () => Navigator.of(dialogContext).pop(false),
                      ),
                      const SizedBox(width: 8),
                      EchoPillButton(
                        key: const ValueKey<String>(
                          'rss_confirm_remove_source_btn',
                        ),
                        label: '移除',
                        compact: true,
                        primary: true,
                        destructive: true,
                        onTap: () => Navigator.of(dialogContext).pop(true),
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
    if (confirmed != true || !mounted) return;
    final res = await ref
        .read(importRssActionsProvider)
        .deleteSavedSource(conn.id);
    if (!mounted) return;
    if (res.isOk) {
      ref.invalidate(remoteConnectionsProvider(VfsProtocol.rss));
      setState(() {
        _statusMessage = '已移除订阅源「${conn.name}」';
        _isError = false;
      });
    } else {
      setState(() {
        _statusMessage = res.errorOrNull!.message;
        _isError = true;
      });
    }
  }

  Widget _buildSavedSourcesSection(
    EchoStyleTokens tokens,
    List<VfsConnectionConfig> savedSources,
  ) {
    if (savedSources.isEmpty) {
      return Center(
        child: Text(
          '输入播客订阅源地址并点击解析，可订阅为音频剧集或仅勾选单集导入。',
          textAlign: TextAlign.center,
          style: TextStyle(color: tokens.textSecondary),
        ),
      );
    }

    return Column(
      key: const ValueKey<String>('rss_saved_sources_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '已保存的 RSS 订阅源（${savedSources.length}）',
          style: TextStyle(
            color: tokens.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.separated(
            itemCount: savedSources.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, idx) {
              final conn = savedSources[idx];
              return Container(
                key: ValueKey<String>('rss_saved_source_${conn.id}'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.bgSurface,
                  borderRadius: BorderRadius.circular(tokens.cardRadius),
                  border: Border.fromBorderSide(tokens.subtleBorderSide),
                ),
                child: Row(
                  children: <Widget>[
                    EchoV6Icon(
                      EchoV6IconKind.rss,
                      size: 16,
                      color: tokens.textSecondary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        key: ValueKey<String>('rss_saved_load_${conn.id}'),
                        onTap: _fetching ? null : () => _parseFeed(conn.endpointUrl),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              conn.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: tokens.textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              conn.endpointUrl,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: tokens.textSecondary,
                                fontFamily: tokens.monoFontFamily,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    EchoPillButton(
                      key: ValueKey<String>('rss_saved_remove_${conn.id}'),
                      label: '移除',
                      compact: true,
                      destructive: true,
                      onTap: () => _confirmRemoveSavedSource(conn),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final savedSources = ref
            .watch(remoteConnectionsProvider(VfsProtocol.rss))
            .valueOrNull ??
        const <VfsConnectionConfig>[];
    final feed = _feed;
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
                  key: const ValueKey<String>('rss_back_btn'),
                  onPressed: widget.onBack,
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      'RSS 播客',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 32),
              ],
            ),
          ),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: TextField(
                            key: const ValueKey<String>('rss_url_input'),
                            controller: _urlController,
                            decoration: InputDecoration(
                              labelText: '播客订阅地址',
                              hintText: 'https://example.com/feed.xml',
                              filled: true,
                              fillColor: tokens.bgSurface,
                              border: fieldBorder,
                              enabledBorder: fieldBorder,
                              focusedBorder: fieldBorder.copyWith(
                                borderSide:
                                    BorderSide(color: tokens.accentPrimary),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          key: const ValueKey<String>('rss_parse_btn'),
                          style: FilledButton.styleFrom(
                            backgroundColor: tokens.accentPrimary,
                            foregroundColor: tokens.onAccentPrimary,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(tokens.controlRadius),
                            ),
                          ),
                          onPressed: _fetching ? null : _parseFeed,
                          child: Text(_fetching ? '解析中...' : '解析'),
                        ),
                      ],
                    ),
                    if (_statusMessage != null) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(
                        _statusMessage!,
                        key: const ValueKey<String>('rss_status_message'),
                        style: TextStyle(
                          color: _isError
                              ? tokens.danger
                              : tokens.accentAcoustic,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    if (feed == null)
                      Expanded(
                        child: _buildSavedSourcesSection(tokens, savedSources),
                      )
                    else ...<Widget>[
                      TextField(
                        key: const ValueKey<String>('rss_series_title_input'),
                        controller: _titleController,
                        decoration: InputDecoration(
                          labelText: '播客剧集名称（共 ${feed.episodes.length} 集）',
                          filled: true,
                          fillColor: tokens.bgSurface,
                          border: fieldBorder,
                          enabledBorder: fieldBorder,
                          focusedBorder: fieldBorder.copyWith(
                            borderSide:
                                BorderSide(color: tokens.accentPrimary),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: FilledButton(
                              key: const ValueKey<String>('rss_subscribe_btn'),
                              style: FilledButton.styleFrom(
                                backgroundColor: tokens.accentPrimary,
                                foregroundColor: tokens.onAccentPrimary,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    tokens.controlRadius,
                                  ),
                                ),
                              ),
                              onPressed: _submitting
                                  ? null
                                  : _subscribePodcast,
                              child: const Text('订阅为音频剧集'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton(
                              key: const ValueKey<String>(
                                'rss_import_selected_btn',
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: tokens.textPrimary,
                                side: tokens.subtleBorderSide,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    tokens.controlRadius,
                                  ),
                                ),
                              ),
                              onPressed: _submitting || _selectedUrls.isEmpty
                                  ? null
                                  : _importSelectedSingles,
                              child: Text('导入选中 (${_selectedUrls.length})'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: ListView.separated(
                          itemCount: feed.episodes.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 6),
                          itemBuilder: (_, idx) {
                            final ep = feed.episodes[idx];
                            final checked =
                                _selectedUrls.contains(ep.enclosureUrl);
                            final mins = ep.durationMs > 0
                                ? '${(ep.durationMs / 60000).ceil()} 分钟'
                                : '未知时长';
                            return Material(
                              color: tokens.bgSurface,
                              borderRadius: BorderRadius.circular(
                                tokens.cardRadius,
                              ),
                              child: InkWell(
                                key: ValueKey<String>('rss_ep_check_$idx'),
                                borderRadius: BorderRadius.circular(
                                  tokens.cardRadius,
                                ),
                                onTap: () => setState(() {
                                  if (checked) {
                                    _selectedUrls.remove(ep.enclosureUrl);
                                  } else {
                                    _selectedUrls.add(ep.enclosureUrl);
                                  }
                                }),
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(
                                      tokens.cardRadius,
                                    ),
                                    border: Border.fromBorderSide(
                                      tokens.subtleBorderSide,
                                    ),
                                  ),
                                  child: Row(
                                    children: <Widget>[
                                      Container(
                                        width: 20,
                                        height: 20,
                                        margin:
                                            const EdgeInsets.only(right: 10),
                                        decoration: BoxDecoration(
                                          color: checked
                                              ? tokens.accentPrimary
                                              : tokens.bgElevated,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border: Border.fromBorderSide(
                                            tokens.subtleBorderSide,
                                          ),
                                        ),
                                        child: checked
                                            ? Center(
                                                child: EchoV6Icon(
                                                  EchoV6IconKind.check,
                                                  size: 13,
                                                  color:
                                                      tokens.onAccentPrimary,
                                                ),
                                              )
                                            : null,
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
                                              '$mins · ${ep.mediaType}',
                                              style: TextStyle(
                                                color: tokens.textSecondary,
                                                fontSize: 11,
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
                          },
                        ),
                      ),
                    ],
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
