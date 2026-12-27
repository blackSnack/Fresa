import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_srs/engine_srs.dart' as srs;

/// Deterministic fake SHA-256 hex digest helper avoiding a `crypto` dependency.
String fakeSha256Hex(List<int> bytes) {
  var acc = 0;
  for (final b in bytes) {
    acc = (acc * 31 + b) & 0xFFFFFFFF;
  }
  return acc.toRadixString(16).padLeft(8, '0').padRight(64, 'f');
}

/// In-memory [AppSettingStorePort] fake backing `flashcards.settings`.
final class InMemoryAppSettingStorePort implements AppSettingStorePort {
  final Map<String, String> values = <String, String>{};

  @override
  Future<Result<String?, EchoError>> getSetting(String key) async =>
      Ok<String?, EchoError>(values[key]);

  @override
  Future<Result<void, EchoError>> setSetting(
    String key,
    String valueJson, {
    int? updatedAtMs,
  }) async {
    values[key] = valueJson;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> deleteSetting(String key) async {
    values.remove(key);
    return const Ok<void, EchoError>(null);
  }
}

/// In-memory [CasAssetStorePort] fake storing clip audio bytes.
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

/// In-memory [srs.FlashcardRepository] exercising [srs.ReviewSchedulerPort]
/// scheduling, language isolation, mistake-pool feedback, and settings.
final class InMemoryFlashcardRepository implements srs.FlashcardRepository {
  InMemoryFlashcardRepository({
    required this.scheduler,
    this.eventBus,
  });

  final srs.ReviewSchedulerPort scheduler;
  final DomainEventBus? eventBus;

  final Map<String, FlashcardRecord> cards = <String, FlashcardRecord>{};
  final Map<String, DictationItemRecord> mistakeItems =
      <String, DictationItemRecord>{};
  final Set<String> detachedClipIds = <String>{};
  final Map<String, List<ClipTranscriptSegment>> clipSegmentsByCardId =
      <String, List<ClipTranscriptSegment>>{};
  srs.FlashcardSettings savedSettings = const srs.FlashcardSettings();

  void seedCard(
    FlashcardRecord card, {
    bool isSourceDetached = false,
    List<ClipTranscriptSegment> clipSegments = const <ClipTranscriptSegment>[],
  }) {
    cards[card.id] = card;
    if (isSourceDetached && card.clipId != null) {
      detachedClipIds.add(card.clipId!);
    }
    if (clipSegments.isNotEmpty) {
      clipSegmentsByCardId[card.id] = clipSegments;
    }
  }

  @override
  Future<Result<List<srs.FlashcardViewItem>, EchoError>> loadCards({
    required String languageCode,
    srs.FlashcardStatusFilter statusFilter = srs.FlashcardStatusFilter.dueToday,
    srs.FlashcardCategory? category,
    int? nowMs,
  }) async {
    final effectiveNow = nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    final nowUtc = DateTime.fromMillisecondsSinceEpoch(effectiveNow, isUtc: true);
    final endOfUtcDay =
        DateTime.utc(nowUtc.year, nowUtc.month, nowUtc.day, 23, 59, 59, 999)
            .millisecondsSinceEpoch;
    final dueHorizonMs = math.max(
      endOfUtcDay,
      effectiveNow + const Duration(hours: 4).inMilliseconds,
    );
    final filtered = cards.values.where((card) {
      if (card.languageCode != languageCode) return false;
      if (category != null) {
        final match = switch (category) {
          srs.FlashcardCategory.word => card.cardType == 'word',
          srs.FlashcardCategory.subtitle => card.cardType == 'subtitle',
          srs.FlashcardCategory.clip => card.cardType == 'clip',
        };
        if (!match) return false;
      }
      return switch (statusFilter) {
        srs.FlashcardStatusFilter.dueToday =>
          card.status == 'active' && card.dueAt <= dueHorizonMs,
        srs.FlashcardStatusFilter.all => card.status == 'active',
        srs.FlashcardStatusFilter.archived => card.status == 'archived',
      };
    }).toList()
      ..sort((a, b) => a.dueAt.compareTo(b.dueAt));

    final items = filtered.map((card) {
      final state = srs.ReviewCardState(
        stability: card.fsrsStability,
        difficulty: card.fsrsDifficulty,
        reps: card.reps,
        lapses: card.lapses,
        dueAtMs: card.dueAt,
      );
      return srs.FlashcardViewItem(
        card: card,
        isSourceDetached:
            card.clipId != null && detachedClipIds.contains(card.clipId),
        scheduleDisplay: scheduler.describeState(state),
        clipSegments:
            clipSegmentsByCardId[card.id] ?? const <ClipTranscriptSegment>[],
      );
    }).toList(growable: false);
    return Ok<List<srs.FlashcardViewItem>, EchoError>(items);
  }

  @override
  Future<Result<FlashcardRecord, EchoError>> reviewCard({
    required String cardId,
    required ReviewRating rating,
    int? elapsedMs,
    int? nowMs,
  }) async {
    final card = cards[cardId];
    if (card == null) {
      return const Err<FlashcardRecord, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'card not found'),
      );
    }
    final effectiveNow = nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    final schedRes = scheduler.schedule(
      srs.ReviewScheduleRequest(
        currentState: srs.ReviewCardState(
          stability: card.fsrsStability,
          difficulty: card.fsrsDifficulty,
          reps: card.reps,
          lapses: card.lapses,
          dueAtMs: card.dueAt,
        ),
        rating: rating,
        nowMs: effectiveNow,
      ),
    );
    if (schedRes.isErr) {
      return Err<FlashcardRecord, EchoError>(schedRes.errorOrNull!);
    }
    final next = schedRes.valueOrNull!.nextState;
    final updated = FlashcardRecord(
      id: card.id,
      languageCode: card.languageCode,
      cardType: card.cardType,
      frontText: card.frontText,
      backMeaning: card.backMeaning,
      contextSentence: card.contextSentence,
      contextTrans: card.contextTrans,
      mediaId: card.mediaId,
      clipId: card.clipId,
      timestampMs: card.timestampMs,
      audioBlobHash: card.audioBlobHash,
      cefrLevel: card.cefrLevel,
      status: card.status,
      fsrsStability: next.stability,
      fsrsDifficulty: next.difficulty,
      reps: next.reps,
      lapses: next.lapses,
      dueAt: next.dueAtMs,
      updatedAt: effectiveNow,
    );
    cards[cardId] = updated;

    if (rating == ReviewRating.forgot) {
      final sentence = (card.contextSentence?.trim().isNotEmpty == true)
          ? card.contextSentence!.trim()
          : card.frontText;
      final existing = mistakeItems[sentence];
      mistakeItems[sentence] = DictationItemRecord(
        id: existing?.id ?? UuidV7.generate(),
        languageCode: card.languageCode,
        sourceKind: 'mistake',
        mediaId: card.mediaId,
        clipId: card.clipId,
        sentenceText: sentence,
        translationText: card.contextTrans ?? card.backMeaning,
        audioBlobHash: card.audioBlobHash,
        mistakeCount: (existing?.mistakeCount ?? 0) + 1,
        lastPracticedAt: effectiveNow,
        updatedAt: effectiveNow,
      );
    }

    eventBus?.emit(
      FlashcardReviewedEvent(
        cardId: cardId,
        languageCode: card.languageCode,
        rating: rating.value,
      ),
    );
    return Ok<FlashcardRecord, EchoError>(updated);
  }

  @override
  Future<Result<FlashcardRecord, EchoError>> postponeCard({
    required String cardId,
    required int dueAtMs,
    int? nowMs,
  }) async {
    final card = cards[cardId];
    if (card == null) {
      return const Err<FlashcardRecord, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'card not found'),
      );
    }
    final updated = FlashcardRecord(
      id: card.id,
      languageCode: card.languageCode,
      cardType: card.cardType,
      frontText: card.frontText,
      backMeaning: card.backMeaning,
      contextSentence: card.contextSentence,
      contextTrans: card.contextTrans,
      mediaId: card.mediaId,
      clipId: card.clipId,
      timestampMs: card.timestampMs,
      audioBlobHash: card.audioBlobHash,
      cefrLevel: card.cefrLevel,
      status: card.status,
      fsrsStability: card.fsrsStability,
      fsrsDifficulty: card.fsrsDifficulty,
      reps: card.reps,
      lapses: card.lapses,
      dueAt: dueAtMs,
      updatedAt: nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    cards[cardId] = updated;
    return Ok<FlashcardRecord, EchoError>(updated);
  }

  @override
  Future<Result<void, EchoError>> editCardNote(
    String cardId,
    String backMeaning,
  ) async {
    final card = cards[cardId];
    if (card == null) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'card not found'),
      );
    }
    cards[cardId] = FlashcardRecord(
      id: card.id,
      languageCode: card.languageCode,
      cardType: card.cardType,
      frontText: card.frontText,
      backMeaning: backMeaning,
      contextSentence: card.contextSentence,
      contextTrans: card.contextTrans,
      mediaId: card.mediaId,
      clipId: card.clipId,
      timestampMs: card.timestampMs,
      audioBlobHash: card.audioBlobHash,
      cefrLevel: card.cefrLevel,
      status: card.status,
      fsrsStability: card.fsrsStability,
      fsrsDifficulty: card.fsrsDifficulty,
      reps: card.reps,
      lapses: card.lapses,
      dueAt: card.dueAt,
      updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> setArchived(
    String cardId, {
    required bool archived,
  }) async {
    final card = cards[cardId];
    if (card == null) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'card not found'),
      );
    }
    cards[cardId] = FlashcardRecord(
      id: card.id,
      languageCode: card.languageCode,
      cardType: card.cardType,
      frontText: card.frontText,
      backMeaning: card.backMeaning,
      contextSentence: card.contextSentence,
      contextTrans: card.contextTrans,
      mediaId: card.mediaId,
      clipId: card.clipId,
      timestampMs: card.timestampMs,
      audioBlobHash: card.audioBlobHash,
      cefrLevel: card.cefrLevel,
      status: archived ? 'archived' : 'active',
      fsrsStability: card.fsrsStability,
      fsrsDifficulty: card.fsrsDifficulty,
      reps: card.reps,
      lapses: card.lapses,
      dueAt: card.dueAt,
      updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> deleteCard(String cardId) async {
    cards.remove(cardId);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<srs.FlashcardSettings, EchoError>> loadSettings() async =>
      Ok<srs.FlashcardSettings, EchoError>(savedSettings);

  @override
  Future<Result<void, EchoError>> saveSettings(
    srs.FlashcardSettings settings,
  ) async {
    savedSettings = settings;
    return const Ok<void, EchoError>(null);
  }
}
