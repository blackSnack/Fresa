import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _validM4aBytes([int seed = 0x1A]) => Uint8List.fromList(<int>[
      0x00, 0x00, 0x00, 0x18,
      0x66, 0x74, 0x79, 0x70,
      0x4D, 0x34, 0x41, 0x20,
      0x00, 0x00, 0x00, 0x00,
      0x4D, 0x34, 0x41, 0x20,
      0x6D, 0x70, 0x34, 0x32,
      ...List<int>.filled(256, seed),
    ]);

final class _MockExtractionPort implements AudioExtractionPort {
  final List<AudioExtractionRequest> requests = <AudioExtractionRequest>[];
  final List<CancelToken?> tokens = <CancelToken?>[];
  Future<Result<ExtractedAudioClip, EchoError>> Function(
    AudioExtractionRequest request,
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  )? handler;

  @override
  Future<Result<ExtractedAudioClip, EchoError>> extractClip(
    AudioExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    requests.add(request);
    tokens.add(cancelToken);
    if (handler != null) {
      return handler!(request, cancelToken, onProgress);
    }
    return Ok<ExtractedAudioClip, EchoError>(
      ExtractedAudioClip(
        m4aBytes: _validM4aBytes(),
        durationMs: request.endMs - request.startMs,
      ),
    );
  }

  @override
  Future<Result<ExtractedPcmAudio, EchoError>> extractPcm16(
    PcmExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async =>
      throw UnimplementedError();
}

final class _MockLearningRecordPort implements LearningRecordPort {
  final List<({StudyLibraryId libraryId, AtomicClipCommitRequest request})>
      commits =
      <({StudyLibraryId libraryId, AtomicClipCommitRequest request})>[];
  final Map<String, ClipRecord> byClipId = <String, ClipRecord>{};
  EchoError? failWith;

  @override
  Future<Result<ClipRecord?, EchoError>> getClip(
    StudyLibraryId libraryId,
    String clipId,
  ) async =>
      Ok<ClipRecord?, EchoError>(byClipId[clipId]);

  @override
  Future<Result<AtomicClipCommitResult, EchoError>> saveClipBundleAtomically(
    StudyLibraryId libraryId,
    AtomicClipCommitRequest request, {
    MediaTaskExpectation? expectation,
  }) async {
    if (failWith != null) {
      return Err<AtomicClipCommitResult, EchoError>(failWith!);
    }
    commits.add((libraryId: libraryId, request: request));
    final hash = 'c' * 64;
    final clip = ClipRecord(
      id: request.clip.id,
      mediaId: request.clip.mediaId,
      languageCode: libraryId.value,
      title: request.clip.title,
      startMs: request.clip.startMs,
      endMs: request.clip.endMs,
      transcriptJson: request.clip.transcriptJson,
      audioBlobHash: hash,
      createdAt: request.clip.createdAt,
      updatedAt: request.clip.updatedAt,
    );
    byClipId[clip.id] = clip;
    return Ok<AtomicClipCommitResult, EchoError>(
      AtomicClipCommitResult(
        assetBlob: AssetBlobRecord(
          sha256: hash,
          mimeType: request.mimeType,
          byteSize: request.audioBytes.length,
          localRelPath:
              'PersistentAssets/${libraryId.value}/${hash.substring(0, 2)}/$hash.${request.extension}',
          syncedRemote: request.syncedRemote,
          createdAt: request.clip.createdAt,
        ),
        clip: clip,
        flashcard: FlashcardRecord(
          id: request.flashcard.id,
          languageCode: libraryId.value,
          cardType: request.flashcard.cardType,
          frontText: request.flashcard.frontText,
          backMeaning: request.flashcard.backMeaning,
          contextSentence: request.flashcard.contextSentence,
          contextTrans: request.flashcard.contextTrans,
          mediaId: request.flashcard.mediaId,
          clipId: request.flashcard.clipId,
          timestampMs: request.flashcard.timestampMs,
          audioBlobHash: hash,
          dueAt: request.flashcard.dueAt,
          updatedAt: request.flashcard.updatedAt,
        ),
        dictationItem: DictationItemRecord(
          id: request.dictationItem.id,
          languageCode: libraryId.value,
          sourceKind: request.dictationItem.sourceKind,
          mediaId: request.dictationItem.mediaId,
          clipId: request.dictationItem.clipId,
          sentenceText: request.dictationItem.sentenceText,
          translationText: request.dictationItem.translationText,
          audioBlobHash: hash,
          updatedAt: request.dictationItem.updatedAt,
        ),
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

final class _InMemoryTaskStore implements ClipSaveTaskStore {
  final Map<String, PersistedClipSaveTask> tasks =
      <String, PersistedClipSaveTask>{};
  final Map<String, Uint8List> stagedAudio = <String, Uint8List>{};
  final List<String> events = <String>[];
  EchoError? failUpsertWith;

  @override
  Future<Result<List<PersistedClipSaveTask>, EchoError>> loadAll() async =>
      Ok<List<PersistedClipSaveTask>, EchoError>(tasks.values.toList());

  @override
  Future<Result<void, EchoError>> upsert(PersistedClipSaveTask task) async {
    events.add('upsert:${task.taskId}:${task.phase.name}');
    if (failUpsertWith != null) {
      return Err<void, EchoError>(failUpsertWith!);
    }
    tasks[task.taskId] = task;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> remove(String taskId) async {
    events.add('remove:$taskId');
    tasks.remove(taskId);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<String, EchoError>> stageExtractedAudio(
    String taskId,
    Uint8List m4aBytes,
  ) async {
    final ref = 'stage://$taskId.m4a';
    stagedAudio[ref] = Uint8List.fromList(m4aBytes);
    events.add('stage:$taskId');
    return Ok<String, EchoError>(ref);
  }

  @override
  Future<Result<Uint8List?, EchoError>> readStagedAudio(
    String stagedRef,
  ) async =>
      Ok<Uint8List?, EchoError>(stagedAudio[stagedRef]);

  @override
  Future<void> deleteStagedAudio(String stagedRef) async {
    stagedAudio.remove(stagedRef);
    events.add('delete_stage:$stagedRef');
  }
}

CreateClipCommand _cmd({
  StudyLibraryId libraryId = StudyLibraryId.en,
  String mediaId = 'm1',
  String uri = 'http://127.0.0.1:45678/tok/1/ep.mkv',
  MediaSourceScheme scheme = MediaSourceScheme.smb,
  String title = 'Clip One',
  int startMs = 10000,
  int endMs = 30000,
  String? audioTrackId,
  int delayMs = 0,
  int gainDb = 0,
}) =>
    CreateClipCommand(
      libraryId: libraryId,
      mediaId: mediaId,
      source: MediaSourceHandle.create(uri: uri, scheme: scheme).valueOrNull!,
      title: title,
      startMs: startMs,
      endMs: endMs,
      transcriptText: 'Sample line',
      audioTrackId: audioTrackId,
      delayMs: delayMs,
      gainDb: gainDb,
    );

void main() {
  group('ClipSaveCoordinator (#131)', () {
    test(
      'enqueue persists task first, returns immediately without committing, and emits ClipCreatedEvent strictly post-commit',
      () async {
        final bus = DomainEventBus();
        addTearDown(bus.dispose);
        final createdEvents = <ClipCreatedEvent>[];
        final createdCompleter = Completer<void>();
        final sub = bus.on<ClipCreatedEvent>().listen((ev) {
          createdEvents.add(ev);
          if (!createdCompleter.isCompleted) createdCompleter.complete();
        });
        addTearDown(sub.cancel);

        final store = _InMemoryTaskStore();
        final gate = Completer<Result<ExtractedAudioClip, EchoError>>();
        final extractor = _MockExtractionPort()
          ..handler = (_, __, ___) => gate.future;
        final records = _MockLearningRecordPort();
        final timings = <int>[];
        final useCase = ClipUseCase(
          audioExtractionPort: extractor,
          learningRecords: records,
          eventBus: bus,
          onTiming: ({
            required libraryId,
            required mediaId,
            required sourceScheme,
            required clipMs,
            required extractMs,
            required dbMs,
            required totalMs,
          }) {
            timings.add(totalMs);
          },
        );
        final coord = ClipSaveCoordinator(
          useCase: useCase,
          taskStore: store,
        );
        addTearDown(coord.dispose);
        final outcomes = <ClipSaveOutcome>[];
        final outSub = coord.outcomes.listen(outcomes.add);
        addTearDown(outSub.cancel);

        final ticketRes = await coord.enqueue(_cmd());
        expect(ticketRes.isOk, isTrue);
        final ticket = ticketRes.valueOrNull!;

        // Task persisted BEFORE enqueue returned, zero commit/event yet.
        expect(store.tasks.containsKey(ticket.taskId), isTrue);
        expect(store.tasks[ticket.taskId]!.phase, ClipSaveTaskPhase.pending);
        expect(records.commits, isEmpty);
        expect(createdEvents, isEmpty);
        expect(outcomes, isEmpty);
        expect(coord.inFlightCount, 1);
        expect(
          coord.hasInFlightForSourceUri('http://127.0.0.1:45678/tok/1/ep.mkv'),
          isTrue,
        );

        gate.complete(
          Ok<ExtractedAudioClip, EchoError>(
            ExtractedAudioClip(m4aBytes: _validM4aBytes(), durationMs: 20000),
          ),
        );
        final outcome = await ticket.result;
        await createdCompleter.future;
        expect(outcome.isSuccess, isTrue);
        expect(records.commits, hasLength(1));
        expect(createdEvents, hasLength(1));
        expect(outcomes, hasLength(1));
        expect(timings, hasLength(1));
        expect(store.tasks, isEmpty);
        expect(store.stagedAudio, isEmpty);
        expect(coord.isIdle, isTrue);
        expect(
          coord.hasInFlightForSourceUri('http://127.0.0.1:45678/tok/1/ep.mkv'),
          isFalse,
        );
      },
    );

    test(
      'enqueue returns Err and does not queue when durable task persist fails',
      () async {
        final store = _InMemoryTaskStore()
          ..failUpsertWith = const EchoError(
            code: EchoErrorCode.storageError,
            message: 'disk full',
          );
        final extractor = _MockExtractionPort();
        final records = _MockLearningRecordPort();
        final coord = ClipSaveCoordinator(
          useCase: ClipUseCase(
            audioExtractionPort: extractor,
            learningRecords: records,
          ),
          taskStore: store,
        );
        addTearDown(coord.dispose);

        final res = await coord.enqueue(_cmd());
        expect(res.isErr, isTrue);
        expect(res.errorOrNull!.message, 'disk full');
        expect(coord.isIdle, isTrue);
        expect(extractor.requests, isEmpty);
        expect(records.commits, isEmpty);
      },
    );

    test(
      'rejects duplicate in-flight save and allows resubmission after failure',
      () async {
        final gate = Completer<Result<ExtractedAudioClip, EchoError>>();
        var calls = 0;
        final extractor = _MockExtractionPort()
          ..handler = (req, __, ___) {
            calls++;
            if (calls == 1) return gate.future;
            return Future<Result<ExtractedAudioClip, EchoError>>.value(
              Ok<ExtractedAudioClip, EchoError>(
                ExtractedAudioClip(
                  m4aBytes: _validM4aBytes(0x42),
                  durationMs: req.endMs - req.startMs,
                ),
              ),
            );
          };
        final records = _MockLearningRecordPort();
        final coord = ClipSaveCoordinator(
          useCase: ClipUseCase(
            audioExtractionPort: extractor,
            learningRecords: records,
          ),
        );
        addTearDown(coord.dispose);

        final first = await coord.enqueue(_cmd(title: 'First'));
        expect(first.isOk, isTrue);

        final dup = await coord.enqueue(_cmd(title: 'Renamed duplicate'));
        expect(dup.isErr, isTrue);
        expect(dup.errorOrNull!.message, contains('重复'));
        expect(coord.inFlightCount, 1);

        final other = await coord.enqueue(
          _cmd(title: 'Other', startMs: 40000, endMs: 50000),
        );
        expect(other.isOk, isTrue);
        expect(coord.inFlightCount, 2);

        gate.complete(
          const Err<ExtractedAudioClip, EchoError>(
            EchoError(code: EchoErrorCode.networkError, message: 'SMB timeout'),
          ),
        );
        final firstOut = await first.valueOrNull!.result;
        expect(firstOut.isFailure, isTrue);
        expect(firstOut.error!.message, 'SMB timeout');

        final otherOut = await other.valueOrNull!.result;
        expect(otherOut.isSuccess, isTrue);
        expect(records.commits, hasLength(1));
        expect(records.commits.single.request.clip.title, 'Other');

        final retry = await coord.enqueue(_cmd(title: 'Retry First'));
        expect(retry.isOk, isTrue);
        final retryOut = await retry.valueOrNull!.result;
        expect(retryOut.isSuccess, isTrue);
        expect(records.commits, hasLength(2));
      },
    );

    test(
      'serializes FIFO execution and preserves immutable originating libraryId across switches',
      () async {
        final order = <String>[];
        final firstGate = Completer<Result<ExtractedAudioClip, EchoError>>();
        var idx = 0;
        final extractor = _MockExtractionPort()
          ..handler = (req, __, ___) {
            idx++;
            order.add('start_$idx:${req.startMs}');
            if (idx == 1) return firstGate.future;
            return Future<Result<ExtractedAudioClip, EchoError>>.value(
              Ok<ExtractedAudioClip, EchoError>(
                ExtractedAudioClip(
                  m4aBytes: _validM4aBytes(),
                  durationMs: req.endMs - req.startMs,
                ),
              ),
            );
          };
        final records = _MockLearningRecordPort();
        final coord = ClipSaveCoordinator(
          useCase: ClipUseCase(
            audioExtractionPort: extractor,
            learningRecords: records,
          ),
        );
        addTearDown(coord.dispose);

        final t1 = (await coord.enqueue(
          _cmd(
            libraryId: StudyLibraryId.en,
            mediaId: 'm-en',
            startMs: 1000,
            endMs: 2000,
          ),
        ))
            .valueOrNull!;
        final t2 = (await coord.enqueue(
          _cmd(
            libraryId: StudyLibraryId.ja,
            mediaId: 'm-ja',
            startMs: 3000,
            endMs: 4000,
          ),
        ))
            .valueOrNull!;

        await Future<void>.delayed(Duration.zero);
        expect(order, <String>['start_1:1000']);

        firstGate.complete(
          Ok<ExtractedAudioClip, EchoError>(
            ExtractedAudioClip(m4aBytes: _validM4aBytes(), durationMs: 1000),
          ),
        );
        await Future.wait(<Future<ClipSaveOutcome>>[t1.result, t2.result]);
        expect(order, <String>['start_1:1000', 'start_2:3000']);
        expect(records.commits[0].libraryId, StudyLibraryId.en);
        expect(records.commits[1].libraryId, StudyLibraryId.ja);
      },
    );

    test(
      'cancelTask on queued and running tasks leaves zero orphan commits and releases URI waiter',
      () async {
        final gate = Completer<Result<ExtractedAudioClip, EchoError>>();
        final extractor = _MockExtractionPort()
          ..handler = (_, __, ___) => gate.future;
        final records = _MockLearningRecordPort();
        final coord = ClipSaveCoordinator(
          useCase: ClipUseCase(
            audioExtractionPort: extractor,
            learningRecords: records,
          ),
        );
        addTearDown(coord.dispose);

        const uri = 'http://127.0.0.1:45678/tok/1/ep.mkv';
        final running = (await coord.enqueue(
          _cmd(uri: uri, startMs: 1000, endMs: 2000),
        ))
            .valueOrNull!;
        final queued = (await coord.enqueue(
          _cmd(uri: uri, startMs: 5000, endMs: 6000),
        ))
            .valueOrNull!;

        var waiterDone = false;
        final idleWait = coord.waitForSourceUriIdle(uri).then((_) {
          waiterDone = true;
        });

        await Future<void>.delayed(Duration.zero);
        expect(waiterDone, isFalse);

        expect(coord.cancelTask(queued.taskId).isOk, isTrue);
        final qOut = await queued.result;
        expect(qOut.isCancelled, isTrue);
        expect(waiterDone, isFalse);

        expect(coord.cancelTask(running.taskId).isOk, isTrue);
        expect(extractor.tokens.single!.isCancelled, isTrue);
        gate.complete(
          Ok<ExtractedAudioClip, EchoError>(
            ExtractedAudioClip(m4aBytes: _validM4aBytes(), durationMs: 1000),
          ),
        );
        final rOut = await running.result;
        expect(rOut.isCancelled, isTrue);
        await idleWait;
        expect(waiterDone, isTrue);
        expect(records.commits, isEmpty);
      },
    );

    test(
      'recoverPendingTasks commits staged extracted audio even after source deletion and skips duplicate commits',
      () async {
        final store = _InMemoryTaskStore();
        final stagedRef = (await store.stageExtractedAudio(
          'task_extracted',
          _validM4aBytes(0x55),
        ))
            .valueOrNull!;
        await store.upsert(
          PersistedClipSaveTask(
            taskId: 'task_extracted',
            clipId: 'clip-extracted-1',
            cardId: 'card-extracted-1',
            dictationId: 'dict-extracted-1',
            libraryId: StudyLibraryId.en,
            mediaId: 'm-deleted',
            title: 'Already Extracted',
            startMs: 12000,
            endMs: 32000,
            transcriptText: 'Recovered line',
            translationText: '',
            segments: const <ClipTranscriptSegment>[],
            sourceScheme: 'local',
            sourceUri: '/nonexistent/deleted.mp4',
            createdAtMs: 1000,
            enqueuedAtMs: 1000,
            phase: ClipSaveTaskPhase.extracted,
            stagedAudioRef: stagedRef,
            extractedDurationMs: 20000,
          ),
        );
        await store.upsert(
          const PersistedClipSaveTask(
            taskId: 'task_already_committed',
            clipId: 'clip-dup-1',
            cardId: 'card-dup-1',
            dictationId: 'dict-dup-1',
            libraryId: StudyLibraryId.en,
            mediaId: 'm-existing',
            title: 'Already Committed',
            startMs: 1000,
            endMs: 5000,
            transcriptText: 'Dup line',
            translationText: '',
            segments: <ClipTranscriptSegment>[],
            sourceScheme: 'local',
            sourceUri: '/nonexistent/dup.mp4',
            createdAtMs: 1000,
            enqueuedAtMs: 1000,
          ),
        );
        await store.upsert(
          const PersistedClipSaveTask(
            taskId: 'task_pending_deleted_src',
            clipId: 'clip-missing-1',
            cardId: 'card-missing-1',
            dictationId: 'dict-missing-1',
            libraryId: StudyLibraryId.en,
            mediaId: 'm-gone',
            title: 'Missing Source',
            startMs: 5000,
            endMs: 25000,
            transcriptText: 'Gone line',
            translationText: '',
            segments: <ClipTranscriptSegment>[],
            sourceScheme: 'local',
            sourceUri: '/nonexistent/gone.mp4',
            createdAtMs: 1000,
            enqueuedAtMs: 1000,
          ),
        );

        final records = _MockLearningRecordPort();
        records.byClipId['clip-dup-1'] = ClipRecord(
          id: 'clip-dup-1',
          mediaId: 'm-existing',
          languageCode: 'en',
          title: 'Already Committed',
          startMs: 1000,
          endMs: 5000,
          transcriptJson: '[]',
          audioBlobHash: 'a' * 64,
          createdAt: 1000,
          updatedAt: 1000,
        );
        final extractor = _MockExtractionPort();
        final coord = ClipSaveCoordinator(
          useCase: ClipUseCase(
            audioExtractionPort: extractor,
            learningRecords: records,
          ),
          taskStore: store,
          sourceResolver: (task) async => const Err<ClipSaveResolvedSource, EchoError>(
            EchoError(
              code: EchoErrorCode.fileMoved,
              message: '原媒体文件已不存在',
            ),
          ),
        );
        addTearDown(coord.dispose);

        final outcomes = <ClipSaveOutcome>[];
        final sub = coord.outcomes.listen(outcomes.add);
        addTearDown(sub.cancel);

        final count = await coord.recoverPendingTasks();
        expect(count, 3);
        await coord.waitForIdle();

        // Only the staged extracted clip committed (no duplicate, no unplayable).
        expect(extractor.requests, isEmpty);
        expect(records.commits, hasLength(1));
        expect(records.commits.single.request.clip.id, 'clip-extracted-1');
        expect(store.tasks, isEmpty);
        expect(store.stagedAudio, isEmpty);

        final byId = <String, ClipSaveOutcome>{
          for (final o in outcomes) o.taskId: o,
        };
        expect(byId['task_extracted']!.isSuccess, isTrue);
        expect(byId['task_already_committed']!.isSuccess, isTrue);
        expect(byId['task_pending_deleted_src']!.isFailure, isTrue);
        expect(
          byId['task_pending_deleted_src']!.error!.message,
          contains('不存在'),
        );
      },
    );

    test(
      'deferDeleteIfInFlight delays SmartDelete until all saves for that media finish or cancel',
      () async {
        final gate1 = Completer<Result<ExtractedAudioClip, EchoError>>();
        final gate2 = Completer<Result<ExtractedAudioClip, EchoError>>();
        var call = 0;
        final extractor = _MockExtractionPort()
          ..handler = (_, __, ___) => (++call == 1 ? gate1.future : gate2.future);
        final records = _MockLearningRecordPort();
        final store = _InMemoryTaskStore();
        final deleted = <({String mediaId, SmartDeleteMode mode})>[];

        final coord = ClipSaveCoordinator(
          useCase: ClipUseCase(
            audioExtractionPort: extractor,
            learningRecords: records,
          ),
          taskStore: store,
          deferredDeleteExecutor: ({
            required libraryId,
            required mediaId,
            required mode,
          }) async {
            deleted.add((mediaId: mediaId, mode: mode));
            return const Ok<void, EchoError>(null);
          },
        );
        addTearDown(coord.dispose);

        // No active save -> delete runs immediately (returns false).
        expect(
          coord.deferDeleteIfInFlight(
            libraryId: StudyLibraryId.en,
            mediaId: 'm-idle',
            mode: SmartDeleteMode.keepLearningRecords,
          ),
          isFalse,
        );

        final t1 = (await coord.enqueue(
          _cmd(mediaId: 'm-busy', startMs: 1000, endMs: 21000),
        ))
            .valueOrNull!;
        final t2 = (await coord.enqueue(
          _cmd(mediaId: 'm-busy', startMs: 30000, endMs: 50000),
        ))
            .valueOrNull!;

        expect(
          coord.deferDeleteIfInFlight(
            libraryId: StudyLibraryId.en,
            mediaId: 'm-busy',
            mode: SmartDeleteMode.keepLearningRecords,
          ),
          isTrue,
        );
        expect(deleted, isEmpty);

        // First save finishes -> delete MUST still wait for second save.
        gate1.complete(
          Ok<ExtractedAudioClip, EchoError>(
            ExtractedAudioClip(m4aBytes: _validM4aBytes(), durationMs: 20000),
          ),
        );
        await t1.result;
        expect(deleted, isEmpty);

        // Second save fails -> delete NOW executes per original semantics.
        gate2.complete(
          const Err<ExtractedAudioClip, EchoError>(
            EchoError(code: EchoErrorCode.fileMoved, message: 'externally deleted'),
          ),
        );
        await t2.result;
        await Future<void>.delayed(Duration.zero);
        expect(deleted, hasLength(1));
        expect(deleted.single.mediaId, 'm-busy');
        expect(deleted.single.mode, SmartDeleteMode.keepLearningRecords);
        expect(records.commits, hasLength(1));
      },
    );

    test(
      'dispose preserves persisted tasks for next-launch recovery and rejects subsequent enqueue',
      () async {
        final store = _InMemoryTaskStore();
        final gate = Completer<Result<ExtractedAudioClip, EchoError>>();
        final extractor = _MockExtractionPort()
          ..handler = (_, __, ___) => gate.future;
        final records = _MockLearningRecordPort();
        final coord = ClipSaveCoordinator(
          useCase: ClipUseCase(
            audioExtractionPort: extractor,
            learningRecords: records,
          ),
          taskStore: store,
        );

        final t1 = (await coord.enqueue(
          _cmd(startMs: 1000, endMs: 2000),
        ))
            .valueOrNull!;
        final t2 = (await coord.enqueue(
          _cmd(startMs: 3000, endMs: 4000),
        ))
            .valueOrNull!;
        await Future<void>.delayed(Duration.zero);

        final disposeFuture = coord.dispose();
        gate.complete(
          Ok<ExtractedAudioClip, EchoError>(
            ExtractedAudioClip(m4aBytes: _validM4aBytes(), durationMs: 1000),
          ),
        );
        await disposeFuture;

        expect((await t1.result).isCancelled, isTrue);
        expect((await t2.result).isCancelled, isTrue);
        expect(records.commits, isEmpty);
        // Persisted records survive dispose so next app launch recovers them.
        expect(store.tasks, hasLength(2));
        expect(
          (await coord.enqueue(_cmd(startMs: 9000, endMs: 10000))).isErr,
          isTrue,
        );
      },
    );
  });
}
