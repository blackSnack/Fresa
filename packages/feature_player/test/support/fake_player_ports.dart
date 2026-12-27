import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final class _TestCoreEnDictionaryPortAdapter implements DictionaryPort {
  _TestCoreEnDictionaryPortAdapter(this._dictionary)
      : _lemmatizer = EnglishLemmatizer(hasHeadword: _dictionary.containsLemma);

  static final RegExp _edgePunct = RegExp(r'^[^\w\x27]+|[^\w\x27]+$');

  final CoreEnDictionary _dictionary;
  final EnglishLemmatizer _lemmatizer;

  static String _normalizeSurface(String raw) {
    var clean = raw.trim().toLowerCase().replaceAll(_edgePunct, '');
    if (clean.endsWith("'s") && clean.length > 2) {
      clean = clean.substring(0, clean.length - 2);
    }
    return clean;
  }

  @override
  Result<String, EchoError> normalizeLemma({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
  }) {
    if (studyLanguage != StudyLibraryId.en) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前学习语种 "${studyLanguage.value}" 离线词典暂不可用',
          cause: ResourceUnavailableReason.packMissing,
        ),
      );
    }
    final normalized = _normalizeSurface(surfaceWord);
    if (normalized.isEmpty) return const Ok<String, EchoError>('');
    return Ok<String, EchoError>(_lemmatizer.lemmatize(normalized));
  }

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) async {
    if (studyLanguage != StudyLibraryId.en) {
      return Err<DictionaryEntryDetail?, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前学习语种 "${studyLanguage.value}" 离线词典暂不可用',
          cause: ResourceUnavailableReason.packMissing,
        ),
      );
    }
    final normalized = _normalizeSurface(surfaceWord);
    if (normalized.isEmpty) {
      return const Ok<DictionaryEntryDetail?, EchoError>(null);
    }
    final direct = _dictionary.findExact(normalized);
    final lemma = direct != null ? normalized : _lemmatizer.lemmatize(normalized);
    final entry = direct ?? _dictionary.findExact(lemma);
    if (entry == null) {
      return const Ok<DictionaryEntryDetail?, EchoError>(null);
    }
    final meaningZh = entry.meaningZh.trim();
    final example = entry.example.trim();
    return Ok<DictionaryEntryDetail?, EchoError>(
      DictionaryEntryDetail(
        lemma: entry.lemma,
        pos: entry.pos,
        ipaUk: entry.ipaUk,
        ipaUs: entry.ipaUs,
        meanings: meaningZh.isEmpty ? const <String>[] : <String>[meaningZh],
        examples: example.isEmpty ? const <String>[] : <String>[example],
        sourceId: 'legacy-en-core-dict',
        cefrLevel: entry.cefr,
        meaningEn: entry.meaningEn,
      ),
    );
  }
}

final class _TestUnavailablePackPort implements LanguageResourcePackPort {
  const _TestUnavailablePackPort();

  @override
  Future<Result<LanguageResourcePackAvailability, EchoError>> inspectPack(
    StudyLibraryId studyLanguage,
  ) async =>
      Ok<LanguageResourcePackAvailability, EchoError>(
        LanguageResourcePackAvailability.unavailable(
          studyLanguage: studyLanguage,
          reason: ResourceUnavailableReason.packMissing,
        ),
      );

  @override
  Future<Result<LanguageFilterPackData, EchoError>> loadFilterData(
    StudyLibraryId studyLanguage,
  ) async =>
      Ok<LanguageFilterPackData, EchoError>(
        LanguageFilterPackData.empty(studyLanguage),
      );

  @override
  Future<Result<void, EchoError>> uninstallPack(
    StudyLibraryId studyLanguage,
  ) async =>
      const Ok<void, EchoError>(null);
}

final class _TestUnavailableDifficultyPort implements LemmaDifficultyPort {
  const _TestUnavailableDifficultyPort();

  @override
  Future<Result<LemmaDifficultyEntry?, EchoError>> lookupDifficulty({
    required StudyLibraryId studyLanguage,
    required String lemma,
    required String pos,
  }) async =>
      const Err<LemmaDifficultyEntry?, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: 'unavailable',
          cause: ResourceUnavailableReason.tierUnavailable,
        ),
      );
}

final class _TestUnavailableSenseResolver implements ContextSenseResolverPort {
  const _TestUnavailableSenseResolver();

  @override
  Future<Result<CoarseSense?, EchoError>> resolveSense(
    ContextSenseQuery query, {
    CancelToken? cancelToken,
  }) async =>
      const Err<CoarseSense?, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: 'unavailable',
          cause: ResourceUnavailableReason.tierUnavailable,
        ),
      );
}

final class _TestBasicLexiconGlossPort implements BasicLexiconGlossPort {
  _TestBasicLexiconGlossPort(this._dictPort);

  final DictionaryPort _dictPort;

  @override
  Future<Result<BasicLexiconStatus, EchoError>> inspectBasicLexicon(
    StudyLibraryId studyLanguage,
  ) async {
    if (studyLanguage != StudyLibraryId.en) {
      return Ok<BasicLexiconStatus, EchoError>(
        BasicLexiconStatus.unavailable(
          studyLanguage: studyLanguage,
          reason: ResourceUnavailableReason.unsupportedLanguage,
        ),
      );
    }
    return Ok<BasicLexiconStatus, EchoError>(
      BasicLexiconStatus.available(
        studyLanguage: StudyLibraryId.en,
        lexiconId: 'test-en-core-dict',
        version: '1',
      ),
    );
  }

  @override
  Future<Result<BasicLexiconGlossEntry?, EchoError>> lookupBasicGloss({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required String lemma,
    required LanguageTag glossLanguage,
    String? pos,
  }) async {
    if (studyLanguage != StudyLibraryId.en) {
      return const Err<BasicLexiconGlossEntry?, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: 'unavailable',
          cause: ResourceUnavailableReason.unsupportedLanguage,
        ),
      );
    }
    final res = await _dictPort.lookupWord(
      studyLanguage: studyLanguage,
      surfaceWord: surfaceWord,
      glossLanguage: glossLanguage,
    );
    if (res.isErr) {
      return Err<BasicLexiconGlossEntry?, EchoError>(res.errorOrNull!);
    }
    final detail = res.valueOrNull;
    if (detail == null) {
      return const Ok<BasicLexiconGlossEntry?, EchoError>(null);
    }
    final primarySubtag = glossLanguage.canonical.split('-').first.toLowerCase();
    final rawMeaning = primarySubtag == 'en'
        ? detail.meaningEn.trim()
        : (detail.meanings.isNotEmpty ? detail.meanings.first.trim() : '');
    final cefr = detail.cefrLevel != null
        ? ObjectiveCefrLevel.tryParse(detail.cefrLevel!.label)
        : null;
    final entry = BasicLexiconGlossEntry.create(
      lemma: detail.lemma,
      shortGloss: rawMeaning,
      glossLanguage: glossLanguage,
      cefrLevel: cefr,
      pos: detail.pos,
      sourceId: detail.sourceId,
    );
    return Ok<BasicLexiconGlossEntry?, EchoError>(entry.valueOrNull);
  }
}

/// Shared fail-fast port overrides matching the Rule #11 placeholders declared
/// in `player_providers.dart`. Place before test-specific overrides so tests
/// can replace any individual port.
List<Override> requiredFakePlayerPortOverrides() => <Override>[
      languagePackRegistryProvider
          .overrideWithValue(LanguagePackRegistry.defaults()),
      shadowAudioRecorderProvider.overrideWith((ref) {
        final recorder = SimulatedShadowAudioRecorder();
        ref.onDispose(() => unawaited(recorder.dispose()));
        return recorder;
      }),
      coreEnDictionaryProvider.overrideWith((ref) {
        final dict = CoreEnDictionary.inMemory();
        ref.onDispose(dict.dispose);
        return dict;
      }),
      dictionaryPortProvider.overrideWith(
        (ref) => _TestCoreEnDictionaryPortAdapter(
          ref.watch(coreEnDictionaryProvider),
        ),
      ),
      playerBlindGlossGlossLanguageProvider.overrideWithValue(
        LanguageTag('zh-CN'),
      ),
      playerBlindGlossPackAvailabilityProvider.overrideWith((ref) {
        final activeId = ref.watch(playerActiveLibraryIdProvider);
        if (activeId != StudyLibraryId.en) {
          return LanguageResourcePackAvailability.unavailable(
            studyLanguage: activeId,
            reason: ResourceUnavailableReason.unsupportedLanguage,
          );
        }
        final userLevel = ObjectiveCefrLevel.tryParse(
              ref.watch(activeCefrLevelProvider).label,
            ) ??
            ObjectiveCefrLevel.b1;
        final cap = GlossCapabilitySnapshot.basic(
          studyLanguage: StudyLibraryId.en,
          baseLexiconId: 'test-en-core-dict',
          baseLexiconVersion: '1',
          languageAdapterVersion: 'en-blind-v1',
        );
        return cap.toResourceAvailability(userLevel: userLevel);
      }),
      playerBlindGlossPreAnalyzerProvider.overrideWith((ref) {
        final basicPort = _TestBasicLexiconGlossPort(
          ref.watch(dictionaryPortProvider),
        );
        const packPort = _TestUnavailablePackPort();
        final adapters = LanguageBlindAdapterRegistry.defaults();
        final pipeline = BlindGlossPipeline(
          packPort: packPort,
          difficultyPort: const _TestUnavailableDifficultyPort(),
          senseResolver: const _TestUnavailableSenseResolver(),
          basicLexiconPort: basicPort,
          adapterRegistry: adapters,
          lemmatizer: (s, {pos}) => EnglishLemmatizer().lemmatize(s),
        );
        final analyzer = BlindGlossPreAnalyzer(
          packPort: packPort,
          executor: InProcessCueGlossExecutor(pipeline),
          basicLexiconPort: basicPort,
          adapterRegistry: adapters,
        );
        ref.onDispose(() => unawaited(analyzer.dispose()));
        return analyzer;
      }),
      pronunciationSpeakerProvider.overrideWithValue(FakePronunciationSpeaker()),
      audioExtractorProvider.overrideWithValue(StubM4aAudioExtractor()),
    ];

/// Recorded subtitle binding metadata exposed by [InMemorySubtitleRepository]
/// so widget tests can assert binding state without importing `core_database`.
final class FakeSubtitleBindingRecord {
  FakeSubtitleBindingRecord({
    required this.id,
    required this.mediaId,
    required this.slot,
    required this.languageCode,
    required this.originType,
    required this.fileName,
    required this.cues,
    this.offsetMs = 0,
    this.isActive = true,
  });

  final String id;
  final String mediaId;
  final SubtitleSlot slot;
  String languageCode;
  final SubtitleOriginType originType;
  final String fileName;
  final List<ParsedSubtitleCue> cues;
  int offsetMs;
  bool isActive;
}

/// Pure-Dart in-memory [SubtitleRepository] preserving real subtitle parsing,
/// bilingual splitting, timeline alignment, cue patches, and offset updates.
final class InMemorySubtitleRepository implements SubtitleRepository {
  final List<FakeSubtitleBindingRecord> bindings =
      <FakeSubtitleBindingRecord>[];
  final Map<String, String> settings = <String, String>{};
  final Map<String, List<ParsedSubtitleCue>> _translationCache =
      <String, List<ParsedSubtitleCue>>{};
  final Map<String, Map<int, ({int? startMs, int? endMs, String? text, String? trans})>>
      _patches =
      <String, Map<int, ({int? startMs, int? endMs, String? text, String? trans})>>{};
  final Map<String, SubtitleTimelineMap> _timelineMaps =
      <String, SubtitleTimelineMap>{};
  int _seq = 0;

  List<FakeSubtitleBindingRecord> activeBindingsFor(String mediaId) =>
      bindings.where((b) => b.mediaId == mediaId && b.isActive).toList();

  List<FakeSubtitleBindingRecord> bindingsFor(String mediaId) =>
      bindings.where((b) => b.mediaId == mediaId).toList();

  FakeSubtitleBindingRecord? activeBinding(String mediaId, SubtitleSlot slot) {
    for (final b in bindings) {
      if (b.mediaId == mediaId && b.slot == slot && b.isActive) return b;
    }
    return null;
  }

  void setTimelineMap(String bindingId, SubtitleTimelineMap map) {
    _timelineMaps[bindingId] = map;
    settings['subtitle.timeline_map.$bindingId'] = 'set';
  }

  List<ParsedSubtitleCue> searchCues(String query) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return const <ParsedSubtitleCue>[];
    final out = <ParsedSubtitleCue>[];
    for (final b in bindings.where((e) => e.isActive)) {
      for (final c in b.cues) {
        if (c.text.toLowerCase().contains(needle)) {
          out.add(c);
        }
      }
    }
    return out;
  }

  List<ParsedSubtitleCue> _applyMapAndOffset(FakeSubtitleBindingRecord b) {
    final map = _timelineMaps[b.id];
    final mapped = map != null ? map.apply(b.cues) : b.cues;
    final patches = _patches[b.id];
    return mapped.map((c) {
      final p = patches?[c.index];
      final start = (p?.startMs ?? c.startMs) + b.offsetMs;
      final end = (p?.endMs ?? c.endMs) + b.offsetMs;
      return ParsedSubtitleCue(
        index: c.index,
        startMs: start < 0 ? 0 : start,
        endMs: end < start ? start : end,
        text: p?.text ?? c.text,
        translation: p?.trans ?? c.translation,
      );
    }).toList(growable: false);
  }

  AlignedSubtitleTrack _buildAligned(String mediaId) {
    final primary = activeBinding(mediaId, SubtitleSlot.primaryTarget);
    final secondary = activeBinding(mediaId, SubtitleSlot.secondaryNative);
    final pCues = primary == null
        ? const <ParsedSubtitleCue>[]
        : _applyMapAndOffset(primary);
    final sCues = secondary == null
        ? const <ParsedSubtitleCue>[]
        : _applyMapAndOffset(secondary);
    final aligned = primary == null
        ? sCues
            .map(
              (c) => ParsedSubtitleCue(
                index: c.index,
                startMs: c.startMs,
                endMs: c.endMs,
                text: '',
                translation: c.text,
              ),
            )
            .toList(growable: false)
        : (secondary == null
            ? pCues
            : DualTrackAligner.align(primary: pCues, secondary: sCues));
    return AlignedSubtitleTrack(
      mediaId: mediaId,
      primaryBindingId: primary?.id,
      primaryLanguageCode: primary?.languageCode,
      primaryOffsetMs: primary?.offsetMs ?? 0,
      secondaryBindingId: secondary?.id,
      secondaryLanguageCode: secondary?.languageCode,
      secondaryOffsetMs: secondary?.offsetMs ?? 0,
      cues: aligned,
    );
  }

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> bindLocalSubtitle({
    required String mediaId,
    required SubtitleSlot slot,
    required String languageCode,
    required Uint8List bytes,
    String? fileName,
    bool splitBilingual = false,
    String secondaryLanguageCode = 'und',
    SubtitleOriginType originType = SubtitleOriginType.localFile,
  }) async {
    final decoded = EncodingDetector.detectAndDecode(bytes);
    if (decoded.isErr) {
      return Err<AlignedSubtitleTrack, EchoError>(decoded.errorOrNull!);
    }
    final parsed = FormatParser.parse(
      rawText: decoded.valueOrNull!.text,
      fileName: fileName ?? 'subtitle.srt',
      rawBytes: bytes,
    );
    if (parsed.isErr) {
      return Err<AlignedSubtitleTrack, EchoError>(parsed.errorOrNull!);
    }
    final normalized = SubtitleNormalizer.normalize(parsed.valueOrNull!);
    for (final b in bindings) {
      if (b.mediaId == mediaId && b.slot == slot) b.isActive = false;
    }
    if (splitBilingual && slot == SubtitleSlot.primaryTarget) {
      final split = SubtitleNormalizer.detectAndSplitBilingual(normalized);
      for (final b in bindings) {
        if (b.mediaId == mediaId && b.slot == SubtitleSlot.secondaryNative) {
          b.isActive = false;
        }
      }
      bindings.add(
        FakeSubtitleBindingRecord(
          id: 'b-${++_seq}',
          mediaId: mediaId,
          slot: SubtitleSlot.primaryTarget,
          languageCode: languageCode,
          originType: originType,
          fileName: fileName ?? 'subtitle.srt',
          cues: split.primaryCues,
        ),
      );
      bindings.add(
        FakeSubtitleBindingRecord(
          id: 'b-${++_seq}',
          mediaId: mediaId,
          slot: SubtitleSlot.secondaryNative,
          languageCode: secondaryLanguageCode,
          originType: originType,
          fileName: fileName ?? 'subtitle.srt',
          cues: split.secondaryCues,
        ),
      );
    } else {
      bindings.add(
        FakeSubtitleBindingRecord(
          id: 'b-${++_seq}',
          mediaId: mediaId,
          slot: slot,
          languageCode: languageCode,
          originType: originType,
          fileName: fileName ?? 'subtitle.srt',
          cues: normalized,
        ),
      );
    }
    return Ok<AlignedSubtitleTrack, EchoError>(_buildAligned(mediaId));
  }

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> updateTrackOffset({
    required String mediaId,
    required SubtitleSlot slot,
    required int offsetMs,
  }) async {
    final target = activeBinding(mediaId, slot);
    if (target == null) {
      return const Err<AlignedSubtitleTrack, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: '未找到激活字幕轨'),
      );
    }
    target.offsetMs = offsetMs;
    _timelineMaps.remove(target.id);
    settings.remove('subtitle.timeline_map.${target.id}');
    return Ok<AlignedSubtitleTrack, EchoError>(_buildAligned(mediaId));
  }

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> updateSecondaryOffset({
    required String mediaId,
    required int offsetMs,
  }) =>
      updateTrackOffset(
        mediaId: mediaId,
        slot: SubtitleSlot.secondaryNative,
        offsetMs: offsetMs,
      );

  @override
  Future<
      Result<
          ({
            AlignedSubtitleTrack track,
            int appliedOffsetMs,
            int segmentCount,
            double scale,
            double confidence,
            bool isReliable,
          }),
          EchoError>> autoAlignTrackWithAudio({
    required String mediaId,
    required SubtitleSlot slot,
    required AudioSpeechEnvelope envelope,
    int maxShiftMs = 120000,
    CancelToken? cancelToken,
  }) async {
    final target = activeBinding(mediaId, slot);
    if (target == null) {
      return const Err(
        EchoError(code: EchoErrorCode.notFound, message: '未找到激活字幕轨'),
      );
    }
    final res = AudioSubtitleAligner.alignTimeline(
      envelope: envelope,
      cues: target.cues,
      maxShiftMs: maxShiftMs,
    );
    if (!res.isReliable) {
      return const Err(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '音频特征不足以自动对齐，请手动微调',
        ),
      );
    }
    final isSimple = res.timelineMap.isSingleConstantShift;
    target.offsetMs = isSimple ? res.timelineMap.primaryOffsetMs : 0;
    if (isSimple) {
      _timelineMaps.remove(target.id);
      settings.remove('subtitle.timeline_map.${target.id}');
    } else {
      setTimelineMap(target.id, res.timelineMap);
    }
    return Ok((
      track: _buildAligned(mediaId),
      appliedOffsetMs:
          isSimple ? res.timelineMap.primaryOffsetMs : res.globalOffsetMs,
      segmentCount: res.segmentCount,
      scale: res.scale,
      confidence: res.confidence,
      isReliable: true,
    ));
  }

  @override
  Future<Result<({AlignedSubtitleTrack track, int appliedOffsetMs}), EchoError>>
      autoAlignSecondaryTrack(String mediaId) async {
    final primary = activeBinding(mediaId, SubtitleSlot.primaryTarget);
    final secondary = activeBinding(mediaId, SubtitleSlot.secondaryNative);
    if (primary == null || secondary == null) {
      return const Err(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '需要同时开启主轨和副轨后才能按文本对齐',
        ),
      );
    }
    final est = DualTrackAligner.estimateRelativeOffsetMs(
      primary: _applyMapAndOffset(primary),
      secondary: secondary.cues,
    );
    final absoluteOffset = primary.offsetMs + est.offsetMs;
    _timelineMaps.remove(secondary.id);
    settings.remove('subtitle.timeline_map.${secondary.id}');
    secondary.offsetMs = absoluteOffset;
    return Ok((track: _buildAligned(mediaId), appliedOffsetMs: absoluteOffset));
  }

  @override
  Future<Result<List<SubtitleTrackCandidate>, EchoError>> listSlotCandidates({
    required String mediaId,
    required SubtitleSlot slot,
  }) async {
    final list = bindings
        .where((b) => b.mediaId == mediaId && b.slot == slot)
        .map(
          (b) => SubtitleTrackCandidate(
            id: b.id,
            slot: b.slot,
            originType: b.originType,
            languageCode: b.languageCode,
            label: b.fileName,
            fileBlobHash: 'hash-${b.id}',
            addedAtMs: 0,
            isActive: b.isActive,
          ),
        )
        .toList(growable: false);
    return Ok<List<SubtitleTrackCandidate>, EchoError>(list);
  }

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> activateSlotCandidate({
    required String mediaId,
    required SubtitleSlot slot,
    required String candidateId,
  }) async {
    for (final b in bindings) {
      if (b.mediaId == mediaId && b.slot == slot) {
        b.isActive = b.id == candidateId;
      }
    }
    return Ok<AlignedSubtitleTrack, EchoError>(_buildAligned(mediaId));
  }

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> deactivateSlot({
    required String mediaId,
    required SubtitleSlot slot,
  }) async {
    for (final b in bindings) {
      if (b.mediaId == mediaId && b.slot == slot) b.isActive = false;
    }
    return Ok<AlignedSubtitleTrack, EchoError>(_buildAligned(mediaId));
  }

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> removeSlotCandidate({
    required String mediaId,
    required SubtitleSlot slot,
    required String candidateId,
  }) async {
    bindings.removeWhere(
      (b) => b.mediaId == mediaId && b.slot == slot && b.id == candidateId,
    );
    return Ok<AlignedSubtitleTrack, EchoError>(_buildAligned(mediaId));
  }

  @override
  Future<
      Result<
          ({
            String? bindingId,
            String? languageCode,
            String? fileBlobHash,
            List<ParsedSubtitleCue> cues,
          }),
          EchoError>> loadPrimaryBindingInfo(String mediaId) async {
    final p = activeBinding(mediaId, SubtitleSlot.primaryTarget);
    if (p == null) {
      return const Ok((
        bindingId: null,
        languageCode: null,
        fileBlobHash: null,
        cues: <ParsedSubtitleCue>[],
      ));
    }
    return Ok((
      bindingId: p.id,
      languageCode: p.languageCode,
      fileBlobHash: 'hash-${p.id}',
      cues: p.cues,
    ));
  }

  @override
  Future<Result<List<ParsedSubtitleCue>?, EchoError>>
      loadCachedSmartTranslation({
    required String primaryBlobHash,
    required String targetLanguageCode,
  }) async =>
      Ok(_translationCache['$primaryBlobHash:$targetLanguageCode']);

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> bindSmartTranslationTrack({
    required String mediaId,
    required String primaryBlobHash,
    required String targetLanguageCode,
    required List<ParsedSubtitleCue> translatedCues,
  }) async {
    _translationCache['$primaryBlobHash:$targetLanguageCode'] = translatedCues;
    for (final b in bindings) {
      if (b.mediaId == mediaId && b.slot == SubtitleSlot.secondaryNative) {
        b.isActive = false;
      }
    }
    bindings.add(
      FakeSubtitleBindingRecord(
        id: 'b-${++_seq}',
        mediaId: mediaId,
        slot: SubtitleSlot.secondaryNative,
        languageCode: targetLanguageCode,
        originType: SubtitleOriginType.aiTranslate,
        fileName: 'smart_translation.$targetLanguageCode.srt',
        cues: translatedCues,
      ),
    );
    return Ok<AlignedSubtitleTrack, EchoError>(_buildAligned(mediaId));
  }

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> loadAlignedTrack(
    String mediaId, {
    StudyLibraryId? libraryId,
  }) async =>
      Ok<AlignedSubtitleTrack, EchoError>(_buildAligned(mediaId));

  @override
  Future<Result<EffectiveSubtitleSnapshot, EchoError>> loadEffectiveSnapshot(
    StudyLibraryId libraryId,
    String mediaId, {
    String cefrLevel = 'B1',
  }) async {
    final aligned = _buildAligned(mediaId);
    final match = evaluateSubtitleLanguageMatch(
      libraryId: libraryId,
      primaryLanguageCode: aligned.primaryLanguageCode,
    );
    final segmented = SubtitleSegmenter.segment(
      aligned.cues,
      cefrLevel: cefrLevel,
    );
    return Ok<EffectiveSubtitleSnapshot, EchoError>(
      EffectiveSubtitleSnapshot(
        libraryId: libraryId,
        mediaId: mediaId,
        cefrLevel: cefrLevel,
        primaryBindingId: aligned.primaryBindingId,
        primaryLanguageCode: aligned.primaryLanguageCode,
        secondaryBindingId: aligned.secondaryBindingId,
        secondaryLanguageCode: aligned.secondaryLanguageCode,
        secondaryOffsetMs: aligned.secondaryOffsetMs,
        primaryLanguageMatchStatus: match,
        alignedCues: aligned.cues,
        cues: segmented
            .map(
              (c) => EffectiveSubtitleCue(
                index: c.index,
                startMs: c.startMs,
                endMs: c.endMs,
                text: c.text,
                translation: c.translation,
                sourceCueIndices: <int>[c.index],
              ),
            )
            .toList(growable: false),
      ),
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
  }) async {
    final map = _patches.putIfAbsent(
      bindingId,
      () => <int, ({int? startMs, int? endMs, String? text, String? trans})>{},
    );
    map[cueIndex] = (
      startMs: startMs,
      endMs: endMs,
      text: editedText,
      trans: editedTrans,
    );
    return const Ok<void, EchoError>(null);
  }
}

/// Pure-Dart in-memory [LanguageProfileService] for widget tests.
final class InMemoryLanguageProfileService implements LanguageProfileService {
  final Map<String, LanguageProfileRecord> _profiles =
      <String, LanguageProfileRecord>{};
  final Map<String, VocabRecognitionPrefs> _prefs =
      <String, VocabRecognitionPrefs>{};
  final List<({String id, String languageCode, String lemma, String frontText})>
      savedWordCards =
      <({String id, String languageCode, String lemma, String frontText})>[];
  int _seq = 0;

  @override
  Future<Result<LanguageProfileRecord, EchoError>> loadProfile(
    String languageCode,
  ) async {
    final record = _profiles.putIfAbsent(
      languageCode,
      () => LanguageProfileRecord(
        languageCode: languageCode,
        levelLabel: CefrLevel.a1.label,
        updatedAt: 0,
      ),
    );
    return Ok<LanguageProfileRecord, EchoError>(record);
  }

  @override
  Future<Result<LanguageProfileRecord, EchoError>> updateCefrLevel(
    String languageCode,
    CefrLevel level,
  ) async {
    final prev = (await loadProfile(languageCode)).valueOrNull!;
    final updated = LanguageProfileRecord(
      languageCode: prev.languageCode,
      levelLabel: level.label,
      packInstalled: prev.packInstalled,
      packVersion: prev.packVersion,
      updatedAt: 1,
    );
    _profiles[languageCode] = updated;
    return Ok<LanguageProfileRecord, EchoError>(updated);
  }

  @override
  Future<Result<VocabRecognitionPrefs, EchoError>> loadRecognitionPrefs(
    String languageCode,
  ) async =>
      Ok(_prefs[languageCode] ?? const VocabRecognitionPrefs.defaults());

  @override
  Future<Result<void, EchoError>> saveRecognitionPrefs(
    String languageCode,
    VocabRecognitionPrefs prefs,
  ) async {
    _prefs[languageCode] = prefs;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<bool, EchoError>> isWordInFlashcards({
    required String languageCode,
    required String lemma,
  }) async =>
      Ok(
        savedWordCards.any(
          (c) =>
              c.languageCode == languageCode &&
              c.lemma.toLowerCase() == lemma.toLowerCase(),
        ),
      );

  @override
  Future<Result<String, EchoError>> saveWordToFlashcard({
    required String languageCode,
    required DictEntry entry,
    String? contextSentence,
    String? contextTrans,
    String? mediaId,
    int? timestampMs,
  }) async {
    for (final c in savedWordCards) {
      if (c.languageCode == languageCode &&
          c.lemma.toLowerCase() == entry.lemma.toLowerCase()) {
        return Ok<String, EchoError>(c.id);
      }
    }
    final id = 'fc-${++_seq}';
    savedWordCards.add((
      id: id,
      languageCode: languageCode,
      lemma: entry.lemma,
      frontText: entry.lemma,
    ));
    return Ok<String, EchoError>(id);
  }

  @override
  Future<Result<void, EchoError>> deleteWordFromFlashcard({
    required String languageCode,
    required String lemma,
  }) async {
    savedWordCards.removeWhere(
      (c) =>
          c.languageCode == languageCode &&
          c.lemma.toLowerCase() == lemma.toLowerCase(),
    );
    return const Ok<void, EchoError>(null);
  }
}

/// Pure-Dart in-memory [MediaMetadataWritePort] capturing position updates.
final class InMemoryMediaMetadataWritePort implements MediaMetadataWritePort {
  final Map<String, int> lastPositionByMediaId = <String, int>{};

  @override
  Future<Result<void, EchoError>> updateMediaMetadata({
    required String mediaId,
    int? durationMs,
    String? coverBlobHash,
  }) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> updateContainerCover({
    required String containerId,
    required String coverBlobHash,
  }) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> updatePlaybackPosition({
    required String mediaId,
    required int positionMs,
    int? durationMs,
  }) async {
    lastPositionByMediaId[mediaId] = positionMs;
    return const Ok<void, EchoError>(null);
  }
}

/// Pure-Dart in-memory [ServiceProviderStorePort] for subtitle provider UI tests.
final class InMemoryServiceProviderStore implements ServiceProviderStorePort {
  @override
  final SecretStore secretStore = InMemorySecretStore();

  final Map<String, ServiceProviderInstance> _instances =
      <String, ServiceProviderInstance>{};
  bool _seeded = false;
  bool _keylessConsent = false;

  @override
  Future<Result<void, EchoError>> ensureSeededAndMigrated() async {
    if (!_seeded) {
      _seeded = true;
      _instances.putIfAbsent(
        'builtin_sub_osv3',
        () => const ServiceProviderInstance(
          instanceId: 'builtin_sub_osv3',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.openSubtitlesPublic,
          displayName: 'OpenSubtitles',
          enabled: false,
          priority: 1,
        ),
      );
    }
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<bool, EchoError>> hasKeylessSubtitleConsent() async =>
      Ok<bool, EchoError>(_keylessConsent);

  @override
  Future<Result<void, EchoError>> grantKeylessSubtitleConsent({
    List<String> enableInstanceIds = const <String>['builtin_sub_osv3'],
  }) async {
    await ensureSeededAndMigrated();
    _keylessConsent = true;
    for (final id in enableInstanceIds) {
      final existing = _instances[id];
      if (existing != null) {
        _instances[id] = existing.copyWith(enabled: true);
      }
    }
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<List<ServiceProviderInstance>, EchoError>> listByDomain(
    String domain,
  ) async {
    final items = _instances.values
        .where((i) => i.domain == domain)
        .toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));
    return Ok<List<ServiceProviderInstance>, EchoError>(items);
  }

  @override
  Future<Result<List<ServiceProviderInstance>, EchoError>> listAll() async =>
      Ok<List<ServiceProviderInstance>, EchoError>(_instances.values.toList());

  @override
  Future<Result<ServiceProviderInstance?, EchoError>> getById(
    String instanceId,
  ) async =>
      Ok<ServiceProviderInstance?, EchoError>(_instances[instanceId]);

  @override
  Future<Result<ServiceProviderInstance, EchoError>> saveInstance(
    ServiceProviderInstance instance, {
    String? secretPlaintext,
  }) async {
    _instances[instance.instanceId] = instance;
    if (secretPlaintext != null) {
      await secretStore.putSecret(
        existingRef: 'provider.${instance.instanceId}',
        plaintext: secretPlaintext,
      );
    }
    return Ok<ServiceProviderInstance, EchoError>(instance);
  }

  @override
  Future<Result<void, EchoError>> setEnabled(
    String instanceId,
    bool enabled,
  ) async {
    final existing = _instances[instanceId];
    if (existing != null) {
      _instances[instanceId] = existing.copyWith(enabled: enabled);
    }
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> reorderDomainPriorities(
    String domain,
    List<String> orderedInstanceIds,
  ) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<String?, EchoError>> readSecretForInstance(
    ServiceProviderInstance instance,
  ) =>
      secretStore.getSecret('provider.${instance.instanceId}');

  @override
  Future<Result<void, EchoError>> deleteInstance(String instanceId) async {
    _instances.remove(instanceId);
    return const Ok<void, EchoError>(null);
  }
}
