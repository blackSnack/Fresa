import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit_video/media_kit_video.dart';

typedef _FullscreenToggleCallback = Future<void> Function();
typedef _FullscreenExitCallback = Future<void> Function();
typedef _FullscreenReadCallback = bool Function();

/// Concrete `media_kit_video` implementation of the opaque [VideoRenderSurface]
/// handle. Only `adapter_media` and the composition root inspect [videoController].
final class MediaKitVideoRenderSurface implements VideoRenderSurface {
  MediaKitVideoRenderSurface({
    required this.videoController,
    String? surfaceId,
  }) : surfaceId = surfaceId ?? 'media_kit_surface_${++_nextId}';

  static int _nextId = 0;

  final VideoController videoController;

  @override
  final String surfaceId;

  Object? _mountToken;
  _FullscreenToggleCallback? _onToggleFullscreen;
  _FullscreenExitCallback? _onExitFullscreen;
  _FullscreenReadCallback? _readIsFullscreen;

  @override
  bool get supportsFullscreen => true;

  @override
  bool get isFullscreen => _readIsFullscreen?.call() ?? false;

  void _attachMount({
    required Object token,
    required _FullscreenToggleCallback onToggleFullscreen,
    required _FullscreenExitCallback onExitFullscreen,
    required _FullscreenReadCallback readIsFullscreen,
  }) {
    _mountToken = token;
    _onToggleFullscreen = onToggleFullscreen;
    _onExitFullscreen = onExitFullscreen;
    _readIsFullscreen = readIsFullscreen;
  }

  void _detachMount(Object token) {
    if (!identical(_mountToken, token)) return;
    _mountToken = null;
    _onToggleFullscreen = null;
    _onExitFullscreen = null;
    _readIsFullscreen = null;
  }

  @override
  Future<Result<void, EchoError>> toggleFullscreen() async {
    final cb = _onToggleFullscreen;
    if (cb == null) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Video surface is not mounted',
        ),
      );
    }
    try {
      await cb();
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Failed to toggle fullscreen',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> exitFullscreen() async {
    final cb = _onExitFullscreen;
    if (cb == null) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Video surface is not mounted',
        ),
      );
    }
    try {
      await cb();
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Failed to exit fullscreen',
          cause: e,
        ),
      );
    }
  }
}

/// Callback invoked by [MediaKitVideoSurfaceWidget] when entering fullscreen.
typedef FullscreenSurfaceOverlayBuilder = Widget Function(
  BuildContext context,
  VoidCallback onExitFullscreen,
);

/// Flutter widget binding a [MediaKitVideoRenderSurface] to `media_kit_video`'s
/// [Video] widget while keeping `feature_player` completely free of `media_kit`.
class MediaKitVideoSurfaceWidget extends StatefulWidget {
  const MediaKitVideoSurfaceWidget({
    super.key,
    required this.surface,
    required this.fullscreenOverlayBuilder,
  });

  final MediaKitVideoRenderSurface surface;
  final FullscreenSurfaceOverlayBuilder fullscreenOverlayBuilder;

  @override
  State<MediaKitVideoSurfaceWidget> createState() =>
      _MediaKitVideoSurfaceWidgetState();
}

class _MediaKitVideoSurfaceWidgetState
    extends State<MediaKitVideoSurfaceWidget> {
  final GlobalKey _videoKey = GlobalKey();
  final Object _mountToken = Object();

  bool _exitingFullscreen = false;

  Future<void> _exitFullscreenSafely(VideoState? state) async {
    if (state == null || _exitingFullscreen) return;
    _exitingFullscreen = true;
    try {
      await state.exitFullscreen();
    } finally {
      _exitingFullscreen = false;
    }
  }

  void _attach() {
    widget.surface._attachMount(
      token: _mountToken,
      onToggleFullscreen: () async {
        final state = _videoKey.currentState;
        if (state is VideoState) {
          await state.toggleFullscreen();
        }
      },
      onExitFullscreen: () async {
        final state = _videoKey.currentState;
        if (state is VideoState) {
          await _exitFullscreenSafely(state);
        }
      },
      readIsFullscreen: () {
        final state = _videoKey.currentState;
        return state is VideoState && state.isFullscreen();
      },
    );
  }

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(covariant MediaKitVideoSurfaceWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.surface, widget.surface)) {
      oldWidget.surface._detachMount(_mountToken);
      _attach();
    }
  }

  @override
  void dispose() {
    widget.surface._detachMount(_mountToken);
    super.dispose();
  }

  Widget _buildControls(VideoState state) {
    // Scope overlay mounting strictly to the route wrapped in
    // FullscreenInheritedWidget so rebuilding the inline Video after pop can
    // never leave a second FullscreenPlayerOverlay stacked on top (#135).
    return Builder(
      builder: (controlsContext) {
        if (FullscreenInheritedWidget.maybeOf(controlsContext) == null) {
          return const SizedBox.shrink();
        }
        return KeyedSubtree(
          key: ValueKey<String>(
            'fullscreen_controls_${widget.surface.surfaceId}',
          ),
          child: widget.fullscreenOverlayBuilder(
            controlsContext,
            () => unawaited(_exitFullscreenSafely(state)),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Video(
      key: _videoKey,
      controller: widget.surface.videoController,
      controls: _buildControls,
      subtitleViewConfiguration: const SubtitleViewConfiguration(
        visible: false,
      ),
    );
  }
}

/// Composition-root builder mounting a [MediaKitVideoRenderSurface] as a widget.
Widget buildMediaKitVideoSurface(
  BuildContext context,
  VideoRenderSurface surface,
  FullscreenSurfaceOverlayBuilder fullscreenOverlayBuilder,
) {
  if (surface is! MediaKitVideoRenderSurface) {
    throw StateError(
      'Expected MediaKitVideoRenderSurface, got ${surface.runtimeType}.',
    );
  }
  return MediaKitVideoSurfaceWidget(
    surface: surface,
    fullscreenOverlayBuilder: fullscreenOverlayBuilder,
  );
}
