import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:adapter_storage/src/database_connection_pool.dart';
import 'package:adapter_storage/src/sqlite_media_library_adapter.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:test/test.dart';

String _buildSrt(List<ParsedSubtitleCue> cues) {
  String fmt(int ms) {
    final c = ms < 0 ? 0 : ms;
    final h = c ~/ 3600000;
    final m = (c % 3600000) ~/ 60000;
    final s = (c % 60000) ~/ 1000;
    final millis = c % 1000;
    return '${h.toString().padLeft(2, '0')}:'
        '${m.toString().padLeft(2, '0')}:'
        '${s.toString().padLeft(2, '0')},'
        '${millis.toString().padLeft(3, '0')}';
  }

  final buf = StringBuffer();
  for (final cue in cues) {
    buf
      ..writeln('${cue.index}')
      ..writeln('${fmt(cue.startMs)} --> ${fmt(cue.endMs)}')
      ..writeln(cue.text)
      ..writeln();
  }
  return buf.toString();
}

({AudioSpeechEnvelope env, List<ParsedSubtitleCue> cues, String srt})
    _buildAlignFixture({
  required int durationMs,
  required int cueCount,
  required int shiftMs,
  String prefix = 'Dialogue',
}) {
  final spans = <AudioSpeechSpan>[];
  final cues = <ParsedSubtitleCue>[];
  final stepMs = (durationMs - 15000) ~/ cueCount;
  var seed = 42;
  int nextRand(int max) {
    seed = (seed * 1103515245 + 12345) & 0x7fffffff;
    return seed % max;
  }

  var cursor = 3000;
  for (var i = 0; i < cueCount; i++) {
    final subStart = cursor + 500 + nextRand(stepMs);
    final subEnd = subStart + 1000 + nextRand(1800);
    cursor = subEnd;
    if (subEnd + 10000 >= durationMs) break;
    final aStart = subStart + shiftMs;
    final aEnd = subEnd + shiftMs;
    if (aStart >= 0 && aEnd <= durationMs) {
      spans.add(AudioSpeechSpan(startMs: aStart, endMs: aEnd));
    }
    cues.add(ParsedSubtitleCue(
      index: i + 1,
      startMs: subStart,
      endMs: subEnd,
      text: '$prefix token${i + 1} line.',
    ));
  }
  final env = AudioSpeechEnvelope.fromSpeechSpans(
    spans,
    durationMs: durationMs,
    frameMs: 100,
    isNeuralVad: true,
  );
  return (env: env, cues: cues, srt: _buildSrt(cues));
}

void main() {
  late Directory tempDir;
  late SqliteStorageBundle bundle;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_align_guard_test_');
    bundle = SqliteStorageBundle.open(rootDir: tempDir);
  });

  tearDown(() async {
    await bundle.closeAll();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<String> createMedia(StudyLibraryId libId, String name) async {
    final f = File('${tempDir.path}${Platform.pathSeparator}$name.mp4')
      ..writeAsBytesSync(const <int>[1, 2, 3, 4]);
    final res = await bundle.mediaLibrary.importMediaItem(
      libId,
      NewMediaItemRequest(
        mediaType: 'video',
        title: name,
        sourceScheme: MediaSourceScheme.local,
        sourceUri: f.path,
      ),
    );
    expect(res.isOk, isTrue);
    return res.valueOrNull!.id;
  }

  group('SqliteSubtitleRepositoryAdapter.autoAlignTrackWithAudio (#230)', () {
    test('aligns single track, preserves manual offset override, and keeps library isolation', () async {
      final enLib = StudyLibraryId('en');
      final jaLib = StudyLibraryId('ja');
      final enMedia = await createMedia(enLib, 'en_ep1');
      final jaMedia = await createMedia(jaLib, 'ja_ep1');

      final enRepo = bundle.subtitleRepositoryFor(enLib);
      final jaRepo = bundle.subtitleRepositoryFor(jaLib);

      final fixture = _buildAlignFixture(
        durationMs: 10 * 60 * 1000,
        cueCount: 120,
        shiftMs: 2400,
        prefix: 'Cartographer',
      );
      final enBind = await enRepo.bindLocalSubtitle(
        mediaId: enMedia,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(fixture.srt)),
        fileName: 'en_ep1.srt',
      );
      expect(enBind.isOk, isTrue);

      final jaBind = await jaRepo.bindLocalSubtitle(
        mediaId: jaMedia,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'ja',
        bytes: Uint8List.fromList(utf8.encode(fixture.srt)),
        fileName: 'ja_ep1.srt',
      );
      expect(jaBind.isOk, isTrue);

      final alignRes = await enRepo.autoAlignTrackWithAudio(
        mediaId: enMedia,
        slot: SubtitleSlot.primaryTarget,
        envelope: fixture.env,
      );
      expect(alignRes.isOk, isTrue, reason: '${alignRes.errorOrNull}');
      expect(alignRes.valueOrNull!.appliedOffsetMs, closeTo(2400, 150));

      // Study library isolation: ja track offset remains 0.
      final jaTrack = (await jaRepo.loadAlignedTrack(jaMedia)).valueOrNull!;
      expect(jaTrack.primaryOffsetMs, 0);

      // Snapshot consistency (#153) reflects the new offset.
      final snap = (await bundle.subtitleSnapshot.loadEffectiveSnapshot(
        enLib,
        enMedia,
      ))
          .valueOrNull!;
      expect(snap.primaryOffsetMs, closeTo(2400, 150));

      // Manual delay still overrides cleanly after auto-align.
      final manualRes = await enRepo.updateTrackOffset(
        mediaId: enMedia,
        slot: SubtitleSlot.primaryTarget,
        offsetMs: -500,
      );
      expect(manualRes.isOk, isTrue);
      final afterManual = (await enRepo.loadAlignedTrack(enMedia)).valueOrNull!;
      expect(afterManual.primaryOffsetMs, -500);
    });

    test('rebuilds FTS accurately when dual tracks are bound', () async {
      final enLib = StudyLibraryId('en');
      final mediaId = await createMedia(enLib, 'dual_ep1');
      final repo = bundle.subtitleRepositoryFor(enLib);

      final primaryFixture = _buildAlignFixture(
        durationMs: 5 * 60 * 1000,
        cueCount: 60,
        shiftMs: 2000,
        prefix: 'PrimaryWord',
      );
      // Secondary cues are already at audio timestamps (+2000ms), so before
      // primary alignment they may be misaligned; after primary alignment they
      // line up cleanly and FTS must reflect the aligned translations.
      final secCues = primaryFixture.cues
          .map((c) => ParsedSubtitleCue(
                index: c.index,
                startMs: c.startMs + 2000,
                endMs: c.endMs + 2000,
                text: 'TranslatedLine${c.index}',
              ))
          .toList(growable: false);

      expect(
        (await repo.bindLocalSubtitle(
          mediaId: mediaId,
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'en',
          bytes: Uint8List.fromList(utf8.encode(primaryFixture.srt)),
          fileName: 'p.srt',
        ))
            .isOk,
        isTrue,
      );
      expect(
        (await repo.bindLocalSubtitle(
          mediaId: mediaId,
          slot: SubtitleSlot.secondaryNative,
          languageCode: 'zh',
          bytes: Uint8List.fromList(utf8.encode(_buildSrt(secCues))),
          fileName: 's.srt',
        ))
            .isOk,
        isTrue,
      );

      final alignRes = await repo.autoAlignTrackWithAudio(
        mediaId: mediaId,
        slot: SubtitleSlot.primaryTarget,
        envelope: primaryFixture.env,
      );
      expect(alignRes.isOk, isTrue, reason: '${alignRes.errorOrNull}');
      expect(alignRes.valueOrNull!.appliedOffsetMs, closeTo(2000, 150));

      final track = (await repo.loadAlignedTrack(mediaId)).valueOrNull!;
      expect(track.cues.first.translation, contains('TranslatedLine1'));
    });

    test('cancelling mid-flight aborts without writing stale offset to SQLite', () async {
      final pool = StorageDatabasePool(rootDir: tempDir);
      addTearDown(pool.closeAll);
      final enLib = StudyLibraryId('en');
      final mediaLib = SqliteMediaLibraryAdapter(pool: pool);
      final f = File('${tempDir.path}${Platform.pathSeparator}cancel_ep1.mp4')
        ..writeAsBytesSync(const <int>[1, 2, 3, 4]);
      final mediaRes = await mediaLib.importMediaItem(
        enLib,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'cancel_ep1',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: f.path,
        ),
      );
      expect(mediaRes.isOk, isTrue);
      final mediaId = mediaRes.valueOrNull!.id;

      final phase2Entered = Completer<void>();
      final releasePhase2 = Completer<void>();
      final repo = SqliteSubtitleRepositoryAdapter(
        pool: pool,
        libraryId: enLib,
        alignTimelineRunner: ({
          required AudioSpeechEnvelope envelope,
          required List<ParsedSubtitleCue> cues,
          required int maxShiftMs,
        }) async {
          phase2Entered.complete();
          await releasePhase2.future;
          return AudioSubtitleAligner.alignTimeline(
            envelope: envelope,
            cues: cues,
            maxShiftMs: maxShiftMs,
          );
        },
      );

      final fixture = _buildAlignFixture(
        durationMs: 30 * 60 * 1000,
        cueCount: 400,
        shiftMs: 3000,
      );
      expect(
        (await repo.bindLocalSubtitle(
          mediaId: mediaId,
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'en',
          bytes: Uint8List.fromList(utf8.encode(fixture.srt)),
          fileName: 'cancel.srt',
        ))
            .isOk,
        isTrue,
      );

      final token = CancelToken();
      final fut = repo.autoAlignTrackWithAudio(
        mediaId: mediaId,
        slot: SubtitleSlot.primaryTarget,
        envelope: fixture.env,
        cancelToken: token,
      );
      // Deterministically wait until Phase 1 snapshot has completed and
      // Phase 2 is in flight before cancelling.
      await phase2Entered.future;
      token.cancel('user cancelled');
      releasePhase2.complete();

      final res = await fut;
      expect(res.isErr, isTrue);
      expect(res.errorOrNull!.code, EchoErrorCode.cancelled);

      final track = (await repo.loadAlignedTrack(mediaId)).valueOrNull!;
      expect(track.primaryOffsetMs, 0);
    });

    test('aborts stale writeback if manual offset changes mid-flight, and recovers cleanly on retry', () async {
      final pool = StorageDatabasePool(rootDir: tempDir);
      addTearDown(pool.closeAll);
      final enLib = StudyLibraryId('en');
      final mediaLib = SqliteMediaLibraryAdapter(pool: pool);
      final f = File('${tempDir.path}${Platform.pathSeparator}retry_stale_ep1.mp4')
        ..writeAsBytesSync(const <int>[1, 2, 3, 4]);
      final mediaRes = await mediaLib.importMediaItem(
        enLib,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'retry_stale_ep1',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: f.path,
        ),
      );
      expect(mediaRes.isOk, isTrue);
      final mediaId = mediaRes.valueOrNull!.id;

      Completer<void>? phase2Entered;
      Completer<void>? releasePhase2;
      final repo = SqliteSubtitleRepositoryAdapter(
        pool: pool,
        libraryId: enLib,
        alignTimelineRunner: ({
          required AudioSpeechEnvelope envelope,
          required List<ParsedSubtitleCue> cues,
          required int maxShiftMs,
        }) async {
          final entered = phase2Entered;
          if (entered != null && !entered.isCompleted) {
            entered.complete();
          }
          final release = releasePhase2;
          if (release != null) {
            await release.future;
          }
          return AudioSubtitleAligner.alignTimeline(
            envelope: envelope,
            cues: cues,
            maxShiftMs: maxShiftMs,
          );
        },
      );

      final fixture = _buildAlignFixture(
        durationMs: 30 * 60 * 1000,
        cueCount: 400,
        shiftMs: 3200,
      );
      expect(
        (await repo.bindLocalSubtitle(
          mediaId: mediaId,
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'en',
          bytes: Uint8List.fromList(utf8.encode(fixture.srt)),
          fileName: 'retry.srt',
        ))
            .isOk,
        isTrue,
      );

      // First attempt with empty/unreliable envelope returns error cleanly.
      final badRes = await repo.autoAlignTrackWithAudio(
        mediaId: mediaId,
        slot: SubtitleSlot.primaryTarget,
        envelope: AudioSpeechEnvelope(frameMs: 100, levels: Uint8List(50)),
      );
      expect(badRes.isErr, isTrue);

      // Concurrent manual offset update deterministically triggered AFTER
      // Phase 1 snapshot and BEFORE Phase 3 writeback must not be overwritten.
      phase2Entered = Completer<void>();
      releasePhase2 = Completer<void>();
      final inflight = repo.autoAlignTrackWithAudio(
        mediaId: mediaId,
        slot: SubtitleSlot.primaryTarget,
        envelope: fixture.env,
      );
      await phase2Entered.future;
      final manualRes = await repo.updateTrackOffset(
        mediaId: mediaId,
        slot: SubtitleSlot.primaryTarget,
        offsetMs: -750,
      );
      expect(manualRes.isOk, isTrue);
      releasePhase2.complete();

      final staleRes = await inflight;
      expect(staleRes.isErr, isTrue);
      expect(staleRes.errorOrNull!.code, EchoErrorCode.cancelled);

      final afterStale = (await repo.loadAlignedTrack(mediaId)).valueOrNull!;
      expect(afterStale.primaryOffsetMs, -750);

      // Retry after error/cancellation succeeds and persists aligned offset.
      phase2Entered = null;
      releasePhase2 = null;
      final retryRes = await repo.autoAlignTrackWithAudio(
        mediaId: mediaId,
        slot: SubtitleSlot.primaryTarget,
        envelope: fixture.env,
      );
      expect(retryRes.isOk, isTrue, reason: '${retryRes.errorOrNull}');
      expect(retryRes.valueOrNull!.appliedOffsetMs, closeTo(3200, 150));
    });

    test('detects same-millisecond manual offset change as stale writeback (updatedAt collision)', () async {
      final pool = StorageDatabasePool(rootDir: tempDir);
      addTearDown(pool.closeAll);
      final enLib = StudyLibraryId('en');
      final mediaLib = SqliteMediaLibraryAdapter(pool: pool);
      final f = File('${tempDir.path}${Platform.pathSeparator}same_ms_ep1.mp4')
        ..writeAsBytesSync(const <int>[1, 2, 3, 4]);
      final mediaRes = await mediaLib.importMediaItem(
        enLib,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'same_ms_ep1',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: f.path,
        ),
      );
      expect(mediaRes.isOk, isTrue);
      final mediaId = mediaRes.valueOrNull!.id;

      // Freeze clock at a single millisecond so bindLocalSubtitle and
      // updateTrackOffset produce the exact same updatedAt timestamp.
      const frozenMs = 1700000000000;
      final phase2Entered = Completer<void>();
      final releasePhase2 = Completer<void>();
      final repo = SqliteSubtitleRepositoryAdapter(
        pool: pool,
        libraryId: enLib,
        nowMs: () => frozenMs,
        alignTimelineRunner: ({
          required AudioSpeechEnvelope envelope,
          required List<ParsedSubtitleCue> cues,
          required int maxShiftMs,
        }) async {
          phase2Entered.complete();
          await releasePhase2.future;
          return AudioSubtitleAligner.alignTimeline(
            envelope: envelope,
            cues: cues,
            maxShiftMs: maxShiftMs,
          );
        },
      );

      final fixture = _buildAlignFixture(
        durationMs: 10 * 60 * 1000,
        cueCount: 120,
        shiftMs: 2400,
      );
      expect(
        (await repo.bindLocalSubtitle(
          mediaId: mediaId,
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'en',
          bytes: Uint8List.fromList(utf8.encode(fixture.srt)),
          fileName: 'same_ms.srt',
        ))
            .isOk,
        isTrue,
      );

      final inflight = repo.autoAlignTrackWithAudio(
        mediaId: mediaId,
        slot: SubtitleSlot.primaryTarget,
        envelope: fixture.env,
      );
      await phase2Entered.future;
      final manualRes = await repo.updateTrackOffset(
        mediaId: mediaId,
        slot: SubtitleSlot.primaryTarget,
        offsetMs: -600,
      );
      expect(manualRes.isOk, isTrue);
      releasePhase2.complete();

      final staleRes = await inflight;
      expect(staleRes.isErr, isTrue);
      expect(staleRes.errorOrNull!.code, EchoErrorCode.cancelled);

      final track = (await repo.loadAlignedTrack(mediaId)).valueOrNull!;
      expect(track.primaryOffsetMs, -600);
    });
  });
}
