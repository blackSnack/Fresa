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
  List<String> warnings = const <String>[];
  EchoError? error;

  String get instanceId => provider.instance.instanceId;
  String get displayName => provider.instance.displayName;
}

/// Responsive, concurrent multi-provider online subtitle search dialog.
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
  String? _selectedLanguage;
  String? _osdbHash;
  int? _fileSizeBytes;

  bool _initializing = true;
  bool _needsKeylessConsent = false;
  bool _consentOsv3 = true;

  bool _searching = false;
  bool _hasSearched = false;
  String? _bindingCandidateId;
  String _bindingStage = '';
  double? _bindingProgress;
  String _selectedTabId = _allTabKey;
  String? _inlineNotice;
  bool _inlineNoticeIsError = false;

  final List<_ProviderTabState> _tabStates = <_ProviderTabState>[];
  String? _resolvedImdbId;
  String _lastResolvedTitle = '';
  CancelToken? _searchCancelToken;
  CancelToken? _downloadCancelToken;
  CancelToken? _activeSelectionToken;
  NavigatorState? _activeSelectionNavigator;
  Route<dynamic>? _activeSelectionRoute;
  final Set<CancelToken> _retryCancelTokens = <CancelToken>{};
  StreamSubscription<ProviderSearchEvent>? _searchSub;

  @override
  void initState() {
    super.initState();
    _targetSlot = widget.initialSlot;
    _selectedLanguage =
        widget.initialSlot == SubtitleSlot.secondaryNative ? 'zh' : 'en';
    final parsed = MediaTitleParser.parse(widget.initialQuery);
    final initialText = _composeReadableInitialQuery(parsed, widget.initialQuery);
    _queryController = TextEditingController(text: initialText);
    unawaited(_bootstrap());
  }

  static String _composeReadableInitialQuery(
    ParsedMediaQuery parsed,
    String raw,
  ) {
    final base = parsed.cleanedTitle.trim();
    if (base.isEmpty) return raw.trim();
    if (parsed.season != null && parsed.episode != null) {
      final s = parsed.season.toString().padLeft(2, '0');
      final e = parsed.episode.toString().padLeft(2, '0');
      return '$base S${s}E$e';
    }
    return base;
  }

  @override
  void didUpdateWidget(covariant OnlineSubtitleSearchDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaId != widget.mediaId ||
        !identical(oldWidget.repository.db, widget.repository.db)) {
      _cancelPendingInteractions(
        'media or library changed',
        deferDialogDismiss: true,
      );
      _bindingCandidateId = null;
      _bindingStage = '';
      _bindingProgress = null;
      _osdbHash = null;
      _fileSizeBytes = null;
      _resolvedImdbId = null;
      _lastResolvedTitle = '';
      _searching = false;
    }
  }

  @override
  void dispose() {
    _cancelPendingInteractions('dialog disposed', deferDialogDismiss: true);
    _queryController.dispose();
    super.dispose();
  }

  void _registerSelectionDialog(BuildContext dialogContext, CancelToken token) {
    final nav = Navigator.of(dialogContext);
    final route = ModalRoute.of(dialogContext);
    if (token.isCancelled || !mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route != null && route.isActive && nav.mounted) {
          if (route.isCurrent) {
            nav.pop();
          } else {
            nav.removeRoute(route);
          }
        }
      });
      return;
    }
    _activeSelectionToken = token;
    _activeSelectionNavigator = nav;
    _activeSelectionRoute = route;
  }

  void _clearSelectionDialog(CancelToken token) {
    if (_activeSelectionToken == token) {
      _activeSelectionToken = null;
      _activeSelectionNavigator = null;
      _activeSelectionRoute = null;
    }
  }

  void _dismissActiveSelectionDialog({bool deferToPostFrame = false}) {
    final route = _activeSelectionRoute;
    final nav = _activeSelectionNavigator;
    _activeSelectionToken = null;
    _activeSelectionNavigator = null;
    _activeSelectionRoute = null;
    if (route == null || nav == null || !route.isActive || !nav.mounted) {
      return;
    }
    void doRemove() {
      if (!route.isActive || !nav.mounted) return;
      if (route.isCurrent) {
        nav.pop();
      } else {
        nav.removeRoute(route);
      }
    }

    if (deferToPostFrame) {
      WidgetsBinding.instance.addPostFrameCallback((_) => doRemove());
    } else {
      doRemove();
    }
  }

  void _cancelPendingInteractions(
    String reason, {
    bool deferDialogDismiss = false,
  }) {
    _searchCancelToken?.cancel(reason);
    _searchCancelToken = null;
    _downloadCancelToken?.cancel(reason);
    _downloadCancelToken = null;
    for (final retryToken in _retryCancelTokens) {
      retryToken.cancel(reason);
    }
    _retryCancelTokens.clear();
    unawaited(_searchSub?.cancel());
    _searchSub = null;
    _dismissActiveSelectionDialog(deferToPostFrame: deferDialogDismiss);
  }

  static String _normalizeSubtitleLanguageCode(String raw) {
    final normalized = raw.trim().toLowerCase().replaceAll('_', '-');
    if (normalized.isEmpty ||
        normalized == 'unknown' ||
        normalized == 'und') {
      return 'und';
    }
    return normalized;
  }

  ServiceProviderStore? _resolveStore() =>
      widget.providerStore ?? ref.read(playerServiceProviderStoreProvider);

  ServiceProviderRegistry _resolveRegistry() =>
      widget.providerRegistry ?? ref.read(playerServiceProviderRegistryProvider);

  SubtitleSearchAggregator _resolveAggregator() =>
      widget.aggregator ?? ref.read(playerSubtitleSearchAggregatorProvider);

  Future<void> _bootstrap() async {
    final store = _resolveStore();
    if (store == null) {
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
    final bootstrapMediaId = widget.mediaId;
    final hasher = ref.read(playerComputeOsdbHashProvider);
    if (hasher != null && widget.sourceUri.trim().isNotEmpty) {
      try {
        final computed = await hasher(
          bootstrapMediaId,
          widget.sourceScheme,
          widget.sourceUri,
        );
        if (mounted && widget.mediaId == bootstrapMediaId) {
          _osdbHash = computed.hash;
          _fileSizeBytes = computed.fileSize;
        }
      } catch (_) {
        // Optional enhancement; never blocks keyword search.
      }
    }

    // Auto-search immediately when providers are ready and query is pre-filled.
    if (mounted &&
        !_needsKeylessConsent &&
        _tabStates.isNotEmpty &&
        _queryController.text.trim().isNotEmpty) {
      await _search();
    }
  }

  Future<void> _confirmKeylessConsent() async {
    final store = _resolveStore();
    if (store == null) return;
    final toEnable = <String>[
      if (_consentOsv3) 'builtin_sub_osv3',
    ];
    await store.grantKeylessSubtitleConsent(enableInstanceIds: toEnable);
    await _bootstrap();
  }

  SubtitleSearchQuery _buildQuery() {
    final rawText = _queryController.text.trim();
    final parsed = MediaTitleParser.parse(rawText);
    final cleanTitle =
        parsed.cleanedTitle.isNotEmpty ? parsed.cleanedTitle : rawText;
    if (cleanTitle.toLowerCase() != _lastResolvedTitle) {
      _resolvedImdbId = null;
      _lastResolvedTitle = cleanTitle.toLowerCase();
    }
    return SubtitleSearchQuery(
      rawQuery: rawText,
      cleanedTitle: cleanTitle,
      fallbackQueries: parsed.fallbackQueries,
      season: parsed.season,
      episode: parsed.episode,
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
        _inlineNotice = '请输入剧名或影片关键词';
        _inlineNoticeIsError = true;
      });
      return;
    }

    _searchCancelToken?.cancel();
    final prevSub = _searchSub;
    _searchSub = null;
    if (prevSub != null) {
      unawaited(prevSub.cancel());
    }
    if (!mounted) return;
    final token = CancelToken();
    _searchCancelToken = token;

    if (_tabStates.isEmpty) {
      setState(() {
        _hasSearched = true;
        _inlineNotice = '尚未开启任何字幕供应商，请先前往「设置 → 字幕 → 字幕供应商」开启';
        _inlineNoticeIsError = true;
      });
      return;
    }

    setState(() {
      _searching = true;
      _hasSearched = true;
      _inlineNotice = null;
      _inlineNoticeIsError = false;
      for (final st in _tabStates) {
        st.status = _ProviderTabStatus.loading;
        st.items = const <OnlineSubtitleCandidate>[];
        st.warnings = const <String>[];
        st.error = null;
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
                st.warnings = List<String>.unmodifiable(result.warnings);
                st.error = null;
              }
            case ProviderSearchFailed(:final instanceId, :final error):
              final st = _findTab(instanceId);
              if (st != null) {
                st.status = _ProviderTabStatus.error;
                st.warnings = const <String>[];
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
    _retryCancelTokens.add(token);
    setState(() {
      tab.status = _ProviderTabStatus.loading;
      tab.warnings = const <String>[];
      tab.error = null;
    });
    try {
      final event = await _resolveAggregator().retryProvider(
        provider: tab.provider,
        query: _buildQuery(),
        cancelToken: token,
      );
      if (!mounted || token.isCancelled) return;
      setState(() {
        if (event is ProviderSearchSucceeded) {
          tab.status = _ProviderTabStatus.loaded;
          tab.items = event.result.items;
          tab.warnings = List<String>.unmodifiable(event.result.warnings);
          tab.error = null;
        } else if (event is ProviderSearchFailed) {
          tab.status = _ProviderTabStatus.error;
          tab.warnings = const <String>[];
          tab.error = event.error;
        }
      });
    } finally {
      _retryCancelTokens.remove(token);
    }
  }

  _ProviderTabState? _findTab(String instanceId) {
    for (final st in _tabStates) {
      if (st.instanceId == instanceId) return st;
    }
    return null;
  }

  List<OnlineSubtitleCandidate> _allAggregatedItems() {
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

  List<String> _warningsForTab(_ProviderTabState? activeTab) {
    final source = activeTab == null ? _tabStates : <_ProviderTabState>[activeTab];
    final seen = <String>{};
    final out = <String>[];
    for (final tab in source) {
      for (final raw in tab.warnings) {
        final trimmed = raw.trim();
        if (trimmed.isNotEmpty && seen.add(trimmed)) {
          out.add(trimmed);
        }
      }
    }
    return out;
  }

  void _cancelActiveDownload() {
    _downloadCancelToken?.cancel('user cancelled');
    _downloadCancelToken = null;
    _dismissActiveSelectionDialog();
    if (mounted) {
      setState(() {
        _bindingCandidateId = null;
        _bindingStage = '';
        _bindingProgress = null;
      });
    }
  }

  Future<void> _downloadAndBind(OnlineSubtitleCandidate item) async {
    // Allow switching immediately by cancelling any slow in-flight download.
    _downloadCancelToken?.cancel('switched candidate');
    _dismissActiveSelectionDialog();
    final token = CancelToken();
    _downloadCancelToken = token;

    setState(() {
      _bindingCandidateId = item.id;
      _bindingStage = '下载中...';
      _bindingProgress = null;
      _inlineNotice = null;
      _inlineNoticeIsError = false;
    });

    Result<OnlineSubtitleDownloadResponse, EchoError> dlRes;
    try {
      final tab = _findTab(item.instanceId);
      if (tab == null) {
        setState(() {
          _bindingCandidateId = null;
          _bindingStage = '';
          _inlineNotice = '找不到对应字幕供应商';
          _inlineNoticeIsError = true;
        });
        return;
      }
      dlRes = await tab.provider
          .download(item, cancelToken: token)
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      token.cancel('download timeout');
      if (!mounted || _downloadCancelToken != token) return;
      setState(() {
        _bindingCandidateId = null;
        _bindingStage = '';
        _inlineNotice = '下载超时，请重试或换一条字幕';
        _inlineNoticeIsError = true;
      });
      return;
    } catch (e) {
      token.cancel('download error');
      if (!mounted || _downloadCancelToken != token) return;
      setState(() {
        _bindingCandidateId = null;
        _bindingStage = '';
        _inlineNotice = '下载字幕失败：$e';
        _inlineNoticeIsError = true;
      });
      return;
    }

    if (!mounted || token.isCancelled) return;
    if (dlRes.isErr) {
      setState(() {
        _bindingCandidateId = null;
        _bindingStage = '';
        _inlineNotice = dlRes.errorOrNull!.message;
        _inlineNoticeIsError = true;
      });
      return;
    }

    // Track free-tier download quota decrement (or authoritative server remaining).
    final store = _resolveStore();
    final tab = _findTab(item.instanceId);
    final dlMeta = dlRes.valueOrNull!;
    if (store != null && tab != null) {
      await ProviderQuotaTracker(db: store.db).recordDownload(
        tab.provider.instance,
        serverRemaining: dlMeta.quotaRemaining,
        serverResetAtMs: dlMeta.quotaResetAtMs,
      );
    }

    if (!mounted || token.isCancelled) return;
    setState(() => _bindingStage = '解析中...');
    final dl = dlRes.valueOrNull!;
    final parsedQuery = MediaTitleParser.parse(_queryController.text.trim());
    final extractedRes = await SubtitleArchiveExtractor.extract(
      bytes: dl.bytes,
      fileName: dl.fileName,
      preferredLanguage: _selectedLanguage,
      season: parsedQuery.season,
      episode: parsedQuery.episode,
    );
    if (!mounted || token.isCancelled) return;
    if (extractedRes.isErr) {
      setState(() {
        _bindingCandidateId = null;
        _bindingStage = '';
        _inlineNotice = extractedRes.errorOrNull!.message;
        _inlineNoticeIsError = true;
      });
      return;
    }

    final entries = extractedRes.valueOrNull!;
    ExtractedSubtitleEntry chosen = entries.first;
    if (entries.length > 1) {
      setState(() {
        _bindingStage = '等待选择文件';
        _bindingProgress = 0.7;
      });
      final picked = await showDialog<ExtractedSubtitleEntry>(
        context: context,
        useRootNavigator: false,
        builder: (ctx) {
          _registerSelectionDialog(ctx, token);
          return _ZipSubtitlePickerDialog(entries: entries);
        },
      );
      _clearSelectionDialog(token);
      if (!mounted || token.isCancelled) return;
      if (picked == null) {
        if (_downloadCancelToken == token) {
          _downloadCancelToken = null;
          setState(() {
            _bindingCandidateId = null;
            _bindingStage = '';
            _bindingProgress = null;
          });
        }
        return;
      }
      chosen = picked;
    }

    final decoded = EncodingDetector.detectAndDecode(chosen.bytes);
    if (decoded.isErr) {
      if (_downloadCancelToken == token) {
        _downloadCancelToken = null;
        setState(() {
          _bindingCandidateId = null;
          _bindingStage = '';
          _bindingProgress = null;
          _inlineNotice = decoded.errorOrNull!.message;
          _inlineNoticeIsError = true;
        });
      }
      return;
    }

    final parsed = FormatParser.parse(
      rawText: decoded.valueOrNull!.text,
      fileName: chosen.fileName,
      rawBytes: chosen.bytes,
    );
    if (parsed.isErr) {
      if (_downloadCancelToken == token) {
        _downloadCancelToken = null;
        setState(() {
          _bindingCandidateId = null;
          _bindingStage = '';
          _bindingProgress = null;
          _inlineNotice = parsed.errorOrNull!.message;
          _inlineNoticeIsError = true;
        });
      }
      return;
    }

    final normalized = SubtitleNormalizer.normalize(parsed.valueOrNull!);
    var splitBilingual = false;
    if (_targetSlot == SubtitleSlot.primaryTarget) {
      final split = SubtitleNormalizer.detectAndSplitBilingual(normalized);
      if (split.isBilingualDetected && mounted) {
        setState(() {
          _bindingStage = '等待确认双语处理';
          _bindingProgress = 0.85;
        });
        final confirmSplit = await showDialog<bool>(
          context: context,
          useRootNavigator: false,
          builder: (ctx) {
            _registerSelectionDialog(ctx, token);
            return AlertDialog(
              title: const Text('检测到双语字幕'),
              content: const Text('是否拆分为「主轨 + 副轨」？'),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('仅作单轨'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('拆分双轨'),
                ),
              ],
            );
          },
        );
        _clearSelectionDialog(token);
        if (!mounted || token.isCancelled) return;
        if (confirmSplit == null) {
          if (_downloadCancelToken == token) {
            _downloadCancelToken = null;
            setState(() {
              _bindingCandidateId = null;
              _bindingStage = '';
              _bindingProgress = null;
            });
          }
          return;
        }
        splitBilingual = confirmSplit;
      }
    }

    setState(() => _bindingStage = '绑定中...');
    final langCode = _normalizeSubtitleLanguageCode(item.language);
    final displayFileName = chosen.fileName.trim().isNotEmpty &&
            !RegExp(r'^\d+\.srt$').hasMatch(chosen.fileName.trim())
        ? chosen.fileName
        : '${item.title}.${chosen.format}';

    final bindRes = await widget.repository.bindLocalSubtitle(
      mediaId: widget.mediaId,
      slot: _targetSlot,
      languageCode: langCode,
      bytes: chosen.bytes,
      fileName: displayFileName,
      splitBilingual: splitBilingual,
      originType: SubtitleOriginType.onlineDl,
    );
    if (!mounted || token.isCancelled) return;
    if (_downloadCancelToken == token) {
      _downloadCancelToken = null;
    }
    bindRes.fold(
      onOk: (aligned) {
        widget.onBound(aligned);
        Navigator.of(context).pop(aligned);
      },
      onErr: (err) => setState(() {
        _bindingCandidateId = null;
        _bindingStage = '';
        _bindingProgress = null;
        _inlineNotice = err.message;
        _inlineNoticeIsError = true;
      }),
    );
  }

  void _selectSlot(SubtitleSlot slot) {
    if (_targetSlot == slot) return;
    setState(() {
      _targetSlot = slot;
      if (slot == SubtitleSlot.secondaryNative && _selectedLanguage == 'en') {
        _selectedLanguage = 'zh';
      } else if (slot == SubtitleSlot.primaryTarget &&
          _selectedLanguage == 'zh') {
        _selectedLanguage = 'en';
      }
    });
    if (_hasSearched) {
      unawaited(_search());
    }
  }

  void _selectLanguage(String? langCode) {
    if (_selectedLanguage == langCode) return;
    setState(() => _selectedLanguage = langCode);
    if (_queryController.text.trim().isNotEmpty && _tabStates.isNotEmpty) {
      unawaited(_search());
    }
  }

  String _providerLabel(OnlineSubtitleCandidate item) {
    if (item.providerLabel.trim().isNotEmpty) return item.providerLabel;
    return switch (item.provider) {
      'opensubtitles' || 'opensubtitles_public' => 'OpenSubtitles',
      'subdl' => 'SubDL',
      'assrt' => 'Assrt',
      _ => item.provider,
    };
  }

  static String _languageLabel(String code) {
    return switch (code.trim().toLowerCase()) {
      '' || 'und' || 'unknown' => '未知语种',
      'en' => '英语',
      'zh' => '中文',
      'ja' => '日语',
      'ko' => '韩语',
      'fr' => '法语',
      'de' => '德语',
      'es' => '西班牙语',
      'ru' => '俄语',
      'pt' => '葡萄牙语',
      'it' => '意大利语',
      _ => code.toUpperCase(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Dialog(
      backgroundColor: tokens.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        side: tokens.subtleBorderSide,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 620),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              EchoModalHeader(
                title: '在线检索字幕',
                centered: false,
                closeKey: const ValueKey<String>('online_sub_close_btn'),
                onClose: () => Navigator.of(context).pop(),
              ),
              const SizedBox(height: 10),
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
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          key: const ValueKey<String>('online_sub_consent_view'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '开启免费字幕源',
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '开启后将向所选字幕服务发送片名以匹配字幕，随时可在「设置 → 字幕」调整或添加其他供应商。',
              style: TextStyle(
                color: tokens.textSecondary,
                fontSize: 12.5,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 14),
            EchoSectionCard(
              child: CheckboxListTile(
                key: const ValueKey<String>('consent_osv3_checkbox'),
                value: _consentOsv3,
                onChanged: (v) => setState(() => _consentOsv3 = v ?? false),
                title: const Text('OpenSubtitles'),
                subtitle: Text(
                  '免费可用',
                  style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                TextButton(
                  key: const ValueKey<String>('consent_decline_btn'),
                  onPressed: () => setState(() {
                    _needsKeylessConsent = false;
                    _inlineNotice = '可在「设置 → 字幕 → 字幕供应商」中启用或添加字幕源';
                    _inlineNoticeIsError = false;
                  }),
                  child: const Text('暂不开启'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const ValueKey<String>('consent_accept_btn'),
                  onPressed: _consentOsv3 ? _confirmKeylessConsent : null,
                  child: const Text('同意并启用'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchWorkspace(EchoStyleTokens tokens) {
    const langs = <(String? code, String label)>[
      (null, '全部'),
      ('en', '英语'),
      ('zh', '中文'),
      ('ja', '日语'),
      ('ko', '韩语'),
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
                  hintText: '输入剧名或片名（如 Shameless US S01E01）',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const ValueKey<String>('online_sub_search_btn'),
              onPressed: _searching ? null : _search,
              child: Text(_searching ? '搜索中...' : '搜索'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            // Target slot segmented pill (visually distinct from language filter)
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: tokens.bgElevated,
                borderRadius: BorderRadius.circular(tokens.pillRadius),
                border: Border.fromBorderSide(tokens.subtleBorderSide),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _SlotSegmentChip(
                    key: const ValueKey<String>('online_sub_slot_primary'),
                    label: '绑定主轨',
                    selected: _targetSlot == SubtitleSlot.primaryTarget,
                    onTap: () => _selectSlot(SubtitleSlot.primaryTarget),
                  ),
                  _SlotSegmentChip(
                    key: const ValueKey<String>('online_sub_slot_secondary'),
                    label: '绑定副轨',
                    selected: _targetSlot == SubtitleSlot.secondaryNative,
                    onTap: () => _selectSlot(SubtitleSlot.secondaryNative),
                  ),
                ],
              ),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final item in langs)
                  ChoiceChip(
                    key: ValueKey<String>('online_sub_lang_${item.$1 ?? 'all'}'),
                    label: Text(item.$2),
                    selected: _selectedLanguage == item.$1,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => _selectLanguage(item.$1),
                  ),
              ],
            ),
          ],
        ),
        if (_inlineNotice != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            _inlineNotice!,
            style: TextStyle(
              color: _inlineNoticeIsError ? tokens.danger : tokens.textSecondary,
              fontSize: 12,
            ),
          ),
        ],
        const SizedBox(height: 10),
        Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
        const SizedBox(height: 10),
        Expanded(
          child: !_hasSearched
              ? Center(
                  child: Text(
                    '输入关键词后点击搜索',
                    style: TextStyle(color: tokens.textSecondary, fontSize: 13),
                  ),
                )
              : _buildResponsiveTabbedResults(tokens),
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
        final items =
            activeTab == null ? _allAggregatedItems() : activeTab.items;
        final warnings = _warningsForTab(activeTab);

        final resultsPane = activeTab != null &&
                activeTab.status == _ProviderTabStatus.error
            ? _buildProviderErrorPane(tokens, activeTab)
            : activeTab != null &&
                    activeTab.status == _ProviderTabStatus.loading
                ? const Center(child: CircularProgressIndicator())
                : _buildResultList(
                    tokens,
                    items,
                    warnings: warnings,
                    showProviderBadge: activeTab == null,
                  );

        final contentPane = warnings.isEmpty || items.isEmpty
            ? resultsPane
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _buildWarningsBanner(tokens, warnings),
                  const SizedBox(height: 8),
                  Expanded(child: resultsPane),
                ],
              );

        if (isWide) {
          return Row(
            key: const ValueKey<String>('online_sub_wide_layout'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SizedBox(
                width: 156,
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
              height: 38,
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
            visualDensity: VisualDensity.compact,
            onSelected: (_) => setState(() => _selectedTabId = _allTabKey),
          ),
        ),
        for (final tab in _tabStates)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(
              key: ValueKey<String>('online_sub_tab_${tab.instanceId}'),
              visualDensity: VisualDensity.compact,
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
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }

  Widget _buildWarningsBanner(EchoStyleTokens tokens, List<String> warnings) {
    return Container(
      key: const ValueKey<String>('online_sub_warnings_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.bgElevated,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        border: Border.fromBorderSide(
          BorderSide(
            color: tokens.accentPrimary.withValues(alpha: 0.45),
            width: tokens.borderWidth,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (var i = 0; i < warnings.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  Icons.info_outline,
                  size: 14,
                  color: tokens.accentPrimary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    warnings[i],
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildResultList(
    EchoStyleTokens tokens,
    List<OnlineSubtitleCandidate> items, {
    List<String> warnings = const <String>[],
    required bool showProviderBadge,
  }) {
    if (_searching && items.isEmpty) {
      if (warnings.isEmpty) {
        return const Center(child: CircularProgressIndicator());
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _buildWarningsBanner(tokens, warnings),
          const Expanded(child: Center(child: CircularProgressIndicator())),
        ],
      );
    }
    if (items.isEmpty) {
      final hasLangFilter = _selectedLanguage != null;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (warnings.isNotEmpty) ...<Widget>[
              _buildWarningsBanner(tokens, warnings),
              const SizedBox(height: 12),
            ],
            Text(
              hasLangFilter
                  ? '当前源暂无${_languageLabel(_selectedLanguage!)}字幕，可切换「全部」或配置更多字幕源'
                  : '未找到匹配字幕，可调整关键词或使用 AI 生成字幕',
              textAlign: TextAlign.center,
              style: TextStyle(color: tokens.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: <Widget>[
                if (hasLangFilter)
                  OutlinedButton(
                    onPressed: () => _selectLanguage(null),
                    child: const Text('查看全部语言'),
                  ),
                if (widget.onRequestAiSubtitles != null)
                  FilledButton(
                    key: const ValueKey<String>('online_sub_empty_ai_cta'),
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onRequestAiSubtitles?.call();
                    },
                    child: const Text('AI 生成字幕'),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (_, idx) {
        final item = items[idx];
        final isDownloadingThis = _bindingCandidateId == item.id;
        final parts = <String>[
          if (showProviderBadge) _providerLabel(item),
          _languageLabel(item.language),
          item.format.toUpperCase(),
          if (item.matchHint != null && item.matchHint!.isNotEmpty)
            item.matchHint!,
          if (item.downloadCount > 0) '${item.downloadCount} 次下载',
        ];
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: tokens.bgCanvas,
            borderRadius: BorderRadius.circular(tokens.controlRadius),
            border: Border.fromBorderSide(
              isDownloadingThis
                  ? BorderSide(
                      color: tokens.accentPrimary,
                      width: tokens.borderWidth,
                    )
                  : tokens.subtleBorderSide,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          item.title,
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
                          parts.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tokens.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (isDownloadingThis)
                    OutlinedButton(
                      key: ValueKey<String>('online_sub_cancel_${item.id}'),
                      onPressed: _cancelActiveDownload,
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: tokens.danger,
                      ),
                      child: const Text('取消'),
                    )
                  else
                    FilledButton(
                      key: ValueKey<String>('online_sub_bind_${item.id}'),
                      onPressed: () => _downloadAndBind(item),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      child: const Text('下载绑定'),
                    ),
                ],
              ),
              if (isDownloadingThis) ...<Widget>[
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(tokens.pillRadius),
                        child: LinearProgressIndicator(
                          value: _bindingProgress,
                          minHeight: 3,
                          color: tokens.accentPrimary,
                          backgroundColor: tokens.bgElevated,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      _bindingStage.isNotEmpty ? _bindingStage : '处理中...',
                      style: TextStyle(
                        color: tokens.accentPrimary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _SlotSegmentChip extends StatelessWidget {
  const _SlotSegmentChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Material(
      color: selected ? tokens.accentPrimary : tokens.bgElevated,
      borderRadius: BorderRadius.circular(tokens.pillRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? tokens.onAccentPrimary : tokens.textSecondary,
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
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
      color: selected ? tokens.bgElevated : tokens.bgSurface,
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      child: InkWell(
        borderRadius: BorderRadius.circular(tokens.controlRadius),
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
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: tokens.borderWidth * 1.5,
                  ),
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
    return Dialog(
      backgroundColor: tokens.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        side: tokens.subtleBorderSide,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 480),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              EchoModalHeader(
                title: '选择压缩包内的字幕',
                centered: false,
                onClose: () => Navigator.of(context).pop(),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: entries.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 4),
                  itemBuilder: (_, idx) {
                    final entry = entries[idx];
                    final kb = (entry.bytes.length / 1024).toStringAsFixed(1);
                    return ListTile(
                      key: ValueKey<String>('zip_entry_$idx'),
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(tokens.controlRadius),
                      ),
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
            ],
          ),
        ),
      ),
    );
  }
}
