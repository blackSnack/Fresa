import 'dart:async';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/providers.dart';
import 'package:echo_app/src/study_library_switcher.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:feature_flashcards/feature_flashcards.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'support/test_dictionary_port.dart';

void main() {
  testWidgets(
    'composition root keeps en background task running across StudyLibrarySwitcher en -> es, leaves Spanish UI unaffected, writes study_en.sqlite, and releases temporary connection',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      final storageRoot = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('echo_app_bg_task_switch_'),
      ))!;
      final root = (await tester.runAsync(
        () => bootstrapEchoCompositionRoot(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
          storageRoot: storageRoot,
          mediaEngine: FakeMediaEngine(),
          playbackTransport: InMemoryPlaybackTransportPort(),
          animateDictationBreathing: false,
        ),
      ))!;

      try {
        final container = root.container;
        final mediaLibrary = container.read(mediaLibraryPortProvider);
        final lifecycle = container.read(studyLibraryLifecyclePortProvider);
        final taskCenter = container.read(backgroundTaskCenterProvider);
        final switcher = container.read(studyLibrarySwitcherProvider.notifier);

        final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: EchoDeviceClassScope(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.windows,
                formFactor: DeviceFormFactor.desktop,
                orientation: ScreenOrientation.landscape,
              ),
              child: MaterialApp(
                theme: buildEchoTheme(tokens, Brightness.light),
                home: Scaffold(
                  body: Consumer(
                    builder: (context, ref, _) => Text(
                      'active:${ref.watch(activeStudyLibraryIdProvider).value}',
                      key: const ValueKey<String>('active_lang_banner'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('active:en'), findsOneWidget);

        final sharedVideoPath = p.join(storageRoot.path, 'shared_sample.mp4');
        late MediaItemRecord enItem;
        late TaskHandle<BackgroundTaskSnapshot> handle;
        late Completer<void> allowCommit;
        await tester.runAsync(() async {
          final taskStarted = Completer<void>();
          allowCommit = Completer<void>();

          enItem = (await mediaLibrary.importMediaItem(
            StudyLibraryId.en,
            NewMediaItemRequest(
              mediaType: 'video',
              title: 'English Lecture',
              sourceScheme: MediaSourceScheme.local,
              sourceUri: sharedVideoPath,
              contentFingerprint: 'fp-en',
            ),
          ))
              .valueOrNull!;

          handle = taskCenter.submit(
            taskType: 'metadata_backfill',
            title: '补全英语课程标题',
            binding:
                BackgroundTaskBinding.fromMediaItem(StudyLibraryId.en, enItem),
            work: (ctx) async {
              taskStarted.complete();
              await allowCommit.future;
              await ctx.checkpoint();
              return ctx.writeback.updateMediaItem(
                enItem.copyWith(
                  title: 'English Lecture Updated',
                  updatedAt: 999,
                ),
              );
            },
          );
          await taskStarted.future;

          // Switch foreground workspace from en -> es while en task is active.
          final switchRes = await switcher.switchTo(StudyLibraryId.es);
          expect(switchRes.isOk, isTrue);
        });

        await tester.pump();
        expect(find.text('active:es'), findsOneWidget);
        expect(container.read(activeStudyLibraryIdProvider), StudyLibraryId.es);
        expect(lifecycle.isLibraryOpen(StudyLibraryId.es), isTrue);
        expect(lifecycle.isLibraryOpen(StudyLibraryId.en), isFalse);

        final libTickBefore = container.read(libraryRefreshTickProvider);
        final dictTickBefore = container.read(dictationRefreshTickProvider);
        final flashTickBefore = container.read(flashcardRefreshTickProvider);
        final settingsTickBefore = container.read(settingsRefreshTickProvider);

        late MediaItemRecord esItem;
        late Result<BackgroundTaskSnapshot, EchoError> taskRes;
        late MediaItemRecord updatedEn;
        late MediaItemRecord unchangedEs;
        await tester.runAsync(() async {
          esItem = (await mediaLibrary.importMediaItem(
            StudyLibraryId.es,
            NewMediaItemRequest(
              mediaType: 'video',
              title: 'Spanish Lecture',
              sourceScheme: MediaSourceScheme.local,
              sourceUri: sharedVideoPath,
              contentFingerprint: 'fp-es',
            ),
          ))
              .valueOrNull!;

          allowCommit.complete();
          taskRes = await handle.result;

          expect(taskRes.isOk, isTrue);
          expect(taskRes.valueOrNull?.status, BackgroundTaskStatus.completed);
          expect(lifecycle.isLibraryOpen(StudyLibraryId.es), isTrue);
          expect(lifecycle.isLibraryOpen(StudyLibraryId.en), isFalse);
          expect(lifecycle.activeLeaseCount(StudyLibraryId.en), 0);

          updatedEn =
              (await mediaLibrary.getMediaItem(StudyLibraryId.en, enItem.id))
                  .valueOrNull!;
          unchangedEs =
              (await mediaLibrary.getMediaItem(StudyLibraryId.es, esItem.id))
                  .valueOrNull!;
        });

        await tester.pump();
        expect(find.text('active:es'), findsOneWidget);
        expect(container.read(activeStudyLibraryIdProvider), StudyLibraryId.es);
        expect(container.read(libraryRefreshTickProvider), libTickBefore);
        expect(container.read(dictationRefreshTickProvider), dictTickBefore);
        expect(container.read(flashcardRefreshTickProvider), flashTickBefore);
        expect(container.read(settingsRefreshTickProvider), settingsTickBefore);
        expect(updatedEn.title, 'English Lecture Updated');
        expect(unchangedEs.title, 'Spanish Lecture');
        expect(lifecycle.isLibraryOpen(StudyLibraryId.en), isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        await tester.runAsync(() async {
          await root.dispose();
          if (await storageRoot.exists()) {
            await storageRoot.delete(recursive: true);
          }
        });
      }
    },
  );
}
