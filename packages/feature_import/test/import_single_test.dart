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
    tempDir = await Directory.systemTemp.createTemp('echo_import_test_');
  });

  tearDown(() async {
    await bus.dispose();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('LocalMediaScanner', () {
    test('scans directory non-recursively and pairs same-stem sidecar subtitle',
        () async {
      final ep1 = File(p.join(tempDir.path, 'lesson_01.mp4'))
        ..writeAsBytesSync(<int>[0, 1, 2]);
      File(p.join(tempDir.path, 'lesson_01.srt')).writeAsStringSync(
        '1\n00:00:01,000 --> 00:00:03,000\nHello world\n',
      );
      File(p.join(tempDir.path, 'note.txt')).writeAsStringSync('ignore');
      final subDir = Directory(p.join(tempDir.path, 'nested'))..createSync();
      File(p.join(subDir.path, 'hidden_nested.mp4'))
          .writeAsBytesSync(<int>[3, 4]);

      final scanned = LocalMediaScanner.scanDirectoryNonRecursive(tempDir.path);
      expect(scanned, hasLength(1));
      expect(scanned.single.filePath, ep1.path);
      expect(scanned.single.mediaType, 'video');
      expect(
        scanned.single.sidecarSubtitlePath,
        p.join(tempDir.path, 'lesson_01.srt'),
      );
    });
  });

  group('ImportDataPort single import & missing-file relink', () {
    test(
        'emits MediaLibraryChangedEvent, blocks duplicate path, and relinks missing media',
        () async {
      final port = FakeImportDataPort(eventBus: bus);
      final events = <MediaLibraryChangedEvent>[];
      final sub = bus.on<MediaLibraryChangedEvent>().listen(events.add);

      final res = await port.importSingleMedia(
        filePath: '/videos/episode_demo.mp4',
        mediaType: 'video',
        sidecarSubtitlePath: '/videos/episode_demo.srt',
      );
      expect(res.isOk, isTrue);
      final mediaId = res.valueOrNull!;
      await pumpEventQueue();
      expect(events, hasLength(1));

      final dupRes = await port.importSingleMedia(
        filePath: '/videos/episode_demo.mp4',
        mediaType: 'video',
      );
      expect(dupRes.errorOrNull?.code, EchoErrorCode.duplicatePath);
      expect(dupRes.errorOrNull?.message, '资料库中已存在');

      final relinkRes = await port.relinkMissingMedia(
        mediaId: mediaId,
        newFilePath: '/videos/episode_moved.mp4',
      );
      expect(relinkRes.isOk, isTrue);
      expect(port.mediaItems.single.sourceUri, '/videos/episode_moved.mp4');
      await sub.cancel();
    });
  });

  group('ImportCenterView frozen 7-card structure & mobile sheet', () {
    testWidgets(
        'renders exact 7 cards without language badges or NAS copy and offers mobile Files/Photos sheet',
        (tester) async {
      final port = FakeImportDataPort(eventBus: bus);
      final connStore = FakeRemoteConnectionStore();
      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            importDataPortProvider.overrideWithValue(port),
            remoteConnectionStoreProvider.overrideWithValue(connStore),
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults(),
            ),
            localMediaPickerProvider.overrideWithValue(
              ({required mediaType, required allowMultiple}) async =>
                  const PickedLocalFiles(
                filePaths: <String>[
                  '/mobile/mobile_pick.mp4',
                  '/mobile/mobile_pick.srt',
                ],
              ),
            ),
          ],
          child: EchoDeviceClassScope(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.portrait,
            ),
            child: MaterialApp(
              theme: buildEchoTheme(tokens, Brightness.light),
              home: const Scaffold(
                body: ImportCenterView(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final label in const <String>[
        '导入视频',
        '导入音频',
        '导入剧集',
        'SMB',
        'WebDAV',
        'RSS 播客',
        '在线视频链接',
      ]) {
        expect(find.text(label), findsOneWidget);
      }

      for (final textWidget in tester.widgetList<Text>(find.byType(Text))) {
        final content =
            textWidget.data ?? textWidget.textSpan?.toPlainText() ?? '';
        expect(content.toUpperCase(), isNot(contains('NAS')));
        expect(content, isNot(contains('英语专区')));
      }

      await tester.tap(find.byKey(const ValueKey<String>('import_video_card')));
      await tester.pumpAndSettle();
      expect(find.text('从「文件」选择'), findsOneWidget);
      expect(find.text('从「相册」选择'), findsOneWidget);

      await tester.tap(find.text('从「文件」选择'));
      await tester.pumpAndSettle();
      expect(port.mediaItems, hasLength(1));
      expect(port.mediaItems.single.sourceUri, '/mobile/mobile_pick.mp4');
    });
  });
}
