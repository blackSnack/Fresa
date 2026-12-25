import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_library/feature_library.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final class _FakeSnapshotPort implements SubtitleSnapshotPort {
  _FakeSnapshotPort(this._builder);

  final EffectiveSubtitleSnapshot Function(
    StudyLibraryId libraryId,
    String mediaId,
    String cefrLevel,
  ) _builder;

  StudyLibraryId? lastLibraryId;
  String? lastMediaId;
  String? lastCefrLevel;
  int loadCount = 0;

  @override
  Future<Result<EffectiveSubtitleSnapshot, EchoError>> loadEffectiveSnapshot(
    StudyLibraryId libraryId,
    String mediaId, {
    String cefrLevel = 'B1',
  }) async {
    loadCount++;
    lastLibraryId = libraryId;
    lastMediaId = mediaId;
    lastCefrLevel = cefrLevel;
    return Ok<EffectiveSubtitleSnapshot, EchoError>(
      _builder(libraryId, mediaId, cefrLevel),
    );
  }

  @override
  Future<Result<void, EchoError>> saveCuePatch(
    StudyLibraryId libraryId, {
    required String bindingId,
    required int cueIndex,
    int? startMs,
    int? endMs,
    String? editedText,
    String? editedTrans,
  }) async =>
      const Ok<void, EchoError>(null);
}

void main() {
  late EchoDatabase db;
  late DomainEventBus bus;

  setUp(() async {
    db = EchoDatabase.inMemory();
    bus = DomainEventBus();
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await db.into(db.mediaItems).insert(
          MediaItemsCompanion.insert(
            id: 'm1',
            mediaType: 'video',
            title: 'Snapshot Contract Film',
            sourceScheme: 'local',
            sourceUri: '/videos/contract.mp4',
            durationMs: const Value(60000),
            updatedAt: now,
          ),
        );
  });

  tearDown(() async {
    await bus.dispose();
    await db.close();
  });

  group('LibraryRepository SubtitleSnapshotPort contract (#153)', () {
    test(
        'loadMediaDetail delegates to SubtitleSnapshotPort cue-for-cue and ms-for-ms and ignores raw subtitle.blob cache',
        () async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.subtitleBindings).insert(
            SubtitleBindingsCompanion.insert(
              id: 'sb_stale',
              mediaId: 'm1',
              slot: SubtitleSlot.primaryTarget.dbValue,
              originType: SubtitleOriginType.localFile.dbValue,
              languageCode: 'en',
              fileBlobHash: const Value('stale_hash'),
              updatedAt: now,
            ),
          );
      await db.setSetting(
        'subtitle.blob.stale_hash',
        jsonEncode(const <String, dynamic>{
          'cues': <Map<String, dynamic>>[
            <String, dynamic>{
              'index': 0,
              'startMs': 111,
              'endMs': 222,
              'text': 'STALE BYPASS TEXT',
            },
          ],
        }),
      );

      final expected = buildEffectiveSubtitleSnapshot(
        libraryId: StudyLibraryId('en'),
        mediaId: 'm1',
        cefrLevel: 'A2',
        primary: const RawSubtitleTrackData(
          bindingId: 'pb_1',
          languageCode: 'en',
          originType: 'local_file',
          offsetMs: 250,
          timelineMap: SubtitleTimelineMap(
            scale: 1.0,
            segments: <SubtitleTimelineSegment>[
              SubtitleTimelineSegment(
                startCueIndex: 0,
                endCueIndex: 5,
                offsetMs: 1000,
              ),
            ],
          ),
          rawCues: <ParsedSubtitleCue>[
            ParsedSubtitleCue(
              index: 2,
              startMs: 2000,
              endMs: 4000,
              text: '>> Original raw line.',
            ),
          ],
          patches: <SubtitleCuePatchRecord>[
            SubtitleCuePatchRecord(
              cueIndex: 2,
              startMs: 1800,
              endMs: 3800,
              editedText: 'Patched raw line.',
              editedTrans: '手动补丁译文',
            ),
          ],
        ),
        secondary: null,
      );

      final fakePort = _FakeSnapshotPort((_, __, ___) => expected);
      final repo = LibraryRepository(
        db: db,
        snapshotPort: fakePort,
        activeLanguageCode: 'en',
        cefrLevel: 'A2',
        sourceExistsCheck: (_, __) async => true,
      );

      final res = await repo.loadMediaDetail('m1');
      expect(res.isOk, isTrue);
      expect(fakePort.loadCount, 1);
      expect(fakePort.lastLibraryId?.value, 'en');
      expect(fakePort.lastMediaId, 'm1');
      expect(fakePort.lastCefrLevel, 'A2');

      final detail = res.valueOrNull!;
      expect(detail.primaryLanguageCode, 'en');
      expect(
        detail.primaryLanguageMatchStatus,
        SubtitleLanguageMatchStatus.matched,
      );
      expect(detail.isPrimaryLanguageMismatch, isFalse);
      expect(detail.cues, hasLength(expected.cues.length));
      for (var i = 0; i < expected.cues.length; i++) {
        expect(detail.cues[i].index, expected.cues[i].index);
        expect(detail.cues[i].startMs, expected.cues[i].startMs);
        expect(detail.cues[i].endMs, expected.cues[i].endMs);
        expect(detail.cues[i].text, expected.cues[i].text);
        expect(detail.cues[i].translation, expected.cues[i].translation);
      }
      expect(detail.cues.single.text, 'Patched raw line.');
      expect(detail.cues.single.startMs, 3050);
      expect(detail.cues.single.endMs, 5050);
    });

    test(
        'loadMediaDetail preserves secondary-only cues, pre-offset patches, and offsetMs via real SubtitleRepository',
        () async {
      final subRepo = SubtitleRepository(db: db);
      const zhSrt =
          '1\n00:00:01,000 --> 00:00:03,000\n第一句。\n\n'
          '2\n00:00:04,000 --> 00:00:06,000\n第二句。\n';
      final bindRes = await subRepo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: Uint8List.fromList(utf8.encode(zhSrt)),
        fileName: 'contract.zh.srt',
      );
      final secBindingId = bindRes.valueOrNull!.secondaryBindingId!;
      expect(
        (await subRepo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: secBindingId,
          cueIndex: 0,
          startMs: 1200,
          endMs: 3200,
          editedText: '修正第一句。',
        ))
            .isOk,
        isTrue,
      );
      expect(
        (await subRepo.updateTrackOffset(
          mediaId: 'm1',
          slot: SubtitleSlot.secondaryNative,
          offsetMs: 500,
        ))
            .isOk,
        isTrue,
      );

      final snap = (await subRepo.loadEffectiveSnapshot(
        StudyLibraryId('en'),
        'm1',
        cefrLevel: 'B1',
      ))
          .valueOrNull!;
      final repo = LibraryRepository(
        db: db,
        snapshotPort: subRepo,
        activeLanguageCode: 'en',
        cefrLevel: 'B1',
        sourceExistsCheck: (_, __) async => true,
      );
      final detail = (await repo.loadMediaDetail('m1')).valueOrNull!;

      expect(detail.primaryLanguageCode, isNull);
      expect(
        detail.primaryLanguageMatchStatus,
        SubtitleLanguageMatchStatus.unknown,
      );
      expect(detail.isPrimaryLanguageMismatch, isFalse);
      expect(detail.cues, hasLength(snap.cues.length));
      expect(detail.cues, hasLength(2));
      for (var i = 0; i < snap.cues.length; i++) {
        expect(detail.cues[i].index, snap.cues[i].index);
        expect(detail.cues[i].startMs, snap.cues[i].startMs);
        expect(detail.cues[i].endMs, snap.cues[i].endMs);
        expect(detail.cues[i].text, snap.cues[i].text);
        expect(detail.cues[i].translation, snap.cues[i].translation);
      }
      expect(detail.cues[0].text, '修正第一句。');
      expect(detail.cues[0].startMs, 1700);
      expect(detail.cues[0].endMs, 3700);
    });

    test('loadMediaDetail returns Err instead of throwing for invalid activeLanguageCode',
        () async {
      final repo = LibraryRepository(
        db: db,
        activeLanguageCode: 'und',
        sourceExistsCheck: (_, __) async => true,
      );
      final res = await repo.loadMediaDetail('m1');
      expect(res.isErr, isTrue);
      expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
    });
  });

  group('MediaDetailView language mismatch banner (#153)', () {
    Widget wrapWithPort({
      required SubtitleSnapshotPort port,
      String activeLanguageCode = 'en',
    }) {
      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      return ProviderScope(
        key: ValueKey<String>(
          'detail_scope_${activeLanguageCode}_${port.hashCode}',
        ),
        overrides: <Override>[
          libraryDatabaseProvider.overrideWithValue(db),
          libraryEventBusProvider.overrideWithValue(bus),
          librarySubtitleSnapshotPortProvider.overrideWithValue(port),
          libraryActiveLanguageCodeProvider
              .overrideWith((_) => activeLanguageCode),
          libraryActiveLevelLabelProvider.overrideWith((_) => 'B1'),
          sourceExistsCheckProvider.overrideWithValue((_, __) async => true),
        ],
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: Scaffold(
            body: MediaDetailView(
              mediaId: 'm1',
              onBack: () {},
              onOpenPlayer: (_, {initialPositionMs = 0}) {},
            ),
          ),
        ),
      );
    }

    EffectiveSubtitleSnapshot buildSnap(String? primaryLang) {
      return buildEffectiveSubtitleSnapshot(
        libraryId: StudyLibraryId('en'),
        mediaId: 'm1',
        cefrLevel: 'B1',
        primary: primaryLang == null
            ? null
            : RawSubtitleTrackData(
                bindingId: 'pb_1',
                languageCode: primaryLang,
                originType: 'local_file',
                rawCues: const <ParsedSubtitleCue>[
                  ParsedSubtitleCue(
                    index: 0,
                    startMs: 1000,
                    endMs: 3000,
                    text: 'Sample line.',
                  ),
                ],
              ),
        secondary: null,
      );
    }

    testWidgets(
        'shows detail_language_mismatch_banner when primary mismatches and keeps play CTA enabled',
        (tester) async {
      final jaPort = _FakeSnapshotPort((_, __, ___) => buildSnap('ja'));
      await tester.pumpWidget(wrapWithPort(port: jaPort));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('detail_language_mismatch_banner')),
        findsOneWidget,
      );
      expect(find.textContaining('AB'), findsOneWidget);
      expect(find.textContaining('听写'), findsOneWidget);

      final playButton = tester.widget<FilledButton>(
        find.byKey(const ValueKey<String>('detail_play_cta')),
      );
      expect(playButton.onPressed, isNotNull);
    });

    testWidgets(
        'hides detail_language_mismatch_banner when primary is und or matched',
        (tester) async {
      final undPort = _FakeSnapshotPort((_, __, ___) => buildSnap('und'));
      await tester.pumpWidget(wrapWithPort(port: undPort));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('detail_language_mismatch_banner')),
        findsNothing,
      );

      final enPort = _FakeSnapshotPort((_, __, ___) => buildSnap('en'));
      await tester.pumpWidget(wrapWithPort(port: enPort));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('detail_language_mismatch_banner')),
        findsNothing,
      );
    });
  });
}
