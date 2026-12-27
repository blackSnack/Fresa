import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrapApp({
  required DeviceClass deviceClass,
  required Widget child,
  EdgeInsets padding = EdgeInsets.zero,
  TextScaler textScaler = TextScaler.noScaling,
}) {
  final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
  return EchoDeviceClassScope(
    deviceClass: deviceClass,
    child: MaterialApp(
      theme: buildEchoTheme(tokens, Brightness.light).copyWith(
        splashFactory: NoSplash.splashFactory,
      ),
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 844),
          padding: padding,
          textScaler: textScaler,
        ),
        child: Scaffold(body: child),
      ),
    ),
  );
}

const DeviceClass _iosPhone = DeviceClass(
  os: HostOperatingSystem.ios,
  formFactor: DeviceFormFactor.phone,
  orientation: ScreenOrientation.portrait,
);

const DeviceClass _iosPadLandscape = DeviceClass(
  os: HostOperatingSystem.ios,
  formFactor: DeviceFormFactor.tablet,
  orientation: ScreenOrientation.landscape,
);

const DeviceClass _winDesktop = DeviceClass(
  os: HostOperatingSystem.windows,
  formFactor: DeviceFormFactor.desktop,
  orientation: ScreenOrientation.landscape,
);

class _TestStackHost extends StatefulWidget {
  const _TestStackHost({
    required this.initialDepth,
    this.blockTopPop = false,
    this.onPopLog,
    this.topBuilder,
  });

  final int initialDepth;
  final bool blockTopPop;
  final List<String>? onPopLog;
  final WidgetBuilder? topBuilder;

  @override
  State<_TestStackHost> createState() => _TestStackHostState();
}

class _TestStackHostState extends State<_TestStackHost> {
  late int _depth = widget.initialDepth;

  void _popTo(int targetDepth, String poppedLabel) {
    widget.onPopLog?.add(poppedLabel);
    setState(() => _depth = targetDepth);
  }

  @override
  Widget build(BuildContext context) {
    final pages = <EchoNavPage>[
      const EchoNavPage(
        key: ValueKey<String>('p1'),
        name: '/p1',
        child: Center(child: Text('PAGE_1')),
      ),
      if (_depth >= 2)
        EchoNavPage(
          key: const ValueKey<String>('p2'),
          name: '/p2',
          onPop: () => _popTo(1, 'p2'),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Text('PAGE_2'),
                TextButton(
                  key: const ValueKey<String>('btn_back_p2'),
                  onPressed: () => setState(() => _depth = 1),
                  child: const Text('BACK'),
                ),
              ],
            ),
          ),
        ),
      if (_depth >= 3)
        EchoNavPage(
          key: const ValueKey<String>('p3'),
          name: '/p3',
          onPop: () => _popTo(2, 'p3'),
          child: PopScope(
            canPop: !widget.blockTopPop,
            child: widget.topBuilder?.call(context) ??
                const Center(child: Text('PAGE_3')),
          ),
        ),
    ];

    return EchoNavigationStack(pages: pages);
  }
}

void main() {
  group('EchoNavigationStack (#267)', () {
    testWidgets('iOS left-edge swipe pops consecutively and stops at root',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final pops = <String>[];
      await tester.pumpWidget(
        _wrapApp(
          deviceClass: _iosPhone,
          child: _TestStackHost(initialDepth: 3, onPopLog: pops),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('PAGE_3'), findsOneWidget);

      // Swipe from left edge (>50% width) pops p3 -> p2.
      await tester.dragFrom(const Offset(4, 300), const Offset(280, 0));
      await tester.pumpAndSettle();
      expect(find.text('PAGE_2'), findsOneWidget);
      expect(pops, <String>['p3']);

      // Consecutive left-edge swipe pops p2 -> p1.
      await tester.dragFrom(const Offset(4, 300), const Offset(280, 0));
      await tester.pumpAndSettle();
      expect(find.text('PAGE_1'), findsOneWidget);
      expect(pops, <String>['p3', 'p2']);

      // Root page ignores further left-edge swipes.
      await tester.dragFrom(const Offset(4, 300), const Offset(280, 0));
      await tester.pumpAndSettle();
      expect(find.text('PAGE_1'), findsOneWidget);
      expect(pops, <String>['p3', 'p2']);
    });

    testWidgets('iPadOS landscape also supports native left-edge swipe pop',
        (tester) async {
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final pops = <String>[];
      await tester.pumpWidget(
        _wrapApp(
          deviceClass: _iosPadLandscape,
          child: _TestStackHost(initialDepth: 2, onPopLog: pops),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('PAGE_2'), findsOneWidget);

      await tester.dragFrom(const Offset(5, 300), const Offset(600, 0));
      await tester.pumpAndSettle();
      expect(find.text('PAGE_1'), findsOneWidget);
      expect(pops, <String>['p2']);
    });

    testWidgets('iOS cancelled left-edge swipe keeps current page mounted',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final pops = <String>[];
      await tester.pumpWidget(
        _wrapApp(
          deviceClass: _iosPhone,
          child: _TestStackHost(initialDepth: 2, onPopLog: pops),
        ),
      );
      await tester.pumpAndSettle();

      // Short drag (<50% width, low velocity) cancels back to PAGE_2.
      final gesture = await tester.startGesture(const Offset(4, 300));
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.text('PAGE_2'), findsOneWidget);
      expect(pops, isEmpty);
    });

    testWidgets('PopScope(canPop: false) blocks iOS edge-swipe pop',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final pops = <String>[];
      await tester.pumpWidget(
        _wrapApp(
          deviceClass: _iosPhone,
          child: _TestStackHost(
            initialDepth: 3,
            blockTopPop: true,
            onPopLog: pops,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.dragFrom(const Offset(4, 300), const Offset(280, 0));
      await tester.pumpAndSettle();
      expect(find.text('PAGE_3'), findsOneWidget);
      expect(pops, isEmpty);
    });

    testWidgets('Windows desktop ignores edge-swipe pop', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final pops = <String>[];
      await tester.pumpWidget(
        _wrapApp(
          deviceClass: _winDesktop,
          child: _TestStackHost(initialDepth: 2, onPopLog: pops),
        ),
      );
      await tester.pumpAndSettle();

      await tester.dragFrom(const Offset(4, 300), const Offset(280, 0));
      await tester.pumpAndSettle();
      expect(find.text('PAGE_2'), findsOneWidget);
      expect(pops, isEmpty);

      // Declarative button removal does not double-invoke onPop.
      await tester.tap(find.byKey(const ValueKey<String>('btn_back_p2')));
      await tester.pumpAndSettle();
      expect(find.text('PAGE_1'), findsOneWidget);
      expect(pops, isEmpty);
    });

    testWidgets('mid-screen TabBarView swipe switches tabs instead of popping',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final pops = <String>[];
      await tester.pumpWidget(
        _wrapApp(
          deviceClass: _iosPhone,
          child: _TestStackHost(
            initialDepth: 3,
            onPopLog: pops,
            topBuilder: (_) => const DefaultTabController(
              length: 2,
              initialIndex: 1,
              child: TabBarView(
                children: <Widget>[
                  Center(child: Text('TAB_0')),
                  Center(child: Text('TAB_1')),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('TAB_1'), findsOneWidget);

      await tester.dragFrom(const Offset(200, 300), const Offset(200, 0));
      await tester.pumpAndSettle();
      expect(find.text('TAB_0'), findsOneWidget);
      expect(pops, isEmpty);
    });

    testWidgets('right-to-left swipe never pops or navigates forward',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final pops = <String>[];
      await tester.pumpWidget(
        _wrapApp(
          deviceClass: _iosPhone,
          child: _TestStackHost(initialDepth: 2, onPopLog: pops),
        ),
      );
      await tester.pumpAndSettle();

      await tester.dragFrom(const Offset(380, 300), const Offset(-280, 0));
      await tester.pumpAndSettle();
      expect(find.text('PAGE_2'), findsOneWidget);
      expect(pops, isEmpty);
    });
  });

  group('EchoPageHeader (#274)', () {
    testWidgets(
        'renders exact 52px height, balanced title, safe-area inset, and scales without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _wrapApp(
          deviceClass: _iosPhone,
          child: EchoPageHeader(
            key: const ValueKey<String>('hdr'),
            title: '任务中心',
            leadingKey: const ValueKey<String>('hdr_back'),
            onBack: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final hdrRect = tester.getRect(find.byKey(const ValueKey<String>('hdr')));
      final backRect =
          tester.getRect(find.byKey(const ValueKey<String>('hdr_back')));
      expect(hdrRect.height, EchoPageHeader.defaultHeight);
      expect(backRect.left, EchoPageHeader.horizontalPadding);
      expect(backRect.width, EchoPageHeader.backSlotWidth);
      expect(backRect.height, EchoPageHeader.backSlotWidth);

      // Very long title + large font scale must not overflow or overlap.
      await tester.pumpWidget(
        _wrapApp(
          deviceClass: _iosPhone,
          padding: const EdgeInsets.only(left: 20, right: 20),
          textScaler: const TextScaler.linear(1.8),
          child: EchoPageHeader(
            key: const ValueKey<String>('hdr'),
            title: '这是一个非常非常长的二级页面标题用于验证截断与大字体适配',
            leadingKey: const ValueKey<String>('hdr_back'),
            onBack: () {},
            trailing: const Text('操作'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final safeBackRect =
          tester.getRect(find.byKey(const ValueKey<String>('hdr_back')));
      expect(safeBackRect.left, 20 + EchoPageHeader.horizontalPadding);
    });
  });
}
