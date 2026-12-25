import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:feature_import/feature_import.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  late EchoDatabase db;
  late DomainEventBus bus;
  late Directory tempDir;

  setUp(() async {
    db = EchoDatabase.inMemory();
    bus = DomainEventBus();
    tempDir = await Directory.systemTemp.createTemp('echo_import_test_');
  });

  tearDown(() async {
    await bus.dispose();
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('LocalMediaScanner', () {
    test('scans directory non-recursively and pairs same-stem sidecar subtitle', () async {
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

  group('ImportRepository single import & missing-file relink', () {
    test(
        'imports zero-copy media with auto sidecar FTS5 binding, blocks duplicates, and relinks missing files without data loss',
        () async {
      final video = File(p.join(tempDir.path, 'episode_demo.mp4'))
        ..writeAsBytesSync(<int>[10, 20, 30]);
      final sidecar = File(p.join(tempDir.path, 'episode_demo.srt'))
        ..writeAsStringSync(
          '1\n00:00:01,000 --> 00:00:04,000\nCalibration sequence started.\n',
        );

      final repo = ImportRepository(db: db, eventBus: bus);
      final events = <MediaLibraryChangedEvent>[];
      final sub = bus.on<MediaLibraryChangedEvent>().listen(events.add);

      final importRes = await repo.importSingleMedia(
        filePath: video.path,
        mediaType: 'video',
        sidecarSubtitlePath: sidecar.path,
        durationMs: 12000,
      );
      expect(importRes.isOk, isTrue);
      final mediaId = importRes.valueOrNull!;
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));

      // Zero-copy path stored directly; sidecar auto-bound & indexed in FTS5
      final item = await (db.select(db.mediaItems)).getSingle();
      expect(item.sourceScheme, 'local');
      expect(item.sourceUri, video.path);
      expect(await db.searchSubtitleFts('Calibration'), hasLength(1));

      // Duplicate active path is blocked
      final dupRes = await repo.importSingleMedia(
        filePath: video.path,
        mediaType: 'video',
      );
      expect(dupRes.isErr, isTrue);
      expect(dupRes.errorOrNull?.code, EchoErrorCode.duplicatePath);
      expect(dupRes.errorOrNull?.message, '资料库中已存在');

      // Seed linked clip & flashcard before simulating file move + relink
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.assetBlobs).insert(
            AssetBlobsCompanion.insert(
              sha256: 'blob-relink-1',
              mimeType: 'audio/mp4',
              byteSize: 80000,
              localRelPath: 'PersistentAssets/bl/blob-relink-1.m4a',
            ),
          );
      await db.into(db.clips).insert(
            ClipsCompanion.insert(
              id: 'clip-relink-1',
              mediaId: Value(item.id.isNotEmpty ? item.id : mediaId),
              languageCode: 'en',
              title: 'Saved Clip',
              startMs: 1000,
              endMs: 4000,
              transcriptJson: '[]',
              audioBlobHash: 'blob-relink-1',
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.flashcards).insert(
            FlashcardsCompanion.insert(
              id: 'fc-relink-1',
              languageCode: 'en',
              cardType: 'word',
              frontText: 'calibrate',
              dueAt: now,
              updatedAt: now,
            ),
          );

      // Relink moved file to new location
      final movedVideo = File(p.join(tempDir.path, 'episode_moved.mp4'))
        ..writeAsBytesSync(<int>[10, 20, 30]);
      final relinkRes = await repo.relinkMissingMedia(
        mediaId: mediaId,
        newFilePath: movedVideo.path,
      );
      expect(relinkRes.isOk, isTrue);

      final updatedItem = await db.select(db.mediaItems).getSingle();
      expect(updatedItem.sourceUri, movedVideo.path);
      expect(await db.select(db.subtitleBindings).get(), hasLength(1));
      expect(await db.select(db.clips).get(), hasLength(1));
      expect(await db.select(db.flashcards).get(), hasLength(1));
      await sub.cancel();
    });

    test(
        'keeps unknown-language sidecar as und and does not silently split bilingual cues (#153)',
        () async {
      final video = File(p.join(tempDir.path, 'episode_unknown.mp4'))
        ..writeAsBytesSync(<int>[10, 20, 30]);
      final sidecar = File(p.join(tempDir.path, 'episode_unknown.srt'))
        ..writeAsStringSync(
          '1\n00:00:01,000 --> 00:00:04,000\nHello world\n你好世界\n',
        );

      final repo = ImportRepository(db: db, eventBus: bus);
      final importRes = await repo.importSingleMedia(
        filePath: video.path,
        mediaType: 'video',
        sidecarSubtitlePath: sidecar.path,
      );
      expect(importRes.isOk, isTrue);

      final bindings = await db.select(db.subtitleBindings).get();
      expect(bindings, hasLength(1));
      expect(bindings.single.slot, 'primary_target');
      expect(bindings.single.languageCode, 'und');
    });

    test(
        'splits bilingual sidecar only when splitBilingual is explicitly true (#153)',
        () async {
      final video = File(p.join(tempDir.path, 'episode_bilingual_optin.mp4'))
        ..writeAsBytesSync(<int>[11, 22, 33]);
      final sidecar = File(p.join(tempDir.path, 'episode_bilingual_optin.srt'))
        ..writeAsStringSync(
          '1\n00:00:01,000 --> 00:00:04,000\nHello world\n你好世界\n',
        );

      final repo = ImportRepository(db: db, eventBus: bus);
      final importRes = await repo.importSingleMedia(
        filePath: video.path,
        mediaType: 'video',
        sidecarSubtitlePath: sidecar.path,
        splitBilingual: true,
      );
      expect(importRes.isOk, isTrue);

      final bindings = await db.select(db.subtitleBindings).get();
      expect(bindings, hasLength(2));
      final bySlot = <String, String>{
        for (final row in bindings) row.slot: row.languageCode,
      };
      expect(bySlot['primary_target'], 'und');
      expect(bySlot['secondary_native'], 'und');
    });
  });

  group('ImportCenterView frozen 7-card structure & interactions', () {
    Widget buildHarness({
      LocalMediaPicker? mediaPicker,
      DeviceClass deviceClass = const DeviceClass(
        os: HostOperatingSystem.ios,
        formFactor: DeviceFormFactor.phone,
        orientation: ScreenOrientation.portrait,
      ),
    }) {
      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      return ProviderScope(
        overrides: [
          importDatabaseProvider.overrideWithValue(db),
          importEventBusProvider.overrideWithValue(bus),
          if (mediaPicker != null)
            localMediaPickerProvider.overrideWithValue(mediaPicker),
        ],
        child: EchoDeviceClassScope(
          deviceClass: deviceClass,
          child: MaterialApp(
            theme: buildEchoTheme(tokens, Brightness.light),
            home: const Scaffold(
              body: ImportCenterView(),
            ),
          ),
        ),
      );
    }

    testWidgets(
        'renders exact 7 cards without language badges or NAS copy and offers mobile Files/Photos sheet',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final video = File(p.join(tempDir.path, 'mobile_pick.mp4'))
        ..writeAsBytesSync(<int>[1, 2, 3]);
      final subFile = File(p.join(tempDir.path, 'mobile_pick.srt'))
        ..writeAsStringSync(
          '1\n00:00:00,500 --> 00:00:03,000\nLuminous forest.\n',
        );

      await tester.pumpWidget(
        buildHarness(
          mediaPicker: ({required mediaType, required allowMultiple}) async =>
              PickedLocalFiles(filePaths: <String>[video.path, subFile.path]),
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

      // Mobile layout tapping 导入视频 shows compact sheet with 从「文件」选择 & 从「相册」选择
      await tester.tap(find.byKey(const ValueKey<String>('import_video_card')));
      await tester.pumpAndSettle();
      expect(find.text('从「文件」选择'), findsOneWidget);
      expect(find.text('从「相册」选择'), findsOneWidget);

      await tester.tap(find.text('从「文件」选择'));
      await tester.pumpAndSettle();

      final items = await db.select(db.mediaItems).get();
      expect(items, hasLength(1));
      expect(items.single.sourceUri, video.path);
      expect(await db.searchSubtitleFts('Luminous'), hasLength(1));
    });
  });
}
