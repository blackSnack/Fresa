import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_import/feature_import.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'support/fake_import_ports.dart';

void main() {
  late DomainEventBus bus;
  late Directory tempDir;

  setUp(() async {
    bus = DomainEventBus();
    tempDir = await Directory.systemTemp.createTemp('echo_series_test_');
  });

  tearDown(() async {
    await bus.dispose();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('NaturalSort', () {
    test('sorts Ep2 before Ep10 and S01E02 before S01E10 cleanly', () {
      final eps = <String>['Ep10.mp4', 'Ep2.mp4', 'Ep1.mp4']
        ..sort(NaturalSort.compare);
      expect(eps, <String>['Ep1.mp4', 'Ep2.mp4', 'Ep10.mp4']);

      final season = <String>[
        'S01E10_Finale.mp4',
        'S01E2_Second.mp4',
        'S01E01_Pilot.mp4',
      ]..sort(NaturalSort.compare);
      expect(
        season,
        <String>[
          'S01E01_Pilot.mp4',
          'S01E2_Second.mp4',
          'S01E10_Finale.mp4',
        ],
      );
    });
  });

  group('Virtual series import, duplicate guard & Add Episodes deduplication',
      () {
    testWidgets(
        'scans folder non-recursively, blocks duplicate series name in real time, and appends deduplicated episodes',
        (tester) async {
      final port = FakeImportDataPort(eventBus: bus)
        ..seedContainer(
          id: 'existing-series',
          kind: 'series',
          title: 'Existing Show',
        );

      final ep2 = File(p.join(tempDir.path, 'Ep2.mp4'))
        ..writeAsBytesSync(<int>[1]);
      final ep10 = File(p.join(tempDir.path, 'Ep10.mp4'))
        ..writeAsBytesSync(<int>[2]);
      File(p.join(tempDir.path, 'Ep2.srt')).writeAsStringSync(
        '1\n00:00:01,000 --> 00:00:03,000\nSecond episode line.\n',
      );
      final nested = Directory(p.join(tempDir.path, 'sub_ignored'))
        ..createSync();
      File(p.join(nested.path, 'Ep99.mp4')).writeAsBytesSync(<int>[9]);

      final scanned = LocalMediaScanner.scanDirectoryNonRecursive(tempDir.path);
      final drafts = scanned.map(scannedMediaToDraftVm).toList()
        ..sort((a, b) => NaturalSort.compare(a.title, b.title));

      expect(drafts.map((d) => d.title).toList(), <String>['Ep2', 'Ep10']);

      String? createdId;
      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            importDataPortProvider.overrideWithValue(port),
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults(),
            ),
          ],
          child: MaterialApp(
            theme: buildEchoTheme(tokens, Brightness.light),
            home: Scaffold(
              body: NewSeriesConfirmView(
                initialTitle: 'Existing Show',
                initialEpisodes: drafts,
                browseDirectory: tempDir.path,
                onCancel: () {},
                onCreated: (id) => createdId = id,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('series_duplicate_error')),
        findsOneWidget,
      );
      expect(find.text('已存在同名剧集，请修改名称'), findsOneWidget);
      final confirmBtn = tester.widget<FilledButton>(
        find.byKey(const ValueKey<String>('series_confirm_btn')),
      );
      expect(confirmBtn.onPressed, isNull);

      final removeRect = tester.getRect(
        find.byKey(const ValueKey<String>('series_ep_remove_0')),
      );
      final dragRect = tester.getRect(
        find.byKey(const ValueKey<String>('series_ep_drag_0')),
      );
      expect(removeRect.overlaps(dragRect), isFalse);
      expect(removeRect.right, lessThanOrEqualTo(dragRect.left));

      await tester.enterText(
        find.byKey(const ValueKey<String>('series_title_input')),
        'Fresh Series',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('series_duplicate_error')),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey<String>('series_confirm_btn')));
      await tester.pumpAndSettle();
      expect(createdId, isNotNull);

      final items = port.mediaItems.toList()
        ..sort((a, b) => a.episodeOrder.compareTo(b.episodeOrder));
      expect(items.map((e) => e.title).toList(), <String>['Ep2', 'Ep10']);
      expect(port.lastBrowseDir, tempDir.path);

      final ep12 = File(p.join(tempDir.path, 'Ep12.mp4'))
        ..writeAsBytesSync(<int>[3]);
      final appendRes = await port.appendEpisodesToSeries(
        containerId: createdId!,
        candidates: <SeriesEpisodeDraft>[
          SeriesEpisodeDraft(
            filePath: ep2.path,
            title: 'Ep2',
            mediaType: 'video',
          ),
          SeriesEpisodeDraft(
            filePath: ep12.path,
            title: 'Ep12',
            mediaType: 'video',
          ),
        ],
        lastBrowseDir: tempDir.path,
      );
      expect(appendRes.isOk, isTrue);
      expect(appendRes.valueOrNull!.addedCount, 1);
      expect(appendRes.valueOrNull!.skippedDuplicateCount, 1);

      final afterAppend = port.mediaItems.toList()
        ..sort((a, b) => a.episodeOrder.compareTo(b.episodeOrder));
      expect(
        afterAppend.map((e) => e.title).toList(),
        <String>['Ep2', 'Ep10', 'Ep12'],
      );
      expect(ep10.existsSync(), isTrue);
    });
  });
}
