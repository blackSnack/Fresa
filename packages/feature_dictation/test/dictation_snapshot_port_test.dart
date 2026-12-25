import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_dictation_ports.dart';

LibraryEntrySummary _mediaEntry(String id, {int updatedAt = 1000}) =>
    LibraryEntrySummary(
      id: id,
      isContainer: false,
      mediaType: 'video',
      title: 'Media $id',
      sourceScheme: MediaSourceScheme.local,
      durationMs: 0,
      lastPositionMs: 0,
      updatedAt: updatedAt,
      sourceAvailability: MediaSourceAvailability.available,
    );

SubtitleBindingRecord _binding(
  String id,
  String mediaId, {
  required SubtitleSlot slot,
  required String languageCode,
  int updatedAt = 1000,
}) =>
    SubtitleBindingRecord(
      id: id,
      mediaId: mediaId,
      slot: slot,
      originType: SubtitleOriginType.localFile.dbValue,
      languageCode: languageCode,
      updatedAt: updatedAt,
    );

void main() {
  group('DictationScheduler SubtitleSnapshotPort contract (#153)', () {
    test(
        'reads exact cues from SubtitleSnapshotPort with patches & offsetMs',
        () async {
      final learningRecords = InMemoryLearningRecordPort();
      final lifecycle = InMemoryLifecyclePort();
      final mediaLib = InMemoryMediaLibraryPort(
        entries: <LibraryEntrySummary>[_mediaEntry('m1', updatedAt: 2000)],
        bindingsByMedia: <String, List<SubtitleBindingRecord>>{
          'm1': <SubtitleBindingRecord>[
            _binding(
              'pb_1',
              'm1',
              slot: SubtitleSlot.primaryTarget,
              languageCode: 'en',
              updatedAt: 2000,
            ),
          ],
        },
      );

      final snapshot = buildEffectiveSubtitleSnapshot(
        libraryId: StudyLibraryId.en,
        mediaId: 'm1',
        cefrLevel: 'A2',
        primary: const RawSubtitleTrackData(
          bindingId: 'pb_1',
          languageCode: 'en',
          originType: 'local_file',
          offsetMs: 400,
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
              index: 0,
              startMs: 1000,
              endMs: 3000,
              text: '>> Original raw line.',
            ),
          ],
          patches: <SubtitleCuePatchRecord>[
            SubtitleCuePatchRecord(
              cueIndex: 0,
              startMs: 1200,
              endMs: 3200,
              editedText: 'Snapshot authoritative line.',
              editedTrans: '权威快照译文',
            ),
          ],
        ),
        secondary: null,
      );

      final fakePort = FakeSnapshotPort(<String, EffectiveSubtitleSnapshot>{
        'm1': snapshot,
      });
      final scheduler = DictationScheduler.forStudyLibrary(
        libraryId: StudyLibraryId.en,
        learningRecords: learningRecords,
        mediaLibrary: mediaLib,
        libraryLifecycle: lifecycle,
        snapshotPort: fakePort,
      );
      await scheduler.saveConfig(
        'en',
        const DictationDeckConfig(
          batchSize: 10,
          enableClipsAndFavorites: false,
          enableIntensiveCues: true,
          enableMistakePool: false,
        ),
      );

      final batchRes = await scheduler.scheduleBatch('en', cefrLevel: 'A2');
      expect(batchRes.isOk, isTrue);
      expect(fakePort.calls, hasLength(1));
      expect(fakePort.calls.single.$1.value, 'en');
      expect(fakePort.calls.single.$2, 'm1');
      expect(fakePort.calls.single.$3, 'A2');

      final items = batchRes.valueOrNull!;
      expect(items, hasLength(1));
      expect(items.single.sentenceText, snapshot.cues.single.text);
      expect(items.single.sentenceText, 'Snapshot authoritative line.');
      expect(items.single.translationText, snapshot.cues.single.translation);
    });

    test(
        'pauses dictation on mismatched primary (ja in en) and resumes immediately once corrected to en',
        () async {
      final learningRecords = InMemoryLearningRecordPort();
      final lifecycle = InMemoryLifecyclePort();
      final mediaLib = InMemoryMediaLibraryPort(
        entries: <LibraryEntrySummary>[_mediaEntry('m_mismatch', updatedAt: 3000)],
        bindingsByMedia: <String, List<SubtitleBindingRecord>>{
          'm_mismatch': <SubtitleBindingRecord>[
            _binding(
              'sb_mismatch',
              'm_mismatch',
              slot: SubtitleSlot.primaryTarget,
              languageCode: 'ja',
              updatedAt: 3000,
            ),
          ],
        },
      );
      final fakePort = FakeSnapshotPort(<String, EffectiveSubtitleSnapshot>{
        'm_mismatch': buildEffectiveSubtitleSnapshot(
          libraryId: StudyLibraryId.en,
          mediaId: 'm_mismatch',
          cefrLevel: 'B1',
          primary: const RawSubtitleTrackData(
            bindingId: 'sb_mismatch',
            languageCode: 'ja',
            originType: 'local_file',
            rawCues: <ParsedSubtitleCue>[
              ParsedSubtitleCue(
                index: 0,
                startMs: 1000,
                endMs: 3000,
                text: 'おはようございます。',
              ),
            ],
          ),
          secondary: null,
        ),
      });

      final scheduler = DictationScheduler.forStudyLibrary(
        libraryId: StudyLibraryId.en,
        learningRecords: learningRecords,
        mediaLibrary: mediaLib,
        libraryLifecycle: lifecycle,
        snapshotPort: fakePort,
      );
      await scheduler.saveConfig(
        'en',
        const DictationDeckConfig(
          enableClipsAndFavorites: false,
          enableIntensiveCues: true,
          enableMistakePool: false,
        ),
      );

      final paused = await scheduler.scheduleBatch('en');
      expect(paused.isOk, isTrue);
      expect(paused.valueOrNull, isEmpty);

      // Correct language to English -> generation resumes immediately.
      fakePort.snapshots['m_mismatch'] = buildEffectiveSubtitleSnapshot(
        libraryId: StudyLibraryId.en,
        mediaId: 'm_mismatch',
        cefrLevel: 'B1',
        primary: const RawSubtitleTrackData(
          bindingId: 'sb_mismatch_en',
          languageCode: 'en',
          originType: 'local_file',
          rawCues: <ParsedSubtitleCue>[
            ParsedSubtitleCue(
              index: 0,
              startMs: 1000,
              endMs: 3000,
              text: 'Good morning everyone.',
            ),
          ],
        ),
        secondary: null,
      );
      final resumed = await scheduler.scheduleBatch('en');
      expect(resumed.isOk, isTrue);
      expect(
        resumed.valueOrNull!.map((e) => e.sentenceText),
        <String>['Good morning everyone.'],
      );
    });

    test(
        'skips unconfirmed primary (und) and secondary-only (zh) tracks without leaking translations',
        () async {
      final learningRecords = InMemoryLearningRecordPort();
      final lifecycle = InMemoryLifecyclePort();
      final mediaLib = InMemoryMediaLibraryPort(
        entries: <LibraryEntrySummary>[
          _mediaEntry('m_und', updatedAt: 1000),
          _mediaEntry('m_sec_only', updatedAt: 2000),
          _mediaEntry('m_matched', updatedAt: 3000),
        ],
        bindingsByMedia: <String, List<SubtitleBindingRecord>>{
          'm_und': <SubtitleBindingRecord>[
            _binding(
              'sb_und',
              'm_und',
              slot: SubtitleSlot.primaryTarget,
              languageCode: 'und',
              updatedAt: 1000,
            ),
          ],
          'm_sec_only': <SubtitleBindingRecord>[
            _binding(
              'sb_zh',
              'm_sec_only',
              slot: SubtitleSlot.secondaryNative,
              languageCode: 'zh',
              updatedAt: 2000,
            ),
          ],
          'm_matched': <SubtitleBindingRecord>[
            _binding(
              'sb_en',
              'm_matched',
              slot: SubtitleSlot.primaryTarget,
              languageCode: 'en',
              updatedAt: 3000,
            ),
          ],
        },
      );
      final fakePort = FakeSnapshotPort(<String, EffectiveSubtitleSnapshot>{
        'm_und': buildEffectiveSubtitleSnapshot(
          libraryId: StudyLibraryId.en,
          mediaId: 'm_und',
          cefrLevel: 'B1',
          primary: const RawSubtitleTrackData(
            bindingId: 'sb_und',
            languageCode: 'und',
            originType: 'local_file',
            rawCues: <ParsedSubtitleCue>[
              ParsedSubtitleCue(
                index: 0,
                startMs: 1000,
                endMs: 3000,
                text: 'Unknown track line.',
              ),
            ],
          ),
          secondary: null,
        ),
        'm_sec_only': buildEffectiveSubtitleSnapshot(
          libraryId: StudyLibraryId.en,
          mediaId: 'm_sec_only',
          cefrLevel: 'B1',
          primary: null,
          secondary: const RawSubtitleTrackData(
            bindingId: 'sb_zh',
            languageCode: 'zh',
            originType: 'local_file',
            rawCues: <ParsedSubtitleCue>[
              ParsedSubtitleCue(
                index: 0,
                startMs: 1000,
                endMs: 3000,
                text: '仅供母语对照的中文字幕。',
              ),
            ],
          ),
        ),
        'm_matched': buildEffectiveSubtitleSnapshot(
          libraryId: StudyLibraryId.en,
          mediaId: 'm_matched',
          cefrLevel: 'B1',
          primary: const RawSubtitleTrackData(
            bindingId: 'sb_en',
            languageCode: 'en',
            originType: 'local_file',
            rawCues: <ParsedSubtitleCue>[
              ParsedSubtitleCue(
                index: 0,
                startMs: 1000,
                endMs: 3000,
                text: 'Target English cue.',
              ),
            ],
          ),
          secondary: null,
        ),
      });

      final scheduler = DictationScheduler.forStudyLibrary(
        libraryId: StudyLibraryId.en,
        learningRecords: learningRecords,
        mediaLibrary: mediaLib,
        libraryLifecycle: lifecycle,
        snapshotPort: fakePort,
      );
      await scheduler.saveConfig(
        'en',
        const DictationDeckConfig(
          enableClipsAndFavorites: false,
          enableIntensiveCues: true,
          enableMistakePool: false,
        ),
      );

      final batch = (await scheduler.scheduleBatch('en')).valueOrNull!;
      expect(
        batch.map((e) => e.sentenceText),
        <String>['Target English cue.'],
      );
    });

    test(
        'dictationSubtitleSnapshotPortProvider override feeds dictationSchedulerProvider',
        () async {
      final mediaLib = InMemoryMediaLibraryPort(
        entries: <LibraryEntrySummary>[_mediaEntry('m_prov', updatedAt: 1000)],
        bindingsByMedia: <String, List<SubtitleBindingRecord>>{
          'm_prov': <SubtitleBindingRecord>[
            _binding(
              'sb_prov',
              'm_prov',
              slot: SubtitleSlot.primaryTarget,
              languageCode: 'en',
              updatedAt: 1000,
            ),
          ],
        },
      );
      final fakePort = FakeSnapshotPort(<String, EffectiveSubtitleSnapshot>{
        'm_prov': buildEffectiveSubtitleSnapshot(
          libraryId: StudyLibraryId.en,
          mediaId: 'm_prov',
          cefrLevel: 'B1',
          primary: const RawSubtitleTrackData(
            bindingId: 'sb_prov',
            languageCode: 'en',
            originType: 'local_file',
            rawCues: <ParsedSubtitleCue>[
              ParsedSubtitleCue(
                index: 0,
                startMs: 0,
                endMs: 2000,
                text: 'Injected provider sentence.',
              ),
            ],
          ),
          secondary: null,
        ),
      });

      final container = ProviderContainer(
        overrides: buildFakeDictationOverrides(
          mediaLibrary: mediaLib,
          snapshotPort: fakePort,
        ),
      );
      addTearDown(container.dispose);

      final batch =
          await container.read(dictationSchedulerProvider).scheduleBatch('en');
      expect(batch.isOk, isTrue);
      expect(
        batch.valueOrNull!.map((e) => e.sentenceText),
        <String>['Injected provider sentence.'],
      );
    });

    test(
        'returns Err instead of throwing for invalid languageCode and respects pre-offset patches & exclusions',
        () async {
      final learningRecords = InMemoryLearningRecordPort();
      final lifecycle = InMemoryLifecyclePort();
      final mediaLib = InMemoryMediaLibraryPort(
        entries: <LibraryEntrySummary>[
          _mediaEntry('m_patch', updatedAt: 4000),
          _mediaEntry('m_excluded', updatedAt: 5000),
        ],
        bindingsByMedia: <String, List<SubtitleBindingRecord>>{
          'm_patch': <SubtitleBindingRecord>[
            _binding(
              'sb_patch',
              'm_patch',
              slot: SubtitleSlot.primaryTarget,
              languageCode: 'en',
              updatedAt: 4000,
            ),
          ],
          'm_excluded': <SubtitleBindingRecord>[
            _binding(
              'sb_excluded',
              'm_excluded',
              slot: SubtitleSlot.primaryTarget,
              languageCode: 'en',
              updatedAt: 5000,
            ),
          ],
        },
      );
      final fakePort = FakeSnapshotPort(<String, EffectiveSubtitleSnapshot>{
        'm_patch': buildEffectiveSubtitleSnapshot(
          libraryId: StudyLibraryId.en,
          mediaId: 'm_patch',
          cefrLevel: 'B1',
          primary: const RawSubtitleTrackData(
            bindingId: 'sb_patch',
            languageCode: 'en',
            originType: 'local_file',
            offsetMs: 600,
            rawCues: <ParsedSubtitleCue>[
              ParsedSubtitleCue(
                index: 0,
                startMs: 1000,
                endMs: 3000,
                text: 'Original cue line.',
              ),
            ],
            patches: <SubtitleCuePatchRecord>[
              SubtitleCuePatchRecord(
                cueIndex: 0,
                startMs: 1200,
                endMs: 3200,
                editedText: 'Patched real cue line.',
              ),
            ],
          ),
          secondary: null,
        ),
        'm_excluded': buildEffectiveSubtitleSnapshot(
          libraryId: StudyLibraryId.en,
          mediaId: 'm_excluded',
          cefrLevel: 'B1',
          primary: const RawSubtitleTrackData(
            bindingId: 'sb_excluded',
            languageCode: 'en',
            originType: 'local_file',
            rawCues: <ParsedSubtitleCue>[
              ParsedSubtitleCue(
                index: 0,
                startMs: 1000,
                endMs: 3000,
                text: 'Excluded cue line.',
              ),
            ],
          ),
          secondary: null,
        ),
      });

      final scheduler = DictationScheduler.forStudyLibrary(
        libraryId: StudyLibraryId.en,
        learningRecords: learningRecords,
        mediaLibrary: mediaLib,
        libraryLifecycle: lifecycle,
        snapshotPort: fakePort,
      );
      final invalidRes = await scheduler.scheduleBatch('und');
      expect(invalidRes.isErr, isTrue);
      expect(invalidRes.errorOrNull?.code, EchoErrorCode.invalidInput);

      await scheduler.saveConfig(
        'en',
        const DictationDeckConfig(
          enableClipsAndFavorites: false,
          enableIntensiveCues: true,
          enableMistakePool: false,
          excludedMediaIds: <String>['m_excluded'],
        ),
      );
      final batch = (await scheduler.scheduleBatch('en')).valueOrNull!;
      expect(
        batch.map((e) => e.sentenceText),
        <String>['Patched real cue line.'],
      );
    });
  });
}
