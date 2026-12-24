import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late SqliteStorageBundle bundle;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_f2_storage_test_');
    bundle = SqliteStorageBundle.open(rootDir: tempDir);
  });

  tearDown(() async {
    await bundle.closeAll();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  SubtitleRevision makeRevision({
    StudyLibraryId studyLanguage = StudyLibraryId.en,
    String mediaId = 'media-1',
    String bindingId = 'bind-1',
    String digest = 'digest-v1',
    String glossLang = 'zh-CN',
    String? packVersion = 'en-pack-1.0',
  }) {
    return SubtitleRevision.create(
      studyLanguage: studyLanguage,
      mediaId: mediaId,
      primaryTrackBindingId: bindingId,
      effectiveSubtitleDigest: digest,
      glossLanguage: LanguageTag(glossLang),
      activeResourcePackVersion: packVersion,
    ).valueOrNull!;
  }

  CueGlossSnapshot makeSnapshot(SubtitleRevision rev, String cueId, String gloss) {
    final sense = CoarseSense.create(
      senseId: 'cs:book:n:1',
      lemma: 'book',
      pos: 'n',
      shortGloss: gloss,
      glossLanguage: rev.glossLanguage,
    ).valueOrNull!;
    final entry = CueGlossTokenSnapshot.create(
      key: CueGlossEntryKey.create(
        subtitleRevision: rev,
        cueId: cueId,
        occurrenceIndex: 0,
        utf16Span: Utf16Span.create(start: 0, end: 4).valueOrNull!,
      ).valueOrNull!,
      surface: 'book',
      lemma: 'book',
      pos: 'n',
      tokenIndices: const <int>[0],
      decision: BlindRevealDecision.revealedByLayer0,
      familiarity: PersonalFamiliarityState.unknown,
      layer0Difficulty: ObjectiveCefrLevel.b2,
      coarseSense: sense,
    ).valueOrNull!;
    return CueGlossSnapshot.create(
      subtitleRevision: rev,
      cueId: cueId,
      entries: <CueGlossTokenSnapshot>[entry],
      computedAtMs: 500,
    ).valueOrNull!;
  }

  group('PersonalFamiliarityStorePort (real temp-dir WAL)', () {
    test('isolates personal familiarity per study library and supports CRUD/map lookup',
        () async {
      final enRecord = PersonalFamiliarityRecord.create(
        libraryId: StudyLibraryId.en,
        lemma: 'Book',
        state: PersonalFamiliarityState.mastered,
        source: FamiliaritySource.userExplicit,
        updatedAt: 100,
      ).valueOrNull!;
      final esRecord = PersonalFamiliarityRecord.create(
        libraryId: StudyLibraryId.es,
        lemma: 'book',
        state: PersonalFamiliarityState.learning,
        source: FamiliaritySource.cardCreated,
        updatedAt: 101,
      ).valueOrNull!;

      expect(
        (await bundle.personalFamiliarity
                .upsertFamiliarity(StudyLibraryId.en, enRecord))
            .isOk,
        isTrue,
      );
      expect(
        (await bundle.personalFamiliarity
                .upsertFamiliarity(StudyLibraryId.es, esRecord))
            .isOk,
        isTrue,
      );

      final enGot =
          (await bundle.personalFamiliarity.getFamiliarity(StudyLibraryId.en, 'book'))
              .valueOrNull;
      final esGot =
          (await bundle.personalFamiliarity.getFamiliarity(StudyLibraryId.es, 'book'))
              .valueOrNull;
      expect(enGot, equals(enRecord));
      expect(esGot, equals(esRecord));

      final mapRes = await bundle.personalFamiliarity
          .getFamiliarityMap(StudyLibraryId.en, <String>['book', 'missing']);
      expect(mapRes.isOk, isTrue);
      expect(
        mapRes.valueOrNull,
        equals(<String, PersonalFamiliarityState>{
          'book': PersonalFamiliarityState.mastered,
        }),
      );

      // Cross-library mismatch must fail loudly.
      final mismatch = await bundle.personalFamiliarity
          .upsertFamiliarity(StudyLibraryId.ja, enRecord);
      expect(mismatch.isErr, isTrue);
      expect(mismatch.errorOrNull?.code, EchoErrorCode.invalidInput);

      final filtered = await bundle.personalFamiliarity.listFamiliarities(
        StudyLibraryId.en,
        state: PersonalFamiliarityState.mastered,
      );
      expect(filtered.valueOrNull, hasLength(1));

      expect(
        (await bundle.personalFamiliarity
                .deleteFamiliarity(StudyLibraryId.en, 'book'))
            .isOk,
        isTrue,
      );
      expect(
        (await bundle.personalFamiliarity.getFamiliarity(StudyLibraryId.en, 'book'))
            .valueOrNull,
        isNull,
      );
      // Deleting from en does not touch es.
      expect(
        (await bundle.personalFamiliarity.getFamiliarity(StudyLibraryId.es, 'book'))
            .valueOrNull,
        equals(esRecord),
      );
    });
  });

  group('CueGlossCachePort (real temp-dir WAL)', () {
    test('isolates snapshots by study library and exact 6-tuple SubtitleRevision',
        () async {
      final revEn = makeRevision();
      final revOtherDigest = makeRevision(digest: 'digest-v2');
      final revEs = makeRevision(studyLanguage: StudyLibraryId.es);

      final snapEn = makeSnapshot(revEn, 'cue-1', '书');
      final snapEs = makeSnapshot(revEs, 'cue-1', 'libro');

      expect(
        (await bundle.cueGlossCache.putSnapshot(StudyLibraryId.en, snapEn)).isOk,
        isTrue,
      );
      expect(
        (await bundle.cueGlossCache.putSnapshot(StudyLibraryId.es, snapEs)).isOk,
        isTrue,
      );

      // Cross-library write rejected.
      final wrongLib =
          await bundle.cueGlossCache.putSnapshot(StudyLibraryId.ja, snapEn);
      expect(wrongLib.isErr, isTrue);
      expect(wrongLib.errorOrNull?.code, EchoErrorCode.invalidInput);

      // Exact revision hits; changed tuple misses cleanly.
      final hitEn =
          (await bundle.cueGlossCache.getSnapshot(StudyLibraryId.en, revEn, 'cue-1'))
              .valueOrNull;
      expect(hitEn, equals(snapEn));
      expect(hitEn!.entries.single.layer0Difficulty, ObjectiveCefrLevel.b2);
      expect(hitEn.entries.single.coarseSense?.objectiveLevel, isNull);

      expect(
        (await bundle.cueGlossCache
                .getSnapshot(StudyLibraryId.en, revOtherDigest, 'cue-1'))
            .valueOrNull,
        isNull,
      );
      expect(
        (await bundle.cueGlossCache.getSnapshot(StudyLibraryId.es, revEs, 'cue-1'))
            .valueOrNull,
        equals(snapEs),
      );

      // Pack-scoped deletion removes matching entries without affecting other libraries.
      final deletedPack = await bundle.cueGlossCache
          .deleteByResourcePackVersion(StudyLibraryId.en, 'en-pack-1.0');
      expect(deletedPack.valueOrNull, 1);
      expect(
        (await bundle.cueGlossCache.getSnapshot(StudyLibraryId.en, revEn, 'cue-1'))
            .valueOrNull,
        isNull,
      );
      expect(
        (await bundle.cueGlossCache.getSnapshot(StudyLibraryId.es, revEs, 'cue-1'))
            .valueOrNull,
        equals(snapEs),
      );

      // deleteByMedia and deleteByRevision cover lifecycle invalidation.
      final revNullPack = makeRevision(mediaId: 'media-2', packVersion: null);
      final snapNullPack = makeSnapshot(revNullPack, 'cue-9', '预订');
      expect(
        (await bundle.cueGlossCache.putSnapshot(StudyLibraryId.en, snapNullPack))
            .isOk,
        isTrue,
      );
      expect(
        (await bundle.cueGlossCache
                .deleteByResourcePackVersion(StudyLibraryId.en, null))
            .valueOrNull,
        1,
      );
      final blankPack = await bundle.cueGlossCache
          .deleteByResourcePackVersion(StudyLibraryId.en, '   ');
      expect(blankPack.isErr, isTrue);
      expect(blankPack.errorOrNull?.code, EchoErrorCode.invalidInput);

      final revDel = makeRevision(mediaId: 'media-3');
      final snapDel = makeSnapshot(revDel, 'cue-10', '书');
      expect(
        (await bundle.cueGlossCache.putSnapshot(StudyLibraryId.en, snapDel))
            .isOk,
        isTrue,
      );
      expect(
        (await bundle.cueGlossCache.deleteByRevision(StudyLibraryId.en, revDel))
            .valueOrNull,
        1,
      );
      expect(
        (await bundle.cueGlossCache.deleteByMedia(StudyLibraryId.es, 'media-1'))
            .valueOrNull,
        1,
      );
      expect(
        (await bundle.cueGlossCache.deleteAllForLibrary(StudyLibraryId.en))
            .valueOrNull,
        0,
      );
    });
  });
}
