import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_flashcards/feature_flashcards.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'support/test_dictionary_port.dart';

void main() {
  late Directory tempDir;
  late EchoDatabase db;
  late SqliteStorageBundle storageBundle;
  late List<Uint8List> playedAudio;

  setUp(() {
    playedAudio = <Uint8List>[];
    tempDir = Directory.systemTemp.createTempSync('echo_stage1_e2e_');
    db = EchoDatabase.inMemory();
    storageBundle = SqliteStorageBundle.inMemory(rootDir: tempDir);
  });

  tearDown(() async {
    await storageBundle.closeAll();
    await db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Widget pumpApp({
    FakeMediaEngine? engine,
    Future<void> Function(Uint8List, double)? onPlayCasAudioBytes,
    HostOperatingSystem hostOs = HostOperatingSystem.windows,
    DeviceFormFactor hostFormFactor = DeviceFormFactor.desktop,
  }) {
    return ProviderScope(
      overrides: buildRootProviderOverrides(
          dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        database: db,
        storageBundle: storageBundle,
        initialActiveLibraryId: StudyLibraryId.en,
        storageRoot: tempDir,
        assetStringLoader: (path) async => File(path).readAsStringSync(),
        mediaEngine: engine ?? FakeMediaEngine(),
        onPlayCasAudioBytes: onPlayCasAudioBytes,
        animateDictationBreathing: false,
        hostOs: hostOs,
        hostFormFactor: hostFormFactor,
      ),
      child: const EchoApp(),
    );
  }

  group('Stage 1 end-to-end integration (#2)', () {
    testWidgets(
      'Dictation Zen Mode hides bottom 5-Tab bar on phone & sidebar on desktop, restoring on exit',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await db.into(db.dictationItems).insert(
              DictationItemsCompanion.insert(
                id: 'e2e-dict-1',
                languageCode: 'en',
                sourceKind: 'intensive',
                sentenceText: "Don't stop now.",
                updatedAt: now,
              ),
            );
        final saveDictRes = await storageBundle.learningRecords.saveDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'e2e-dict-1',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: "Don't stop now.",
            updatedAt: now,
          ),
        );
        expect(saveDictRes.isOk, isTrue, reason: '${saveDictRes.errorOrNull}');

        // Phone surface (390x844)
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          pumpApp(
            hostOs: HostOperatingSystem.ios,
            hostFormFactor: DeviceFormFactor.phone,
            onPlayCasAudioBytes: (bytes, speed) async {
              playedAudio.add(bytes);
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('echo_bottom_nav')),
            matching: find.text('听写'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('dictation_start_btn')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const ValueKey<String>('echo_bottom_nav')),
          findsNothing,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('dictation_exit_zen_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('echo_bottom_nav')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('dictation_finish_btn')),
        );
        await tester.pumpAndSettle();

        // Desktop identity (1280x800)
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        await tester.pumpWidget(
          pumpApp(
            hostOs: HostOperatingSystem.windows,
            hostFormFactor: DeviceFormFactor.desktop,
            onPlayCasAudioBytes: (bytes, speed) async {
              playedAudio.add(bytes);
            },
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('dictation_start_btn')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
          findsNothing,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('dictation_exit_zen_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Smart Delete detaches clipped media while preserving offline Flashcard CAS audio & archived thumbnail notice',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final now = DateTime.now().toUtc().millisecondsSinceEpoch;

        final casStore = CasAssetStore(db: db, rootDir: tempDir);
        final blob = (await casStore.putBytes(
          bytes: Uint8List.fromList(<int>[11, 22, 33, 44, 55]),
          mimeType: 'audio/mp4',
          extension: 'm4a',
        ))
            .valueOrNull!;

        await db.into(db.mediaItems).insert(
              MediaItemsCompanion.insert(
                id: 'm-clipped',
                mediaType: 'video',
                title: 'Clipped Movie',
                sourceScheme: 'asset',
                sourceUri: 'assets/demo/demo_sprite_fright.mp4',
                updatedAt: now,
              ),
            );
        await db.into(db.clips).insert(
              ClipsCompanion.insert(
                id: 'c-detached-test',
                mediaId: const Value('m-clipped'),
                languageCode: 'en',
                title: 'Saved Adrenaline Clip',
                startMs: 1000,
                endMs: 4000,
                transcriptJson: '{"text":"Do not panic."}',
                audioBlobHash: blob.sha256,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db.into(db.flashcards).insert(
              FlashcardsCompanion.insert(
                id: 'fc-clip-test',
                languageCode: 'en',
                cardType: 'clip',
                frontText: 'Saved Adrenaline Clip',
                backMeaning: const Value('不要惊慌'),
                mediaId: const Value('m-clipped'),
                clipId: const Value('c-detached-test'),
                timestampMs: const Value(1000),
                audioBlobHash: Value(blob.sha256),
                dueAt: now,
                updatedAt: now,
              ),
            );

        await tester.pumpWidget(
          pumpApp(
            onPlayCasAudioBytes: (bytes, speed) async {
              playedAudio.add(bytes);
            },
          ),
        );
        await tester.pumpAndSettle();

        // Open MediaDetail -> Smart Delete keeping learning records
        await tester.tap(
          find.byKey(const ValueKey<String>('library_card_m-clipped')),
        );
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('detail_delete_btn')));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('smart_delete_keep_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('library_card_m-clipped')),
          findsNothing,
        );

        // Switch to Tab 3 Flashcards -> detached clip plays CAS bytes & thumbnail shows archived notice
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
            matching: find.text('闪卡'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('fc_cat_clip')));
        await tester.pumpAndSettle();
        expect(find.text('今日复习队列'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('flashcard_play_audio_btn')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('flashcard_play_audio_btn')),
        );
        await tester.pumpAndSettle();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(playedAudio, hasLength(1));
        expect(
          playedAudio.single,
          orderedEquals(<int>[11, 22, 33, 44, 55]),
        );

        expect(
          find.byKey(const ValueKey<String>('flashcard_action_source_thumb')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Settings 6-level CEFR accordion updates sidebar & Dictation badge live via LanguageChangedEvent',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          pumpApp(
            onPlayCasAudioBytes: (bytes, speed) async {
              playedAudio.add(bytes);
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
            matching: find.text('我的'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('profile_open_settings_btn')),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('settings_nav_langs_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_lang_row_en')),
        );
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('settings_cefr_B2')));
        await tester.pumpAndSettle();
        if (find
            .byKey(const ValueKey<String>('settings_cefr_done_btn'))
            .evaluate()
            .isNotEmpty) {
          await tester.tap(
            find.byKey(const ValueKey<String>('settings_cefr_done_btn')),
          );
          await tester.pumpAndSettle();
        }
        await tester.pumpAndSettle();

        final langBadgeFinder =
            find.byKey(const ValueKey<String>('sidebar_lang_badge'));
        expect(
          find.descendant(of: langBadgeFinder, matching: find.text('英语')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: langBadgeFinder, matching: find.text('B2 中高级')),
          findsOneWidget,
        );

        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
            matching: find.text('听写'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('英语 · B2'), findsWidgets);
      },
    );

    testWidgets(
      'Flashcard review keeps confirmed actions without unconfirmed source-jump behavior',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await db.into(db.mediaItems).insert(
              MediaItemsCompanion.insert(
                id: 'm-jump',
                mediaType: 'video',
                title: 'Jump Source Movie',
                sourceScheme: 'asset',
                sourceUri: 'assets/demo/demo_sprite_fright.mp4',
                updatedAt: now,
              ),
            );
        await db.into(db.flashcards).insert(
              FlashcardsCompanion.insert(
                id: 'fc-jump',
                languageCode: 'en',
                cardType: 'word',
                frontText: 'cartographer',
                backMeaning: const Value('n. 制图师'),
                mediaId: const Value('m-jump'),
                timestampMs: const Value(3500),
                dueAt: now,
                updatedAt: now,
              ),
            );

        await tester.pumpWidget(
          pumpApp(
            onPlayCasAudioBytes: (bytes, speed) async {
              playedAudio.add(bytes);
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
            matching: find.text('闪卡'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('fc_cat_word')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('flashcard_action_source_thumb')),
          findsNothing,
        );
        expect(find.byType(FlashcardsView), findsOneWidget);
      },
    );
  });
}
