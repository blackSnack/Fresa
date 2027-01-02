import 'dart:convert';
import 'dart:typed_data';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:test/test.dart';

void main() {
  group('DriftSubtitleRepository non-destructive patches, FTS5 & SmartTranslation', () {
    late EchoDatabase db;
    late DriftSubtitleRepository repo;

    setUp(() async {
      db = EchoDatabase.inMemory();
      repo = DriftSubtitleRepository(db: db);
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm1',
              mediaType: 'video',
              title: 'Demo Film',
              sourceScheme: 'local',
              sourceUri: '/tmp/film.mp4',
              updatedAt: now,
            ),
          );
    });

    tearDown(() async {
      await db.close();
    });

    test(
        'binds bilingual subtitle, persists offset & patches without mutating source, and updates FTS5',
        () async {
      const bilingualSrt = '''
1
00:00:01,000 --> 00:00:04,000
Hello world!
你好世界！

2
00:00:05,000 --> 00:00:08,000
Dark matter cartographer.
暗物质制图师。
''';
      final bytes = Uint8List.fromList(utf8.encode(bilingualSrt));
      final bindRes = await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: bytes,
        fileName: 'bilingual.srt',
        splitBilingual: true,
        secondaryLanguageCode: 'zh',
      );
      expect(bindRes.isOk, isTrue);
      expect(await db.searchSubtitleFts('cartographer'), hasLength(1));

      expect(
        (await repo.updateSecondaryOffset(mediaId: 'm1', offsetMs: 300)).isOk,
        isTrue,
      );

      final trackBefore = (await repo.loadAlignedTrack('m1')).valueOrNull!;
      expect(trackBefore.secondaryOffsetMs, 300);
      expect(
        (await repo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: trackBefore.primaryBindingId!,
          cueIndex: 1,
          editedText: 'Dark matter navigator.',
          editedTrans: '暗物质领航员。',
        ))
            .isOk,
        isTrue,
      );

      final trackAfter = (await repo.loadAlignedTrack('m1')).valueOrNull!;
      expect(trackAfter.cues[1].text, 'Dark matter navigator.');
      expect(trackAfter.cues[1].translation, '暗物质领航员。');
      expect(await db.searchSubtitleFts('navigator'), hasLength(1));
      expect(await db.searchSubtitleFts('cartographer'), isEmpty);
    });

    test('patch timestamps stay anchored pre-offset and validate bounds', () async {
      const srt = '1\n00:00:01,000 --> 00:00:03,000\nHello world.\n';
      final bind = await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(srt)),
        fileName: 'demo.en.srt',
      );
      final bindingId = bind.valueOrNull!.primaryBindingId!;

      expect(
        (await repo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: bindingId,
          cueIndex: 0,
          startMs: 1200,
          endMs: 3200,
          editedText: 'Hello Echo.',
        ))
            .isOk,
        isTrue,
      );
      await repo.updateTrackOffset(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        offsetMs: 500,
      );
      final snap1 =
          (await repo.loadEffectiveSnapshot(StudyLibraryId('en'), 'm1'))
              .valueOrNull!;
      expect(snap1.cues.single.text, 'Hello Echo.');
      expect(snap1.cues.single.startMs, 1700);
      expect(snap1.cues.single.endMs, 3700);

      await repo.updateTrackOffset(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        offsetMs: -200,
      );
      final snap2 =
          (await repo.loadEffectiveSnapshot(StudyLibraryId('en'), 'm1'))
              .valueOrNull!;
      expect(snap2.cues.single.startMs, 1000);
      expect(snap2.cues.single.endMs, 3000);

      expect(
        (await repo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: 'nonexistent',
          cueIndex: 0,
          editedText: 'Nope',
        ))
            .isErr,
        isTrue,
      );
      expect(
        (await repo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: bindingId,
          cueIndex: 0,
          startMs: -1,
        ))
            .isErr,
        isTrue,
      );
      expect(
        (await repo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: bindingId,
          cueIndex: 0,
          startMs: 4000,
          endMs: 2000,
        ))
            .isErr,
        isTrue,
      );
      expect(
        (await repo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: bindingId,
          cueIndex: 999,
          editedText: 'Ghost',
        ))
            .isErr,
        isTrue,
      );
    });

    test('autoAlignSecondaryTrack clears stale timeline_map and honors primary map', () async {
      const enSrt =
          '1\n00:00:01,000 --> 00:00:03,000\nLine one.\n\n'
          '2\n00:00:05,000 --> 00:00:07,000\nLine two.\n';
      const zhSrt =
          '1\n00:00:02,000 --> 00:00:04,000\n第一句。\n\n'
          '2\n00:00:06,000 --> 00:00:08,000\n第二句。\n';
      final priBind = (await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enSrt)),
        fileName: 'demo.en.srt',
      ))
          .valueOrNull!;
      final secBind = (await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: Uint8List.fromList(utf8.encode(zhSrt)),
        fileName: 'demo.zh.srt',
      ))
          .valueOrNull!;
      final secBindingId = secBind.secondaryBindingId!;
      await db.setSetting(
        'subtitle.timeline_map.$secBindingId',
        jsonEncode(
          const SubtitleTimelineMap(
            scale: 1.0,
            segments: <SubtitleTimelineSegment>[
              SubtitleTimelineSegment(
                startCueIndex: 0,
                endCueIndex: 0,
                offsetMs: 5000,
              ),
              SubtitleTimelineSegment(
                startCueIndex: 1,
                endCueIndex: 1,
                offsetMs: -3000,
              ),
            ],
          ).toJson(),
        ),
      );
      final estRes = await repo.autoAlignSecondaryTrack('m1');
      expect(estRes.isOk, isTrue);
      expect(estRes.valueOrNull!.appliedOffsetMs, -1000);
      expect(await db.getSetting('subtitle.timeline_map.$secBindingId'), isNull);

      await db.setSetting(
        'subtitle.timeline_map.${priBind.primaryBindingId!}',
        jsonEncode(
          const SubtitleTimelineMap(
            scale: 1.0,
            segments: <SubtitleTimelineSegment>[
              SubtitleTimelineSegment(
                startCueIndex: 0,
                endCueIndex: 1,
                offsetMs: 3000,
              ),
            ],
          ).toJson(),
        ),
      );
      final shiftedRes = await repo.autoAlignSecondaryTrack('m1');
      expect(shiftedRes.isOk, isTrue);
      expect(shiftedRes.valueOrNull!.appliedOffsetMs, 2000);
    });

    test(
        'autoAlignSecondaryTrack preserves primary framerate scale and multi-segment timelineMap (#263)',
        () async {
      String fmtSrt(int ms) {
        final h = ms ~/ 3600000;
        final m = (ms % 3600000) ~/ 60000;
        final s = (ms % 60000) ~/ 1000;
        final rem = ms % 1000;
        return '${h.toString().padLeft(2, '0')}:'
            '${m.toString().padLeft(2, '0')}:'
            '${s.toString().padLeft(2, '0')},'
            '${rem.toString().padLeft(3, '0')}';
      }

      final enBuf = StringBuffer();
      final zhBuf = StringBuffer();
      for (var i = 0; i < 10; i++) {
        final s = 10000 + i * 30000;
        final e = s + 2500;
        enBuf.writeln('${i + 1}');
        enBuf.writeln('${fmtSrt(s)} --> ${fmtSrt(e)}');
        enBuf.writeln('Line ${i + 1}.');
        enBuf.writeln();
        // Secondary starts 1000ms later in the same pre-scale subtitle space.
        zhBuf.writeln('${i + 1}');
        zhBuf.writeln('${fmtSrt(s + 1000)} --> ${fmtSrt(e + 1000)}');
        zhBuf.writeln('第${i + 1}句。');
        zhBuf.writeln();
      }

      final priBind = (await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enBuf.toString())),
        fileName: 'drift.en.srt',
      ))
          .valueOrNull!;
      final secBind = (await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: Uint8List.fromList(utf8.encode(zhBuf.toString())),
        fileName: 'drift.zh.srt',
      ))
          .valueOrNull!;

      const scale = 25.0 / 23.976;
      await db.setSetting(
        'subtitle.timeline_map.${priBind.primaryBindingId!}',
        jsonEncode(
          const SubtitleTimelineMap(
            scale: scale,
            segments: <SubtitleTimelineSegment>[
              SubtitleTimelineSegment(
                startCueIndex: 0,
                endCueIndex: 4,
                offsetMs: 500,
              ),
              SubtitleTimelineSegment(
                startCueIndex: 5,
                endCueIndex: 9,
                offsetMs: 3500,
              ),
            ],
          ).toJson(),
        ),
      );

      final alignedRes = await repo.autoAlignSecondaryTrack('m1');
      expect(alignedRes.isOk, isTrue);
      final track = alignedRes.valueOrNull!.track;
      expect(track.secondaryScale, closeTo(scale, 0.0001));
      expect(track.secondarySegmentCount, 2);
      // Every cue from beginning, middle, and end retains its bilingual translation.
      for (final i in <int>[0, 4, 5, 9]) {
        expect(track.cues[i].translation, '第${i + 1}句。');
      }
      // Verify persisted secondary map keeps exact scale & segment jump.
      final rawSecMap = await db
          .getSetting('subtitle.timeline_map.${secBind.secondaryBindingId!}');
      expect(rawSecMap, isNotNull);
      final secMap = SubtitleTimelineMap.fromJson(
        jsonDecode(rawSecMap!) as Map<String, dynamic>,
      );
      expect(secMap.scale, closeTo(scale, 0.0001));
      expect(secMap.segments.length, 2);
      expect(secMap.segments[1].offsetMs - secMap.segments[0].offsetMs, 3000);
    });

    test('SmartTranslationService retry-once, zero-write on error, and cache hit against SQLite', () async {
      const srt = '''
1
00:00:01,000 --> 00:00:02,000
Line one.

2
00:00:03,000 --> 00:00:04,000
Line two.

3
00:00:05,000 --> 00:00:06,000
Line three.
''';
      await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(srt)),
        fileName: 'en.srt',
        originType: SubtitleOriginType.onlineDl,
      );

      var failCalls = 0;
      final brokenProvider = InMemorySubtitleTranslationProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'mem_tx_missing',
          domain: ServiceDomains.subtitleTranslation,
          typeId: 'fake.translation.memory',
          displayName: 'Memory TX Broken',
          enabled: true,
        ),
        translateHandler: (src, tgt, items, cancelToken) async {
          failCalls++;
          return Ok<GatewayTranslationResponse, EchoError>(
            GatewayTranslationResponse(
              translations: <GatewayTranslationCue>[
                GatewayTranslationCue(index: items.first.index, text: '仅第一句'),
              ],
              cachedCount: 0,
              translatedCount: 1,
            ),
          );
        },
      );
      final brokenService = SmartTranslationService(
        repository: repo,
        translationProvider: brokenProvider,
        batchSize: 2,
      );
      final failRes = await brokenService.translateMediaSecondaryTrack(
        mediaId: 'm1',
        targetLanguageCode: 'zh',
      );
      expect(failRes.isErr, isTrue);
      expect(failCalls, 2);
      expect(
        (await repo.loadAlignedTrack('m1')).valueOrNull!.secondaryBindingId,
        isNull,
      );

      var batchCalls = 0;
      final okProvider = InMemorySubtitleTranslationProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'mem_tx_retry_ok',
          domain: ServiceDomains.subtitleTranslation,
          typeId: 'fake.translation.memory',
          displayName: 'Memory TX',
          enabled: true,
        ),
        translateHandler: (src, tgt, items, cancelToken) async {
          batchCalls++;
          if (batchCalls == 1) {
            return Ok<GatewayTranslationResponse, EchoError>(
              GatewayTranslationResponse(
                translations: <GatewayTranslationCue>[
                  GatewayTranslationCue(index: items.first.index, text: '第一句'),
                ],
                cachedCount: 0,
                translatedCount: 1,
              ),
            );
          }
          return Ok<GatewayTranslationResponse, EchoError>(
            GatewayTranslationResponse(
              translations: items
                  .map(
                    (i) => GatewayTranslationCue(
                      index: i.index,
                      text: '译文_${i.index}',
                    ),
                  )
                  .toList(growable: false),
              cachedCount: 0,
              translatedCount: items.length,
            ),
          );
        },
      );
      final service = SmartTranslationService(
        repository: repo,
        translationProvider: okProvider,
        batchSize: 2,
      );
      final okRes = await service.translateMediaSecondaryTrack(
        mediaId: 'm1',
        targetLanguageCode: 'zh',
      );
      expect(okRes.isOk, isTrue);
      expect(batchCalls, 3);
      final repeat = await service.translateMediaSecondaryTrack(
        mediaId: 'm1',
        targetLanguageCode: 'zh',
      );
      expect(repeat.isOk, isTrue);
      expect(repeat.valueOrNull!.fromLocalCache, isTrue);
      expect(batchCalls, 3);
    });

    test('supports independent primary/secondary delays and mutually exclusive slot candidates', () async {
      const enA = '1\n00:00:01,000 --> 00:00:04,000\nTrack A hello\n';
      const enB = '1\n00:00:02,000 --> 00:00:05,000\nTrack B world\n';
      const zhA = '1\n00:00:01,000 --> 00:00:04,000\n中文一\n';

      await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enA)),
        fileName: 'Shameless.S01E01.BluRay.srt',
      );
      await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enB)),
        fileName: 'Shameless.S01E01.WEB-DL.srt',
        originType: SubtitleOriginType.onlineDl,
      );
      await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: Uint8List.fromList(utf8.encode(zhA)),
        fileName: 'zh.srt',
      );

      final pOff = await repo.updateTrackOffset(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        offsetMs: 500,
      );
      expect(pOff.valueOrNull!.primaryOffsetMs, 500);
      expect(pOff.valueOrNull!.secondaryOffsetMs, 0);
      expect(pOff.valueOrNull!.cues.first.startMs, 2500);

      final candidates = (await repo.listSlotCandidates(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
      ))
          .valueOrNull!;
      expect(candidates, hasLength(2));
      expect(candidates.where((c) => c.isActive), hasLength(1));

      final switched = await repo.activateSlotCandidate(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        candidateId: candidates.last.id,
      );
      expect(switched.valueOrNull!.cues.first.text, 'Track A hello');

      final deactivated = await repo.deactivateSlot(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
      );
      expect(deactivated.valueOrNull!.primaryBindingId, isNull);
    });

    test('bindLocalSubtitle keeps unknown secondary language as und when unspecified', () async {
      const bilingual = '1\n00:00:01,000 --> 00:00:03,000\nHello world!\n你好世界！\n';
      final res = await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'und',
        bytes: Uint8List.fromList(utf8.encode(bilingual)),
        fileName: 'movie.srt',
        splitBilingual: true,
      );
      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.primaryLanguageCode, 'und');
      expect(res.valueOrNull!.secondaryLanguageCode, 'und');
    });

    test('partial second saveCuePatch rejects inverted bounds against existing patch', () async {
      const srt = '1\n00:00:01,000 --> 00:00:03,000\nHello world.\n';
      final bind = await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(srt)),
        fileName: 'demo.en.srt',
      );
      final bindingId = bind.valueOrNull!.primaryBindingId!;
      expect(
        (await repo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: bindingId,
          cueIndex: 0,
          startMs: 2500,
          endMs: 3500,
        ))
            .isOk,
        isTrue,
      );
      expect(
        (await repo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: bindingId,
          cueIndex: 0,
          endMs: 2000,
        ))
            .isErr,
        isTrue,
      );
    });

    test('autoAlignTrackWithAudio returns Err and does not mutate DB when unreliable', () async {
      const srt = '1\n00:00:02,000 --> 00:00:04,000\nHello world.\n';
      await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: Uint8List.fromList(utf8.encode(srt)),
        fileName: 'demo.zh.srt',
      );
      await repo.updateTrackOffset(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        offsetMs: 400,
      );
      final alignRes = await repo.autoAlignTrackWithAudio(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        envelope: AudioSpeechEnvelope(frameMs: 100, levels: Uint8List(200)),
      );
      expect(alignRes.isErr, isTrue);
      expect(
        (await repo.loadAlignedTrack('m1')).valueOrNull!.secondaryOffsetMs,
        400,
      );
    });
  });
}
