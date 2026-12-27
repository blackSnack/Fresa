import 'package:core_foundation/core_foundation.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPage;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'echo_device_class_scope.dart';
import 'echo_style_tokens.dart';

/// Declarative route entry hosted inside [EchoNavigationStack].
@immutable
final class EchoNavPage {
  const EchoNavPage({
    required this.key,
    required this.name,
    required this.child,
    this.onPop,
  });

  /// Stable key identifying this page across stack updates.
  final LocalKey key;

  /// Route name used for diagnostics and navigation observers.
  final String name;

  /// Page body rendered on top of an opaque [EchoStyleTokens.bgCanvas] surface.
  final Widget child;

  /// Invoked once when the user pops this page via platform navigation
  /// (for example, iOS/iPadOS left-edge interactive swipe back).
  ///
  /// Not invoked when the caller removes this page declaratively via state
  /// changes (for example, tapping the page's back button).
  final VoidCallback? onPop;
}

/// Shared navigation stack host reusing stock Flutter [Navigator] +
/// [CupertinoPage] so iOS and iPadOS get native left-edge interactive back/pop
/// (with real parallax transition, cancel bounce-back, notch-safe edge width,
/// root-no-pop protection, and [PopScope] conflict guards) without duplicating
/// gesture logic in individual feature pages.
///
/// On desktop targets (`windows` / `macos`), transitions are instant with no
/// edge-swipe gesture recognizer (ADR-0005).
class EchoNavigationStack extends StatefulWidget {
  const EchoNavigationStack({
    super.key,
    required this.pages,
  }) : assert(pages.length > 0, 'EchoNavigationStack requires at least 1 page');

  final List<EchoNavPage> pages;

  @override
  State<EchoNavigationStack> createState() => _EchoNavigationStackState();
}

class _EchoNavigationStackState extends State<EchoNavigationStack> {
  final Set<LocalKey> _dispatchedPopKeys = <LocalKey>{};

  @override
  void didUpdateWidget(covariant EchoNavigationStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    final activeKeys = widget.pages.map((p) => p.key).toSet();
    _dispatchedPopKeys.removeWhere((k) => !activeKeys.contains(k));
  }

  void _handleDidRemovePage(Page<Object?> removedPage) {
    final removedKey = removedPage.key;
    if (removedKey is! LocalKey) return;
    if (widget.pages.length <= 1) return;

    final top = widget.pages.last;
    if (top.key != removedKey) {
      // Declarative removal (back button / library switch / reset) — the
      // caller's state already reflects this pop.
      return;
    }
    final onPop = top.onPop;
    if (onPop == null) return;
    if (!_dispatchedPopKeys.add(removedKey)) return;

    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        onPop();
      });
    } else {
      onPop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final deviceClass = EchoDeviceClassScope.of(context);
    final useCupertino = deviceClass.os == HostOperatingSystem.ios;

    final routePages = <Page<void>>[
      for (final entry in widget.pages)
        useCupertino
            ? CupertinoPage<void>(
                key: entry.key,
                name: entry.name,
                child: Material(
                  color: tokens.bgCanvas,
                  child: entry.child,
                ),
              )
            : _EchoInstantPage<void>(
                key: entry.key,
                name: entry.name,
                child: Material(
                  color: tokens.bgCanvas,
                  child: entry.child,
                ),
              ),
    ];

    return HeroControllerScope.none(
      child: Navigator(
        pages: routePages,
        onDidRemovePage: _handleDidRemovePage,
      ),
    );
  }
}

/// Zero-duration, non-gesture route page used on desktop platforms so tab
/// subpage switches stay crisp and never trigger accidental edge-swipe pops.
final class _EchoInstantPage<T> extends Page<T> {
  const _EchoInstantPage({
    required LocalKey key,
    required String name,
    required this.child,
  }) : super(key: key, name: name);

  final Widget child;

  @override
  Route<T> createRoute(BuildContext context) {
    return _PageBasedEchoInstantPageRoute<T>(page: this);
  }
}

/// Page-backed instant route that always reads the latest [_EchoInstantPage.child]
/// from [settings] so parent `setState` updates propagate cleanly.
final class _PageBasedEchoInstantPageRoute<T> extends PageRoute<T> {
  _PageBasedEchoInstantPageRoute({required _EchoInstantPage<T> page})
      : super(settings: page);

  _EchoInstantPage<T> get _page => settings as _EchoInstantPage<T>;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return _page.child;
  }
}
