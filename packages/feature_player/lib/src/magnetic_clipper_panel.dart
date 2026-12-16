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
  WaveformData? _waveform;
  _DragHandleMode _dragMode = _DragHandleMode.none;

  int get _safeDurationMs {
    final cueMax = widget.request.cues.fold<int>(
      0,
      (prev, cue) => cue.endMs > prev ? cue.endMs : prev,
    );
    return math.max(10000, math.max(widget.totalDurationMs, cueMax));
  }

  List<CueTimeSpan> get _cueSpans => widget.request.cues
      .map(
        (cue) => CueTimeSpan(
          startMs: cue.startMs,
          endMs: cue.endMs,
          label: cue.text,
        ),
      )
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    final cue = widget.activeCue;
    final start = cue?.startMs ?? 0;
    final end = cue == null
        ? math.min(5000, _safeDurationMs)
        : math.max(start + MagneticSnapMath.minSpanMs, cue.endMs);
    _selection = ClipSelection(startMs: start, endMs: end);
    unawaited(_loadWaveform());
  }

  @override
  void didUpdateWidget(covariant MagneticClipperPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeCue?.index != widget.activeCue?.index) {
      final cue = widget.activeCue;
      final start = cue?.startMs ?? 0;
      final end = cue == null
          ? math.min(5000, _safeDurationMs)
          : math.max(start + MagneticSnapMath.minSpanMs, cue.endMs);
      setState(() => _selection = ClipSelection(startMs: start, endMs: end));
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
    setState(() => _zoom = MagneticSnapMath.clampZoom(nextZoom));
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

  void _onDragStart(Offset localPos, double trackWidth) {
    final duration = _safeDurationMs;
    final startX = (_selection.startMs / duration) * trackWidth;
    final endX = (_selection.endMs / duration) * trackWidth;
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
              final trackWidth = constraints.maxWidth * _zoom;
              final duration = _safeDurationMs;
              final selectionLeft = (_selection.startMs / duration) * trackWidth;
              final selectionWidth = math.max(
                12,
                ((_selection.endMs - _selection.startMs) / duration) * trackWidth,
              ).toDouble();
              return Listener(
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent) {
                    _setZoom(_zoom + (event.scrollDelta.dy < 0 ? 0.5 : -0.5));
                  }
                },
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: GestureDetector(
                    onHorizontalDragStart: (details) =>
                        _onDragStart(details.localPosition, trackWidth),
                    onHorizontalDragUpdate: (details) =>
                        _onDragUpdate(details.delta.dx, trackWidth),
                    onHorizontalDragEnd: (_) =>
                        _dragMode = _DragHandleMode.none,
                    child: SizedBox(
                      width: trackWidth,
                      height: 92,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: <Widget>[
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _MagneticTimelinePainter(
                                tokens: tokens,
                                durationMs: duration,
                                selection: _selection,
                                peaks: _waveform?.peaks ?? const <double>[],
                                cues: _cueSpans,
                              ),
                            ),
                          ),
                          Positioned(
                            left: selectionLeft,
                            top: 0,
                            width: selectionWidth,
                            bottom: 0,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: tokens.accentPrimarySoft,
                                  border: Border.all(
                                    color: tokens.accentPrimary,
                                    width: 2,
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: <Widget>[
                                    _SelectionHandle(
                                      label: '‹',
                                      color: tokens.accentPrimary,
                                      foreground: tokens.onAccentPrimary,
                                    ),
                                    _SelectionHandle(
                                      label: '›',
                                      color: tokens.accentPrimary,
                                      foreground: tokens.onAccentPrimary,
                                    ),
                                  ],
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
                onPressed: _auditionRange,
                icon: EchoV6Icon(
                  EchoV6IconKind.play,
                  size: 14,
                  color: tokens.textPrimary,
                ),
                label: const Text('试听'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
              const Spacer(),
              TextButton(
                key: const ValueKey<String>('clipper_cancel_btn'),
                onPressed: widget.onClose,
                child: const Text('取消'),
              ),
              const SizedBox(width: 6),
              FilledButton(
                key: const ValueKey<String>('clipper_save_btn'),
                onPressed: _openSaveModal,
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.accentPrimary,
                  foregroundColor: tokens.onAccentPrimary,
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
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
    return Container(
      width: 12,
      height: double.infinity,
      alignment: Alignment.center,
      color: color,
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontSize: 12,
          fontWeight: FontWeight.w700,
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
      final sourceIndex = (index * peaks.length / 64).floor().clamp(0, peaks.length - 1);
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
      final left = (cue.startMs / durationMs) * size.width;
      final right = (cue.endMs / durationMs) * size.width;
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

    final selectionLeft = (selection.startMs / durationMs) * size.width;
    final selectionRight = (selection.endMs / durationMs) * size.width;
    final selectionRect = Rect.fromLTRB(
      selectionLeft,
      0,
      selectionRight,
      size.height,
    );
    canvas.drawRect(
      selectionRect,
      Paint()..color = tokens.accentPrimarySoft,
    );
    final selectionPaint = Paint()
      ..color = tokens.accentPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRect(selectionRect, selectionPaint);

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
