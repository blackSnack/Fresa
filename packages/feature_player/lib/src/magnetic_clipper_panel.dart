import 'dart:async';
import 'dart:math' as math;

import 'package:core_style/core_style.dart';
import 'package:engine_media/engine_media.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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
  });

  final PlayerLaunchRequest request;
  final PlayerCueItem? activeCue;
  final int totalDurationMs;
  final VoidCallback onClose;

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
  double _zoom = 1.0;
  late int _viewStartMs;
  late int _viewEndMs;
  late int _baseViewportSpanMs;
  WaveformData? _waveform;
  _DragHandleMode _dragMode = _DragHandleMode.none;
  ClipSelection? _dragOriginSelection;
  int _dragAccumulatedMs = 0;
  StreamSubscription<MediaPlaybackState>? _auditionSub;
  Timer? _auditionTimer;
  Completer<void>? _auditionDone;
  IMediaEngine? _mediaEngine;
  int _auditionGeneration = 0;
  bool _auditioning = false;

  int get _safeDurationMs {
    final cueMax = widget.request.cues.fold<int>(
      0,
      (prev, cue) => cue.endMs > prev ? cue.endMs : prev,
    );
    return math.max(10000, math.max(widget.totalDurationMs, cueMax));
  }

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
    _baseViewportSpanMs = math.min(
      _safeDurationMs,
      math.max(30000, cueLength * 4),
    );
    final center = cue == null
        ? (_selection.startMs + _selection.endMs) / 2
        : (cue.startMs + cue.endMs) / 2;
    final maxStart = math.max(0, _safeDurationMs - _baseViewportSpanMs);
    _viewStartMs =
        (center - _baseViewportSpanMs / 2).round().clamp(0, maxStart).toInt();
    _viewEndMs = _viewStartMs + _baseViewportSpanMs;
    _zoom = 1.0;
  }

  @override
  void initState() {
    super.initState();
    _selection = _selectionForCue(widget.activeCue);
    _resetViewport();
    unawaited(_loadWaveform());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _mediaEngine = ref.read(playerMediaEngineProvider);
  }

  @override
  void didUpdateWidget(covariant MagneticClipperPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_dragMode != _DragHandleMode.none) return;
    if (oldWidget.activeCue?.index != widget.activeCue?.index ||
        oldWidget.totalDurationMs != widget.totalDurationMs) {
      setState(() {
        _selection = _selectionForCue(widget.activeCue);
        _resetViewport();
      });
    }
  }

  Future<void> _loadWaveform() async {
    final res = await const WaveformExtractor().extractPeaks(
      sourceUri: widget.request.playableUri,
      durationMs: _safeDurationMs,
      sampleCount: 64,
    );
    if (!mounted) return;
    res.fold(
      onOk: (data) => setState(() => _waveform = data),
      onErr: (_) {},
    );
  }

  void _setZoom(double nextZoom) {
    final next = MagneticSnapMath.clampZoom(nextZoom);
    final selectionSpan = _selection.durationMs;
    final requestedSpan = (_baseViewportSpanMs / next).round();
    final span = math
        .max(
          MagneticSnapMath.minSpanMs,
          math.max(selectionSpan, requestedSpan),
        )
        .clamp(MagneticSnapMath.minSpanMs, _safeDurationMs)
        .toInt();
    final center = (_selection.startMs + _selection.endMs) / 2;
    final maxStart = math.max(0, _safeDurationMs - span);
    final nextStart = (center - span / 2).round().clamp(0, maxStart).toInt();
    setState(() {
      _zoom = next;
      _viewStartMs = nextStart;
      _viewEndMs = nextStart + span;
    });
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
        if (mounted) setState(() {});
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
    if (mounted) setState(() {});
    await sub?.cancel();
    if (engine != null) {
      await engine.clearAbLoop();
      await engine.pause();
    }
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
    _dragMode = _DragHandleMode.none;
    _dragOriginSelection = null;
    _dragAccumulatedMs = 0;
  }

  void _onDragUpdate(
    double deltaX,
    double pointerX,
    double viewportWidth,
  ) {
    if (_dragMode == _DragHandleMode.none || viewportWidth <= 0) return;
    final deltaMs =
        ((deltaX / viewportWidth) * (_viewEndMs - _viewStartMs)).round();
    final origin = _dragOriginSelection ?? _selection;
    _dragAccumulatedMs += deltaMs;
    setState(() {
      switch (_dragMode) {
        case _DragHandleMode.start:
          _selection = _clampSelectionDuration(
            MagneticSnapMath.adjustStart(
              current: origin,
              rawStartMs: origin.startMs + _dragAccumulatedMs,
              durationMs: _safeDurationMs,
              cues: _cueSpans,
            ),
          );
        case _DragHandleMode.end:
          _selection = _clampSelectionDuration(
            MagneticSnapMath.adjustEnd(
              current: origin,
              rawEndMs: origin.endMs + _dragAccumulatedMs,
              durationMs: _safeDurationMs,
              cues: _cueSpans,
            ),
          );
        case _DragHandleMode.pan:
          _selection = _clampSelectionDuration(
            MagneticSnapMath.panSelection(
              current: origin,
              deltaMs: _dragAccumulatedMs,
              durationMs: _safeDurationMs,
            ),
          );
        case _DragHandleMode.none:
          break;
      }
      _autoPanForPointer(pointerX, viewportWidth, deltaX);
    });
  }

  @override
  void dispose() {
    ++_auditionGeneration;
    _auditionTimer?.cancel();
    _auditionTimer = null;
    unawaited(_auditionSub?.cancel());
    _auditionSub = null;
    final done = _auditionDone;
    if (done != null && !done.isCompleted) done.complete();
    _auditionDone = null;
    final engine = _mediaEngine;
    if (engine != null) {
      unawaited(engine.pause());
      unawaited(engine.clearAbLoop());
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
              _ClipperIconTextButton(
                key: const ValueKey<String>('clipper_zoom_out_btn'),
                label: '−',
                tooltip: '缩小时间轴',
                onPressed: () => _setZoom(_zoom - 1),
              ),
              Text(
                '${_zoom.toStringAsFixed(1)}x',
                key: const ValueKey<String>('clipper_zoom_label'),
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontFamily: tokens.monoFontFamily,
                  fontSize: 11,
                ),
              ),
              _ClipperIconTextButton(
                key: const ValueKey<String>('clipper_zoom_in_btn'),
                label: '+',
                tooltip: '放大时间轴',
                onPressed: () => _setZoom(_zoom + 1),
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
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent) {
                    _setZoom(_zoom + (event.scrollDelta.dy < 0 ? 0.5 : -0.5));
                  }
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (details) =>
                      _onDragStart(details.localPosition, viewportWidth),
                  onHorizontalDragUpdate: (details) => _onDragUpdate(
                    details.delta.dx,
                    details.localPosition.dx,
                    viewportWidth,
                  ),
                  onHorizontalDragEnd: (_) => _finishDrag(),
                  onHorizontalDragCancel: _finishDrag,
                  child: SizedBox(
                    key: const ValueKey<String>('clipper_timeline'),
                    width: viewportWidth,
                    height: 92,
                    child: Stack(
                      children: <Widget>[
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _MagneticTimelinePainter(
                              tokens: tokens,
                              viewStartMs: _viewStartMs,
                              viewEndMs: _viewEndMs,
                              selection: _selection,
                              peaks: _waveform?.peaks ?? const <double>[],
                              cues: _cueSpans,
                            ),
                          ),
                        ),
                        Positioned(
                          key: const ValueKey<String>('clipper_start_handle'),
                          left: (selectionLeft - 7)
                              .clamp(0.0, maxHandleLeft)
                              .toDouble(),
                          top: 24,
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
                          top: 24,
                          child: IgnorePointer(
                            child: _SelectionHandle(
                              label: '›',
                              color: tokens.accentPrimary,
                              foreground: tokens.onAccentPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          if (_selection.durationMs >= configuredMaxDurationMs)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  '已达到片段上限 ${_fmtMs(configuredMaxDurationMs)}',
                  key: const ValueKey<String>('clipper_max_duration_badge'),
                  style: TextStyle(
                    color: tokens.textTertiary,
                    fontFamily: tokens.monoFontFamily,
                    fontSize: 10,
                  ),
                ),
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
                onPressed: () {
                  unawaited(_cancelAudition());
                  widget.onClose();
                },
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
    required this.selection,
    required this.peaks,
    required this.cues,
  });

  final EchoStyleTokens tokens;
  final int viewStartMs;
  final int viewEndMs;
  final ClipSelection selection;
  final List<double> peaks;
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
    canvas.drawRRect(
      RRect.fromRectAndRadius(trackRect, Radius.circular(tokens.cardRadius)),
      Paint()..color = tokens.bgElevated,
    );

    const splitY = 48.0;
    canvas.drawLine(
      const Offset(0, splitY),
      Offset(size.width, splitY),
      borderPaint,
    );

    final wavePaint = Paint()
      ..color = tokens.accentAcoustic
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final bars = List<double>.generate(64, (index) {
      if (peaks.isEmpty) {
        return (0.25 + ((index * 17) % 70) / 100).clamp(0.2, 0.95);
      }
      final sourceIndex =
          (index * peaks.length / 64).floor().clamp(0, peaks.length - 1);
      return peaks[sourceIndex].clamp(0.2, 1.0);
    });
    final barWidth = size.width / 64;
    for (var index = 0; index < bars.length; index++) {
      final x = (index + 0.5) * barWidth;
      final height = (bars[index] * 34).clamp(5.0, 38.0);
      canvas.drawLine(
        Offset(x, splitY / 2 - height / 2),
        Offset(x, splitY / 2 + height / 2),
        wavePaint,
      );
    }

    final cuePaint = Paint()..color = tokens.bgElevated;
    for (final cue in cues) {
      final left = _mapTime(cue.startMs, size.width);
      final right = _mapTime(cue.endMs, size.width);
      if (right <= left) continue;
      final rect = Rect.fromLTRB(left, splitY + 8, right, size.height - 8);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        cuePaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        borderPaint,
      );
    }

    final selectionLeft = _mapTime(selection.startMs, size.width);
    final selectionRight = _mapTime(selection.endMs, size.width);
    final selectionRect = Rect.fromLTRB(
      math.min(selectionLeft, selectionRight),
      0,
      math.max(selectionLeft, selectionRight),
      size.height,
    );
    final selectionRRect = RRect.fromRectAndRadius(
      selectionRect,
      Radius.circular(tokens.cardRadius),
    );
    canvas.drawRRect(
      selectionRRect,
      Paint()..color = tokens.accentPrimary.withValues(alpha: 0.14),
    );
    final selectionPaint = Paint()
      ..color = tokens.accentPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRRect(selectionRRect, selectionPaint);

    canvas.drawRRect(
      RRect.fromRectAndRadius(trackRect, Radius.circular(tokens.cardRadius)),
      borderPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _MagneticTimelinePainter oldDelegate) {
    return oldDelegate.selection != selection ||
        oldDelegate.viewStartMs != viewStartMs ||
        oldDelegate.viewEndMs != viewEndMs ||
        oldDelegate.peaks.length != peaks.length ||
        oldDelegate.cues.length != cues.length ||
        oldDelegate.tokens != tokens;
  }
}
