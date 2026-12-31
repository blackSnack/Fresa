import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/adapters/persistent_clip_save_task_store.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeGlobalStorage implements GlobalStoragePort {
  final Map<String, String> settings = <String, String>{};

  @override
  Future<Result<String?, EchoError>> getSetting(String key) async =>
      Ok<String?, EchoError>(settings[key]);

  @override
  Future<Result<void, EchoError>> setSetting(
    String key,
    String valueJson, {
    int? updatedAtMs,
  }) async {
    settings[key] = valueJson;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> deleteSetting(String key) async {
    settings.remove(key);
    return const Ok<void, EchoError>(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

void main() {
  test(
    'PersistentClipSaveTaskStore persists tasks atomically and stages/cleans M4A audio on disk',
    () async {
      final tmp = await Directory.systemTemp.createTemp('echo_131_store_test_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });
      final globalStorage = _FakeGlobalStorage();
      final store = PersistentClipSaveTaskStore(
        globalStorage: globalStorage,
        storageRoot: tmp,
      );

      final task = const PersistedClipSaveTask(
        taskId: 't_1',
        clipId: 'clip_1',
        cardId: 'card_1',
        dictationId: 'dict_1',
        libraryId: StudyLibraryId.en,
        mediaId: 'm_1',
        title: 'Twenty Second Clip',
        startMs: 120000,
        endMs: 140000,
        transcriptText: 'Hello world',
        translationText: '你好世界',
        segments: <ClipTranscriptSegment>[
          ClipTranscriptSegment(
            startMs: 120000,
            endMs: 124000,
            text: 'Hello world',
            translation: '你好世界',
          ),
        ],
        sourceScheme: 'smb',
        sourceUri: 'smb://nas/share/ep.mkv',
        createdAtMs: 1000,
        enqueuedAtMs: 1000,
        audioTrackId: '2',
        delayMs: 150,
        gainDb: 3,
        pendingDeleteMode: SmartDeleteMode.keepLearningRecords,
      );

      expect((await store.upsert(task)).isOk, isTrue);
      final stageBytes = Uint8List.fromList(<int>[
        0x00, 0x00, 0x00, 0x18,
        0x66, 0x74, 0x79, 0x70,
        0x4D, 0x34, 0x41, 0x20,
        0x00, 0x00, 0x00, 0x00,
        0x4D, 0x34, 0x41, 0x20,
        0x6D, 0x70, 0x34, 0x32,
      ]);
      final stageRes = await store.stageExtractedAudio('t_1', stageBytes);
      expect(stageRes.isOk, isTrue);
      final stagedPath = stageRes.valueOrNull!;
      expect(await File(stagedPath).exists(), isTrue);
      expect(await File('$stagedPath.tmp').exists(), isFalse);

      final updated = task.copyWith(
        phase: ClipSaveTaskPhase.extracted,
        stagedAudioRef: stagedPath,
        extractedDurationMs: 20000,
      );
      expect((await store.upsert(updated)).isOk, isTrue);

      // Reopen a fresh store instance simulating cold app restart.
      final reloadedStore = PersistentClipSaveTaskStore(
        globalStorage: globalStorage,
        storageRoot: tmp,
      );
      final loaded = (await reloadedStore.loadAll()).valueOrNull!;
      expect(loaded, hasLength(1));
      expect(loaded.single.clipId, 'clip_1');
      expect(loaded.single.phase, ClipSaveTaskPhase.extracted);
      expect(loaded.single.extractedDurationMs, 20000);
      expect(loaded.single.pendingDeleteMode, SmartDeleteMode.keepLearningRecords);
      expect(loaded.single.segments, hasLength(1));
      expect((await reloadedStore.readStagedAudio(stagedPath)).valueOrNull, stageBytes);

      await reloadedStore.deleteStagedAudio(stagedPath);
      expect(await File(stagedPath).exists(), isFalse);
      expect((await reloadedStore.remove('t_1')).isOk, isTrue);
      expect(globalStorage.settings, isEmpty);
    },
  );
}
