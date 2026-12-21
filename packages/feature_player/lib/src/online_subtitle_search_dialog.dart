import 'dart:async';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'player_providers.dart';

const String _allTabKey = '__all__';

enum _ProviderTabStatus { idle, loading, loaded, error }

final class _ProviderTabState {
  _ProviderTabState({required this.provider});

  final SubtitleSearchProvider provider;
  _ProviderTabStatus status = _ProviderTabStatus.idle;
  List<OnlineSubtitleCandidate> items = const <OnlineSubtitleCandidate>[];
  EchoError? error;
  List<String> warnings = const <String>[];

  String get instanceId => provider.instance.instanceId;
  String get displayName => provider.instance.displayName;
}

/// Responsive, concurrent multi-provider online subtitle search dialog with:
/// - First-use transparent consent prompt for keyless public sources
/// - Shared `MediaTitleParser` cleaning + editable season/episode tags
/// - Optional OSDB 64-bit file hashing (local + SMB/WebDAV)
/// - Wide layout (`>=560px`): left provider rail + right results pane
/// - Narrow layout (`<560px`): top horizontal scrollable provider tabs + list
/// - Per-provider progressive loading, isolated errors, and single-source retry
/// - Isolate ZIP extraction with sorted multi-file picker dialog
/// - Empty-state shortcut to `AI 生成字幕` for non-film content (YouTube/podcasts)
class OnlineSubtitleSearchDialog extends ConsumerStatefulWidget {
  const OnlineSubtitleSearchDialog({
    super.key,
    required this.mediaId,
    required this.repository,
    required this.onBound,
    this.initialQuery = '',
    this.initialSlot = SubtitleSlot.primaryTarget,
    this.sourceScheme = 'local',
    this.sourceUri = '',
    this.gatewayClient,
    this.providerStore,
    this.providerRegistry,
    this.aggregator,
    this.onRequestAiSubtitles,
  });

  final String mediaId;
  final SubtitleRepository repository;
  final ValueChanged<AlignedSubtitleTrack> onBound;
  final String initialQuery;
  final SubtitleSlot initialSlot;
  final String sourceScheme;
  final String sourceUri;

  /// Optional legacy single-gateway override for backwards-compatible tests.
  final SubtitleGatewayClient? gatewayClient;

  /// Optional overrides for multi-provider mode.
  final ServiceProviderStore? providerStore;
  final ServiceProviderRegistry? providerRegistry;
  final SubtitleSearchAggregator? aggregator;

  /// Optional CTA triggered from 0-result empty state (`AI 生成字幕`).
  final VoidCallback? onRequestAiSubtitles;

  @override
  ConsumerState<OnlineSubtitleSearchDialog> createState() =>
      _OnlineSubtitleSearchDialogState();
}

class _OnlineSubtitleSearchDialogState
    extends ConsumerState<OnlineSubtitleSearchDialog> {
  late final TextEditingController _queryController;
  late SubtitleSlot _targetSlot;
  String? _selectedLanguage = 'en';
  int? _season;
  int? _episode;
  List<String> _fallbackQueries = const <String>[];
  String? _osdbHash;
  int? _fileSizeBytes;

  bool _initializing = true;
  bool _needsKeylessConsent = false;
  bool _consentWyzie = true;
  bool _consentOsv3 = true;

  bool _searching = false;
  bool _hasSearched = false;
  String? _bindingCandidateId;
  String _selectedTabId = _allTabKey;
  String? _statusMessage;
  bool _isError = false;

  final List<_ProviderTabState> _tabStates = <_ProviderTabState>[];
  List<OnlineSubtitleCandidate> _legacyResults = const <OnlineSubtitleCandidate>[];
  String? _resolvedImdbId;
  CancelToken? _cancelToken;
  StreamSubscription<ProviderSearchEvent>? _searchSub;

  bool get _useMultiProvider => widget.gatewayClient == null &&
      (widget.providerStore ?? ref.read(playerServiceProviderStoreProvider)) != null;

  @override
  void initState() {
    super.initState();
    _targetSlot = widget.initialSlot;
    final parsed = MediaTitleParser.parse(widget.initialQuery);
    _queryController = TextEditingController(
      text: parsed.cleanedTitle.isNotEmpty
          ? parsed.cleanedTitle
          : widget.initialQuery.trim(),
    );
    _season = parsed.season;
    _episode = parsed.episode;
    _fallbackQueries = parsed.fallbackQueries;
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    _cancelToken?.cancel('dialog disposed');
    unawaited(_searchSub?.cancel());
    _queryController.dispose();
    super.dispose();
  }

  ServiceProviderStore? _resolveStore() =>
      widget.providerStore ?? ref.read(playerServiceProviderStoreProvider);

  ServiceProviderRegistry _resolveRegistry() =>
      widget.providerRegistry ?? ref.read(playerServiceProviderRegistryProvider);

  SubtitleSearchAggregator _resolveAggregator() =>
      widget.aggregator ?? ref.read(playerSubtitleSearchAggregatorProvider);

  Future<void> _bootstrap() async {
    final store = _resolveStore();
    if (widget.gatewayClient != null || store == null) {
      if (mounted) {
        setState(() => _initializing = false);
      }
      return;
    }

    await store.ensureSeededAndMigrated();
    final hasConsent = await store.hasKeylessSubtitleConsent();
    final listRes = await store.listByDomain(ServiceDomains.subtitleSearch);
    final instances = listRes.valueOrNull ?? const <ServiceProviderInstance>[];
    final registry = _resolveRegistry();
    final enabledProviders = registry.buildForDomain<SubtitleSearchProvider>(
      ServiceDomains.subtitleSearch,
      instances,
      enabledOnly: true,
    );

    if (!mounted) return;
    setState(() {
      _tabStates
        ..clear()
        ..addAll(enabledProviders.map((p) => _ProviderTabState(provider: p)));
      _needsKeylessConsent = !hasConsent && enabledProviders.isEmpty;
      _initializing = false;
    });

    // Compute OSDB 64-bit hash asynchronously if host provides a computer.
    final hasher = ref.read(playerComputeOsdbHashProvider);
    if (hasher != null && widget.sourceUri.trim().isNotEmpty) {
      try {
        final computed = await hasher(
          widget.mediaId,
          widget.sourceScheme,
          widget.sourceUri,
        );
        if (mounted) {
          _osdbHash = computed.hash;
          _fileSizeBytes = computed.fileSize;
        }
      } catch (_) {
        // Optional enhancement; never blocks keyword search.
      }
    }
  }

  Future<void> _confirmKeylessConsent() async {
    final store = _resolveStore();
    if (store == null) return;
    final toEnable = <String>[
      if (_consentWyzie) 'builtin_sub_wyzie',
      if (_consentOsv3) 'builtin_sub_osv3',
    ];
    await store.grantKeylessSubtitleConsent(enableInstanceIds: toEnable);
    await _bootstrap();
    if (!mounted) return;
    if (_tabStates.isNotEmpty && _queryController.text.trim().isNotEmpty) {
      await _search();
    }
  }

  SubtitleSearchQuery _buildQuery() {
    final text = _queryController.text.trim();
    return SubtitleSearchQuery(
      rawQuery: text,
      cleanedTitle: text,
      fallbackQueries: _fallbackQueries,
      season: _season,
      episode: _episode,
      language: _selectedLanguage,
      imdbId: _resolvedImdbId,
      osdbHash: _osdbHash,
      fileSizeBytes: _fileSizeBytes,
      limit: 20,
    );
  }

  Future<void> _search() async {
    final queryText = _queryController.text.trim();
    if (queryText.isEmpty) {
      setState(() {
        _statusMessage = '请输入剧名、视频名或季集关键词';
        _isError = true;
      });
      return;
    }

    _cancelToken?.cancel();
    await _searchSub?.cancel();
    if (!mounted) return;
    final token = CancelToken();
    _cancelToken = token;

    if (!_useMultiProvider) {
      await _searchLegacyGateway(queryText, token);
      return;
    }

    if (_tabStates.isEmpty) {
      setState(() {
        _hasSearched = true;
        _statusMessage = '当前没有已启用的字幕供应商，请前往「设置 → 字幕 → 字幕供应商」开启';
        _isError = true;
      });
      return;
    }

    setState(() {
      _searching = true;
      _hasSearched = true;
      _statusMessage = null;
      _isError = false;
      for (final st in _tabStates) {
        st.status = _ProviderTabStatus.loading;
        st.items = const <OnlineSubtitleCandidate>[];
        st.error = null;
        st.warnings = const <String>[];
      }
      if (_selectedTabId != _allTabKey &&
          !_tabStates.any((s) => s.instanceId == _selectedTabId)) {
        _selectedTabId = _allTabKey;
      }
    });

    final providers = _tabStates.map((e) => e.provider).toList(growable: false);
    final stream = _resolveAggregator().searchStream(
      providers: providers,
      query: _buildQuery(),
      cancelToken: token,
    );

    _searchSub = stream.listen(
      (event) {
        if (!mounted || token.isCancelled) return;
        setState(() {
          switch (event) {
            case ProviderSearchStarted(:final instanceId):
              final st = _findTab(instanceId);
              if (st != null) st.status = _ProviderTabStatus.loading;
            case ProviderSearchSucceeded(:final result):
              final st = _findTab(result.instanceId);
              if (st != null) {
                st.status = _ProviderTabStatus.loaded;
                st.items = result.items;
                st.warnings = result.warnings;
                st.error = null;
              }
            case ProviderSearchFailed(:final instanceId, :final error):
              final st = _findTab(instanceId);
              if (st != null) {
                st.status = _ProviderTabStatus.error;
                st.error = error;
              }
            case ProviderSearchAllDone(:final resolvedImdbId):
              _resolvedImdbId = resolvedImdbId ?? _resolvedImdbId;
              _searching = false;
          }
        });
      },
      onDone: () {
        if (mounted && !token.isCancelled) {
          setState(() => _searching = false);
        }
      },
    );
  }

  Future<void> _retrySingleProvider(_ProviderTabState tab) async {
    final token = CancelToken();
    setState(() {
      tab.status = _ProviderTabStatus.loading;
      tab.error = null;
    });
    final event = await _resolveAggregator().retryProvider(
      provider: tab.provider,
      query: _buildQuery(),
      cancelToken: token,
    );
    if (!mounted) return;
    setState(() {
      if (event is ProviderSearchSucceeded) {
        tab.status = _ProviderTabStatus.loaded;
        tab.items = event.result.items;
        tab.warnings = event.result.warnings;
        tab.error = null;
      } else if (event is ProviderSearchFailed) {
        tab.status = _ProviderTabStatus.error;
        tab.error = event.error;
      }
    });
  }

  Future<void> _searchLegacyGateway(String query, CancelToken token) async {
    final gw = widget.gatewayClient;
    if (gw == null) {
      if (mounted) {
        setState(() {
          _searching = false;
          _hasSearched = true;
          _statusMessage = '尚未配置字幕供应商';
          _isError = true;
        });
      }
      return;
    }
    setState(() {
      _searching = true;
      _statusMessage = null;
      _isError = false;
    });

    final res = await gw.searchSubtitles(
      query: query,
      language: _selectedLanguage,
      season: _season,
      episode: _episode,
      cancelToken: token,
    );
    if (!mounted || token.isCancelled) return;
    res.fold(
      onOk: (data) => setState(() {
        _searching = false;
        _hasSearched = true;
        _legacyResults = data.items;
      }),
      onErr: (err) => setState(() {
        _searching = false;
        _hasSearched = true;
        _statusMessage = err.message;
        _isError = true;
      }),
    );
  }

  _ProviderTabState? _findTab(String instanceId) {
    for (final st in _tabStates) {
      if (st.instanceId == instanceId) return st;
    }
    return null;
  }

  List<OnlineSubtitleCandidate> _allAggregatedItems() {
    if (!_useMultiProvider) return _legacyResults;
    final seen = <String>{};
    final out = <OnlineSubtitleCandidate>[];
    for (final st in _tabStates) {
      for (final item in st.items) {
        final key = '${item.instanceId}|${item.provider}|${item.downloadToken}';
        if (seen.add(key)) out.add(item);
      }
    }
    return out;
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

    final Result<OnlineSubtitleDownloadResponse, EchoError> dlRes;
    if (!_useMultiProvider) {
      final gw = widget.gatewayClient;
      if (gw == null) {
        setState(() {
          _bindingCandidateId = null;
          _statusMessage = '尚未配置字幕供应商';
          _isError = true;
        });
        return;
      }
      dlRes = await gw.downloadSubtitle(
        provider: item.provider,
        downloadToken: item.downloadToken,
        fileName: item.title,
        cancelToken: token,
      );
    } else {
      final tab = _findTab(item.instanceId);
      if (tab == null) {
        setState(() {
          _bindingCandidateId = null;
          _statusMessage = '找不到对应字幕供应商实例';
          _isError = true;
        });
        return;
      }
      dlRes = await tab.provider.download(item, cancelToken: token);
    }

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
    final extractedRes = await SubtitleArchiveExtractor.extract(
      bytes: dl.bytes,
      fileName: dl.fileName,
      preferredLanguage: _selectedLanguage,
      season: _season,
      episode: _episode,
    );
    if (!mounted || token.isCancelled) return;
    if (extractedRes.isErr) {
      setState(() {
        _bindingCandidateId = null;
        _statusMessage = extractedRes.errorOrNull!.message;
        _isError = true;
      });
      return;
    }

    final entries = extractedRes.valueOrNull!;
    ExtractedSubtitleEntry chosen = entries.first;
    if (entries.length > 1) {
      final picked = await showDialog<ExtractedSubtitleEntry>(
        context: context,
        builder: (_) => _ZipSubtitlePickerDialog(entries: entries),
      );
      if (!mounted || picked == null) {
        setState(() => _bindingCandidateId = null);
        return;
      }
      chosen = picked;
    }

    final decoded = EncodingDetector.detectAndDecode(chosen.bytes);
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
      fileName: chosen.fileName,
      rawBytes: chosen.bytes,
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
      bytes: chosen.bytes,
      fileName: chosen.fileName,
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

  String _providerLabel(OnlineSubtitleCandidate item) {
    if (item.providerLabel.trim().isNotEmpty) return item.providerLabel;
    return switch (item.provider) {
      'opensubtitles' => 'OpenSubtitles',
      'opensubtitles_public' => 'OS 公共索引',
      'wyzie' => 'Wyzie Subs',
      'subdl' => 'SubDL',
      'assrt' => 'Assrt',
      _ => item.provider,
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.all(18),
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
              const SizedBox(height: 8),
              Expanded(
                child: _initializing
                    ? const Center(child: CircularProgressIndicator())
                    : _needsKeylessConsent
                        ? _buildConsentView(tokens)
                        : _buildSearchWorkspace(tokens),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConsentView(EchoStyleTokens tokens) {
    return Column(
      key: const ValueKey<String>('online_sub_consent_view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Text(
          '启用免费在线字幕源',
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '在线检索会将清洗后的片名、季集或 OSDB 64-bit 文件指纹发送到所选第三方字幕服务。你也可以随时在「设置 → 字幕 → 字幕供应商」中关闭，或填入官方 API Key / 自建 Echo 网关。',
          style: TextStyle(color: tokens.textSecondary, fontSize: 12.5),
        ),
        const SizedBox(height: 12),
        CheckboxListTile(
          key: const ValueKey<String>('consent_wyzie_checkbox'),
          value: _consentWyzie,
          onChanged: (v) => setState(() => _consentWyzie = v ?? false),
          title: const Text('Wyzie Subs（免 Key）'),
          subtitle: const Text('适合美剧、电影自动匹配'),
        ),
        CheckboxListTile(
          key: const ValueKey<String>('consent_osv3_checkbox'),
          value: _consentOsv3,
          onChanged: (v) => setState(() => _consentOsv3 = v ?? false),
          title: const Text('OpenSubtitles 公共索引（免 Key）'),
          subtitle: const Text('支持 IMDb 与 OSDB 文件指纹匹配'),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            TextButton(
              key: const ValueKey<String>('consent_decline_btn'),
              onPressed: () => setState(() {
                _needsKeylessConsent = false;
                _statusMessage = '未启用免 Key 源；可前往「设置 → 字幕 → 字幕供应商」配置官方 Key 或自建网关';
                _isError = false;
              }),
              child: const Text('暂不开启'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const ValueKey<String>('consent_accept_btn'),
              onPressed: (_consentWyzie || _consentOsv3)
                  ? _confirmKeylessConsent
                  : null,
              child: const Text('同意并启用'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSearchWorkspace(EchoStyleTokens tokens) {
    const langs = <(String? code, String label)>[
      (null, '全部语言'),
      ('en', '英语'),
      ('zh', '中文'),
      ('ja', '日语'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                key: const ValueKey<String>('online_sub_query_input'),
                controller: _queryController,
                onSubmitted: (_) => _search(),
                decoration: const InputDecoration(
                  labelText: '剧名 / 影片名关键词',
                  hintText: '如 Friends、Shameless US',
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
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            ChoiceChip(
              key: const ValueKey<String>('online_sub_slot_primary'),
              label: const Text('绑定到学习语主轨'),
              selected: _targetSlot == SubtitleSlot.primaryTarget,
              onSelected: (_) =>
                  setState(() => _targetSlot = SubtitleSlot.primaryTarget),
            ),
            ChoiceChip(
              key: const ValueKey<String>('online_sub_slot_secondary'),
              label: const Text('绑定到母语副轨'),
              selected: _targetSlot == SubtitleSlot.secondaryNative,
              onSelected: (_) =>
                  setState(() => _targetSlot = SubtitleSlot.secondaryNative),
            ),
            for (final item in langs)
              ChoiceChip(
                label: Text(item.$2),
                selected: _selectedLanguage == item.$1,
                onSelected: (_) => setState(() => _selectedLanguage = item.$1),
              ),
            if (_season != null)
              InputChip(
                label: Text('S${_season.toString().padLeft(2, '0')}'),
                onDeleted: () => setState(() => _season = null),
              ),
            if (_episode != null)
              InputChip(
                label: Text('E${_episode.toString().padLeft(2, '0')}'),
                onDeleted: () => setState(() => _episode = null),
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
        const SizedBox(height: 10),
        Expanded(
          child: !_hasSearched
              ? Center(
                  child: Text(
                    _useMultiProvider
                        ? '将并发聚合 ${_tabStates.length} 个已启用供应商的字幕结果'
                        : '支持自由修改关键词检索在线字幕',
                    style: TextStyle(color: tokens.textSecondary),
                  ),
                )
              : _useMultiProvider
                  ? _buildResponsiveTabbedResults(tokens)
                  : _buildResultList(
                      tokens,
                      _legacyResults,
                      showProviderBadge: true,
                    ),
        ),
      ],
    );
  }

  Widget _buildResponsiveTabbedResults(EchoStyleTokens tokens) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 560;
        final activeTab = _selectedTabId == _allTabKey
            ? null
            : _findTab(_selectedTabId);
        final items = activeTab == null ? _allAggregatedItems() : activeTab.items;

        final contentPane = activeTab != null &&
                activeTab.status == _ProviderTabStatus.error
            ? _buildProviderErrorPane(tokens, activeTab)
            : activeTab != null &&
                    activeTab.status == _ProviderTabStatus.loading
                ? const Center(child: CircularProgressIndicator())
                : _buildResultList(
                    tokens,
                    items,
                    showProviderBadge: activeTab == null,
                  );

        if (isWide) {
          return Row(
            key: const ValueKey<String>('online_sub_wide_layout'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SizedBox(
                width: 168,
                child: _buildVerticalProviderRail(tokens),
              ),
              VerticalDivider(
                width: 17,
                thickness: 1,
                color: tokens.borderSubtle,
              ),
              Expanded(child: contentPane),
            ],
          );
        }

        return Column(
          key: const ValueKey<String>('online_sub_narrow_layout'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SizedBox(
              height: 40,
              child: _buildHorizontalProviderStrip(tokens),
            ),
            const SizedBox(height: 8),
            Expanded(child: contentPane),
          ],
        );
      },
    );
  }

  Widget _buildVerticalProviderRail(EchoStyleTokens tokens) {
    final allCount = _allAggregatedItems().length;
    return ListView(
      children: <Widget>[
        _ProviderRailItem(
          key: const ValueKey<String>('online_sub_tab_all'),
          tokens: tokens,
          label: '全部',
          selected: _selectedTabId == _allTabKey,
          count: allCount,
          loading: _searching,
          hasError: false,
          onTap: () => setState(() => _selectedTabId = _allTabKey),
        ),
        const SizedBox(height: 4),
        for (final tab in _tabStates) ...<Widget>[
          _ProviderRailItem(
            key: ValueKey<String>('online_sub_tab_${tab.instanceId}'),
            tokens: tokens,
            label: tab.displayName,
            selected: _selectedTabId == tab.instanceId,
            count: tab.items.length,
            loading: tab.status == _ProviderTabStatus.loading,
            hasError: tab.status == _ProviderTabStatus.error,
            onTap: () => setState(() => _selectedTabId = tab.instanceId),
          ),
          const SizedBox(height: 4),
        ],
      ],
    );
  }

  Widget _buildHorizontalProviderStrip(EchoStyleTokens tokens) {
    final allCount = _allAggregatedItems().length;
    return ListView(
      scrollDirection: Axis.horizontal,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ChoiceChip(
            key: const ValueKey<String>('online_sub_tab_all'),
            label: Text('全部 ($allCount)'),
            selected: _selectedTabId == _allTabKey,
            onSelected: (_) => setState(() => _selectedTabId = _allTabKey),
          ),
        ),
        for (final tab in _tabStates)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(
              key: ValueKey<String>('online_sub_tab_${tab.instanceId}'),
              label: Text(
                tab.status == _ProviderTabStatus.loading
                    ? '${tab.displayName} ...'
                    : tab.status == _ProviderTabStatus.error
                        ? '${tab.displayName} !'
                        : '${tab.displayName} (${tab.items.length})',
              ),
              selected: _selectedTabId == tab.instanceId,
              onSelected: (_) =>
                  setState(() => _selectedTabId = tab.instanceId),
            ),
          ),
      ],
    );
  }

  Widget _buildProviderErrorPane(
    EchoStyleTokens tokens,
    _ProviderTabState tab,
  ) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            tab.error?.message ?? '该供应商暂不可用',
            textAlign: TextAlign.center,
            style: TextStyle(color: tokens.danger, fontSize: 13),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            key: ValueKey<String>('online_sub_retry_${tab.instanceId}'),
            onPressed: () => _retrySingleProvider(tab),
            child: const Text('重试该供应商'),
          ),
        ],
      ),
    );
  }

  Widget _buildResultList(
    EchoStyleTokens tokens,
    List<OnlineSubtitleCandidate> items, {
    required bool showProviderBadge,
  }) {
    if (_searching && items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              '未找到匹配的在线字幕，请尝试调整搜索词或语言过滤',
              textAlign: TextAlign.center,
              style: TextStyle(color: tokens.textSecondary),
            ),
            if (widget.onRequestAiSubtitles != null) ...<Widget>[
              const SizedBox(height: 12),
              FilledButton(
                key: const ValueKey<String>('online_sub_empty_ai_cta'),
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onRequestAiSubtitles?.call();
                },
                child: const Text('使用 AI 生成字幕'),
              ),
            ],
          ],
        ),
      );
    }

    return ListView.separated(
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (_, idx) {
        final item = items[idx];
        final busy = _bindingCandidateId == item.id;
        final parts = <String>[
          if (showProviderBadge) _providerLabel(item),
          item.language,
          item.format.toUpperCase(),
          if (item.matchHint != null && item.matchHint!.isNotEmpty)
            item.matchHint!,
          if (item.downloadCount > 0) '${item.downloadCount} 次下载',
        ];
        return Card(
          child: ListTile(
            title: Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              parts.join(' · '),
              style: TextStyle(color: tokens.textSecondary, fontSize: 11.5),
            ),
            trailing: FilledButton(
              key: ValueKey<String>('online_sub_bind_${item.id}'),
              onPressed:
                  _bindingCandidateId != null ? null : () => _downloadAndBind(item),
              child: Text(busy ? '绑定中...' : '下载绑定'),
            ),
          ),
        );
      },
    );
  }
}

class _ProviderRailItem extends StatelessWidget {
  const _ProviderRailItem({
    super.key,
    required this.tokens,
    required this.label,
    required this.selected,
    required this.count,
    required this.loading,
    required this.hasError,
    required this.onTap,
  });

  final EchoStyleTokens tokens;
  final String label;
  final bool selected;
  final int count;
  final bool loading;
  final bool hasError;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? tokens.bgElevated : Colors.transparent,
      borderRadius: BorderRadius.circular(tokens.cardRadius * 0.65),
      child: InkWell(
        borderRadius: BorderRadius.circular(tokens.cardRadius * 0.65),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? tokens.accentPrimary : tokens.textPrimary,
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              if (loading)
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 1.8),
                )
              else if (hasError)
                Icon(Icons.error_outline, size: 14, color: tokens.danger)
              else
                Text(
                  '$count',
                  style: TextStyle(
                    color: tokens.textSecondary,
                    fontSize: 11.5,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ZipSubtitlePickerDialog extends StatelessWidget {
  const _ZipSubtitlePickerDialog({required this.entries});

  final List<ExtractedSubtitleEntry> entries;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return AlertDialog(
      backgroundColor: tokens.bgSurface,
      title: const Text('选择 ZIP 包内的字幕文件'),
      content: SizedBox(
        width: 440,
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: entries.length,
          separatorBuilder: (_, __) => const SizedBox(height: 4),
          itemBuilder: (_, idx) {
            final entry = entries[idx];
            final kb = (entry.bytes.length / 1024).toStringAsFixed(1);
            return ListTile(
              key: ValueKey<String>('zip_entry_$idx'),
              title: Text(
                entry.fileName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${entry.format.toUpperCase()} · ${kb}KB${entry.isRecommended ? ' · 推荐' : ''}',
                style: TextStyle(
                  color: entry.isRecommended
                      ? tokens.accentAcoustic
                      : tokens.textSecondary,
                  fontSize: 11.5,
                ),
              ),
              onTap: () => Navigator.of(context).pop(entry),
            );
          },
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
      ],
    );
  }
}
