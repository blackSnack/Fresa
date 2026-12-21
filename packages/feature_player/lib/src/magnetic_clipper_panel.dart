import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_style/core_style.dart';
import 'package:engine_media/engine_media.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'media_kit_engine_adapter.dart';
import 'player_models.dart';
import 'player_providers.dart';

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
  late ClipSelection _selection;
  double _zoomProgress = 0.0;
  late int _viewStartMs;
  late int _viewEndMs;
  late int _baseViewportSpanMs;
  bool _viewAdjusted = false;
  bool _selectionEdited = false;
  _DragHandleMode _dragMode = _DragHandleMode.none;
  ClipSelection? _dragOriginSelection;
  int _dragAccumulatedMs = 0;
  StreamSubscription<MediaPlaybackState>? _auditionSub;
  Timer? _auditionTimer;
  Completer<void>? _auditionDone;
  IMediaEngine? _mediaEngine;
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

  double get _deepestSpanMs => MagneticSnapMath.deepestZoomSpanMs(
        durationMs: _safeDurationMs,
        maxClipDurationMs: _maxClipDurationMs,
      ).toDouble();

  int _safeDurationFor(MagneticClipperPanel panel) {
    final cueMax = panel.request.cues.fold<int>(
      0,
      (prev, cue) => cue.endMs > prev ? cue.endMs : prev,
    );
    return math.max(10000, math.max(panel.totalDurationMs, cueMax));
  }

  int get _safeDurationMs => _safeDurationFor(widget);

  int get _maxClipDurationMs => math.max(
        MagneticSnapMath.minSpanMs,
        ref.read(playerClipMaxDurationSecProvider) * 1000,
      );

  List<CueTimeSpan> get _cueSpans => widget.request.cues
      .map(
        (cue) => CueTimeSpan(
          startMs: cue.startMs,
          endMs: cue.endMs,
          label: cue.text,
        ),
      )
      .toList(growable: false);

  ClipSelection _clampSelectionDuration(ClipSelection selection) {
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
    return ClipSelection(startMs: start, endMs: end);
  }

  ClipSelection _selectionForCue(PlayerCueItem? cue) {
    final start = cue?.startMs ?? 0;
    final proposedEnd = cue == null
        ? math.min(5000, _safeDurationMs)
        : math.max(start + MagneticSnapMath.minSpanMs, cue.endMs);
    return _clampSelectionDuration(
      ClipSelection(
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
    _zoomProgress = MagneticSnapMath.zoomProgressForSpan(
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
    _selection = _selectionForCue(widget.activeCue);
    _resetViewport();
    _computeTargetSamples();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _mediaEngine = ref.read(playerMediaEngineProvider);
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

  Future<void> _scrubPreviewTo(int positionMs, {bool throttle = true}) async {
    final seek = widget.onPreviewSeek;
    if (seek == null) return;
    if (throttle &&
        _dragSeekClock.isRunning &&
        _dragSeekClock.elapsedMilliseconds < 60) {
      return;
    }
    _dragSeekClock
      ..reset()
      ..start();
    seek(positionMs);
  }

  /// Computes the 12 timestamps for the current visible window synchronously
  /// so the very first build after a zoom/pan already renders cached frames or
  /// starts loading the right tiles instead of waiting for a post-frame tick.
  void _computeTargetSamples() {
    const sampleCount = 12;
    final start = _viewStartMs;
    final span = math.max(1, _viewEndMs - _viewStartMs);
    final maxMs = math.max(start, _safeDurationMs);
    final targets = <int>[];
    void addTarget(int sampleMs) {
      if (targets.length >= sampleCount || targets.contains(sampleMs)) return;
      targets.add(sampleMs);
    }

    // The main player is already decoded at the cue's first frame when the
    // clipper opens. Prioritise that timestamp so a real image appears before
    // the isolated workers finish the rest of the overview.
    addTarget(_selection.startMs.clamp(start, maxMs).toInt());
    for (var index = 0; index < sampleCount; index++) {
      addTarget(
        (start + ((index + 0.5) * span / sampleCount).round())
            .clamp(0, maxMs)
            .toInt(),
      );
    }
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
      ++_thumbnailEpoch;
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

  Future<Uint8List?> _fetchThumbnail(Duration position) async {
    final override = _thumbnailFetcherOverride;
    if (override != null) {
      return override(widget.request.playableUri, position);
    }
    final engine = _mediaEngine;
    if (engine is MediaKitEngineAdapter) {
      // The main player is already open and paused at the cue start when the
      // panel mounts. Reuse that decoded frame for the first tile instead of
      // waiting for an isolated mpv worker to cold-start. Remaining samples
      // continue through the worker pool and never disturb live playback.
      final livePosition = engine.currentState.position.inMilliseconds;
      final targetPosition = position.inMilliseconds;
      if (!_liveFrameAttempted &&
          targetPosition == _selection.startMs &&
          (livePosition - targetPosition).abs() <= 1000) {
        _liveFrameAttempted = true;
        try {
          final frame = await engine.captureCurrentFrame(maxWidth: 96);
          if (frame.isOk) return frame.valueOrNull?.jpegBytes;
        } catch (_) {
          // Fall through to the isolated worker when the live surface is not
          // ready yet (for example during the first native video frame).
        }
      }
      return engine.captureFrameAt(position, maxWidth: 96);
    }
    return null;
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
    if (!immediate) {
      _thumbnailDebounce?.cancel();
      _thumbnailDebounce = Timer(const Duration(milliseconds: 90), () {
        _thumbnailDebounce = null;
        if (!mounted) return;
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
    if (_thumbnailFetcherOverride == null &&
        _mediaEngine is! MediaKitEngineAdapter) {
      return;
    }
    if (epoch != _thumbnailEpoch ||
        !mounted ||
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
    if (!mounted) return;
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
    _thumbnailActive++;
    _thumbnailsInFlight.add(sampleMs);
    unawaited(() async {
      try {
        final bytes = await _fetchThumbnail(Duration(milliseconds: sampleMs));
        if (!mounted || requestEpoch != _thumbnailEpoch) return;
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

  int _spanForProgress(double progress) => MagneticSnapMath.spanForZoomProgress(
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

  Future<void> _auditionRange() async {
    if (_auditioning) {
      await _cancelAudition();
      return;
    }
    final engine = _mediaEngine;
    if (engine == null) return;
    final generation = ++_auditionGeneration;
    final done = Completer<void>();
    _auditionDone = done;
    _auditioning = true;
    if (mounted) setState(() {});

    void finishWhenAtEnd(MediaPlaybackState next) {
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
    unawaited(_cancelAudition());
    if (mounted) widget.onClose();
  }

  Future<String?> _saveNamedClip(String rawTitle) async {
    final repo = ref.read(clipRepositoryProvider);
    if (repo == null) return '当前离线预览模式尚未挂载数据库，无法保存切片';
    final title = rawTitle.trim().isEmpty ? '精听切片' : rawTitle.trim();
    final res = await repo.createClip(
      mediaId: widget.request.mediaId,
      sourceUri: widget.request.sourceUri,
      languageCode: widget.request.primaryLanguageCode ?? 'en',
      title: title,
      startMs: _selection.startMs,
      endMs: _selection.endMs,
      transcriptText: widget.activeCue?.text ?? '',
      translationText: widget.activeCue?.translation ?? '',
    );
    if (!mounted) return null;
    return res.fold(
      onOk: (clip) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('已保存切片：${clip.title}')),
        );
        _closePanel();
        return null;
      },
      onErr: (error) => error.message,
    );
  }

  Future<void> _openSaveModal() async {
    final tokens = EchoStyleTokens.of(context);
    final cueText = (widget.activeCue?.text ?? '').trim();
    final initialName = cueText.isEmpty
        ? '精听切片'
        : (cueText.length > 28 ? '${cueText.substring(0, 28)}…' : cueText);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      clipBehavior: Clip.antiAlias,
      backgroundColor: tokens.bgCanvas,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(tokens.sheetRadius),
        ),
      ),
      builder: (_) => TrimSaveModal(
        initialName: initialName,
        onSave: _saveNamedClip,
      ),
    );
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
  }

  void _finishDrag() {
    final hadDrag = _dragMode != _DragHandleMode.none;
    _dragMode = _DragHandleMode.none;
    _dragOriginSelection = null;
    _dragAccumulatedMs = 0;
    if (hadDrag && mounted) {
      _syncClipRangeToController();
      _dragSeekClock.reset();
      unawaited(_scrubPreviewTo(_selection.startMs, throttle: false));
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
            MagneticSnapMath.panSelection(
              current: origin,
              deltaMs: rawStart - origin.startMs,
              durationMs: _safeDurationMs,
            ),
          );
          suppressAutoPan = true;
        } else if (!atCap && rawStart < origin.endMs - maxSpan) {
          next = _clampSelectionDuration(
            ClipSelection(
              startMs: origin.endMs - maxSpan,
              endMs: origin.endMs,
            ),
          );
          suppressAutoPan = true;
        } else {
          next = _clampSelectionDuration(
            MagneticSnapMath.adjustStart(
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
            MagneticSnapMath.panSelection(
              current: origin,
              deltaMs: rawEnd - origin.endMs,
              durationMs: _safeDurationMs,
            ),
          );
          suppressAutoPan = true;
        } else if (!atCap && rawEnd > origin.startMs + maxSpan) {
          next = _clampSelectionDuration(
            ClipSelection(
              startMs: origin.startMs,
              endMs: origin.startMs + maxSpan,
            ),
          );
          suppressAutoPan = true;
        } else {
          next = _clampSelectionDuration(
            MagneticSnapMath.adjustEnd(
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
          MagneticSnapMath.panSelection(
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
    setState(() {
      _selection = next;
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
    _thumbnailDebounce?.cancel();
    _thumbnailDebounce = null;
    _wheelZoomIdleTimer?.cancel();
    _wheelZoomIdleTimer = null;
    _wheelZooming = false;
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
      MagneticSnapMath.minSpanMs,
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
                  _zoomProgress - MagneticSnapMath.zoomProgressStep,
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
                  _zoomProgress + MagneticSnapMath.zoomProgressStep,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final viewportWidth = constraints.maxWidth;
              final selectionLeft = _timeToX(_selection.startMs, viewportWidth);
              final selectionRight = _timeToX(_selection.endMs, viewportWidth);
              final maxHandleLeft =
                  math.max(0.0, viewportWidth - 14).toDouble();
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
                              ? MagneticSnapMath.zoomProgressStep
                              : -MagneticSnapMath.zoomProgressStep),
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
                      final progress = MagneticSnapMath.zoomProgressForSpan(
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
                    child: SizedBox(
                      key: const ValueKey<String>('clipper_timeline'),
                      width: viewportWidth,
                      height: 108,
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
                          // Contact-sheet frames cover the whole visible time
                          // window, rather than only the active cue.
                          for (final entry in _visibleThumbnails(viewportWidth))
                            Positioned(
                              left: entry.left + 1,
                              top: 4,
                              width: math.max(0, entry.right - entry.left - 2),
                              height: 58,
                              child: IgnorePointer(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(3),
                                  child: ColoredBox(
                                    color: tokens.mediaOverlayTrack,
                                    child: Image.memory(
                                      entry.bytes,
                                      key: ValueKey<String>(
                                        'clipper_thumb_${entry.sampleMs}',
                                      ),
                                      // Show the complete frame in every tile;
                                      // never crop the speaker's face to fill it.
                                      fit: BoxFit.contain,
                                      gaplessPlayback: true,
                                      errorBuilder: (_, __, ___) =>
                                          const SizedBox.shrink(),
                                    ),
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
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            key: const ValueKey<String>('clipper_start_handle'),
                            left: (selectionLeft - 7)
                                .clamp(0.0, maxHandleLeft)
                                .toDouble(),
                            top: 32,
                            child: IgnorePointer(
                              child: _SelectionHandle(
                                label: '‹',
                                color: tokens.accentPrimary,
                                foreground: tokens.onAccentPrimary,
                              ),
                            ),
                          ),
                          Positioned(
                            key: const ValueKey<String>('clipper_end_handle'),
                            left: (selectionRight - 7)
                                .clamp(0.0, maxHandleLeft)
                                .toDouble(),
                            top: 32,
                            child: IgnorePointer(
                              child: _SelectionHandle(
                                label: '›',
                                color: tokens.accentPrimary,
                                foreground: tokens.onAccentPrimary,
                              ),
                            ),
                          ),
                          // The cap notice overlays the timeline; it must not
                          // insert a new row or shift the buttons below.
                          if (_selection.durationMs >= configuredMaxDurationMs)
                            Positioned(
                              left: 6,
                              top: 6,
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
  });

  final String initialName;
  final Future<String?> Function(String name) onSave;

  @override
  State<TrimSaveModal> createState() => _TrimSaveModalState();
}

class _TrimSaveModalState extends State<TrimSaveModal> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialName);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    // Stop EditableText's cursor activity while persistence and the sheet
    // dismissal are in flight; this keeps save deterministic in widget tests.
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onSave(_controller.text);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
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
                    onPressed:
                        _saving ? null : () => Navigator.of(context).pop(),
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
                    child: Text(_saving ? '保存中...' : '保存'),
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
    required this.label,
    required this.color,
    required this.foreground,
  });

  final String label;
  final Color color;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: foreground, width: 1),
      ),
      child: SizedBox(
        width: 14,
        height: 44,
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: foreground,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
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
  final List<CueTimeSpan> cues;

  double _mapTime(int timeMs, double width) {
    final span = math.max(1, viewEndMs - viewStartMs);
    return ((timeMs - viewStartMs) / span * width).clamp(0.0, width).toDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final border = tokens.subtleBorderSide;
    final borderPaint = Paint()
      ..color = border.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = border.width;
    final trackRect = Rect.fromLTWH(0, 0, size.width, size.height);
    final outerRRect = RRect.fromRectAndRadius(
      trackRect,
      Radius.circular(tokens.cardRadius),
    );
    canvas.drawRRect(outerRRect, Paint()..color = tokens.bgElevated);

    // Video contact strip occupies the top 62px; subtitle lane sits below.
    const videoStripBottom = 64.0;
    canvas.drawLine(
      const Offset(0, videoStripBottom + 2),
      Offset(size.width, videoStripBottom + 2),
      borderPaint,
    );

    final cuePaint = Paint()..color = tokens.bgSurface;
    // Lay out visible cues in up to two collision-free lanes so overlapping
    // subtitle timestamps never stack text on top of each other.
    final sortedCues = cues.toList()
      ..sort((a, b) => a.startMs.compareTo(b.startMs));
    final laneEndMs = <int>[viewStartMs, viewStartMs];
    final placed = <({CueTimeSpan cue, double left, double right, int lane})>[];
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
    final fontSize = twoLanes ? 11.5 : 12.5;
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
      canvas.drawRRect(cueRRect, borderPaint);
      final label = entry.cue.label.trim();
      if (label.isEmpty || rect.width < 12) continue;
      canvas.save();
      canvas.clipRect(rect.deflate(1));
      final textPainter = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
            height: 1.1,
          ),
        ),
        maxLines: 1,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: math.max(0, rect.width - 8));
      textPainter.paint(
        canvas,
        Offset(
          rect.left + 4,
          rect.top + math.max(0, (rect.height - textPainter.height) / 2),
        ),
      );
      canvas.restore();
    }

    canvas.drawRRect(outerRRect, borderPaint);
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
  });

  final EchoStyleTokens tokens;
  final int viewStartMs;
  final int viewEndMs;
  final ClipSelection selection;

  double _mapTime(int timeMs, double width) {
    final span = math.max(1, viewEndMs - viewStartMs);
    return ((timeMs - viewStartMs) / span * width).clamp(0.0, width).toDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final selectionLeft = _mapTime(selection.startMs, size.width);
    final selectionRight = _mapTime(selection.endMs, size.width);
    final left = math.min(selectionLeft, selectionRight);
    final right = math.max(selectionLeft, selectionRight);
    final selectionRect = Rect.fromLTRB(left, 0, right, size.height);
    final selectionRRect = RRect.fromRectAndRadius(
      selectionRect,
      Radius.circular(tokens.cardRadius),
    );
    canvas.drawRRect(
      selectionRRect,
      Paint()..color = tokens.accentPrimary.withValues(alpha: 0.14),
    );
    canvas.drawRRect(
      selectionRRect,
      Paint()
        ..color = tokens.accentPrimary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _TimelineSelectionOverlayPainter oldDelegate) {
    return oldDelegate.selection != selection ||
        oldDelegate.viewStartMs != viewStartMs ||
        oldDelegate.viewEndMs != viewEndMs ||
        oldDelegate.tokens != tokens;
  }
}
