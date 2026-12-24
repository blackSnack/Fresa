import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:feature_library/feature_library.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
      'displays 位于电脑端 badge for remote hostDeviceId items without blocking detail view or library home (#47)',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final db = EchoDatabase.inMemory();
    final bus = DomainEventBus();
    addTearDown(() async {
      await bus.dispose();
      await db.close();
    });

    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await db.into(db.mediaItems).insert(
          MediaItemsCompanion.insert(
            id: 'remote-pc-item',
            mediaType: 'video',
            title: 'PC Downloaded Lesson',
            sourceScheme: 'local',
            sourceUri: 'C:/Echo/lesson.mp4',
            hostDeviceId: const Value('pc-win11-01'),
            durationMs: const Value(60000),
            updatedAt: now,
          ),
        );

    final repo = LibraryRepository(db: db);
    final detailRes = await repo.loadMediaDetail('remote-pc-item');
    expect(detailRes.isOk, isTrue);
    expect(detailRes.valueOrNull!.isHostedOnRemotePeer, isTrue);
    expect(detailRes.valueOrNull!.hostDeviceId, 'pc-win11-01');

    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    Widget wrap(Widget child) => ProviderScope(
          overrides: <Override>[
            libraryDatabaseProvider.overrideWithValue(db),
            libraryEventBusProvider.overrideWithValue(bus),
            seedBundledDemoProvider.overrideWithValue(false),
          ],
          child: EchoDeviceClassScope(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.windows,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
            child: MaterialApp(
              theme: buildEchoTheme(tokens, Brightness.light),
              home: Scaffold(body: child),
            ),
          ),
        );

    await tester.pumpWidget(
      wrap(
        MediaDetailView(
          mediaId: 'remote-pc-item',
          onBack: () {},
          onOpenPlayer: (_, {int initialPositionMs = 0}) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('位于电脑端'), findsOneWidget);
    expect(find.text('字幕 (0)'), findsOneWidget);
    expect(find.text('单词 (0)'), findsOneWidget);
    expect(find.text('切片 (0)'), findsOneWidget);

    await tester.pumpWidget(
      wrap(
        LibraryHomeView(
          onOpenMedia: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('PC Downloaded Lesson'), findsOneWidget);
    expect(find.textContaining('位于电脑端'), findsOneWidget);
  });
}
