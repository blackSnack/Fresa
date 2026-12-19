import 'package:core_style/core_style.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'import_providers.dart';

/// RSS 2.0 / Atom Podcast parser view supporting whole-podcast subscription
/// (`订阅为音频剧集`) or selective standalone episode import (`仅导入选中单集`).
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

  ParsedPodcastFeed? _feed;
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

  Future<void> _parseFeed() async {
    if (_fetching) return;
    setState(() {
      _fetching = true;
      _statusMessage = null;
      _isError = false;
    });

    final service = ref.read(rssPodcastServiceProvider);
    final res = await service.fetchFeed(_urlController.text);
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

    final service = ref.read(rssPodcastServiceProvider);
    final res = await service.subscribePodcast(
      feed,
      customTitle: _titleController.text,
    );
    if (!mounted) return;
    res.fold(
      onOk: (containerId) {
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

    final service = ref.read(rssPodcastServiceProvider);
    final res = await service.importSelectedEpisodes(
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

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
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
                _RssCircleButton(
                  key: const ValueKey<String>('rss_back_btn'),
                  onTap: widget.onBack,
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
                              labelText: '播客 RSS / Atom 地址',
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
                        child: Center(
                          child: Text(
                            '输入播客订阅源地址并点击解析，可一键订阅为音频剧集或仅勾选单集导入。',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: tokens.textSecondary),
                          ),
                        ),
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

class _RssCircleButton extends StatelessWidget {
  const _RssCircleButton({
    super.key,
    required this.onTap,
  });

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
        child: const SizedBox.square(
          dimension: 32,
          child: Center(
            child: EchoV6Icon(EchoV6IconKind.back, size: 16),
          ),
        ),
      ),
    );
  }
}
