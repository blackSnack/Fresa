import 'package:flutter/widgets.dart';
import 'package:riverpod/riverpod.dart';

/// Builder mounting an opaque video render surface token without leaking
/// concrete video SDK types into `feature_player` (ADR-0007).
typedef VideoSurfaceWidgetBuilder = Widget Function(
  BuildContext context,
  Object surface,
  Widget Function(BuildContext context, VoidCallback onExitFullscreen)
      fullscreenOverlayBuilder,
);

/// Composition-root widget builder for the active opaque video render surface.
final videoSurfaceWidgetBuilderProvider =
    Provider<VideoSurfaceWidgetBuilder?>((ref) => null);
