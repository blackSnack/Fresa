import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPage;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/echo_core_style_test_kit.dart';

/// Lifecycle & route-identity recorder attached to an [EchoNavPage] slot body.
final class _SlotLifecycleProbe {
  int initStateCount = 0;
  int didUpdateWidgetCount = 0;
  int disposeCount = 0;
  final List<Route<dynamic>?> observedRoutes = <Route<dynamic>?>[];
  final List<String> renderedLabels = <String>[];

  Route<dynamic>? get firstRoute =>
      observedRoutes.isEmpty ? null : observedRoutes.first;
  Route<dynamic>? get latestRoute =>
      observedRoutes.isEmpty ? null : observedRoutes.last;
}

class _ProbedSlotBody extends StatefulWidget {
  const _ProbedSlotBody({
    required this.probe,
    required this.label,
    this.canPop = true,
  });

  final _SlotLifecycleProbe probe;
  final String label;
  final bool canPop;

  @override
  State<_ProbedSlotBody> createState() => _ProbedSlotBodyState();
}

class _ProbedSlotBodyState extends State<_ProbedSlotBody> {
  int _localCounter = 0;
  bool _recordedRoute = false;

  @override
  void initState() {
    super.initState();
    widget.probe.initStateCount++;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_recordedRoute) {
      _recordedRoute = true;
      widget.probe.observedRoutes.add(ModalRoute.of(context));
    }
  }

  @override
  void didUpdateWidget(covariant _ProbedSlotBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    widget.probe.didUpdateWidgetCount++;
  }

  @override
  void dispose() {
    widget.probe.disposeCount++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    widget.probe.renderedLabels.add(widget.label);
    return PopScope(
      canPop: widget.canPop,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(widget.label),
            Text('LOCAL_COUNT:$_localCounter'),
            InkWell(
              key: const ValueKey<String>('slot_increment_btn'),
              onTap: () => setState(() => _localCounter++),
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Text('INC'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SlotContractHarness extends StatefulWidget {
  const _SlotContractHarness({
    super.key,
    required this.rootProbe,
    required this.topProbe,
    required this.initialTopKey,
    required this.initialTopLabel,
    this.onPopLog,
  });

  final _SlotLifecycleProbe rootProbe;
  final _SlotLifecycleProbe topProbe;
  final LocalKey initialTopKey;
  final String initialTopLabel;
  final List<String>? onPopLog;

  @override
  State<_SlotContractHarness> createState() => _SlotContractHarnessState();
}

class _SlotContractHarnessState extends State<_SlotContractHarness> {
  bool _hasTop = true;
  late LocalKey _topKey = widget.initialTopKey;
  late String _topLabel = widget.initialTopLabel;
  bool _topCanPop = true;
  String _rootLabel = 'ROOT_V1';
  String _popTag = 'pop_v1';

  void updateTopInPlace({
    required String label,
    bool? canPop,
    String? popTag,
  }) {
    setState(() {
      _topLabel = label;
      if (canPop != null) _topCanPop = canPop;
      if (popTag != null) _popTag = popTag;
    });
  }

  void replaceTopWithNewKey({
    required LocalKey newKey,
    required String label,
  }) {
    setState(() {
      _topKey = newKey;
      _topLabel = label;
    });
  }

  void updateRootInPlace(String label) {
    setState(() => _rootLabel = label);
  }

  @override
  Widget build(BuildContext context) {
    final activePopTag = _popTag;
    final pages = <EchoNavPage>[
      EchoNavPage(
        key: const ValueKey<String>('root_slot'),
        name: '/root',
        child: _ProbedSlotBody(
          probe: widget.rootProbe,
          label: _rootLabel,
        ),
      ),
      if (_hasTop)
        EchoNavPage(
          key: _topKey,
          name: '/player/$_topLabel',
          onPop: () {
            widget.onPopLog?.add(activePopTag);
            setState(() => _hasTop = false);
          },
          child: _ProbedSlotBody(
            probe: widget.topProbe,
            label: _topLabel,
            canPop: _topCanPop,
          ),
        ),
    ];

    return EchoNavigationStack(pages: pages);
  }
}

void main() {
  group('EchoNavigationStack same-slot in-place update contract (#316)', () {
    for (final target in const <({
      String label,
      DeviceClass deviceClass,
      Size size,
    })>[
      (
        label: 'iOS phone portrait',
        deviceClass: EchoTestDeviceClasses.iosPhonePortrait,
        size: Size(390, 844),
      ),
      (
        label: 'iPadOS landscape',
        deviceClass: EchoTestDeviceClasses.iosTabletLandscape,
        size: Size(1024, 768),
      ),
    ]) {
      testWidgets(
        '${target.label}: updating top EchoNavPage with same key keeps route identity unchanged, disposeCount == 0, and renders updated child dynamically',
        (tester) async {
          tester.view.physicalSize = target.size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final rootProbe = _SlotLifecycleProbe();
          final topProbe = _SlotLifecycleProbe();
          final harnessKey = GlobalKey<_SlotContractHarnessState>();

          await tester.pumpWidget(
            EchoTestApp(
              deviceClass: target.deviceClass,
              viewportSize: target.size,
              child: _SlotContractHarness(
                key: harnessKey,
                rootProbe: rootProbe,
                topProbe: topProbe,
                initialTopKey: const ValueKey<String>('player_slot'),
                initialTopLabel: 'EPISODE_1',
              ),
            ),
          );
          await tester.pumpAndSettle();

          final routeBefore = topProbe.latestRoute;
          expect(routeBefore, isNotNull);
          expect(routeBefore!.settings, isA<CupertinoPage<void>>());
          expect(topProbe.initStateCount, 1);
          expect(topProbe.disposeCount, 0);
          expect(find.text('EPISODE_1'), findsOneWidget);

          // Mutate local state inside the mounted slot via InkWell (also exercises NoSplash).
          await tester.tap(
            find.byKey(const ValueKey<String>('slot_increment_btn')),
          );
          await tester.pumpAndSettle();
          expect(find.text('LOCAL_COUNT:1'), findsOneWidget);

          // Update top EchoNavPage child/props while preserving the exact same slot key.
          harnessKey.currentState!.updateTopInPlace(label: 'EPISODE_2');
          await tester.pump();
          // Pump well past CupertinoPageTransition duration (~400-500ms) to prove
          // no delayed transition-end dispose() occurs.
          await tester.pump(const Duration(milliseconds: 600));
          await tester.pumpAndSettle();

          harnessKey.currentState!.updateTopInPlace(label: 'EPISODE_3');
          await tester.pump(const Duration(milliseconds: 600));
          await tester.pumpAndSettle();

          final routeAfter = topProbe.latestRoute;
          final routeIdentityUnchanged = identical(routeBefore, routeAfter);

          expect(routeIdentityUnchanged, isTrue);
          expect(topProbe.initStateCount, 1);
          expect(topProbe.didUpdateWidgetCount, greaterThanOrEqualTo(2));
          expect(topProbe.disposeCount, 0);
          expect(find.text('EPISODE_3'), findsOneWidget);
          expect(find.text('EPISODE_1'), findsNothing);
          expect(find.text('LOCAL_COUNT:1'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'iOS contrast: changing top EchoNavPage key pushes a new CupertinoPageRoute and disposes the previous slot cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final rootProbe = _SlotLifecycleProbe();
        final topProbe = _SlotLifecycleProbe();
        final harnessKey = GlobalKey<_SlotContractHarnessState>();

        await tester.pumpWidget(
          EchoTestApp(
            deviceClass: EchoTestDeviceClasses.iosPhonePortrait,
            viewportSize: const Size(390, 844),
            child: _SlotContractHarness(
              key: harnessKey,
              rootProbe: rootProbe,
              topProbe: topProbe,
              initialTopKey: const ValueKey<String>('player_slot_v1'),
              initialTopLabel: 'SLOT_A',
            ),
          ),
        );
        await tester.pumpAndSettle();

        final routeBefore = topProbe.latestRoute;
        expect(routeBefore, isNotNull);
        expect(routeBefore!.settings, isA<CupertinoPage<void>>());
        expect(topProbe.initStateCount, 1);
        expect(topProbe.disposeCount, 0);

        harnessKey.currentState!.replaceTopWithNewKey(
          newKey: const ValueKey<String>('player_slot_v2'),
          label: 'SLOT_B',
        );
        await tester.pumpAndSettle();

        final routeAfter = topProbe.latestRoute;
        final routeIdentityUnchanged = identical(routeBefore, routeAfter);

        expect(routeIdentityUnchanged, isFalse);
        expect(routeAfter!.settings, isA<CupertinoPage<void>>());
        expect(topProbe.initStateCount, 2);
        expect(topProbe.disposeCount, 1);
        expect(find.text('SLOT_B'), findsOneWidget);
        expect(find.text('SLOT_A'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'desktop instant page also preserves route identity on same-key update and disposes cleanly on key change',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final rootProbe = _SlotLifecycleProbe();
        final topProbe = _SlotLifecycleProbe();
        final harnessKey = GlobalKey<_SlotContractHarnessState>();

        await tester.pumpWidget(
          EchoTestApp(
            deviceClass: EchoTestDeviceClasses.windowsDesktop,
            viewportSize: const Size(1280, 720),
            child: _SlotContractHarness(
              key: harnessKey,
              rootProbe: rootProbe,
              topProbe: topProbe,
              initialTopKey: const ValueKey<String>('desktop_slot'),
              initialTopLabel: 'DESKTOP_V1',
            ),
          ),
        );
        await tester.pumpAndSettle();

        final routeBefore = topProbe.latestRoute;
        expect(routeBefore, isNotNull);
        expect(routeBefore!.settings, isNot(isA<CupertinoPage<void>>()));

        harnessKey.currentState!.updateTopInPlace(label: 'DESKTOP_V2');
        await tester.pumpAndSettle();

        expect(identical(routeBefore, topProbe.latestRoute), isTrue);
        expect(topProbe.initStateCount, 1);
        expect(topProbe.disposeCount, 0);
        expect(find.text('DESKTOP_V2'), findsOneWidget);

        harnessKey.currentState!.replaceTopWithNewKey(
          newKey: const ValueKey<String>('desktop_slot_v2'),
          label: 'DESKTOP_V3',
        );
        await tester.pumpAndSettle();

        expect(identical(routeBefore, topProbe.latestRoute), isFalse);
        expect(topProbe.initStateCount, 2);
        expect(topProbe.disposeCount, 1);
        expect(find.text('DESKTOP_V3'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'iOS post-in-place-update preserves cancel rebound, PopScope blocking, left-edge swipe pop with latest onPop, and root-page guard',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final rootProbe = _SlotLifecycleProbe();
        final topProbe = _SlotLifecycleProbe();
        final pops = <String>[];
        final harnessKey = GlobalKey<_SlotContractHarnessState>();

        await tester.pumpWidget(
          EchoTestApp(
            deviceClass: EchoTestDeviceClasses.iosPhonePortrait,
            viewportSize: const Size(390, 844),
            child: _SlotContractHarness(
              key: harnessKey,
              rootProbe: rootProbe,
              topProbe: topProbe,
              initialTopKey: const ValueKey<String>('player_slot'),
              initialTopLabel: 'CLIP_1',
              onPopLog: pops,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final topRouteBefore = topProbe.latestRoute;
        final rootRouteBefore = rootProbe.latestRoute;

        // 1) In-place update with new label & updated onPop tag.
        harnessKey.currentState!.updateTopInPlace(
          label: 'CLIP_2',
          popTag: 'pop_v2',
        );
        await tester.pumpAndSettle();
        expect(identical(topRouteBefore, topProbe.latestRoute), isTrue);
        expect(topProbe.disposeCount, 0);

        // 2) Short cancelled left-edge swipe rebounds without disposing or popping.
        final gesture = await tester.startGesture(const Offset(4, 300));
        await gesture.moveBy(const Offset(40, 0));
        await tester.pump();
        await gesture.moveBy(const Offset(40, 0));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();

        expect(find.text('CLIP_2'), findsOneWidget);
        expect(pops, isEmpty);
        expect(topProbe.disposeCount, 0);
        expect(identical(topRouteBefore, topProbe.latestRoute), isTrue);

        // 3) Dynamically enable PopScope(canPop: false) via same-slot update.
        harnessKey.currentState!.updateTopInPlace(
          label: 'CLIP_2_LOCKED',
          canPop: false,
          popTag: 'pop_v3',
        );
        await tester.pumpAndSettle();
        expect(identical(topRouteBefore, topProbe.latestRoute), isTrue);
        expect(topProbe.disposeCount, 0);

        await tester.dragFrom(const Offset(4, 300), const Offset(280, 0));
        await tester.pumpAndSettle();
        expect(find.text('CLIP_2_LOCKED'), findsOneWidget);
        expect(pops, isEmpty);
        expect(topProbe.disposeCount, 0);

        // 4) Dynamically re-enable PopScope(canPop: true) via same-slot update,
        // then complete a left-edge back swipe and verify latest onPop fires.
        harnessKey.currentState!.updateTopInPlace(
          label: 'CLIP_2_UNLOCKED',
          canPop: true,
          popTag: 'pop_v4',
        );
        await tester.pumpAndSettle();
        expect(identical(topRouteBefore, topProbe.latestRoute), isTrue);
        expect(topProbe.disposeCount, 0);

        await tester.dragFrom(const Offset(4, 300), const Offset(280, 0));
        await tester.pumpAndSettle();

        expect(find.text('ROOT_V1'), findsOneWidget);
        expect(pops, <String>['pop_v4']);
        expect(topProbe.disposeCount, 1);

        // 5) Root-page guard: in-place root update + edge swipe never pops/disposes root.
        harnessKey.currentState!.updateRootInPlace('ROOT_V2');
        await tester.pumpAndSettle();
        expect(identical(rootRouteBefore, rootProbe.latestRoute), isTrue);
        expect(rootProbe.disposeCount, 0);

        await tester.dragFrom(const Offset(4, 300), const Offset(280, 0));
        await tester.pumpAndSettle();

        expect(find.text('ROOT_V2'), findsOneWidget);
        expect(rootProbe.disposeCount, 0);
        expect(identical(rootRouteBefore, rootProbe.latestRoute), isTrue);
        expect(pops, <String>['pop_v4']);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
