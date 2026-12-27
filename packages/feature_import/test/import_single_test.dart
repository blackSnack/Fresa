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
        'renders exact 7 cards without language badges or NAS copy and routes mobile Files/Photos sheet to separate pickers',
        (tester) async {
      final port = FakeImportDataPort(eventBus: bus);
      final connStore = FakeRemoteConnectionStore();
      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      int filesPickerCalls = 0;
      int galleryPickerCalls = 0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            importDataPortProvider.overrideWithValue(port),
            remoteConnectionStoreProvider.overrideWithValue(connStore),
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults(),
            ),
            localMediaPickerProvider.overrideWithValue(
              ({required mediaType, required allowMultiple}) async {
                filesPickerCalls++;
                return const PickedLocalFiles(
                  filePaths: <String>[
                    '/mobile/mobile_pick.mp4',
                    '/mobile/mobile_pick.srt',
                  ],
                );
              },
            ),
            localGalleryPickerProvider.overrideWithValue(() async {
              galleryPickerCalls++;
              return const PickedLocalFiles(
                filePaths: <String>['/photos/picked_video.mov'],
              );
            }),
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
      expect(filesPickerCalls, 1);
      expect(galleryPickerCalls, 0);
      expect(port.mediaItems, hasLength(1));
      expect(port.mediaItems.single.sourceUri, '/mobile/mobile_pick.mp4');

      await tester.tap(find.byKey(const ValueKey<String>('import_video_card')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('从「相册」选择'));
      await tester.pumpAndSettle();
      expect(filesPickerCalls, 1);
      expect(galleryPickerCalls, 1);
      expect(port.mediaItems, hasLength(2));
      expect(port.mediaItems.last.sourceUri, '/photos/picked_video.mov');
    });

    test(
        'default localGalleryPickerProvider never delegates to localMediaPickerProvider',
        () async {
      int filesPickerCalls = 0;
      final container = ProviderContainer(
        overrides: <Override>[
          localMediaPickerProvider.overrideWithValue(
            ({required mediaType, required allowMultiple}) async {
              filesPickerCalls++;
              return const PickedLocalFiles(filePaths: <String>['/files/a.mp4']);
            },
          ),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(localGalleryPickerProvider)();
      expect(result, isNull);
      expect(filesPickerCalls, 0);
    });

    test('pickAndIngestFiles maps gallery picker errors to Err Result',
        () async {
      final port = FakeImportDataPort(eventBus: bus);
      final actions = ImportLocalActions(
        importPort: port,
        mediaPicker: ({required mediaType, required allowMultiple}) async =>
            null,
        folderPicker: () async => null,
        galleryPicker: () async => throw StateError('photo permission denied'),
        activeLanguageCode: 'en',
        languageRegistry: LanguagePackRegistry.defaults(),
      );

      final res =
          await actions.pickAndIngestFiles(mediaType: 'video', useGallery: true);
      expect(res.isErr, isTrue);
      expect(res.errorOrNull?.message, contains('photo permission denied'));
      expect(port.mediaItems, isEmpty);
    });

    test(
        'partial Photos failure preserves succeeded items, keeps stable title without UUID, detects duplicates, and formats single warning toast',
        () async {
      final port = FakeImportDataPort(eventBus: bus);
      const stablePath =
          '/ApplicationSupport/PickedPhotos/a1b2c3d4e5f60708/MyLesson.mov';
      final actions = ImportLocalActions(
        importPort: port,
        mediaPicker: ({required mediaType, required allowMultiple}) async =>
            null,
        folderPicker: () async => null,
        galleryPicker: () async => const PickedLocalFiles(
          filePaths: <String>[stablePath],
          failedCount: 1,
          failureMessage: 'iCloud video download failed',
        ),
        activeLanguageCode: 'en',
        languageRegistry: LanguagePackRegistry.defaults(),
      );

      final firstRes =
          await actions.pickAndIngestFiles(mediaType: 'video', useGallery: true);
      expect(firstRes.isOk, isTrue);
      final summary = firstRes.valueOrNull!;
      expect(summary.importedMediaIds, hasLength(1));
      expect(summary.pickerFailedCount, 1);
      expect(summary.pickerFailureMessage, 'iCloud video download failed');
      expect(port.mediaItems.single.title, 'MyLesson.mov');
      expect(port.mediaItems.single.sourceUri, stablePath);

      final singlePartialToast = buildBatchImportToast(summary);
      expect(singlePartialToast.tone, EchoToastTone.warning);
      expect(singlePartialToast.message, contains('已导入 1 个媒体'));
      expect(singlePartialToast.message, contains('1 个读取失败'));

      // Re-picking the same stable Photos path is blocked as duplicate.
      final secondRes =
          await actions.pickAndIngestFiles(mediaType: 'video', useGallery: true);
      expect(secondRes.isOk, isTrue);
      final dupSummary = secondRes.valueOrNull!;
      expect(dupSummary.importedMediaIds, isEmpty);
      expect(dupSummary.duplicatePaths, <String>[stablePath]);
      expect(dupSummary.pickerFailedCount, 1);
      final dupToast = buildBatchImportToast(dupSummary);
      expect(dupToast.tone, EchoToastTone.warning);
      expect(dupToast.message, contains('重复文件'));
      expect(dupToast.message, contains('1 个读取失败'));
    });

    test('zero paths with failedCount > 0 returns Err Result', () async {
      final port = FakeImportDataPort(eventBus: bus);
      final actions = ImportLocalActions(
        importPort: port,
        mediaPicker: ({required mediaType, required allowMultiple}) async =>
            null,
        folderPicker: () async => null,
        galleryPicker: () async => const PickedLocalFiles(
          filePaths: <String>[],
          failedCount: 2,
          failureMessage: 'iCloud unavailable',
        ),
        activeLanguageCode: 'en',
        languageRegistry: LanguagePackRegistry.defaults(),
      );

      final res =
          await actions.pickAndIngestFiles(mediaType: 'video', useGallery: true);
      expect(res.isErr, isTrue);
      expect(res.errorOrNull?.message, 'iCloud unavailable');
      expect(port.mediaItems, isEmpty);
    });
  });
}
