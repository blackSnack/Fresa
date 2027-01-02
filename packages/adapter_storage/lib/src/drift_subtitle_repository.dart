import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:engine_subtitle/engine_subtitle.dart';

import 'echo_database_write_ops.dart';
import 'secondary_timeline_alignment.dart';

/// Drift-backed implementation of [SubtitleRepository] confined to
/// `adapter_storage` (ADR-0007).
final class DriftSubtitleRepository implements SubtitleRepository {
  DriftSubtitleRepository({required this.db});

  final EchoDatabase db;

  /// Runs Stages 1–4 on [bytes], stores bindings + normalized payloads, and indexes FTS5.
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
    try {
      final decodedRes = EncodingDetector.detectAndDecode(bytes);
      if (decodedRes.isErr) {
        return Err<AlignedSubtitleTrack, EchoError>(decodedRes.errorOrNull!);
      }

      final parsedRes = FormatParser.parse(
        rawText: decodedRes.valueOrNull!.text,
        fileName: fileName,
        rawBytes: bytes,
      );
      if (parsedRes.isErr) {
        return Err<AlignedSubtitleTrack, EchoError>(parsedRes.errorOrNull!);
      }

      final normalized = SubtitleNormalizer.normalize(parsedRes.valueOrNull!);
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;

      if (slot == SubtitleSlot.primaryTarget && splitBilingual) {
        final split = SubtitleNormalizer.detectAndSplitBilingual(normalized);
        if (split.isBilingualDetected) {
          final pHash = _payloadHash(split.primaryCues);
          final sHash = _payloadHash(split.secondaryCues);
          await _writeCuePayload(pHash, split.primaryCues, now);
          await _writeCuePayload(sHash, split.secondaryCues, now);

          await _upsertBinding(
            mediaId: mediaId,
            slot: SubtitleSlot.primaryTarget,
            originType: originType,
            languageCode: languageCode,
            fileBlobHash: pHash,
            now: now,
          );
          await _recordSlotCandidate(
            mediaId: mediaId,
            slot: SubtitleSlot.primaryTarget,
            originType: originType,
            label: _cleanCandidateLabel(fileName, originType, languageCode),
            languageCode: languageCode,
            fileBlobHash: pHash,
            now: now,
          );
          await _upsertBinding(
            mediaId: mediaId,
            slot: SubtitleSlot.secondaryNative,
            originType: originType,
            languageCode: secondaryLanguageCode,
            fileBlobHash: sHash,
            now: now,
          );
          await _recordSlotCandidate(
            mediaId: mediaId,
            slot: SubtitleSlot.secondaryNative,
            originType: originType,
            label: _cleanCandidateLabel(
              fileName,
              originType,
              secondaryLanguageCode,
            ),
            languageCode: secondaryLanguageCode,
            fileBlobHash: sHash,
            now: now,
          );

          final fp =
              SubtitleNormalizer.computeContentFingerprint(split.primaryCues);
          await (db.update(db.mediaItems)..where((t) => t.id.equals(mediaId)))
              .write(MediaItemsCompanion(
            contentFingerprint: Value(fp),
            updatedAt: Value(now),
          ));

          await _rebuildTrackAndFts(mediaId);
          return await loadAlignedTrack(mediaId);
        }
      }

      final blobHash = _payloadHash(normalized);
      await _writeCuePayload(blobHash, normalized, now);
      await _upsertBinding(
        mediaId: mediaId,
        slot: slot,
        originType: originType,
        languageCode: languageCode,
        fileBlobHash: blobHash,
        now: now,
      );
      await _recordSlotCandidate(
        mediaId: mediaId,
        slot: slot,
        originType: originType,
        label: _cleanCandidateLabel(fileName, originType, languageCode),
        languageCode: languageCode,
        fileBlobHash: blobHash,
        now: now,
      );

      if (slot == SubtitleSlot.primaryTarget) {
        final fp = SubtitleNormalizer.computeContentFingerprint(normalized);
        await (db.update(db.mediaItems)..where((t) => t.id.equals(mediaId)))
            .write(MediaItemsCompanion(
          contentFingerprint: Value(fp),
          updatedAt: Value(now),
        ));
      }

      await _rebuildTrackAndFts(mediaId);
      return await loadAlignedTrack(mediaId);
    } catch (e) {
      return Err<AlignedSubtitleTrack, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to bind local subtitle',
          cause: e,
        ),
      );
    }
  }

  /// Updates independent delay (`offset_ms`, e.g. ±100ms steps) for either
  /// primary or secondary subtitle track and refreshes FTS5.
  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> updateTrackOffset({
    required String mediaId,
    required SubtitleSlot slot,
    required int offsetMs,
  }) async {
    try {
      final binding = await (db.select(db.subtitleBindings)
            ..where(
              (t) => t.mediaId.equals(mediaId) & t.slot.equals(slot.dbValue),
            ))
          .getSingleOrNull();
      if (binding == null) {
        return Err<AlignedSubtitleTrack, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: slot == SubtitleSlot.primaryTarget
                ? '当前尚未绑定主字幕轨道'
                : '当前尚未绑定副字幕轨道',
          ),
        );
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await (db.update(db.subtitleBindings)
            ..where((t) => t.id.equals(binding.id)))
          .write(
        SubtitleBindingsCompanion(
          offsetMs: Value(offsetMs),
          updatedAt: Value(now),
        ),
      );
      await _rebuildTrackAndFts(mediaId);
      return await loadAlignedTrack(mediaId);
    } catch (e) {
      return Err<AlignedSubtitleTrack, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '更新字幕延迟失败',
          cause: e,
        ),
      );
    }
  }

  /// Updates secondary track delay (`offset_ms`, e.g. ±100ms steps) and refreshes FTS5.
  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> updateSecondaryOffset({
    required String mediaId,
    required int offsetMs,
  }) {
    return updateTrackOffset(
      mediaId: mediaId,
      slot: SubtitleSlot.secondaryNative,
      offsetMs: offsetMs,
    );
  }

  /// Automatically aligns [slot] (primary OR secondary independently) directly
  /// against the video audio speech envelope using [AudioSubtitleAligner].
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
    if (cancelToken?.isCancelled ?? false) {
      return const Err(
        EchoError(code: EchoErrorCode.cancelled, message: '自动对齐已取消'),
      );
    }
    try {
      final binding = await (db.select(db.subtitleBindings)
            ..where(
              (t) => t.mediaId.equals(mediaId) & t.slot.equals(slot.dbValue),
            ))
          .getSingleOrNull();
      if (binding == null) {
        return Err(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: slot == SubtitleSlot.primaryTarget
                ? '当前尚未开启主轨字幕'
                : '当前尚未开启副轨字幕',
          ),
        );
      }

      final cues = await _readCuePayload(binding.fileBlobHash);
      final res = AudioSubtitleAligner.alignTimeline(
        envelope: envelope,
        cues: cues,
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

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final isSimpleShift = res.timelineMap.isSingleConstantShift;
      final persistedOffsetMs =
          isSimpleShift ? res.timelineMap.primaryOffsetMs : 0;
      if (isSimpleShift) {
        await _clearTimelineMap(binding.id);
      } else {
        await _writeTimelineMap(binding.id, res.timelineMap, now);
      }
      await (db.update(db.subtitleBindings)
            ..where((t) => t.id.equals(binding.id)))
          .write(
        SubtitleBindingsCompanion(
          offsetMs: Value(persistedOffsetMs),
          updatedAt: Value(now),
        ),
      );
      await _rebuildTrackAndFts(mediaId);
      final updatedTrack = await loadAlignedTrack(mediaId);
      if (updatedTrack.isErr) {
        return Err(updatedTrack.errorOrNull!);
      }
      return Ok((
        track: updatedTrack.valueOrNull!,
        appliedOffsetMs: isSimpleShift
            ? res.timelineMap.primaryOffsetMs
            : res.globalOffsetMs,
        segmentCount: res.segmentCount,
        scale: res.scale,
        confidence: res.confidence,
        isReliable: true,
      ));
    } catch (e) {
      return Err(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '音频自动对齐失败',
          cause: e,
        ),
      );
    }
  }

  /// Automatically aligns the secondary subtitle track onto the primary track
  /// by estimating their constant relative timeline shift (fallback when audio
  /// envelope extraction is unavailable).
  @override
  Future<Result<({AlignedSubtitleTrack track, int appliedOffsetMs}), EchoError>>
      autoAlignSecondaryTrack(String mediaId) async {
    try {
      final bindings = await (db.select(db.subtitleBindings)
            ..where((t) => t.mediaId.equals(mediaId)))
          .get();
      SubtitleBinding? primary;
      SubtitleBinding? secondary;
      for (final b in bindings) {
        if (b.slot == SubtitleSlot.primaryTarget.dbValue) primary = b;
        if (b.slot == SubtitleSlot.secondaryNative.dbValue) secondary = b;
      }
      if (primary == null || secondary == null) {
        return const Err<({AlignedSubtitleTrack track, int appliedOffsetMs}), EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '需要同时开启主轨和副轨后才能按文本对齐',
          ),
        );
      }

      final rawPrimaryCues = await _readCuePayload(primary.fileBlobHash);
      final primaryMap = await _readTimelineMap(primary.id);
      final primaryCues = primaryMap != null
          ? primaryMap.apply(rawPrimaryCues)
          : rawPrimaryCues;
      final secondaryCues = await _readCuePayload(secondary.fileBlobHash);
      final resolved = resolveSecondaryTrackAlignment(
        rawPrimaryCues: rawPrimaryCues,
        mappedPrimaryCues: primaryCues,
        primaryOffsetMs: primary.offsetMs,
        primaryMap: primaryMap,
        secondaryCues: secondaryCues,
      );
      final secondaryId = secondary.id;
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      if (resolved.timelineMap == null) {
        await _clearTimelineMap(secondaryId);
      } else {
        await _writeTimelineMap(secondaryId, resolved.timelineMap!, now);
      }
      await (db.update(db.subtitleBindings)
            ..where((t) => t.id.equals(secondaryId)))
          .write(
        SubtitleBindingsCompanion(
          offsetMs: Value(resolved.offsetMs),
          updatedAt: Value(now),
        ),
      );
      await _rebuildTrackAndFts(mediaId);
      final trackRes = await loadAlignedTrack(mediaId);
      if (trackRes.isErr) {
        return Err<({AlignedSubtitleTrack track, int appliedOffsetMs}), EchoError>(
          trackRes.errorOrNull!,
        );
      }
      return Ok<({AlignedSubtitleTrack track, int appliedOffsetMs}), EchoError>(
        (
          track: trackRes.valueOrNull!,
          appliedOffsetMs: resolved.appliedOffsetMs,
        ),
      );
    } catch (e) {
      return Err<({AlignedSubtitleTrack track, int appliedOffsetMs}), EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '自动对齐副轨失败',
          cause: e,
        ),
      );
    }
  }

  /// Lists all stored subtitle candidates for [mediaId] + [slot], marking the
  /// currently bound candidate (if any) with `isActive = true`.
  @override
  Future<Result<List<SubtitleTrackCandidate>, EchoError>> listSlotCandidates({
    required String mediaId,
    required SubtitleSlot slot,
  }) async {
    try {
      final activeBinding = await (db.select(db.subtitleBindings)
            ..where(
              (t) => t.mediaId.equals(mediaId) & t.slot.equals(slot.dbValue),
            ))
          .getSingleOrNull();
      final stored = await _readSlotCandidates(mediaId, slot);
      final candidates = List<SubtitleTrackCandidate>.of(stored);

      // Auto-bootstrap legacy bound tracks that predate candidate history.
      final activeHash = activeBinding?.fileBlobHash;
      if (activeBinding != null &&
          activeHash != null &&
          activeHash.isNotEmpty &&
          !candidates.any((c) => c.fileBlobHash == activeHash)) {
        final origin = SubtitleOriginType.values.firstWhere(
          (o) => o.dbValue == activeBinding.originType,
          orElse: () => SubtitleOriginType.localFile,
        );
        final synthetic = SubtitleTrackCandidate(
          id: activeBinding.id,
          slot: slot,
          originType: origin,
          label: _cleanCandidateLabel(null, origin, activeBinding.languageCode),
          languageCode: activeBinding.languageCode,
          fileBlobHash: activeHash,
          addedAtMs: activeBinding.updatedAt,
        );
        candidates.insert(0, synthetic);
        await _writeSlotCandidates(mediaId, slot, candidates, activeBinding.updatedAt);
      }

      return Ok<List<SubtitleTrackCandidate>, EchoError>(
        candidates
            .map(
              (c) => c.copyWith(
                isActive: activeHash != null && c.fileBlobHash == activeHash,
              ),
            )
            .toList(growable: false),
      );
    } catch (e) {
      return Err<List<SubtitleTrackCandidate>, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取字幕候选列表失败',
          cause: e,
        ),
      );
    }
  }

  /// Activates [candidateId] for [slot] (mutually exclusive with other candidates
  /// in the same slot) and refreshes the aligned track + FTS5 index.
  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> activateSlotCandidate({
    required String mediaId,
    required SubtitleSlot slot,
    required String candidateId,
  }) async {
    try {
      final stored = await _readSlotCandidates(mediaId, slot);
      SubtitleTrackCandidate? target;
      for (final c in stored) {
        if (c.id == candidateId) {
          target = c;
          break;
        }
      }
      if (target == null) {
        return const Err<AlignedSubtitleTrack, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: '找不到对应的字幕候选'),
        );
      }
      final cues = await _readCuePayload(target.fileBlobHash);
      if (cues.isEmpty) {
        return const Err<AlignedSubtitleTrack, EchoError>(
          EchoError(code: EchoErrorCode.storageError, message: '该字幕内容已失效'),
        );
      }
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await _upsertBinding(
        mediaId: mediaId,
        slot: slot,
        originType: target.originType,
        languageCode: target.languageCode,
        fileBlobHash: target.fileBlobHash,
        now: now,
      );
      if (slot == SubtitleSlot.primaryTarget) {
        final fp = SubtitleNormalizer.computeContentFingerprint(cues);
        await (db.update(db.mediaItems)..where((t) => t.id.equals(mediaId)))
            .write(MediaItemsCompanion(
          contentFingerprint: Value(fp),
          updatedAt: Value(now),
        ));
      }
      await _rebuildTrackAndFts(mediaId);
      return await loadAlignedTrack(mediaId);
    } catch (e) {
      return Err<AlignedSubtitleTrack, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '切换字幕轨道失败',
          cause: e,
        ),
      );
    }
  }

  /// Deactivates the active binding for [slot] without deleting saved candidates.
  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> deactivateSlot({
    required String mediaId,
    required SubtitleSlot slot,
  }) async {
    try {
      final existing = await (db.select(db.subtitleBindings)
            ..where(
              (t) => t.mediaId.equals(mediaId) & t.slot.equals(slot.dbValue),
            ))
          .getSingleOrNull();
      if (existing != null) {
        await _clearTimelineMap(existing.id);
        await (db.delete(db.subtitleBindings)
              ..where((t) => t.id.equals(existing.id)))
            .go();
      }
      await _rebuildTrackAndFts(mediaId);
      return await loadAlignedTrack(mediaId);
    } catch (e) {
      return Err<AlignedSubtitleTrack, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '关闭字幕轨道失败',
          cause: e,
        ),
      );
    }
  }

  /// Removes a saved candidate from [slot]. If it was active, deactivates the slot.
  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> removeSlotCandidate({
    required String mediaId,
    required SubtitleSlot slot,
    required String candidateId,
  }) async {
    try {
      final stored = await _readSlotCandidates(mediaId, slot);
      SubtitleTrackCandidate? removed;
      final remaining = <SubtitleTrackCandidate>[];
      for (final c in stored) {
        if (c.id == candidateId) {
          removed = c;
        } else {
          remaining.add(c);
        }
      }
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await _writeSlotCandidates(mediaId, slot, remaining, now);
      if (removed != null) {
        final active = await (db.select(db.subtitleBindings)
              ..where(
                (t) => t.mediaId.equals(mediaId) & t.slot.equals(slot.dbValue),
              ))
            .getSingleOrNull();
        if (active != null && active.fileBlobHash == removed.fileBlobHash) {
          await _clearTimelineMap(active.id);
          await (db.delete(db.subtitleBindings)
                ..where((t) => t.id.equals(active.id)))
              .go();
          await _rebuildTrackAndFts(mediaId);
        }
      }
      return await loadAlignedTrack(mediaId);
    } catch (e) {
      return Err<AlignedSubtitleTrack, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '移除字幕候选失败',
          cause: e,
        ),
      );
    }
  }

  /// Loads primary subtitle binding hash + normalized cues for [mediaId].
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
    try {
      final primary = await (db.select(db.subtitleBindings)
            ..where(
              (t) =>
                  t.mediaId.equals(mediaId) &
                  t.slot.equals(SubtitleSlot.primaryTarget.dbValue),
            ))
          .getSingleOrNull();
      if (primary == null) {
        return const Ok((
          bindingId: null,
          languageCode: null,
          fileBlobHash: null,
          cues: <ParsedSubtitleCue>[],
        ));
      }
      final cues = await _readCuePayload(primary.fileBlobHash);
      return Ok((
        bindingId: primary.id,
        languageCode: primary.languageCode,
        fileBlobHash: primary.fileBlobHash,
        cues: cues,
      ));
    } catch (e) {
      return Err(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to inspect primary subtitle binding',
          cause: e,
        ),
      );
    }
  }

  /// Reads permanent local Smart Translation cache for ([primaryBlobHash], [targetLanguageCode]).
  @override
  Future<Result<List<ParsedSubtitleCue>?, EchoError>>
      loadCachedSmartTranslation({
    required String primaryBlobHash,
    required String targetLanguageCode,
  }) async {
    try {
      final hash = await db.getSetting(
        _smartTransPointerKey(primaryBlobHash, targetLanguageCode),
      );
      if (hash == null || hash.isEmpty) {
        return const Ok<List<ParsedSubtitleCue>?, EchoError>(null);
      }
      final cues = await _readCuePayload(hash);
      return Ok<List<ParsedSubtitleCue>?, EchoError>(
        cues.isEmpty ? null : cues,
      );
    } catch (e) {
      return Err<List<ParsedSubtitleCue>?, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取智能翻译缓存失败',
          cause: e,
        ),
      );
    }
  }

  /// Binds a batch-translated secondary subtitle track (`ai_translate`) and caches
  /// it permanently keyed by `(primaryBlobHash, targetLanguageCode)`.
  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> bindSmartTranslationTrack({
    required String mediaId,
    required String primaryBlobHash,
    required String targetLanguageCode,
    required List<ParsedSubtitleCue> translatedCues,
  }) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final normalized = SubtitleNormalizer.normalize(translatedCues);
      final blobHash = _payloadHash(normalized);
      await _writeCuePayload(blobHash, normalized, now);
      await db.setSetting(
        _smartTransPointerKey(primaryBlobHash, targetLanguageCode),
        blobHash,
        updatedAtMs: now,
      );
      await _upsertBinding(
        mediaId: mediaId,
        slot: SubtitleSlot.secondaryNative,
        originType: SubtitleOriginType.aiTranslate,
        languageCode: targetLanguageCode.toLowerCase(),
        fileBlobHash: blobHash,
        now: now,
      );
      await _recordSlotCandidate(
        mediaId: mediaId,
        slot: SubtitleSlot.secondaryNative,
        originType: SubtitleOriginType.aiTranslate,
        label: _cleanCandidateLabel(
          '智能翻译',
          SubtitleOriginType.aiTranslate,
          targetLanguageCode.toLowerCase(),
        ),
        languageCode: targetLanguageCode.toLowerCase(),
        fileBlobHash: blobHash,
        now: now,
      );
      await _rebuildTrackAndFts(mediaId);
      return await loadAlignedTrack(mediaId);
    } catch (e) {
      return Err<AlignedSubtitleTrack, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to persist smart translation track',
          cause: e,
        ),
      );
    }
  }

  static String _smartTransPointerKey(
    String primaryBlobHash,
    String targetLanguageCode,
  ) =>
      'subtitle.smart_trans.$primaryBlobHash.${targetLanguageCode.trim().toLowerCase()}';

  /// Persists a non-destructive single-cue patch bound strictly to raw cue
  /// [cueIndex] and raw timestamps *before* `SubtitleTimelineMap` and track
  /// `offsetMs` without modifying original files.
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
    try {
      final binding = await (db.select(db.subtitleBindings)
            ..where((t) => t.id.equals(bindingId)))
          .getSingleOrNull();
      if (binding == null) {
        return const Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '字幕绑定不存在',
          ),
        );
      }

      final cues = await _readCuePayload(binding.fileBlobHash);
      ParsedSubtitleCue? rawCue;
      for (final c in cues) {
        if (c.index == cueIndex) {
          rawCue = c;
          break;
        }
      }
      final existing = await (db.select(db.subtitlePatches)
            ..where(
              (t) =>
                  t.bindingId.equals(bindingId) &
                  t.cueIndex.equals(cueIndex),
            ))
          .getSingleOrNull();

      final hasTimeUpdate = startMs != null || endMs != null;
      final validation = validateCuePatchInput(
        cueIndex: cueIndex,
        startMs: hasTimeUpdate ? (startMs ?? existing?.startMs) : startMs,
        endMs: hasTimeUpdate ? (endMs ?? existing?.endMs) : endMs,
        rawCue: rawCue,
        requireRawCue: true,
      );
      if (validation.isErr) {
        return validation;
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;

      if (existing != null) {
        await (db.update(db.subtitlePatches)
              ..where((t) => t.id.equals(existing.id)))
            .write(
          SubtitlePatchesCompanion(
            startMs: startMs != null ? Value(startMs) : const Value.absent(),
            endMs: endMs != null ? Value(endMs) : const Value.absent(),
            editedText:
                editedText != null ? Value(editedText) : const Value.absent(),
            editedTrans:
                editedTrans != null ? Value(editedTrans) : const Value.absent(),
            updatedAt: Value(now),
          ),
        );
      } else {
        await db.into(db.subtitlePatches).insert(
              SubtitlePatchesCompanion.insert(
                id: UuidV7.generate(),
                bindingId: bindingId,
                cueIndex: cueIndex,
                startMs: Value(startMs),
                endMs: Value(endMs),
                editedText: Value(editedText),
                editedTrans: Value(editedTrans),
                updatedAt: now,
              ),
            );
      }

      await _rebuildTrackAndFts(binding.mediaId);
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to save non-destructive subtitle patch',
          cause: e,
        ),
      );
    }
  }

  /// Loads the canonical 5-step effective subtitle snapshot for ([libraryId], [mediaId]).
  @override
  Future<Result<EffectiveSubtitleSnapshot, EchoError>> loadEffectiveSnapshot(
    StudyLibraryId libraryId,
    String mediaId, {
    String cefrLevel = 'B1',
  }) async {
    try {
      final bindings = await (db.select(db.subtitleBindings)
            ..where((t) => t.mediaId.equals(mediaId)))
          .get();

      SubtitleBinding? primary;
      SubtitleBinding? secondary;
      for (final b in bindings) {
        if (b.slot == SubtitleSlot.primaryTarget.dbValue) primary = b;
        if (b.slot == SubtitleSlot.secondaryNative.dbValue) secondary = b;
      }

      final primaryData = await _loadRawTrackData(primary);
      final secondaryData = await _loadRawTrackData(secondary);

      return Ok<EffectiveSubtitleSnapshot, EchoError>(
        buildEffectiveSubtitleSnapshot(
          libraryId: libraryId,
          mediaId: mediaId,
          cefrLevel: cefrLevel,
          primary: primaryData,
          secondary: secondaryData,
        ),
      );
    } catch (e) {
      return Err<EffectiveSubtitleSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to load effective subtitle snapshot',
          cause: e,
        ),
      );
    }
  }

  Future<RawSubtitleTrackData?> _loadRawTrackData(
    SubtitleBinding? binding,
  ) async {
    if (binding == null) return null;
    final rawCues = await _readCuePayload(binding.fileBlobHash);
    final map = await _readTimelineMap(binding.id);
    final patchRows = await (db.select(db.subtitlePatches)
          ..where((t) => t.bindingId.equals(binding.id)))
        .get();
    final patches = patchRows
        .map(
          (p) => SubtitleCuePatchRecord(
            cueIndex: p.cueIndex,
            startMs: p.startMs,
            endMs: p.endMs,
            editedText: p.editedText,
            editedTrans: p.editedTrans,
          ),
        )
        .toList(growable: false);
    return RawSubtitleTrackData(
      bindingId: binding.id,
      languageCode: binding.languageCode,
      originType: binding.originType,
      offsetMs: binding.offsetMs,
      timelineMap: map,
      rawCues: rawCues,
      patches: patches,
    );
  }

  /// Loads merged dual-track cues (with patches applied before timeline map &
  /// offsetMs) for [mediaId].
  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> loadAlignedTrack(
    String mediaId, {
    StudyLibraryId? libraryId,
  }) async {
    final effectiveLibraryId = libraryId ?? StudyLibraryId('en');
    final snapRes = await loadEffectiveSnapshot(effectiveLibraryId, mediaId);
    if (snapRes.isErr) {
      return Err<AlignedSubtitleTrack, EchoError>(snapRes.errorOrNull!);
    }
    return Ok<AlignedSubtitleTrack, EchoError>(
      snapRes.valueOrNull!.toAlignedTrack(),
    );
  }

  Future<void> _rebuildTrackAndFts(String mediaId) async {
    final trackRes = await loadAlignedTrack(mediaId);
    if (trackRes.isErr) return;
    final track = trackRes.valueOrNull!;
    final lang = track.primaryLanguageCode ?? 'und';

    await db.deleteSubtitleFtsForMedia(mediaId);
    await db.insertSubtitleFtsCues(
      track.cues
          .map(
            (c) => SubtitleFtsEntry(
              mediaId: mediaId,
              cueIndex: c.index,
              languageCode: lang,
              cueText: c.text,
              cueTrans: c.translation,
            ),
          )
          .toList(growable: false),
    );
  }

  Future<void> _upsertBinding({
    required String mediaId,
    required SubtitleSlot slot,
    required SubtitleOriginType originType,
    required String languageCode,
    required String fileBlobHash,
    required int now,
  }) async {
    final existing = await (db.select(db.subtitleBindings)
          ..where(
            (t) => t.mediaId.equals(mediaId) & t.slot.equals(slot.dbValue),
          ))
        .getSingleOrNull();
    if (existing != null) {
      // Clear stale patches and timeline map tied to replaced track
      await _clearTimelineMap(existing.id);
      await (db.delete(db.subtitlePatches)
            ..where((t) => t.bindingId.equals(existing.id)))
          .go();
      await (db.update(db.subtitleBindings)
            ..where((t) => t.id.equals(existing.id)))
          .write(
        SubtitleBindingsCompanion(
          originType: Value(originType.dbValue),
          languageCode: Value(languageCode),
          fileBlobHash: Value(fileBlobHash),
          offsetMs: const Value(0),
          updatedAt: Value(now),
        ),
      );
    } else {
      await db.into(db.subtitleBindings).insert(
            SubtitleBindingsCompanion.insert(
              id: UuidV7.generate(),
              mediaId: mediaId,
              slot: slot.dbValue,
              originType: originType.dbValue,
              languageCode: languageCode,
              fileBlobHash: Value(fileBlobHash),
              updatedAt: now,
            ),
          );
    }
  }

  static String _timelineMapKey(String bindingId) =>
      'subtitle.timeline_map.$bindingId';

  Future<SubtitleTimelineMap?> _readTimelineMap(String? bindingId) async {
    if (bindingId == null || bindingId.isEmpty) return null;
    final raw = await db.getSetting(_timelineMapKey(bindingId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final map = SubtitleTimelineMap.fromJson(decoded);
      return map.segments.isEmpty ? null : map;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeTimelineMap(
    String bindingId,
    SubtitleTimelineMap map,
    int now,
  ) async {
    await db.setSetting(
      _timelineMapKey(bindingId),
      jsonEncode(map.toJson()),
      updatedAtMs: now,
    );
  }

  Future<void> _clearTimelineMap(String bindingId) async {
    await (db.delete(db.appSettings)
          ..where((t) => t.key.equals(_timelineMapKey(bindingId))))
        .go();
  }

  Future<void> _writeCuePayload(
    String hash,
    List<ParsedSubtitleCue> cues,
    int now,
  ) async {
    final json = jsonEncode(<String, dynamic>{
      'cues': cues.map((c) => c.toJson()).toList(growable: false),
    });
    await db.setSetting('subtitle.blob.$hash', json, updatedAtMs: now);
  }

  Future<List<ParsedSubtitleCue>> _readCuePayload(String? hash) async {
    if (hash == null || hash.isEmpty) return const <ParsedSubtitleCue>[];
    final raw = await db.getSetting('subtitle.blob.$hash');
    if (raw == null || raw.isEmpty) return const <ParsedSubtitleCue>[];
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final list = (decoded['cues'] as List<dynamic>? ?? const <dynamic>[])
        .cast<Map<String, dynamic>>();
    return list.map(ParsedSubtitleCue.fromJson).toList(growable: false);
  }

  static String _slotCandidatesKey(String mediaId, SubtitleSlot slot) =>
      'subtitle.candidates.$mediaId.${slot.dbValue}';

  Future<List<SubtitleTrackCandidate>> _readSlotCandidates(
    String mediaId,
    SubtitleSlot slot,
  ) async {
    final raw = await db.getSetting(_slotCandidatesKey(mediaId, slot));
    if (raw == null || raw.trim().isEmpty) {
      return const <SubtitleTrackCandidate>[];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <SubtitleTrackCandidate>[];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(SubtitleTrackCandidate.fromJson)
          .where((c) => c.id.isNotEmpty && c.fileBlobHash.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const <SubtitleTrackCandidate>[];
    }
  }

  Future<void> _writeSlotCandidates(
    String mediaId,
    SubtitleSlot slot,
    List<SubtitleTrackCandidate> candidates,
    int now,
  ) async {
    final encoded = jsonEncode(
      candidates.map((c) => c.toJson()).toList(growable: false),
    );
    await db.setSetting(
      _slotCandidatesKey(mediaId, slot),
      encoded,
      updatedAtMs: now,
    );
  }

  Future<void> _recordSlotCandidate({
    required String mediaId,
    required SubtitleSlot slot,
    required SubtitleOriginType originType,
    required String label,
    required String languageCode,
    required String fileBlobHash,
    required int now,
  }) async {
    final current = List<SubtitleTrackCandidate>.of(
      await _readSlotCandidates(mediaId, slot),
    );
    final existingIdx =
        current.indexWhere((c) => c.fileBlobHash == fileBlobHash);
    if (existingIdx >= 0) {
      final existing = current.removeAt(existingIdx);
      current.insert(
        0,
        existing.copyWith(label: label, languageCode: languageCode),
      );
    } else {
      current.insert(
        0,
        SubtitleTrackCandidate(
          id: UuidV7.generate(),
          slot: slot,
          originType: originType,
          label: label,
          languageCode: languageCode,
          fileBlobHash: fileBlobHash,
          addedAtMs: now,
        ),
      );
    }
    await _writeSlotCandidates(mediaId, slot, current, now);
  }

  static String _cleanCandidateLabel(
    String? fileName,
    SubtitleOriginType originType,
    String languageCode,
  ) {
    final trimmed = (fileName ?? '').trim();
    if (trimmed.isNotEmpty) {
      return trimmed.replaceFirst(
        RegExp(r'\.(srt|ass|ssa|vtt|lrc|smi)$', caseSensitive: false),
        '',
      );
    }
    return switch (originType) {
      SubtitleOriginType.embedded => '视频内嵌字幕 ($languageCode)',
      SubtitleOriginType.localFile => '本地字幕 ($languageCode)',
      SubtitleOriginType.onlineDl => '在线字幕 ($languageCode)',
      SubtitleOriginType.aiAsr => 'AI 生成字幕 ($languageCode)',
      SubtitleOriginType.aiTranslate => '智能翻译 ($languageCode)',
    };
  }

  static String _payloadHash(List<ParsedSubtitleCue> cues) {
    final raw = jsonEncode(cues.map((c) => c.toJson()).toList(growable: false));
    return sha256.convert(utf8.encode(raw)).toString();
  }
}
