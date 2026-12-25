import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:flutter/widgets.dart';

/// Opaque [VideoRenderSurface] backed by a native Windows Media Foundation
/// `IMFMediaEngine` Flutter `Texture` (Issue #156 Spike — NEVER merge to master).
final class MfVideoRenderSurface implements VideoRenderSurface {
  MfVideoRenderSurface({
    required this.textureIdListenable,
    required this.aspectRatioListenable,
    String? surfaceId,
  }) : surfaceId = surfaceId ?? 'mf_surface_${++_nextId}';

  static int _nextId = 0;

  final ValueNotifier<int?> textureIdListenable;
  final ValueNotifier<double> aspectRatioListenable;

  @override
  final String surfaceId;

  @override
  bool get supportsFullscreen => false;

  @override
  bool get isFullscreen => false;

  @override
  Future<Result<void, EchoError>> toggleFullscreen() async {
    return const Err<void, EchoError>(
      EchoError(
        code: EchoErrorCode.resourceUnavailable,
        message: 'MF Spike surface does not implement fullscreen toggle',
      ),
    );
  }

  @override
  Future<Result<void, EchoError>> exitFullscreen() async =>
      const Ok<void, EchoError>(null);
}

/// Callback matching `feature_player`'s fullscreen overlay slot signature.
typedef MfFullscreenOverlayBuilder = Widget Function(
  BuildContext context,
  VoidCallback onExitFullscreen,
);

/// Mounts the native Windows Media Foundation texture inside an opaque surface
/// widget while keeping `feature_player` completely free of Media Foundation.
class MfVideoSurfaceWidget extends StatelessWidget {
  const MfVideoSurfaceWidget({
    super.key,
    required this.surface,
  });

  final MfVideoRenderSurface surface;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF000000),
      child: Center(
        child: ValueListenableBuilder<int?>(
          valueListenable: surface.textureIdListenable,
          builder: (context, textureId, _) {
            if (textureId == null) {
              return const SizedBox.shrink();
            }
            return ValueListenableBuilder<double>(
              valueListenable: surface.aspectRatioListenable,
              builder: (context, aspectRatio, _) {
                final safeAspect =
                    aspectRatio.isFinite && aspectRatio > 0.1
                        ? aspectRatio
                        : (16 / 9);
                return AspectRatio(
                  aspectRatio: safeAspect,
                  child: Texture(
                    key: ValueKey<String>('mf_texture_$textureId'),
                    textureId: textureId,
                    filterQuality: FilterQuality.medium,
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// Composition-root builder mounting an [MfVideoRenderSurface] widget.
Widget buildMfVideoSurface(
  BuildContext context,
  VideoRenderSurface surface,
  MfFullscreenOverlayBuilder fullscreenOverlayBuilder,
) {
  if (surface is! MfVideoRenderSurface) {
    throw StateError(
      'Expected MfVideoRenderSurface, got ${surface.runtimeType}.',
    );
  }
  return MfVideoSurfaceWidget(surface: surface);
}
