import 'dart:math' as math;

import 'package:core_style/core_style.dart';
import 'package:material_ui/material_ui.dart';

/// Resolved geometry for an anchored word-lookup popover (#290).
///
/// The popover prefers sitting directly above [anchorRect] with its downward
/// arrow locked to `anchorRect.center.dx`, flips below only when there is not
/// enough headroom above, and clamps horizontally within [safePadding] +
/// [edgeMargin] while letting the arrow slide toward the anchor inside the
/// rounded corner insets.
@immutable
class AnchoredWordPopoverPlacement {
  const AnchoredWordPopoverPlacement({
    required this.left,
    required this.width,
    required this.maxHeight,
    required this.arrowCenterX,
    required this.placeBelow,
    this.bottom,
    this.top,
  });

  /// Horizontal offset from the overlay's left edge.
  final double left;

  /// Vertical offset from the overlay's bottom edge when [placeBelow] is false
  /// so the downward arrow tip always kisses the tapped word's top edge.
  final double? bottom;

  /// Vertical offset from the overlay's top edge when [placeBelow] is true so
  /// the upward arrow tip always kisses the tapped word's bottom edge.
  final double? top;

  /// Resolved popover card width.
  final double width;

  /// Maximum card height inside the available side above or below the anchor.
  final double maxHeight;

  /// Arrow tip X coordinate relative to the popover card's left edge.
  final double arrowCenterX;

  /// `true` when flipped beneath the tapped word due to tight space above.
  final bool placeBelow;
}

/// Computes responsive anchor-edge placement for a word lookup popover (#290).
AnchoredWordPopoverPlacement computeAnchoredWordPopoverPlacement({
  required Rect anchorRect,
  required Size viewportSize,
  EdgeInsets safePadding = EdgeInsets.zero,
  double preferredWidth = 300.0,
  double estimatedHeight = 190.0,
  double edgeMargin = 12.0,
  double arrowHeight = 8.0,
  double anchorGap = 4.0,
  double minArrowEdgeInset = 18.0,
}) {
  final usableWidth = math.max(
    140.0,
    viewportSize.width - safePadding.left - safePadding.right - edgeMargin * 2,
  );
  final width = math.min(preferredWidth, usableWidth);
  final minLeft = safePadding.left + edgeMargin;
  final maxLeft = math.max(
    minLeft,
    viewportSize.width - safePadding.right - edgeMargin - width,
  );
  final rawLeft = anchorRect.center.dx - width / 2;
  final left = rawLeft.clamp(minLeft, maxLeft).toDouble();
  final effectiveMinInset = math.min(minArrowEdgeInset, width / 2);
  final arrowCenterX = (anchorRect.center.dx - left)
      .clamp(effectiveMinInset, math.max(effectiveMinInset, width - effectiveMinInset))
      .toDouble();

  final topBound = safePadding.top + edgeMargin;
  final bottomBound = math.max(
    topBound + 80.0,
    viewportSize.height - safePadding.bottom - edgeMargin,
  );
  final spaceAbove = math.max(0.0, anchorRect.top - topBound);
  final spaceBelow = math.max(0.0, bottomBound - anchorRect.bottom);
  final needed = estimatedHeight + arrowHeight + anchorGap;
  final placeBelow = spaceAbove < needed && spaceBelow > spaceAbove;

  final availableSide = placeBelow ? spaceBelow : spaceAbove;
  final maxHeight = math.max(
    96.0,
    availableSide - arrowHeight - anchorGap,
  );

  if (placeBelow) {
    final top = math.min(
      math.max(topBound, anchorRect.bottom + anchorGap + arrowHeight),
      math.max(topBound, bottomBound - 96.0),
    );
    return AnchoredWordPopoverPlacement(
      left: left,
      top: top,
      width: width,
      maxHeight: math.max(96.0, bottomBound - top),
      arrowCenterX: arrowCenterX,
      placeBelow: true,
    );
  }

  final anchorBottomEdge = math.max(
    topBound + 96.0,
    math.min(bottomBound, anchorRect.top - anchorGap - arrowHeight),
  );
  return AnchoredWordPopoverPlacement(
    left: left,
    bottom: math.max(0.0, viewportSize.height - anchorBottomEdge),
    width: width,
    maxHeight: math.max(96.0, math.min(maxHeight, anchorBottomEdge - topBound)),
    arrowCenterX: arrowCenterX,
    placeBelow: false,
  );
}

/// Visual shell for the word-anchored popover with a crisp directional arrow
/// that points directly at the tapped word (#290).
class AnchoredWordPopoverFrame extends StatelessWidget {
  const AnchoredWordPopoverFrame({
    super.key,
    required this.placement,
    required this.child,
    this.arrowHeight = 8.0,
    this.arrowWidth = 16.0,
  });

  final AnchoredWordPopoverPlacement placement;
  final Widget child;
  final double arrowHeight;
  final double arrowWidth;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final borderSide = tokens.subtleBorderSide;
    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        border: Border.fromBorderSide(borderSide),
        boxShadow: tokens.cardShadows,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: placement.maxHeight),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          child: child,
        ),
      ),
    );

    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        card,
        Positioned(
          left: (placement.arrowCenterX - arrowWidth / 2)
              .clamp(0.0, math.max(0.0, placement.width - arrowWidth))
              .toDouble(),
          top: placement.placeBelow ? -arrowHeight : null,
          bottom: placement.placeBelow ? null : -arrowHeight,
          child: IgnorePointer(
            child: CustomPaint(
              size: Size(arrowWidth, arrowHeight),
              painter: _PopoverArrowPainter(
                fillColor: tokens.bgSurface,
                borderColor: borderSide.color,
                borderWidth: borderSide.width,
                pointUp: placement.placeBelow,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PopoverArrowPainter extends CustomPainter {
  const _PopoverArrowPainter({
    required this.fillColor,
    required this.borderColor,
    required this.borderWidth,
    required this.pointUp,
  });

  final Color fillColor;
  final Color borderColor;
  final double borderWidth;
  final bool pointUp;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final overlap = math.max(1.0, borderWidth);

    final fillPath = Path();
    final strokePath = Path();
    if (pointUp) {
      fillPath
        ..moveTo(0, h + overlap)
        ..lineTo(w / 2, 0)
        ..lineTo(w, h + overlap)
        ..close();
      strokePath
        ..moveTo(0, h)
        ..lineTo(w / 2, 0)
        ..lineTo(w, h);
    } else {
      fillPath
        ..moveTo(0, -overlap)
        ..lineTo(w / 2, h)
        ..lineTo(w, -overlap)
        ..close();
      strokePath
        ..moveTo(0, 0)
        ..lineTo(w / 2, h)
        ..lineTo(w, 0);
    }

    canvas.drawPath(
      fillPath,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill,
    );
    if (borderWidth > 0) {
      canvas.drawPath(
        strokePath,
        Paint()
          ..color = borderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = borderWidth
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PopoverArrowPainter oldDelegate) =>
      oldDelegate.fillColor != fillColor ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.borderWidth != borderWidth ||
      oldDelegate.pointUp != pointUp;
}
