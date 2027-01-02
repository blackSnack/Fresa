import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:media_kit_video/media_kit_video_controls/media_kit_video_controls.dart'
    as media_kit_video_controls;

typedef _FullscreenToggleCallback = Future<void> Function();
typedef _FullscreenExitCallback = Future<void> Function();
typedef _FullscreenReadCallback = bool Function();

/// Concrete `media_kit_video` implementation of the opaque [VideoRenderSurface]
/// handle. Only `adapter_media` and the composition root inspect [videoController].
final class MediaKitVideoRenderSurface implements VideoRenderSurface {
  MediaKitVideoRenderSurface({
    required this.videoController,
    String? surfaceId,
    VoidCallback? onLifecycleResumed,
  })  : surfaceId = surfaceId ?? 'media_kit_surface_${++_nextId}',
        _onLifecycleResumed = onLifecycleResumed;

  static int _nextId = 0;

  final VideoController videoController;
  final VoidCallback? _onLifecycleResumed;

  @override
  final String surfaceId;

  final ValueNotifier<int> _fullscreenOverlayRevision = ValueNotifier<int>(0);
  FullscreenSurfaceOverlayBuilder? _fullscreenOverlayBuilder;
  BuildContext? _activeFullscreenContext;
  bool _overlayBumpScheduled = false;
  bool _exitingFullscreen = false;
  bool _disposed = false;

  Object? _mountToken;
  _FullscreenToggleCallback? _onToggleFullscreen;
  _FullscreenExitCallback? _onExitFullscreen;
  _FullscreenReadCallback? _readIsFullscreen;

  @override
  bool get supportsFullscreen => true;

  bool get _hasMountedFullscreenRoute {
    final ctx = _activeFullscreenContext;
    return ctx != null &&
        ctx.mounted &&
        FullscreenInheritedWidget.maybeOf(ctx) != null;
  }

  @override
  bool get isFullscreen =>
      _hasMountedFullscreenRoute || (_readIsFullscreen?.call() ?? false);

  void _notifyFullscreenOverlayUpdated() {
    if (_disposed) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_overlayBumpScheduled) return;
      _overlayBumpScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _overlayBumpScheduled = false;
        if (!_disposed) {
          _fullscreenOverlayRevision.value++;
        }
      });
    } else {
      _fullscreenOverlayRevision.value++;
    }
  }

  void _updateFullscreenOverlayBuilder(
    FullscreenSurfaceOverlayBuilder builder,
  ) {
    _fullscreenOverlayBuilder = builder;
    _notifyFullscreenOverlayUpdated();
  }

  void _attachFullscreenContext(BuildContext context) {
    _activeFullscreenContext = context;
  }

  void _detachFullscreenContext(BuildContext context) {
    if (identical(_activeFullscreenContext, context)) {
      _activeFullscreenContext = null;
    }
  }

  void _attachMount({
    required Object token,
    required _FullscreenToggleCallback onToggleFullscreen,
    required _FullscreenExitCallback onExitFullscreen,
    required _FullscreenReadCallback readIsFullscreen,
    required FullscreenSurfaceOverlayBuilder fullscreenOverlayBuilder,
  }) {
    _mountToken = token;
    _onToggleFullscreen = onToggleFullscreen;
    _onExitFullscreen = onExitFullscreen;
    _readIsFullscreen = readIsFullscreen;
    _updateFullscreenOverlayBuilder(fullscreenOverlayBuilder);
  }

  void _detachMount(Object token) {
    if (!identical(_mountToken, token)) return;
    _mountToken = null;
    _onToggleFullscreen = null;
    _onExitFullscreen = null;
    _readIsFullscreen = null;
    _fullscreenOverlayBuilder = null;
    _notifyFullscreenOverlayUpdated();
    // If the player surface is truly closed without a replacement mount, close
    // any orphaned fullscreen route still stacked on rootNavigator.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || _mountToken != null) return;
      if (_hasMountedFullscreenRoute) {
        unawaited(exitFullscreen());
      }
    });
  }

  Future<void> _exitActiveFullscreenRoute() async {
    if (_exitingFullscreen) return;
    _exitingFullscreen = true;
    try {
      final fsCtx = _activeFullscreenContext;
      if (fsCtx != null &&
          fsCtx.mounted &&
          FullscreenInheritedWidget.maybeOf(fsCtx) != null) {
        await media_kit_video_controls.exitFullscreen(fsCtx);
        return;
      }
      final cb = _onExitFullscreen;
      if (cb != null) {
        await cb();
      }
    } finally {
      _exitingFullscreen = false;
    }
  }

  @override
  Future<Result<void, EchoError>> toggleFullscreen() async {
    if (isFullscreen) {
      return exitFullscreen();
    }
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
    if (!_hasMountedFullscreenRoute && _onExitFullscreen == null) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Video surface is not mounted',
        ),
      );
    }
    try {
      await _exitActiveFullscreenRoute();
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

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _fullscreenOverlayBuilder = null;
    _activeFullscreenContext = null;
    _fullscreenOverlayRevision.dispose();
  }
}

/// Callback invoked by [MediaKitVideoSurfaceWidget] when entering fullscreen.
typedef FullscreenSurfaceOverlayBuilder = Widget Function(
  BuildContext context,
  VoidCallback onExitFullscreen,
);

class _FullscreenOverlayHost extends StatefulWidget {
  const _FullscreenOverlayHost({
    required this.surface,
  });

  final MediaKitVideoRenderSurface surface;

  @override
  State<_FullscreenOverlayHost> createState() => _FullscreenOverlayHostState();
}

class _FullscreenOverlayHostState extends State<_FullscreenOverlayHost> {
  @override
  void initState() {
    super.initState();
    widget.surface._attachFullscreenContext(context);
  }

  @override
  void didUpdateWidget(covariant _FullscreenOverlayHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.surface, widget.surface)) {
      oldWidget.surface._detachFullscreenContext(context);
      widget.surface._attachFullscreenContext(context);
    }
  }

  @override
  void dispose() {
    widget.surface._detachFullscreenContext(context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: widget.surface._fullscreenOverlayRevision,
      builder: (overlayContext, _, __) {
        final liveBuilder = widget.surface._fullscreenOverlayBuilder;
        if (liveBuilder == null) {
          return const SizedBox.shrink();
        }
        return KeyedSubtree(
          key: ValueKey<String>(
            'fullscreen_controls_${widget.surface.surfaceId}',
          ),
          child: liveBuilder(
            overlayContext,
            () => unawaited(widget.surface.exitFullscreen()),
          ),
        );
      },
    );
  }
}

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
    extends State<MediaKitVideoSurfaceWidget> with WidgetsBindingObserver {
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
      fullscreenOverlayBuilder: widget.fullscreenOverlayBuilder,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attach();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.surface._onLifecycleResumed?.call();
    }
  }

  @override
  void didUpdateWidget(covariant MediaKitVideoSurfaceWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.surface, widget.surface)) {
      oldWidget.surface._detachMount(_mountToken);
      _attach();
    } else {
      widget.surface._updateFullscreenOverlayBuilder(
        widget.fullscreenOverlayBuilder,
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
        return _FullscreenOverlayHost(surface: widget.surface);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // Delegate background pause/resume policy strictly to Echo's authoritative
    // AudioFocusCoordinator & EchoShell lifecycle handler rather than letting
    // media_kit_video silently pause on background behind the session's back (#353).
    return Video(
      key: _videoKey,
      controller: widget.surface.videoController,
      controls: _buildControls,
      pauseUponEnteringBackgroundMode: false,
      resumeUponEnteringForegroundMode: false,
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
