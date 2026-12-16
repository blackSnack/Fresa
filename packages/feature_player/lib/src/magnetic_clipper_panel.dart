import 'dart:async';
import 'dart:math' as math;

import 'package:core_database/core_database.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_media/engine_media.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'player_models.dart';
import 'player_providers.dart';

/// In-place zoomable dual-track Magnetic Clipper expanded beneath the transport
/// toolbar while keeping video stage and active subtitle visible above.
class MagneticClipperPanel extends ConsumerStatefulWidget {
  const MagneticClipperPanel({
    super.key,
    required this.request,
    required this.activeCue,
    required this.totalDurationMs,
    required this.onClose,
    this.onSaved,
  });

  final PlayerLaunchRequest request;
  final PlayerCueItem? activeCue;
  final int totalDurationMs;
  final VoidCallback onClose;
  final ValueChanged<Clip>? onSaved;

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
  late final TextEditingController _titleController;
  final FocusNode _titleFocusNode = FocusNode(debugLabel: 'clipper_title_focus');
  late ClipSelection _selection;
  double _zoom = 1.0;
  WaveformData? _waveform;
  bool _saving = false;
  String? _statusMessage;
  _DragHandleMode _dragMode = _DragHandleMode.none;

  int get _safeDurationMs {
    final cueMax = widget.request.cues.fold<int>(
      0,
      (prev, c) => c.endMs > prev ? c.endMs : prev,
    );
    return math.max(
      10000,
      math.max(widget.totalDurationMs, cueMax),
    );
  }

  List<CueTimeSpan> get _cueSpans => widget.request.cues
      .map(
        (c) => CueTimeSpan(
          startMs: c.startMs,
          endMs: c.endMs,
          label: c.text,
        ),
      )
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    final cue = widget.activeCue;
    final defaultTitle = (cue?.text ?? '').trim();
    _titleController = TextEditingController(
      text: defaultTitle.isEmpty
          ? '精听切片'
          : (defaultTitle.length > 28
              ? '${defaultTitle.substring(0, 28)}…'
              : defaultTitle),
    );
    final start = cue?.startMs ?? 0;
    final end = cue != null
        ? math.max(start + MagneticSnapMath.minSpanMs, cue.endMs)
        : math.min(5000, _safeDurationMs);
    _selection = ClipSelection(startMs: start, endMs: end);
    unawaited(_loadWaveform());
  }

  @override
  void dispose() {
    _titleFocusNode.dispose();
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _loadWaveform() async {
    final res = await const WaveformExtractor().extractPeaks(
      sourceUri: widget.request.playableUri,
      durationMs: _safeDurationMs,
      sampleCount: 120,
    );
    if (!mounted) return;
    res.fold(
      onOk: (data) => setState(() => _waveform = data),
      onErr: (_) {},
    );
  }

  void _setZoom(double nextZoom) {
    setState(() {
      _zoom = MagneticSnapMath.clampZoom(nextZoom);
    });
  }

  Future<void> _auditionRange() async {
    final engine = ref.read(playerMediaEngineProvider);
    await engine.setAbLoop(
      Duration(milliseconds: _selection.startMs),
      Duration(milliseconds: _selection.endMs),
    );
    await engine.seek(Duration(milliseconds: _selection.startMs));
    await engine.play();
  }

  Future<void> _saveClip() async {
    if (_saving) return;
    final repo = ref.read(clipRepositoryProvider);
    if (repo == null) {
      setState(() => _statusMessage = '当前离线预览模式尚未挂载数据库，无法保存切片');
      return;
    }

    setState(() {
      _saving = true;
      _statusMessage = null;
    });

    final res = await repo.createClip(
      mediaId: widget.request.mediaId,
      sourceUri: widget.request.sourceUri,
      languageCode: widget.request.primaryLanguageCode ?? 'en',
      title: _titleController.text,
      startMs: _selection.startMs,
      endMs: _selection.endMs,
      transcriptText: widget.activeCue?.text ?? '',
      translationText: widget.activeCue?.translation ?? '',
    );
    if (!mounted) return;
    res.fold(
      onOk: (clip) {
        setState(() {
          _saving = false;
          _statusMessage = '已保存 M4A 切片并同步至闪卡与听写';
        });
        widget.onSaved?.call(clip);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('已保存切片：${clip.title}')),
        );
      },
      onErr: (err) => setState(() {
        _saving = false;
        _statusMessage = err.message;
      }),
    );
  }

  void _onDragStart(Offset localPos, double trackWidth) {
    final dur = _safeDurationMs;
    final startX = (_selection.startMs / dur) * trackWidth;
    final endX = (_selection.endMs / dur) * trackWidth;
    if ((localPos.dx - startX).abs() <= 16) {
      _dragMode = _DragHandleMode.start;
    } else if ((localPos.dx - endX).abs() <= 16) {
      _dragMode = _DragHandleMode.end;
    } else if (localPos.dx >= startX && localPos.dx <= endX) {
      _dragMode = _DragHandleMode.pan;
    } else {
      _dragMode = _DragHandleMode.none;
    }
  }

  void _onDragUpdate(double deltaX, double trackWidth) {
    if (_dragMode == _DragHandleMode.none || trackWidth <= 0) return;
    final deltaMs = ((deltaX / trackWidth) * (_safeDurationMs / _zoom)).round();
    setState(() {
      switch (_dragMode) {
        case _DragHandleMode.start:
          _selection = MagneticSnapMath.adjustStart(
            current: _selection,
            rawStartMs: _selection.startMs + deltaMs,
            durationMs: _safeDurationMs,
            cues: _cueSpans,
          );
        case _DragHandleMode.end:
          _selection = MagneticSnapMath.adjustEnd(
            current: _selection,
            rawEndMs: _selection.endMs + deltaMs,
            durationMs: _safeDurationMs,
            cues: _cueSpans,
          );
        case _DragHandleMode.pan:
          _selection = MagneticSnapMath.panSelection(
            current: _selection,
            deltaMs: deltaMs,
            durationMs: _safeDurationMs,
          );
        case _DragHandleMode.none:
          break;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final inSec = (_selection.startMs / 1000).toStringAsFixed(2);
    final outSec = (_selection.endMs / 1000).toStringAsFixed(2);

    return Card(
      key: const ValueKey<String>('magnetic_clipper_panel'),
      color: tokens.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        side: BorderSide(
          color: tokens.accentAcoustic,
          width: tokens.borderWidth * 1.5,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.content_cut,
                      size: 17,
                      color: tokens.accentAcoustic,
                    ),
                    const SizedBox(width: 6),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '✂️ 可缩放磁吸切片剪辑器',
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                        Text(
                          '${inSec}s – ${outSec}s · 磁吸字幕边界',
                          style: TextStyle(
                            color: tokens.textSecondary,
                            fontFamily: tokens.monoFontFamily,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    IconButton(
                      key: const ValueKey<String>('clipper_zoom_out_btn'),
                      tooltip: '缩小时间轴',
                      onPressed: () => _setZoom(_zoom - 1.0),
                      icon: const Icon(Icons.remove, size: 18),
                    ),
                    Text(
                      '${_zoom.toStringAsFixed(1)}x',
                      key: const ValueKey<String>('clipper_zoom_label'),
                      style: TextStyle(
                        fontFamily: tokens.monoFontFamily,
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                    IconButton(
                      key: const ValueKey<String>('clipper_zoom_in_btn'),
                      tooltip: '放大时间轴',
                      onPressed: () => _setZoom(_zoom + 1.0),
                      icon: const Icon(Icons.add, size: 18),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey<String>('clipper_audition_btn'),
                      onPressed: _auditionRange,
                      icon: const Icon(Icons.loop, size: 16),
                      label: const Text('试听'),
                    ),
                    FilledButton.icon(
                      key: const ValueKey<String>('clipper_save_btn'),
                      onPressed: _saving ? null : _saveClip,
                      icon: const Icon(Icons.save_alt, size: 16),
                      label: Text(_saving ? '保存中...' : '保存切片'),
                    ),
                    IconButton(
                      key: const ValueKey<String>('clipper_close_btn'),
                      tooltip: '收起剪辑器',
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 6),
            LayoutBuilder(
              builder: (context, constraints) {
                final trackWidth = constraints.maxWidth * _zoom;
                return Listener(
                  onPointerSignal: (event) {
                    if (event is PointerScrollEvent) {
                      final delta = event.scrollDelta.dy < 0 ? 0.5 : -0.5;
                      _setZoom(_zoom + delta);
                    }
                  },
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: GestureDetector(
                      onHorizontalDragStart: (d) =>
                          _onDragStart(d.localPosition, trackWidth),
                      onHorizontalDragUpdate: (d) =>
                          _onDragUpdate(d.delta.dx, trackWidth),
                      onHorizontalDragEnd: (_) =>
                          _dragMode = _DragHandleMode.none,
                      child: SizedBox(
                        width: trackWidth,
                        height: 82,
                        child: CustomPaint(
                          painter: _MagneticTimelinePainter(
                            tokens: tokens,
                            durationMs: _safeDurationMs,
                            selection: _selection,
                            peaks: _waveform?.peaks ?? const <double>[],
                            cues: _cueSpans,
                          ),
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
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('clipper_title_input'),
                    controller: _titleController,
                    focusNode: _titleFocusNode,
                    decoration: const InputDecoration(
                      labelText: '切片名称',
                      isDense: true,
                    ),
                  ),
                ),

              ],
            ),
            if (_statusMessage != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                _statusMessage!,
                key: const ValueKey<String>('clipper_status_text'),
                style: TextStyle(
                  color: tokens.accentPrimary,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MagneticTimelinePainter extends CustomPainter {
  const _MagneticTimelinePainter({
    required this.tokens,
    required this.durationMs,
    required this.selection,
    required this.peaks,
    required this.cues,
  });

  final EchoStyleTokens tokens;
  final int durationMs;
  final ClipSelection selection;
  final List<double> peaks;
  final List<CueTimeSpan> cues;

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = tokens.bgElevated;
    final border = tokens.subtleBorderSide;
    final borderPaint = Paint()
      ..color = border.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = border.width;

    final trackRect = Rect.fromLTWH(0, 0, size.width, size.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(trackRect, Radius.circular(tokens.cardRadius)),
      bgPaint,
    );

    const splitY = 46.0;
    canvas.drawLine(
      const Offset(0, splitY),
      Offset(size.width, splitY),
      borderPaint,
    );

    // Upper track: downsampled waveform bars + keyframe ticks
    final wavePaint = Paint()
      ..color = tokens.accentAcoustic
      ..strokeWidth = tokens.borderWidth * 2
      ..strokeCap = StrokeCap.round;
    if (peaks.isNotEmpty) {
      final step = size.width / peaks.length;
      for (var i = 0; i < peaks.length; i++) {
        final x = (i + 0.5) * step;
        final h = (peaks[i] * 34).clamp(4.0, 36.0);
        const mid = splitY / 2;
        canvas.drawLine(
          Offset(x, mid - h / 2),
          Offset(x, mid + h / 2),
          wavePaint,
        );
      }
    }

    // Lower track: subtitle cue blocks & millisecond ticks
    final cueFillPaint = Paint()..color = tokens.accentPrimarySoft;
    for (final cue in cues) {
      final left = (cue.startMs / durationMs) * size.width;
      final right = (cue.endMs / durationMs) * size.width;
      if (right <= left) continue;
      final r = Rect.fromLTRB(left, splitY + 8, right, size.height - 8);
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(4)),
        cueFillPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(4)),
        borderPaint,
      );
    }

    // Active [In, Out] magnetic selection overlay + draggable boundary bars.
    final selLeft = (selection.startMs / durationMs) * size.width;
    final selRight = (selection.endMs / durationMs) * size.width;
    final selRect = Rect.fromLTRB(selLeft, 0, selRight, size.height);
    canvas.drawRect(
      selRect,
      Paint()..color = tokens.accentAcousticSoft,
    );

    final selectionEdgePaint = Paint()
      ..color = tokens.accentAcoustic
      ..strokeWidth = tokens.borderWidth * 2;
    canvas.drawLine(
      Offset(selLeft, 0),
      Offset(selRight, 0),
      selectionEdgePaint,
    );
    canvas.drawLine(
      Offset(selLeft, size.height),
      Offset(selRight, size.height),
      selectionEdgePaint,
    );

    final handlePaint = Paint()
      ..color = tokens.accentAcoustic
      ..strokeWidth = tokens.borderWidth * 12;
    canvas.drawLine(
      Offset(selLeft, 0),
      Offset(selLeft, size.height),
      handlePaint,
    );
    canvas.drawLine(
      Offset(selRight, 0),
      Offset(selRight, size.height),
      handlePaint,
    );

    canvas.drawRRect(
      RRect.fromRectAndRadius(trackRect, Radius.circular(tokens.cardRadius)),
      borderPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _MagneticTimelinePainter oldDelegate) {
    return oldDelegate.selection != selection ||
        oldDelegate.peaks.length != peaks.length ||
        oldDelegate.cues.length != cues.length ||
        oldDelegate.tokens != tokens;
  }
}
