import 'dart:async';
import 'dart:math' as math;

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/blind_gloss_view_model.dart';
import '../application/fullscreen_gesture_state_machine.dart';
import '../application/player_models.dart';
import '../application/player_providers.dart';
import '../application/player_subtitle_facades.dart';
import '../application/player_subtitle_ops.dart';
import '../application/swipe_seek_calculator.dart';
import 'anchored_word_popover.dart';
import 'blind_gloss_hint.dart';
import 'echo_audio_wave_widgets.dart';
import 'fullscreen_gesture_huds.dart';
import 'player_episode_selector.dart';
import 'sentence_study_sheet.dart';
import 'skip_intro_outro_dialog.dart';
import 'track_manager_shell.dart';

/// Mutually exclusive L4 overlay panels inside the fullscreen player.
enum FullscreenOverlayPanel {
  none,
  speed,
  subtitleSettings,
  shortcuts,
  episodes,
}

/// Per-form-factor fullscreen geometry spec (#133).
///
/// Decouples iPhone landscape / portrait, iPadOS, and desktop (Windows/macOS)
/// so compacting mobile controls or dropping the idle mic when controls hide
/// never shifts Windows or macOS fullscreen layout.
@immutable
class _FullscreenLayoutSpec {
  const _FullscreenLayoutSpec({
    required this.barPadTop,
    required this.barPadBottom,
    required this.barPadH,
    required this.scrubberHeight,
    required this.scrubberToRowGap,
    required this.buttonRowHeight,
    required this.useFullSafeBottom,
    required this.compactSafeBottom,
    required this.subtitleGapVisible,
    required this.subtitleHiddenBottom,
    required this.subtitlePadH,
    required this.subtitlePadV,
    required this.subtitleFontSize,
    required this.translationGap,
    required this.cefrBaseHeight,
    required this.micSize,
    required this.micIconSize,
    required this.micGapVisible,
    required this.micDropsOnHide,
    required this.micHiddenBottom,
    required this.micRightExtra,
  });

  final double barPadTop;
  final double barPadBottom;
  final double barPadH;
  final double scrubberHeight;
  final double scrubberToRowGap;
  final double buttonRowHeight;
  final bool useFullSafeBottom;
  final double compactSafeBottom;
  final double subtitleGapVisible;
  final double subtitleHiddenBottom;
  final double subtitlePadH;
  final double subtitlePadV;
  final double subtitleFontSize;
  final double translationGap;
  final double cefrBaseHeight;
  final double micSize;
  final double micIconSize;
  final double micGapVisible;
  final bool micDropsOnHide;
  final double micHiddenBottom;
  final double micRightExtra;

  double get contentHeight =>
      barPadTop + scrubberHeight + scrubberToRowGap + buttonRowHeight + barPadBottom;

  double effectiveSafeBottom(EdgeInsets safePadding) => useFullSafeBottom
      ? safePadding.bottom
      : (safePadding.bottom > 0 ? math.min(safePadding.bottom, compactSafeBottom) : 0.0);

  double fallbackBarHeight(EdgeInsets safePadding) =>
      contentHeight + effectiveSafeBottom(safePadding);

  static const _FullscreenLayoutSpec phoneLandscape = _FullscreenLayoutSpec(
    barPadTop: 4.0,
    barPadBottom: 2.0,
    barPadH: 14.0,
    scrubberHeight: 24.0,
    scrubberToRowGap: 2.0,
    buttonRowHeight: 28.0,
    useFullSafeBottom: false,
    compactSafeBottom: 10.0,
    subtitleGapVisible: 6.0,
    subtitleHiddenBottom: 10.0,
    subtitlePadH: 12.0,
    subtitlePadV: 6.0,
    subtitleFontSize: 16.0,
    translationGap: 3.0,
    cefrBaseHeight: 9.5,
    micSize: 36.0,
    micIconSize: 16.0,
    micGapVisible: 6.0,
    micDropsOnHide: true,
    micHiddenBottom: 10.0,
    micRightExtra: 12.0,
  );

  static const _FullscreenLayoutSpec phonePortrait = _FullscreenLayoutSpec(
    barPadTop: 4.0,
    barPadBottom: 4.0,
    barPadH: 14.0,
    scrubberHeight: 26.0,
    scrubberToRowGap: 4.0,
    buttonRowHeight: 32.0,
    useFullSafeBottom: false,
    compactSafeBottom: 22.0,
    subtitleGapVisible: 8.0,
    subtitleHiddenBottom: 24.0,
    subtitlePadH: 14.0,
    subtitlePadV: 7.0,
    subtitleFontSize: 16.5,
    translationGap: 3.0,
    cefrBaseHeight: 10.0,
    micSize: 38.0,
    micIconSize: 17.0,
    micGapVisible: 8.0,
    micDropsOnHide: true,
    micHiddenBottom: 24.0,
    micRightExtra: 14.0,
  );

  static const _FullscreenLayoutSpec tablet = _FullscreenLayoutSpec(
    barPadTop: 6.0,
    barPadBottom: 4.0,
    barPadH: 20.0,
    scrubberHeight: 28.0,
    scrubberToRowGap: 4.0,
    buttonRowHeight: 32.0,
    useFullSafeBottom: false,
    compactSafeBottom: 16.0,
    subtitleGapVisible: 10.0,
    subtitleHiddenBottom: 18.0,
    subtitlePadH: 18.0,
    subtitlePadV: 8.0,
    subtitleFontSize: 20.0,
    translationGap: 4.0,
    cefrBaseHeight: 10.5,
    micSize: 42.0,
    micIconSize: 18.0,
    micGapVisible: 10.0,
    micDropsOnHide: true,
    micHiddenBottom: 18.0,
    micRightExtra: 16.0,
  );

  // Preserves exact Windows & macOS fullscreen layout (zero regression).
  static const _FullscreenLayoutSpec desktop = _FullscreenLayoutSpec(
    barPadTop: 8.0,
    barPadBottom: 6.0,
    barPadH: 16.0,
    scrubberHeight: 28.0,
    scrubberToRowGap: 6.0,
    buttonRowHeight: 32.0,
    useFullSafeBottom: true,
    compactSafeBottom: 0.0,
    subtitleGapVisible: 12.0,
    subtitleHiddenBottom: 20.0,
    subtitlePadH: 18.0,
    subtitlePadV: 10.0,
    subtitleFontSize: 21.0,
    translationGap: 5.0,
    cefrBaseHeight: 11.0,
    micSize: 44.0,
    micIconSize: 19.0,
    micGapVisible: 8.0,
    micDropsOnHide: false,
    micHiddenBottom: 8.0,
    micRightExtra: 16.0,
  );

  static _FullscreenLayoutSpec resolve(DeviceClass deviceClass) {
    if (deviceClass.formFactor == DeviceFormFactor.desktop) return desktop;
    if (deviceClass.formFactor == DeviceFormFactor.tablet) return tablet;
    return deviceClass.orientation == ScreenOrientation.portrait
        ? phonePortrait
        : phoneLandscape;
  }
}

/// Fullscreen v4 immersive overlay implementing:
/// - Pure empty-subtitle fullscreen (zero hint/buttons/mic/hidden-pill).
/// - Subtitle-backdrop-anchored circular mic button whose idle opacity tracks
///   `backdropOpacity` (transparent in `shadow` mode), recording timer pill
///   positioned above, and auto-compare pulse (zero bulky bottom bar/dual wave).
/// - Interactive CEFR-highlighted subtitles (3 modes + independent hide + long-press
///   `0.7x` temp slow rate) + word lookup popover (silent tap, zero toast).
/// - Mutually exclusive L4 panels (speed `0.5x–2.0x` + `0.05x` slider, dual-tab
///   subtitle settings drawer `外观与显示` + `轨道与同步`, shortcuts cheat-sheet).
/// - Unified `Esc` peel stack: L3 word → L4 panel → recording confirm → exit.
class FullscreenPlayerOverlay extends ConsumerStatefulWidget {
  const FullscreenPlayerOverlay({
    super.key,
    required this.request,
    required this.desktop,
    required this.onExitFullscreen,
    this.onTrackUpdated,
    this.onSelectEpisode,
    this.enableHardwareKeyboard = true,
  });

  final PlayerLaunchRequest request;
  final bool desktop;
  final VoidCallback onExitFullscreen;
  final ValueChanged<AlignedSubtitleTrack>? onTrackUpdated;
  final ValueChanged<String>? onSelectEpisode;
  final bool enableHardwareKeyboard;

  @override
  ConsumerState<FullscreenPlayerOverlay> createState() =>
      _FullscreenPlayerOverlayState();
}

class _FullscreenPlayerOverlayState
    extends ConsumerState<FullscreenPlayerOverlay>
    with WidgetsBindingObserver {
  final FocusNode _focusNode = FocusNode(debugLabel: 'fullscreen_overlay');
  final GlobalKey _bottomControlsKey = GlobalKey(
    debugLabel: 'fullscreen_bottom_controls',
  );
  final GlobalKey _overlayStackKey = GlobalKey(
    debugLabel: 'fullscreen_overlay_stack',
  );
  final GlobalKey _activeWordKey = GlobalKey(
    debugLabel: 'fullscreen_active_word',
  );
  final GlobalKey _subtitleBoxKey = GlobalKey(
    debugLabel: 'fullscreen_subtitle_box_anchor',
  );
  Rect? _wordAnchorRect;
  int? _activeTokenIndex;
  int? _activeTokenCueIndex;
  double? _measuredBottomControlsHeight;
  _FullscreenLayoutSpec? _measuredSpec;
  Timer? _hideTimer;
  Timer? _recordTickTimer;
  Timer? _exitResetTimer;
  DateTime? _recordStartAt;
  bool _controlsVisible = true;
  bool _micHovered = false;
  bool _showRecordingExitConfirm = false;
  bool _exiting = false;
  String? _dismissedErrorMessage;
  FullscreenOverlayPanel _activePanel = FullscreenOverlayPanel.none;
  int _subtitleSettingsTab = 0;
  bool _isTempSlowActive = false;
  int _snapshotLoadGeneration = 0;

  final FullscreenGestureStateMachine _gestureMachine =
      FullscreenGestureStateMachine();
  Timer? _longPressTimer;
  int? _activeTouchPointerId;
  bool _suppressBackdropTap = false;

  static const List<double> _speedPresets = <double>[
    0.5,
    0.75,
    1.0,
    1.25,
    1.5,
    2.0,
    3.0,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.enableHardwareKeyboard) {
      HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusNode.requestFocus();
      _restartHideTimer();
    });
  }

  @override
  void didUpdateWidget(covariant FullscreenPlayerOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.request != widget.request) {
      _dismissedErrorMessage = null;
      // Invalidate any in-flight subtitle snapshot reload started against the
      // previous request/controller (including same-media SMB proxy rebinds
      // where the old autoDispose controller is disposed while fullscreen
      // stays mounted).
      _snapshotLoadGeneration++;
      if (oldWidget.request.mediaId != widget.request.mediaId ||
          oldWidget.request.sourceUri != widget.request.sourceUri) {
        _cancelActiveTouchGesture();
      }
      if (oldWidget.request.mediaId != widget.request.mediaId) {
        _activePanel = FullscreenOverlayPanel.none;
        _showRecordingExitConfirm = false;
        _activeTokenIndex = null;
        _activeTokenCueIndex = null;
        _wordAnchorRect = null;
        _isTempSlowActive = false;
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _cancelActiveTouchGesture();
    }
  }

  IntensivePlayerController? _liveControllerForMedia(String mediaId) {
    if (!mounted || widget.request.mediaId != mediaId) return null;
    final liveController = ref.read(
      intensivePlayerControllerProvider(widget.request).notifier,
    );
    return liveController.mounted ? liveController : null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.enableHardwareKeyboard) {
      HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    }
    _longPressTimer?.cancel();
    _hideTimer?.cancel();
    _recordTickTimer?.cancel();
    _exitResetTimer?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  void _cancelActiveTouchGesture() {
    _longPressTimer?.cancel();
    _longPressTimer = null;
    _activeTouchPointerId = null;
    final effects = _gestureMachine.cancelActiveGesture();
    if (effects.isNotEmpty && mounted) {
      final controller =
          ref.read(intensivePlayerControllerProvider(widget.request).notifier);
      _applyGestureEffects(effects, controller);
    }
    if (mounted) {
      setState(() {});
    }
  }

  void _applyGestureEffects(
    List<FullscreenGestureEffect> effects,
    IntensivePlayerController controller,
  ) {
    final mediaControls = ref.read(playerDeviceMediaControlFacadeProvider);
    for (final effect in effects) {
      switch (effect) {
        case ScheduleLongPressTimer(:final generation, :final durationMs):
          _longPressTimer?.cancel();
          _longPressTimer = Timer(Duration(milliseconds: durationMs), () {
            if (!mounted) return;
            final fired = _gestureMachine.onLongPressTimerFired(generation);
            if (fired.isEmpty) return;
            _suppressBackdropTap = true;
            _hideTimer?.cancel();
            _applyGestureEffects(fired, controller);
            setState(() {});
          });
        case CancelLongPressTimer():
          _longPressTimer?.cancel();
          _longPressTimer = null;
        case TriggerHapticTick():
          HapticFeedback.selectionClick();
        case CommitSeek(:final targetPositionMs):
          unawaited(
            controller.seekToPosition(Duration(milliseconds: targetPositionMs)),
          );
        case SeekCancelled():
          break;
        case ApplyVolume(:final level):
          unawaited(mediaControls.setVolume(level));
        case ApplyBrightness(:final level):
          unawaited(mediaControls.setBrightness(level));
        case ApplyPlaybackRate(:final rate, :final persistent):
          unawaited(controller.setSpeed(rate));
          if (persistent && _controlsVisible) {
            _controlsVisible = false;
          }
        case NotifyEdgeGuardHit():
          break;
      }
    }
  }

  void _handleBackdropPointerDown({
    required PointerDownEvent event,
    required PlayerUiState uiState,
    required IntensivePlayerController controller,
    required Size stageSize,
    required EdgeInsets safePadding,
    required double bottomControlsHeight,
  }) {
    if (event.kind != PointerDeviceKind.touch) return;
    if (_activeTouchPointerId != null) return;
    final mediaControls = ref.read(playerDeviceMediaControlFacadeProvider);
    final bottomReserved = _controlsVisible
        ? bottomControlsHeight
        : math.max(24.0, safePadding.bottom + 12.0);
    final effects = _gestureMachine.onPointerDown(
      x: event.localPosition.dx,
      y: event.localPosition.dy,
      context: FullscreenGestureContext(
        stageWidth: stageSize.width,
        stageHeight: stageSize.height,
        safeLeft: safePadding.left,
        safeRight: safePadding.right,
        safeTop: safePadding.top,
        bottomReservedHeight: bottomReserved,
        currentPositionMs: uiState.playback.position.inMilliseconds,
        durationMs: uiState.playback.duration.inMilliseconds,
        currentRate: uiState.playback.rate,
        isTouchPointer: true,
        isRecording: uiState.shadowingState.isRecording,
        hasL3Popover: uiState.popoverWord != null,
        hasL4Panel: _activePanel != FullscreenOverlayPanel.none,
        supportsVolumeControl: mediaControls.supportsVolumeControl,
        supportsBrightnessControl: mediaControls.supportsBrightnessControl,
        initialVolume: _gestureMachine.state.volumeLevel,
        initialBrightness: _gestureMachine.state.brightnessLevel,
      ),
    );
    if (_gestureMachine.state.mode == FullscreenGestureMode.pending) {
      _activeTouchPointerId = event.pointer;
      _suppressBackdropTap = false;
      final downGen = _gestureMachine.generation;
      if (mediaControls.supportsVolumeControl) {
        unawaited(
          mediaControls.getVolume().then((res) {
            if (!mounted || _gestureMachine.generation != downGen) return;
            final val = res.valueOrNull;
            if (val != null) {
              _gestureMachine.updateBaselineMediaLevels(volume: val);
            }
          }),
        );
      }
      if (mediaControls.supportsBrightnessControl) {
        unawaited(
          mediaControls.getBrightness().then((res) {
            if (!mounted || _gestureMachine.generation != downGen) return;
            final val = res.valueOrNull;
            if (val != null) {
              _gestureMachine.updateBaselineMediaLevels(brightness: val);
            }
          }),
        );
      }
    }
    if (effects.isNotEmpty) {
      _applyGestureEffects(effects, controller);
    }
  }

  void _handleBackdropPointerMove({
    required PointerMoveEvent event,
    required IntensivePlayerController controller,
  }) {
    if (_activeTouchPointerId != event.pointer) return;
    final prevState = _gestureMachine.state;
    final effects = _gestureMachine.onPointerMove(
      x: event.localPosition.dx,
      y: event.localPosition.dy,
    );
    if (_gestureMachine.state.isDraggingOverlay) {
      _suppressBackdropTap = true;
      _hideTimer?.cancel();
    }
    if (effects.isNotEmpty) {
      _applyGestureEffects(effects, controller);
    }
    if (!identical(prevState, _gestureMachine.state)) {
      setState(() {});
    }
  }

  void _handleBackdropPointerUp({
    required PointerUpEvent event,
    required IntensivePlayerController controller,
  }) {
    if (_activeTouchPointerId != event.pointer) return;
    _activeTouchPointerId = null;
    final wasDragging = _gestureMachine.state.isDraggingOverlay;
    final effects = _gestureMachine.onPointerUp();
    if (wasDragging) {
      _suppressBackdropTap = true;
      scheduleMicrotask(() {
        _suppressBackdropTap = false;
      });
    }
    if (effects.isNotEmpty) {
      _applyGestureEffects(effects, controller);
    }
    setState(() {});
    if (wasDragging && _controlsVisible) {
      _restartHideTimer();
    }
  }

  void _handleBackdropPointerCancel({
    required PointerCancelEvent event,
    required IntensivePlayerController controller,
  }) {
    if (_activeTouchPointerId != event.pointer) return;
    _activeTouchPointerId = null;
    final effects = _gestureMachine.cancelActiveGesture();
    _suppressBackdropTap = false;
    if (effects.isNotEmpty) {
      _applyGestureEffects(effects, controller);
    }
    setState(() {});
  }

  bool get _hasFrozenOverlay {
    final uiState = ref.read(intensivePlayerControllerProvider(widget.request));
    return _activePanel != FullscreenOverlayPanel.none ||
        uiState.popoverWord != null ||
        uiState.shadowingState.isRecording ||
        _showRecordingExitConfirm;
  }

  void _syncBottomControlsHeight() {
    final box = _bottomControlsKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final measured = box.size.height;
    if (measured <= 0) return;
    final prev = _measuredBottomControlsHeight;
    if (prev == null || (measured - prev).abs() > 0.5) {
      setState(() => _measuredBottomControlsHeight = measured);
    }
  }

  Rect? _rectInOverlayStack(RenderBox box) {
    if (!box.hasSize) return null;
    final stackObj = _overlayStackKey.currentContext?.findRenderObject();
    final ancestor =
        stackObj is RenderBox && stackObj.hasSize ? stackObj : null;
    return box.localToGlobal(Offset.zero, ancestor: ancestor) & box.size;
  }

  void _syncWordAnchorRect() {
    if (!mounted) return;
    final tokenObj = _activeWordKey.currentContext?.findRenderObject();
    Rect? next;
    if (tokenObj is RenderBox && tokenObj.hasSize) {
      next = _rectInOverlayStack(tokenObj);
    } else {
      final subObj = _subtitleBoxKey.currentContext?.findRenderObject();
      if (subObj is RenderBox && subObj.hasSize) {
        next = _rectInOverlayStack(subObj);
      }
    }
    if (next == null) return;
    final prev = _wordAnchorRect;
    if (prev == null ||
        (prev.left - next.left).abs() > 0.5 ||
        (prev.top - next.top).abs() > 0.5 ||
        (prev.width - next.width).abs() > 0.5 ||
        (prev.height - next.height).abs() > 0.5) {
      setState(() => _wordAnchorRect = next);
    }
  }

  void _restartHideTimer() {
    _hideTimer?.cancel();
    if (_hasFrozenOverlay) return;
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted || _hasFrozenOverlay) return;
      setState(() => _controlsVisible = false);
    });
  }

  void _revealControls() {
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _restartHideTimer();
  }

  void _freezeVisibility() {
    _hideTimer?.cancel();
  }

  void _togglePanel(FullscreenOverlayPanel panel) {
    final uiState = ref.read(intensivePlayerControllerProvider(widget.request));
    if (panel == FullscreenOverlayPanel.episodes &&
        uiState.shadowingState.isRecording) {
      return;
    }
    final controller =
        ref.read(intensivePlayerControllerProvider(widget.request).notifier);
    _cancelActiveTouchGesture();
    setState(() {
      if (_activePanel == panel) {
        _activePanel = FullscreenOverlayPanel.none;
      } else {
        _activePanel = panel;
        _controlsVisible = true;
        _showRecordingExitConfirm = false;
        controller.clearWordPopover();
      }
    });
    if (_activePanel == FullscreenOverlayPanel.none) {
      _restartHideTimer();
    } else {
      _hideTimer?.cancel();
    }
  }

  void _closeAllPanels() {
    if (_activePanel == FullscreenOverlayPanel.none) return;
    setState(() => _activePanel = FullscreenOverlayPanel.none);
    _restartHideTimer();
  }

  void _requestExit() {
    _cancelActiveTouchGesture();
    _hideTimer?.cancel();
    if (_activePanel != FullscreenOverlayPanel.none ||
        _showRecordingExitConfirm) {
      setState(() {
        _activePanel = FullscreenOverlayPanel.none;
        _showRecordingExitConfirm = false;
      });
    }
    if (_exiting) return;
    _exiting = true;
    _exitResetTimer?.cancel();
    _exitResetTimer = Timer(const Duration(milliseconds: 500), () {
      if (mounted) _exiting = false;
    });
    widget.onExitFullscreen();
  }

  void _handleEscapePeel() {
    final controller =
        ref.read(intensivePlayerControllerProvider(widget.request).notifier);
    final uiState = ref.read(intensivePlayerControllerProvider(widget.request));

    if (_showRecordingExitConfirm) {
      setState(() => _showRecordingExitConfirm = false);
      return;
    }
    if (uiState.popoverWord != null) {
      controller.clearWordPopover();
      _restartHideTimer();
      return;
    }
    if (_activePanel != FullscreenOverlayPanel.none) {
      _closeAllPanels();
      return;
    }
    if (uiState.shadowingState.isRecording) {
      setState(() {
        _showRecordingExitConfirm = true;
        _controlsVisible = true;
      });
      _hideTimer?.cancel();
      return;
    }
    _requestExit();
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (!mounted || _exiting) return false;
    return _processKeyEvent(event) == KeyEventResult.handled;
  }

  KeyEventResult _processKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape) {
      _handleEscapePeel();
      return KeyEventResult.handled;
    }

    // Do not hijack typing while a text input owns focus or an L4 panel is open.
    final primaryFocus = FocusManager.instance.primaryFocus;
    if (primaryFocus?.context?.widget is EditableText) {
      return KeyEventResult.ignored;
    }
    if (_activePanel != FullscreenOverlayPanel.none) {
      return KeyEventResult.ignored;
    }

    final controller =
        ref.read(intensivePlayerControllerProvider(widget.request).notifier);
    final uiState = ref.read(intensivePlayerControllerProvider(widget.request));
    final hasCues = uiState.launchRequest.cues.isNotEmpty;

    if (key == LogicalKeyboardKey.space) {
      if (!uiState.shadowingState.isRecording) {
        unawaited(controller.togglePlayPause());
        _revealControls();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (hasCues) unawaited(controller.stepCue(-1));
      _revealControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (hasCues) unawaited(controller.stepCue(1));
      _revealControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyR) {
      unawaited(controller.toggleSingleCueLoop());
      _revealControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyM && hasCues) {
      controller.cycleDisplayMode();
      _revealControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyH && hasCues) {
      controller.toggleSubtitleHidden();
      _revealControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyV && hasCues) {
      unawaited(controller.toggleShadowRecording());
      _revealControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.bracketLeft) {
      final nextRate = (uiState.playback.rate - 0.1).clamp(0.5, 3.0);
      _gestureMachine.syncExternalRate(nextRate);
      unawaited(controller.setSpeed(nextRate));
      _revealControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.bracketRight) {
      final nextRate = (uiState.playback.rate + 0.1).clamp(0.5, 3.0);
      _gestureMachine.syncExternalRate(nextRate);
      unawaited(controller.setSpeed(nextRate));
      _revealControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyS) {
      _togglePanel(FullscreenOverlayPanel.subtitleSettings);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyB && hasCues) {
      controller.toggleCurrentCueBookmark();
      _revealControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyI && hasCues) {
      unawaited(_openSentenceStudySheet(uiState));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _syncRecordTimer(bool isRecording) {
    if (isRecording && _recordTickTimer == null) {
      _recordStartAt = DateTime.now();
      _recordTickTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (!mounted) return;
        setState(() {});
      });
      _hideTimer?.cancel();
    } else if (!isRecording && _recordTickTimer != null) {
      _recordTickTimer?.cancel();
      _recordTickTimer = null;
      _recordStartAt = null;
      _showRecordingExitConfirm = false;
      _restartHideTimer();
    }
  }

  String _elapsedRecordingLabel() {
    final start = _recordStartAt;
    if (start == null) return '0.0s';
    final tenths =
        (DateTime.now().difference(start).inMilliseconds / 100).floor();
    return '${(tenths / 10).toStringAsFixed(1)}s';
  }

  Future<void> _openSentenceStudySheet(PlayerUiState uiState) async {
    final cue = uiState.activeCue;
    if (cue == null) return;
    _closeAllPanels();
    final originMediaId = uiState.launchRequest.mediaId;
    final activeRevision = ref.read(
      playerSubtitleRevisionProvider(uiState.launchRequest),
    );
    final originLibraryId = ref.read(playerActiveLibraryIdProvider);
    await showEchoModal<void>(
      context: context,
      maxWidth: 480,
      maxHeightFactor: 0.88,
      builder: (_) => SentenceStudySheet(
        cue: cue,
        mediaId: originMediaId,
        languageCode: originLibraryId.value,
        libraryId: originLibraryId,
        sourceScheme: uiState.launchRequest.sourceScheme,
        sourceUri: uiState.launchRequest.sourceUri,
        httpHeaders: uiState.launchRequest.httpHeaders,
        audioTrackConfig: ref.read(playerActiveAudioTrackConfigProvider),
        isPrimaryLanguageMismatch:
            uiState.launchRequest.isPrimaryLanguageMismatch,
        subtitleRevision: activeRevision,
        onToggleShadowRecording: () async {
          final live = _liveControllerForMedia(originMediaId);
          if (live == null) return;
          await live.toggleShadowRecording();
        },
        onPlaySelfRecording: () async {
          final live = _liveControllerForMedia(originMediaId);
          if (live == null) return;
          await live.playSelfRecordingForShadowComparison();
        },
        onResumeEcho: () async {
          final live = _liveControllerForMedia(originMediaId);
          if (live == null) return;
          await live.resumeAfterEchoPause();
        },
      ),
    );
  }

  void _beginTempSlow() {
    if (_isTempSlowActive) return;
    _isTempSlowActive = true;
    final controller =
        ref.read(intensivePlayerControllerProvider(widget.request).notifier);
    unawaited(controller.beginTempSlowSpeed());
    setState(() {});
  }

  void _endTempSlow() {
    if (!_isTempSlowActive) return;
    _isTempSlowActive = false;
    final controller =
        ref.read(intensivePlayerControllerProvider(widget.request).notifier);
    unawaited(controller.endTempSlowSpeed());
    setState(() {});
  }

  static String _formatSlotLabel({
    required String prefix,
    required String emptyLabel,
    required String? bindingId,
    required String? languageCode,
  }) {
    if (bindingId == null || bindingId.trim().isEmpty) {
      return emptyLabel;
    }
    final trimmed = languageCode?.trim() ?? '';
    final normalized = trimmed.toLowerCase();
    if (normalized.isEmpty || normalized == 'und' || normalized == 'unknown') {
      return '$prefix · 未知语种';
    }
    return '$prefix · $trimmed';
  }

  static String _topBarLanguageLabel(String? languageCode) {
    final trimmed = languageCode?.trim() ?? '';
    final normalized = trimmed.toLowerCase();
    if (normalized.isEmpty || normalized == 'und' || normalized == 'unknown') {
      return '未知语种';
    }
    return trimmed.toUpperCase();
  }

  void _showSnack(
    String message, {
    EchoToastTone tone = EchoToastTone.warning,
  }) {
    if (!mounted) return;
    showEchoToast(context, message, tone: tone);
  }

  Future<void> _applyAlignedTrack(AlignedSubtitleTrack aligned) async {
    if (!mounted || widget.request.mediaId != aligned.mediaId) return;
    final gen = ++_snapshotLoadGeneration;
    final snapshotPort = ref.read(playerSubtitleSnapshotPortProvider);
    final libraryId = ref.read(playerActiveLibraryIdProvider);
    final cefrLevel = ref.read(activeCefrLevelProvider).label;

    if (snapshotPort != null) {
      final snapRes = await snapshotPort.loadEffectiveSnapshot(
        libraryId,
        aligned.mediaId,
        cefrLevel: cefrLevel,
      );
      if (!mounted || gen != _snapshotLoadGeneration) return;
      if (snapRes.isErr) {
        _showSnack(snapRes.errorOrNull!.message, tone: EchoToastTone.error);
        return;
      }
      final liveController = _liveControllerForMedia(aligned.mediaId);
      if (liveController == null) return;
      final latestRequest = ref
          .read(intensivePlayerControllerProvider(widget.request))
          .launchRequest;
      final snap = snapRes.valueOrNull!;
      liveController.updateCues(
        PlayerLaunchRequest(
          mediaId: latestRequest.mediaId,
          title: latestRequest.title,
          sourceScheme: latestRequest.sourceScheme,
          sourceUri: latestRequest.sourceUri,
          initialPositionMs: latestRequest.initialPositionMs,
          primaryLanguageCode: snap.primaryLanguageCode,
          primaryTrackBindingId: snap.primaryBindingId,
          effectiveSubtitleDigest: computePlayerEffectiveSubtitleDigest(snap),
          primarySlotLabel: snap.primarySlotLabel,
          secondarySlotLabel: snap.secondarySlotLabel,
          secondaryOffsetMs: snap.secondaryOffsetMs,
          primaryLanguageMatchStatus: snap.primaryLanguageMatchStatus,
          httpHeaders: latestRequest.httpHeaders,
          containerId: latestRequest.containerId,
          skipIntroMs: latestRequest.skipIntroMs,
          skipOutroMs: latestRequest.skipOutroMs,
          nextEpisodeId: latestRequest.nextEpisodeId,
          autoAdvanceFromPreviousOutro:
              latestRequest.autoAdvanceFromPreviousOutro,
          seriesTitle: latestRequest.seriesTitle,
          seriesEpisodes: latestRequest.seriesEpisodes,
          cues: snap.cues
              .map(
                (c) => PlayerCueItem(
                  index: c.index,
                  startMs: c.startMs,
                  endMs: c.endMs,
                  text: c.text,
                  translation: c.translation,
                ),
              )
              .toList(growable: false),
        ),
      );
      widget.onTrackUpdated?.call(aligned);
      return;
    }

    final liveController = _liveControllerForMedia(aligned.mediaId);
    if (liveController == null) return;
    final latestRequest = ref
        .read(intensivePlayerControllerProvider(widget.request))
        .launchRequest;
    final res = segmentAndMatchAlignedTrack(
      aligned: aligned,
      libraryId: libraryId,
      cefrLevel: cefrLevel,
    );
    liveController.updateCues(
      PlayerLaunchRequest(
        mediaId: latestRequest.mediaId,
        title: latestRequest.title,
        sourceScheme: latestRequest.sourceScheme,
        sourceUri: latestRequest.sourceUri,
        initialPositionMs: latestRequest.initialPositionMs,
        primaryLanguageCode: aligned.primaryLanguageCode,
        primarySlotLabel: _formatSlotLabel(
          prefix: '主字幕',
          emptyLabel: '未绑定主字幕',
          bindingId: aligned.primaryBindingId,
          languageCode: aligned.primaryLanguageCode,
        ),
        secondarySlotLabel: _formatSlotLabel(
          prefix: '副字幕',
          emptyLabel: '未绑定副字幕',
          bindingId: aligned.secondaryBindingId,
          languageCode: aligned.secondaryLanguageCode,
        ),
        secondaryOffsetMs: aligned.secondaryOffsetMs,
        primaryLanguageMatchStatus: res.matchStatus,
        httpHeaders: latestRequest.httpHeaders,
        containerId: latestRequest.containerId,
        skipIntroMs: latestRequest.skipIntroMs,
        skipOutroMs: latestRequest.skipOutroMs,
        nextEpisodeId: latestRequest.nextEpisodeId,
        autoAdvanceFromPreviousOutro: latestRequest.autoAdvanceFromPreviousOutro,
        seriesTitle: latestRequest.seriesTitle,
        seriesEpisodes: latestRequest.seriesEpisodes,
        cues: res.cues,
      ),
    );
    widget.onTrackUpdated?.call(aligned);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final uiState =
        ref.watch(intensivePlayerControllerProvider(widget.request));
    ref.listen<String?>(
      intensivePlayerControllerProvider(widget.request)
          .select((s) => s.playback.errorMessage),
      (prev, next) {
        if (next != prev && _dismissedErrorMessage != null) {
          setState(() => _dismissedErrorMessage = null);
        }
      },
    );
    final controller =
        ref.read(intensivePlayerControllerProvider(widget.request).notifier);
    final prefs = ref.watch(subtitleAppearancePrefsProvider);
    final hasCues = uiState.launchRequest.cues.isNotEmpty;
    final isRecording = uiState.shadowingState.isRecording;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncRecordTimer(isRecording);
      _syncBottomControlsHeight();
      if (uiState.popoverWord != null) _syncWordAnchorRect();
    });

    final size = MediaQuery.sizeOf(context);
    final safePadding = MediaQuery.paddingOf(context);
    final deviceClass = EchoDeviceClassScope.of(context);
    final layoutSpec = _FullscreenLayoutSpec.resolve(deviceClass);
    if (!identical(_measuredSpec, layoutSpec)) {
      _measuredSpec = layoutSpec;
      _measuredBottomControlsHeight = null;
    }
    final isPhonePortrait =
        deviceClass.formFactor == DeviceFormFactor.phone &&
            deviceClass.orientation == ScreenOrientation.portrait;
    // iPad landscape: the subtitle settings drawer is a pure overlay and
    // must never push/reflow the main picture, subtitles or controls.
    final isIpadLandscape = deviceClass.os == HostOperatingSystem.ios &&
        deviceClass.formFactor == DeviceFormFactor.tablet &&
        deviceClass.orientation == ScreenOrientation.landscape;
    final dockRightDrawer =
        _activePanel == FullscreenOverlayPanel.subtitleSettings &&
            size.width >= 1024 &&
            !isIpadLandscape;
    final rightDrawerWidth = dockRightDrawer ? 348.0 : 0.0;
    final bottomControlsHeight = _measuredBottomControlsHeight ??
        layoutSpec.fallbackBarHeight(safePadding);
    // Product decision (#133): fullscreen subtitles only anchor at bottom
    // ("靠下"); middle/high are removed as product options.
    final contentBottomOffset = _controlsVisible
        ? (bottomControlsHeight + layoutSpec.subtitleGapVisible)
        : (layoutSpec.useFullSafeBottom
            ? (safePadding.bottom + layoutSpec.subtitleHiddenBottom)
            : layoutSpec.subtitleHiddenBottom);
    final micBottomOffset = _controlsVisible || !layoutSpec.micDropsOnHide
        ? (bottomControlsHeight + layoutSpec.micGapVisible)
        : layoutSpec.micHiddenBottom;

    final gestureState = _gestureMachine.state;
    final isSpeedGestureActive =
        gestureState.mode == FullscreenGestureMode.speed;
    final topBarVisible = _controlsVisible && !isSpeedGestureActive;
    final seekPreview = gestureState.mode == FullscreenGestureMode.seeking
        ? gestureState.seekPreview
        : null;
    final canShowSeekCuePreview = hasCues &&
        !uiState.isSubtitleHidden &&
        uiState.displayMode != PlayerSubtitleDisplayMode.blind;
    final String? seekCuePreviewText =
        (seekPreview != null && !seekPreview.isCancelled && canShowSeekCuePreview)
            ? uiState.launchRequest
                .cues[resolvePlayerCueIndexAtPosition(
                  uiState.launchRequest.cues,
                  seekPreview.targetPositionMs,
                )]
                .text
            : null;

    return Material(
      type: MaterialType.transparency,
      child: Focus(
        focusNode: _focusNode,
        autofocus: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.basic,
          onHover: (_) {
            if (widget.desktop) _revealControls();
          },
          onEnter: (_) {
            if (widget.desktop) _revealControls();
          },
          onExit: (_) {
            if (widget.desktop) _freezeVisibility();
          },
          child: Stack(
            key: _overlayStackKey,
            fit: StackFit.expand,
            children: <Widget>[
              // Base tap/double-tap video backdrop + ADR-0011/0013 touch gesture layer
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                right: rightDrawerWidth,
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (event) => _handleBackdropPointerDown(
                    event: event,
                    uiState: uiState,
                    controller: controller,
                    stageSize: Size(
                      math.max(1.0, size.width - rightDrawerWidth),
                      size.height,
                    ),
                    safePadding: safePadding,
                    bottomControlsHeight: bottomControlsHeight,
                  ),
                  onPointerMove: (event) => _handleBackdropPointerMove(
                    event: event,
                    controller: controller,
                  ),
                  onPointerUp: (event) => _handleBackdropPointerUp(
                    event: event,
                    controller: controller,
                  ),
                  onPointerCancel: (event) => _handleBackdropPointerCancel(
                    event: event,
                    controller: controller,
                  ),
                  child: GestureDetector(
                    key: const ValueKey<String>('fullscreen_video_backdrop'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (_suppressBackdropTap) return;
                      if (uiState.popoverWord != null) {
                        controller.clearWordPopover();
                        _restartHideTimer();
                        return;
                      }
                      if (_activePanel != FullscreenOverlayPanel.none &&
                          !dockRightDrawer) {
                        _closeAllPanels();
                        return;
                      }
                      if (widget.desktop) {
                        if (!isRecording) {
                          unawaited(controller.togglePlayPause());
                        }
                        _revealControls();
                      } else {
                        setState(() => _controlsVisible = !_controlsVisible);
                        if (_controlsVisible) _restartHideTimer();
                      }
                    },
                    onDoubleTap: widget.desktop
                        ? null
                        : () {
                            if (_suppressBackdropTap) return;
                            if (!isRecording) {
                              unawaited(controller.togglePlayPause());
                            }
                            _revealControls();
                          },
                  ),
                ),
              ),

              // L0: Interactive Subtitles + Anchored Shadowing Mic Button
              // STRICT V4 INVARIANT: when cues are empty, render NOTHING here
              // (pure video frame — zero hint, zero 3-action guide, zero mic).
              if (hasCues && !uiState.isSubtitleHidden)
                () {
                  final isPhone =
                      deviceClass.formFactor == DeviceFormFactor.phone;
                  final phoneMicClearance = math.max(
                        20.0,
                        safePadding.right + layoutSpec.micRightExtra,
                      ) +
                      layoutSpec.micSize +
                      8.0;
                  // Reserve right-edge mic clearance so widened subtitles never
                  // collide with the mic button (including desktop where
                  // micDropsOnHide == false, #325). Mirror the inset on the
                  // left only when horizontal space is comfortable (>= 768pt)
                  // and no right drawer is docked, so narrow Split View /
                  // Slide Over viewports do not waste left-edge width.
                  final nonPhoneMicClearance = math.max(
                        16.0,
                        safePadding.right + layoutSpec.micRightExtra,
                      ) +
                      layoutSpec.micSize +
                      12.0;
                  final mirrorLeftMicClearance =
                      !dockRightDrawer && (size.width - rightDrawerWidth) >= 768.0;
                  final leftInset = isPhone
                      ? math.max(16.0, safePadding.left + 12.0)
                      : math.max(
                          math.max(16.0, safePadding.left + 12.0),
                          mirrorLeftMicClearance ? nonPhoneMicClearance : 24.0,
                        );
                  final rightInset =
                      (isPhone ? phoneMicClearance : nonPhoneMicClearance) +
                          rightDrawerWidth;
                  return AnimatedPositioned(
                    duration: const Duration(milliseconds: 220),
                    curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                    left: leftInset,
                    right: rightInset,
                    bottom: contentBottomOffset,
                    child: _buildSubtitleStage(
                      tokens: tokens,
                      uiState: uiState,
                      controller: controller,
                      prefs: prefs,
                      isPhonePortrait: isPhonePortrait,
                      layoutSpec: layoutSpec,
                    ),
                  );
                }(),

              // Compact hidden-subtitle indicator (only when cues exist AND hidden)
              if (hasCues && uiState.isSubtitleHidden && _controlsVisible)
                Positioned(
                  left: 0,
                  right: rightDrawerWidth,
                  bottom: contentBottomOffset,
                  child: Center(
                    child: InkWell(
                      key: const ValueKey<String>('fullscreen_sub_hidden_pill'),
                      borderRadius: BorderRadius.circular(tokens.pillRadius),
                      onTap: () {
                        controller.toggleSubtitleHidden();
                        _revealControls();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.overlayScrim.withValues(alpha: 0.65),
                          borderRadius:
                              BorderRadius.circular(tokens.pillRadius),
                          border: Border.all(
                            color: tokens.mediaOverlayTrack,
                          ),
                        ),
                        child: Text(
                          '字幕已隐藏 · 点击显示',
                          style: TextStyle(
                            color: tokens.mediaOverlayForeground,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // Recording exit confirmation bubble (Esc peel guard)
              if (_showRecordingExitConfirm)
                Positioned(
                  left: 0,
                  right: rightDrawerWidth,
                  bottom: contentBottomOffset + 76,
                  child: Center(
                    child: Container(
                      key: const ValueKey<String>(
                        'fullscreen_recording_exit_confirm',
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.bgSurface,
                        borderRadius: BorderRadius.circular(tokens.cardRadius),
                        border: Border.fromBorderSide(tokens.subtleBorderSide),
                        boxShadow: tokens.cardShadows,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            '正在跟读录音',
                            style: TextStyle(
                              color: tokens.textPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 10),
                          EchoPillButton(
                            label: '保留并停止',
                            primary: true,
                            compact: true,
                            onTap: () {
                              setState(() => _showRecordingExitConfirm = false);
                              unawaited(controller.toggleShadowRecording());
                            },
                          ),
                          const SizedBox(width: 6),
                          EchoPillButton(
                            label: '放弃本次录音',
                            destructive: true,
                            compact: true,
                            onTap: () {
                              setState(() => _showRecordingExitConfirm = false);
                              unawaited(controller.toggleShadowRecording());
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Temporary slow badge (long-press subtitle)
              if (_isTempSlowActive)
                Positioned(
                  left: 0,
                  right: rightDrawerWidth,
                  top: safePadding.top + 56,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.accentAcoustic,
                        borderRadius: BorderRadius.circular(tokens.pillRadius),
                      ),
                      child: Text(
                        '临时慢速 · 0.7x',
                        style: TextStyle(
                          color: tokens.onAccentAcoustic,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),

              // L1: Top Chrome Bar (auto-hides while Scheme C speed bar is active)
              Positioned(
                top: 0,
                left: 0,
                right: rightDrawerWidth,
                child: IgnorePointer(
                  ignoring: !topBarVisible,
                  child: AnimatedOpacity(
                    opacity: topBarVisible ? 1 : 0,
                    duration: const Duration(milliseconds: 160),
                    child: _buildTopBar(
                      tokens,
                      uiState,
                      isPhonePortrait: isPhonePortrait,
                    ),
                  ),
                ),
              ),

              // Scheme C Fixed-Grid Zero-Shift Speed Bar (top safe area, ADR-0013)
              if (isSpeedGestureActive)
                Positioned(
                  top: isPhonePortrait
                      ? math.max(safePadding.top, 42.0)
                      : math.max(safePadding.top + 8.0, 12.0),
                  left: 0,
                  right: rightDrawerWidth,
                  child: Center(
                    child: FullscreenSchemeCSpeedBar(
                      activeRate: gestureState.activeSpeedRate,
                      lockPhase: gestureState.speedLockPhase,
                      isPhonePortrait: isPhonePortrait,
                    ),
                  ),
                ),

              // Whisper Passive Locked Speed Indicator (ADR-0013: non-1x locked & chrome hidden)
              if (gestureState.showWhisperBadge && !_controlsVisible)
                Positioned(
                  top: isPhonePortrait
                      ? math.max(safePadding.top, 44.0)
                      : math.max(safePadding.top + 8.0, 12.0),
                  left: 0,
                  right: rightDrawerWidth,
                  child: Center(
                    child: FullscreenSpeedWhisperBadge(
                      rate: gestureState.persistentRate,
                    ),
                  ),
                ),

              // Fixed-Width Zero-Jitter Swipe-Seek HUD (ADR-0011)
              if (seekPreview != null)
                Positioned(
                  top: size.height * (isPhonePortrait ? 0.24 : 0.18),
                  left: 0,
                  right: rightDrawerWidth,
                  child: Center(
                    child: FullscreenSeekHud(
                      preview: seekPreview,
                      isPhonePortrait: isPhonePortrait,
                      cuePreviewText: seekCuePreviewText,
                    ),
                  ),
                ),

              // Compact Volume / Brightness HUD (ADR-0013)
              if (gestureState.mode == FullscreenGestureMode.volume ||
                  gestureState.mode == FullscreenGestureMode.brightness)
                Positioned(
                  top: size.height * (isPhonePortrait ? 0.24 : 0.18),
                  left: 0,
                  right: rightDrawerWidth,
                  child: Center(
                    child: FullscreenMeterHud(
                      isBrightness:
                          gestureState.mode == FullscreenGestureMode.brightness,
                      level:
                          gestureState.mode == FullscreenGestureMode.brightness
                              ? gestureState.brightnessLevel
                              : gestureState.volumeLevel,
                    ),
                  ),
                ),

              if ((uiState.playback.errorMessage ?? '').isNotEmpty &&
                  uiState.playback.errorMessage != _dismissedErrorMessage)
                Positioned(
                  key: const ValueKey<String>('fullscreen_media_error_banner'),
                  top: safePadding.top + (_controlsVisible ? 58 : 12),
                  left: 14,
                  right: 14 + rightDrawerWidth,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.overlayScrim,
                      borderRadius: BorderRadius.circular(tokens.controlRadius),
                      border: Border.all(color: tokens.mediaOverlayForeground),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              uiState.playback.errorMessage!,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: tokens.mediaOverlayForeground,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            key: const ValueKey<String>(
                              'fullscreen_media_error_dismiss_btn',
                            ),
                            borderRadius:
                                BorderRadius.circular(tokens.pillRadius),
                            onTap: () => setState(
                              () => _dismissedErrorMessage =
                                  uiState.playback.errorMessage,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Icon(
                                Icons.close_rounded,
                                size: 14,
                                color: tokens.mediaOverlayForeground,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              if (uiState.launchRequest.isPrimaryLanguageMismatch)
                Positioned(
                  top: safePadding.top + (_controlsVisible ? 58 : 12),
                  left: 14,
                  right: 14 + rightDrawerWidth,
                  child: Container(
                    key: const ValueKey<String>(
                      'fullscreen_language_mismatch_banner',
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.accentAcousticSoft,
                      borderRadius: BorderRadius.circular(tokens.controlRadius),
                      border: Border.fromBorderSide(tokens.subtleBorderSide),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.info_outline,
                          size: 16,
                          color: tokens.accentAcoustic,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '主字幕语种与当前学习语库不匹配：播放、字幕与 AB 循环仍可用，基于该字幕的词汇分析、新建闪卡与听写生成已暂停，语种匹配后恢复。',
                            style: TextStyle(
                              color: tokens.textPrimary,
                              fontSize: 12,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              // L1: Bottom Scrubber & Controls
              Positioned(
                left: 0,
                right: rightDrawerWidth,
                bottom: 0,
                child: IgnorePointer(
                  ignoring: !_controlsVisible,
                  child: AnimatedOpacity(
                    opacity: _controlsVisible ? 1 : 0,
                    duration: const Duration(milliseconds: 160),
                    child: _buildBottomControls(
                      tokens: tokens,
                      uiState: uiState,
                      controller: controller,
                      hasCues: hasCues,
                      isPhonePortrait: isPhonePortrait,
                      dockRightDrawer: dockRightDrawer,
                      layoutSpec: layoutSpec,
                      seekPreview: seekPreview,
                    ),
                  ),
                ),
              ),

              // Fixed-position shadowing mic button (placed above L1 bottom
              // controls so transparent gradients never intercept taps, and
              // drops down beside the subtitle on mobile when controls hide).
              if (hasCues)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 220),
                  curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                  right: math.max(
                        20.0,
                        safePadding.right + layoutSpec.micRightExtra,
                      ) +
                      rightDrawerWidth,
                  bottom: micBottomOffset,
                  child: _buildFixedShadowMicButton(
                    tokens: tokens,
                    uiState: uiState,
                    controller: controller,
                    prefs: prefs,
                    isPhonePortrait: isPhonePortrait,
                    layoutSpec: layoutSpec,
                  ),
                ),

              // L3: Word Lookup Popover (silent lookup, zero toast!)
              if (uiState.popoverWord != null && uiState.activeCue != null)
                _buildWordPopover(
                  tokens: tokens,
                  uiState: uiState,
                  controller: controller,
                  isPhonePortrait: isPhonePortrait,
                  rightDrawerWidth: rightDrawerWidth,
                  bottomOffset: contentBottomOffset + 88,
                ),

              // L4: Speed Control Panel
              if (_activePanel == FullscreenOverlayPanel.speed)
                _buildSpeedPanel(
                  tokens: tokens,
                  uiState: uiState,
                  controller: controller,
                  isPhonePortrait: isPhonePortrait,
                ),

              // L4: Desktop Shortcuts Cheat-sheet
              if (_activePanel == FullscreenOverlayPanel.shortcuts)
                _buildShortcutsPanel(tokens),

              // L4: Dual-Tab Subtitle Settings Drawer (`外观与显示` + `轨道与同步`)
              if (_activePanel == FullscreenOverlayPanel.subtitleSettings)
                _buildSubtitleSettingsDrawer(
                  tokens: tokens,
                  uiState: uiState,
                  controller: controller,
                  prefs: prefs,
                  docked: dockRightDrawer,
                  isPhonePortrait: isPhonePortrait,
                ),

              // L4: Pure-Overlay Episode Selector (ADR-0012: NEVER pushes layout!)
              if (_activePanel == FullscreenOverlayPanel.episodes &&
                  uiState.launchRequest.canSelectEpisodes)
                ..._buildEpisodesOverlay(
                  tokens: tokens,
                  uiState: uiState,
                  size: size,
                  isPhonePortrait: isPhonePortrait,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(
    EchoStyleTokens tokens,
    PlayerUiState uiState, {
    required bool isPhonePortrait,
  }) {
    final activeLevel = ref.watch(activeCefrLevelProvider);
    final langCode = _topBarLanguageLabel(
      uiState.launchRequest.primaryLanguageCode,
    );
    final showPortraitEpisodes =
        isPhonePortrait && uiState.launchRequest.canSelectEpisodes;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            tokens.overlayScrim,
            tokens.overlayScrim.withValues(alpha: 0),
          ],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
          child: Row(
            children: <Widget>[
              InkWell(
                key: const ValueKey<String>('fullscreen_top_exit_btn'),
                borderRadius: BorderRadius.circular(tokens.pillRadius),
                onTap: _requestExit,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      EchoV6Icon(
                        EchoV6IconKind.back,
                        size: 16,
                        color: tokens.mediaOverlayForeground,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '退出全屏',
                        style: TextStyle(
                          color: tokens.mediaOverlayForeground,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${uiState.launchRequest.title} · $langCode/${activeLevel.label}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tokens.mediaOverlayForeground,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (widget.desktop)
                InkWell(
                  key: const ValueKey<String>('fullscreen_shortcuts_btn'),
                  borderRadius: BorderRadius.circular(tokens.pillRadius),
                  onTap: () => _togglePanel(FullscreenOverlayPanel.shortcuts),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(
                      Icons.keyboard_outlined,
                      size: 18,
                      color: _activePanel == FullscreenOverlayPanel.shortcuts
                          ? tokens.accentPrimary
                          : tokens.mediaOverlayForeground,
                    ),
                  ),
                ),
              if (showPortraitEpisodes) ...<Widget>[
                const SizedBox(width: 6),
                InkWell(
                  key: const ValueKey<String>('fullscreen_episodes_btn'),
                  borderRadius: BorderRadius.circular(tokens.pillRadius),
                  onTap: () => _togglePanel(FullscreenOverlayPanel.episodes),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: _activePanel == FullscreenOverlayPanel.episodes
                          ? tokens.accentPrimary
                          : tokens.overlayScrim.withValues(alpha: 0.44),
                      borderRadius: BorderRadius.circular(tokens.pillRadius),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        EchoV6Icon(
                          EchoV6IconKind.episodes,
                          size: 14,
                          color: _activePanel == FullscreenOverlayPanel.episodes
                              ? tokens.onAccentPrimary
                              : tokens.mediaOverlayForeground,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '选集',
                          style: TextStyle(
                            color: _activePanel ==
                                    FullscreenOverlayPanel.episodes
                                ? tokens.onAccentPrimary
                                : tokens.mediaOverlayForeground,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${uiState.launchRequest.currentEpisodeIndex1Based}/${uiState.launchRequest.seriesEpisodes.length}',
                          style: TextStyle(
                            color: (_activePanel ==
                                        FullscreenOverlayPanel.episodes
                                    ? tokens.onAccentPrimary
                                    : tokens.mediaOverlayForeground)
                                .withValues(alpha: 0.85),
                            fontFamily: tokens.monoFontFamily,
                            fontFamilyFallback: tokens.monoFontFamilyFallback,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 6),
              PlayerMoreMenuButton(
                skipConfig: uiState.skipConfig,
                iconColor: tokens.mediaOverlayForeground,
                backgroundColor: tokens.overlayScrim.withValues(alpha: 0.35),
                showBorder: false,
                onOpenSkipIntroOutro: () {
                  final originMediaId = uiState.launchRequest.mediaId;
                  unawaited(
                    showSkipIntroOutroDialog(
                      context: context,
                      initialConfig: uiState.skipConfig,
                      currentPositionMs:
                          uiState.playback.position.inMilliseconds,
                      totalDurationMs:
                          uiState.playback.duration.inMilliseconds,
                      readCurrentPositionMs: () => ref
                          .read(
                            intensivePlayerControllerProvider(widget.request),
                          )
                          .playback
                          .position
                          .inMilliseconds,
                      readTotalDurationMs: () => ref
                          .read(
                            intensivePlayerControllerProvider(widget.request),
                          )
                          .playback
                          .duration
                          .inMilliseconds,
                      isSeriesEpisode: uiState.launchRequest.isSeriesEpisode,
                      onSaveCurrentEpisode: (cfg) {
                        final live = _liveControllerForMedia(originMediaId);
                        if (live == null) return;
                        unawaited(
                          live.updateSkipConfig(cfg).then((res) {
                            final err = res.errorOrNull;
                            if (err != null && mounted) {
                              showEchoToast(context, err.message, isError: true);
                            }
                          }),
                        );
                      },
                      onApplyToSeries: uiState.launchRequest.isSeriesEpisode
                          ? (cfg) {
                              final live =
                                  _liveControllerForMedia(originMediaId);
                              if (live == null) {
                                return Future<Result<int, EchoError>>.value(
                                  const Err<int, EchoError>(
                                    EchoError(
                                      code: EchoErrorCode.staleTarget,
                                      message: '播放会话已切换，请重新打开设置',
                                    ),
                                  ),
                                );
                              }
                              return live.applySkipConfigToSeries(cfg);
                            }
                          : null,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFixedShadowMicButton({
    required EchoStyleTokens tokens,
    required PlayerUiState uiState,
    required IntensivePlayerController controller,
    required SubtitleAppearancePrefs prefs,
    required bool isPhonePortrait,
    required _FullscreenLayoutSpec layoutSpec,
  }) {
    final shadow = uiState.shadowingState;
    final isRecording = shadow.isRecording;
    final isComparingOriginal =
        shadow.comparisonTarget == ShadowComparisonTarget.originalCue;
    final isComparingSelf =
        shadow.comparisonTarget == ShadowComparisonTarget.selfRecording;
    final isComparing = isComparingOriginal || isComparingSelf;
    final micActive = isRecording || isComparing;
    final micSize = layoutSpec.micSize;
    final subAlpha = prefs.backdropStyle == SubtitleBackdropStyle.shadow
        ? 0.0
        : prefs.backdropOpacity;

    // Idle mic strictly follows subtitle backdrop opacity (`shadow` => transparent fill)
    final Color micBg = isRecording
        ? tokens.danger
        : (isComparingOriginal
            ? tokens.accentPrimary
            : (isComparingSelf
                ? tokens.danger
                : (prefs.backdropStyle == SubtitleBackdropStyle.shadow
                    ? Colors.transparent
                    : tokens.overlayScrim.withValues(alpha: subAlpha))));
    final double micOpacity = (micActive || _micHovered)
        ? 1.0
        : (prefs.backdropStyle == SubtitleBackdropStyle.shadow
            ? 0.80
            : math.max(0.32, subAlpha));

    return MouseRegion(
      onEnter: (_) => setState(() => _micHovered = true),
      onExit: (_) => setState(() => _micHovered = false),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: <Widget>[
          if (isRecording || isComparing)
            Positioned(
              bottom: micSize + 6,
              child: Container(
                key: const ValueKey<String>('fullscreen_mic_status_pill'),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: isRecording
                      ? tokens.danger
                      : (isComparingOriginal
                          ? tokens.accentPrimary
                          : tokens.danger),
                  borderRadius: BorderRadius.circular(tokens.pillRadius),
                ),
                child: Text(
                  isRecording
                      ? '● ${_elapsedRecordingLabel()}'
                      : (isComparingOriginal ? '原声' : '自录'),
                  style: TextStyle(
                    color: tokens.mediaOverlayForeground,
                    fontFamily: tokens.monoFontFamily,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          AnimatedOpacity(
            key: const ValueKey<String>('fullscreen_mic_opacity'),
            opacity: micOpacity,
            duration: const Duration(milliseconds: 140),
            child: Semantics(
              button: true,
              label: isRecording ? '停止跟读录音' : '开始影子跟读',
              child: InkWell(
                key: const ValueKey<String>('fullscreen_shadow_mic_btn'),
                customBorder: const CircleBorder(),
                onTap: () {
                  unawaited(controller.toggleShadowRecording());
                  _revealControls();
                },
                child: Container(
                  width: micSize,
                  height: micSize,
                  decoration: BoxDecoration(
                    color: micBg,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: micActive
                          ? Colors.transparent
                          : tokens.mediaOverlayForeground
                              .withValues(alpha: 0.45),
                      width: 1,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: micActive
                      ? EchoLiveWaveBars(
                          bars: isComparingSelf
                              ? (shadow
                                      .takeForCue(uiState.activeCueIndex)
                                      ?.waveformBars ??
                                  const <double>[])
                              : shadow.liveBars,
                          color: tokens.mediaOverlayForeground,
                          isPlaybackPulse: isComparing,
                          barWidth: 3.0,
                          barSpacing: 2.5,
                          minSideHeight: 6.0,
                          minCenterHeight: 8.0,
                          maxSideHeight: 16.0,
                          maxCenterHeight: 19.0,
                        )
                      : EchoV6Icon(
                          EchoV6IconKind.mic,
                          size: layoutSpec.micIconSize,
                          color: tokens.mediaOverlayForeground,
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubtitleStage({
    required EchoStyleTokens tokens,
    required PlayerUiState uiState,
    required IntensivePlayerController controller,
    required SubtitleAppearancePrefs prefs,
    required bool isPhonePortrait,
    required _FullscreenLayoutSpec layoutSpec,
  }) {
    final cue = uiState.activeCue;
    if (cue == null) return const SizedBox.shrink();

    final isMismatch = uiState.launchRequest.isPrimaryLanguageMismatch;
    final activeLibraryId = ref.watch(playerActiveLibraryIdProvider);
    final vocabPrefs = ref.watch(vocabRecognitionPrefsProvider);
    final activeRevision = ref.watch(
      playerSubtitleRevisionProvider(uiState.launchRequest),
    );
    final cueAnalysis = ref.watch(
      playerCueAnalysisProvider((
        text: cue.text,
        cueIndex: cue.index,
        subtitleRevision: activeRevision,
        isPrimaryLanguageMismatch: isMismatch,
        studyLanguage: activeLibraryId,
      )),
    );
    final cueGlossSnapshot = cueAnalysis.snapshot;
    final blindGlossAvailable = cueAnalysis.hasSnapshot;
    final isRecording = uiState.shadowingState.isRecording;
    final subAlpha = prefs.backdropStyle == SubtitleBackdropStyle.shadow
        ? 0.0
        : prefs.backdropOpacity;

    final primaryTextSize = layoutSpec.subtitleFontSize * prefs.fontScale;
    final secondaryTextSize = primaryTextSize * 0.74;
    final analyzed = cueAnalysis.tokens;
    final matchedGlossEntries = matchCueGlossEntriesForChunks(
      text: cue.text,
      snapshot: cueGlossSnapshot,
    );
    final isBlind = uiState.displayMode == PlayerSubtitleDisplayMode.blind;
    final showTranslation =
        uiState.displayMode == PlayerSubtitleDisplayMode.bilingual &&
            cue.translation.trim().isNotEmpty;

    final textShadows = prefs.backdropStyle == SubtitleBackdropStyle.shadow
        ? <Shadow>[
            Shadow(
              color: tokens.overlayScrim.withValues(alpha: 0.92),
              blurRadius: 8,
              offset: const Offset(0, 1.5),
            ),
            Shadow(
              color: tokens.overlayScrim.withValues(alpha: 0.78),
              blurRadius: 16,
              offset: const Offset(0, 3),
            ),
          ]
        : const <Shadow>[];

    final subtitleBackdrop = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPressStart: (_) {
        if (!isRecording) _beginTempSlow();
      },
      onLongPressEnd: (_) => _endTempSlow(),
      onLongPressCancel: _endTempSlow,
      child: Container(
        key: const ValueKey<String>('fullscreen_subtitle_box'),
        width: prefs.backdropStyle == SubtitleBackdropStyle.band
            ? double.infinity
            : null,
        padding: EdgeInsets.symmetric(
          horizontal: layoutSpec.subtitlePadH,
          vertical: layoutSpec.subtitlePadV,
        ),
        decoration: BoxDecoration(
          color: prefs.backdropStyle == SubtitleBackdropStyle.shadow
              ? Colors.transparent
              : tokens.overlayScrim.withValues(alpha: subAlpha),
          borderRadius: prefs.backdropStyle == SubtitleBackdropStyle.pill
              ? BorderRadius.circular(tokens.cardRadius)
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.start,
              runAlignment: WrapAlignment.center,
              spacing: 4,
              runSpacing: isBlind ? 8 : 4,
              children: () {
                var anchorKeyAssigned = false;
                final popoverLower = uiState.popoverWord?.toLowerCase();
                final effectiveActiveIndex =
                    _activeTokenCueIndex == cue.index ? _activeTokenIndex : null;
                return <Widget>[
                  for (var i = 0; i < analyzed.length; i++)
                    () {
                      final isTokenSelected = popoverLower != null &&
                          (popoverLower == analyzed[i].surface.toLowerCase() ||
                              (analyzed[i].normalized.isNotEmpty &&
                                  popoverLower ==
                                      analyzed[i].normalized.toLowerCase()));
                      // Attach the single GlobalKey to at most one token
                      // occurrence so repeated words never throw a duplicate
                      // GlobalKey exception (#290).
                      final attachAnchorKey = !anchorKeyAssigned &&
                          isTokenSelected &&
                          (effectiveActiveIndex == null ||
                              i == effectiveActiveIndex);
                      if (attachAnchorKey) anchorKeyAssigned = true;
                      return _buildSubtitleToken(
                        tokens: tokens,
                        token: analyzed[i],
                        vocabPrefs: vocabPrefs,
                        snapshotEntry: i < matchedGlossEntries.length
                            ? matchedGlossEntries[i]
                            : null,
                        isBlind: isBlind,
                        blindGlossAvailable: blindGlossAvailable,
                        prefs: prefs,
                        fontSize: primaryTextSize,
                        cefrSlotHeight: math.max(
                          layoutSpec.cefrBaseHeight,
                          MediaQuery.textScalerOf(context).scale(9.5) + 1.5,
                        ),
                        shadows: textShadows,
                        isSelected: isTokenSelected,
                        activeTokenKey: attachAnchorKey ? _activeWordKey : null,
                        onTapWithAnchor: isRecording || !analyzed[i].isWord
                            ? null
                            : (anchorRect) {
                                setState(() {
                                  _wordAnchorRect = anchorRect;
                                  _activeTokenIndex = i;
                                  _activeTokenCueIndex = cue.index;
                                });
                                // Silent lookup — zero toast/snackbar!
                                unawaited(
                                  controller.selectWord(analyzed[i].surface),
                                );
                                _hideTimer?.cancel();
                              },
                        onTap: isRecording || !analyzed[i].isWord
                            ? null
                            : () {
                                setState(() {
                                  _activeTokenIndex = i;
                                  _activeTokenCueIndex = cue.index;
                                });
                                // Silent lookup — zero toast/snackbar!
                                unawaited(
                                  controller.selectWord(analyzed[i].surface),
                                );
                                _hideTimer?.cancel();
                              },
                      );
                    }(),
                ];
              }(),
            ),
            if (showTranslation) ...<Widget>[
              SizedBox(height: layoutSpec.translationGap),
              Text(
                cue.translation,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: tokens.mediaOverlayForeground
                      .withValues(alpha: 0.88),
                  fontSize: secondaryTextSize,
                  fontWeight: FontWeight.w400,
                  height: 1.35,
                  shadows: textShadows,
                ),
              ),
            ],
          ],
        ),
      ),
    );

    return Align(
      alignment: Alignment.bottomCenter,
      child: KeyedSubtree(
        key: _subtitleBoxKey,
        child: subtitleBackdrop,
      ),
    );
  }

  static ({String word, String punctuation}) _splitTrailingPunctuation(
    String surface,
  ) {
    final match = RegExp(r'^([^\.,!?;:\u2014\u2026"\x27\)\]]+)(.*)$')
        .firstMatch(surface);
    if (match == null) return (word: surface, punctuation: '');
    return (
      word: match.group(1) ?? surface,
      punctuation: match.group(2) ?? '',
    );
  }

  Widget _buildSubtitleToken({
    required EchoStyleTokens tokens,
    required AnalyzedToken token,
    required VocabRecognitionPrefs vocabPrefs,
    CueGlossTokenSnapshot? snapshotEntry,
    required bool isBlind,
    required bool blindGlossAvailable,
    required SubtitleAppearancePrefs prefs,
    required double fontSize,
    required double cefrSlotHeight,
    required List<Shadow> shadows,
    required bool isSelected,
    Key? activeTokenKey,
    ValueChanged<Rect>? onTapWithAnchor,
    required VoidCallback? onTap,
  }) {
    final revealInBlind = vocabPrefs.blindRevealUnfamiliarOnly &&
        (snapshotEntry != null ? snapshotEntry.isRevealed : token.isUnfamiliar);
    final hideWord = isBlind && token.isWord && !revealInBlind;
    final isUnfamiliar = !hideWord &&
        token.isWord &&
        (snapshotEntry != null
            ? snapshotEntry.isRevealed
            : token.isUnfamiliar) &&
        vocabPrefs.highlightUnfamiliar;
    final cefrLabel = snapshotEntry != null
        ? (snapshotEntry.layer0Difficulty?.label ?? '')
        : (token.cefr?.label ?? '');
    final parts = _splitTrailingPunctuation(token.surface);

    final baseStyle = TextStyle(
      color: tokens.mediaOverlayForeground,
      fontFamily: tokens.subtitleFontFamily,
      fontFamilyFallback: tokens.subtitleFontFamilyFallback,
      fontSize: fontSize,
      fontWeight: isUnfamiliar ? FontWeight.w600 : FontWeight.w500,
      height: 1.32,
      shadows: shadows,
    );

    Widget child;
    if (hideWord) {
      final slotWidth = (parts.word.length * fontSize * 0.52).clamp(20.0, 140.0);
      child = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(height: cefrSlotHeight),
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Container(
                width: slotWidth,
                height: fontSize * 1.32,
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: tokens.mediaOverlayForeground.withValues(alpha: 0.62),
                      width: 2,
                    ),
                  ),
                ),
              ),
              if (parts.punctuation.isNotEmpty)
                Text(parts.punctuation, style: baseStyle),
            ],
          ),
        ],
      );
    } else {
      final hasCefr = isUnfamiliar && cefrLabel.isNotEmpty;
      final wordWithCefr = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          SizedBox(
            height: cefrSlotHeight,
            child: hasCefr
                ? Text(
                    cefrLabel,
                    maxLines: 1,
                    style: TextStyle(
                      color: tokens.accentAcoustic,
                      fontFamily: tokens.monoFontFamily,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      height: 1.0,
                      shadows: shadows,
                    ),
                  )
                : null,
          ),
          Text(token.surface, style: baseStyle),
        ],
      );

      if (isUnfamiliar) {
        child = switch (tokens.vocabHighlightStyle) {
          VocabHighlightStyle.underline => Container(
              padding: const EdgeInsets.only(bottom: 1),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: tokens.accentAcoustic,
                    width: 2,
                  ),
                ),
              ),
              child: wordWithCefr,
            ),
          VocabHighlightStyle.brush => Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: tokens.accentAcousticSoft.withValues(alpha: 0.48),
                borderRadius: BorderRadius.circular(4),
              ),
              child: wordWithCefr,
            ),
          VocabHighlightStyle.bracket => Container(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: tokens.accentAcoustic, width: 2),
                  right: BorderSide(color: tokens.accentAcoustic, width: 2),
                ),
              ),
              child: wordWithCefr,
            ),
        };
      } else {
        child = wordWithCefr;
      }
    }

    if (isBlind &&
        revealInBlind &&
        blindGlossAvailable &&
        prefs.blindShowGloss &&
        snapshotEntry != null &&
        snapshotEntry.isRevealed) {
      child = Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          child,
          BlindGlossHint(
            key: ValueKey<String>(
              'fullscreen_blind_gloss_${blindGlossTokenKeySuffix(snapshotEntry, token.normalized)}',
            ),
            entry: snapshotEntry,
            color: tokens.mediaOverlayForeground.withValues(alpha: 0.80),
            fontSize: 10.5,
            height: 1.15,
            topGap: 2,
            shadows: shadows,
          ),
        ],
      );
    }

    if (isSelected) {
      child = DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.accentPrimary.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(4),
        ),
        child: child,
      );
    }

    if (onTap == null && onTapWithAnchor == null) return child;
    return Builder(
      builder: (tokenContext) => GestureDetector(
        key: activeTokenKey,
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (onTapWithAnchor != null) {
            final box = tokenContext.findRenderObject();
            if (box is RenderBox && box.hasSize) {
              final rect = _rectInOverlayStack(box);
              if (rect != null) {
                onTapWithAnchor(rect);
                return;
              }
            }
          }
          onTap?.call();
        },
        child: child,
      ),
    );
  }

  Widget _buildBottomControls({
    required EchoStyleTokens tokens,
    required PlayerUiState uiState,
    required IntensivePlayerController controller,
    required bool hasCues,
    required bool isPhonePortrait,
    required bool dockRightDrawer,
    required _FullscreenLayoutSpec layoutSpec,
    SwipeSeekPreview? seekPreview,
  }) {
    final durMs = math.max(1, uiState.playback.duration.inMilliseconds);
    final posMs = uiState.playback.position.inMilliseconds.clamp(0, durMs);
    final showPreview = seekPreview != null && !seekPreview.isCancelled;
    final displayPosMs = showPreview ? seekPreview.targetPositionMs : posMs;
    final rate = uiState.playback.rate;
    final rateHighlighted = (rate - 1.0).abs() > 0.01;
    final showTrailingEpisodes =
        !isPhonePortrait && uiState.launchRequest.canSelectEpisodes;
    final modeLabel = switch (uiState.displayMode) {
      PlayerSubtitleDisplayMode.bilingual => '双语',
      PlayerSubtitleDisplayMode.targetOnly => '仅学习语',
      PlayerSubtitleDisplayMode.blind => '盲听',
    };
    final loopBadge = switch (uiState.cueLoopMode) {
      PlayerCueLoopMode.off => '',
      PlayerCueLoopMode.once => '1',
      PlayerCueLoopMode.infinite => '∞',
    };

    final compactIconStyle = IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: EdgeInsets.zero,
      minimumSize: Size(layoutSpec.buttonRowHeight, layoutSpec.buttonRowHeight),
      fixedSize: Size(layoutSpec.buttonRowHeight, layoutSpec.buttonRowHeight),
    );

    final scrubberRow = SizedBox(
      height: layoutSpec.scrubberHeight,
      child: Row(
        children: <Widget>[
          Text(
            _fmtDuration(Duration(milliseconds: displayPosMs)),
            style: TextStyle(
              color: tokens.mediaOverlayForeground,
              fontFamily: tokens.monoFontFamily,
              fontSize: 11,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                if (showPreview)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final trackW = math.max(0.0, constraints.maxWidth - 12.0);
                      final startFrac = seekPreview.startFraction;
                      final targetFrac = seekPreview.targetFraction;
                      final lo = math.min(startFrac, targetFrac);
                      final span = (targetFrac - startFrac).abs();
                      return IgnorePointer(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Transform.translate(
                              offset: Offset(trackW * lo, 0),
                              child: Container(
                                key: const ValueKey<String>(
                                  'fullscreen_scrubber_preview_span',
                                ),
                                width: math.max(0.0, trackW * span),
                                height: 4,
                                decoration: BoxDecoration(
                                  color: tokens.accentAcoustic
                                      .withValues(alpha: 0.92),
                                  borderRadius: BorderRadius.circular(
                                    tokens.pillRadius,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 6),
                    overlayShape: RoundSliderOverlayShape(
                      overlayRadius: layoutSpec.scrubberHeight / 2,
                    ),
                    activeTrackColor: tokens.accentPrimary,
                    inactiveTrackColor: tokens.mediaOverlayTrack,
                    thumbColor: tokens.mediaOverlayForeground,
                  ),
                  child: Slider(
                    key: const ValueKey<String>('fullscreen_scrubber_slider'),
                    value: (displayPosMs / durMs).clamp(0.0, 1.0),
                    onChanged: (fraction) {
                      _revealControls();
                      unawaited(
                        controller.seekToPosition(
                          Duration(milliseconds: (fraction * durMs).round()),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _fmtDuration(uiState.playback.duration),
            style: TextStyle(
              color: tokens.mediaOverlayForeground,
              fontFamily: tokens.monoFontFamily,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );

    final speedButton = InkWell(
      key: const ValueKey<String>('fullscreen_rate_menu'),
      borderRadius: BorderRadius.circular(tokens.pillRadius),
      onTap: () => _togglePanel(FullscreenOverlayPanel.speed),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: rateHighlighted || _activePanel == FullscreenOverlayPanel.speed
              ? tokens.accentPrimary
              : Colors.transparent,
          borderRadius: BorderRadius.circular(tokens.pillRadius),
        ),
        child: Text(
          '${rate.toStringAsFixed(rate % 0.1 == 0 ? 1 : 2)}x',
          style: TextStyle(
            color: tokens.mediaOverlayForeground,
            fontFamily: tokens.monoFontFamily,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );

    final episodesButton = InkWell(
      key: const ValueKey<String>('fullscreen_episodes_btn'),
      borderRadius: BorderRadius.circular(tokens.pillRadius),
      onTap: () => _togglePanel(FullscreenOverlayPanel.episodes),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: _activePanel == FullscreenOverlayPanel.episodes
              ? tokens.accentPrimary
              : Colors.transparent,
          borderRadius: BorderRadius.circular(tokens.pillRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            EchoV6Icon(
              EchoV6IconKind.episodes,
              size: 14,
              color: _activePanel == FullscreenOverlayPanel.episodes
                  ? tokens.onAccentPrimary
                  : tokens.mediaOverlayForeground,
            ),
            const SizedBox(width: 4),
            Text(
              '选集',
              style: TextStyle(
                color: _activePanel == FullscreenOverlayPanel.episodes
                    ? tokens.onAccentPrimary
                    : tokens.mediaOverlayForeground,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );

    final ccButton = InkWell(
      key: const ValueKey<String>('fullscreen_subtitle_settings_btn'),
      borderRadius: BorderRadius.circular(tokens.pillRadius),
      onTap: () => _togglePanel(FullscreenOverlayPanel.subtitleSettings),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: _activePanel == FullscreenOverlayPanel.subtitleSettings
              ? tokens.accentPrimary
              : Colors.transparent,
          borderRadius: BorderRadius.circular(tokens.pillRadius),
        ),
        child: Text(
          'CC',
          style: TextStyle(
            color: tokens.mediaOverlayForeground,
            fontFamily: tokens.monoFontFamily,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );

    final playIcon = InkWell(
      key: const ValueKey<String>('player_scrubber_play_btn'),
      borderRadius: BorderRadius.circular(tokens.pillRadius),
      onTap: () {
        if (!uiState.shadowingState.isRecording) {
          unawaited(controller.togglePlayPause());
        }
        _revealControls();
      },
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: EchoV6Icon(
          uiState.playback.isPlaying
              ? EchoV6IconKind.pause
              : EchoV6IconKind.play,
          size: 16,
          color: tokens.mediaOverlayForeground,
        ),
      ),
    );

    final exitBtn = IconButton(
      key: const ValueKey<String>('player_fullscreen_exit_btn'),
      tooltip: '退出全屏',
      style: compactIconStyle,
      onPressed: _requestExit,
      icon: Icon(
        Icons.fullscreen_exit_rounded,
        size: 18,
        color: tokens.mediaOverlayForeground,
      ),
    );

    return KeyedSubtree(
      key: const ValueKey<String>('fullscreen_bottom_controls'),
      child: DecoratedBox(
        key: _bottomControlsKey,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: <Color>[
              tokens.overlayScrim,
              tokens.overlayScrim.withValues(alpha: 0),
            ],
          ),
        ),
        child: Theme(
          data: Theme.of(context).copyWith(
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: SafeArea(
            top: false,
            bottom: layoutSpec.useFullSafeBottom,
            right: !dockRightDrawer,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                layoutSpec.barPadH,
                layoutSpec.barPadTop,
                layoutSpec.barPadH,
                layoutSpec.barPadBottom +
                    (layoutSpec.useFullSafeBottom
                        ? 0.0
                        : layoutSpec.effectiveSafeBottom(
                            MediaQuery.paddingOf(context),
                          )),
              ),
              child: Listener(
                onPointerDown: (_) => _revealControls(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    scrubberRow,
                    SizedBox(height: layoutSpec.scrubberToRowGap),
                    if (isPhonePortrait)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          IconButton(
                            tooltip: '上一句',
                            style: compactIconStyle,
                            onPressed: hasCues
                                ? () => unawaited(controller.stepCue(-1))
                                : null,
                            icon: Icon(
                              Icons.skip_previous_rounded,
                              size: 20,
                              color: hasCues
                                  ? tokens.mediaOverlayForeground
                                  : tokens.mediaOverlayTrack,
                            ),
                          ),
                          playIcon,
                          IconButton(
                            tooltip: '下一句',
                            style: compactIconStyle,
                            onPressed: hasCues
                                ? () => unawaited(controller.stepCue(1))
                                : null,
                            icon: Icon(
                              Icons.skip_next_rounded,
                              size: 20,
                              color: hasCues
                                  ? tokens.mediaOverlayForeground
                                  : tokens.mediaOverlayTrack,
                            ),
                          ),
                          if (hasCues)
                            InkWell(
                              key: const ValueKey<String>(
                                'fullscreen_sub_mode_btn',
                              ),
                              borderRadius:
                                  BorderRadius.circular(tokens.pillRadius),
                              onTap: () {
                                controller.cycleDisplayMode();
                                _revealControls();
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 4,
                                ),
                                child: Text(
                                  modeLabel,
                                  style: TextStyle(
                                    color: tokens.mediaOverlayForeground,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          speedButton,
                          ccButton,
                          exitBtn,
                        ],
                      )
                    else
                      LayoutBuilder(
                        builder: (context, rowConstraints) {
                          final controls = <Widget>[
                            playIcon,
                            IconButton(
                              tooltip: '上一句',
                              style: compactIconStyle,
                              onPressed: hasCues
                                  ? () => unawaited(controller.stepCue(-1))
                                  : null,
                              icon: Icon(
                                Icons.skip_previous_rounded,
                                size: 18,
                                color: hasCues
                                    ? tokens.mediaOverlayForeground
                                    : tokens.mediaOverlayTrack,
                              ),
                            ),
                            IconButton(
                              tooltip: '下一句',
                              style: compactIconStyle,
                              onPressed: hasCues
                                  ? () => unawaited(controller.stepCue(1))
                                  : null,
                              icon: Icon(
                                Icons.skip_next_rounded,
                                size: 18,
                                color: hasCues
                                    ? tokens.mediaOverlayForeground
                                    : tokens.mediaOverlayTrack,
                              ),
                            ),
                            if (hasCues) ...<Widget>[
                              InkWell(
                                borderRadius:
                                    BorderRadius.circular(tokens.pillRadius),
                                onTap: () {
                                  unawaited(controller.toggleSingleCueLoop());
                                  _revealControls();
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 5,
                                  ),
                                  child: Text(
                                    loopBadge.isEmpty
                                        ? '循环'
                                        : '循环 $loopBadge',
                                    style: TextStyle(
                                      color: uiState.cueLoopMode ==
                                              PlayerCueLoopMode.off
                                          ? tokens.mediaOverlayForeground
                                          : tokens.accentAcoustic,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              IconButton(
                                key: const ValueKey<String>(
                                  'fullscreen_sub_hide_btn',
                                ),
                                tooltip:
                                    uiState.isSubtitleHidden ? '显示字幕' : '隐藏字幕',
                                style: compactIconStyle,
                                onPressed: () {
                                  controller.toggleSubtitleHidden();
                                  _revealControls();
                                },
                                icon: EchoV6Icon(
                                  uiState.isSubtitleHidden
                                      ? EchoV6IconKind.eyeOff
                                      : EchoV6IconKind.eye,
                                  size: 16,
                                  color: tokens.mediaOverlayForeground,
                                ),
                              ),
                              InkWell(
                                key: const ValueKey<String>(
                                  'fullscreen_sub_mode_btn',
                                ),
                                borderRadius:
                                    BorderRadius.circular(tokens.pillRadius),
                                onTap: () {
                                  controller.cycleDisplayMode();
                                  _revealControls();
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 5,
                                  ),
                                  child: Text(
                                    modeLabel,
                                    style: TextStyle(
                                      color: tokens.mediaOverlayForeground,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                key: const ValueKey<String>(
                                  'fullscreen_bookmark_btn',
                                ),
                                tooltip: '收藏本句',
                                style: compactIconStyle,
                                onPressed: controller.toggleCurrentCueBookmark,
                                icon: EchoV6Icon(
                                  uiState.isCurrentCueBookmarked
                                      ? EchoV6IconKind.bookmarkOn
                                      : EchoV6IconKind.bookmark,
                                  size: 16,
                                  color: uiState.isCurrentCueBookmarked
                                      ? tokens.accentPrimary
                                      : tokens.mediaOverlayForeground,
                                ),
                              ),
                              IconButton(
                                key: const ValueKey<String>(
                                  'fullscreen_info_btn',
                                ),
                                tooltip: '单句精学',
                                style: compactIconStyle,
                                onPressed: () =>
                                    unawaited(_openSentenceStudySheet(uiState)),
                                icon: EchoV6Icon(
                                  EchoV6IconKind.info,
                                  size: 16,
                                  color: tokens.mediaOverlayForeground,
                                ),
                              ),
                            ],
                          ];
                          final trailing = <Widget>[
                            if (showTrailingEpisodes) ...<Widget>[
                              episodesButton,
                              const SizedBox(width: 4),
                            ],
                            ccButton,
                            const SizedBox(width: 4),
                            speedButton,
                            exitBtn,
                          ];
                          if (rowConstraints.maxWidth < 540) {
                            return SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: <Widget>[
                                  ...controls,
                                  const SizedBox(width: 8),
                                  ...trailing,
                                ],
                              ),
                            );
                          }
                          return Row(
                            children: <Widget>[
                              ...controls,
                              const Spacer(),
                              ...trailing,
                            ],
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWordPopover({
    required EchoStyleTokens tokens,
    required PlayerUiState uiState,
    required IntensivePlayerController controller,
    required bool isPhonePortrait,
    required double rightDrawerWidth,
    required double bottomOffset,
  }) {
    final word = uiState.popoverWord!;
    final cue = uiState.activeCue!;
    final isMismatch = uiState.launchRequest.isPrimaryLanguageMismatch;
    final speaker = ref.watch(pronunciationSpeakerProvider);
    final profileService = ref.watch(languageProfileServiceProvider);
    final activeLibraryId = ref.watch(playerActiveLibraryIdProvider);
    final ManualWordLookupView? view = isMismatch
        ? ManualWordLookupView(
            status: ManualWordLookupStatus.mismatch,
            lemma: word,
            studyLanguage: activeLibraryId,
          )
        : ref
            .watch(
              manualWordLookupProvider(
                (
                  studyLanguage: activeLibraryId,
                  surfaceWord: word,
                  isMismatch: isMismatch,
                ),
              ),
            )
            .when(
              data: (data) => data,
              loading: () => null,
              error: (_, __) => ManualWordLookupView(
                status: ManualWordLookupStatus.unavailable,
                lemma: word,
                studyLanguage: activeLibraryId,
                unavailableMessage: '当前学习语种离线词典暂不可用',
              ),
            );
    final isLoading = view == null;
    final isUnavailable = view?.isUnavailable ?? false;
    final languageCode = view?.studyLanguage.value ?? activeLibraryId.value;
    final displayLemma = view?.lemma ?? word;
    final displayCefr =
        (!isMismatch && !isUnavailable) ? view?.cefrLevel : null;
    final displayPos = view?.isFound == true
        ? view!.pos.trim()
        : (view?.isNotFound == true ? 'word' : '');
    final displayMeaning = isLoading
        ? '正在查询词典…'
        : view.isMismatch
            ? '主字幕语种与当前学习语库不匹配，已暂停词汇分析与新建闪卡'
            : view.isUnavailable
                ? (view.unavailableMessage ?? '当前学习语种离线词典暂不可用')
                : view.isFound
                    ? view.meaningPrimary
                    : '离线词库暂无详释';
    final ipaUk = view?.isFound == true ? view!.ipaUk.trim() : '';
    final ipaUs = view?.isFound == true ? view!.ipaUs.trim() : '';
    final meaningEn = view?.isFound == true ? view!.meaningEn.trim() : '';
    final canSaveFlashcard = !isLoading && !isMismatch && !isUnavailable;
    final savedFlashcard = !canSaveFlashcard
        ? false
        : (ref
                .watch(
                  wordFlashcardSavedProvider(
                    (languageCode: languageCode, lemma: displayLemma),
                  ),
                )
                .valueOrNull ??
            false);
    final palette =
        displayCefr != null ? EchoV6Palettes.cefrLevel(displayCefr.label) : null;

    final safePadding = MediaQuery.paddingOf(context);
    final stackObj = _overlayStackKey.currentContext?.findRenderObject();
    final fullSize = stackObj is RenderBox && stackObj.hasSize
        ? stackObj.size
        : MediaQuery.sizeOf(context);
    final viewportSize = Size(
      math.max(200.0, fullSize.width - rightDrawerWidth),
      fullSize.height,
    );
    final subObj = _subtitleBoxKey.currentContext?.findRenderObject();
    final fallbackAnchor = subObj is RenderBox && subObj.hasSize
        ? _rectInOverlayStack(subObj)
        : Rect.fromCenter(
            center: Offset(
              viewportSize.width / 2,
              math.max(80.0, viewportSize.height - bottomOffset),
            ),
            width: 80,
            height: 24,
          );
    final effectiveAnchor = _wordAnchorRect ?? fallbackAnchor!;
    final preferredWidth = (viewportSize.width - safePadding.left - safePadding.right - 24.0)
        .clamp(180.0, 300.0)
        .toDouble();
    final placement = computeAnchoredWordPopoverPlacement(
      anchorRect: effectiveAnchor,
      viewportSize: viewportSize,
      safePadding: safePadding,
      preferredWidth: preferredWidth,
      estimatedHeight: 196.0,
    );

    final card = Container(
      key: const ValueKey<String>('fullscreen_word_popover'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      color: tokens.bgSurface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  displayLemma,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (displayCefr != null && palette != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: palette.softBg,
                    borderRadius: BorderRadius.circular(tokens.pillRadius),
                  ),
                  child: Text(
                    displayCefr.label,
                    style: TextStyle(
                      color: palette.solid,
                      fontFamily: tokens.monoFontFamily,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              const SizedBox(width: 6),
              EchoNavButton.close(
                size: 28,
                iconSize: 13,
                onPressed: () {
                  controller.clearWordPopover();
                  _restartHideTimer();
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              EchoPillButton(
                label: ipaUk.isEmpty ? 'UK' : 'UK $ipaUk',
                compact: true,
                icon: EchoV6IconKind.vol,
                onTap: () => unawaited(
                  speaker.speak(displayLemma, accent: PronunciationAccent.uk),
                ),
              ),
              EchoPillButton(
                label: ipaUs.isEmpty ? 'US' : 'US $ipaUs',
                compact: true,
                icon: EchoV6IconKind.vol,
                onTap: () => unawaited(
                  speaker.speak(displayLemma, accent: PronunciationAccent.us),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    displayPos.isEmpty
                        ? displayMeaning
                        : '$displayPos $displayMeaning',
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                  if (meaningEn.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 3),
                    Text(
                      meaningEn,
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: Tooltip(
                  message: isMismatch
                      ? '主字幕语种与当前学习语库不匹配，已暂停新建闪卡'
                      : (isUnavailable ? (view?.unavailableMessage ?? '') : ''),
                  child: EchoPillButton(
                    key: const ValueKey<String>(
                      'fullscreen_add_word_flashcard_btn',
                    ),
                    label: isMismatch
                        ? '已暂停加入闪卡'
                        : isUnavailable
                            ? '词典暂不可用'
                            : (savedFlashcard ? '移出闪卡' : '+ 收入闪卡'),
                    primary: canSaveFlashcard && !savedFlashcard,
                    destructive: canSaveFlashcard && savedFlashcard,
                    expand: true,
                    onTap: !canSaveFlashcard
                        ? null
                        : () async {
                            if (profileService == null) return;
                            final res = savedFlashcard
                                ? await profileService.deleteWordFromFlashcard(
                                    languageCode: languageCode,
                                    lemma: displayLemma,
                                  )
                                : await saveManualWordFlashcard(
                                    profileService: profileService,
                                    view: view,
                                    contextSentence: cue.text,
                                    contextTrans: cue.translation,
                                    mediaId: uiState.launchRequest.mediaId,
                                    timestampMs: cue.startMs,
                                  );
                            if (res.isOk && mounted) {
                              ref.invalidate(
                                wordFlashcardSavedProvider(
                                  (
                                    languageCode: languageCode,
                                    lemma: displayLemma,
                                  ),
                                ),
                              );
                            }
                          },
                  ),
                ),
              ),
              const SizedBox(width: 8),
              EchoPillButton(
                label: '单句精学',
                onTap: () => unawaited(_openSentenceStudySheet(uiState)),
              ),
            ],
          ),
        ],
      ),
    );

    return Positioned(
      left: placement.left,
      top: placement.top,
      bottom: placement.bottom,
      width: placement.width,
      child: AnchoredWordPopoverFrame(
        placement: placement,
        child: card,
      ),
    );
  }

  Widget _buildSpeedPanel({
    required EchoStyleTokens tokens,
    required PlayerUiState uiState,
    required IntensivePlayerController controller,
    required bool isPhonePortrait,
  }) {
    final rate = uiState.playback.rate;
    final availableWidth = math.max(
      200.0,
      MediaQuery.sizeOf(context).width - 24.0,
    );
    final panel = Container(
      key: const ValueKey<String>('fullscreen_speed_panel'),
      width: isPhonePortrait ? double.infinity : math.min(310.0, availableWidth),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: isPhonePortrait
            ? BorderRadius.vertical(top: Radius.circular(tokens.sheetRadius))
            : BorderRadius.circular(tokens.cardRadius),
        border: Border.fromBorderSide(tokens.subtleBorderSide),
        boxShadow: tokens.cardShadows,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                '${rate.toStringAsFixed(2)}x',
                style: TextStyle(
                  color: _isTempSlowActive
                      ? tokens.accentAcoustic
                      : tokens.textPrimary,
                  fontFamily: tokens.monoFontFamily,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (_isTempSlowActive) ...<Widget>[
                const SizedBox(width: 6),
                Text(
                  '临时',
                  style: TextStyle(
                    color: tokens.accentAcoustic,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const Spacer(),
              EchoPillButton(
                label: '重置 1.0x',
                compact: true,
                onTap: () {
                  _gestureMachine.syncExternalRate(1.0);
                  unawaited(controller.setSpeed(1.0));
                },
              ),
              const SizedBox(width: 6),
              EchoNavButton.close(
                size: 28,
                iconSize: 13,
                onPressed: _closeAllPanels,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final preset in _speedPresets)
                EchoPillButton(
                  label: '${preset}x',
                  compact: true,
                  primary: (rate - preset).abs() < 0.01,
                  onTap: () {
                    _gestureMachine.syncExternalRate(preset);
                    unawaited(controller.setSpeed(preset));
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
          Slider(
            value: rate.clamp(0.5, 3.0),
            min: 0.5,
            max: 3.0,
            divisions: 50,
            onChanged: (next) {
              final snapped = ((next / 0.05).round() * 0.05).clamp(0.5, 3.0);
              _gestureMachine.syncExternalRate(snapped);
              unawaited(controller.setSpeed(snapped));
            },
          ),
          Text(
            '保持原声调（防变声）',
            style: TextStyle(color: tokens.textTertiary, fontSize: 11),
          ),
        ],
      ),
    );

    if (isPhonePortrait) {
      return Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: SafeArea(top: false, child: panel),
      );
    }
    return Positioned(
      right: 18,
      bottom: 68,
      child: panel,
    );
  }

  Widget _buildShortcutsPanel(EchoStyleTokens tokens) {
    const items = <(String, String)>[
      ('Space', '播放 / 暂停'),
      ('← / →', '上一句 / 下一句'),
      ('R', '单句循环切换'),
      ('M', '双语 / 仅学习语 / 盲听'),
      ('H', '隐藏 / 显示字幕'),
      ('V', '开始 / 停止跟读'),
      ('[ / ]', '倍速 −0.1x / +0.1x'),
      ('S', '字幕设置'),
      ('B / I', '收藏本句 / 单句精学'),
      ('Esc', '逐层退出浮层或全屏'),
    ];
    return Positioned(
      top: 56,
      right: 16,
      child: Container(
        key: const ValueKey<String>('fullscreen_shortcuts_panel'),
        width: 280,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          border: Border.fromBorderSide(tokens.subtleBorderSide),
          boxShadow: tokens.cardShadows,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            EchoModalHeader(
              title: '快捷键速查',
              centered: false,
              onClose: _closeAllPanels,
            ),
            const SizedBox(height: 8),
            for (final (key, desc) in items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.bgElevated,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.fromBorderSide(tokens.subtleBorderSide),
                      ),
                      child: Text(
                        key,
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontFamily: tokens.monoFontFamily,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        desc,
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSubtitleSettingsDrawer({
    required EchoStyleTokens tokens,
    required PlayerUiState uiState,
    required IntensivePlayerController controller,
    required SubtitleAppearancePrefs prefs,
    required bool docked,
    required bool isPhonePortrait,
  }) {
    final repo = ref.watch(playerSubtitleTrackFacadeProvider);
    final picker = ref.watch(localSubtitlePickerProvider);
    final autoPause = ref.watch(playerAutoPauseOnWordTapProvider);
    final packAvailability =
        ref.watch(playerBlindGlossPackAvailabilityProvider);
    final blindGlossAvailable = packAvailability.isAvailable;
    final blindGlossReason = blindGlossAvailable
        ? null
        : blindGlossUnavailableReasonText(
            packAvailability.unavailableReason ??
                ResourceUnavailableReason.packMissing,
          );

    void updatePrefs(SubtitleAppearancePrefs next) {
      ref.read(subtitleAppearancePrefsProvider.notifier).state = next;
    }

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: EchoModalHeader(
            title: '字幕设置',
            centered: false,
            onClose: _closeAllPanels,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: EchoSegmentedControl<int>(
            value: _subtitleSettingsTab,
            options: const <EchoSegmentOption<int>>[
              EchoSegmentOption<int>(value: 0, label: '外观与显示'),
              EchoSegmentOption<int>(value: 1, label: '轨道与同步'),
            ],
            onChanged: (idx) => setState(() => _subtitleSettingsTab = idx),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _subtitleSettingsTab == 0
              ? SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const EchoSectionHeader(title: '显示模式'),
                      EchoSegmentedControl<PlayerSubtitleDisplayMode>(
                        value: uiState.displayMode,
                        options: const <EchoSegmentOption<
                            PlayerSubtitleDisplayMode>>[
                          EchoSegmentOption(
                            value: PlayerSubtitleDisplayMode.bilingual,
                            label: '双语',
                          ),
                          EchoSegmentOption(
                            value: PlayerSubtitleDisplayMode.targetOnly,
                            label: '仅学习语',
                          ),
                          EchoSegmentOption(
                            value: PlayerSubtitleDisplayMode.blind,
                            label: '盲听',
                          ),
                        ],
                        onChanged: (mode) {
                          while (ref
                                  .read(
                                    intensivePlayerControllerProvider(
                                      widget.request,
                                    ),
                                  )
                                  .displayMode !=
                              mode) {
                            controller.cycleDisplayMode();
                          }
                        },
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('隐藏字幕'),
                        value: uiState.isSubtitleHidden,
                        onChanged: (_) => controller.toggleSubtitleHidden(),
                      ),
                      const SizedBox(height: 10),
                      EchoSectionHeader(
                        title: '字幕大小（${(prefs.fontScale * 100).round()}%）',
                      ),
                      Slider(
                        value: prefs.fontScale,
                        min: 0.8,
                        max: 1.5,
                        divisions: 14,
                        onChanged: (v) =>
                            updatePrefs(prefs.copyWith(fontScale: v)),
                      ),
                      const SizedBox(height: 10),
                      const EchoSectionHeader(title: '背景衬底'),
                      EchoSegmentedControl<SubtitleBackdropStyle>(
                        value: prefs.backdropStyle,
                        options: const <EchoSegmentOption<
                            SubtitleBackdropStyle>>[
                          EchoSegmentOption(
                            value: SubtitleBackdropStyle.shadow,
                            label: '无底描边',
                          ),
                          EchoSegmentOption(
                            value: SubtitleBackdropStyle.pill,
                            label: '半透胶囊',
                          ),
                          EchoSegmentOption(
                            value: SubtitleBackdropStyle.band,
                            label: '柔暗底带',
                          ),
                        ],
                        onChanged: (style) =>
                            updatePrefs(prefs.copyWith(backdropStyle: style)),
                      ),
                      const SizedBox(height: 8),
                      EchoSectionHeader(
                        title:
                            '背景不透明度（${(prefs.backdropOpacity * 100).round()}%）',
                      ),
                      Slider(
                        value: prefs.backdropOpacity,
                        min: 0.0,
                        max: 0.95,
                        divisions: 19,
                        onChanged: (v) =>
                            updatePrefs(prefs.copyWith(backdropOpacity: v)),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('CEFR 生词高亮'),
                        value: ref
                            .watch(vocabRecognitionPrefsProvider)
                            .highlightUnfamiliar,
                        onChanged: (v) {
                          final current =
                              ref.read(vocabRecognitionPrefsProvider);
                          ref
                              .read(vocabRecognitionPrefsProvider.notifier)
                              .state = current.copyWith(highlightUnfamiliar: v);
                          updatePrefs(prefs.copyWith(highlightVocab: v));
                        },
                      ),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('盲听仅透出生词'),
                        value: ref
                            .watch(vocabRecognitionPrefsProvider)
                            .blindRevealUnfamiliarOnly,
                        onChanged: (v) {
                          final current =
                              ref.read(vocabRecognitionPrefsProvider);
                          ref
                              .read(vocabRecognitionPrefsProvider.notifier)
                              .state = current.copyWith(
                            blindRevealUnfamiliarOnly: v,
                          );
                          updatePrefs(prefs.copyWith(blindRevealUnfamiliar: v));
                        },
                      ),
                      SwitchListTile(
                        key: const ValueKey<String>(
                          'player_blind_show_gloss_switch',
                        ),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('盲听显示极简释义'),
                        subtitle: blindGlossReason == null
                            ? null
                            : Text(
                                blindGlossReason,
                                key: const ValueKey<String>(
                                  'player_blind_show_gloss_reason',
                                ),
                                style: TextStyle(
                                  color: tokens.textSecondary,
                                  fontSize: 11.5,
                                ),
                              ),
                        value: blindGlossAvailable && prefs.blindShowGloss,
                        onChanged: blindGlossAvailable
                            ? (v) {
                                updatePrefs(prefs.copyWith(blindShowGloss: v));
                                ref
                                    .read(
                                      playerOnBlindGlossEnabledChangedProvider,
                                    )
                                    ?.call(v);
                              }
                            : null,
                      ),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('点词自动暂停播放'),
                        value: autoPause,
                        onChanged: (v) => ref
                            .read(playerAutoPauseOnWordTapProvider.notifier)
                            .state = v,
                      ),
                      const SizedBox(height: 10),
                      EchoPillButton(
                        label: '恢复默认外观',
                        expand: true,
                        onTap: () =>
                            updatePrefs(const SubtitleAppearancePrefs()),
                      ),
                    ],
                  ),
                )
              : (repo == null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          '当前环境未挂载字幕仓库',
                          style: TextStyle(color: tokens.textSecondary),
                        ),
                      ),
                    )
                  : UnifiedTrackManagerHost(
                      mediaId: uiState.launchRequest.mediaId,
                      title: uiState.launchRequest.title,
                      sourceScheme: uiState.launchRequest.sourceScheme,
                      sourceUri: uiState.launchRequest.sourceUri,
                      httpHeaders: uiState.launchRequest.httpHeaders,
                      repository: repo,
                      pickLocalSubtitle: picker,
                      audioController: ref
                          .read(
                            intensivePlayerControllerProvider(widget.request)
                                .notifier,
                          )
                          .audioTrackController,
                      isSeriesEpisode: uiState.launchRequest.isSeriesEpisode,
                      embeddedInDrawer: true,
                      onTrackUpdated: (aligned) =>
                          unawaited(_applyAlignedTrack(aligned)),
                    )),
        ),
      ],
    );

    if (docked) {
      return Positioned(
        top: 0,
        right: 0,
        bottom: 0,
        width: 348,
        child: Material(
          key: const ValueKey<String>('fullscreen_subtitle_drawer'),
          color: tokens.bgSurface,
          shape: Border(left: tokens.subtleBorderSide),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(left: false, child: body),
        ),
      );
    }

    if (isPhonePortrait) {
      return Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        height: MediaQuery.sizeOf(context).height * 0.68,
        child: Material(
          key: const ValueKey<String>('fullscreen_subtitle_drawer'),
          color: tokens.bgSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(tokens.sheetRadius),
            ),
            side: tokens.subtleBorderSide,
          ),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(top: false, child: body),
        ),
      );
    }

    return Positioned(
      top: 0,
      right: 0,
      bottom: 0,
      width: math.min(
        340.0,
        math.max(220.0, MediaQuery.sizeOf(context).width - 24.0),
      ),
      child: Material(
        key: const ValueKey<String>('fullscreen_subtitle_drawer'),
        color: tokens.bgSurface,
        shape: Border(left: tokens.subtleBorderSide),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(left: false, child: body),
      ),
    );
  }

  /// Pure-overlay episode selector (ADR-0012):
  /// - Desktop, iPad landscape, iPhone landscape -> right overlay drawer
  ///   (`min(332px, width * 0.48)`) + light scrim, NEVER pushes player layout.
  /// - iPhone portrait -> bottom rounded sheet (`66%` height) + grab handle.
  List<Widget> _buildEpisodesOverlay({
    required EchoStyleTokens tokens,
    required PlayerUiState uiState,
    required Size size,
    required bool isPhonePortrait,
  }) {
    final selector = PlayerEpisodeSelectorPanel(
      seriesTitle: uiState.launchRequest.seriesTitle ?? '选集',
      episodes: uiState.launchRequest.seriesEpisodes,
      currentMediaId: uiState.launchRequest.mediaId,
      isPlaying: uiState.playback.isPlaying,
      showGrabHandle: isPhonePortrait,
      onClose: _closeAllPanels,
      onSelectEpisode: (episodeId) {
        widget.onSelectEpisode?.call(episodeId);
      },
    );

    final scrim = Positioned.fill(
      child: GestureDetector(
        key: const ValueKey<String>('fullscreen_episodes_scrim'),
        behavior: HitTestBehavior.opaque,
        onTap: _closeAllPanels,
        child: ColoredBox(
          color: tokens.overlayScrim.withValues(alpha: 0.34),
        ),
      ),
    );

    if (isPhonePortrait) {
      return <Widget>[
        scrim,
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: size.height * 0.66,
          child: Material(
            key: const ValueKey<String>('fullscreen_episodes_sheet'),
            color: tokens.bgSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(tokens.sheetRadius),
              ),
              side: tokens.subtleBorderSide,
            ),
            clipBehavior: Clip.antiAlias,
            child: SafeArea(top: false, child: selector),
          ),
        ),
      ];
    }

    final drawerWidth = math.min(332.0, math.max(220.0, size.width * 0.48));
    return <Widget>[
      scrim,
      Positioned(
        top: 0,
        right: 0,
        bottom: 0,
        width: drawerWidth,
        child: Material(
          key: const ValueKey<String>('fullscreen_episodes_drawer'),
          color: tokens.bgSurface,
          shape: Border(left: tokens.subtleBorderSide),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(left: false, child: selector),
        ),
      ),
    ];
  }

  static String _fmtDuration(Duration d) {
    final totalSec = math.max(0, d.inSeconds);
    final m = (totalSec ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}


