import 'dart:convert';
import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:feature_library/feature_library.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory tempDir;
  late EchoDatabase db;
  late CasAssetStore casStore;
  late DomainEventBus eventBus;
  late SmartDeleteService service;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_smart_delete_test_');
    db = EchoDatabase.inMemory();
    casStore = CasAssetStore(db: db, rootDir: tempDir, persistFiles: true);
    eventBus = DomainEventBus();
    service = SmartDeleteService(
      db: db,
      casStore: casStore,
      eventBus: eventBus,
    );
  });

  tearDown(() async {
    await eventBus.dispose();
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<File> createDummyLocalMediaFile(String name) async {
    final file = File('${tempDir.path}/user_media/$name');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(List<int>.generate(256, (i) => i % 256));
    return file;
  }

  Future<void> seedMediaItem({
    required String mediaId,
    required String sourceUri,
    String title = 'Episode',
    String? containerId,
    int episodeOrder = 0,
  }) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await db.into(db.mediaItems).insert(
          MediaItemsCompanion.insert(
            id: mediaId,
            mediaType: 'video',
            title: title,
            containerId: Value(containerId),
            episodeOrder: Value(episodeOrder),
            sourceScheme: 'local',
            sourceUri: sourceUri,
            durationMs: const Value(60000),
            updatedAt: now,
          ),
        );
    await db.into(db.subtitleBindings).insert(
          SubtitleBindingsCompanion.insert(
            id: 'sb-$mediaId',
            mediaId: mediaId,
            slot: 'primary_target',
            originType: 'external',
            languageCode: 'en',
            fileBlobHash: Value('hash-$mediaId'),
            updatedAt: now,
          ),
        );
    await db.setSetting(
      'subtitle.blob.hash-$mediaId',
      '{"cues":[{"index":0,"startMs":0,"endMs":2000,"text":"Hello world."}]}',
    );
    await db.insertSubtitleFtsCues([
      SubtitleFtsEntry(
        mediaId: mediaId,
        cueIndex: 0,
        languageCode: 'en',
        cueText: 'Hello world from token $mediaId.',
      ),
    ]);
  }

  Future<Clip> seedClipAndCard({
    required String mediaId,
    required String sourceUri,
    String title = 'Clip 1',
    int startMs = 1000,
    int endMs = 4000,
  }) async {
    final fakeM4a = Uint8List.fromList(List<int>.generate(128, (i) => i ^ 0x42));
    final blobRes = await casStore.putBytes(
      bytes: fakeM4a,
      mimeType: 'audio/mp4',
      extension: 'm4a',
    );
    expect(blobRes.isOk, isTrue);
    final blob = blobRes.valueOrNull!;
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final clipId = 'clip-$mediaId';
    await db.into(db.clips).insert(
          ClipsCompanion.insert(
            id: clipId,
            mediaId: Value(mediaId),
            languageCode: 'en',
            title: title,
            startMs: startMs,
            endMs: endMs,
            transcriptJson: jsonEncode(<String, dynamic>{
              'text': 'Hello world.',
              'translation': '你好世界。',
            }),
            audioBlobHash: blob.sha256,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await db.into(db.flashcards).insert(
          FlashcardsCompanion.insert(
            id: 'card-clip-$mediaId',
            languageCode: 'en',
            cardType: 'clip',
            frontText: title,
            backMeaning: const Value('你好世界。'),
            contextSentence: const Value('Hello world.'),
            contextTrans: const Value('你好世界。'),
            mediaId: Value(mediaId),
            clipId: Value(clipId),
            timestampMs: Value(startMs),
            audioBlobHash: Value(blob.sha256),
            dueAt: now,
            updatedAt: now,
          ),
        );
    await db.into(db.flashcards).insert(
          FlashcardsCompanion.insert(
            id: 'word-$mediaId',
            languageCode: 'en',
            cardType: 'word',
            frontText: 'hello',
            backMeaning: const Value('greeting'),
            mediaId: Value(mediaId),
            dueAt: now,
            updatedAt: now,
          ),
        );
    await db.into(db.dictationItems).insert(
          DictationItemsCompanion.insert(
            id: 'dict-$mediaId',
            languageCode: 'en',
            sourceKind: 'intensive',
            mediaId: Value(mediaId),
            clipId: Value(clipId),
            sentenceText: 'Hello world.',
            translationText: const Value('你好世界。'),
            audioBlobHash: Value(blob.sha256),
            updatedAt: now,
          ),
        );
    return (db.select(db.clips)..where((t) => t.id.equals(clipId))).getSingle();
  }

  group('SmartDeleteService state machine (#13)', () {
    test('Case A (no records): soft-deletes media & cleans FTS without touching disk file',
        () async {
      final originalFile = await createDummyLocalMediaFile('movie_a.mp4');
      await seedMediaItem(
        mediaId: 'media-a',
        sourceUri: originalFile.path,
        title: 'Movie A',
      );

      final impactRes = await service.inspectMediaReferences('media-a');
      expect(impactRes.isOk, isTrue);
      expect(impactRes.valueOrNull!.hasLearningRecords, isFalse);

      final ftsBefore = await db.searchSubtitleFts('Hello');
      expect(ftsBefore, hasLength(1));

      final delRes = await service.deleteMedia(
        mediaId: 'media-a',
        mode: SmartDeleteMode.deleteWithRecords,
      );
      expect(delRes.isOk, isTrue);

      final row = await (db.select(db.mediaItems)
            ..where((t) => t.id.equals('media-a')))
          .getSingle();
      expect(row.isDeleted, isTrue);

      final bindings = await (db.select(db.subtitleBindings)
            ..where((t) => t.mediaId.equals('media-a')))
          .get();
      expect(bindings, isEmpty);

      final ftsMatches = await db.searchSubtitleFts('Hello');
      expect(ftsMatches, isEmpty);

      // Frozen invariant: NEVER delete original local file on disk
      expect(await originalFile.exists(), isTrue);
    });

    test(
        'Case B1 (keepLearningRecords): detaches clip & preserves ~80KB M4A CAS asset and cards',
        () async {
      final originalFile = await createDummyLocalMediaFile('movie_b1.mp4');
      await seedMediaItem(
        mediaId: 'media-b1',
        sourceUri: originalFile.path,
        title: 'Movie B1',
      );
      final clip = await seedClipAndCard(
        mediaId: 'media-b1',
        sourceUri: originalFile.path,
      );

      final impactRes = await service.inspectMediaReferences('media-b1');
      expect(impactRes.isOk, isTrue);
      final impact = impactRes.valueOrNull!;
      expect(impact.hasLearningRecords, isTrue);
      expect(impact.clipCount, 1);
      expect(impact.flashcardCount, 2); // clip card + word card
      expect(impact.dictationCount, 1);

      final events = <MediaDetachedEvent>[];
      final sub = eventBus.on<MediaDetachedEvent>().listen(events.add);

      final res = await service.deleteMedia(
        mediaId: 'media-b1',
        mode: SmartDeleteMode.keepLearningRecords,
      );
      await pumpEventQueue();
      await sub.cancel();

      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.detachedClipCount, 1);
      expect(events, hasLength(1));
      expect(events.single.mediaId, 'media-b1');
      expect(events.single.keptLearningRecords, isTrue);

      // Media row hidden & bindings purged
      final media = await (db.select(db.mediaItems)
            ..where((t) => t.id.equals('media-b1')))
          .getSingle();
      expect(media.isDeleted, isTrue);

      // Clip detached & CAS audio still readable offline
      final updatedClip = await (db.select(db.clips)
            ..where((t) => t.id.equals(clip.id)))
          .getSingle();
      expect(updatedClip.isSourceDetached, isTrue);
      expect(updatedClip.mediaId, isNull);

      final blob = await (db.select(db.assetBlobs)
            ..where((t) => t.sha256.equals(clip.audioBlobHash)))
          .getSingleOrNull();
      expect(blob, isNotNull);
      expect(blob!.refCount, greaterThan(0));
      final audioBytes = await casStore.readBytes(clip.audioBlobHash);
      expect(audioBytes, isNotNull);
      expect(audioBytes!, isNotEmpty);

      // Flashcards & dictation items preserved
      final cards = await db.select(db.flashcards).get();
      expect(cards, hasLength(2));
      for (final card in cards) {
        expect(card.mediaId, isNull);
      }
      final dictations = await db.select(db.dictationItems).get();
      expect(dictations, hasLength(1));
      expect(dictations.single.audioBlobHash, clip.audioBlobHash);

      // Original local file untouched
      expect(await originalFile.exists(), isTrue);
    });

    test(
        'Case B2 (deleteWithRecords): removes records, releases CAS ref to 0, deletes orphan file, keeps disk media',
        () async {
      final originalFile = await createDummyLocalMediaFile('movie_b2.mp4');
      await seedMediaItem(
        mediaId: 'media-b2',
        sourceUri: originalFile.path,
        title: 'Movie B2',
      );
      final clip = await seedClipAndCard(
        mediaId: 'media-b2',
        sourceUri: originalFile.path,
      );

      final blobBefore = await (db.select(db.assetBlobs)
            ..where((t) => t.sha256.equals(clip.audioBlobHash)))
          .getSingle();
      final casFile = File('${tempDir.path}/${blobBefore.localRelPath}');
      expect(await casFile.exists(), isTrue);

      final events = <MediaDetachedEvent>[];
      final sub = eventBus.on<MediaDetachedEvent>().listen(events.add);

      final res = await service.deleteMedia(
        mediaId: 'media-b2',
        mode: SmartDeleteMode.deleteWithRecords,
      );
      await pumpEventQueue();
      await sub.cancel();

      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.deletedClipCount, 1);
      expect(res.valueOrNull!.deletedFlashcardCount, 2);
      expect(res.valueOrNull!.releasedBlobCount, 1);
      expect(events.single.keptLearningRecords, isFalse);

      expect(await db.select(db.clips).get(), isEmpty);
      expect(await db.select(db.flashcards).get(), isEmpty);
      expect(await db.select(db.dictationItems).get(), isEmpty);
      expect(await db.select(db.assetBlobs).get(), isEmpty);
      expect(await casFile.exists(), isFalse);

      // Original local video file on disk MUST STILL EXIST!
      expect(await originalFile.exists(), isTrue);
    });

    test(
        'Series delete with mixed episodes (records + no records) handles both & frees unique source slot',
        () async {
      final ep1File = await createDummyLocalMediaFile('ep1.mp4');
      final ep2File = await createDummyLocalMediaFile('ep2.mp4');
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaContainers).insert(
            MediaContainersCompanion.insert(
              id: 'series-1',
              kind: 'series',
              title: 'Mixed Series',
              createdAt: now,
              updatedAt: now,
            ),
          );
      await seedMediaItem(
        mediaId: 'ep-1',
        sourceUri: ep1File.path,
        title: 'Episode 1',
        containerId: 'series-1',
        episodeOrder: 0,
      );
      await seedMediaItem(
        mediaId: 'ep-2',
        sourceUri: ep2File.path,
        title: 'Episode 2',
        containerId: 'series-1',
        episodeOrder: 1,
      );
      final clip = await seedClipAndCard(
        mediaId: 'ep-1',
        sourceUri: ep1File.path,
      );

      final impact = (await service.inspectSeriesReferences('series-1')).valueOrNull!;
      expect(impact.episodeCount, 2);
      expect(impact.hasLearningRecords, isTrue);
      expect(impact.clipCount, 1);

      final res = await service.deleteSeries(
        containerId: 'series-1',
        mode: SmartDeleteMode.keepLearningRecords,
      );
      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.removedMediaCount, 2);
      expect(res.valueOrNull!.detachedClipCount, 1);

      final containers = await db.select(db.mediaContainers).get();
      expect(containers, isEmpty);

      final keptBlob = await casStore.readBytes(clip.audioBlobHash);
      expect(keptBlob, isNotNull);

      // Re-importing the same ep1 path should now succeed without unique constraint clash
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'ep-1-reimport',
              mediaType: 'video',
              title: 'Episode 1 Reimported',
              sourceScheme: 'local',
              sourceUri: ep1File.path,
              updatedAt: now + 1000,
            ),
          );
      expect(await ep1File.exists(), isTrue);
      expect(await ep2File.exists(), isTrue);
    });
  });

  group('SmartDeleteDialog UI', () {
    testWidgets(
        'Case B defaults to primary keep-records option & red purge option',
        (tester) async {
      SmartDeleteMode? selectedMode;

      await tester.pumpWidget(
        EchoDeviceClassScope(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.windows,
            formFactor: DeviceFormFactor.desktop,
            orientation: ScreenOrientation.landscape,
          ),
          child: MaterialApp(
            theme: ThemeData.light().copyWith(
              extensions: <ThemeExtension<dynamic>>[
                EchoStyleRegistry.cobaltLight,
              ],
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    key: const ValueKey<String>('open_dialog_btn'),
                    onPressed: () async {
                      selectedMode = await showSmartDeleteDialog(
                        context,
                        title: 'Sprite Fright',
                        impact: const SmartDeleteImpact(
                          clipCount: 2,
                          flashcardCount: 3,
                          dictationCount: 2,
                        ),
                      );
                    },
                    child: const Text('Delete'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey<String>('open_dialog_btn')));
      await tester.pumpAndSettle();

      expect(find.text('从资料库移除'), findsOneWidget);
      expect(find.text('仅从当前学习语库移除，不会删除设备上的原文件'), findsOneWidget);
      expect(find.text('仅移除原资源，保留学习记录'), findsOneWidget);
      expect(find.text('同时删除关联学习记录'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('smart_delete_keep_btn')));
      await tester.pumpAndSettle();
      expect(selectedMode, SmartDeleteMode.keepLearningRecords);

      // Re-open and test red destructive option
      await tester.tap(find.byKey(const ValueKey<String>('open_dialog_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('smart_delete_purge_btn')));
      await tester.pumpAndSettle();
      expect(selectedMode, SmartDeleteMode.deleteWithRecords);
    });
  });
}
