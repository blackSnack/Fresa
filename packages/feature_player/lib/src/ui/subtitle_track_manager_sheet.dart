import 'dart:async';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/audio_track_session_controller.dart';
import '../application/player_providers.dart';
import '../application/player_subtitle_facades.dart';
import '../application/player_subtitle_ops.dart';
import '../application/subtitle_track_models.dart';
import 'online_subtitle_search_dialog.dart';

/// Unified bottom sheet for independent primary/secondary subtitle tracks:
/// - Mutually exclusive candidate toggles per slot
/// - Independent per-track delay adjustment (disabled when track unbound)
/// - Clean source actions (local file, online search, AI subtitles/translation)
class SubtitleTrackManagerSheet extends ConsumerStatefulWidget {
  const SubtitleTrackManagerSheet({
    super.key,
    required this.mediaId,
    required this.repository,
    required this.pickLocalSubtitle,
    required this.onTrackUpdated,
    this.embeddedTracks = const <EmbeddedSubtitleTrackInfo>[],
    this.initialSearchQuery = '',
    this.sourceScheme = 'local',
    this.sourceUri = '',
    this.httpHeaders,
    this.audioController,
    this.translationService,
    this.embeddedInDrawer = false,
    this.showOuterHeader = true,
    this.slotController,
    this.onDetailTitleChanged,
  });

  final String mediaId;
  final PlayerSubtitleTrackFacade repository;
  final LocalSubtitlePicker pickLocalSubtitle;
  final ValueChanged<AlignedSubtitleTrack> onTrackUpdated;
  final List<EmbeddedSubtitleTrackInfo> embeddedTracks;
  final String initialSearchQuery;
  final String sourceScheme;
  final String sourceUri;
  final Map<String, String>? httpHeaders;
  final AudioTrackSessionController? audioController;
  final PlayerSmartTranslationFacade? translationService;
  final bool embeddedInDrawer;
  final bool showOuterHeader;
  final ValueNotifier<SubtitleSlot?>? slotController;
  final ValueChanged<String?>? onDetailTitleChanged;

  @override
  ConsumerState<SubtitleTrackManagerSheet> createState() =>
      _SubtitleTrackManagerSheetState();
}

class _SubtitleTrackManagerSheetState
    extends ConsumerState<SubtitleTrackManagerSheet>
    with WidgetsBindingObserver {
  AlignedSubtitleTrack? _track;
  List<SubtitleTrackCandidate> _primaryCandidates =
      const <SubtitleTrackCandidate>[];
  List<SubtitleTrackCandidate> _secondaryCandidates =
      const <SubtitleTrackCandidate>[];
  List<ServiceProviderInstance> _aiProviders = const <ServiceProviderInstance>[];

  bool _loading = true;
  bool _translating = false;
  SubtitleSlot? _aligningSlot;
  double? _alignProgress;
  bool _isAppBackgrounded = false;
  ({String message, EchoToastTone tone})? _pendingResumeAlignToast;
  int _alignRunSeq = 0;
  VoidCallback? _dismissAlignToast;
  TaskProgress? _translateProgress;
  CancelToken? _translateCancelToken;
  CancelToken? _alignCancelToken;
  CancelToken? _importCancelToken;
  Route<Object?>? _activeSelectionDialogRoute;
  NavigatorState? _activeSelectionDialogNavigator;
  SubtitleSlot? _selectedSlot;

  String _selectedAiProviderId = 'local_asr';
  bool _userSelectedAiSource = false;
  String _selectedAiLang = 'en';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _selectedSlot = widget.slotController?.value;
    widget.slotController?.addListener(_handleExternalSlotChange);
    unawaited(_reload());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _isAppBackgrounded = false;
      final pending = _pendingResumeAlignToast;
      _pendingResumeAlignToast = null;
      if (pending != null && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _isAppBackgrounded) return;
          _showAlignToast(pending.message, tone: pending.tone);
        });
      }
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive) {
      _isAppBackgrounded = true;
    }
  }

  void _clearAlignToast() {
    _pendingResumeAlignToast = null;
    final dismiss = _dismissAlignToast;
    _dismissAlignToast = null;
    dismiss?.call();
  }

  void _showAlignToast(
    String message, {
    EchoToastTone tone = EchoToastTone.success,
  }) {
    if (!mounted) return;
    if (_isAppBackgrounded) {
      // Never lose a 5s auto-dismiss toast while the screen is locked or app
      // is backgrounded — surface it immediately upon AppLifecycleState.resumed.
      _pendingResumeAlignToast = (message: message, tone: tone);
      return;
    }
    _dismissAlignToast = showEchoToast(context, message, tone: tone);
  }

  void _handleExternalSlotChange() {
    final next = widget.slotController?.value;
    if (next == _selectedSlot || !mounted) return;
    setState(() {
      _selectedSlot = next;
    });
    if (next == null) {
      _clearAlignToast();
    }
    widget.onDetailTitleChanged?.call(
      next == null
          ? null
          : (next == SubtitleSlot.primaryTarget ? '主轨字幕' : '副轨字幕'),
    );
  }

  void _selectSlot(SubtitleSlot? slot) {
    setState(() {
      _selectedSlot = slot;
    });
    if (slot == null) {
      _clearAlignToast();
    }
    if (widget.slotController != null && widget.slotController!.value != slot) {
      widget.slotController!.value = slot;
    }
    widget.onDetailTitleChanged?.call(
      slot == null
          ? null
          : (slot == SubtitleSlot.primaryTarget ? '主轨字幕' : '副轨字幕'),
    );
  }

  void _registerSelectionDialog(BuildContext dialogContext) {
    _activeSelectionDialogNavigator = Navigator.of(dialogContext);
    _activeSelectionDialogRoute = ModalRoute.of(dialogContext);
  }

  void _clearSelectionDialog(Route<Object?>? route) {
    if (route == null || identical(_activeSelectionDialogRoute, route)) {
      _activeSelectionDialogRoute = null;
      _activeSelectionDialogNavigator = null;
    }
  }

  void _dismissActiveSelectionDialog() {
    final route = _activeSelectionDialogRoute;
    final navigator = _activeSelectionDialogNavigator;
    _activeSelectionDialogRoute = null;
    _activeSelectionDialogNavigator = null;
    if (route == null || navigator == null || !route.isActive) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!navigator.mounted || !route.isActive) return;
      if (route.isCurrent) {
        navigator.pop();
      } else {
        navigator.removeRoute(route);
      }
    });
  }

  @override
  void didUpdateWidget(covariant SubtitleTrackManagerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaId != widget.mediaId ||
        !identical(oldWidget.repository, widget.repository)) {
      _alignRunSeq++;
      _translateCancelToken?.cancel('media or library changed');
      _alignCancelToken?.cancel('media or library changed');
      _alignCancelToken = null;
      _importCancelToken?.cancel('media or library changed');
      _aligningSlot = null;
      _alignProgress = null;
      _clearAlignToast();
      _dismissActiveSelectionDialog();
      unawaited(_reload());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _alignRunSeq++;
    widget.slotController?.removeListener(_handleExternalSlotChange);
    _translateCancelToken?.cancel('sheet disposed');
    _alignCancelToken?.cancel('sheet disposed');
    _importCancelToken?.cancel('sheet disposed');
    _clearAlignToast();
    _dismissActiveSelectionDialog();
    super.dispose();
  }

  Future<void> _reload() async {
    final trackRes = await widget.repository.loadAlignedTrack(widget.mediaId);
    final pCandRes = await widget.repository.listSlotCandidates(
      mediaId: widget.mediaId,
      slot: SubtitleSlot.primaryTarget,
    );
    final sCandRes = await widget.repository.listSlotCandidates(
      mediaId: widget.mediaId,
      slot: SubtitleSlot.secondaryNative,
    );

    final aiProviders = await listEnabledTranslationProviders(
      ref.read(playerServiceProviderStoreProvider),
    );

    if (!mounted) return;
    trackRes.fold(
      onOk: (track) => setState(() {
        _track = track;
        _primaryCandidates =
            pCandRes.valueOrNull ?? const <SubtitleTrackCandidate>[];
        _secondaryCandidates =
            sCandRes.valueOrNull ?? const <SubtitleTrackCandidate>[];
        _aiProviders = aiProviders;
        if (!_userSelectedAiSource &&
            _selectedSlot == SubtitleSlot.secondaryNative &&
            aiProviders.isNotEmpty) {
          _selectedAiProviderId = aiProviders.first.instanceId;
        } else if (_selectedAiProviderId != 'local_asr' &&
            !aiProviders.any((p) => p.instanceId == _selectedAiProviderId)) {
          _selectedAiProviderId =
              aiProviders.isNotEmpty ? aiProviders.first.instanceId : 'local_asr';
          _userSelectedAiSource = false;
        }
        _loading = false;
      }),
      onErr: (error) {
        setState(() => _loading = false);
        showEchoToast(context, error.message, isError: true);
      },
    );
  }

  List<SubtitleTrackCandidate> _candidatesFor(SubtitleSlot slot) =>
      slot == SubtitleSlot.primaryTarget
          ? _primaryCandidates
          : _secondaryCandidates;

  int _offsetFor(SubtitleSlot slot) => slot == SubtitleSlot.primaryTarget
      ? (_track?.primaryOffsetMs ?? 0)
      : (_track?.secondaryOffsetMs ?? 0);

  int _segmentCountFor(SubtitleSlot slot) => slot == SubtitleSlot.primaryTarget
      ? (_track?.primarySegmentCount ?? 1)
      : (_track?.secondarySegmentCount ?? 1);

  double _scaleFor(SubtitleSlot slot) => slot == SubtitleSlot.primaryTarget
      ? (_track?.primaryScale ?? 1.0)
      : (_track?.secondaryScale ?? 1.0);

  bool _hasActiveTrack(SubtitleSlot slot) => slot == SubtitleSlot.primaryTarget
      ? (_track?.primaryBindingId != null)
      : (_track?.secondaryBindingId != null);

  bool get _isBuiltinDemoSource {
    final uri = widget.sourceUri.trim().toLowerCase();
    return widget.sourceScheme == 'asset' ||
        uri.startsWith('asset:///') ||
        uri.startsWith('assets/');
  }

  ({String? trackId, int delayMs, int gainDb}) _resolveActiveAudioParams() {
    final ctrlState = widget.audioController?.state;
    final ctrlConfig = ctrlState?.activeConfig;
    final providerConfig = ref.read(playerActiveAudioTrackConfigProvider);
    final effectiveConfig = ctrlConfig ?? providerConfig;
    return (
      trackId: effectiveConfig?.trackId ?? ctrlState?.activeTrackId,
      delayMs: effectiveConfig?.delayMs ?? 0,
      gainDb: effectiveConfig?.gainDb ?? 0,
    );
  }

  Future<void> _nudgeTrackOffset(SubtitleSlot slot, int deltaMs) async {
    if (!_hasActiveTrack(slot)) return;
    final current = _offsetFor(slot);
    final res = await widget.repository.updateTrackOffset(
      mediaId: widget.mediaId,
      slot: slot,
      offsetMs: current + deltaMs,
    );
    if (!mounted) return;
    res.fold(
      onOk: (updated) {
        _clearAlignToast();
        setState(() {
          _track = updated;
        });
        widget.onTrackUpdated(updated);
      },
      onErr: (error) => showEchoToast(context, error.message, isError: true),
    );
  }

  Future<void> _autoAlignSlot(
    SubtitleSlot slot, {
    bool silentOnUnsupported = false,
  }) async {
    if (_aligningSlot == slot) {
      _alignRunSeq++;
      _alignCancelToken?.cancel('user cancelled');
      _alignCancelToken = null;
      setState(() {
        _aligningSlot = null;
        _alignProgress = null;
      });
      _showAlignToast('已取消自动对齐', tone: EchoToastTone.warning);
      return;
    }
    if (!_hasActiveTrack(slot)) return;
    _alignCancelToken?.cancel('superseded');
    final token = CancelToken();
    final runSeq = ++_alignRunSeq;
    final targetMediaId = widget.mediaId;
    _alignCancelToken = token;

    bool isStale() =>
        !mounted ||
        token.isCancelled ||
        _alignRunSeq != runSeq ||
        widget.mediaId != targetMediaId;

    setState(() {
      _aligningSlot = slot;
      _alignProgress = null;
    });
    try {
      final extractor = ref.read(playerAudioEnvelopeExtractorProvider);
      if (extractor == null || widget.sourceUri.isEmpty) {
        if (!silentOnUnsupported && !isStale()) {
          _showAlignToast(
            '当前视频音频编码暂不支持自动对齐，请手动微调延迟',
            tone: EchoToastTone.error,
          );
        }
        return;
      }
      if (silentOnUnsupported && _isBuiltinDemoSource) {
        return;
      }

      final activeAudio = _resolveActiveAudioParams();
      int? mediaDurMs;
      try {
        final d = ref
            .read(playerMediaEngineProvider)
            .currentState
            .duration
            .inMilliseconds;
        if (d > 0) mediaDurMs = d;
      } catch (_) {
        // Standalone sheet harnesses may not wire playerMediaEngineProvider;
        // planAudioProbeWindows falls back cleanly to subtitle cue span.
      }
      final probePlan = widget.repository.planAudioProbeWindows(
        track: _track,
        slot: slot,
        mediaDurationMs: mediaDurMs,
      );
      final hasFallbackPlan = probePlan.fallback.isNotEmpty;
      final pass1Ceiling = hasFallbackPlan ? 0.80 : 0.95;
      void updateMonotonicProgress(double candidate) {
        if (isStale()) return;
        final cur = _alignProgress ?? 0.0;
        final next = candidate > cur ? candidate : cur;
        if (next > 0 && next != _alignProgress) {
          setState(() => _alignProgress = next);
        }
      }

      final envRes = await extractor.extractSpeechEnvelope(
        sourceUri: widget.sourceUri,
        maxDurationMs: 0,
        httpHeaders: widget.httpHeaders,
        audioTrackId: activeAudio.trackId,
        delayMs: activeAudio.delayMs,
        gainDb: activeAudio.gainDb,
        probeWindows: probePlan.primary,
        fallbackProbeWindows: probePlan.fallback,
        cancelToken: token,
        onProgress: (progress) {
          if (isStale() || progress.total <= 0) return;
          // Only display real determinate progress once actual units complete
          // (never fabricate fake progress or turn 0/N into a frozen arc).
          final frac = progress.isDone
              ? pass1Ceiling
              : (progress.completed > 0
                  ? (progress.fraction * pass1Ceiling).clamp(0.05, pass1Ceiling)
                  : 0.0);
          updateMonotonicProgress(frac);
        },
      );
      if (isStale()) return;
      if (envRes.isErr) {
        final msg = envRes.errorOrNull!.message;
        _showAlignToast(
          silentOnUnsupported ? '字幕已应用，自动对齐未完成：$msg' : msg,
          tone: silentOnUnsupported
              ? EchoToastTone.warning
              : EchoToastTone.error,
        );
        return;
      }

      final primaryEnv = envRes.valueOrNull!;
      var alignRes = await widget.repository.autoAlignTrackWithAudio(
        mediaId: targetMediaId,
        slot: slot,
        envelope: primaryEnv,
        cancelToken: token,
      );
      if (isStale()) return;

      // Pass-2 adaptive escalation: if Pass-1 primary sparse probes were
      // inconclusive due to heavy BGM / sparse speech and fallback anchors
      // were not yet extracted, probe ONLY the 2 fallback windows (~2s extra)
      // and combine all 5 windows without re-decoding Pass-1 windows (#263).
      if (alignRes.isErr &&
          alignRes.errorOrNull!.code == EchoErrorCode.invalidInput &&
          primaryEnv.isSparse &&
          hasFallbackPlan &&
          primaryEnv.probeWindows.length <= probePlan.primary.length) {
        final extraEnvRes = await extractor.extractSpeechEnvelope(
          sourceUri: widget.sourceUri,
          maxDurationMs: 0,
          httpHeaders: widget.httpHeaders,
          audioTrackId: activeAudio.trackId,
          delayMs: activeAudio.delayMs,
          gainDb: activeAudio.gainDb,
          probeWindows: probePlan.fallback,
          cancelToken: token,
          onProgress: (progress) {
            if (isStale() || progress.total <= 0) return;
            final span = 0.96 - pass1Ceiling;
            final frac = progress.isDone
                ? 0.96
                : (progress.completed > 0
                    ? (pass1Ceiling + progress.fraction * span)
                        .clamp(pass1Ceiling, 0.96)
                    : pass1Ceiling);
            updateMonotonicProgress(frac);
          },
        );
        if (isStale()) return;
        if (extraEnvRes.isOk) {
          final mergedEnv = widget.repository.mergeSparseEnvelopes(
            primaryEnv,
            extraEnvRes.valueOrNull!,
          );
          alignRes = await widget.repository.autoAlignTrackWithAudio(
            mediaId: targetMediaId,
            slot: slot,
            envelope: mergedEnv,
            cancelToken: token,
          );
          if (isStale()) return;
        }
      }

      if (alignRes.isErr) {
        final msg = alignRes.errorOrNull!.message;
        _showAlignToast(
          silentOnUnsupported ? '字幕已应用，自动对齐未完成：$msg' : msg,
          tone: silentOnUnsupported
              ? EchoToastTone.warning
              : EchoToastTone.error,
        );
        return;
      }

      final outcome = alignRes.valueOrNull!;
      final hasScale = (outcome.scale - 1.0).abs() > 0.0005;
      final msg = outcome.segmentCount > 1
          ? '已全片分段对齐（${outcome.segmentCount} 段${hasScale ? '，已校正帧率' : ''}）'
          : hasScale
              ? '已自动校正帧率并对齐音轨'
              : (outcome.appliedOffsetMs == 0
                  ? '当前字幕已与音轨对齐'
                  : '已自动对齐视频音频（${_formatDelay(outcome.appliedOffsetMs)}）');
      setState(() {
        _track = outcome.track;
      });
      widget.onTrackUpdated(outcome.track);
      _showAlignToast(msg, tone: EchoToastTone.success);
    } catch (e) {
      if (!isStale()) {
        _showAlignToast(
          silentOnUnsupported
              ? '字幕已应用，自动对齐未完成：$e'
              : '音频自动对齐失败：$e',
          tone: silentOnUnsupported
              ? EchoToastTone.warning
              : EchoToastTone.error,
        );
      }
    } finally {
      if (mounted && _alignRunSeq == runSeq) {
        _alignCancelToken = null;
        setState(() {
          _aligningSlot = null;
          _alignProgress = null;
        });
      }
    }
  }

  Future<void> _toggleCandidate(
    SubtitleSlot slot,
    SubtitleTrackCandidate candidate,
    bool enable,
  ) async {
    final res = enable
        ? await widget.repository.activateSlotCandidate(
            mediaId: widget.mediaId,
            slot: slot,
            candidateId: candidate.id,
          )
        : await widget.repository.deactivateSlot(
            mediaId: widget.mediaId,
            slot: slot,
          );
    if (!mounted) return;
    if (res.isErr) {
      showEchoToast(context, res.errorOrNull!.message, isError: true);
      return;
    }
    widget.onTrackUpdated(res.valueOrNull!);
    await _reload();
  }

  Future<void> _removeCandidate(
    SubtitleSlot slot,
    SubtitleTrackCandidate candidate,
  ) async {
    final res = await widget.repository.removeSlotCandidate(
      mediaId: widget.mediaId,
      slot: slot,
      candidateId: candidate.id,
    );
    if (!mounted) return;
    if (res.isErr) {
      showEchoToast(context, res.errorOrNull!.message, isError: true);
      return;
    }
    widget.onTrackUpdated(res.valueOrNull!);
    await _reload();
    if (mounted) {
      showEchoToast(context, '已移除「${candidate.label}」');
    }
  }

  Future<void> _importLocalSubtitle(SubtitleSlot targetSlot) async {
    _importCancelToken?.cancel('superseded');
    final token = CancelToken();
    _importCancelToken = token;
    final targetMediaId = widget.mediaId;
    final pick = await widget.pickLocalSubtitle();
    if (pick == null || !mounted || token.isCancelled || widget.mediaId != targetMediaId) {
      return;
    }

    final inspected = inspectLocalSubtitleFile(
      bytes: pick.bytes,
      fileName: pick.fileName,
    );
    if (inspected.isErr) {
      showEchoToast(context, inspected.errorOrNull!.message, isError: true);
      return;
    }

    var splitBilingual = false;
    if (targetSlot == SubtitleSlot.primaryTarget) {
      if (inspected.valueOrNull!.isBilingualDetected &&
          mounted &&
          !token.isCancelled) {
        Route<Object?>? dialogRoute;
        final confirmed = await showEchoModal<bool>(
          context: context,
          maxWidth: 380,
          useRootNavigator: false,
          builder: (dialogContext) {
            dialogRoute = ModalRoute.of(dialogContext);
            _registerSelectionDialog(dialogContext);
            final tokens = EchoStyleTokens.of(dialogContext);
            return SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    '检测到双语字幕',
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '是否自动拆分为「主轨 + 副轨」？',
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
                      TextButton(
                        key: const ValueKey<String>('bilingual_keep_single_btn'),
                        onPressed: () =>
                            Navigator.of(dialogContext).pop(false),
                        child: const Text('仅作单轨'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        key: const ValueKey<String>(
                          'bilingual_split_confirm_btn',
                        ),
                        onPressed: () =>
                            Navigator.of(dialogContext).pop(true),
                        child: const Text('拆分双轨'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
        _clearSelectionDialog(dialogRoute);
        if (!mounted || token.isCancelled || confirmed == null || widget.mediaId != targetMediaId) {
          return;
        }
        splitBilingual = confirmed;
      }
    }

    final inferredLanguage =
        ref.read(playerInferSubtitleLanguageProvider)(pick.fileName);
    final result = await widget.repository.bindLocalSubtitle(
      mediaId: targetMediaId,
      slot: targetSlot,
      languageCode: inferredLanguage,
      bytes: pick.bytes,
      fileName: pick.fileName,
      splitBilingual: splitBilingual,
    );
    if (!mounted || token.isCancelled || widget.mediaId != targetMediaId) return;
    if (result.isErr) {
      showEchoToast(context, result.errorOrNull!.message, isError: true);
      return;
    }
    widget.onTrackUpdated(result.valueOrNull!);
    await _reload();
    if (!mounted) return;
    showEchoToast(
      context,
      splitBilingual ? '已拆分并应用双轨字幕' : '已导入并应用本地字幕',
    );
    await _autoAlignSlot(targetSlot, silentOnUnsupported: true);
  }

  Future<void> _openOnlineSearch(SubtitleSlot slot) async {
    final bound = await showEchoModal<AlignedSubtitleTrack>(
      context: context,
      maxWidth: 760,
      maxHeightFactor: 0.90,
      builder: (_) => OnlineSubtitleSearchDialog(
        mediaId: widget.mediaId,
        repository: widget.repository,
        initialQuery: widget.initialSearchQuery,
        initialSlot: slot,
        sourceScheme: widget.sourceScheme,
        sourceUri: widget.sourceUri,
        onBound: (updated) {
          widget.onTrackUpdated(updated);
        },
      ),
    );
    if (!mounted || bound == null) return;
    await _reload();
    if (!mounted) return;
    showEchoToast(context, '已下载并应用在线字幕');
    await _autoAlignSlot(slot, silentOnUnsupported: true);
  }

  Future<void> _runSmartTranslation({
    required String targetLanguage,
    required String providerInstanceId,
  }) async {
    if (_translating) return;
    final PlayerSmartTranslationFacade service;
    if (widget.translationService != null) {
      service = widget.translationService!;
    } else {
      final resolved = await resolvePlayerSmartTranslationFacade(
        trackFacade: widget.repository,
        store: ref.read(playerServiceProviderStoreProvider),
        registry: ref.read(playerServiceProviderRegistryProvider),
        instanceId: providerInstanceId,
      );
      if (!mounted) return;
      if (resolved.isErr) {
        showEchoToast(context, resolved.errorOrNull!.message, isError: true);
        return;
      }
      service = resolved.valueOrNull!;
    }
    final token = CancelToken();
    _translateCancelToken = token;
    setState(() {
      _translating = true;
      _translateProgress = null;
    });
    final result = await service.translateMediaSecondaryTrack(
      mediaId: widget.mediaId,
      targetLanguageCode: targetLanguage,
      cancelToken: token,
      onProgress: (progress) {
        if (!mounted || token.isCancelled) return;
        setState(() => _translateProgress = progress);
      },
    );
    if (!mounted) return;
    if (result.isErr) {
      setState(() {
        _translating = false;
        _translateProgress = null;
      });
      showEchoToast(context, result.errorOrNull!.message, isError: true);
      return;
    }
    final outcome = result.valueOrNull!;
    setState(() {
      _translating = false;
      _translateProgress = null;
    });
    widget.onTrackUpdated(outcome.track);
    await _reload();
    if (mounted) {
      showEchoToast(
        context,
        outcome.fromLocalCache ? '已应用本地翻译缓存' : '智能翻译已完成',
      );
    }
  }

  static String _originLabel(SubtitleOriginType origin) {
    return switch (origin) {
      SubtitleOriginType.embedded => '内嵌',
      SubtitleOriginType.localFile => '本地',
      SubtitleOriginType.onlineDl => '在线',
      SubtitleOriginType.aiAsr => 'AI 生成',
      SubtitleOriginType.aiTranslate => '智能翻译',
    };
  }

  static String _resolveAiLanguageCode(
    List<EchoSegmentOption<String>> options,
    String selected, {
    required String preferredFallback,
  }) {
    if (options.isEmpty) return '';
    String normalize(String code) =>
        code.trim().toLowerCase().replaceAll('_', '-');

    final normalized = normalize(selected);
    if (normalized.isNotEmpty) {
      for (final option in options) {
        if (normalize(option.value) == normalized) return option.value;
      }
      final base = normalized.split('-').first;
      for (final option in options) {
        if (normalize(option.value) == base) return option.value;
      }
    }
    final fallbackNormalized = normalize(preferredFallback);
    for (final option in options) {
      if (normalize(option.value) == fallbackNormalized) return option.value;
    }
    return options.first.value;
  }

  String _langLabel(String code) {
    final normalized = code.trim().toLowerCase();
    if (normalized.isEmpty || normalized == 'und' || normalized == 'unknown') {
      return '未知语种';
    }
    if (normalized == 'zh' || normalized.startsWith('zh-')) return '中文';
    for (final pack in ref.read(playerLanguagePackSummariesProvider)) {
      if (pack.code.toLowerCase() == normalized) {
        return pack.displayNameZh;
      }
    }
    return code.toUpperCase();
  }

  static String _formatDelay(int offsetMs) {
    final sec = offsetMs / 1000.0;
    final prefix = offsetMs > 0 ? '+' : '';
    return '$prefix${sec.toStringAsFixed(1)}s';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final selectedSlot = _selectedSlot;

    final pad = widget.embeddedInDrawer
        ? const EdgeInsets.fromLTRB(12, 10, 12, 18)
        : const EdgeInsets.fromLTRB(16, 12, 16, 20);
    final header = widget.showOuterHeader &&
            (!widget.embeddedInDrawer || selectedSlot != null)
        ? Padding(
            padding: EdgeInsets.fromLTRB(pad.left, pad.top, pad.right, 10),
            child: EchoModalHeader(
              title: selectedSlot == null
                  ? '字幕轨道管理'
                  : (selectedSlot == SubtitleSlot.primaryTarget
                      ? '主轨字幕'
                      : '副轨字幕'),
              leadingKey: const ValueKey<String>('sub_mgr_close_btn'),
              closeKey: const ValueKey<String>('sub_mgr_close_btn'),
              onBack: selectedSlot != null ? () => _selectSlot(null) : null,
              onClose: (!widget.embeddedInDrawer && selectedSlot == null)
                  ? () => Navigator.of(context).pop()
                  : null,
            ),
          )
        : null;

    final inner = _loading
        ? const SizedBox(
            height: 200,
            child: Center(child: CircularProgressIndicator()),
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (header != null) header,
              if (widget.showOuterHeader)
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      pad.left,
                      header == null ? pad.top : 4,
                      pad.right,
                      pad.bottom,
                    ),
                    child: selectedSlot == null
                        ? _buildSlotOverview(tokens)
                        : _buildSlotDetail(context, tokens, selectedSlot),
                  ),
                )
              else
                selectedSlot == null
                    ? _buildSlotOverview(tokens)
                    : _buildSlotDetail(context, tokens, selectedSlot),
            ],
          );

    if (widget.embeddedInDrawer || !widget.showOuterHeader) {
      return inner;
    }

    return Material(
      color: tokens.bgCanvas,
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(tokens.sheetRadius),
      ),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Container(
          constraints: const BoxConstraints(maxHeight: 740),
          decoration: BoxDecoration(
            color: tokens.bgCanvas,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(tokens.sheetRadius),
            ),
          ),
          child: inner,
        ),
      ),
    );
  }

  Widget _buildSlotOverview(EchoStyleTokens tokens) {
    final track = _track;
    final pActive = _primaryCandidates.where((c) => c.isActive).firstOrNull;
    final sActive = _secondaryCandidates.where((c) => c.isActive).firstOrNull;

    // Per D30 / #152: level-1 overview MUST NOT show delay values or controls.
    final pAlignedMeta = (track?.primarySegmentCount ?? 1) > 1
        ? ' · 已分段对齐(${track!.primarySegmentCount}段)'
        : '';
    final pSubtitle = track?.primaryBindingId != null
        ? '${pActive?.label ?? _langLabel(track!.primaryLanguageCode ?? 'und')} · ${track!.cues.length} 句$pAlignedMeta'
        : (_primaryCandidates.isNotEmpty
            ? '已暂停（${_primaryCandidates.length} 条可选）'
            : '未添加字幕');

    final sAlignedMeta = (track?.secondarySegmentCount ?? 1) > 1
        ? ' · 已分段对齐(${track!.secondarySegmentCount}段)'
        : '';
    final sSubtitle = track?.secondaryBindingId != null
        ? '${sActive?.label ?? _langLabel(track!.secondaryLanguageCode ?? 'und')}$sAlignedMeta'
        : (_secondaryCandidates.isNotEmpty
            ? '已暂停（${_secondaryCandidates.length} 条可选）'
            : '未添加字幕');

    return EchoSectionCard(
      child: Column(
        children: <Widget>[
          _SlotOverviewRow(
            key: const ValueKey<String>('sub_primary_slot_card'),
            title: '主轨',
            subtitle: pSubtitle,
            isActive: track?.primaryBindingId != null,
            onTap: () {
              _selectedAiLang = track?.primaryLanguageCode ?? 'en';
              _selectSlot(SubtitleSlot.primaryTarget);
            },
          ),
          Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
          _SlotOverviewRow(
            key: const ValueKey<String>('sub_secondary_slot_card'),
            title: '副轨',
            subtitle: sSubtitle,
            isActive: track?.secondaryBindingId != null,
            onTap: () {
              _selectedAiLang = track?.secondaryLanguageCode ?? 'zh';
              if (!_userSelectedAiSource && _aiProviders.isNotEmpty) {
                _selectedAiProviderId = _aiProviders.first.instanceId;
              }
              _selectSlot(SubtitleSlot.secondaryNative);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSlotDetail(
    BuildContext context,
    EchoStyleTokens tokens,
    SubtitleSlot slot,
  ) {
    final candidates = _candidatesFor(slot);
    final hasActive = _hasActiveTrack(slot);
    final offsetText = _formatDelay(_offsetFor(slot));
    final isSecondary = slot == SubtitleSlot.secondaryNative;
    final offsetLabel = !hasActive
        ? '未开启'
        : (_segmentCountFor(slot) > 1
            ? '延迟微调（已分段）'
            : ((_scaleFor(slot) - 1.0).abs() > 0.0005
                ? '延迟微调（已校帧率）'
                : '延迟时间'));

    final aiSourceOptions = <EchoSelectOption<String>>[
      if (isSecondary && _aiProviders.isNotEmpty)
        for (final p in _aiProviders)
          EchoSelectOption<String>(
            value: p.instanceId,
            label: p.displayName,
          ),
      const EchoSelectOption<String>(
        value: 'local_asr',
        label: '端侧本地模型（未安装）',
      ),
    ];
    final effectiveAiSource =
        aiSourceOptions.any((o) => o.value == _selectedAiProviderId)
            ? _selectedAiProviderId
            : aiSourceOptions.first.value;
    final languageOptions = ref
        .watch(playerLanguagePackSummariesProvider)
        .map(
          (pack) => EchoSegmentOption<String>(
            key: ValueKey<String>('sub_ai_lang_option_${pack.code}'),
            value: pack.code,
            label: pack.displayNameZh,
          ),
        )
        .toList(growable: false);
    final effectiveAiLang = _resolveAiLanguageCode(
      languageOptions,
      _selectedAiLang,
      preferredFallback: isSecondary ? 'zh' : 'en',
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const EchoSectionHeader(title: '已添加字幕'),
        if (candidates.isEmpty)
          EchoSectionCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Text(
              '暂未添加字幕，可从下方导入或在线检索',
              style: TextStyle(color: tokens.textSecondary, fontSize: 12.5),
            ),
          )
        else
          EchoSectionCard(
            child: Column(
              children: <Widget>[
                for (var i = 0; i < candidates.length; i++) ...<Widget>[
                  if (i > 0)
                    Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
                  _CandidateRow(
                    candidate: candidates[i],
                    subtitle:
                        '${_originLabel(candidates[i].originType)} · ${_langLabel(candidates[i].languageCode)}',
                    onToggle: (v) => _toggleCandidate(slot, candidates[i], v),
                    onDelete: () => _removeCandidate(slot, candidates[i]),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 16),
        const EchoSectionHeader(title: '字幕延迟'),
        EchoSectionCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  offsetLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: hasActive ? tokens.textPrimary : tokens.textTertiary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              EchoStepperControl(
                valueText: offsetText,
                enabled: hasActive,
                decrementKey: const ValueKey<String>('sub_offset_minus_btn'),
                valueKey: const ValueKey<String>('sub_offset_value'),
                incrementKey: const ValueKey<String>('sub_offset_plus_btn'),
                onDecrement: () => _nudgeTrackOffset(slot, -100),
                onIncrement: () => _nudgeTrackOffset(slot, 100),
              ),
              const SizedBox(width: 8),
              _AutoAlignIconButton(
                key: const ValueKey<String>('sub_auto_align_btn'),
                enabled: hasActive,
                aligning: _aligningSlot == slot,
                progress: _aligningSlot == slot ? _alignProgress : null,
                onTap: hasActive ? () => _autoAlignSlot(slot) : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const EchoSectionHeader(title: '添加字幕'),
        EchoSectionCard(
          child: Column(
            children: <Widget>[
              _ActionRow(
                key: const ValueKey<String>('sub_import_local_btn'),
                title: '本地外挂字幕',
                trailingLabel: 'SRT / ASS / VTT',
                onTap: () => _importLocalSubtitle(slot),
              ),
              Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
              _ActionRow(
                key: const ValueKey<String>('sub_online_fallback_btn'),
                title: '在线检索字幕',
                onTap: () => _openOnlineSearch(slot),
              ),
              if (widget.embeddedTracks.isNotEmpty) ...<Widget>[
                Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '视频内嵌轨道',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final embedded in widget.embeddedTracks)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '${embedded.label} · ${embedded.codec}${embedded.isImageTrack ? '（图片轨暂不支持查词）' : ''}',
                            style: TextStyle(
                              color: embedded.isImageTrack
                                  ? tokens.textTertiary
                                  : tokens.textPrimary,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        EchoSectionHeader(title: isSecondary ? 'AI 生成与智能翻译' : 'AI 生成字幕'),
        EchoSectionCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              EchoSelectField<String>(
                key: const ValueKey<String>('sub_ai_provider_select'),
                label: '来源供应商',
                dialogTitle: '选择来源供应商',
                value: effectiveAiSource,
                options: aiSourceOptions,
                onChanged: (v) => setState(() {
                  _selectedAiProviderId = v;
                  _userSelectedAiSource = true;
                }),
              ),
              const SizedBox(height: 10),
              _AiLanguageSelector(
                label: '语言',
                value: effectiveAiLang,
                options: languageOptions,
                onChanged: (v) => setState(() => _selectedAiLang = v),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey<String>('sub_ai_gen_btn'),
                      onPressed: () => showEchoToast(
                        context,
                        'AI 生成字幕：未安装 / 本阶段不提供',
                      ),
                      child: const Text('AI 生成字幕'),
                    ),
                  ),
                  if (isSecondary) ...<Widget>[
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey<String>('sub_smart_translate_btn'),
                        onPressed: (_translating || languageOptions.isEmpty)
                            ? null
                            : () => _runSmartTranslation(
                                  targetLanguage: effectiveAiLang,
                                  providerInstanceId: effectiveAiSource,
                                ),
                        child: Text(_translating ? '翻译中...' : '智能翻译'),
                      ),
                    ),
                  ],
                ],
              ),
              if (_translating) ...<Widget>[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(tokens.pillRadius),
                  child: LinearProgressIndicator(
                    key: const ValueKey<String>('sub_ai_progress'),
                    value: _translateProgress?.fraction,
                    color: tokens.accentAcoustic,
                    backgroundColor: tokens.bgElevated,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _translateProgress?.message ?? '正在智能翻译...',
                  style: TextStyle(color: tokens.textSecondary, fontSize: 11.5),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _AiLanguageSelector extends StatelessWidget {
  const _AiLanguageSelector({
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final List<EchoSegmentOption<String>> options;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final innerRadius = (tokens.controlRadius - 3).clamp(4.0, 20.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(
            label,
            style: TextStyle(
              color: tokens.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: tokens.bgElevated,
            borderRadius: BorderRadius.circular(tokens.controlRadius),
            border: Border.fromBorderSide(tokens.subtleBorderSide),
          ),
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            children: <Widget>[
              for (final option in options)
                Material(
                  key: option.key,
                  color: option.value == value
                      ? tokens.accentPrimary
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(innerRadius),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onChanged(option.value),
                    borderRadius: BorderRadius.circular(innerRadius),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      child: Text(
                        option.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: option.value == value
                              ? tokens.onAccentPrimary
                              : tokens.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SlotOverviewRow extends StatelessWidget {
  const _SlotOverviewRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.isActive,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isActive
                          ? tokens.accentAcoustic
                          : tokens.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            EchoV6Icon(
              EchoV6IconKind.chev,
              size: 16,
              color: tokens.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

class _CandidateRow extends StatelessWidget {
  const _CandidateRow({
    required this.candidate,
    required this.subtitle,
    required this.onToggle,
    required this.onDelete,
  });

  final SubtitleTrackCandidate candidate;
  final String subtitle;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  candidate.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 13,
                    fontWeight:
                        candidate.isActive ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(color: tokens.textSecondary, fontSize: 11.5),
                ),
              ],
            ),
          ),
          IconButton(
            key: ValueKey<String>('sub_candidate_delete_${candidate.id}'),
            tooltip: '移除',
            onPressed: onDelete,
            visualDensity: VisualDensity.compact,
            icon: EchoV6Icon(
              EchoV6IconKind.close,
              size: 13,
              color: tokens.textTertiary,
            ),
          ),
          Switch(
            key: ValueKey<String>('sub_candidate_switch_${candidate.id}'),
            value: candidate.isActive,
            onChanged: onToggle,
          ),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    super.key,
    required this.title,
    this.trailingLabel,
    required this.onTap,
  });

  final String title;
  final String? trailingLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (trailingLabel != null) ...<Widget>[
              Text(
                trailingLabel!,
                style: TextStyle(color: tokens.textTertiary, fontSize: 11.5),
              ),
              const SizedBox(width: 6),
            ],
            EchoV6Icon(
              EchoV6IconKind.chev,
              size: 15,
              color: tokens.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared compact auto-align icon button used identically by both primary and
/// secondary subtitle slots (#265), matching [EchoStepperControl] height.
class _AutoAlignIconButton extends StatelessWidget {
  const _AutoAlignIconButton({
    super.key,
    required this.enabled,
    required this.aligning,
    this.progress,
    required this.onTap,
  });

  final bool enabled;
  final bool aligning;
  final double? progress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final determinate =
        aligning && progress != null && progress! > 0.0 && progress! <= 1.0;
    final pct = determinate ? (progress! * 100).round().clamp(1, 100) : null;
    final label = aligning
        ? (pct != null ? '取消自动对齐（$pct%）' : '取消自动对齐')
        : '自动对齐';
    final fg = aligning
        ? tokens.accentAcoustic
        : (enabled ? tokens.textPrimary : tokens.textTertiary);
    final bg = aligning
        ? tokens.accentAcousticSoft
        : (enabled ? tokens.bgElevated : tokens.bgCanvas);

    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: label,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.controlRadius),
            side: aligning
                ? BorderSide(
                    color: tokens.accentAcoustic.withValues(alpha: 0.45),
                    width: tokens.borderWidth,
                  )
                : tokens.subtleBorderSide,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(tokens.controlRadius),
            child: SizedBox(
              width: 32,
              height: 28,
              child: Center(
                child: aligning
                    ? SizedBox.square(
                        dimension: 15,
                        child: CircularProgressIndicator(
                          value: determinate ? progress : null,
                          strokeWidth: 2.0,
                          color: fg,
                          backgroundColor: determinate
                              ? tokens.accentAcoustic.withValues(alpha: 0.20)
                              : null,
                        ),
                      )
                    : EchoV6Icon(
                        EchoV6IconKind.autoAlign,
                        size: 15,
                        color: fg,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
