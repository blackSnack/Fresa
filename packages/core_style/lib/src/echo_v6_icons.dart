import 'package:material_ui/material_ui.dart';

import 'echo_style_tokens.dart';

/// Crisp inline vector icons used by the V6 shell and feature surfaces.
enum EchoV6IconKind {
  library,
  dictation,
  cards,
  importIcon,
  me,
  back,
  chev,
  close,
  check,
  play,
  pause,
  mic,
  info,
  bookmark,
  bookmarkOn,
  loop,
  eye,
  eyeOff,
  slice,
  subtitles,
  vol,
  more,
  flip,
  filter,
  refresh,
  fit,
  film,
  wave,
  folderStack,
  server,
  cloud,
  rss,
  playStream,
  brandWave,
  autoAlign,
  episodes,
}

/// A small, theme-aware V6 vector icon.
class EchoV6Icon extends StatelessWidget {
  const EchoV6Icon(
    this.kind, {
    super.key,
    this.size = 17,
    this.color,
    this.strokeWidth = 1.8,
  });

  final EchoV6IconKind kind;
  final double size;
  final Color? color;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokenColor = theme.extension<EchoStyleTokens>()?.textPrimary;
    final resolvedColor = color ??
        IconTheme.of(context).color ??
        tokenColor ??
        theme.colorScheme.onSurface;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _EchoV6IconPainter(
          kind: kind,
          color: resolvedColor,
          strokeWidth: strokeWidth,
        ),
        size: Size.square(size),
      ),
    );
  }
}

final class _EchoV6IconPainter extends CustomPainter {
  const _EchoV6IconPainter({
    required this.kind,
    required this.color,
    required this.strokeWidth,
  });

  final EchoV6IconKind kind;
  final Color color;
  final double strokeWidth;

  Paint _strokePaint({double? width}) {
    return Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width ?? strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
  }

  Paint _fillPaint() {
    return Paint()
      ..color = color
      ..style = PaintingStyle.fill;
  }

  void _line(Canvas canvas, double x1, double y1, double x2, double y2,
      {double? width}) {
    canvas.drawLine(
      Offset(x1, y1),
      Offset(x2, y2),
      _strokePaint(width: width),
    );
  }

  void _dot(Canvas canvas, double x, double y, {double? width}) {
    canvas.drawCircle(
      Offset(x, y),
      (width ?? strokeWidth) / 2,
      _strokePaint(width: width),
    );
  }

  void _polyline(Canvas canvas, List<Offset> points, {double? width}) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(path, _strokePaint(width: width));
  }

  void _roundedRect(Canvas canvas, double left, double top, double width,
      double height, double radius) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, width, height),
        Radius.circular(radius),
      ),
      _strokePaint(),
    );
  }

  void _fillRoundedRect(Canvas canvas, double left, double top, double width,
      double height, double radius) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, width, height),
        Radius.circular(radius),
      ),
      _fillPaint(),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);

    switch (kind) {
      case EchoV6IconKind.library:
        final path = Path()
          ..moveTo(4, 19.5)
          ..lineTo(4, 4.5)
          ..arcToPoint(
            const Offset(6.5, 2),
            radius: const Radius.circular(2.5),
          )
          ..lineTo(20, 2)
          ..lineTo(20, 22)
          ..lineTo(6.5, 22)
          ..arcToPoint(
            const Offset(4, 19.5),
            radius: const Radius.circular(2.5),
          );
        canvas.drawPath(path, _strokePaint());
        _line(canvas, 6.5, 17, 20, 17);
      case EchoV6IconKind.dictation:
        _roundedRect(canvas, 2, 4, 20, 16, 2);
        for (final point in const <Offset>[
          Offset(6, 8),
          Offset(10, 8),
          Offset(14, 8),
          Offset(18, 8),
          Offset(8, 12),
          Offset(12, 12),
          Offset(16, 12),
        ]) {
          _dot(canvas, point.dx, point.dy, width: strokeWidth);
        }
        _line(canvas, 7, 16, 17, 16);
      case EchoV6IconKind.cards:
        _roundedRect(canvas, 3, 6, 13, 14, 2);
        final path = Path()
          ..moveTo(8, 6)
          ..lineTo(8, 4)
          ..arcToPoint(
            const Offset(10, 2),
            radius: const Radius.circular(2),
          )
          ..lineTo(19, 2)
          ..arcToPoint(
            const Offset(21, 4),
            radius: const Radius.circular(2),
          )
          ..lineTo(21, 14)
          ..arcToPoint(
            const Offset(19, 16),
            radius: const Radius.circular(2),
          )
          ..lineTo(16, 16);
        canvas.drawPath(path, _strokePaint());
      case EchoV6IconKind.importIcon:
        final path = Path()
          ..moveTo(21, 15)
          ..lineTo(21, 19)
          ..arcToPoint(
            const Offset(19, 21),
            radius: const Radius.circular(2),
          )
          ..lineTo(5, 21)
          ..arcToPoint(
            const Offset(3, 19),
            radius: const Radius.circular(2),
          )
          ..lineTo(3, 15);
        canvas.drawPath(path, _strokePaint());
        _polyline(canvas,
            const <Offset>[Offset(7, 10), Offset(12, 15), Offset(17, 10)]);
        _line(canvas, 12, 15, 12, 3);
      case EchoV6IconKind.me:
        canvas.drawCircle(const Offset(12, 8), 4, _strokePaint());
        final path = Path()
          ..moveTo(4, 21)
          ..cubicTo(4, 16.58, 7.58, 13, 12, 13)
          ..cubicTo(16.42, 13, 20, 16.58, 20, 21);
        canvas.drawPath(path, _strokePaint());
      case EchoV6IconKind.back:
        _polyline(canvas,
            const <Offset>[Offset(15, 18), Offset(9, 12), Offset(15, 6)],
            width: 2);
      case EchoV6IconKind.chev:
        _polyline(
            canvas, const <Offset>[Offset(9, 18), Offset(15, 12), Offset(9, 6)],
            width: 2);
      case EchoV6IconKind.close:
        _line(canvas, 18, 6, 6, 18, width: 2);
        _line(canvas, 6, 6, 18, 18, width: 2);
      case EchoV6IconKind.check:
        _polyline(
            canvas, const <Offset>[Offset(20, 6), Offset(9, 17), Offset(4, 12)],
            width: 2.6);
      case EchoV6IconKind.play:
        final path = Path()
          ..moveTo(6, 4)
          ..lineTo(20, 12)
          ..lineTo(6, 20)
          ..close();
        canvas.drawPath(path, _fillPaint());
      case EchoV6IconKind.pause:
        _fillRoundedRect(canvas, 6, 4, 4, 16, 1);
        _fillRoundedRect(canvas, 14, 4, 4, 16, 1);
      case EchoV6IconKind.mic:
        final capsule = RRect.fromRectAndRadius(
          const Rect.fromLTWH(9, 2, 6, 13),
          const Radius.circular(3),
        );
        canvas.drawRRect(capsule, _strokePaint(width: 2));
        final path = Path()
          ..moveTo(19, 10)
          ..lineTo(19, 12)
          ..cubicTo(19, 15.87, 15.87, 19, 12, 19)
          ..cubicTo(8.13, 19, 5, 15.87, 5, 12)
          ..lineTo(5, 10);
        canvas.drawPath(path, _strokePaint(width: 2));
        _line(canvas, 12, 19, 12, 22, width: 2);
      case EchoV6IconKind.info:
        canvas.drawCircle(const Offset(12, 12), 9, _strokePaint());
        _line(canvas, 12, 16, 12, 12);
        _dot(canvas, 12, 8, width: strokeWidth);
      case EchoV6IconKind.bookmark:
        final path = Path()
          ..moveTo(19, 21)
          ..lineTo(12, 17)
          ..lineTo(5, 21)
          ..lineTo(5, 5)
          ..arcToPoint(
            const Offset(7, 3),
            radius: const Radius.circular(2),
          )
          ..lineTo(17, 3)
          ..arcToPoint(
            const Offset(19, 5),
            radius: const Radius.circular(2),
          )
          ..close();
        canvas.drawPath(path, _strokePaint());
      case EchoV6IconKind.bookmarkOn:
        final path = Path()
          ..moveTo(19, 21)
          ..lineTo(12, 17)
          ..lineTo(5, 21)
          ..lineTo(5, 5)
          ..arcToPoint(
            const Offset(7, 3),
            radius: const Radius.circular(2),
          )
          ..lineTo(17, 3)
          ..arcToPoint(
            const Offset(19, 5),
            radius: const Radius.circular(2),
          )
          ..close();
        canvas.drawPath(path, _fillPaint());
        canvas.drawPath(path, _strokePaint());
      case EchoV6IconKind.loop:
        final first = Path()
          ..moveTo(17, 2)
          ..lineTo(21, 6)
          ..lineTo(17, 10);
        canvas.drawPath(first, _strokePaint());
        final second = Path()
          ..moveTo(3, 11)
          ..lineTo(3, 10)
          ..cubicTo(3, 7.79, 4.79, 6, 7, 6)
          ..lineTo(21, 6);
        canvas.drawPath(second, _strokePaint());
        final third = Path()
          ..moveTo(7, 22)
          ..lineTo(3, 18)
          ..lineTo(7, 14);
        canvas.drawPath(third, _strokePaint());
        final fourth = Path()
          ..moveTo(21, 13)
          ..lineTo(21, 14)
          ..cubicTo(21, 16.21, 19.21, 18, 17, 18)
          ..lineTo(3, 18);
        canvas.drawPath(fourth, _strokePaint());
      case EchoV6IconKind.eye:
        final path = Path()
          ..moveTo(2, 12)
          ..cubicTo(2, 12, 5, 5, 12, 5)
          ..cubicTo(19, 5, 22, 12, 22, 12)
          ..cubicTo(22, 12, 19, 19, 12, 19)
          ..cubicTo(5, 19, 2, 12, 2, 12)
          ..close();
        canvas.drawPath(path, _strokePaint());
        canvas.drawCircle(const Offset(12, 12), 3, _strokePaint());
      case EchoV6IconKind.eyeOff:
        final iris = Path()
          ..moveTo(9.88, 9.88)
          ..cubicTo(8.71, 11.05, 8.71, 12.95, 9.88, 14.12)
          ..cubicTo(11.05, 15.29, 12.95, 15.29, 14.12, 14.12)
          ..cubicTo(15.29, 12.95, 15.29, 11.05, 14.12, 9.88);
        canvas.drawPath(iris, _strokePaint());
        final outer = Path()
          ..moveTo(10.73, 5.08)
          ..cubicTo(11.15, 5.03, 11.57, 5, 12, 5)
          ..cubicTo(19, 5, 22, 12, 22, 12)
          ..cubicTo(22, 12, 21.37, 13.42, 20.33, 14.68);
        canvas.drawPath(outer, _strokePaint());
        final lower = Path()
          ..moveTo(6.61, 6.61)
          ..cubicTo(3.83, 8.83, 2, 12, 2, 12)
          ..cubicTo(2, 12, 5, 19, 12, 19)
          ..cubicTo(14.03, 19, 15.84, 18.39, 17.39, 17.39);
        canvas.drawPath(lower, _strokePaint());
        _line(canvas, 2, 2, 22, 22);
      case EchoV6IconKind.slice:
        _roundedRect(canvas, 6, 5, 12, 14, 2);
        _polyline(
            canvas, const <Offset>[Offset(3, 9), Offset(1, 12), Offset(3, 15)]);
        _polyline(canvas,
            const <Offset>[Offset(21, 9), Offset(23, 12), Offset(21, 15)]);
      case EchoV6IconKind.subtitles:
        _roundedRect(canvas, 2, 5, 20, 14, 2);
        _line(canvas, 6, 12, 10, 12);
        _line(canvas, 14, 12, 18, 12);
        _line(canvas, 6, 16, 14, 16);
      case EchoV6IconKind.vol:
        final path = Path()
          ..moveTo(11, 5)
          ..lineTo(6, 9)
          ..lineTo(2, 9)
          ..lineTo(2, 15)
          ..lineTo(6, 15)
          ..lineTo(11, 19)
          ..close();
        canvas.drawPath(path, _strokePaint(width: 2));
        final wave = Path()
          ..moveTo(15.54, 8.46)
          ..cubicTo(18.47, 11.39, 18.47, 12.61, 15.54, 15.54);
        canvas.drawPath(wave, _strokePaint(width: 2));
      case EchoV6IconKind.more:
        for (final x in const <double>[5, 12, 19]) {
          canvas.drawCircle(Offset(x, 12), 1.7, _fillPaint());
        }
      case EchoV6IconKind.flip:
        final first = Path()
          ..moveTo(21, 12)
          ..cubicTo(21, 7.03, 16.97, 3, 12, 3)
          ..cubicTo(9.34, 3, 6.82, 4.09, 5.26, 5.74)
          ..lineTo(3, 8);
        canvas.drawPath(first, _strokePaint(width: 2));
        _polyline(
            canvas, const <Offset>[Offset(3, 3), Offset(3, 8), Offset(8, 8)],
            width: 2);
        final second = Path()
          ..moveTo(3, 12)
          ..cubicTo(3, 16.97, 7.03, 21, 12, 21)
          ..cubicTo(14.66, 21, 17.18, 19.91, 18.74, 18.26)
          ..lineTo(21, 16);
        canvas.drawPath(second, _strokePaint(width: 2));
        _polyline(canvas,
            const <Offset>[Offset(16, 16), Offset(21, 16), Offset(21, 21)],
            width: 2);
      case EchoV6IconKind.filter:
        _line(canvas, 4, 6, 20, 6, width: 2);
        _line(canvas, 7, 12, 17, 12, width: 2);
        _line(canvas, 10, 18, 14, 18, width: 2);
      case EchoV6IconKind.refresh:
        final first = Path()
          ..moveTo(3, 12)
          ..cubicTo(3, 7.03, 7.03, 3, 12, 3)
          ..cubicTo(15.34, 3, 18.18, 4.82, 19.74, 7)
          ..lineTo(21, 8);
        canvas.drawPath(first, _strokePaint(width: 2));
        _polyline(
            canvas, const <Offset>[Offset(21, 3), Offset(21, 8), Offset(16, 8)],
            width: 2);
        final second = Path()
          ..moveTo(21, 12)
          ..cubicTo(21, 16.97, 16.97, 21, 12, 21)
          ..cubicTo(8.66, 21, 5.82, 19.18, 4.26, 17)
          ..lineTo(3, 16);
        canvas.drawPath(second, _strokePaint(width: 2));
        _polyline(
            canvas, const <Offset>[Offset(8, 16), Offset(3, 16), Offset(3, 21)],
            width: 2);
      case EchoV6IconKind.fit:
        // Four corner brackets: fit the entire media/timeline into view.
        _line(canvas, 4, 8, 4, 4, width: 2);
        _line(canvas, 4, 4, 8, 4, width: 2);
        _line(canvas, 16, 4, 20, 4, width: 2);
        _line(canvas, 20, 4, 20, 8, width: 2);
        _line(canvas, 4, 16, 4, 20, width: 2);
        _line(canvas, 4, 20, 8, 20, width: 2);
        _line(canvas, 16, 20, 20, 20, width: 2);
        _line(canvas, 20, 20, 20, 16, width: 2);
      case EchoV6IconKind.film:
        _roundedRect(canvas, 2, 4, 20, 16, 2);
        _line(canvas, 7, 4, 7, 20, width: 2);
        _line(canvas, 17, 4, 17, 20, width: 2);
        _line(canvas, 2, 9, 7, 9, width: 2);
        _line(canvas, 2, 15, 7, 15, width: 2);
        _line(canvas, 17, 9, 22, 9, width: 2);
        _line(canvas, 17, 15, 22, 15, width: 2);
      case EchoV6IconKind.wave:
        _line(canvas, 4, 10, 4, 14, width: 2.2);
        _line(canvas, 8, 6, 8, 18, width: 2.2);
        _line(canvas, 12, 3, 12, 21, width: 2.2);
        _line(canvas, 16, 7, 16, 17, width: 2.2);
        _line(canvas, 20, 10, 20, 14, width: 2.2);
      case EchoV6IconKind.folderStack:
        final path = Path()
          ..moveTo(4, 20)
          ..lineTo(20, 20)
          ..arcToPoint(
            const Offset(22, 18),
            radius: const Radius.circular(2),
          )
          ..lineTo(22, 8)
          ..arcToPoint(
            const Offset(20, 6),
            radius: const Radius.circular(2),
          )
          ..lineTo(12.07, 6)
          ..cubicTo(11.41, 6, 10.79, 5.67, 10.41, 5.1)
          ..lineTo(9.59, 3.9)
          ..cubicTo(9.21, 3.33, 8.59, 3, 7.93, 3)
          ..lineTo(4, 3)
          ..arcToPoint(
            const Offset(2, 5),
            radius: const Radius.circular(2),
          )
          ..lineTo(2, 18)
          ..arcToPoint(
            const Offset(4, 20),
            radius: const Radius.circular(2),
          )
          ..close();
        canvas.drawPath(path, _strokePaint(width: 2));
      case EchoV6IconKind.server:
        _roundedRect(canvas, 2, 3, 20, 8, 2);
        _roundedRect(canvas, 2, 13, 20, 8, 2);
        _dot(canvas, 6, 7, width: 2);
        _dot(canvas, 6, 17, width: 2);
      case EchoV6IconKind.cloud:
        final path = Path()
          ..moveTo(17.5, 19)
          ..lineTo(9, 19)
          ..cubicTo(5.13, 19, 2, 15.87, 2, 12)
          ..cubicTo(2, 8.13, 5.13, 5, 9, 5)
          ..cubicTo(12.21, 5, 14.89, 7.16, 15.71, 10)
          ..lineTo(17.5, 10)
          ..cubicTo(19.99, 10, 22, 12.01, 22, 14.5)
          ..cubicTo(22, 16.99, 19.99, 19, 17.5, 19);
        canvas.drawPath(path, _strokePaint(width: 2));
      case EchoV6IconKind.rss:
        final first = Path()
          ..moveTo(4, 11)
          ..cubicTo(8.97, 11, 13, 15.03, 13, 20);
        canvas.drawPath(first, _strokePaint(width: 2.1));
        final second = Path()
          ..moveTo(4, 4)
          ..cubicTo(12.84, 4, 20, 11.16, 20, 20);
        canvas.drawPath(second, _strokePaint(width: 2.1));
        canvas.drawCircle(const Offset(5, 19), 1.5, _fillPaint());
      case EchoV6IconKind.playStream:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(2, 4, 20, 16),
            const Radius.circular(3),
          ),
          _strokePaint(width: 2),
        );
        final path = Path()
          ..moveTo(10, 8.5)
          ..lineTo(16, 12)
          ..lineTo(10, 15.5)
          ..close();
        canvas.drawPath(path, _fillPaint());
      case EchoV6IconKind.brandWave:
        _line(canvas, 4, 10, 4, 14, width: 2);
        _line(canvas, 8, 6, 8, 18, width: 2);
        _line(canvas, 12, 3, 12, 21, width: 2);
        _line(canvas, 16, 7, 16, 17, width: 2);
        _line(canvas, 20, 10, 20, 14, width: 2);
      case EchoV6IconKind.autoAlign:
        // Vertical calibration axis snapping two centered subtitle bars.
        _line(canvas, 12, 3.5, 12, 20.5, width: 1.8);
        _line(canvas, 4.5, 8.5, 9.5, 8.5, width: 2.1);
        _line(canvas, 14.5, 8.5, 19.5, 8.5, width: 2.1);
        _line(canvas, 6.5, 15.5, 9.5, 15.5, width: 2.1);
        _line(canvas, 14.5, 15.5, 17.5, 15.5, width: 2.1);
      case EchoV6IconKind.episodes:
        // Episode list bars with a compact play indicator on the bottom right.
        _line(canvas, 3.5, 6.5, 20.5, 6.5, width: 2);
        _line(canvas, 3.5, 12, 14.5, 12, width: 2);
        _line(canvas, 3.5, 17.5, 12, 17.5, width: 2);
        final playPath = Path()
          ..moveTo(16.5, 13)
          ..lineTo(21, 16)
          ..lineTo(16.5, 19)
          ..close();
        canvas.drawPath(playPath, _fillPaint());
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _EchoV6IconPainter oldDelegate) {
    return oldDelegate.kind != kind ||
        oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}
