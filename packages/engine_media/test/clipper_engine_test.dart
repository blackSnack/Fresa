import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:test/test.dart';

void main() {
  group('AudioExtractor & M4A 64kbps size budget', () {
    test(
        'StubM4aAudioExtractor emits ~80KB (<= 100KB) valid M4A for 10s clip and honors CancelToken',
        () async {
      final extractor = StubM4aAudioExtractor();
      final progressEvents = <TaskProgress>[];

      final res = await extractor.extractClip(
        sourceUri: '/tmp/sample.mp4',
        startMs: 1000,
        endMs: 11000,
        onProgress: progressEvents.add,
      );
      expect(res.isOk, isTrue);
      final clip = res.valueOrNull!;
      expect(clip.mimeType, 'audio/mp4');
      expect(clip.extension, 'm4a');
      expect(clip.m4aBytes.length, greaterThanOrEqualTo(75000));
      expect(clip.m4aBytes.length, lessThanOrEqualTo(100000));
      // Check ISO-BMFF 'ftypM4A ' header signature
      expect(String.fromCharCodes(clip.m4aBytes.sublist(4, 12)), 'ftypM4A ');
      expect(progressEvents.last.isDone, isTrue);

      final cancelToken = CancelToken()..cancel('user abort');
      final aborted = await extractor.extractClip(
        sourceUri: '/tmp/sample.mp4',
        startMs: 0,
        endMs: 5000,
        cancelToken: cancelToken,
      );
      expect(aborted.isErr, isTrue);
      expect(aborted.errorOrNull?.code, EchoErrorCode.cancelled);
    });

    test(
        'AudioContainerValidator validates ISO-BMFF ftyp M4A/MP4 headers and rejects invalid bytes',
        () {
      final validM4a = Uint8List.fromList(<int>[
        0x00, 0x00, 0x00, 0x18,
        0x66, 0x74, 0x79, 0x70, // ftyp
        0x4D, 0x34, 0x41, 0x20, // M4A
        0x00, 0x00, 0x00, 0x00,
        0x4D, 0x34, 0x41, 0x20,
        0x6D, 0x70, 0x34, 0x32,
      ]);
      expect(AudioContainerValidator.isValidMp4FtypHeader(validM4a), isTrue);
      expect(AudioContainerValidator.readMajorBrand(validM4a), 'M4A ');

      final validMp42 = Uint8List.fromList(<int>[
        0x00, 0x00, 0x00, 0x14,
        0x66, 0x74, 0x79, 0x70, // ftyp
        0x6D, 0x70, 0x34, 0x32, // mp42
        0x00, 0x00, 0x00, 0x00,
        0x69, 0x73, 0x6F, 0x6D,
      ]);
      expect(AudioContainerValidator.isValidMp4FtypHeader(validMp42), isTrue);
      expect(AudioContainerValidator.readMajorBrand(validMp42), 'mp42');

      expect(
        AudioContainerValidator.isValidMp4FtypHeader(
            Uint8List.fromList(<int>[1, 2, 3])),
        isFalse,
      );
      expect(
        AudioContainerValidator.isValidMp4FtypHeader(
          Uint8List.fromList(
              <int>[0, 0, 0, 16, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        ),
        isFalse,
      );
      expect(AudioContainerValidator.readMajorBrand(Uint8List(16)), isNull);
    });
  });

  group('MagneticSnapMath & WaveformExtractor', () {
    final cues = <CueTimeSpan>[
      const CueTimeSpan(startMs: 1000, endMs: 4200, label: 'Cue 1'),
      const CueTimeSpan(startMs: 4500, endMs: 8800, label: 'Cue 2'),
    ];

    test(
        'snaps In/Out handles within ±150ms, clamps [0, duration], pans & clamps zoom 1x–8x',
        () {
      expect(
        MagneticSnapMath.snapPosition(1120, cues: cues, toleranceMs: 150),
        1000,
      );
      expect(
        MagneticSnapMath.snapPosition(1250, cues: cues, toleranceMs: 150),
        1250,
      );

      final sel = MagneticSnapMath.adjustStart(
        current: const ClipSelection(startMs: 1000, endMs: 4200),
        rawStartMs: 4410,
        durationMs: 10000,
        cues: cues,
      );
      // Enforces min span 300ms cleanly
      expect(sel.endMs - sel.startMs, greaterThanOrEqualTo(300));

      final panned = MagneticSnapMath.panSelection(
        current: const ClipSelection(startMs: 8000, endMs: 9500),
        deltaMs: 2000,
        durationMs: 10000,
      );
      expect(panned.endMs, 10000);
      expect(panned.startMs, 8500);

      expect(MagneticSnapMath.clampZoom(0.2), 1.0);
      expect(MagneticSnapMath.clampZoom(12.0), 8.0);
      expect(MagneticSnapMath.clampZoom(3.5), 3.5);
    });

    test(
        'derives zoom range from video duration and shows a detail window at 100%',
        () {
      const hour = 3 * 60 * 60 * 1000;
      expect(
        MagneticSnapMath.deepestZoomSpanMs(
          durationMs: hour,
          maxClipDurationMs: 20000,
        ),
        MagneticSnapMath.detailZoomSpanMs,
      );
      expect(
        MagneticSnapMath.deepestZoomSpanMs(
          durationMs: 12000,
          maxClipDurationMs: 20000,
        ),
        MagneticSnapMath.detailZoomSpanMs,
      );
      // A very short video shorter than the detail window has nowhere to zoom.
      expect(
        MagneticSnapMath.deepestZoomSpanMs(
          durationMs: 2000,
          maxClipDurationMs: 20000,
        ),
        2000,
      );

      expect(
        MagneticSnapMath.spanForZoomProgress(
          durationMs: hour,
          maxClipDurationMs: 20000,
          progress: 0,
        ),
        hour,
      );
      expect(
        MagneticSnapMath.spanForZoomProgress(
          durationMs: hour,
          maxClipDurationMs: 20000,
          progress: 1,
        ),
        MagneticSnapMath.detailZoomSpanMs,
      );

      final mid = MagneticSnapMath.spanForZoomProgress(
        durationMs: 600000,
        maxClipDurationMs: 20000,
        progress: 0.5,
      );
      expect(mid, greaterThan(MagneticSnapMath.detailZoomSpanMs));
      expect(mid, lessThan(600000));
      expect(
        MagneticSnapMath.zoomProgressForSpan(
          durationMs: 600000,
          maxClipDurationMs: 20000,
          spanMs: mid,
        ),
        closeTo(0.5, 0.001),
      );
      expect(
        MagneticSnapMath.spanForZoomProgress(
          durationMs: 2000,
          maxClipDurationMs: 20000,
          progress: 0.8,
        ),
        2000,
      );
    });

    test(
        'handle adjustments stop at the max span instead of sliding the selection',
        () {
      const origin = ClipSelection(startMs: 5000, endMs: 15000);
      // Dragging Out far right at a 20s cap: end stops at start+20s.
      final cappedEnd = MagneticSnapMath.adjustEnd(
        current: origin,
        rawEndMs: 45000,
        durationMs: 60000,
        cues: cues,
        maxSpanMs: 20000,
      );
      expect(cappedEnd.startMs, 5000);
      expect(cappedEnd.endMs, 25000);

      // Dragging In far left with the same cap stops at end-20s.
      final cappedStart = MagneticSnapMath.adjustStart(
        current: origin,
        rawStartMs: 0,
        durationMs: 60000,
        cues: cues,
        maxSpanMs: 20000,
      );
      expect(cappedStart.endMs, 15000);
      expect(cappedStart.startMs, 0);
    });
  });

  group('ClipRepository orchestration & CAS deduplication', () {
    late EchoDatabase db;
    late DomainEventBus bus;

    setUp(() {
      db = EchoDatabase.inMemory();
      bus = DomainEventBus();
    });

    tearDown(() async {
      await bus.dispose();
      await db.close();
    });

    test(
        'persists clip, CAS blob ref_count, clip flashcard, dictation entry & emits ClipCreatedEvent',
        () async {
      final store = CasAssetStore(db: db);
      final repo = ClipRepository(
        db: db,
        casStore: store,
        extractor: StubM4aAudioExtractor(),
        eventBus: bus,
      );
      final events = <ClipCreatedEvent>[];
      final sub = bus.on<ClipCreatedEvent>().listen(events.add);

      final firstRes = await repo.createClip(
        mediaId: 'm-1',
        sourceUri: '/tmp/clip_src.mp4',
        languageCode: 'en',
        title: 'Dark matter clip',
        startMs: 1000,
        endMs: 11000,
        transcriptText: 'To take on board our new dark matter cartographer.',
        translationText: '欢迎新来的暗物质制图师登船。',
      );
      expect(firstRes.isOk, isTrue);
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(1));
      expect(await db.select(db.clips).get(), hasLength(1));
      expect(await db.select(db.assetBlobs).get(), hasLength(1));
      expect(
        (await db.select(db.assetBlobs).get()).single.refCount,
        1,
      );
      final cards = await db.select(db.flashcards).get();
      expect(cards, hasLength(1));
      expect(cards.single.cardType, 'clip');
      final dicts = await db.select(db.dictationItems).get();
      expect(dicts, hasLength(1));
      expect(dicts.single.sourceKind, 'intensive');

      // Second identical clip reuses single CAS asset blob with ref_count == 2
      final secondRes = await repo.createClip(
        mediaId: 'm-1',
        sourceUri: '/tmp/clip_src.mp4',
        languageCode: 'en',
        title: 'Dark matter clip copy',
        startMs: 1000,
        endMs: 11000,
        transcriptText: 'To take on board our new dark matter cartographer.',
      );
      expect(secondRes.isOk, isTrue);
      final blobs = await db.select(db.assetBlobs).get();
      expect(blobs, hasLength(1));
      expect(blobs.single.refCount, 2);

      await sub.cancel();
    });
  });
}
