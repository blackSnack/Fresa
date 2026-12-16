import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'player_providers.dart';

/// Modal panel for editable query search, multi-provider results, and one-tap
/// subtitle download/binding into primary or secondary slot.
class OnlineSubtitleSearchDialog extends ConsumerStatefulWidget {
  const OnlineSubtitleSearchDialog({
    super.key,
    required this.mediaId,
    required this.repository,
    required this.onBound,
    this.initialQuery = '',
    this.initialSlot = SubtitleSlot.primaryTarget,
    this.gatewayClient,
  });

  final String mediaId;
  final SubtitleRepository repository;
  final ValueChanged<AlignedSubtitleTrack> onBound;
  final String initialQuery;
  final SubtitleSlot initialSlot;
  final SubtitleGatewayClient? gatewayClient;

  @override
  ConsumerState<OnlineSubtitleSearchDialog> createState() =>
      _OnlineSubtitleSearchDialogState();
}

class _OnlineSubtitleSearchDialogState
    extends ConsumerState<OnlineSubtitleSearchDialog> {
  late final TextEditingController _queryController;
  late SubtitleSlot _targetSlot;
  String? _selectedLanguage = 'en';
  bool _searching = false;
  String? _bindingCandidateId;
  List<OnlineSubtitleCandidate> _results = const <OnlineSubtitleCandidate>[];
  List<String> _warnings = const <String>[];
  bool _fromGatewayCache = false;
  bool _hasSearched = false;
  String? _statusMessage;
  bool _isError = false;
  CancelToken? _cancelToken;

  @override
  void initState() {
    super.initState();
    _targetSlot = widget.initialSlot;
    _queryController = TextEditingController(
      text: _cleanInitialQuery(widget.initialQuery),
    );
  }

  @override
  void dispose() {
    _cancelToken?.cancel('dialog disposed');
    _queryController.dispose();
    super.dispose();
  }

  static String _cleanInitialQuery(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final withoutExt = trimmed.replaceFirst(
      RegExp(r'\.(mp4|mkv|mov|webm|avi|mp3|m4a|flac|wav|m3u8)$',
          caseSensitive: false),
      '',
    );
    return withoutExt.replaceAll(RegExp(r'[_]+'), ' ').trim();
  }

  SubtitleGatewayClient _resolveGateway() =>
      widget.gatewayClient ?? ref.read(subtitleGatewayClientProvider);

  Future<void> _search() async {
    final query = _queryController.text.trim();
    if (query.isEmpty) {
      setState(() {
        _statusMessage = '请输入剧名、视频名或季集关键词';
        _isError = true;
      });
      return;
    }

    _cancelToken?.cancel();
    final token = CancelToken();
    _cancelToken = token;

    setState(() {
      _searching = true;
      _statusMessage = null;
      _isError = false;
    });

    final res = await _resolveGateway().searchSubtitles(
      query: query,
      language: _selectedLanguage,
      cancelToken: token,
    );
    if (!mounted || token.isCancelled) return;

    res.fold(
      onOk: (data) => setState(() {
        _searching = false;
        _hasSearched = true;
        _results = data.items;
        _warnings = data.warnings;
        _fromGatewayCache = data.cached;
      }),
      onErr: (err) => setState(() {
        _searching = false;
        _hasSearched = true;
        _statusMessage = err.message;
        _isError = true;
      }),
    );
  }

  Future<void> _downloadAndBind(OnlineSubtitleCandidate item) async {
    if (_bindingCandidateId != null) return;
    _cancelToken?.cancel();
    final token = CancelToken();
    _cancelToken = token;

    setState(() {
      _bindingCandidateId = item.id;
      _statusMessage = null;
      _isError = false;
    });

    final dlRes = await _resolveGateway().downloadSubtitle(
      provider: item.provider,
      downloadToken: item.downloadToken,
      fileName: item.title,
      cancelToken: token,
    );
    if (!mounted || token.isCancelled) return;
    if (dlRes.isErr) {
      setState(() {
        _bindingCandidateId = null;
        _statusMessage = dlRes.errorOrNull!.message;
        _isError = true;
      });
      return;
    }

    final dl = dlRes.valueOrNull!;
    final decoded = EncodingDetector.detectAndDecode(dl.bytes);
    if (decoded.isErr) {
      setState(() {
        _bindingCandidateId = null;
        _statusMessage = decoded.errorOrNull!.message;
        _isError = true;
      });
      return;
    }

    final parsed = FormatParser.parse(
      rawText: decoded.valueOrNull!.text,
      fileName: dl.fileName,
      rawBytes: dl.bytes,
    );
    if (parsed.isErr) {
      setState(() {
        _bindingCandidateId = null;
        _statusMessage = parsed.errorOrNull!.message;
        _isError = true;
      });
      return;
    }

    final normalized = SubtitleNormalizer.normalize(parsed.valueOrNull!);
    var splitBilingual = false;
    if (_targetSlot == SubtitleSlot.primaryTarget) {
      final split = SubtitleNormalizer.detectAndSplitBilingual(normalized);
      if (split.isBilingualDetected && mounted) {
        final confirmSplit = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('检测到双语混排字幕'),
            content: const Text(
              '下载的在线字幕同时包含学习语与母语双行，是否自动拆分为「学习语主轨 + 母语副轨」？',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('仅作单轨'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('拆分绑定双轨'),
              ),
            ],
          ),
        );
        if (!mounted) return;
        splitBilingual = confirmSplit ?? false;
      }
    }

    final langCode = item.language.trim().isNotEmpty
        ? item.language.trim().toLowerCase()
        : (_targetSlot == SubtitleSlot.primaryTarget ? 'en' : 'zh');
    final bindRes = await widget.repository.bindLocalSubtitle(
      mediaId: widget.mediaId,
      slot: _targetSlot,
      languageCode: langCode,
      bytes: dl.bytes,
      fileName: dl.fileName,
      splitBilingual: splitBilingual,
      originType: SubtitleOriginType.onlineDl,
    );
    if (!mounted) return;
    bindRes.fold(
      onOk: (aligned) {
        widget.onBound(aligned);
        Navigator.of(context).pop(aligned);
      },
      onErr: (err) => setState(() {
        _bindingCandidateId = null;
        _statusMessage = err.message;
        _isError = true;
      }),
    );
  }

  static String _providerBadgeLabel(String provider) => switch (provider) {
        'opensubtitles' => 'OpenSubtitles',
        'subdl' => 'SubDL',
        'assrt' => 'Assrt',
        _ => provider,
      };

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    const langs = <(String? code, String label)>[
      (null, '全部语言'),
      ('en', '英语'),
      ('zh', '中文'),
      ('ja', '日语'),
    ];

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 620),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '在线检索字幕',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('online_sub_close_btn'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: EchoV6Icon(
                       EchoV6IconKind.close,
                       size: 16,
                       color: tokens.textPrimary,
                     ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('online_sub_query_input'),
                      controller: _queryController,
                      onSubmitted: (_) => _search(),
                      decoration: const InputDecoration(
                        labelText: '剧名 / 影片名 / 季集关键词',
                        hintText: '可自由编辑搜索词，如 Friends S01E01',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const ValueKey<String>('online_sub_search_btn'),
                    onPressed: _searching ? null : _search,
                    icon: EchoV6Icon(
                       EchoV6IconKind.filter,
                       size: 16,
                       color: tokens.onAccentPrimary,
                     ),
                    label: Text(_searching ? '检索中...' : '搜索'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  ChoiceChip(
                    key: const ValueKey<String>('online_sub_slot_primary'),
                    label: const Text('绑定到学习语主轨'),
                    selected: _targetSlot == SubtitleSlot.primaryTarget,
                    onSelected: (_) => setState(
                      () => _targetSlot = SubtitleSlot.primaryTarget,
                    ),
                  ),
                  ChoiceChip(
                    key: const ValueKey<String>('online_sub_slot_secondary'),
                    label: const Text('绑定到母语副轨'),
                    selected: _targetSlot == SubtitleSlot.secondaryNative,
                    onSelected: (_) => setState(
                      () => _targetSlot = SubtitleSlot.secondaryNative,
                    ),
                  ),
                  for (final item in langs)
                    ChoiceChip(
                      label: Text(item.$2),
                      selected: _selectedLanguage == item.$1,
                      onSelected: (_) =>
                          setState(() => _selectedLanguage = item.$1),
                    ),
                ],
              ),
              if (_statusMessage != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _statusMessage!,
                  style: TextStyle(
                    color: _isError ? tokens.danger : tokens.accentPrimary,
                    fontSize: 12.5,
                  ),
                ),
              ],
              if (_warnings.isNotEmpty && _results.isNotEmpty) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  '部分字幕源暂不可用（已自动回退其余源）',
                  style: TextStyle(color: tokens.textSecondary, fontSize: 11.5),
                ),
              ],
              const SizedBox(height: 10),
              Expanded(
                child: _searching
                    ? const Center(child: CircularProgressIndicator())
                    : !_hasSearched
                        ? Center(
                            child: Text(
                              '支持自由修改关键词并聚合检索多源在线字幕',
                              style: TextStyle(color: tokens.textSecondary),
                            ),
                          )
                        : _results.isEmpty
                            ? Center(
                                child: Text(
                                  '未找到匹配的在线字幕，请尝试调整搜索词或语言过滤',
                                  style: TextStyle(color: tokens.textSecondary),
                                ),
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  if (_fromGatewayCache)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: Text(
                                        '命中 24 小时云端网关缓存 · 共 ${_results.length} 条结果',
                                        style: TextStyle(
                                          color: tokens.textSecondary,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ),
                                  Expanded(
                                    child: ListView.separated(
                                      itemCount: _results.length,
                                      separatorBuilder: (_, __) =>
                                          const SizedBox(height: 6),
                                      itemBuilder: (_, idx) {
                                        final item = _results[idx];
                                        final busy =
                                            _bindingCandidateId == item.id;
                                        return Card(
                                          child: ListTile(
                                            title: Text(
                                              item.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            subtitle: Text(
                                              '${_providerBadgeLabel(item.provider)} · ${item.language} · '
                                              '${item.format.toUpperCase()} · ${item.downloadCount} 次下载',
                                              style: TextStyle(
                                                color: tokens.textSecondary,
                                                fontSize: 11.5,
                                              ),
                                            ),
                                            trailing: FilledButton(
                                              key: ValueKey<String>(
                                                'online_sub_bind_${item.id}',
                                              ),
                                              onPressed:
                                                  _bindingCandidateId != null
                                                      ? null
                                                      : () => _downloadAndBind(
                                                            item,
                                                          ),
                                              child: Text(
                                                busy ? '绑定中...' : '下载绑定',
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
            ],
          ),
        ),
      ),
    );
  }
}
