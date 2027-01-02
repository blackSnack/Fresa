import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/clip_save_coordinator.dart';
import '../application/clip_use_case.dart';
import '../application/player_models.dart';
import '../application/player_providers.dart';
import '../application/player_subtitle_facades.dart';
import '../application/player_subtitle_ops.dart';

String _fmtMs(int milliseconds) {
  final safe = milliseconds.clamp(0, 24 * 60 * 60 * 1000);
  final minutes = (safe ~/ 60000).toString().padLeft(2, '0');
  final seconds = ((safe % 60000) ~/ 1000).toString().padLeft(2, '0');
  final millis = (safe % 1000).toString().padLeft(3, '0');
  return '$minutes:$seconds.$millis';
}

/// In-place V6 magnetic trimmer. Saving opens [TrimSaveModal] so the timeline
/// remains focused on range editing rather than metadata entry.
class MagneticClipperPanel extends ConsumerStatefulWidget {
  const MagneticClipperPanel({
    super.key,
    required this.request,
    required this.activeCue,
    required this.totalDurationMs,
    required this.onClose,
    this.onClipRangeChanged,
    this.onPreviewSeek,
    this.onPreviewSeekWithResult,
  });

  final PlayerLaunchRequest request;
  final PlayerCueItem? activeCue;
  final int totalDurationMs;
  final VoidCallback onClose;

  /// Host hook: clip In/Out changed, so the player can show clip-relative
  /// duration/progress. Null in standalone panel tests.
  final void Function(int startMs, int endMs)? onClipRangeChanged;

  /// Host hook: scrub the preview to an absolute media time inside the clip.
  final void Function(int positionMs)? onPreviewSeek;
  final Future<Result<void, EchoError>> Function(int positionMs)?
      onPreviewSeekWithResult;

  @override
  ConsumerState<MagneticClipperPanel> createState() =>
      _MagneticClipperPanelState();
}

enum _DragHandleMode {
  none,
  start,
  end,
  pan,
}

class _MagneticClipperPanelState extends ConsumerState<MagneticClipperPanel> {
  late PlayerClipSelection _selection;
  late StudyLibraryId _originLibraryId;
  double _zoomProgress = 0.0;
  late int _viewStartMs;
  late int _viewEndMs;
  late int _baseViewportSpanMs;
  bool _viewAdjusted = false;
  bool _selectionEdited = false;
  _DragHandleMode _dragMode = _DragHandleMode.none;
  PlayerClipSelection? _dragOriginSelection;
  int _dragAccumulatedMs = 0;
  int? _dragStartPlayheadMs;
  int? _dragPreviewPlayheadMs;
  int _dragPreviewGeneration = 0;
  Timer? _playheadSettleTimer;
  int? _snapLineMs;
  StreamSubscription<PlayerEngineSnapshot>? _auditionSub;
  Timer? _auditionTimer;
  Completer<void>? _auditionDone;
  PlayerPlaybackControlsFacade? _mediaEngine;
  late PlayerClipTimelineFacade _clipStrategy;
  ClipThumbnailFetcher? _thumbnailFetcherOverride;
  int _auditionGeneration = 0;
  bool _auditioning = false;
  bool _closing = false;
  bool _disposed = false;
  final Stopwatch _dragSeekClock = Stopwatch();

  // Timeline frame thumbnails keyed by the sample timestamp. Up to three
  // frames are fetched in parallel, in-flight results always land in the LRU
  // cache even when the viewport moved on, and rendering falls back to the
  // nearest cached frame while an exact tile is still being fetched. This
  // keeps zooming/panning responsive instead of flashing blank tiles or
  // repeatedly re-seeking the same frames.
  static const int _thumbnailCacheLimit = 192;
  static const int _maxThumbnailConcurrency = 3;
  final LinkedHashMap<int, Uint8List> _thumbnails =
      LinkedHashMap<int, Uint8List>();
  // Timestamps of the 12 evenly spaced samples for the CURRENT view. Only
  // these are rendered as exact targets, so stale cached frames from a
  // previous zoom window can never overlap or duplicate the active strip.
  final List<int> _targetSamples = <int>[];
  final Set<int> _thumbnailsInFlight = <int>{};
  final List<int> _thumbnailQueue = <int>[];
  final Map<int, int> _thumbnailAttempts = <int, int>{};
  final Map<int, Timer> _thumbnailRetryTimers = <int, Timer>{};
  Timer? _thumbnailDebounce;
  Timer? _wheelZoomIdleTimer;
  bool _wheelZooming = false;
  bool _thumbnailsSuspended = false;
  CancelToken _thumbnailCancelToken = CancelToken();
  int _thumbnailEpoch = 0;
  int _thumbnailActive = 0;
  bool _liveFrameAttempted = false;

  // Pinch-zoom gesture bookkeeping.
  final Set<int> _timelinePointers = <int>{};
  Offset? _timelinePointerDown;
  bool _timelineDragStarted = false;
  bool _timelineVerticalGesture = false;
  bool _pinching = false;
  double _pinchStartSpanMs = 1;
  int _pinchAnchorTimeMs = 0;
  double _pinchAnchorFraction = 0.5;

  double get _deepestSpanMs => _clipStrategy
      .deepestZoomSpanMs(
        durationMs: _safeDurationMs,
        maxClipDurationMs: _maxClipDurationMs,
      )
      .toDouble();

  int _safeDurationFor(MagneticClipperPanel panel) {
    final cueMax = panel.request.cues.fold<int>(
      0,
      (prev, cue) => cue.endMs > prev ? cue.endMs : prev,
    );
    return math.max(10000, math.max(panel.totalDurationMs, cueMax));
  }

  int get _safeDurationMs => _safeDurationFor(widget);

  int get _maxClipDurationMs => math.max(
        _clipStrategy.minSpanMs,
        ref.read(playerClipMaxDurationSecProvider) * 1000,
      );

  List<PlayerCueTimeSpan> get _cueSpans => widget.request.cues
      .map(
        (cue) => PlayerCueTimeSpan(
          startMs: cue.startMs,
          endMs: cue.endMs,
          label: cue.text,
        ),
      )
      .toList(growable: false);

  PlayerClipSelection _clampSelectionDuration(PlayerClipSelection selection) {
    final safeDuration = _safeDurationMs;
    final maxSpan = math.min(safeDuration, _maxClipDurationMs);
    if (selection.durationMs <= maxSpan) return selection;
    var end = selection.endMs;
    var start = end - maxSpan;
    if (start < 0) {
      start = 0;
      end = maxSpan;
    }
    if (end > safeDuration) {
      end = safeDuration;
      start = math.max(0, end - maxSpan);
    }
    return PlayerClipSelection(startMs: start, endMs: end);
  }

  PlayerClipSelection _selectionForCue(PlayerCueItem? cue) {
    final start = cue?.startMs ?? 0;
    final proposedEnd = cue == null
        ? math.min(5000, _safeDurationMs)
        : math.max(start + _clipStrategy.minSpanMs, cue.endMs);
    return _clampSelectionDuration(
      PlayerClipSelection(
        startMs: start.clamp(0, _safeDurationMs).toInt(),
        endMs: proposedEnd,
      ),
    );
  }

  void _resetViewport() {
    final cue = widget.activeCue;
    final cueLength =
        cue == null ? _selection.durationMs : cue.endMs - cue.startMs;
    final duration = _safeDurationMs;
    final deepest = _deepestSpanMs.toInt();
    final preferred = math.max(30000, cueLength * 4);
    _baseViewportSpanMs = preferred.clamp(deepest, duration).toInt();
    _zoomProgress = _clipStrategy.zoomProgressForSpan(
      durationMs: duration,
      maxClipDurationMs: _maxClipDurationMs,
      spanMs: _baseViewportSpanMs,
    );
    final center = cue == null
        ? (_selection.startMs + _selection.endMs) / 2
        : (cue.startMs + cue.endMs) / 2;
    final maxStart = math.max(0, duration - _baseViewportSpanMs);
    _viewStartMs =
        (center - _baseViewportSpanMs / 2).round().clamp(0, maxStart).toInt();
    _viewEndMs = _viewStartMs + _baseViewportSpanMs;
    _viewAdjusted = false;
  }

  @override
  void initState() {
    super.initState();
    _originLibraryId = ref.read(playerActiveLibraryIdProvider);
    _clipStrategy = ref.read(playerClipTimelineFacadeProvider);
    _selection = _selectionForCue(widget.activeCue);
    _resetViewport();
    _computeTargetSamples();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _clipStrategy = ref.read(playerClipTimelineFacadeProvider);
    _mediaEngine = ref.read(playerPlaybackControlsFacadeProvider);
    // Cache providers that async continuations need after the element may
    // already be deactivated: reading them lazily from timers or fetch
    // callbacks would hit "looking up a deactivated widget's ancestor".
    _thumbnailFetcherOverride = ref.read(clipThumbnailFetcherProvider);
    _scheduleThumbnailStrip();
    // Publish the initial clip selection so the player shows clip-relative
    // duration/progress and can clamp preview seeks to the clip. Deferred to
    // the end of the current frame: mutating the player controller here
    // synchronously would modify a provider while the tree is building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_disposed) {
        _syncClipRangeToController();
      }
    });
  }

  void _syncClipRangeToController() {
    widget.onClipRangeChanged?.call(_selection.startMs, _selection.endMs);
  }

  Future<Result<void, EchoError>> _scrubPreviewTo(
    int positionMs, {
    bool throttle = true,
  }) async {
    final seekWithResult = widget.onPreviewSeekWithResult;
    final seek = widget.onPreviewSeek;
    if (seekWithResult == null && seek == null) {
      return const Ok<void, EchoError>(null);
    }
    if (throttle &&
        _dragSeekClock.isRunning &&
        _dragSeekClock.elapsedMilliseconds < 60) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: 'preview seek throttled',
        ),
      );
    }
    _dragSeekClock
      ..reset()
      ..start();
    if (seekWithResult != null) {
      return seekWithResult(positionMs);
    }
    seek!(positionMs);
    return const Ok<void, EchoError>(null);
  }

  /// Computes the 12 timestamps for the current visible window synchronously
  /// so the very first build after a zoom/pan already renders cached frames or
  /// starts loading the right tiles instead of waiting for a post-frame tick.
  void _computeTargetSamples() {
    final targets = _clipStrategy.computeThumbnailSampleTimes(
      viewStartMs: _viewStartMs,
      viewEndMs: _viewEndMs,
      totalDurationMs: _safeDurationMs,
      prioritySampleMs: _selection.startMs,
      sampleCount: 12,
    );
    _targetSamples
      ..clear()
      ..addAll(targets);
  }

  Iterable<({int sampleMs, double left, double right, Uint8List bytes})>
      _visibleThumbnails(double viewportWidth) sync* {
    if (viewportWidth <= 0 || _targetSamples.isEmpty) return;
    final visibleSpan = math.max(1, _viewEndMs - _viewStartMs);
    final tileSpan = visibleSpan / 12;
    for (final sampleMs in _targetSamples) {
      var bytes = _thumbnails[sampleMs];
      if (bytes == null || bytes.isEmpty) {
        // Show the nearest cached frame within a reasonable distance while
        // the exact tile is still loading. This removes blank flashes while
        // zooming or panning without drawing a far-away unrelated frame.
        final maxDistance = (tileSpan * 0.85).round().clamp(1, 1 << 60);
        var bestDistance = maxDistance + 1;
        Uint8List? nearest;
        for (final entry in _thumbnails.entries) {
          final distance = (entry.key - sampleMs).abs();
          if (distance < bestDistance) {
            bestDistance = distance;
            nearest = entry.value;
          }
        }
        if (bestDistance <= maxDistance) bytes = nearest;
      }
      if (bytes == null || bytes.isEmpty) continue;
      final left = _timeToX((sampleMs - tileSpan / 2).round(), viewportWidth);
      final right = _timeToX((sampleMs + tileSpan / 2).round(), viewportWidth);
      if (right - left < 8) continue;
      yield (
        sampleMs: sampleMs,
        left: left,
        right: right,
        bytes: bytes,
      );
    }
  }

  @override
  void didUpdateWidget(covariant MagneticClipperPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_dragMode != _DragHandleMode.none) return;
    // Subtitle playback boundaries must never reset the user's zoom window or
    // edited clip selection. Only an actual media change, or the first time
    // the real video duration arrives before any manual interaction, resets.
    final mediaChanged = oldWidget.request.mediaId != widget.request.mediaId ||
        oldWidget.request.sourceUri != widget.request.sourceUri;
    if (mediaChanged) {
      _originLibraryId = ref.read(playerActiveLibraryIdProvider);
      _clearDragPreviewPlayhead();
      ++_thumbnailEpoch;
      _thumbnailCancelToken.cancel('clipper media changed');
      _thumbnailCancelToken = CancelToken();
      _liveFrameAttempted = false;
      _thumbnailQueue.clear();
      _thumbnails.clear();
      _thumbnailAttempts.clear();
      _thumbnailsInFlight.clear();
      for (final timer in _thumbnailRetryTimers.values) {
        timer.cancel();
      }
      _thumbnailRetryTimers.clear();
      setState(() {
        _selection = _selectionForCue(widget.activeCue);
        _selectionEdited = false;
        _resetViewport();
      });
      _scheduleThumbnailStrip();
      return;
    }
    final oldSafe = _safeDurationFor(oldWidget);
    final newSafe = _safeDurationMs;
    if (oldSafe != newSafe) {
      if (!_viewAdjusted && !_selectionEdited) {
        setState(() {
          _selection = _selectionForCue(widget.activeCue);
          _resetViewport();
        });
        _scheduleThumbnailStrip();
      } else {
        setState(() {
          _selection = _clampSelectionDuration(_selection);
          if (_viewEndMs > newSafe || _viewStartMs < 0) {
            final span = math.min(_viewEndMs - _viewStartMs, newSafe);
            final start =
                _viewStartMs.clamp(0, math.max(0, newSafe - span)).toInt();
            _viewStartMs = start;
            _viewEndMs = start + span;
          }
        });
        _scheduleThumbnailStrip();
      }
    }
  }

  static MediaSourceScheme _schemeFromString(String raw) =>
      MediaSourceScheme.tryParse(raw) ?? MediaSourceScheme.local;

  Future<Uint8List?> _fetchThumbnail(
    Duration position,
    CancelToken cancelToken,
  ) async {
    if (cancelToken.isCancelled) return null;
    final override = _thumbnailFetcherOverride;
    if (override != null) {
      return override(widget.request.playableUri, position);
    }
    if (_clipStrategy.hasThumbnailPort) {
      final engine = _mediaEngine;
      if (engine != null) {
        final livePosition = engine.currentState.position.inMilliseconds;
        final targetPosition = position.inMilliseconds;
        if (!_liveFrameAttempted &&
            targetPosition == _selection.startMs &&
            (livePosition - targetPosition).abs() <= 1000) {
          _liveFrameAttempted = true;
          try {
            final frame = await engine.captureCurrentFrameJpeg(maxWidth: 96);
            if (frame.isOk) return frame.valueOrNull;
          } catch (_) {
            // Fall through to the isolated thumbnail worker pool.
          }
        }
      }
      if (cancelToken.isCancelled) return null;
      final sourceRes = MediaSourceHandle.create(
        uri: widget.request.playableUri,
        scheme: _schemeFromString(widget.request.sourceScheme),
        httpHeaders: widget.request.httpHeaders ?? const <String, String>{},
      );
      if (sourceRes.isErr) return null;
      final thumbRes = await _clipStrategy.captureThumbnail(
        source: sourceRes.valueOrNull!,
        position: position,
        maxWidth: 96,
        cancelToken: cancelToken,
      );
      return thumbRes.valueOrNull;
    }
    return null;
  }

  /// Suspends and cancels in-flight timeline thumbnail workers while the save
  /// modal is open or the clipper is closing so thumbnail fetches never contend
  /// with clip audio extraction on loopback proxies or software video textures.
  void _suspendThumbnails(String reason) {
    _thumbnailsSuspended = true;
    ++_thumbnailEpoch;
    _thumbnailCancelToken.cancel(reason);
    _thumbnailCancelToken = CancelToken();
    _thumbnailDebounce?.cancel();
    _thumbnailDebounce = null;
    _thumbnailQueue.clear();
    for (final timer in _thumbnailRetryTimers.values) {
      timer.cancel();
    }
    _thumbnailRetryTimers.clear();
  }

  void _resumeThumbnails() {
    if (!mounted || _disposed || _closing) return;
    _thumbnailsSuspended = false;
    _scheduleThumbnailStrip();
  }

  void _putThumbnail(int sampleMs, Uint8List bytes) {
    _thumbnails.remove(sampleMs);
    _thumbnails[sampleMs] = bytes;
    while (_thumbnails.length > _thumbnailCacheLimit) {
      _thumbnails.remove(_thumbnails.keys.first);
    }
  }

  void _pruneThumbnailWindow() {
    final targetSet = _targetSamples.toSet();
    _thumbnailQueue.removeWhere(
      (sampleMs) =>
          !targetSet.contains(sampleMs) ||
          _thumbnails.containsKey(sampleMs) ||
          _thumbnailsInFlight.contains(sampleMs),
    );
    final staleRetries = _thumbnailRetryTimers.entries
        .where((entry) => !targetSet.contains(entry.key))
        .toList(growable: false);
    for (final entry in staleRetries) {
      entry.value.cancel();
      _thumbnailRetryTimers.remove(entry.key);
    }
    _thumbnailAttempts
        .removeWhere((sampleMs, _) => !targetSet.contains(sampleMs));
  }

  void _syncThumbnailQueue() {
    final desired = <int>[];
    for (final sampleMs in _targetSamples) {
      if (_thumbnails.containsKey(sampleMs) ||
          _thumbnailsInFlight.contains(sampleMs)) {
        continue;
      }
      if (_thumbnailQueue.contains(sampleMs)) {
        desired.add(sampleMs);
        continue;
      }
      if ((_thumbnailAttempts[sampleMs] ?? 0) >= 3) continue;
      desired.add(sampleMs);
    }
    _thumbnailQueue
      ..clear()
      ..addAll(desired);
  }

  /// Schedules evenly spaced frames across the currently visible timeline.
  /// This intentionally samples the whole viewport rather than just the
  /// active subtitle cue, so the strip remains a real video overview.
  void _scheduleThumbnailStrip({bool immediate = true}) {
    _computeTargetSamples();
    if (_thumbnailsSuspended || _closing || _disposed) {
      _thumbnailDebounce?.cancel();
      _thumbnailDebounce = null;
      return;
    }
    if (!immediate) {
      _thumbnailDebounce?.cancel();
      _thumbnailDebounce = Timer(const Duration(milliseconds: 90), () {
        _thumbnailDebounce = null;
        if (!mounted || _thumbnailsSuspended || _closing || _disposed) return;
        _pruneThumbnailWindow();
        _syncThumbnailQueue();
        _pumpThumbnailQueue();
      });
      return;
    }
    _thumbnailDebounce?.cancel();
    _thumbnailDebounce = null;
    _pruneThumbnailWindow();
    _syncThumbnailQueue();
    _pumpThumbnailQueue();
  }

  void _retryThumbnail(int sampleMs, int epoch) {
    // Fake/test engines intentionally have no decodable video frames; do not
    // leave delayed timers behind when there is no extraction backend. The
    // fetcher override is cached from didChangeDependencies, so this check
    // never touches ref once the element is deactivated.
    if (_thumbnailFetcherOverride == null && !_clipStrategy.hasThumbnailPort) {
      return;
    }
    if (epoch != _thumbnailEpoch ||
        !mounted ||
        _thumbnailsSuspended ||
        _closing ||
        _disposed ||
        !_targetSamples.contains(sampleMs) ||
        _thumbnails.containsKey(sampleMs)) {
      return;
    }
    final attempts = _thumbnailAttempts[sampleMs] ?? 0;
    if (attempts >= 3) return;
    _thumbnailAttempts[sampleMs] = attempts + 1;
    _thumbnailRetryTimers.remove(sampleMs)?.cancel();
    late final Timer timer;
    timer = Timer(const Duration(milliseconds: 350), () {
      if (identical(_thumbnailRetryTimers[sampleMs], timer)) {
        _thumbnailRetryTimers.remove(sampleMs);
      }
      if (!mounted ||
          _thumbnailsSuspended ||
          _closing ||
          _disposed ||
          epoch != _thumbnailEpoch ||
          !_targetSamples.contains(sampleMs) ||
          _thumbnails.containsKey(sampleMs) ||
          _thumbnailsInFlight.contains(sampleMs)) {
        return;
      }
      if (!_thumbnailQueue.contains(sampleMs)) {
        _thumbnailQueue.add(sampleMs);
      }
      _pumpThumbnailQueue();
    });
    _thumbnailRetryTimers[sampleMs] = timer;
  }

  void _pumpThumbnailQueue() {
    if (!mounted || _thumbnailsSuspended || _closing || _disposed) return;
    while (_thumbnailActive < _maxThumbnailConcurrency &&
        _thumbnailQueue.isNotEmpty) {
      final sampleMs = _thumbnailQueue.removeAt(0);
      if (_thumbnails.containsKey(sampleMs) ||
          _thumbnailsInFlight.contains(sampleMs)) {
        continue;
      }
      _startThumbnailFetch(sampleMs);
    }
  }

  void _startThumbnailFetch(int sampleMs) {
    final requestEpoch = _thumbnailEpoch;
    final cancelToken = _thumbnailCancelToken;
    _thumbnailActive++;
    _thumbnailsInFlight.add(sampleMs);
    unawaited(() async {
      try {
        final bytes = await _fetchThumbnail(
          Duration(milliseconds: sampleMs),
          cancelToken,
        );
        if (!mounted ||
            requestEpoch != _thumbnailEpoch ||
            cancelToken.isCancelled) {
          return;
        }
        if (bytes != null && bytes.isNotEmpty) {
          _thumbnailAttempts.remove(sampleMs);
          _putThumbnail(sampleMs, bytes);
          if (mounted) setState(() {});
        } else if (_targetSamples.contains(sampleMs)) {
          _retryThumbnail(sampleMs, requestEpoch);
        }
      } catch (_) {
        if (mounted &&
            requestEpoch == _thumbnailEpoch &&
            !cancelToken.isCancelled &&
            _targetSamples.contains(sampleMs)) {
          _retryThumbnail(sampleMs, requestEpoch);
        }
      } finally {
        _thumbnailsInFlight.remove(sampleMs);
        _thumbnailActive--;
        if (mounted) {
          _pumpThumbnailQueue();
        }
      }
    }());
  }

  int _spanForProgress(double progress) => _clipStrategy.spanForZoomProgress(
        durationMs: _safeDurationMs,
        maxClipDurationMs: _maxClipDurationMs,
        progress: progress,
      );

  void _beginWheelZoom() {
    if (!_wheelZooming) {
      _wheelZooming = true;
      ++_thumbnailEpoch;
      _thumbnailQueue.clear();
    }
    _wheelZoomIdleTimer?.cancel();
    _wheelZoomIdleTimer = Timer(const Duration(milliseconds: 150), () {
      _wheelZoomIdleTimer = null;
      _wheelZooming = false;
      if (mounted) _scheduleThumbnailStrip();
    });
  }

  void _setZoomProgress(
    double nextProgress, {
    double? anchorFraction,
    bool debounce = false,
  }) {
    final duration = _safeDurationMs;
    final progress = nextProgress.clamp(0.0, 1.0).toDouble();
    final span = _spanForProgress(progress);
    final selectionCenter =
        ((_selection.startMs + _selection.endMs) / 2).round();
    final double anchorTime;
    final double anchorPosition;
    if (anchorFraction != null) {
      final fraction = anchorFraction.clamp(0.0, 1.0).toDouble();
      anchorTime = _viewStartMs +
          ((_viewEndMs - _viewStartMs) * fraction).round().toDouble();
      anchorPosition = span * fraction;
    } else {
      // Keep the clip selection in view when zooming: anchoring on the center
      // of the current viewport would lose a short selection off-screen after
      // zooming out to fit and then back in.
      anchorTime = selectionCenter.toDouble();
      anchorPosition = span / 2;
    }
    final maxStart = math.max(0, duration - span);
    final nextStart =
        (anchorTime - anchorPosition).round().clamp(0, maxStart).toInt();
    final nextEnd = nextStart + span;
    if (progress == _zoomProgress &&
        nextStart == _viewStartMs &&
        nextEnd == _viewEndMs) {
      return;
    }
    if (debounce) {
      setState(() {
        _zoomProgress = progress;
        _viewStartMs = nextStart;
        _viewEndMs = nextEnd;
        _viewAdjusted = true;
      });
      if (!_wheelZooming) _scheduleThumbnailStrip(immediate: false);
      return;
    }
    setState(() {
      _zoomProgress = progress;
      _viewStartMs = nextStart;
      _viewEndMs = nextEnd;
      _viewAdjusted = true;
    });
    _scheduleThumbnailStrip();
  }

  void _fitTimeline() {
    if (_zoomProgress == 0.0 &&
        _viewStartMs == 0 &&
        _viewEndMs == _safeDurationMs) {
      return;
    }
    setState(() {
      _zoomProgress = 0;
      _viewStartMs = 0;
      _viewEndMs = _safeDurationMs;
      _viewAdjusted = true;
    });
    _scheduleThumbnailStrip();
  }

  double _timeToX(int timeMs, double viewportWidth) {
    final span = math.max(1, _viewEndMs - _viewStartMs);
    return ((timeMs - _viewStartMs) / span * viewportWidth)
        .clamp(0.0, viewportWidth)
        .toDouble();
  }

  void _autoPanForPointer(
    double pointerX,
    double viewportWidth,
    double deltaX,
  ) {
    if (viewportWidth <= 0 || deltaX == 0) return;
    final edge = viewportWidth * 0.12;
    final span = _viewEndMs - _viewStartMs;
    var direction = 0;
    if (pointerX < edge && deltaX < 0) {
      direction = -1;
    } else if (pointerX > viewportWidth - edge && deltaX > 0) {
      direction = 1;
    }
    if (direction == 0) return;
    // Pan by no more than the physical pointer movement. The previous fixed
    // 8% jump per event moved the viewport under the handle and clamped it to
    // an edge after only a few pixels.
    final pointerMs = (deltaX.abs() / viewportWidth * span).round();
    final shift = direction * math.max(1, pointerMs);
    final maxStart = math.max(0, _safeDurationMs - span);
    final nextStart = (_viewStartMs + shift).clamp(0, maxStart).toInt();
    _viewStartMs = nextStart;
    _viewEndMs = nextStart + span;
    _viewAdjusted = true;
  }

  int _readCurrentPlayheadMs() => ref
      .read(intensivePlayerControllerProvider(widget.request))
      .playback
      .position
      .inMilliseconds;

  void _clearDragPreviewPlayhead() {
    _dragPreviewGeneration++;
    _playheadSettleTimer?.cancel();
    _playheadSettleTimer = null;
    _dragPreviewPlayheadMs = null;
  }

  Future<void> _auditionRange() async {
    if (_auditioning) {
      await _cancelAudition();
      return;
    }
    _clearDragPreviewPlayhead();
    final engine = _mediaEngine;
    if (engine == null) return;
    final generation = ++_auditionGeneration;
    final done = Completer<void>();
    _auditionDone = done;
    _auditioning = true;
    if (mounted) setState(() {});

    void finishWhenAtEnd(PlayerEngineSnapshot next) {
      if (generation == _auditionGeneration &&
          next.position.inMilliseconds >= _selection.endMs &&
          !done.isCompleted) {
        done.complete();
      }
    }

    final sub = engine.stateStream.listen(finishWhenAtEnd);
    _auditionSub = sub;
    final timer = Timer(
      Duration(milliseconds: math.max(150, _selection.durationMs) + 150),
      () {
        if (!done.isCompleted) done.complete();
      },
    );
    _auditionTimer = timer;

    try {
      await engine.clearAbLoop();
      if (generation != _auditionGeneration) return;
      await engine.seek(Duration(milliseconds: _selection.startMs));
      await engine.play();
      if (engine.currentState.position.inMilliseconds >= _selection.endMs &&
          !done.isCompleted) {
        done.complete();
      }
      await done.future;
      if (generation == _auditionGeneration) {
        await engine.pause();
      }
    } finally {
      timer.cancel();
      await sub.cancel();
      if (identical(_auditionSub, sub)) _auditionSub = null;
      if (identical(_auditionTimer, timer)) _auditionTimer = null;
      if (identical(_auditionDone, done)) _auditionDone = null;
      if (generation == _auditionGeneration) {
        await engine.clearAbLoop();
        _auditioning = false;
        if (mounted && !_disposed) setState(() {});
      }
    }
  }

  Future<void> _cancelAudition() async {
    ++_auditionGeneration;
    _auditionTimer?.cancel();
    _auditionTimer = null;
    final sub = _auditionSub;
    _auditionSub = null;
    final done = _auditionDone;
    _auditionDone = null;
    if (done != null && !done.isCompleted) done.complete();
    final engine = _mediaEngine;
    // Start transport cleanup before awaiting subscription cancellation. The
    // cancel button unmounts this panel immediately after launching this task.
    if (engine != null) {
      unawaited(engine.pause());
      unawaited(engine.clearAbLoop());
    }
    _auditioning = false;
    if (mounted && !_disposed) setState(() {});
    await sub?.cancel();
    if (engine != null) {
      await engine.clearAbLoop();
      await engine.pause();
    }
  }

  void _closePanel() {
    _closing = true;
    _suspendThumbnails('clipper panel closing');
    unawaited(_cancelAudition());
    if (mounted) widget.onClose();
  }

  Future<String?> _executeClipSave({
    required String rawTitle,
    required ClipUseCase? useCase,
    required StudyLibraryId originLibraryId,
    required PlayerLaunchRequest request,
    required PlayerClipSelection selection,
    required PlayerCueItem? activeCue,
    required AudioTrackConfig? trackConfig,
    required String? activeTrackId,
    required VoidCallback onClose,
    required BuildContext? modalContext,
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    if (useCase == null) return '当前离线预览模式尚未挂载存储，无法保存切片';
    final scheme = MediaSourceScheme.tryParse(request.sourceScheme);
    if (scheme == null) {
      return '不支持的媒体来源协议：${request.sourceScheme}';
    }
    final effectiveUri = request.playableUri;
    final sourceRes = MediaSourceHandle.create(
      uri: effectiveUri,
      scheme: scheme,
      httpHeaders: request.httpHeaders ?? const <String, String>{},
      bookmarkRef: MediaSourceHandle.isManagedLocalReference(effectiveUri)
          ? effectiveUri
          : null,
    );
    if (sourceRes.isErr) {
      return sourceRes.errorOrNull!.message;
    }
    final title = rawTitle.trim().isEmpty ? '精听切片' : rawTitle.trim();
    final segments = collectIntersectingClipSegments(
      cues: request.cues,
      startMs: selection.startMs,
      endMs: selection.endMs,
    );
    final fallbackTranscript =
        request.cues.isEmpty ? (activeCue?.text ?? '').trim() : '';
    final fallbackTranslation =
        request.cues.isEmpty ? (activeCue?.translation ?? '').trim() : '';
    final transcriptText = segments.isNotEmpty
        ? ClipTranscriptCodec.joinOriginalText(segments)
        : fallbackTranscript;
    final translationText = segments.isNotEmpty
        ? ClipTranscriptCodec.joinTranslationText(segments)
        : fallbackTranslation;
    final res = await useCase.createClip(
      CreateClipCommand(
        libraryId: originLibraryId,
        mediaId: request.mediaId,
        source: sourceRes.valueOrNull!,
        title: title,
        startMs: selection.startMs,
        endMs: selection.endMs,
        transcriptText: transcriptText,
        translationText: translationText,
        segments: segments,
        audioTrackId: activeTrackId,
        delayMs: trackConfig?.delayMs ?? 0,
        gainDb: trackConfig?.gainDb ?? 0,
        preventClipping: true,
        cancelToken: cancelToken,
        onProgress: onProgress,
      ),
    );
    final toastContext = mounted
        ? context
        : (modalContext != null && modalContext.mounted ? modalContext : null);
    return res.fold(
      onOk: (committed) {
        // Always surface confirmation even if cancel raced past DB commit or
        // the underlying panel remounted while the modal stayed open (#131).
        if (toastContext != null) {
          showEchoToast(toastContext, '已保存切片：${committed.clip.title}');
        }
        if (!(cancelToken?.isCancelled ?? false)) {
          if (mounted) {
            _closePanel();
          } else {
            onClose();
          }
        }
        return null;
      },
      onErr: (error) =>
          (cancelToken?.isCancelled ?? false) ? null : error.message,
    );
  }

  Future<Result<ClipSaveTicket, EchoError>> _enqueueClipSave({
    required String rawTitle,
    required ClipSaveCoordinator coordinator,
    required StudyLibraryId originLibraryId,
    required PlayerLaunchRequest request,
    required PlayerClipSelection selection,
    required PlayerCueItem? activeCue,
    required AudioTrackConfig? trackConfig,
    required String? activeTrackId,
  }) {
    final scheme = MediaSourceScheme.tryParse(request.sourceScheme);
    if (scheme == null) {
      return Future<Result<ClipSaveTicket, EchoError>>.value(
        Err<ClipSaveTicket, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '不支持的媒体来源协议：${request.sourceScheme}',
          ),
        ),
      );
    }
    final effectiveUri = request.playableUri;
    final sourceRes = MediaSourceHandle.create(
      uri: effectiveUri,
      scheme: scheme,
      httpHeaders: request.httpHeaders ?? const <String, String>{},
      bookmarkRef: MediaSourceHandle.isManagedLocalReference(effectiveUri)
          ? effectiveUri
          : null,
    );
    if (sourceRes.isErr) {
      return Future<Result<ClipSaveTicket, EchoError>>.value(
        Err<ClipSaveTicket, EchoError>(sourceRes.errorOrNull!),
      );
    }
    final title = rawTitle.trim().isEmpty ? '精听切片' : rawTitle.trim();
    final segments = collectIntersectingClipSegments(
      cues: request.cues,
      startMs: selection.startMs,
      endMs: selection.endMs,
    );
    final fallbackTranscript =
        request.cues.isEmpty ? (activeCue?.text ?? '').trim() : '';
    final fallbackTranslation =
        request.cues.isEmpty ? (activeCue?.translation ?? '').trim() : '';
    final transcriptText = segments.isNotEmpty
        ? ClipTranscriptCodec.joinOriginalText(segments)
        : fallbackTranscript;
    final translationText = segments.isNotEmpty
        ? ClipTranscriptCodec.joinTranslationText(segments)
        : fallbackTranslation;
    return coordinator.enqueue(
      CreateClipCommand(
        libraryId: originLibraryId,
        mediaId: request.mediaId,
        source: sourceRes.valueOrNull!,
        title: title,
        startMs: selection.startMs,
        endMs: selection.endMs,
        transcriptText: transcriptText,
        translationText: translationText,
        segments: segments,
        audioTrackId: activeTrackId,
        delayMs: trackConfig?.delayMs ?? 0,
        gainDb: trackConfig?.gainDb ?? 0,
        preventClipping: true,
      ),
    );
  }

  Future<void> _openSaveModal() async {
    // Capture provider-backed dependencies and immutable clip inputs up front
    // so saving remains immune to underlying layout/keyboard remounts (#131).
    final capturedUseCase = ref.read(clipUseCaseProvider);
    final capturedCoordinator = ref.read(clipSaveCoordinatorProvider);
    final capturedTrackConfig = ref.read(playerActiveAudioTrackConfigProvider);
    final capturedActiveTrackId = capturedTrackConfig?.trackId ??
        _mediaEngine?.currentState.activeAudioTrackId;
    final capturedOriginLibraryId = _originLibraryId;
    final capturedRequest = widget.request;
    final capturedSelection = _selection;
    final capturedActiveCue = widget.activeCue;
    final capturedOnClose = widget.onClose;

    final segments = collectIntersectingClipSegments(
      cues: capturedRequest.cues,
      startMs: capturedSelection.startMs,
      endMs: capturedSelection.endMs,
    );
    final initialName = buildDefaultClipTitle(
      segments: segments,
      fallbackText:
          capturedRequest.cues.isEmpty ? capturedActiveCue?.text : null,
    );
    _suspendThumbnails('trim save modal open');
    try {
      await showEchoModal<void>(
        context: context,
        maxWidth: 420,
        contentPadding: EdgeInsets.zero,
        builder: (modalContext) => TrimSaveModal(
          initialName: initialName,
          applyPhoneSafeBottom: true,
          onEnqueueSave: capturedCoordinator == null
              ? null
              : (name) => _enqueueClipSave(
                    rawTitle: name,
                    coordinator: mounted
                        ? (ref.read(clipSaveCoordinatorProvider) ??
                            capturedCoordinator)
                        : capturedCoordinator,
                    originLibraryId:
                        mounted ? _originLibraryId : capturedOriginLibraryId,
                    request: mounted ? widget.request : capturedRequest,
                    selection: mounted ? _selection : capturedSelection,
                    activeCue: mounted ? widget.activeCue : capturedActiveCue,
                    trackConfig: mounted
                        ? ref.read(playerActiveAudioTrackConfigProvider)
                        : capturedTrackConfig,
                    activeTrackId: mounted
                        ? (ref
                                .read(playerActiveAudioTrackConfigProvider)
                                ?.trackId ??
                            _mediaEngine?.currentState.activeAudioTrackId)
                        : capturedActiveTrackId,
                  ),
          onEnqueued: () {
            // Return immediately to the player without claiming persistence
            // has already completed; EchoShell surfaces post-commit / failure
            // notifications strictly after the background transaction settles.
            if (mounted) {
              _closePanel();
            } else {
              capturedOnClose();
            }
          },
          onSave: (name) => _executeClipSave(
            rawTitle: name,
            useCase: mounted ? ref.read(clipUseCaseProvider) : capturedUseCase,
            originLibraryId:
                mounted ? _originLibraryId : capturedOriginLibraryId,
            request: mounted ? widget.request : capturedRequest,
            selection: mounted ? _selection : capturedSelection,
            activeCue: mounted ? widget.activeCue : capturedActiveCue,
            trackConfig: mounted
                ? ref.read(playerActiveAudioTrackConfigProvider)
                : capturedTrackConfig,
            activeTrackId: mounted
                ? (ref.read(playerActiveAudioTrackConfigProvider)?.trackId ??
                    _mediaEngine?.currentState.activeAudioTrackId)
                : capturedActiveTrackId,
            onClose: mounted ? widget.onClose : capturedOnClose,
            modalContext: modalContext,
          ),
          onSaveWithCancel: (name, cancelToken, onProgress) => _executeClipSave(
            rawTitle: name,
            useCase: mounted ? ref.read(clipUseCaseProvider) : capturedUseCase,
            originLibraryId:
                mounted ? _originLibraryId : capturedOriginLibraryId,
            request: mounted ? widget.request : capturedRequest,
            selection: mounted ? _selection : capturedSelection,
            activeCue: mounted ? widget.activeCue : capturedActiveCue,
            trackConfig: mounted
                ? ref.read(playerActiveAudioTrackConfigProvider)
                : capturedTrackConfig,
            activeTrackId: mounted
                ? (ref.read(playerActiveAudioTrackConfigProvider)?.trackId ??
                    _mediaEngine?.currentState.activeAudioTrackId)
                : capturedActiveTrackId,
            onClose: mounted ? widget.onClose : capturedOnClose,
            modalContext: modalContext,
            cancelToken: cancelToken,
            onProgress: onProgress,
          ),
        ),
      );
    } finally {
      _resumeThumbnails();
    }
  }

  void _onDragStart(Offset localPos, double viewportWidth) {
    final startX = _timeToX(_selection.startMs, viewportWidth);
    final endX = _timeToX(_selection.endMs, viewportWidth);
    final startDistance = (localPos.dx - startX).abs();
    final endDistance = (localPos.dx - endX).abs();
    if (startDistance <= 16 && endDistance <= 16) {
      // Short cues can put both 14px handles inside the same hit band. Split
      // the overlap at the midpoint so the Out handle remains selectable.
      _dragMode = localPos.dx <= (startX + endX) / 2
          ? _DragHandleMode.start
          : _DragHandleMode.end;
    } else if (startDistance <= 16) {
      _dragMode = _DragHandleMode.start;
    } else if (endDistance <= 16) {
      _dragMode = _DragHandleMode.end;
    } else if (localPos.dx >= startX && localPos.dx <= endX) {
      _dragMode = _DragHandleMode.pan;
    } else {
      _dragMode = _DragHandleMode.none;
    }
    _dragOriginSelection =
        _dragMode == _DragHandleMode.none ? null : _selection;
    _dragAccumulatedMs = 0;
    if (_dragMode != _DragHandleMode.none) {
      _dragPreviewGeneration++;
      _playheadSettleTimer?.cancel();
      _playheadSettleTimer = null;
      _dragStartPlayheadMs = _readCurrentPlayheadMs();
      _dragPreviewPlayheadMs = switch (_dragMode) {
        _DragHandleMode.start => _selection.startMs,
        _DragHandleMode.end => _selection.endMs,
        _DragHandleMode.pan => (_dragStartPlayheadMs ?? _selection.startMs)
            .clamp(_selection.startMs, _selection.endMs)
            .toInt(),
        _DragHandleMode.none => null,
      };
    }
  }

  void _finishDrag() {
    final hadDrag = _dragMode != _DragHandleMode.none;
    _dragMode = _DragHandleMode.none;
    _dragOriginSelection = null;
    _dragStartPlayheadMs = null;
    _dragAccumulatedMs = 0;
    if (_snapLineMs != null || hadDrag) {
      setState(() {
        _snapLineMs = null;
        if (hadDrag) {
          _dragPreviewPlayheadMs = _selection.startMs;
        }
      });
    }
    if (hadDrag && mounted) {
      _syncClipRangeToController();
      _dragSeekClock.reset();
      final generation = ++_dragPreviewGeneration;
      _playheadSettleTimer?.cancel();
      // Bounded hold for slow async seeks (#341): keep showing the target
      // start edge while the engine is paused and the latest seek has not
      // settled, and always release by 2500ms if a seek never reports back.
      _playheadSettleTimer = Timer(const Duration(milliseconds: 2500), () {
        if (!mounted ||
            _disposed ||
            _dragMode != _DragHandleMode.none ||
            generation != _dragPreviewGeneration) {
          return;
        }
        _playheadSettleTimer = null;
        if (_dragPreviewPlayheadMs != null) {
          setState(() => _dragPreviewPlayheadMs = null);
        }
      });
      unawaited(
        _scrubPreviewTo(_selection.startMs, throttle: false).then((result) {
          if (!mounted ||
              _disposed ||
              _dragMode != _DragHandleMode.none ||
              generation != _dragPreviewGeneration) {
            return;
          }
          // Real non-cancelled seek failure must release the preview right
          // away instead of holding a fake playhead.
          final err = result.errorOrNull;
          if (err != null && err.code != EchoErrorCode.cancelled) {
            _playheadSettleTimer?.cancel();
            _playheadSettleTimer = null;
            if (_dragPreviewPlayheadMs != null) {
              setState(() => _dragPreviewPlayheadMs = null);
            }
          }
        }),
      );
      _scheduleThumbnailStrip();
    }
  }

  void _onDragUpdate(
    double deltaX,
    double pointerX,
    double viewportWidth,
  ) {
    if (_dragMode == _DragHandleMode.none || viewportWidth <= 0) return;
    final deltaMs =
        ((deltaX / viewportWidth) * (_viewEndMs - _viewStartMs)).round();
    if (deltaMs == 0) return;
    final origin = _dragOriginSelection ?? _selection;
    _dragAccumulatedMs += deltaMs;
    final maxSpan = math.min(_safeDurationMs, _maxClipDurationMs);
    final previous = _selection;
    final atCap = origin.durationMs >= maxSpan;
    var next = origin;
    var suppressAutoPan = false;
    switch (_dragMode) {
      case _DragHandleMode.start:
        final rawStart = origin.startMs + _dragAccumulatedMs;
        if (atCap && rawStart < origin.startMs) {
          // Already at max duration: dragging the In handle further left
          // slides the window left instead of doing nothing, without moving
          // the timeline viewport.
          next = _clampSelectionDuration(
            _clipStrategy.panSelection(
              current: origin,
              deltaMs: rawStart - origin.startMs,
              durationMs: _safeDurationMs,
            ),
          );
          suppressAutoPan = true;
        } else if (!atCap && rawStart < origin.endMs - maxSpan) {
          next = _clampSelectionDuration(
            PlayerClipSelection(
              startMs: origin.endMs - maxSpan,
              endMs: origin.endMs,
            ),
          );
          suppressAutoPan = true;
        } else {
          next = _clampSelectionDuration(
            _clipStrategy.adjustStart(
              current: origin,
              rawStartMs: rawStart,
              durationMs: _safeDurationMs,
              cues: _cueSpans,
              maxSpanMs: maxSpan,
            ),
          );
        }
      case _DragHandleMode.end:
        final rawEnd = origin.endMs + _dragAccumulatedMs;
        if (atCap && rawEnd > origin.endMs) {
          // The clip is already at the configured cap: sliding the Out handle
          // right moves the selected window right (so it can be pulled out of
          // a narrow full-video overview) but never auto-pans the timeline.
          next = _clampSelectionDuration(
            _clipStrategy.panSelection(
              current: origin,
              deltaMs: rawEnd - origin.endMs,
              durationMs: _safeDurationMs,
            ),
          );
          suppressAutoPan = true;
        } else if (!atCap && rawEnd > origin.startMs + maxSpan) {
          next = _clampSelectionDuration(
            PlayerClipSelection(
              startMs: origin.startMs,
              endMs: origin.startMs + maxSpan,
            ),
          );
          suppressAutoPan = true;
        } else {
          next = _clampSelectionDuration(
            _clipStrategy.adjustEnd(
              current: origin,
              rawEndMs: rawEnd,
              durationMs: _safeDurationMs,
              cues: _cueSpans,
              maxSpanMs: maxSpan,
            ),
          );
        }
      case _DragHandleMode.pan:
        next = _clampSelectionDuration(
          _clipStrategy.panSelection(
            current: origin,
            deltaMs: _dragAccumulatedMs,
            durationMs: _safeDurationMs,
          ),
        );
      case _DragHandleMode.none:
        break;
    }
    final changed =
        next.startMs != previous.startMs || next.endMs != previous.endMs;
    if (!changed && _dragMode == _DragHandleMode.none) return;
    if (changed) _selectionEdited = true;
    int? detectedSnapMs;
    if (_dragMode == _DragHandleMode.start || _dragMode == _DragHandleMode.end) {
      final edgeMs = _dragMode == _DragHandleMode.start ? next.startMs : next.endMs;
      for (final cue in _cueSpans) {
        if ((edgeMs - cue.startMs).abs() <= 2) {
          detectedSnapMs = cue.startMs;
          break;
        }
        if ((edgeMs - cue.endMs).abs() <= 2) {
          detectedSnapMs = cue.endMs;
          break;
        }
      }
    }
    setState(() {
      _selection = next;
      _snapLineMs = detectedSnapMs;
      _dragPreviewPlayheadMs = switch (_dragMode) {
        _DragHandleMode.start => next.startMs,
        _DragHandleMode.end => next.endMs,
        _DragHandleMode.pan =>
          ((_dragStartPlayheadMs ?? origin.startMs) +
                  (next.startMs - origin.startMs))
              .clamp(next.startMs, next.endMs)
              .toInt(),
        _DragHandleMode.none => _dragPreviewPlayheadMs,
      };
      if (!suppressAutoPan) {
        _autoPanForPointer(pointerX, viewportWidth, deltaX);
      }
    });
    if (changed) {
      _syncClipRangeToController();
      final handleMs = switch (_dragMode) {
        _DragHandleMode.end => next.endMs,
        _ => next.startMs,
      };
      unawaited(_scrubPreviewTo(handleMs));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    ++_thumbnailEpoch;
    _thumbnailCancelToken.cancel('clipper panel disposed');
    _thumbnailDebounce?.cancel();
    _thumbnailDebounce = null;
    _wheelZoomIdleTimer?.cancel();
    _wheelZoomIdleTimer = null;
    _wheelZooming = false;
    _clearDragPreviewPlayhead();
    for (final timer in _thumbnailRetryTimers.values) {
      timer.cancel();
    }
    _thumbnailRetryTimers.clear();
    ++_auditionGeneration;
    _auditionTimer?.cancel();
    _auditionTimer = null;
    unawaited(_auditionSub?.cancel());
    _auditionSub = null;
    final done = _auditionDone;
    if (done != null && !done.isCompleted) done.complete();
    _auditionDone = null;
    final engine = _mediaEngine;
    if (_auditioning && !_closing && engine != null) {
      unawaited(_cancelAudition());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final configuredMaxDurationMs = math.max(
      _clipStrategy.minSpanMs,
      ref.watch(playerClipMaxDurationSecProvider) * 1000,
    );
    final inText = _fmtMs(_selection.startMs);
    final outText = _fmtMs(_selection.endMs);

    return Container(
      key: const ValueKey<String>('magnetic_clipper_panel'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        border: Border.fromBorderSide(tokens.subtleBorderSide),
        boxShadow: tokens.cardShadows,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '$inText — $outText',
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontFamily: tokens.monoFontFamily,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              // Keep the fit icon, progress track and +/- controls on one
              // vertical centerline. There is deliberately no visible number.
              Tooltip(
                message: '自动缩放到整个视频',
                child: IconButton(
                  key: const ValueKey<String>('clipper_zoom_fit_btn'),
                  onPressed: _fitTimeline,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  icon: EchoV6Icon(
                    EchoV6IconKind.fit,
                    size: 16,
                    color: tokens.textSecondary,
                  ),
                ),
              ),
              _ClipperIconTextButton(
                key: const ValueKey<String>('clipper_zoom_out_btn'),
                label: '−',
                tooltip: '缩小时间轴',
                onPressed: () => _setZoomProgress(
                  _zoomProgress - kClipTimelineZoomProgressStep,
                ),
              ),
              SizedBox(
                key: const ValueKey<String>('clipper_zoom_progress'),
                width: 76,
                height: 32,
                child: Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: SizedBox(
                      height: 5,
                      child: LinearProgressIndicator(
                        key: const ValueKey<String>('clipper_zoom_label'),
                        value: _zoomProgress,
                        minHeight: 5,
                        backgroundColor: tokens.bgElevated,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          tokens.accentPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              _ClipperIconTextButton(
                key: const ValueKey<String>('clipper_zoom_in_btn'),
                label: '+',
                tooltip: '放大时间轴',
                onPressed: () => _setZoomProgress(
                  _zoomProgress + kClipTimelineZoomProgressStep,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final viewportWidth = constraints.maxWidth;
              final livePlayheadMs = ref.watch(
                intensivePlayerControllerProvider(widget.request)
                    .select((s) => s.playback.position.inMilliseconds),
              );
              final isPlaying = ref.watch(
                intensivePlayerControllerProvider(widget.request)
                    .select((s) => s.playback.isPlaying),
              );
              final pendingPreviewPlayhead = _dragPreviewPlayheadMs;
              if (_dragMode == _DragHandleMode.none &&
                  pendingPreviewPlayhead != null) {
                final settledNearTarget =
                    (livePlayheadMs - pendingPreviewPlayhead).abs() <= 250;
                final settledInsideSelection =
                    livePlayheadMs >= _selection.startMs &&
                        livePlayheadMs <= _selection.endMs;
                if (isPlaying || settledNearTarget || settledInsideSelection) {
                  _playheadSettleTimer?.cancel();
                  _playheadSettleTimer = null;
                  _dragPreviewPlayheadMs = null;
                }
              }
              final playheadMs = _dragPreviewPlayheadMs ?? livePlayheadMs;
              final selectionLeft = _timeToX(_selection.startMs, viewportWidth);
              final selectionRight = _timeToX(_selection.endMs, viewportWidth);
              final maxHandleLeft =
                  math.max(0.0, viewportWidth - 14).toDouble();
              const rulerHeight = 18.0;
              const timelineHeight = 112.0;
              const trackTop = rulerHeight;
              const trackHeight = timelineHeight - rulerHeight;
              return Listener(
                onPointerDown: (event) {
                  if (event.kind == PointerDeviceKind.mouse &&
                      event.buttons != kPrimaryButton) {
                    return;
                  }
                  _timelinePointers.add(event.pointer);
                  if (_timelinePointers.length >= 2) {
                    _pinching = true;
                    _timelineDragStarted = false;
                    _timelineVerticalGesture = false;
                    _finishDrag();
                  } else {
                    _pinching = false;
                    _timelinePointerDown = event.localPosition;
                    _timelineDragStarted = false;
                    _timelineVerticalGesture = false;
                  }
                },
                onPointerMove: (event) {
                  if (_pinching ||
                      _timelinePointers.length != 1 ||
                      _timelineVerticalGesture) {
                    return;
                  }
                  final down = _timelinePointerDown;
                  if (down == null) return;
                  final totalDelta = event.localPosition - down;
                  if (!_timelineDragStarted) {
                    if (totalDelta.distance < 6) return;
                    if (totalDelta.dy.abs() > totalDelta.dx.abs()) {
                      // Leave a vertical gesture to the surrounding
                      // SingleChildScrollView instead of moving the selection.
                      _timelineVerticalGesture = true;
                      _finishDrag();
                      return;
                    }
                    _timelineDragStarted = true;
                    _onDragStart(down, viewportWidth);
                  }
                  _onDragUpdate(
                    event.delta.dx,
                    event.localPosition.dx,
                    viewportWidth,
                  );
                },
                onPointerUp: (event) {
                  _timelinePointers.remove(event.pointer);
                  if (_timelinePointers.isEmpty) {
                    _pinching = false;
                    _timelinePointerDown = null;
                    _timelineDragStarted = false;
                    _timelineVerticalGesture = false;
                    _finishDrag();
                  }
                },
                onPointerCancel: (event) {
                  _timelinePointers.remove(event.pointer);
                  if (_timelinePointers.isEmpty) {
                    _pinching = false;
                    _timelinePointerDown = null;
                    _timelineDragStarted = false;
                    _timelineVerticalGesture = false;
                    _finishDrag();
                  }
                },
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent) {
                    _beginWheelZoom();
                    _setZoomProgress(
                      _zoomProgress +
                          (event.scrollDelta.dy < 0
                              ? kClipTimelineZoomProgressStep
                              : -kClipTimelineZoomProgressStep),
                      debounce: true,
                    );
                  }
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onScaleStart: (details) {
                    if (details.pointerCount >= 2) {
                      _pinching = true;
                      _pinchStartSpanMs =
                          (_viewEndMs - _viewStartMs).toDouble();
                      final fraction = viewportWidth <= 0
                          ? 0.5
                          : (details.localFocalPoint.dx / viewportWidth)
                              .clamp(0.0, 1.0)
                              .toDouble();
                      _pinchAnchorFraction = fraction;
                      _pinchAnchorTimeMs =
                          _viewStartMs + (_pinchStartSpanMs * fraction).round();
                      _finishDrag();
                    } else {
                      // Single-pointer movement is handled by Listener above.
                      _pinching = false;
                    }
                  },
                  onScaleUpdate: (details) {
                    if (details.pointerCount >= 2 || _pinching) {
                      if (!_pinching || viewportWidth <= 0) return;
                      final duration = _safeDurationMs;
                      final deepest = _deepestSpanMs;
                      final scale = details.scale <= 0 ? 1.0 : details.scale;
                      final span = (_pinchStartSpanMs / scale)
                          .clamp(deepest, duration.toDouble())
                          .round();
                      final maxStart = math.max(0, duration - span);
                      final nextStart =
                          (_pinchAnchorTimeMs - span * _pinchAnchorFraction)
                              .round()
                              .clamp(0, maxStart)
                              .toInt();
                      final progress = _clipStrategy.zoomProgressForSpan(
                        durationMs: duration,
                        maxClipDurationMs: _maxClipDurationMs,
                        spanMs: span,
                      );
                      if (nextStart == _viewStartMs &&
                          span == _viewEndMs - _viewStartMs &&
                          progress == _zoomProgress) {
                        return;
                      }
                      setState(() {
                        _zoomProgress = progress;
                        _viewStartMs = nextStart;
                        _viewEndMs = nextStart + span;
                        _viewAdjusted = true;
                      });
                      _scheduleThumbnailStrip(immediate: false);
                    } else {
                      // Single-pointer movement is handled by Listener above.
                      return;
                    }
                  },
                  onScaleEnd: (_) {
                    _pinching = false;
                    _finishDrag();
                    if (mounted) _scheduleThumbnailStrip();
                  },
                  child: Semantics(
                    key: const ValueKey<String>('clipper_timeline_semantics'),
                    label: '时间线',
                    value: '$_viewStartMs-$_viewEndMs',
                    child: Container(
                      key: const ValueKey<String>('clipper_timeline'),
                      width: viewportWidth,
                      height: timelineHeight,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(tokens.controlRadius),
                        border: Border.fromBorderSide(tokens.subtleBorderSide),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        children: <Widget>[
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _MagneticTimelinePainter(
                                tokens: tokens,
                                viewStartMs: _viewStartMs,
                                viewEndMs: _viewEndMs,
                                cues: _cueSpans,
                              ),
                            ),
                          ),
                          // Contact-sheet frames sit directly under the 18px ruler.
                          for (final entry in _visibleThumbnails(viewportWidth))
                            Positioned(
                              left: entry.left + 1,
                              top: trackTop + 1,
                              width: math.max(0, entry.right - entry.left - 2),
                              height: 48,
                              child: IgnorePointer(
                                child: Opacity(
                                  opacity: 0.88,
                                  child: ColoredBox(
                                    color: tokens.mediaOverlayTrack,
                                    child: Image.memory(
                                      entry.bytes,
                                      key: ValueKey<String>(
                                        'clipper_thumb_${entry.sampleMs}',
                                      ),
                                      fit: BoxFit.contain,
                                      gaplessPlayback: true,
                                      errorBuilder: (_, __, ___) =>
                                          const SizedBox.shrink(),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          // Subtle acoustic waveform bar overlay at bottom of filmstrip.
                          Positioned(
                            left: 0,
                            right: 0,
                            top: trackTop + 31,
                            height: 18,
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: _ClipperWaveOverlayPainter(
                                  color: tokens.mediaOverlayForeground,
                                ),
                              ),
                            ),
                          ),
                          Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: _TimelineSelectionOverlayPainter(
                                  tokens: tokens,
                                  viewStartMs: _viewStartMs,
                                  viewEndMs: _viewEndMs,
                                  selection: _selection,
                                  playheadMs: playheadMs,
                                  snapLineMs: _snapLineMs,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            key: const ValueKey<String>('clipper_start_handle'),
                            left: (selectionLeft - 7)
                                .clamp(0.0, maxHandleLeft)
                                .toDouble(),
                            top: trackTop,
                            child: IgnorePointer(
                              child: _SelectionHandle(
                                isStart: true,
                                height: trackHeight,
                                color: tokens.accentAcoustic,
                                foreground: tokens.onAccentAcoustic,
                              ),
                            ),
                          ),
                          Positioned(
                            key: const ValueKey<String>('clipper_end_handle'),
                            left: (selectionRight - 7)
                                .clamp(0.0, maxHandleLeft)
                                .toDouble(),
                            top: trackTop,
                            child: IgnorePointer(
                              child: _SelectionHandle(
                                isStart: false,
                                height: trackHeight,
                                color: tokens.accentAcoustic,
                                foreground: tokens.onAccentAcoustic,
                              ),
                            ),
                          ),
                          // The cap notice overlays the timeline; it must not
                          // insert a new row or shift the buttons below.
                          if (_selection.durationMs >= configuredMaxDurationMs)
                            Positioned(
                              left: 6,
                              top: trackTop + 4,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: tokens.bgSurface,
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.fromBorderSide(
                                      tokens.subtleBorderSide,
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    child: Text(
                                      '已达到片段上限 ${_fmtMs(configuredMaxDurationMs)}',
                                      key: const ValueKey<String>(
                                        'clipper_max_duration_badge',
                                      ),
                                      style: TextStyle(
                                        color: tokens.textTertiary,
                                        fontFamily: tokens.monoFontFamily,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 6),
          Text(
            '时长 ${(_selection.durationMs / 1000).toStringAsFixed(2)}s · 可拖动手柄或整体平移选区',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: tokens.textTertiary,
              fontFamily: tokens.monoFontFamily,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              OutlinedButton.icon(
                key: const ValueKey<String>('clipper_audition_btn'),
                onPressed: () => unawaited(_auditionRange()),
                icon: EchoV6Icon(
                  _auditioning ? EchoV6IconKind.pause : EchoV6IconKind.play,
                  size: 14,
                  color: tokens.textPrimary,
                ),
                label: Text(_auditioning ? '停止' : '试听'),
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  minimumSize: const Size(88, 44),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
              ),
              const Spacer(),
              TextButton(
                key: const ValueKey<String>('clipper_cancel_btn'),
                onPressed: _closePanel,
                child: const Text('取消'),
              ),
              const SizedBox(width: 6),
              FilledButton(
                key: const ValueKey<String>('clipper_save_btn'),
                onPressed: _openSaveModal,
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.accentPrimary,
                  foregroundColor: tokens.onAccentPrimary,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  minimumSize: const Size(112, 44),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                child: const Text('保存切片'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class TrimSaveModal extends StatefulWidget {
  const TrimSaveModal({
    super.key,
    required this.initialName,
    required this.onSave,
    this.onSaveWithCancel,
    this.onEnqueueSave,
    this.onEnqueued,
    this.saveTimeout = const Duration(seconds: 70),
    this.applyPhoneSafeBottom = false,
  });

  final String initialName;
  final Future<String?> Function(String name) onSave;
  final Future<String?> Function(
    String name,
    CancelToken cancelToken,
    void Function(TaskProgress) onProgress,
  )? onSaveWithCancel;

  /// Non-blocking enqueue callback (#131). When provided, confirm validates,
  /// deduplicates, and durably persists the task record before returning; on
  /// `Ok`, the modal dismisses immediately without cancelling the background
  /// task and invokes [onEnqueued].
  final FutureOr<Result<ClipSaveTicket, EchoError>> Function(String name)?
      onEnqueueSave;
  final VoidCallback? onEnqueued;
  final Duration saveTimeout;

  /// When true, applies bottom safe-area padding directly inside the modal
  /// when the keyboard is hidden so the host `showEchoModal` can pass
  /// `contentPadding: EdgeInsets.zero` and keep child element identity stable
  /// across keyboard `viewInsets.bottom` transitions (#131).
  final bool applyPhoneSafeBottom;

  @override
  State<TrimSaveModal> createState() => _TrimSaveModalState();
}

class _TrimSaveModalState extends State<TrimSaveModal> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialName);
  CancelToken? _cancelToken;
  bool _saving = false;
  bool _enqueuing = false;
  double? _progress;
  String? _error;

  static String _classifyUnexpectedSaveError(Object error) {
    if (error is EchoError) {
      return error.message;
    }
    if (error is StateError) {
      return '保存切片状态异常，请重新打开切片面板后重试（${error.message}）';
    }
    final detail = error.toString().trim();
    if (detail.isEmpty) {
      return '保存切片失败，请重试';
    }
    final compact =
        detail.length > 120 ? '${detail.substring(0, 120)}...' : detail;
    return '保存切片失败：$compact';
  }

  @override
  void dispose() {
    _cancelToken?.cancel('modal_disposed');
    _controller.dispose();
    super.dispose();
  }

  void _cancelOrClose() {
    _cancelToken?.cancel('user_cancelled');
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  void _resetSaveError(String message) {
    if (!mounted) return;
    setState(() {
      _cancelToken = null;
      _saving = false;
      _progress = null;
      _error = message;
    });
  }

  Future<void> _save() async {
    if (_saving || _enqueuing) return;
    // Stop EditableText's cursor activity while persistence and the sheet
    // dismissal are in flight; this keeps save deterministic in widget tests.
    FocusScope.of(context).unfocus();

    final enqueueSave = widget.onEnqueueSave;
    if (enqueueSave != null) {
      _enqueuing = true;
      final confirmSw = Stopwatch()..start();
      Result<ClipSaveTicket, EchoError> enqueueRes;
      try {
        enqueueRes = await enqueueSave(_controller.text);
      } catch (e) {
        _enqueuing = false;
        _resetSaveError(_classifyUnexpectedSaveError(e));
        return;
      }
      _enqueuing = false;
      if (enqueueRes.isErr) {
        _resetSaveError(enqueueRes.errorOrNull!.message);
        return;
      }
      debugPrint(
        '[E131_SAVE_UI] task=${enqueueRes.valueOrNull!.taskId} '
        'perceivedCloseMs=${confirmSw.elapsedMilliseconds}',
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onEnqueued?.call();
      return;
    }

    final token = CancelToken();
    setState(() {
      _cancelToken = token;
      _saving = true;
      _progress = null;
      _error = null;
    });
    final saveWithCancel = widget.onSaveWithCancel;
    String? error;
    try {
      final future = saveWithCancel != null
          ? saveWithCancel(
              _controller.text,
              token,
              (progress) {
                if (!mounted || token.isCancelled || progress.total <= 0) return;
                final ratio =
                    (progress.completed / progress.total).clamp(0.0, 1.0);
                setState(() => _progress = ratio);
              },
            )
          : widget.onSave(_controller.text);
      error = await future.timeout(widget.saveTimeout);
    } on TimeoutException {
      token.cancel('save_timeout');
      _resetSaveError('保存切片超时，请重试');
      return;
    } catch (e) {
      if (token.isCancelled) return;
      _resetSaveError(_classifyUnexpectedSaveError(e));
      return;
    }
    if (!mounted || token.isCancelled) return;
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    _resetSaveError(error);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final progressPct =
        _progress != null && _progress! > 0 ? ' ${(_progress! * 100).round()}%' : '';
    final extraSafeBottom = widget.applyPhoneSafeBottom
        ? (MediaQuery.viewInsetsOf(context).bottom > 0
            ? 0.0
            : MediaQuery.paddingOf(context).bottom)
        : 0.0;
    return Padding(
      // showEchoModal already applies MediaQuery.viewInsets.bottom on phones;
      // do not double-add it here (#134).
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + extraSafeBottom),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '保存切片',
              key: const ValueKey<String>('trim_save_modal'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey<String>('trim_name_input'),
              controller: _controller,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: '片段名称',
                hintText: '片段名称',
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 7),
              Text(
                _error!,
                key: const ValueKey<String>('clipper_status_text'),
                style: TextStyle(color: tokens.danger, fontSize: 12),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey<String>('trim_cancel_btn'),
                    onPressed: _cancelOrClose,
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey<String>('trim_confirm_btn'),
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: tokens.accentPrimary,
                      foregroundColor: tokens.onAccentPrimary,
                    ),
                    child: Text(_saving ? '保存中...$progressPct' : '保存'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ClipperIconTextButton extends StatelessWidget {
  const _ClipperIconTextButton({
    super.key,
    required this.label,
    required this.tooltip,
    required this.onPressed,
  });

  final String label;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: const Size(28, 28),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(label),
      ),
    );
  }
}

class _SelectionHandle extends StatelessWidget {
  const _SelectionHandle({
    required this.isStart,
    required this.height,
    required this.color,
    required this.foreground,
  });

  final bool isStart;
  final double height;
  final Color color;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: isStart
            ? const BorderRadius.horizontal(left: Radius.circular(5))
            : const BorderRadius.horizontal(right: Radius.circular(5)),
      ),
      child: SizedBox(
        width: 14,
        height: height,
        child: Center(
          child: Container(
            width: 2,
            height: 20,
            decoration: BoxDecoration(
              color: foreground,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        ),
      ),
    );
  }
}

class _ClipperWaveOverlayPainter extends CustomPainter {
  const _ClipperWaveOverlayPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const barCount = 42;
    final paint = Paint()..color = color.withValues(alpha: 0.72);
    const gap = 2.0;
    final barWidth = math.max(1.5, (size.width - gap * (barCount - 1)) / barCount);
    for (var i = 0; i < barCount; i++) {
      final norm =
          0.24 + 0.68 * (math.sin(i * 0.55 + 0.8) * math.cos(i * 0.21)).abs();
      final h = math.max(2.0, size.height * norm);
      final left = i * (barWidth + gap);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(left, size.height - h, barWidth, h),
          topLeft: const Radius.circular(2),
          topRight: const Radius.circular(2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ClipperWaveOverlayPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _MagneticTimelinePainter extends CustomPainter {
  const _MagneticTimelinePainter({
    required this.tokens,
    required this.viewStartMs,
    required this.viewEndMs,
    required this.cues,
  });

  final EchoStyleTokens tokens;
  final int viewStartMs;
  final int viewEndMs;
  final List<PlayerCueTimeSpan> cues;

  double _mapTime(int timeMs, double width) {
    final span = math.max(1, viewEndMs - viewStartMs);
    return ((timeMs - viewStartMs) / span * width).clamp(0.0, width).toDouble();
  }

  static int _pickTickStepMs(int spanMs) {
    if (spanMs <= 8000) return 1000;
    if (spanMs <= 20000) return 2000;
    if (spanMs <= 45000) return 5000;
    if (spanMs <= 120000) return 10000;
    if (spanMs <= 360000) return 30000;
    return 60000;
  }

  static String _fmtRuler(int ms) {
    final totalSec = math.max(0, ms ~/ 1000);
    final m = (totalSec ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  void paint(Canvas canvas, Size size) {
    const rulerHeight = 18.0;
    const videoStripBottom = 68.0;

    final border = tokens.subtleBorderSide;
    final borderPaint = Paint()
      ..color = border.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = border.width;

    // 1. Filmstrip background
    canvas.drawRect(
      Rect.fromLTWH(0, rulerHeight, size.width, videoStripBottom - rulerHeight),
      Paint()..color = tokens.bgElevated,
    );

    // 2. Top time ruler strip (`bgCanvas`, `11px` mono labels)
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, rulerHeight),
      Paint()..color = tokens.bgCanvas,
    );
    final spanMs = math.max(1, viewEndMs - viewStartMs);
    final stepMs = _pickTickStepMs(spanMs);
    final firstTick = (viewStartMs / stepMs).ceil() * stepMs;
    for (var t = firstTick; t <= viewEndMs; t += stepMs) {
      final x = _mapTime(t, size.width);
      if (x > size.width - 36) continue;
      canvas.drawLine(Offset(x, 0), Offset(x, rulerHeight), borderPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: _fmtRuler(t),
          style: TextStyle(
            color: tokens.textTertiary,
            fontFamily: tokens.monoFontFamily,
            fontSize: 10.5,
            height: 1.1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x + 3, (rulerHeight - tp.height) / 2));
    }
    canvas.drawLine(
      const Offset(0, rulerHeight),
      Offset(size.width, rulerHeight),
      borderPaint,
    );

    // 3. Cue track strip (`bgSurface` + top border)
    canvas.drawRect(
      Rect.fromLTWH(0, videoStripBottom, size.width, size.height - videoStripBottom),
      Paint()..color = tokens.bgSurface,
    );
    canvas.drawLine(
      const Offset(0, videoStripBottom),
      Offset(size.width, videoStripBottom),
      borderPaint,
    );

    // V7 v6 cue block palette: `accentPrimarySoft` fill + 50% `accentPrimary` border
    final cuePaint = Paint()..color = tokens.accentPrimarySoft;
    final cueBorderPaint = Paint()
      ..color = tokens.accentPrimary.withValues(alpha: 0.50)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final sortedCues = cues.toList()
      ..sort((a, b) => a.startMs.compareTo(b.startMs));
    final laneEndMs = <int>[viewStartMs, viewStartMs];
    final placed = <({PlayerCueTimeSpan cue, double left, double right, int lane})>[];
    for (final cue in sortedCues) {
      var left = _mapTime(cue.startMs, size.width);
      final right = _mapTime(cue.endMs, size.width);
      if (right <= left || right <= 0 || left >= size.width) continue;
      var lane = 0;
      if (laneEndMs[0] > cue.startMs) {
        if (laneEndMs[1] <= cue.startMs) {
          lane = 1;
        } else {
          lane = laneEndMs[0] <= laneEndMs[1] ? 0 : 1;
          final trimmedLeft = _mapTime(laneEndMs[lane], size.width);
          if (trimmedLeft > left) left = trimmedLeft;
          if (right - left < 8) continue;
        }
      }
      laneEndMs[lane] = cue.endMs;
      placed.add((cue: cue, left: left, right: right, lane: lane));
    }

    const laneTop = videoStripBottom + 4;
    final laneTotalHeight = math.max(16.0, size.height - laneTop - 4);
    final twoLanes = placed.any((entry) => entry.lane == 1);
    final laneGap = twoLanes ? 2.0 : 0.0;
    final laneHeight =
        twoLanes ? (laneTotalHeight - laneGap) / 2 : laneTotalHeight;
    final fontSize = twoLanes ? 10.5 : 11.0;
    for (final entry in placed) {
      final top = laneTop + entry.lane * (laneHeight + laneGap);
      final rect =
          Rect.fromLTRB(entry.left + 1, top, entry.right - 1, top + laneHeight);
      if (rect.width < 8 || rect.height < 8) continue;
      final cueRRect = RRect.fromRectAndRadius(
        rect,
        const Radius.circular(4),
      );
      canvas.drawRRect(cueRRect, cuePaint);
      canvas.drawRRect(cueRRect, cueBorderPaint);
      final label = entry.cue.label.trim();
      if (label.isEmpty || rect.width < 12) continue;
      canvas.save();
      canvas.clipRect(rect.deflate(1));
      final padX = rect.width >= 56 ? 17.0 : 4.0;
      final textPainter = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            color: tokens.accentPrimary,
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
            height: 1.1,
          ),
        ),
        maxLines: 1,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: math.max(0, rect.width - padX * 2));
      textPainter.paint(
        canvas,
        Offset(
          rect.left + padX,
          rect.top + math.max(0, (rect.height - textPainter.height) / 2),
        ),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _MagneticTimelinePainter oldDelegate) {
    if (oldDelegate.viewStartMs != viewStartMs ||
        oldDelegate.viewEndMs != viewEndMs ||
        oldDelegate.tokens != tokens) {
      return true;
    }
    if (oldDelegate.cues.length != cues.length) return true;
    for (var i = 0; i < cues.length; i++) {
      final a = oldDelegate.cues[i];
      final b = cues[i];
      if (a.startMs != b.startMs || a.endMs != b.endMs || a.label != b.label) {
        return true;
      }
    }
    return false;
  }
}

class _TimelineSelectionOverlayPainter extends CustomPainter {
  const _TimelineSelectionOverlayPainter({
    required this.tokens,
    required this.viewStartMs,
    required this.viewEndMs,
    required this.selection,
    required this.playheadMs,
    this.snapLineMs,
  });

  final EchoStyleTokens tokens;
  final int viewStartMs;
  final int viewEndMs;
  final PlayerClipSelection selection;
  final int playheadMs;
  final int? snapLineMs;

  double _mapTime(int timeMs, double width) {
    final span = math.max(1, viewEndMs - viewStartMs);
    return ((timeMs - viewStartMs) / span * width).clamp(0.0, width).toDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    const trackTop = 18.0;
    final selectionLeft = _mapTime(selection.startMs, size.width);
    final selectionRight = _mapTime(selection.endMs, size.width);
    final left = math.min(selectionLeft, selectionRight);
    final right = math.max(selectionLeft, selectionRight);

    // 1. Dim masks strictly outside the selected window (`.clip-dim-left/right`)
    final dimPaint = Paint()..color = tokens.overlayScrim.withValues(alpha: 0.44);
    if (left > 0) {
      canvas.drawRect(
        Rect.fromLTRB(0, trackTop, left, size.height),
        dimPaint,
      );
    }
    if (right < size.width) {
      canvas.drawRect(
        Rect.fromLTRB(right, trackTop, size.width, size.height),
        dimPaint,
      );
    }

    // 2. Acoustic selection window fill + top/bottom 2px bars (`.clip-window`)
    canvas.drawRect(
      Rect.fromLTRB(left, trackTop, right, size.height),
      Paint()..color = tokens.accentAcoustic.withValues(alpha: 0.14),
    );
    final barPaint = Paint()
      ..color = tokens.accentAcoustic
      ..strokeWidth = 2.0;
    canvas.drawLine(
      Offset(left, trackTop + 1),
      Offset(right, trackTop + 1),
      barPaint,
    );
    canvas.drawLine(
      Offset(left, size.height - 1),
      Offset(right, size.height - 1),
      barPaint,
    );

    // 3. Playhead indicator (`.clip-playhead`)
    if (playheadMs >= viewStartMs && playheadMs <= viewEndMs) {
      final px = _mapTime(playheadMs, size.width);
      canvas.drawLine(
        Offset(px, trackTop),
        Offset(px, size.height),
        Paint()
          ..color = tokens.overlayScrim.withValues(alpha: 0.55)
          ..strokeWidth = 4.0,
      );
      canvas.drawLine(
        Offset(px, trackTop),
        Offset(px, size.height),
        Paint()
          ..color = tokens.mediaOverlayForeground
          ..strokeWidth = 2.0,
      );
    }

    // 4. Magnetic snap vertical guide (`.clip-snap-line`)
    final snap = snapLineMs;
    if (snap != null && snap >= viewStartMs && snap <= viewEndMs) {
      final sx = _mapTime(snap, size.width);
      canvas.drawLine(
        Offset(sx, trackTop),
        Offset(sx, size.height),
        Paint()
          ..color = tokens.accentPrimary
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TimelineSelectionOverlayPainter oldDelegate) {
    return oldDelegate.selection != selection ||
        oldDelegate.viewStartMs != viewStartMs ||
        oldDelegate.viewEndMs != viewEndMs ||
        oldDelegate.playheadMs != playheadMs ||
        oldDelegate.snapLineMs != snapLineMs ||
        oldDelegate.tokens != tokens;
  }
}
