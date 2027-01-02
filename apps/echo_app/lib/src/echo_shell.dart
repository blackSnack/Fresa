import 'dart:async';
import 'dart:math' as math;

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart' show MediaSourceStatus;
import 'package:engine_media/engine_media.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:feature_flashcards/feature_flashcards.dart';
import 'package:feature_import/feature_import.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import 'providers.dart';
import 'remote_media_source_resolver.dart';
import 'series_cover_scraper_dialog.dart';
import 'study_library_switcher.dart';

/// Device-identity-driven primary navigation shell enforcing ADR-0005 & Frozen Invariants:
/// - Desktop & Tablet Landscape: fixed left sidebar (collapses to compact icon rail below
///   [sidebarRailBreakpoint], never downgrades to bottom tabs)
/// - Phone & Tablet Portrait (including iPad Slide Over): bottom 5-Tab bar
/// - Dictation Zen Mode: hides BOTH bottom bar and sidebar.
class EchoShell extends ConsumerStatefulWidget {
  const EchoShell({super.key});

  static const double sidebarRailBreakpoint = 960.0;
  static const double sidebarWidth = 208.0;
  static const double sidebarRailWidth = 64.0;

  @override
  ConsumerState<EchoShell> createState() => _EchoShellState();
}

class _EchoShellState extends ConsumerState<EchoShell>
    with WidgetsBindingObserver {
  final GlobalKey<_LibraryTabHostState> _libraryHostKey =
      GlobalKey<_LibraryTabHostState>();
  StreamSubscription<LanguageChangedEvent>? _langSub;
  StreamSubscription<ClipCreatedEvent>? _clipSub;
  StreamSubscription<ClipSaveOutcome>? _clipSaveOutcomeSub;
  ClipSaveOutcome? _deferredClipSaveOutcome;
  StreamSubscription<FlashcardSavedEvent>? _flashcardSavedSub;
  StreamSubscription<MediaDetachedEvent>? _detachSub;
  StreamSubscription<FlashcardReviewedEvent>? _reviewSub;
  StreamSubscription<MediaLibraryChangedEvent>? _libSub;
  StreamSubscription<MediaPlaybackState>? _mediaStateSub;
  StreamSubscription<EchoError>? _audioErrorSub;
  StreamSubscription<AudioSessionEvent>? _audioEventSub;
  StreamSubscription<void>? _proxyInvalidatedSub;
  StreamSubscription<void>? _proxyReboundSub;
  late final _streamProxy = ref.read(localVfsStreamProxyProvider);
  late final _logger = ref.read(echoLoggerProvider);
  final String _shellSessionId =
      (DateTime.now().microsecondsSinceEpoch & 0xFFFFFF)
          .toRadixString(16)
          .padLeft(6, '0');
  bool _recoveringStreamProxy = false;
  bool _selfRebinding = false;
  bool _streamProxyRecoveryQueued = false;
  bool _streamProxyForceRebindQueued = false;
  bool _streamProxyBackgroundResumeQueued = false;
  bool _backgroundedWithProxy = false;
  bool _isAppBackgrounded = false;
  bool _pendingLoopbackErrorRecovery = false;
  String? _preBackgroundMediaId;
  int _preBackgroundPositionMs = 0;
  bool _preBackgroundWasPlaying = false;
  String? _lastKnownPositionMediaId;
  int _lastKnownPositionMs = 0;
  Timer? _miniProgressPersistTimer;
  Future<void> _miniPersistQueue = Future<void>.value();
  String? _lastMiniPersistedMediaId;
  int _lastMiniPersistedPositionMs = -1;
  String? _autoRecoveryMediaId;
  int _autoRecoveryAttemptsForMedia = 0;
  MediaPlaybackState _miniPlaybackState = const MediaPlaybackState();
  late final ActivePlaybackRegistry _playbackRegistry;

  ActivePlaybackSnapshot? _readActivePlaybackSnapshot() {
    final request = _libraryHostKey.currentState?.activePlayerRequest ??
        ref.read(echoMiniPlayerRequestProvider);
    if (request == null) return null;
    final playback = ref.read(playerMediaEngineProvider).currentState;
    return ActivePlaybackSnapshot(
      mediaId: request.mediaId,
      positionMs: playback.position.inMilliseconds,
      durationMs: playback.duration.inMilliseconds,
      isPlaying: playback.isPlaying,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _playbackRegistry = ref.read(activePlaybackRegistryProvider);
    _playbackRegistry.attach(_readActivePlaybackSnapshot);
    final mediaEngine = ref.read(playerMediaEngineProvider);
    _miniPlaybackState = mediaEngine.currentState;
    _mediaStateSub = mediaEngine.stateStream.listen((next) {
      if (!mounted) return;
      final miniReq = ref.read(echoMiniPlayerRequestProvider);
      if (miniReq != null) {
        setState(() => _miniPlaybackState = next);
        _queueMiniPlayerProgress(miniReq, next, immediate: !next.isPlaying);
      }
      _recordLastKnownPosition(next);
      _maybeAutoRecoverLoopbackError(next);
    });
    final coordinator = ref.read(echoAudioFocusCoordinatorProvider);
    _audioErrorSub = coordinator.errorStream.listen((err) {
      unawaited(
        ref.read(echoLoggerProvider).error('Audio focus error', err),
      );
      if (!mounted) return;
      showEchoToast(context, err.message, isError: true);
    });
    _audioEventSub = coordinator.eventStream.listen((event) {
      final isInterruptingStop =
          event.kind == AudioSessionEventKind.interruptionBegan ||
              (event.kind == AudioSessionEventKind.routeChanged &&
                  (event.routeReason ==
                          AudioRouteChangeReason.oldDeviceUnavailable ||
                      event.routeReason ==
                          AudioRouteChangeReason.configurationChanged));
      if (isInterruptingStop) {
        // Never auto-resume playback on foreground return after an OS audio
        // interruption or output route loss while backgrounded (#353).
        _preBackgroundWasPlaying = false;
      }
      unawaited(
        _logger.info(
          '[SMB_DIAG] audio_session session=$_shellSessionId '
          'kind=${event.kind.name} routeReason=${event.routeReason.name}',
        ),
      );
    });
    unawaited(_logger.info('[SMB_DIAG] shell_init session=$_shellSessionId'));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_hydrateSavedAudioOutputRouting());
      unawaited(ref.read(clipSaveCoordinatorProvider)?.recoverPendingTasks());
    });
    final bus = ref.read(domainEventBusProvider);
    _langSub = bus.on<LanguageChangedEvent>().listen((event) {
      if (!mounted) return;
      if (event.languageCode != ref.read(settingsActiveLanguageProvider)) {
        return;
      }
      final pack = ref
          .read(languagePackRegistryProvider)
          .requireSummaryByCode(event.languageCode);
      final level = CefrLevel.parse(
        event.cefrLevel,
        fallback: pack.startingLevel.cefrLevel,
      );
      ref.read(activeCefrLevelProvider.notifier).state = level;
      ref.read(dictationCefrLevelProvider.notifier).state = level;
      ref.read(settingsCefrLevelProvider.notifier).state = level;
      ref.read(dictationRefreshTickProvider.notifier).state++;
      ref.read(flashcardRefreshTickProvider.notifier).state++;
    });
    _clipSub = bus.on<ClipCreatedEvent>().listen((_) {
      if (!mounted) return;
      ref.read(libraryRefreshTickProvider.notifier).state++;
      ref.read(flashcardRefreshTickProvider.notifier).state++;
      ref.read(dictationRefreshTickProvider.notifier).state++;
    });
    _clipSaveOutcomeSub =
        ref.read(clipSaveCoordinatorProvider)?.outcomes.listen(
              _handleClipSaveOutcome,
            );
    _flashcardSavedSub = bus.on<FlashcardSavedEvent>().listen((event) {
      if (!mounted) return;
      if (event.libraryId != ref.read(activeStudyLibraryIdProvider)) return;
      ref.read(flashcardRefreshTickProvider.notifier).state++;
    });
    _detachSub = bus.on<MediaDetachedEvent>().listen((_) {
      if (!mounted) return;
      ref.read(libraryRefreshTickProvider.notifier).state++;
      ref.read(flashcardRefreshTickProvider.notifier).state++;
      ref.read(dictationRefreshTickProvider.notifier).state++;
      ref.read(settingsRefreshTickProvider.notifier).state++;
    });
    _reviewSub = bus.on<FlashcardReviewedEvent>().listen((_) {
      if (!mounted) return;
      ref.read(flashcardRefreshTickProvider.notifier).state++;
      ref.read(dictationRefreshTickProvider.notifier).state++;
    });
    _libSub = bus.on<MediaLibraryChangedEvent>().listen((_) {
      if (!mounted) return;
      ref.read(libraryRefreshTickProvider.notifier).state++;
      ref.read(dictationRefreshTickProvider.notifier).state++;
      ref.read(settingsRefreshTickProvider.notifier).state++;
    });
    _logger;
    _proxyInvalidatedSub = _streamProxy.onServerInvalidated.listen((_) {
      if (_isAppBackgrounded) {
        _pendingLoopbackErrorRecovery = true;
        return;
      }
      unawaited(_recoverStreamProxyIfNeeded());
    });
    _proxyReboundSub = _streamProxy.onServerRebound.listen((_) {
      if (_selfRebinding) return;
      if (_isAppBackgrounded) {
        _pendingLoopbackErrorRecovery = true;
        return;
      }
      unawaited(_recoverStreamProxyIfNeeded());
    });
  }

  Future<void> _hydrateSavedAudioOutputRouting() async {
    if (!ref.read(settingsIsDesktopPlatformProvider)) return;
    final prefsRes =
        await ref.read(settingsPortProvider).loadAudioDevicePrefs();
    if (!mounted || prefsRes.isErr) return;
    final prefs = prefsRes.valueOrNull;
    if (prefs == null) return;
    final outputId = prefs.preferredOutputDeviceId;
    final inputId = prefs.preferredInputDeviceId;
    if ((outputId == null || outputId.isEmpty) &&
        (inputId == null || inputId.isEmpty)) {
      return;
    }
    String? inputName;
    String? outputName;
    final devicesRes =
        await ref.read(settingsAudioSessionBridgeProvider).listAudioDevices();
    if (!mounted) return;
    final devices = devicesRes.valueOrNull;
    if (devices != null) {
      for (final d in devices) {
        if (d.isInput && d.id == inputId) inputName = d.name;
        if (!d.isInput && d.id == outputId) outputName = d.name;
      }
    }
    final applier = ref.read(settingsApplyAudioDeviceSelectionProvider);
    if (applier == null) return;
    final res = await applier(
      inputId: inputId,
      inputName: inputName,
      outputId: outputId,
      outputName: outputName,
    );
    if (!mounted || res.isOk) return;
    final err = res.errorOrNull!;
    unawaited(
      ref.read(echoLoggerProvider).error('Startup audio routing restore failed', err),
    );
    showEchoToast(context, err.message, isError: true);
  }

  void _recordLastKnownPosition(MediaPlaybackState next) {
    final activeReq = _libraryHostKey.currentState?.activePlayerRequest ??
        ref.read(echoMiniPlayerRequestProvider);
    if (activeReq == null) return;
    if (next.sourceUri != null && next.sourceUri != activeReq.sourceUri) return;
    final posMs = next.position.inMilliseconds;
    if (_lastKnownPositionMediaId != activeReq.mediaId) {
      _lastKnownPositionMediaId = activeReq.mediaId;
      _lastKnownPositionMs = posMs > 0 ? posMs : activeReq.initialPositionMs;
    } else if (posMs > 0) {
      _lastKnownPositionMs = posMs;
    }
  }

  static int? _extractLoopbackPort(String? rawUri) {
    if (rawUri == null || rawUri.isEmpty) return null;
    final parsed = Uri.tryParse(rawUri);
    if (parsed == null || parsed.scheme != 'http' || parsed.host != '127.0.0.1') {
      return null;
    }
    return parsed.port;
  }

  static String _extractLoopbackEntry(String? rawUri) {
    if (rawUri == null || rawUri.isEmpty) return '-';
    final parsed = Uri.tryParse(rawUri);
    if (parsed == null || parsed.pathSegments.length < 2) return '-';
    return parsed.pathSegments[1];
  }

  void _queueMiniPlayerProgress(
    PlayerLaunchRequest request,
    MediaPlaybackState next, {
    bool immediate = false,
  }) {
    if (next.errorMessage != null) return;
    if (next.sourceUri != null && next.sourceUri != request.playableUri) {
      return;
    }
    final posMs = next.position.inMilliseconds;
    if (posMs <= 0 && request.initialPositionMs > 0) return;
    final safePosMs = posMs < 0 ? 0 : posMs;
    final durMs = next.duration.inMilliseconds;
    final writer = ref.read(playerMediaMetadataWritePortProvider);
    if (writer == null) return;

    void writeNow() {
      if (_lastMiniPersistedMediaId == request.mediaId &&
          _lastMiniPersistedPositionMs == safePosMs) {
        return;
      }
      _lastMiniPersistedMediaId = request.mediaId;
      _lastMiniPersistedPositionMs = safePosMs;
      _miniPersistQueue = _miniPersistQueue.then((_) async {
        await writer.updatePlaybackPosition(
          mediaId: request.mediaId,
          positionMs: safePosMs,
          durationMs: durMs > 0 ? durMs : null,
        );
      }).catchError((Object _, StackTrace __) {});
    }

    if (immediate) {
      _miniProgressPersistTimer?.cancel();
      _miniProgressPersistTimer = null;
      writeNow();
      return;
    }
    _miniProgressPersistTimer ??= Timer(const Duration(milliseconds: 750), () {
      _miniProgressPersistTimer = null;
      if (!mounted) return;
      final liveMini = ref.read(echoMiniPlayerRequestProvider);
      if (liveMini == null || liveMini.mediaId != request.mediaId) return;
      _queueMiniPlayerProgress(
        liveMini,
        ref.read(playerMediaEngineProvider).currentState,
        immediate: true,
      );
    });
  }

  Future<void> _flushActiveOrMiniProgressForLifecycle() async {
    final host = _libraryHostKey.currentState;
    if (host?.activePlayerRequest != null) {
      await host!.flushActivePlayerProgress();
      return;
    }
    final miniReq = ref.read(echoMiniPlayerRequestProvider);
    if (miniReq != null) {
      _queueMiniPlayerProgress(
        miniReq,
        ref.read(playerMediaEngineProvider).currentState,
        immediate: true,
      );
      await _miniPersistQueue;
    }
  }

  void _handleClipSaveOutcome(ClipSaveOutcome outcome) {
    if (!mounted) return;
    if (outcome.isCancelled) return;
    if (_isAppBackgrounded) {
      // Defer toast until foreground resume so transient notifications are not
      // lost while the screen is locked or app is backgrounded (#131).
      _deferredClipSaveOutcome = outcome;
      return;
    }
    _showClipSaveOutcomeToast(outcome);
  }

  void _showClipSaveOutcomeToast(ClipSaveOutcome outcome) {
    if (!mounted) return;
    if (outcome.isSuccess) {
      showEchoToast(context, '已保存切片：${outcome.title}');
    } else if (outcome.isFailure) {
      final msg = outcome.error?.message.trim();
      showEchoToast(
        context,
        (msg == null || msg.isEmpty) ? '切片保存失败，请重试' : '切片保存失败：$msg',
        isError: true,
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isBackground = state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden;
    if (isBackground || state == AppLifecycleState.inactive) {
      unawaited(_flushActiveOrMiniProgressForLifecycle());
    }
    if (isBackground) {
      _isAppBackgrounded = true;
    } else if (state == AppLifecycleState.resumed) {
      _isAppBackgrounded = false;
    }
    final activeReq = _libraryHostKey.currentState?.activePlayerRequest ??
        ref.read(echoMiniPlayerRequestProvider);
    final activeIsProxy =
        activeReq != null && _isLoopbackProxyRequest(activeReq);
    if (isBackground && activeIsProxy && !_backgroundedWithProxy) {
      final playback = ref.read(playerMediaEngineProvider).currentState;
      final livePosMs = playback.position.inMilliseconds;
      final fallbackPosMs = (_lastKnownPositionMediaId == activeReq.mediaId)
          ? _lastKnownPositionMs
          : activeReq.initialPositionMs;
      _backgroundedWithProxy = true;
      _preBackgroundMediaId = activeReq.mediaId;
      _preBackgroundPositionMs = livePosMs > 0 ? livePosMs : fallbackPosMs;
      _preBackgroundWasPlaying = playback.isPlaying &&
          (playback.sourceUri == null ||
              playback.sourceUri == activeReq.sourceUri);
    }
    if (activeIsProxy || _backgroundedWithProxy) {
      final listenerPort = _streamProxy.listeningPort;
      final playerPort = _extractLoopbackPort(activeReq?.sourceUri);
      final portMatch = listenerPort != null && listenerPort == playerPort;
      unawaited(
        _logger.info(
          '[SMB_DIAG] lifecycle session=$_shellSessionId state=${state.name} '
          'hasProxy=$activeIsProxy bgFlag=$_backgroundedWithProxy '
          'listenerPort=${listenerPort ?? '-'} playerPort=${playerPort ?? '-'} '
          'entry=${_extractLoopbackEntry(activeReq?.sourceUri)} '
          'portMatch=$portMatch preBgPosMs=$_preBackgroundPositionMs '
          'preBgPlay=$_preBackgroundWasPlaying',
        ),
      );
    }
    unawaited(
      ref.read(echoAudioFocusCoordinatorProvider).handleAppLifecycleChanged(
            isBackground: isBackground,
            backgroundPlaybackEnabled:
                ref.read(playerBackgroundPlaybackProvider),
          ),
    );
    if (state == AppLifecycleState.resumed) {
      final deferredClip = _deferredClipSaveOutcome;
      _deferredClipSaveOutcome = null;
      if (deferredClip != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showClipSaveOutcomeToast(deferredClip);
        });
      }
      _resetLoopbackAutoRecoveryBudget();
      final wasBackgrounded = _backgroundedWithProxy;
      final hadPendingError = _pendingLoopbackErrorRecovery;
      _backgroundedWithProxy = false;
      _pendingLoopbackErrorRecovery = false;
      if (wasBackgrounded || hadPendingError) {
        final evictIdle = ref.read(smbEvictIdleSessionsProvider);
        if (evictIdle != null) {
          unawaited(evictIdle().catchError((_) {}));
        }
        // After background/screen-lock suspension on iOS (or any loopback
        // socket drop deferred while inactive/backgrounded), both the loopback
        // listener and libmpv's established HTTP socket can be reclaimed or
        // wedged even if an immediate health probe briefly succeeds. Force a
        // fresh rebind & position/intent-preserving reload automatically.
        unawaited(
          _recoverStreamProxyIfNeeded(
            forceRebind: true,
            fromBackgroundResume: wasBackgrounded,
          ),
        );
      } else {
        unawaited(_recoverStreamProxyIfNeeded());
      }
    }
  }

  static bool _isLoopbackProxyRequest(PlayerLaunchRequest req) {
    final uri = Uri.tryParse(req.sourceUri);
    return req.sourceScheme == 'smb' &&
        uri != null &&
        uri.scheme == 'http' &&
        uri.host == '127.0.0.1';
  }

  static bool _isRecoverableLoopbackPlaybackError(String message) {
    final lower = message.toLowerCase();
    return lower.contains('127.0.0.1') ||
        lower.contains('connection refused') ||
        lower.contains('failed to open') ||
        lower.contains('broken pipe') ||
        lower.contains('connection reset') ||
        lower.contains('媒体加载超时');
  }

  void _resetLoopbackAutoRecoveryBudget() {
    _autoRecoveryMediaId = null;
    _autoRecoveryAttemptsForMedia = 0;
    _pendingLoopbackErrorRecovery = false;
  }

  void _clearTrackedPosition() {
    _lastKnownPositionMediaId = null;
    _lastKnownPositionMs = 0;
    _backgroundedWithProxy = false;
    _preBackgroundMediaId = null;
    _preBackgroundPositionMs = 0;
    _preBackgroundWasPlaying = false;
  }

  void _maybeAutoRecoverLoopbackError(MediaPlaybackState next) {
    final activeReq = _libraryHostKey.currentState?.activePlayerRequest ??
        ref.read(echoMiniPlayerRequestProvider);
    if (activeReq == null || !_isLoopbackProxyRequest(activeReq)) return;
    if (next.duration > Duration.zero &&
        (next.errorMessage == null || next.errorMessage!.isEmpty)) {
      if (_autoRecoveryMediaId == activeReq.mediaId) {
        _autoRecoveryAttemptsForMedia = 0;
      }
      return;
    }
    final err = next.errorMessage;
    if (err == null || err.isEmpty) return;
    if (!_isRecoverableLoopbackPlaybackError(err)) return;
    if (next.sourceUri != null && next.sourceUri != activeReq.sourceUri) return;
    if (_isAppBackgrounded || _recoveringStreamProxy) {
      _pendingLoopbackErrorRecovery = true;
      unawaited(
        _logger.info(
          '[SMB_DIAG] loopback_error_deferred session=$_shellSessionId '
          'bg=$_isAppBackgrounded recovering=$_recoveringStreamProxy '
          'listenerPort=${_streamProxy.listeningPort ?? '-'} '
          'playerPort=${_extractLoopbackPort(activeReq.sourceUri) ?? '-'} '
          'entry=${_extractLoopbackEntry(activeReq.sourceUri)}',
        ),
      );
      return;
    }
    final errPortMatch = RegExp(r'127\.0\.0\.1:(\d+)').firstMatch(err);
    final activePort = _extractLoopbackPort(activeReq.sourceUri);
    if (errPortMatch != null && activePort != null) {
      final errPort = int.tryParse(errPortMatch.group(1)!);
      if (errPort != null && errPort != activePort) {
        return;
      }
    }
    if (_autoRecoveryMediaId != activeReq.mediaId) {
      _autoRecoveryMediaId = activeReq.mediaId;
      _autoRecoveryAttemptsForMedia = 0;
    }
    // Bound error-triggered automatic recovery to 1 attempt per media load so
    // an offline NAS never loops indefinitely; user can always tap Retry.
    if (_autoRecoveryAttemptsForMedia >= 1) return;
    _autoRecoveryAttemptsForMedia++;
    unawaited(
      _logger.warn(
        '[SMB_DIAG] loopback_error_trigger session=$_shellSessionId '
        'attempt=$_autoRecoveryAttemptsForMedia '
        'listenerPort=${_streamProxy.listeningPort ?? '-'} '
        'playerPort=${_extractLoopbackPort(activeReq.sourceUri) ?? '-'} '
        'entry=${_extractLoopbackEntry(activeReq.sourceUri)} '
        'durationMs=${next.duration.inMilliseconds} '
        'posMs=${next.position.inMilliseconds} err=$err',
      ),
    );
    unawaited(_recoverStreamProxyIfNeeded(forceRebind: true));
  }

  Future<void> _recoverStreamProxyIfNeeded({
    bool forceRebind = false,
    bool fromBackgroundResume = false,
  }) async {
    if (!mounted) return;
    if (_recoveringStreamProxy) {
      _streamProxyRecoveryQueued = true;
      if (forceRebind) _streamProxyForceRebindQueued = true;
      if (fromBackgroundResume) _streamProxyBackgroundResumeQueued = true;
      return;
    }

    _recoveringStreamProxy = true;
    var shouldForce = forceRebind;
    var isBgResume = fromBackgroundResume;
    try {
      do {
        _streamProxyRecoveryQueued = false;
        final forceThisPass = shouldForce || _streamProxyForceRebindQueued;
        final bgResumeThisPass =
            isBgResume || _streamProxyBackgroundResumeQueued;
        _streamProxyForceRebindQueued = false;
        _streamProxyBackgroundResumeQueued = false;
        shouldForce = false;
        isBgResume = false;

        final host = _libraryHostKey.currentState;
        final miniReq = ref.read(echoMiniPlayerRequestProvider);
        final hostHasProxy = host?.hasActiveProxyStream == true;
        final miniHasProxy =
            miniReq != null && _isLoopbackProxyRequest(miniReq);
        if (!hostHasProxy && !miniHasProxy) return;

        final startedMediaId =
            host?.activePlayerRequest?.mediaId ?? miniReq?.mediaId;
        final preListenerPort = _streamProxy.listeningPort;
        final prePlayerUri =
            host?.activePlayerRequest?.sourceUri ?? miniReq?.sourceUri;
        final prePlayerPort = _extractLoopbackPort(prePlayerUri);
        final enginePre = ref.read(playerMediaEngineProvider).currentState;
        final preErr = enginePre.errorMessage;
        final hasRecoverableEngineError = preErr != null &&
            preErr.isNotEmpty &&
            _isRecoverableLoopbackPlaybackError(preErr) &&
            (enginePre.sourceUri == null || enginePre.sourceUri == prePlayerUri);
        final effectiveForce = forceThisPass || hasRecoverableEngineError;
        unawaited(
          _logger.info(
            '[SMB_DIAG] recovery_start session=$_shellSessionId '
            'forced=$effectiveForce fromBg=$bgResumeThisPass '
            'listenerPort=${preListenerPort ?? '-'} '
            'playerPort=${prePlayerPort ?? '-'} '
            'portMatch=${preListenerPort != null && preListenerPort == prePlayerPort} '
            'entry=${_extractLoopbackEntry(prePlayerUri)} '
            'engineErr=${(preErr ?? '').isNotEmpty} '
            'engineDurMs=${enginePre.duration.inMilliseconds}',
          ),
        );

        _selfRebinding = true;
        try {
          await _streamProxy.rebind(force: effectiveForce);
        } finally {
          _selfRebinding = false;
        }
        if (!mounted) return;
        if (_isAppBackgrounded) {
          _pendingLoopbackErrorRecovery = true;
          return;
        }

        final engine = ref.read(playerMediaEngineProvider);
        final prevPlayback = engine.currentState;
        final liveHost = _libraryHostKey.currentState;
        if (liveHost?.hasActiveProxyStream == true) {
          final activeReq = liveHost!.activePlayerRequest!;
          final activeSourceUri = activeReq.sourceUri;
          final sameMediaAsStart = startedMediaId == activeReq.mediaId;
          final matchesPreBg =
              bgResumeThisPass && _preBackgroundMediaId == activeReq.mediaId;
          final livePosMs = (prevPlayback.sourceUri == null ||
                  prevPlayback.sourceUri == activeSourceUri)
              ? prevPlayback.position.inMilliseconds
              : 0;
          final trackedPosMs =
              (_lastKnownPositionMediaId == activeReq.mediaId)
                  ? _lastKnownPositionMs
                  : 0;
          // Prefer trackedPosMs over _preBackgroundPositionMs because
          // background audio playback may have advanced past the lock-screen
          // snapshot before iOS reclaimed the loopback socket.
          final fallbackPosMs = trackedPosMs > 0
              ? trackedPosMs
              : (matchesPreBg && _preBackgroundPositionMs > 0
                  ? _preBackgroundPositionMs
                  : activeReq.initialPositionMs);
          final posMs = livePosMs > 0 ? livePosMs : fallbackPosMs;
          final livePlaying = prevPlayback.isPlaying &&
              (prevPlayback.sourceUri == null ||
                  prevPlayback.sourceUri == activeSourceUri);
          final pendingAutoPlay = activeReq.autoPlayOnOpen &&
              prevPlayback.sourceUri != activeSourceUri;
          final bool wasPlaying;
          if (matchesPreBg) {
            // Respect intentional pause before screen lock; restore playing
            // intent only when user was playing before lock and background
            // playback was not configured to auto-pause.
            wasPlaying = _preBackgroundWasPlaying &&
                (livePlaying ||
                    pendingAutoPlay ||
                    ref.read(playerBackgroundPlaybackProvider));
          } else {
            wasPlaying = sameMediaAsStart && (livePlaying || pendingAutoPlay);
          }
          await liveHost.rebindActiveProxyStream(
            positionMs: posMs,
            resumePlaying: wasPlaying,
            forceReload: effectiveForce,
          );
          final reboundReq = liveHost.activePlayerRequest;
          unawaited(
            _logger.info(
              '[SMB_DIAG] recovery_done session=$_shellSessionId '
              'listenerPort=${_streamProxy.listeningPort ?? '-'} '
              'newPort=${_extractLoopbackPort(reboundReq?.sourceUri) ?? '-'} '
              'entry=${_extractLoopbackEntry(reboundReq?.sourceUri)} '
              'posMs=$posMs resumePlay=$wasPlaying '
              'cues=${reboundReq?.cues.length ?? 0}',
            ),
          );
        }
        final currentMini = ref.read(echoMiniPlayerRequestProvider);
        if (mounted &&
            currentMini != null &&
            _isLoopbackProxyRequest(currentMini)) {
          final oldUri = Uri.tryParse(currentMini.sourceUri);
          final newUri =
              oldUri != null ? _streamProxy.resolveCurrentUri(oldUri) : null;
          if (newUri != null &&
              (newUri.toString() != currentMini.sourceUri || effectiveForce)) {
            final matchesPreBg = bgResumeThisPass &&
                _preBackgroundMediaId == currentMini.mediaId;
            final livePosMs = prevPlayback.sourceUri == currentMini.sourceUri
                ? prevPlayback.position.inMilliseconds
                : 0;
            final trackedPosMs =
                (_lastKnownPositionMediaId == currentMini.mediaId)
                    ? _lastKnownPositionMs
                    : 0;
            final miniFallbackPosMs = trackedPosMs > 0
                ? trackedPosMs
                : (matchesPreBg && _preBackgroundPositionMs > 0
                    ? _preBackgroundPositionMs
                    : currentMini.initialPositionMs);
            final targetPosMs = livePosMs > 0 ? livePosMs : miniFallbackPosMs;
            final liveMiniPlaying = prevPlayback.isPlaying &&
                prevPlayback.sourceUri == currentMini.sourceUri;
            final wasMiniPlaying = matchesPreBg
                ? (_preBackgroundWasPlaying &&
                    (liveMiniPlaying ||
                        ref.read(playerBackgroundPlaybackProvider)))
                : liveMiniPlaying;
            liveHost?.updateTrackedProxyUri(
              newUri,
              expectedPreviousUri: oldUri!,
            );
            final updatedMini = _copyPlayerRequestWithUri(
              currentMini,
              sourceUri: newUri.toString(),
              initialPositionMs: targetPosMs,
            );
            ref.read(echoMiniPlayerRequestProvider.notifier).state = updatedMini;
            final openRes = await engine.open(
              updatedMini.playableUri,
              initialPosition: Duration(milliseconds: targetPosMs),
              httpHeaders: updatedMini.httpHeaders,
            );
            if (mounted &&
                !_isAppBackgrounded &&
                wasMiniPlaying &&
                openRes.isOk &&
                ref.read(echoMiniPlayerRequestProvider)?.sourceUri ==
                    updatedMini.sourceUri) {
              await engine.play();
            }
          }
        }
      } while (mounted && _streamProxyRecoveryQueued);
    } catch (e) {
      unawaited(_logger.error('Stream proxy recovery failed', e));
      if (mounted) {
        showEchoToast(
          context,
          'SMB 串流代理已断开，请重试打开媒体',
          isError: true,
        );
      }
    } finally {
      _recoveringStreamProxy = false;
      if (mounted && !_isAppBackgrounded && _pendingLoopbackErrorRecovery) {
        _pendingLoopbackErrorRecovery = false;
        _maybeAutoRecoverLoopbackError(
          ref.read(playerMediaEngineProvider).currentState,
        );
      }
    }
  }

  @override
  void dispose() {
    _miniProgressPersistTimer?.cancel();
    _miniProgressPersistTimer = null;
    WidgetsBinding.instance.removeObserver(this);
    _playbackRegistry.detach(_readActivePlaybackSnapshot);
    unawaited(_langSub?.cancel());
    unawaited(_clipSub?.cancel());
    unawaited(_clipSaveOutcomeSub?.cancel());
    unawaited(_flashcardSavedSub?.cancel());
    unawaited(_detachSub?.cancel());
    unawaited(_reviewSub?.cancel());
    unawaited(_libSub?.cancel());
    unawaited(_mediaStateSub?.cancel());
    unawaited(_audioErrorSub?.cancel());
    unawaited(_audioEventSub?.cancel());
    unawaited(_proxyInvalidatedSub?.cancel());
    unawaited(_proxyReboundSub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = EchoStyleTokens.of(context);
    final activeTab = ref.watch(activeTabProvider);
    final activeLanguageCode = ref.watch(settingsActiveLanguageProvider);
    final activeCefr = ref.watch(activeCefrLevelProvider);
    final isZenMode = ref.watch(dictationZenModeProvider);
    final animateBreathing = ref.watch(dictationAnimateBreathingProvider) &&
        activeTab == EchoNavTab.dictation;
    final openSettingsDirect = ref.watch(profileOpenSettingsRequestProvider);
    final onPlayAudioBytes = ref.watch(casAudioPlayBytesProvider);
    final casAudioPlayer = ref.watch(casAudioBytesPlayerProvider);
    final miniPlayerRequest = ref.watch(echoMiniPlayerRequestProvider);
    ref.listen<int>(librarySwitchResetTickProvider, (previous, next) {
      if (previous != next) {
        _libraryHostKey.currentState?.clearForLibrarySwitch();
      }
    });
    ref.listen<EchoNavTab>(activeTabProvider, (previous, next) {
      if (previous != next) {
        unawaited(
          ref.read(echoAudioFocusCoordinatorProvider).handleNavigationTabChanged(
                previousTab: previous ?? activeTab,
                nextTab: next,
              ),
        );
        if (next == EchoNavTab.library) {
          _reconcileActiveProxyOnReturnToLibrary();
        }
      }
    });

    final destinations = <_NavDestination>[
      _NavDestination(
        tab: EchoNavTab.library,
        label: l10n.tabLibrary,
        icon: EchoV6IconKind.library,
      ),
      _NavDestination(
        tab: EchoNavTab.dictation,
        label: l10n.tabDictation,
        icon: EchoV6IconKind.dictation,
      ),
      _NavDestination(
        tab: EchoNavTab.flashcards,
        label: l10n.tabFlashcards,
        icon: EchoV6IconKind.cards,
      ),
      _NavDestination(
        tab: EchoNavTab.importCenter,
        label: l10n.tabImport,
        icon: EchoV6IconKind.importIcon,
      ),
      _NavDestination(
        tab: EchoNavTab.profile,
        label: l10n.tabProfile,
        icon: EchoV6IconKind.me,
      ),
    ];

    final content = IndexedStack(
      key: const ValueKey<String>('echo_tab_stack'),
      index: activeTab.index,
      children: <Widget>[
        _LibraryTabHost(
          key: _libraryHostKey,
          onMiniPlayerChanged: _handleMiniPlayerChanged,
          onRequestManualRetry: () {
            _resetLoopbackAutoRecoveryBudget();
            if (_libraryHostKey.currentState?.hasActiveProxyStream == true) {
              unawaited(_recoverStreamProxyIfNeeded(forceRebind: true));
            }
          },
          onMediaOpenCommitted: () {
            _resetLoopbackAutoRecoveryBudget();
            _clearTrackedPosition();
          },
        ),
        DictationTabView(
          animateBreathing: animateBreathing,
          onOpenLibrary: () {
            ref.read(activeTabProvider.notifier).state = EchoNavTab.library;
          },
          onOpenSettings: () {
            ref.read(profileOpenSettingsRequestProvider.notifier).state = true;
            ref.read(activeTabProvider.notifier).state = EchoNavTab.profile;
          },
          onPlayAudioBytes: onPlayAudioBytes,
          onStopAudio: casAudioPlayer.stop,
        ),
        FlashcardsView(
          onJumpToSource: (mediaId, timestampMs) {
            ref.read(pendingSourceJumpProvider.notifier).state = (
              mediaId: mediaId,
              timestampMs: timestampMs,
            );
            ref.read(activeTabProvider.notifier).state = EchoNavTab.library;
          },
          onPlayAudioBytes: onPlayAudioBytes,
          audioPlaying: casAudioPlayer.playingListenable,
          onStopAudio: casAudioPlayer.stop,
        ),
        const ImportCenterView(),
        ProfileTabView(initialShowSettings: openSettingsDirect),
      ],
    );

    final deviceClass = EchoDeviceClassScope.of(context);
    final useSidebar = deviceClass.formFactor == DeviceFormFactor.desktop ||
        (deviceClass.formFactor == DeviceFormFactor.tablet &&
            deviceClass.orientation == ScreenOrientation.landscape);

    return LayoutBuilder(
      builder: (context, constraints) {
        final compactRail =
            useSidebar && constraints.maxWidth < EchoShell.sidebarRailBreakpoint;
        final miniPlayerMaxWidth = math.min(
          360.0,
          math.max(180.0, constraints.maxWidth - 32.0),
        );

        // Keep one stable Scaffold/Row/SafeArea slot topology across layout
        // refinements so resizing never remounts the active tab (e.g. the
        // intensive player) and loses its open state.
        return Scaffold(
          backgroundColor: tokens.bgCanvas,
          body: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Row(
                children: <Widget>[
                  if (useSidebar && !isZenMode)
                    _DesktopSidebar(
                      key: const ValueKey<String>('echo_desktop_sidebar'),
                      destinations: destinations,
                      activeTab: activeTab,
                      activeLanguageCode: activeLanguageCode,
                      activeCefr: activeCefr,
                      compactRail: compactRail,
                      onSelectTab: (tab) => _selectTab(ref, tab),
                      onTapLanguageBadge: () => _openLanguageSettings(ref),
                    )
                  else
                    const SizedBox.shrink(),
                  Expanded(
                    child: SafeArea(bottom: false, child: content),
                  ),
                ],
              ),
              if (miniPlayerRequest != null)
                Positioned(
                  right: 16,
                  bottom: useSidebar ? 16 : 68,
                  child: _EchoMiniPlayerBar(
                    request: miniPlayerRequest,
                    isPlaying: _miniPlaybackState.isPlaying,
                    maxWidth: miniPlayerMaxWidth,
                    onTogglePlayback: _toggleMiniPlayback,
                    onReopen: _reopenMiniPlayer,
                    onClose: _closeMiniPlayer,
                  ),
                ),
            ],
          ),
          bottomNavigationBar: !isZenMode && !useSidebar
              ? _EchoBottomNav(
                  key: const ValueKey<String>('echo_bottom_nav'),
                  destinations: destinations,
                  activeTab: activeTab,
                  onSelectTab: (tab) => _selectTab(ref, tab),
                )
              : null,
        );
      },
    );
  }

  void _selectTab(WidgetRef ref, EchoNavTab tab) {
    if (tab != EchoNavTab.profile) {
      ref.read(profileOpenSettingsRequestProvider.notifier).state = false;
    }
    ref.read(activeTabProvider.notifier).state = tab;
  }

  void _openLanguageSettings(WidgetRef ref) {
    final notifier = ref.read(profileOpenSettingsRequestProvider.notifier);
    if (notifier.state) {
      notifier.state = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          notifier.state = true;
        }
      });
    } else {
      notifier.state = true;
    }
    ref.read(activeTabProvider.notifier).state = EchoNavTab.profile;
  }

  void _handleMiniPlayerChanged(PlayerLaunchRequest? request) {
    if (!mounted) return;
    if (request == null) {
      final prevMini = ref.read(echoMiniPlayerRequestProvider);
      if (prevMini != null) {
        _miniProgressPersistTimer?.cancel();
        _miniProgressPersistTimer = null;
        _queueMiniPlayerProgress(
          prevMini,
          ref.read(playerMediaEngineProvider).currentState,
          immediate: true,
        );
      }
    }
    ref.read(echoMiniPlayerRequestProvider.notifier).state = request;
    setState(() {
      _miniPlaybackState = ref.read(playerMediaEngineProvider).currentState;
    });
  }

  void _toggleMiniPlayback() {
    final engine = ref.read(playerMediaEngineProvider);
    unawaited(
      _miniPlaybackState.isPlaying ? engine.pause() : engine.play(),
    );
  }

  void _reconcileActiveProxyOnReturnToLibrary() {
    final host = _libraryHostKey.currentState;
    if (host == null || !host.hasActiveProxyStream) return;
    final activeReq = host.activePlayerRequest!;
    final listenerPort = _streamProxy.listeningPort;
    final playerPort = _extractLoopbackPort(activeReq.sourceUri);
    final portMismatch =
        listenerPort == null || (playerPort != null && listenerPort != playerPort);
    final playback = ref.read(playerMediaEngineProvider).currentState;
    final err = playback.errorMessage;
    final hasLoopbackError = err != null &&
        err.isNotEmpty &&
        _isRecoverableLoopbackPlaybackError(err) &&
        (playback.sourceUri == null || playback.sourceUri == activeReq.sourceUri);
    if (portMismatch || hasLoopbackError || _pendingLoopbackErrorRecovery) {
      final shouldForceRebind =
          hasLoopbackError || _pendingLoopbackErrorRecovery;
      _resetLoopbackAutoRecoveryBudget();
      unawaited(_recoverStreamProxyIfNeeded(forceRebind: shouldForceRebind));
    }
  }

  void _reopenMiniPlayer() {
    final request = ref.read(echoMiniPlayerRequestProvider);
    if (request == null) return;
    _miniProgressPersistTimer?.cancel();
    _miniProgressPersistTimer = null;
    var effectiveUriStr = request.sourceUri;
    if (_isLoopbackProxyRequest(request)) {
      final oldUri = Uri.tryParse(request.sourceUri);
      final latestUri =
          oldUri != null ? _streamProxy.resolveCurrentUri(oldUri) : null;
      if (latestUri != null && latestUri.toString() != request.sourceUri) {
        effectiveUriStr = latestUri.toString();
        _libraryHostKey.currentState?.updateTrackedProxyUri(
          latestUri,
          expectedPreviousUri: oldUri!,
        );
      }
    }
    final playback = ref.read(playerMediaEngineProvider).currentState;
    final sameSource = playback.sourceUri == null ||
        playback.sourceUri == request.playableUri;
    final livePosMs = sameSource ? playback.position.inMilliseconds : 0;
    final trackedPosMs = (_lastKnownPositionMediaId == request.mediaId)
        ? _lastKnownPositionMs
        : 0;
    final targetPosMs = livePosMs > 0
        ? livePosMs
        : (trackedPosMs > 0 ? trackedPosMs : request.initialPositionMs);
    final resumeRequest = _copyPlayerRequestWithUri(
      request,
      sourceUri: effectiveUriStr,
      initialPositionMs: targetPosMs,
      autoPlayOnOpen: sameSource && playback.isPlaying,
    );
    ref.read(echoMiniPlayerRequestProvider.notifier).state = null;
    setState(() {
      _miniPlaybackState = playback;
    });
    ref.read(activeTabProvider.notifier).state = EchoNavTab.library;
    _libraryHostKey.currentState?.reopenPlayer(resumeRequest);
  }

  void _closeMiniPlayer() {
    _miniProgressPersistTimer?.cancel();
    _miniProgressPersistTimer = null;
    final miniReq = ref.read(echoMiniPlayerRequestProvider);
    final engine = ref.read(playerMediaEngineProvider);
    final closingState = engine.currentState;
    if (mounted) {
      ref.read(echoMiniPlayerRequestProvider.notifier).state = null;
    }
    if (miniReq != null) {
      _queueMiniPlayerProgress(miniReq, closingState, immediate: true);
    }
    _clearTrackedPosition();
    unawaited(
      engine.pause().whenComplete(() {
        final noActiveSession = !mounted ||
            (_libraryHostKey.currentState?.activePlayerRequest == null &&
                ref.read(echoMiniPlayerRequestProvider) == null);
        if (noActiveSession) {
          _libraryHostKey.currentState?.releaseActivePlaybackBookmark();
          _libraryHostKey.currentState?.releaseActiveProxyUri();
        }
      }),
    );
    if (!mounted) return;
    unawaited(_miniPersistQueue.whenComplete(() {
      if (!mounted) return;
      ref.read(libraryRefreshTickProvider.notifier).state++;
    }));
  }
}

class _EchoMiniPlayerBar extends StatelessWidget {
  const _EchoMiniPlayerBar({
    required this.request,
    required this.isPlaying,
    required this.maxWidth,
    required this.onTogglePlayback,
    required this.onReopen,
    required this.onClose,
  });

  final PlayerLaunchRequest request;
  final bool isPlaying;
  final double maxWidth;
  final VoidCallback onTogglePlayback;
  final VoidCallback onReopen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          boxShadow: tokens.cardShadows,
        ),
        child: Material(
          key: const ValueKey<String>('echo_mini_player_bar'),
          color: tokens.bgSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.cardRadius),
            side: tokens.subtleBorderSide,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onReopen,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          request.title,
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
                          isPlaying ? '正在播放 · 点击打开播放器' : '已暂停 · 点击打开播放器',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tokens.textSecondary,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>(
                      'echo_mini_player_play_pause_btn',
                    ),
                    tooltip: isPlaying ? '暂停' : '播放',
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.all(6),
                    onPressed: onTogglePlayback,
                    icon: EchoV6Icon(
                      isPlaying ? EchoV6IconKind.pause : EchoV6IconKind.play,
                      size: 17,
                      color: tokens.textPrimary,
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('echo_mini_player_reopen_btn'),
                    tooltip: '打开播放器',
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.all(6),
                    onPressed: onReopen,
                    icon: EchoV6Icon(
                      EchoV6IconKind.chev,
                      size: 17,
                      color: tokens.accentPrimary,
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('echo_mini_player_close_btn'),
                    tooltip: '关闭',
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.all(6),
                    onPressed: onClose,
                    icon: Text(
                      '×',
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 20,
                        height: 1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class _NavDestination {
  const _NavDestination({
    required this.tab,
    required this.label,
    required this.icon,
  });

  final EchoNavTab tab;
  final String label;
  final EchoV6IconKind icon;
}

class _DesktopSidebar extends ConsumerWidget {
  const _DesktopSidebar({
    super.key,
    required this.destinations,
    required this.activeTab,
    required this.activeLanguageCode,
    required this.activeCefr,
    required this.compactRail,
    required this.onSelectTab,
    required this.onTapLanguageBadge,
  });

  final List<_NavDestination> destinations;
  final EchoNavTab activeTab;
  final String activeLanguageCode;
  final CefrLevel activeCefr;
  final bool compactRail;
  final ValueChanged<EchoNavTab> onSelectTab;
  final VoidCallback onTapLanguageBadge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = EchoStyleTokens.of(context);
    final pack = ref
        .watch(languagePackRegistryProvider)
        .requireSummaryByCode(activeLanguageCode);
    final shortLevel = pack.displayLabelForCefr(activeCefr.label);
    final matchedLevel = pack.levels.where(
      (l) => l.cefrLevel.label == activeCefr.label,
    );
    final levelText = activeLanguageCode == 'en' &&
            matchedLevel.isNotEmpty &&
            matchedLevel.first.descriptorZh.trim().isNotEmpty &&
            !shortLevel.contains(matchedLevel.first.descriptorZh)
        ? '$shortLevel ${matchedLevel.first.descriptorZh}'
        : shortLevel;

    return Container(
      width: compactRail ? EchoShell.sidebarRailWidth : EchoShell.sidebarWidth,
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(
          right: tokens.subtleBorderSide,
        ),
      ),
      padding: EdgeInsets.all(compactRail ? 8 : 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Tooltip(
            message: '${pack.displayNameZh} · $levelText',
            child: Material(
              key: const ValueKey<String>('sidebar_lang_badge'),
              color: tokens.bgElevated,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(tokens.controlRadius),
              ),
              child: InkWell(
                onTap: onTapLanguageBadge,
                borderRadius: BorderRadius.circular(tokens.controlRadius),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: compactRail ? 4 : 12,
                    vertical: 8,
                  ),
                  child: compactRail
                      ? Center(
                          child: Text(
                            shortLevel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: tokens.textPrimary,
                              fontFamily: tokens.monoFontFamily,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )
                      : Row(
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    pack.displayNameZh,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: tokens.textPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    levelText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: tokens.textSecondary,
                                      fontFamily: tokens.monoFontFamily,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              '›',
                              style: TextStyle(
                                color: tokens.textTertiary,
                                fontSize: 18,
                                height: 1,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (final item in destinations)
            _SidebarItem(
              destination: item,
              selected: item.tab == activeTab,
              compactRail: compactRail,
              onTap: () => onSelectTab(item.tab),
            ),
        ],
      ),
    );
  }
}

class _EchoBottomNav extends StatelessWidget {
  const _EchoBottomNav({
    super.key,
    required this.destinations,
    required this.activeTab,
    required this.onSelectTab,
  });

  static const double barHeight = 56.0;

  final List<_NavDestination> destinations;
  final EchoNavTab activeTab;
  final ValueChanged<EchoNavTab> onSelectTab;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Material(
      color: tokens.bgSurface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: tokens.subtleBorderSide),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: barHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final destination in destinations)
                    _BottomNavItem(
                      destination: destination,
                      selected: destination.tab == activeTab,
                      onTap: () => onSelectTab(destination.tab),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomNavItem extends StatelessWidget {
  const _BottomNavItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final _NavDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final color = selected ? tokens.accentPrimary : tokens.textSecondary;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: destination.label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(tokens.buttonRadius),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              EchoV6Icon(
                destination.icon,
                size: 17,
                color: color,
              ),
              const SizedBox(height: 2),
              Text(
                destination.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 10,
                  height: 1.15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.destination,
    required this.selected,
    required this.compactRail,
    required this.onTap,
  });

  final _NavDestination destination;
  final bool selected;
  final bool compactRail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final color = selected ? tokens.accentPrimary : tokens.textSecondary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Tooltip(
        message: compactRail ? destination.label : '',
        child: Semantics(
          button: true,
          selected: selected,
          label: destination.label,
          child: Material(
            color: selected ? tokens.accentPrimarySoft : tokens.bgSurface,
            borderRadius: BorderRadius.circular(tokens.controlRadius),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(tokens.controlRadius),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compactRail ? 0 : 12,
                  vertical: compactRail ? 10 : 8,
                ),
                child: compactRail
                    ? Center(
                        child: EchoV6Icon(
                          destination.icon,
                          size: 18,
                          color: color,
                        ),
                      )
                    : Row(
                        children: <Widget>[
                          EchoV6Icon(
                            destination.icon,
                            size: 17,
                            color: color,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              destination.label,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: color,
                                fontWeight: FontWeight.w500,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LibraryTabHost extends ConsumerStatefulWidget {
  const _LibraryTabHost({
    super.key,
    this.onMiniPlayerChanged,
    this.onRequestManualRetry,
    this.onMediaOpenCommitted,
  });

  final ValueChanged<PlayerLaunchRequest?>? onMiniPlayerChanged;
  final VoidCallback? onRequestManualRetry;
  final VoidCallback? onMediaOpenCommitted;

  @override
  ConsumerState<_LibraryTabHost> createState() => _LibraryTabHostState();
}

PlayerLaunchRequest _copyPlayerRequestWithUri(
  PlayerLaunchRequest request, {
  required String sourceUri,
  required int initialPositionMs,
  bool autoPlayOnOpen = false,
}) {
  return PlayerLaunchRequest(
    mediaId: request.mediaId,
    title: request.title,
    sourceScheme: request.sourceScheme,
    sourceUri: sourceUri,
    cues: request.cues,
    initialPositionMs: initialPositionMs,
    primaryLanguageCode: request.primaryLanguageCode,
    primaryTrackBindingId: request.primaryTrackBindingId,
    effectiveSubtitleDigest: request.effectiveSubtitleDigest,
    primarySlotLabel: request.primarySlotLabel,
    secondarySlotLabel: request.secondarySlotLabel,
    secondaryOffsetMs: request.secondaryOffsetMs,
    primaryLanguageMatchStatus: request.primaryLanguageMatchStatus,
    httpHeaders: request.httpHeaders,
    containerId: request.containerId,
    skipIntroMs: request.skipIntroMs,
    skipOutroMs: request.skipOutroMs,
    nextEpisodeId: request.nextEpisodeId,
    autoAdvanceFromPreviousOutro: request.autoAdvanceFromPreviousOutro,
    autoPlayOnOpen: autoPlayOnOpen,
    seriesTitle: request.seriesTitle,
    seriesEpisodes: request.seriesEpisodes,
  );
}

class _LibraryTabHostState extends ConsumerState<_LibraryTabHost> {
  String? _selectedContainerId;
  String? _selectedMediaId;
  PlayerLaunchRequest? _activePlayerRequest;
  BookmarkAccessHandle? _activePlaybackBookmark;
  Uri? _activeProxyUri;
  int _openGeneration = 0;
  bool _handlingPlayerExit = false;
  late final _streamProxy = ref.read(localVfsStreamProxyProvider);
  late final ClipSaveCoordinator? _clipSaveCoordinator =
      ref.read(clipSaveCoordinatorProvider);

  @override
  void initState() {
    super.initState();
    _streamProxy;
    _clipSaveCoordinator;
  }

  void releaseActivePlaybackBookmark() {
    final handle = _activePlaybackBookmark;
    _activePlaybackBookmark = null;
    if (handle != null) {
      unawaited(handle.release());
    }
  }

  void releaseActiveProxyUri() {
    final uri = _activeProxyUri;
    _activeProxyUri = null;
    if (uri == null) return;
    final coordinator = _clipSaveCoordinator;
    final uriText = uri.toString();
    if (coordinator != null && coordinator.hasInFlightForSourceUri(uriText)) {
      // Keep the loopback proxy entry registered until any in-flight
      // background clip save referencing it finishes (#131).
      unawaited(
        coordinator.waitForSourceUriIdle(uriText).then((_) {
          _streamProxy.unregister(uri);
        }),
      );
      return;
    }
    _streamProxy.unregister(uri);
  }

  void updateTrackedProxyUri(
    Uri uri, {
    required Uri expectedPreviousUri,
  }) {
    if (_activeProxyUri == expectedPreviousUri) {
      _activeProxyUri = uri;
    }
  }

  bool get hasActiveProxyStream =>
      _activeProxyUri != null && _activePlayerRequest != null;

  Future<void> rebindActiveProxyStream({
    required int positionMs,
    bool resumePlaying = false,
    bool forceReload = false,
  }) async {
    final activeReq = _activePlayerRequest;
    final oldUri = _activeProxyUri;
    if (!mounted || activeReq == null || oldUri == null) return;
    // Preserve any subtitles bound, aligned, or manually shifted inside the
    // live player session instead of reverting to the initial open snapshot.
    final liveReq =
        ref.read(intensivePlayerControllerProvider(activeReq)).launchRequest;
    final nextUri = _streamProxy.resolveCurrentUri(oldUri);
    final targetPosMs = positionMs > 0 ? positionMs : liveReq.initialPositionMs;
    if (nextUri != null) {
      final nextUriStr = nextUri.toString();
      final uriUnchanged = nextUriStr == activeReq.sourceUri;
      if (uriUnchanged && !forceReload) return;
      _activeProxyUri = nextUri;
      if (uriUnchanged) {
        ref.invalidate(intensivePlayerControllerProvider(activeReq));
      }
      setState(() {
        _activePlayerRequest = _copyPlayerRequestWithUri(
          liveReq,
          sourceUri: nextUriStr,
          initialPositionMs: targetPosMs,
          autoPlayOnOpen: resumePlaying,
        );
      });
      return;
    }
    await _openMediaInPlayer(
      activeReq.mediaId,
      initialPositionMs: targetPosMs,
      autoPlayOnOpen: resumePlaying,
    );
  }

  @override
  void dispose() {
    releaseActivePlaybackBookmark();
    releaseActiveProxyUri();
    super.dispose();
  }

  PlayerLaunchRequest? get activePlayerRequest => _activePlayerRequest;

  Future<void> flushActivePlayerProgress() async {
    final req = _activePlayerRequest;
    if (req == null) return;
    await ref
        .read(intensivePlayerControllerProvider(req).notifier)
        .flushPlaybackPositionNow();
  }

  void clearForLibrarySwitch() {
    _openGeneration++;
    releaseActivePlaybackBookmark();
    releaseActiveProxyUri();
    if (!mounted) return;
    setState(() {
      _activePlayerRequest = null;
      _selectedMediaId = null;
      _selectedContainerId = null;
    });
  }

  void reopenPlayer(PlayerLaunchRequest request) {
    _openGeneration++;
    if (!mounted) return;
    ref.invalidate(intensivePlayerControllerProvider(request));
    setState(() => _activePlayerRequest = request);
  }

  void _retryActivePlayback() {
    final active = _activePlayerRequest;
    if (!mounted || active == null) return;
    if (hasActiveProxyStream) {
      widget.onRequestManualRetry?.call();
      return;
    }
    widget.onRequestManualRetry?.call();
    final posMs = ref
        .read(playerMediaEngineProvider)
        .currentState
        .position
        .inMilliseconds;
    final targetPos = posMs > 0 ? posMs : active.initialPositionMs;
    // Invalidate the existing controller so non-proxy sources
    // (WebDAV/RSS/Stream/Local/Windows UNC) cleanly re-invoke engine.open()
    // without tearing down VideoState or an open fullscreen route (#353).
    ref.invalidate(intensivePlayerControllerProvider(active));
    unawaited(_openMediaInPlayer(active.mediaId, initialPositionMs: targetPos));
  }

  Future<VfsConnectionConfig?> _pickOrCreateConnection(
    VfsProtocol protocol,
  ) async {
    final connsRes = await ref
        .read(remoteConnectionRepositoryProvider)
        .listConnections(protocol: protocol);
    if (!mounted) return null;
    final list = connsRes.valueOrNull ?? const <VfsConnectionConfig>[];
    final choice = await showEchoModal<String>(
      context: context,
      maxWidth: 400,
      builder: (dialogCtx) {
        final tokens = EchoStyleTokens.of(dialogCtx);
        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              EchoModalHeader(
                title: '重新关联连接',
                centered: false,
                onClose: () => Navigator.of(dialogCtx).pop(),
              ),
              const SizedBox(height: 10),
              if (list.isEmpty)
                Text(
                  '暂无可用的 ${protocol.dbValue.toUpperCase()} 连接，请前往「导入」添加新连接后再试。',
                  style: TextStyle(
                    color: tokens.textSecondary,
                    fontSize: 13,
                  ),
                )
              else
                for (final conn in list)
                  ListTile(
                    title: Text(conn.name),
                    subtitle: Text(
                      conn.endpointUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => Navigator.of(dialogCtx).pop(conn.id),
                  ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  EchoPillButton(
                    label: '取消',
                    compact: true,
                    onTap: () => Navigator.of(dialogCtx).pop(),
                  ),
                  const SizedBox(width: 8),
                  EchoPillButton(
                    label: '新建并关联',
                    compact: true,
                    primary: true,
                    onTap: () => Navigator.of(dialogCtx).pop('__create__'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
    if (!mounted || choice == null) return null;
    if (choice == '__create__') {
      return _createConnectionInFlow(protocol);
    }
    for (final c in list) {
      if (c.id == choice) return c;
    }
    return null;
  }

  Future<VfsConnectionConfig?> _createConnectionInFlow(
    VfsProtocol protocol,
  ) async {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController(
      text: protocol == VfsProtocol.smb ? 'smb://' : 'https://',
    );
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    try {
      return await showEchoModal<VfsConnectionConfig>(
        context: context,
        maxWidth: 400,
        builder: (dialogCtx) {
          final tokens = EchoStyleTokens.of(dialogCtx);
          String? formError;
          var saving = false;
          return StatefulBuilder(
            builder: (ctx, setDialogState) {
              return SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    EchoModalHeader(
                      title: '新建 ${protocol.dbValue.toUpperCase()} 连接',
                      centered: false,
                      onClose: () => Navigator.of(dialogCtx).pop(),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: '连接名称'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: urlCtrl,
                      decoration: InputDecoration(
                        labelText: protocol == VfsProtocol.smb
                            ? 'SMB 地址（smb://主机/共享名）'
                            : '服务地址（https://...）',
                      ),
                    ),
                    if (protocol != VfsProtocol.rss) ...<Widget>[
                      const SizedBox(height: 8),
                      TextField(
                        controller: userCtrl,
                        decoration:
                            const InputDecoration(labelText: '用户名（可选）'),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: passCtrl,
                        obscureText: true,
                        decoration:
                            const InputDecoration(labelText: '密码（可选）'),
                      ),
                    ],
                    if (formError != null) ...<Widget>[
                      const SizedBox(height: 8),
                      Text(
                        formError!,
                        style: TextStyle(color: tokens.danger, fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        EchoPillButton(
                          label: '取消',
                          compact: true,
                          onTap: () => Navigator.of(dialogCtx).pop(),
                        ),
                        const SizedBox(width: 8),
                        EchoPillButton(
                          label: saving ? '保存中...' : '保存并关联',
                          compact: true,
                          primary: true,
                          loading: saving,
                          onTap: saving
                              ? null
                              : () async {
                                  setDialogState(() {
                                    saving = true;
                                    formError = null;
                                  });
                                  final creds = (userCtrl.text.isNotEmpty ||
                                          passCtrl.text.isNotEmpty)
                                      ? VfsCredentials(
                                          username: userCtrl.text.trim(),
                                          password: passCtrl.text,
                                        )
                                      : null;
                                  final res = await ref
                                      .read(
                                        remoteConnectionRepositoryProvider,
                                      )
                                      .saveConnection(
                                        protocol: protocol,
                                        name: nameCtrl.text,
                                        endpointUrl: urlCtrl.text,
                                        credentials: creds,
                                      );
                                  if (!dialogCtx.mounted) return;
                                  res.fold(
                                    onOk: (conn) {
                                      ref.invalidate(
                                        remoteConnectionsProvider(protocol),
                                      );
                                      Navigator.of(dialogCtx).pop(conn);
                                    },
                                    onErr: (err) => setDialogState(() {
                                      saving = false;
                                      formError = err.message;
                                    }),
                                  );
                                },
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      );
    } finally {
      nameCtrl.dispose();
      urlCtrl.dispose();
      userCtrl.dispose();
      passCtrl.dispose();
    }
  }

  Future<void> _relinkPodcastConnection(String containerId) async {
    final chosen = await _pickOrCreateConnection(VfsProtocol.rss);
    if (chosen == null || !mounted) return;
    final res = await ref.read(importRepositoryProvider).relinkPodcastConnection(
          containerId: containerId,
          connectionId: chosen.id,
        );
    if (!mounted) return;
    res.fold(
      onOk: (_) {
        ref.read(libraryRefreshTickProvider.notifier).state++;
        showEchoToast(context, '已重新关联至「${chosen.name}」');
      },
      onErr: (err) => showEchoToast(context, err.message, isError: true),
    );
  }

  Future<void> _relinkMediaSource(String mediaId) async {
    final detailRes = await ref.read(mediaDetailProvider(mediaId).future);
    if (!mounted) return;
    final detail = detailRes.valueOrNull;
    if (detail != null &&
        detail.sourceStatus == LibrarySourceStatusVm.sourceUnavailable) {
      final protocol = VfsProtocol.parse(detail.sourceScheme);
      if (protocol != null) {
        final chosen = await _pickOrCreateConnection(protocol);
        if (chosen == null || !mounted) return;
        final res =
            await ref.read(importRepositoryProvider).relinkMediaConnection(
                  mediaId: mediaId,
                  connectionId: chosen.id,
                );
        if (!mounted) return;
        res.fold(
          onOk: (_) {
            ref.read(libraryRefreshTickProvider.notifier).state++;
            showEchoToast(context, '已重新关联至「${chosen.name}」');
          },
          onErr: (err) => showEchoToast(context, err.message, isError: true),
        );
        return;
      }
    }

    final picker = ref.read(localMediaPickerProvider);
    final picked = await picker(mediaType: 'video', allowMultiple: false);
    if (picked == null || picked.filePaths.isEmpty || !mounted) return;

    final repo = ref.read(importRepositoryProvider);
    final res = await repo.relinkMissingMedia(
      mediaId: mediaId,
      newFilePath: picked.filePaths.first,
    );
    if (!mounted) return;
    res.fold(
      onOk: (_) => showEchoToast(context, '已重新定位原文件，所有字幕、切片与闪卡已保留'),
      onErr: (err) => showEchoToast(context, err.message, isError: true),
    );
  }

  Future<void> _openAddEpisodes(String containerId) async {
    await showEchoModal<void>(
      context: context,
      maxWidth: 680,
      builder: (_) => AddEpisodesSheet(containerId: containerId),
    );
  }

  Future<void> _handleSmartDeleteMedia(String mediaId) async {
    final service = ref.read(smartDeleteServiceProvider);
    final impactRes = await service.inspectMediaReferences(mediaId);
    if (!mounted) return;
    if (impactRes.isErr) {
      showEchoToast(context, impactRes.errorOrNull!.message, isError: true);
      return;
    }
    final detailRes =
        await ref.read(libraryRepositoryProvider).loadMediaDetail(mediaId);
    if (!mounted) return;
    final title = detailRes.valueOrNull?.title ?? '媒体';
    final mode = await showSmartDeleteDialog(
      context,
      title: title,
      impact: smartDeleteImpactToVm(impactRes.valueOrNull!),
    );
    if (mode == null || !mounted) return;

    final coordinator = ref.read(clipSaveCoordinatorProvider);
    final activeLibraryId = ref.read(activeStudyLibraryIdProvider);
    if (coordinator != null &&
        coordinator.deferDeleteIfInFlight(
          libraryId: activeLibraryId,
          mediaId: mediaId,
          mode: mode,
        )) {
      setState(() => _selectedMediaId = null);
      showEchoToast(
        context,
        '已安排移除，当前切片保存完成后自动释放（原始本地文件未受影响）',
      );
      return;
    }

    final delRes = await service.deleteMedia(mediaId: mediaId, mode: mode);
    if (!mounted) return;
    delRes.fold(
      onOk: (report) {
        final quarantine = ref.read(libraryBackfillQuarantineStoreProvider);
        if (quarantine != null) {
          unawaited(quarantine.remove(activeLibraryId.value, mediaId));
        }
        setState(() => _selectedMediaId = null);
        ref.read(libraryRefreshTickProvider.notifier).state++;
        showEchoToast(
          context,
          mode == SmartDeleteMode.keepLearningRecords &&
                  report.detachedClipCount > 0
              ? '已移除原资源并保留 ${report.detachedClipCount} 条切片学习记录'
              : '已从资料库移除（原始本地文件未受影响）',
        );
      },
      onErr: (err) => showEchoToast(context, err.message, isError: true),
    );
  }

  Future<void> _handleSmartDeleteSeries(String containerId) async {
    final service = ref.read(smartDeleteServiceProvider);
    final impactRes = await service.inspectSeriesReferences(containerId);
    if (!mounted) return;
    if (impactRes.isErr) {
      showEchoToast(context, impactRes.errorOrNull!.message, isError: true);
      return;
    }
    final detailRes =
        await ref.read(libraryRepositoryProvider).loadSeriesDetail(containerId);
    if (!mounted) return;
    final title = detailRes.valueOrNull?.title ?? '剧集';
    final mode = await showSmartDeleteDialog(
      context,
      title: title,
      impact: smartDeleteImpactToVm(impactRes.valueOrNull!),
      isSeries: true,
    );
    if (mode == null || !mounted) return;

    final coordinator = ref.read(clipSaveCoordinatorProvider);
    final activeLibraryId = ref.read(activeStudyLibraryIdProvider);
    final episodeIds = detailRes.valueOrNull?.episodes
            .map((e) => e.id)
            .toList(growable: false) ??
        const <String>[];
    if (coordinator != null &&
        coordinator.deferSeriesDeleteIfInFlight(
          libraryId: activeLibraryId,
          containerId: containerId,
          episodeIds: episodeIds,
          mode: mode,
        )) {
      setState(() => _selectedContainerId = null);
      showEchoToast(
        context,
        '已安排移除剧集，当前切片保存完成后自动释放（原始本地文件未受影响）',
      );
      return;
    }

    final delRes =
        await service.deleteSeries(containerId: containerId, mode: mode);
    if (!mounted) return;
    delRes.fold(
      onOk: (_) {
        final quarantine = ref.read(libraryBackfillQuarantineStoreProvider);
        if (quarantine != null) {
          unawaited(
            quarantine.remove(
              activeLibraryId.value,
              '$containerId:${episodeIds.length}',
            ),
          );
          unawaited(quarantine.remove(activeLibraryId.value, containerId));
        }
        setState(() => _selectedContainerId = null);
        ref.read(libraryRefreshTickProvider.notifier).state++;
        showEchoToast(context, '已移除剧集（原始本地文件未受影响）');
      },
      onErr: (err) => showEchoToast(context, err.message, isError: true),
    );
  }

  Future<void> _openMediaInPlayer(
    String mediaId, {
    int initialPositionMs = 0,
    bool autoAdvanceFromPreviousOutro = false,
    bool autoPlayOnOpen = false,
    int? reservedOpenGen,
  }) async {
    final openGen = reservedOpenGen ?? ++_openGeneration;
    if (openGen != _openGeneration) return;
    final isWindowsHost = ref.read(smbEnableWindowsUncProvider);
    final detailRes = await ref.read(mediaDetailProvider(mediaId).future);
    if (!mounted || openGen != _openGeneration) return;
    if (detailRes.isErr) {
      showEchoToast(context, detailRes.errorOrNull!.message, isError: true);
      return;
    }

    final detail = detailRes.valueOrNull!;
    if (detail.sourceStatus == LibrarySourceStatusVm.sourceUnavailable) {
      showEchoToast(
        context,
        '来源不可用：关联的全局连接已移除，请重新关联',
        isError: true,
      );
      return;
    }
    if (detail.sourceStatus == LibrarySourceStatusVm.offline) {
      showEchoToast(
        context,
        '${detail.title} 离线，已保持当前播放',
        isError: true,
      );
      return;
    }

    var effectiveUri = detail.sourceUri;
    BookmarkAccessHandle? pendingBookmarkHandle;
    Uri? pendingProxyUri;
    void releasePendingHandles() {
      final bm = pendingBookmarkHandle;
      if (bm != null) {
        pendingBookmarkHandle = null;
        unawaited(bm.release());
      }
      final uri = pendingProxyUri;
      if (uri != null) {
        pendingProxyUri = null;
        _streamProxy.unregister(uri);
      }
    }
    try {
    if (detail.sourceScheme == 'local' &&
        MediaSourceHandle.isManagedLocalReference(detail.sourceUri)) {
      final accessRes = await ref
          .read(securityBookmarkServiceProvider)
          .acquireAccess(detail.sourceUri);
      if (!mounted || openGen != _openGeneration) {
        if (accessRes.isOk) {
          await accessRes.valueOrNull!.release();
        }
        return;
      }
      if (accessRes.isErr) {
        showEchoToast(context, accessRes.errorOrNull!.message, isError: true);
        return;
      }
      final handle = accessRes.valueOrNull!;
      pendingBookmarkHandle = handle;
      effectiveUri = handle.resolvedPath;
      if (handle.status == BookmarkResolveStatus.staleRefreshed &&
          handle.refreshedBookmark != null) {
        unawaited(
          ref.read(importRepositoryProvider).updateResolvedBookmark(
                mediaId: detail.id,
                refreshedBookmark: handle.refreshedBookmark!,
              ),
        );
      }
    } else if (detail.sourceScheme == 'smb') {
      final smbRes = validateSmbUrl(detail.sourceUri);
      final injectedTransport = ref.read(smbTransportProvider);
      final connRepo = ref.read(remoteConnectionRepositoryProvider);
      final connId = detail.sourceConnId;
      if (connId == null || connId.isEmpty) {
        showEchoToast(
          context,
          '来源不可用：关联的 SMB 连接已移除，请重新关联',
          isError: true,
        );
        return;
      }
      final connRes = await connRepo.getConnection(connId);
      if (!mounted || openGen != _openGeneration) return;
      final conn = connRes.valueOrNull;
      if (conn == null) {
        showEchoToast(
          context,
          '来源不可用：关联的 SMB 连接已移除，请重新关联',
          isError: true,
        );
        return;
      }
      final canUseProxy =
          smbRes.isOk && (!isWindowsHost || injectedTransport == null);
      var smbPlayable = false;
      if (smbRes.isOk) {
        final ep = smbRes.valueOrNull!;
        if (canUseProxy) {
          final credsRes = await connRepo.loadCredentials(conn.id);
          if (!mounted || openGen != _openGeneration) return;
          if (credsRes.isErr) {
            showEchoToast(context, credsRes.errorOrNull!.message, isError: true);
            return;
          }
          final adapter = ref.read(vfsAdapterFactoryProvider)(
            conn,
            credsRes.valueOrNull,
          );
          final connEpRes = validateSmbUrl(conn.endpointUrl);
          var relPath = ep.basePath;
          if (connEpRes.isOk) {
            final basePrefix =
                normalizeRemotePath(connEpRes.valueOrNull!.basePath);
            if (basePrefix != '/' && relPath.startsWith(basePrefix)) {
              relPath = relPath.substring(basePrefix.length);
            }
          }
          final normRel = normalizeRemotePath(relPath);
          final nameSegments = normRel
              .split('/')
              .where((s) => s.isNotEmpty)
              .toList(growable: false);
          final proxyFileName =
              nameSegments.isNotEmpty ? nameSegments.last : detail.title;
          var proxyUri = await _streamProxy.register(
            adapter,
            normRel,
            fileName: proxyFileName,
          );
          pendingProxyUri = proxyUri;
          if (!mounted || openGen != _openGeneration) return;
          effectiveUri = proxyUri.toString();
          var probe = await probeLoopbackStreamProxy(proxyUri);
          if (!mounted || openGen != _openGeneration) return;
          if (probe.isConnectivityError) {
            try {
              final rebound = await _streamProxy.rebind();
              if (!mounted || openGen != _openGeneration) return;
              if (rebound) {
                final retriedUri = _streamProxy.resolveCurrentUri(proxyUri);
                if (retriedUri != null) {
                  proxyUri = retriedUri;
                  pendingProxyUri = retriedUri;
                  effectiveUri = retriedUri.toString();
                  probe = await probeLoopbackStreamProxy(retriedUri);
                }
              }
            } catch (e) {
              probe = (
                failure: '${probe.failure} (rebind failed: $e)',
                isConnectivityError: true,
              );
            }
          }
          if (!mounted || openGen != _openGeneration) return;
          if (probe.failure != null) {
            showEchoToast(
              context,
              'SMB 串流代理自检失败：${probe.failure}',
              isError: true,
              duration: const Duration(seconds: 10),
            );
          }
          smbPlayable = true;
        } else if (isWindowsHost) {
          effectiveUri = ep.toUncPath('/');
          smbPlayable = true;
        }
      }
      if (!smbPlayable) {
        if (!mounted || openGen != _openGeneration) return;
        showEchoToast(
          context,
          '来源不可用：SMB 连接不存在或不可用，请重新关联',
          isError: true,
        );
        return;
      }
    }

    Map<String, String>? playbackHeaders;
    if (detail.sourceScheme == 'webdav') {
      final connId = detail.sourceConnId;
      if (connId == null || connId.isEmpty) {
        showEchoToast(
          context,
          '来源不可用：关联的 WebDAV 连接已移除，请重新关联',
          isError: true,
        );
        return;
      }
      final connRepo = ref.read(remoteConnectionRepositoryProvider);
      final connRes = await connRepo.getConnection(connId);
      if (!mounted || openGen != _openGeneration) return;
      if (connRes.isErr || connRes.valueOrNull == null) {
        showEchoToast(
          context,
          '来源不可用：关联的 WebDAV 连接已移除，请重新关联',
          isError: true,
        );
        return;
      }
      final credsRes = await connRepo.loadCredentials(connId);
      if (!mounted || openGen != _openGeneration) return;
      if (credsRes.isErr) {
        showEchoToast(context, credsRes.errorOrNull!.message, isError: true);
        return;
      }
      final creds = credsRes.valueOrNull;
      if (creds != null &&
          (creds.username.isNotEmpty || creds.password.isNotEmpty)) {
        playbackHeaders = <String, String>{
          'Authorization': creds.toBasicAuthHeader(),
        };
      }
    }

    final cefrLabel = ref.read(activeCefrLevelProvider).label;
    final snapshotPort = ref.read(playerSubtitleSnapshotPortProvider);
    final List<PlayerCueItem> playerCues;
    final String? primaryLanguageCode;
    final String? primaryTrackBindingId;
    final String? effectiveSubtitleDigest;
    final String primarySlotLabel;
    final String secondarySlotLabel;
    final int secondaryOffsetMs;
    final SubtitleLanguageMatchStatus primaryLanguageMatchStatus;
    if (snapshotPort != null) {
      final libraryId = ref.read(activeStudyLibraryIdProvider);
      final snapRes = await snapshotPort.loadEffectiveSnapshot(
        libraryId,
        detail.id,
        cefrLevel: cefrLabel,
      );
      if (!mounted || openGen != _openGeneration) {
        releasePendingHandles();
        return;
      }
      if (snapRes.isErr) {
        releasePendingHandles();
        showEchoToast(context, snapRes.errorOrNull!.message, isError: true);
        return;
      }
      final snap = snapRes.valueOrNull!;
      primaryLanguageCode = snap.primaryLanguageCode;
      primaryTrackBindingId = snap.primaryBindingId;
      effectiveSubtitleDigest = computePlayerEffectiveSubtitleDigest(snap);
      primarySlotLabel = snap.primarySlotLabel;
      secondarySlotLabel = snap.secondarySlotLabel;
      secondaryOffsetMs = snap.secondaryOffsetMs;
      primaryLanguageMatchStatus = snap.primaryLanguageMatchStatus;
      playerCues = snap.cues
          .map(
            (c) => PlayerCueItem(
              index: c.index,
              startMs: c.startMs,
              endMs: c.endMs,
              text: c.text,
              translation: c.translation,
            ),
          )
          .toList(growable: false);
    } else {
      primaryLanguageCode = detail.primaryLanguageCode;
      primaryTrackBindingId = null;
      effectiveSubtitleDigest = null;
      primarySlotLabel = detail.primaryLanguageCode != null
          ? '主字幕 · ${detail.primaryLanguageCode}'
          : '未绑定主字幕';
      secondarySlotLabel = '未绑定副字幕';
      secondaryOffsetMs = 0;
      primaryLanguageMatchStatus = detail.primaryLanguageMatchStatus;
      playerCues = detail.cues
          .map(
            (c) => PlayerCueItem(
              index: c.index,
              startMs: c.startMs,
              endMs: c.endMs,
              text: c.text,
              translation: c.translation,
            ),
          )
          .toList(growable: false);
    }

    String? containerId;
    int skipIntroMs = 0;
    int skipOutroMs = 0;
    String? nextEpisodeId;
    String? seriesTitle;
    List<PlayerEpisodeSummary> seriesEpisodes = const <PlayerEpisodeSummary>[];
    final trackPersistence = ref.read(playerTrackAndSkipPersistenceProvider);
    if (trackPersistence != null) {
      final ctxRes = await trackPersistence.loadEpisodeLaunchContext(detail.id);
      if (!mounted || openGen != _openGeneration) return;
      final launchCtx = ctxRes.valueOrNull;
      if (launchCtx != null) {
        containerId = launchCtx.containerId;
        skipIntroMs = launchCtx.skipConfig.introDurationMs;
        skipOutroMs = launchCtx.skipConfig.outroDurationMs;
        nextEpisodeId = launchCtx.nextEpisodeId;
      }
    }
    if (containerId != null && containerId.isNotEmpty) {
      final seriesRes = await ref
          .read(libraryRepositoryProvider)
          .loadSeriesDetail(containerId);
      if (!mounted || openGen != _openGeneration) return;
      final seriesDetail = seriesRes.valueOrNull;
      if (seriesDetail != null && seriesDetail.episodes.isNotEmpty) {
        seriesTitle = seriesDetail.title;
        seriesEpisodes = seriesDetail.episodes
            .map(
              (ep) => PlayerEpisodeSummary(
                id: ep.id,
                episodeOrder: ep.episodeOrder,
                title: ep.title,
                durationMs: ep.durationMs,
                lastPositionMs: ep.lastPositionMs,
                sourceLabel: ep.sourceLabel,
                isOffline: ep.sourceStatus == MediaSourceStatus.offline ||
                    ep.sourceStatus == MediaSourceStatus.sourceUnavailable ||
                    ep.sourceStatus == MediaSourceStatus.missing,
              ),
            )
            .toList(growable: false);
      }
    }

    // Re-resolve pendingProxyUri in case another caller rebound the proxy while
    // we were awaiting subtitle snapshots or launch context.
    final currentPendingProxy = pendingProxyUri;
    if (currentPendingProxy != null) {
      final latestProxyUri = _streamProxy.resolveCurrentUri(currentPendingProxy);
      if (latestProxyUri != null) {
        pendingProxyUri = latestProxyUri;
        effectiveUri = latestProxyUri.toString();
      }
    }

    releaseActivePlaybackBookmark();
    if (_activeProxyUri != pendingProxyUri) {
      releaseActiveProxyUri();
    }
    _activePlaybackBookmark = pendingBookmarkHandle;
    _activeProxyUri = pendingProxyUri;
    pendingBookmarkHandle = null;
    pendingProxyUri = null;
    widget.onMiniPlayerChanged?.call(null);
    widget.onMediaOpenCommitted?.call();
    final nextRequest = PlayerLaunchRequest(
      mediaId: detail.id,
      title: detail.title,
      sourceScheme: detail.sourceScheme,
      sourceUri: effectiveUri,
      initialPositionMs: initialPositionMs,
      primaryLanguageCode: primaryLanguageCode,
      primaryTrackBindingId: primaryTrackBindingId,
      effectiveSubtitleDigest: effectiveSubtitleDigest,
      primarySlotLabel: primarySlotLabel,
      secondarySlotLabel: secondarySlotLabel,
      secondaryOffsetMs: secondaryOffsetMs,
      primaryLanguageMatchStatus: primaryLanguageMatchStatus,
      httpHeaders: playbackHeaders,
      containerId: containerId,
      skipIntroMs: skipIntroMs,
      skipOutroMs: skipOutroMs,
      nextEpisodeId: nextEpisodeId,
      autoAdvanceFromPreviousOutro: autoAdvanceFromPreviousOutro,
      autoPlayOnOpen: autoPlayOnOpen,
      seriesTitle: seriesTitle,
      seriesEpisodes: seriesEpisodes,
      cues: playerCues,
    );
    // Ensure immediate re-entry of an identical PlayerLaunchRequest never
    // reuses an exited autoDispose controller awaiting disposal.
    ref.invalidate(intensivePlayerControllerProvider(nextRequest));
    setState(() {
      _selectedMediaId = mediaId;
      _activePlayerRequest = nextRequest;
    });
    } finally {
      releasePendingHandles();
    }
  }

  /// Atomic in-player episode switch (ADR-0012 / #354):
  /// 1. Flushes current episode's `last_position_ms`;
  /// 2. Restarts completed targets (`>= 95%`) from `00:00`, else resumes at
  ///    persisted `last_position_ms`;
  /// 3. Increments `_openGeneration` inside `_openMediaInPlayer` to prevent
  ///    stale rapid-switch overwrites and auto-plays on switch;
  /// 4. On offline/invalid target source, shows error toast and keeps the
  ///    current episode playing transactionally without deleting learning data.
  Future<void> _switchEpisodeInPlayer(String targetMediaId) async {
    final currentRequest = _activePlayerRequest;
    if (currentRequest == null || currentRequest.mediaId == targetMediaId) {
      return;
    }
    PlayerEpisodeSummary? summary;
    for (final ep in currentRequest.seriesEpisodes) {
      if (ep.id == targetMediaId) {
        summary = ep;
        break;
      }
    }
    if (summary != null && summary.isOffline) {
      final epNum = summary.episodeOrder > 0 ? summary.episodeOrder : 1;
      showEchoToast(
        context,
        'Ep$epNum 离线，已保持当前播放',
        isError: true,
      );
      return;
    }

    // Reserve a monotonic generation BEFORE awaiting flush so rapid episode
    // taps immediately supersede and cancel earlier in-flight switches.
    final switchGen = ++_openGeneration;

    // Flush old episode progress before loading target episode.
    final prevController = ref.read(
      intensivePlayerControllerProvider(currentRequest).notifier,
    );
    await prevController.flushPlaybackPositionNow();
    if (!mounted || switchGen != _openGeneration) return;

    var targetResumeMs = summary?.resumePositionMs ?? 0;
    if (summary == null) {
      final detailRes = await ref.read(mediaDetailProvider(targetMediaId).future);
      if (!mounted || switchGen != _openGeneration) return;
      final detail = detailRes.valueOrNull;
      if (detail != null) {
        targetResumeMs = PlayerEpisodeSummary(
          id: detail.id,
          episodeOrder: 0,
          title: detail.title,
          durationMs: detail.durationMs,
          lastPositionMs: detail.lastPositionMs,
          sourceLabel: detail.sourceLabel,
          isOffline: detail.sourceStatus == LibrarySourceStatusVm.offline ||
              detail.sourceStatus == LibrarySourceStatusVm.sourceUnavailable ||
              detail.sourceStatus == LibrarySourceStatusVm.missing,
        ).resumePositionMs;
      }
    }

    await _openMediaInPlayer(
      targetMediaId,
      initialPositionMs: targetResumeMs,
      autoPlayOnOpen: true,
      reservedOpenGen: switchGen,
    );
    if (mounted && switchGen == _openGeneration) {
      ref.read(libraryRefreshTickProvider.notifier).state++;
    }
  }

  void _handlePlayerBack() {
    _openGeneration++;
    final request = _activePlayerRequest;
    if (request == null || _handlingPlayerExit) return;
    final engine = ref.read(playerMediaEngineProvider);
    final shouldKeepMiniPlayer = ref.read(playerExitBehaviorProvider) ==
            PlayerExitBehavior.miniFloatingPlayer &&
        engine.currentState.isPlaying;
    if (shouldKeepMiniPlayer) {
      final controller =
          ref.read(intensivePlayerControllerProvider(request).notifier);
      final liveReq =
          ref.read(intensivePlayerControllerProvider(request)).launchRequest;
      final playback = engine.currentState;
      final livePosMs = (playback.sourceUri == null ||
              playback.sourceUri == liveReq.playableUri)
          ? playback.position.inMilliseconds
          : 0;
      final miniReq = livePosMs > 0
          ? _copyPlayerRequestWithUri(
              liveReq,
              sourceUri: liveReq.sourceUri,
              initialPositionMs: livePosMs,
              autoPlayOnOpen: playback.isPlaying,
            )
          : liveReq;
      unawaited(controller.handleExitPlayer().whenComplete(() {
        if (!mounted) return;
        ref.read(libraryRefreshTickProvider.notifier).state++;
      }));
      widget.onMiniPlayerChanged?.call(miniReq);
      setState(() => _activePlayerRequest = null);
      return;
    }
    _handlingPlayerExit = true;
    final controller =
        ref.read(intensivePlayerControllerProvider(request).notifier);
    widget.onMiniPlayerChanged?.call(null);
    unawaited(() async {
      try {
        await controller.handleExitPlayer();
      } finally {
        _handlingPlayerExit = false;
        final isStillClosingRequest =
            !mounted || identical(_activePlayerRequest, request);
        if (isStillClosingRequest) {
          releaseActivePlaybackBookmark();
          releaseActiveProxyUri();
        }
        if (!mounted) {
          _activePlayerRequest = null;
        } else {
          // Refresh detail/series/library projections so 继续学习 reads the
          // just-persisted position instead of its pre-play cached snapshot.
          ref.read(libraryRefreshTickProvider.notifier).state++;
          if (identical(_activePlayerRequest, request)) {
            setState(() => _activePlayerRequest = null);
          }
        }
      }
    }());
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<({String mediaId, int timestampMs})?>(
      pendingSourceJumpProvider,
      (_, next) {
        if (next == null) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ref.read(pendingSourceJumpProvider.notifier).state = null;
          unawaited(
            _openMediaInPlayer(
              next.mediaId,
              initialPositionMs: next.timestampMs,
            ),
          );
        });
      },
    );

    final pages = <EchoNavPage>[
      EchoNavPage(
        key: const ValueKey<String>('library_route_home'),
        name: '/library',
        child: LibraryHomeView(
          onOpenMedia: (entry) {
            if (entry.isContainer) {
              setState(() => _selectedContainerId = entry.id);
            } else {
              setState(() => _selectedMediaId = entry.id);
            }
          },
          onNavigateImport: () => ref.read(activeTabProvider.notifier).state =
              EchoNavTab.importCenter,
        ),
      ),
      if (_selectedContainerId != null)
        EchoNavPage(
          key: ValueKey<String>('library_route_series_$_selectedContainerId'),
          name: '/library/series/$_selectedContainerId',
          onPop: () => setState(() => _selectedContainerId = null),
          child: SeriesDetailView(
            containerId: _selectedContainerId!,
            onBack: () => setState(() => _selectedContainerId = null),
            onOpenEpisode: (epId) => setState(() => _selectedMediaId = epId),
            onAddEpisodes: () => _openAddEpisodes(_selectedContainerId!),
            onScrapeCover: () => unawaited(
              showSeriesCoverScraperDialog(
                context: context,
                ref: ref,
                containerId: _selectedContainerId!,
              ),
            ),
            onRefreshPodcast: (containerId) async {
              final res = await ref
                  .read(rssPodcastServiceProvider)
                  .refreshPodcastContainer(containerId);
              if (!mounted) {
                return const Err<int, EchoError>(
                  EchoError(code: EchoErrorCode.cancelled, message: '页面已关闭'),
                );
              }
              if (res.isOk) {
                ref.read(libraryRefreshTickProvider.notifier).state++;
              }
              return res.map((r) => r.addedCount);
            },
            onRelinkRssConnection: _relinkPodcastConnection,
            onSmartDelete: _handleSmartDeleteSeries,
          ),
        ),
      if (_selectedMediaId != null)
        EchoNavPage(
          key: ValueKey<String>('library_route_media_$_selectedMediaId'),
          name: '/library/media/$_selectedMediaId',
          onPop: () => setState(() => _selectedMediaId = null),
          child: MediaDetailView(
            mediaId: _selectedMediaId!,
            onBack: () => setState(() => _selectedMediaId = null),
            onRelinkSource: _relinkMediaSource,
            onSmartDelete: _handleSmartDeleteMedia,
            onOpenPlayer: (mediaId, {initialPositionMs = 0}) =>
                _openMediaInPlayer(
              mediaId,
              initialPositionMs: initialPositionMs,
            ),
          ),
        ),
      if (_activePlayerRequest != null)
        EchoNavPage(
          key: const ValueKey<String>('library_route_player'),
          name: '/library/player/${_activePlayerRequest!.mediaId}',
          onPop: _handlePlayerBack,
          child: IntensivePlayerView(
            // Keep a stable view identity across SMB loopback proxy rebinds,
            // retries, and in-fullscreen media switches so VideoState and its
            // fullscreen route stay mounted and bound to the live session (#353).
            key: const ValueKey<String>('active_intensive_player_view'),
            request: _activePlayerRequest!,
            onBack: _handlePlayerBack,
            onRetryPlayback: _retryActivePlayback,
            onTrackUpdated: (_) =>
                ref.read(libraryRefreshTickProvider.notifier).state++,
            onSelectEpisode: (episodeId) =>
                unawaited(_switchEpisodeInPlayer(episodeId)),
            onAdvanceToNextEpisode: _activePlayerRequest!.hasNextEpisode
                ? () => unawaited(
                      _openMediaInPlayer(
                        _activePlayerRequest!.nextEpisodeId!,
                        autoAdvanceFromPreviousOutro: true,
                      ),
                    )
                : null,
          ),
        ),
    ];

    return EchoNavigationStack(pages: pages);
  }
}
