import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Synthetic 6th language pack (`fr`) proving dynamic registry lookup without
/// hardcoding 5 languages.
const BaseLanguagePack syntheticFrenchPack = BaseLanguagePack(
  code: 'fr',
  displayNameZh: '法语',
  nativeName: 'Français',
  levels: <LanguageLevelEntry>[
    LanguageLevelEntry(cefrLevel: CefrLevel.a1, displayLabel: 'A1', descriptorZh: '入门'),
    LanguageLevelEntry(cefrLevel: CefrLevel.a2, displayLabel: 'A2', descriptorZh: '初级'),
    LanguageLevelEntry(cefrLevel: CefrLevel.b1, displayLabel: 'B1', descriptorZh: '中级'),
    LanguageLevelEntry(cefrLevel: CefrLevel.b2, displayLabel: 'B2', descriptorZh: '中高级'),
    LanguageLevelEntry(cefrLevel: CefrLevel.c1, displayLabel: 'C1', descriptorZh: '高级'),
    LanguageLevelEntry(cefrLevel: CefrLevel.c2, displayLabel: 'C2', descriptorZh: '精通'),
  ],
  hasSemanticSupport: false,
  audioTagAliases: <String>{'fr', 'fra', 'french'},
  subtitleTagAliases: <String>{'fr', 'fra', 'french'},
  dictationTokenizerMode: DictationTokenizerMode.whitespace,
);

/// Deterministic fake SHA-256 hex digest helper avoiding a `crypto` dependency
/// in pure feature tests.
String fakeSha256Hex(List<int> bytes) {
  var acc = 0;
  for (final b in bytes) {
    acc = (acc * 31 + b) & 0xFFFFFFFF;
  }
  return acc.toRadixString(16).padLeft(8, '0').padRight(64, 'a');
}

/// In-memory [SubtitleSnapshotPort] fake for dictation tests.
final class FakeSnapshotPort implements SubtitleSnapshotPort {
  FakeSnapshotPort([Map<String, EffectiveSubtitleSnapshot>? initial])
      : snapshots = <String, EffectiveSubtitleSnapshot>{...?initial};

  final Map<String, EffectiveSubtitleSnapshot> snapshots;
  final List<(StudyLibraryId, String, String)> calls =
      <(StudyLibraryId, String, String)>[];

  @override
  Future<Result<EffectiveSubtitleSnapshot, EchoError>> loadEffectiveSnapshot(
    StudyLibraryId libraryId,
    String mediaId, {
    String cefrLevel = 'B1',
  }) async {
    calls.add((libraryId, mediaId, cefrLevel));
    final snap = snapshots[mediaId];
    if (snap == null) {
      return const Err<EffectiveSubtitleSnapshot, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'missing snapshot'),
      );
    }
    return Ok<EffectiveSubtitleSnapshot, EchoError>(snap);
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

/// In-memory [LearningRecordPort] enforcing target-kind exclusivity and FK
/// guarantees matching `StudyReviewLogs`.
final class InMemoryLearningRecordPort implements LearningRecordPort {
  final Map<String, FlashcardRecord> flashcards = <String, FlashcardRecord>{};
  final Map<String, DictationItemRecord> dictationItems =
      <String, DictationItemRecord>{};
  final List<ReviewLogRecord> reviewLogs = <ReviewLogRecord>[];

  @override
  Future<Result<AtomicClipCommitResult, EchoError>> saveClipBundleAtomically(
    StudyLibraryId libraryId,
    AtomicClipCommitRequest request, {
    MediaTaskExpectation? expectation,
  }) async =>
      throw UnimplementedError();

  @override
  Future<Result<void, EchoError>> saveClip(
    StudyLibraryId libraryId,
    ClipRecord clip, {
    MediaTaskExpectation? expectation,
  }) async =>
      throw UnimplementedError();

  @override
  Future<Result<ClipRecord?, EchoError>> getClip(
    StudyLibraryId libraryId,
    String clipId,
  ) async =>
      const Ok<ClipRecord?, EchoError>(null);

  @override
  Future<Result<List<ClipRecord>, EchoError>> listClips(
    StudyLibraryId libraryId, {
    String? mediaId,
  }) async =>
      const Ok<List<ClipRecord>, EchoError>(<ClipRecord>[]);

  @override
  Future<Result<void, EchoError>> saveFlashcard(
    StudyLibraryId libraryId,
    FlashcardRecord card,
  ) async {
    flashcards[card.id] = card;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<FlashcardRecord?, EchoError>> getFlashcard(
    StudyLibraryId libraryId,
    String cardId,
  ) async =>
      Ok<FlashcardRecord?, EchoError>(flashcards[cardId]);

  @override
  Future<Result<List<FlashcardRecord>, EchoError>> listFlashcards(
    StudyLibraryId libraryId, {
    String? status,
    String? cardType,
    String? mediaId,
  }) async {
    final rows = flashcards.values.where((c) {
      if (status != null && c.status != status) return false;
      if (cardType != null && c.cardType != cardType) return false;
      if (mediaId != null && c.mediaId != mediaId) return false;
      return true;
    }).toList()
      ..sort((a, b) => a.dueAt.compareTo(b.dueAt));
    return Ok<List<FlashcardRecord>, EchoError>(rows);
  }

  @override
  Future<Result<void, EchoError>> saveDictationItem(
    StudyLibraryId libraryId,
    DictationItemRecord item,
  ) async {
    dictationItems[item.id] = item;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<DictationItemRecord?, EchoError>> getDictationItem(
    StudyLibraryId libraryId,
    String itemId,
  ) async =>
      Ok<DictationItemRecord?, EchoError>(dictationItems[itemId]);

  @override
  Future<Result<List<DictationItemRecord>, EchoError>> listDictationItems(
    StudyLibraryId libraryId, {
    String? sourceKind,
    String? mediaId,
  }) async {
    final rows = dictationItems.values.where((d) {
      if (sourceKind != null && d.sourceKind != sourceKind) return false;
      if (mediaId != null && d.mediaId != mediaId) return false;
      return true;
    }).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return Ok<List<DictationItemRecord>, EchoError>(rows);
  }

  @override
  Future<Result<void, EchoError>> appendReviewLog(
    StudyLibraryId libraryId,
    ReviewLogRecord log,
  ) async {
    if (log.targetKind == ReviewTargetKind.flashcard) {
      if (log.cardId == null ||
          log.dictationItemId != null ||
          !flashcards.containsKey(log.cardId)) {
        return const Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message: 'FK violation for flashcard review log',
          ),
        );
      }
    } else {
      if (log.dictationItemId == null ||
          log.cardId != null ||
          !dictationItems.containsKey(log.dictationItemId)) {
        return const Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message: 'FK violation for dictation review log',
          ),
        );
      }
    }
    reviewLogs.add(log);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> saveDictationAttemptAtomically(
    StudyLibraryId libraryId, {
    DictationItemRecord? dictationItem,
    required ReviewLogRecord reviewLog,
  }) async {
    final trimmedLogId = reviewLog.id.trim();
    if (trimmedLogId.isEmpty || reviewLog.id != trimmedLogId) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '复习日志 ID 不能为空或包含首尾空白',
        ),
      );
    }
    if (dictationItem != null &&
        dictationItem.languageCode.trim().toLowerCase() != libraryId.value) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '听写条目语言与目标学习语库不一致',
        ),
      );
    }
    if (reviewLog.targetKind == ReviewTargetKind.dictation &&
        dictationItem != null &&
        reviewLog.dictationItemId != dictationItem.id) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '听写复习日志目标 ID 与听写条目不一致',
        ),
      );
    }
    for (final existingLog in reviewLogs) {
      if (existingLog.id == trimmedLogId) {
        final matchesExisting =
            existingLog.targetKind == reviewLog.targetKind &&
                existingLog.cardId == reviewLog.cardId &&
                existingLog.dictationItemId == reviewLog.dictationItemId &&
                existingLog.sourceModule == reviewLog.sourceModule &&
                existingLog.rating == reviewLog.rating;
        if (!matchesExisting) {
          return const Err<void, EchoError>(
            EchoError(
              code: EchoErrorCode.invalidInput,
              message: '复习日志 ID 已存在但内容不一致',
            ),
          );
        }
        return const Ok<void, EchoError>(null);
      }
    }
    final prevItem =
        dictationItem == null ? null : dictationItems[dictationItem.id];
    if (dictationItem != null) {
      dictationItems[dictationItem.id] = dictationItem;
    }
    final appendRes = await appendReviewLog(libraryId, reviewLog);
    if (appendRes.isErr) {
      if (dictationItem != null) {
        if (prevItem == null) {
          dictationItems.remove(dictationItem.id);
        } else {
          dictationItems[dictationItem.id] = prevItem;
        }
      }
      return appendRes;
    }
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<List<ReviewLogRecord>, EchoError>> listReviewLogs(
    StudyLibraryId libraryId, {
    ReviewTargetKind? targetKind,
    String? targetId,
  }) async {
    final rows = reviewLogs.where((log) {
      if (targetKind != null && log.targetKind != targetKind) return false;
      if (targetId != null) {
        if (targetKind == ReviewTargetKind.dictation) {
          return log.dictationItemId == targetId;
        }
        if (targetKind == ReviewTargetKind.flashcard) {
          return log.cardId == targetId;
        }
        return log.cardId == targetId || log.dictationItemId == targetId;
      }
      return true;
    }).toList();
    return Ok<List<ReviewLogRecord>, EchoError>(rows);
  }
}

/// In-memory [StudyLibraryLifecyclePort] storing library-scoped settings.
final class InMemoryLifecyclePort implements StudyLibraryLifecyclePort {
  final Map<String, String> settings = <String, String>{};

  @override
  Future<Result<String?, EchoError>> getLibrarySetting(
    StudyLibraryId libraryId,
    String key,
  ) async =>
      Ok<String?, EchoError>(settings['${libraryId.value}:$key']);

  @override
  Future<Result<void, EchoError>> setLibrarySetting(
    StudyLibraryId libraryId,
    String key,
    String valueJson, {
    int? updatedAtMs,
  }) async {
    settings['${libraryId.value}:$key'] = valueJson;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> deleteLibrarySetting(
    StudyLibraryId libraryId,
    String key,
  ) async {
    settings.remove('${libraryId.value}:$key');
    return const Ok<void, EchoError>(null);
  }

  @override
  int activeLeaseCount(StudyLibraryId libraryId) => 1;

  @override
  Future<Result<void, EchoError>> closeAll() async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<LanguageProfileRecord?, EchoError>> getLanguageProfile(
    StudyLibraryId libraryId,
  ) async =>
      const Ok<LanguageProfileRecord?, EchoError>(null);

  @override
  bool isLibraryOpen(StudyLibraryId libraryId) => true;

  @override
  Future<Result<void, EchoError>> openAndVerifyLibrary(
    StudyLibraryId libraryId,
  ) async =>
      const Ok<void, EchoError>(null);

  @override
  List<StudyLibraryId> openLibraryIds() => const <StudyLibraryId>[];

  @override
  Future<Result<void, EchoError>> pinForegroundLibrary(
    StudyLibraryId libraryId,
  ) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> saveLanguageProfile(
    StudyLibraryId libraryId,
    LanguageProfileRecord profile,
  ) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> unpinForegroundLibrary(
    StudyLibraryId libraryId,
  ) async =>
      const Ok<void, EchoError>(null);
}

/// In-memory [MediaLibraryPort] stub exposing entries and subtitle bindings.
final class InMemoryMediaLibraryPort implements MediaLibraryPort {
  InMemoryMediaLibraryPort({
    List<LibraryEntrySummary>? entries,
    Map<String, List<SubtitleBindingRecord>>? bindingsByMedia,
  })  : entries = <LibraryEntrySummary>[...?entries],
        bindingsByMedia = <String, List<SubtitleBindingRecord>>{
          ...?bindingsByMedia,
        };

  final List<LibraryEntrySummary> entries;
  final Map<String, List<SubtitleBindingRecord>> bindingsByMedia;

  @override
  Future<Result<List<LibraryEntrySummary>, EchoError>> listLibraryEntries(
    StudyLibraryId libraryId, {
    MediaFilter filter = MediaFilter.all,
    String? customGroupId,
    LibrarySort sort = LibrarySort.recent,
    String searchQuery = '',
  }) async =>
      Ok<List<LibraryEntrySummary>, EchoError>(entries);

  @override
  Future<Result<List<SubtitleBindingRecord>, EchoError>> listSubtitleBindings(
    StudyLibraryId libraryId,
    String mediaId,
  ) async =>
      Ok<List<SubtitleBindingRecord>, EchoError>(
        bindingsByMedia[mediaId] ?? const <SubtitleBindingRecord>[],
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// In-memory [ContainerAndGroupPort] stub exposing series details.
final class InMemoryContainerPort implements ContainerAndGroupPort {
  InMemoryContainerPort([Map<String, LibrarySeriesDetail>? initial])
      : details = <String, LibrarySeriesDetail>{...?initial};

  final Map<String, LibrarySeriesDetail> details;

  @override
  Future<Result<LibrarySeriesDetail, EchoError>> loadSeriesDetail(
    StudyLibraryId libraryId,
    String containerId,
  ) async {
    final detail = details[containerId];
    if (detail == null) {
      return const Err<LibrarySeriesDetail, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'missing series'),
      );
    }
    return Ok<LibrarySeriesDetail, EchoError>(detail);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// In-memory [CasAssetStorePort] fake storing blobs in memory by SHA-256 hex.
final class InMemoryCasAssetStorePort implements CasAssetStorePort {
  final Map<String, Uint8List> _blobs = <String, Uint8List>{};
  final Map<String, int> _refs = <String, int>{};

  @override
  Future<Result<AssetBlobRecord, EchoError>> putBytes({
    required Uint8List bytes,
    required String mimeType,
    required String extension,
  }) async {
    final hash = fakeSha256Hex(bytes);
    _blobs[hash] = Uint8List.fromList(bytes);
    final nextRef = (_refs[hash] ?? 0) + 1;
    _refs[hash] = nextRef;
    return Ok<AssetBlobRecord, EchoError>(
      AssetBlobRecord(
        sha256: hash,
        mimeType: mimeType,
        byteSize: bytes.length,
        localRelPath: 'blobs/$hash.$extension',
        createdAt: DateTime.now().toUtc().millisecondsSinceEpoch,
      ),
    );
  }

  @override
  Future<Result<int, EchoError>> releaseRef(String sha256Hash) async {
    final next = ((_refs[sha256Hash] ?? 1) - 1).clamp(0, 1 << 30);
    _refs[sha256Hash] = next;
    if (next == 0) _blobs.remove(sha256Hash);
    return Ok<int, EchoError>(next);
  }

  @override
  Future<Result<Uint8List?, EchoError>> readBytes(String sha256Hash) async =>
      Ok<Uint8List?, EchoError>(_blobs[sha256Hash]);
}

final class TestCoreEnDictionaryPortAdapter implements DictionaryPort {
  TestCoreEnDictionaryPortAdapter(this._dictionary)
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

/// Builds a complete set of pure-Dart dictation port overrides for tests.
List<Override> buildFakeDictationOverrides({
  StudyLibraryId? libraryId,
  String languageCode = 'en',
  LearningRecordPort? learningRecords,
  MediaLibraryPort? mediaLibrary,
  ContainerAndGroupPort? containerAndGroup,
  StudyLibraryLifecyclePort? lifecycle,
  SubtitleSnapshotPort? snapshotPort,
  CasAssetStorePort? casStore,
  PronunciationSpeaker? speaker,
  CoreEnDictionary? dictionary,
  DictionaryPort? dictionaryPort,
  LanguageTag? glossLanguage,
  DomainEventBus? eventBus,
  LanguagePackRegistry? registry,
  CefrLevel? cefrLevel,
  DictationSfxSettings? sfxSettings,
  DictationSfxPlayCallback? onPlaySfx,
}) {
  final effectiveLibraryId = libraryId ?? StudyLibraryId(languageCode);
  return <Override>[
    languagePackRegistryProvider
        .overrideWithValue(registry ?? LanguagePackRegistry.defaults()),
    dictationActiveLanguageProvider.overrideWith((_) => languageCode),
    dictationLibraryIdProvider.overrideWithValue(effectiveLibraryId),
    dictationLearningRecordPortProvider
        .overrideWithValue(learningRecords ?? InMemoryLearningRecordPort()),
    dictationMediaLibraryPortProvider
        .overrideWithValue(mediaLibrary ?? InMemoryMediaLibraryPort()),
    dictationContainerAndGroupPortProvider
        .overrideWithValue(containerAndGroup ?? InMemoryContainerPort()),
    dictationStudyLibraryLifecyclePortProvider
        .overrideWithValue(lifecycle ?? InMemoryLifecyclePort()),
    dictationSubtitleSnapshotPortProvider
        .overrideWithValue(snapshotPort ?? FakeSnapshotPort()),
    dictationCasAssetStoreProvider
        .overrideWithValue(casStore ?? InMemoryCasAssetStorePort()),
    dictationPronunciationProvider
        .overrideWithValue(speaker ?? FakePronunciationSpeaker()),
    dictationDictionaryPortProvider.overrideWithValue(
      dictionaryPort ??
          TestCoreEnDictionaryPortAdapter(
            dictionary ?? CoreEnDictionary.inMemory(),
          ),
    ),
    if (glossLanguage != null)
      dictationGlossLanguageProvider.overrideWithValue(glossLanguage),
    dictationEventBusProvider.overrideWithValue(eventBus ?? DomainEventBus()),
    if (cefrLevel != null) dictationCefrLevelProvider.overrideWith((_) => cefrLevel),
    if (sfxSettings != null)
      dictationSfxSettingsProvider.overrideWith((_) => sfxSettings),
    if (onPlaySfx != null)
      dictationSfxPlayAssetProvider.overrideWithValue(onPlaySfx),
  ];
}
