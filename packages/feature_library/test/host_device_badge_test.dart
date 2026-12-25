import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_library/feature_library.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_library_ports.dart';

void main() {
  testWidgets(
      'displays 位于电脑端 badge for remote hostDeviceId items without blocking detail view or library home (#47)',
      (tester) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final port = FakeLibraryDataPort(
      entries: const <LibraryEntry>[
        LibraryEntry(
          id: 'remote-pc-item',
          isContainer: false,
          mediaType: 'video',
          title: 'PC Downloaded Lesson',
          sourceScheme: 'local',
          sourceLabel: '本地',
          durationMs: 60000,
          lastPositionMs: 0,
          updatedAt: 1000,
          sourceStatus: MediaSourceStatus.available,
          hostDeviceId: 'pc-win11-01',
        ),
      ],
      mediaDetails: const <String, MediaDetailSnapshot>{
        'remote-pc-item': MediaDetailSnapshot(
          id: 'remote-pc-item',
          mediaType: 'video',
          title: 'PC Downloaded Lesson',
          sourceScheme: 'local',
          sourceUri: 'C:/Echo/lesson.mp4',
          sourceLabel: '本地',
          durationMs: 60000,
          lastPositionMs: 0,
          sourceStatus: MediaSourceStatus.available,
          cues: <LibrarySubtitleCue>[],
          words: <MediaVocabItem>[],
          clips: <MediaClipSummary>[],
          hostDeviceId: 'pc-win11-01',
        ),
      },
    );
    expect(now, greaterThan(0));

    final detailRes = await port.loadMediaDetail('remote-pc-item');
    expect(detailRes.isOk, isTrue);
    expect(detailRes.valueOrNull!.isHostedOnRemotePeer, isTrue);
    expect(detailRes.valueOrNull!.hostDeviceId, 'pc-win11-01');

    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    Widget wrap(Widget child) => ProviderScope(
          overrides: <Override>[
            libraryDataPortProvider.overrideWithValue(port),
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults(),
            ),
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
