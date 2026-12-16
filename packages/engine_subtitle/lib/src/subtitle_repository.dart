import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import 'dual_track_aligner.dart';
import 'encoding_detector.dart';
import 'format_parser.dart';
import 'subtitle_models.dart';
import 'subtitle_normalizer.dart';

/// Stage 5: Persists subtitle bindings, normalized CAS cue payloads,
/// non-destructive `subtitle_patches`, `±100ms` offsets, and `subtitle_fts`.
final class SubtitleRepository {
  SubtitleRepository({required this.db});

  final EchoDatabase db;

  /// Runs Stages 1–4 on [bytes], stores bindings + normalized payloads, and indexes FTS5.
  Future<Result<AlignedSubtitleTrack, EchoError>> bindLocalSubtitle({
    required String mediaId,
    required SubtitleSlot slot,
    required String languageCode,
    required Uint8List bytes,
    String? fileName,
    bool splitBilingual = false,
    String secondaryLanguageCode = 'zh',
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
          await _upsertBinding(
            mediaId: mediaId,
            slot: SubtitleSlot.secondaryNative,
            originType: originType,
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

  /// Updates secondary track delay (`offset_ms`, e.g. ±100ms steps) and refreshes FTS5.
  Future<Result<AlignedSubtitleTrack, EchoError>> updateSecondaryOffset({
    required String mediaId,
    required int offsetMs,
  }) async {
    try {
      final secondary = await (db.select(db.subtitleBindings)
            ..where(
              (t) =>
                  t.mediaId.equals(mediaId) &
                  t.slot.equals(SubtitleSlot.secondaryNative.dbValue),
            ))
          .getSingleOrNull();
      if (secondary == null) {
        return const Err<AlignedSubtitleTrack, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '当前尚未绑定副字幕轨道',
          ),
        );
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await (db.update(db.subtitleBindings)
            ..where((t) => t.id.equals(secondary.id)))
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
          message: 'Failed to update secondary subtitle offset',
          cause: e,
        ),
      );
    }
  }

  /// Loads primary subtitle binding hash + normalized cues for [mediaId].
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
  Future<List<ParsedSubtitleCue>?> loadCachedSmartTranslation({
    required String primaryBlobHash,
    required String targetLanguageCode,
  }) async {
    final hash = await db.getSetting(
      _smartTransPointerKey(primaryBlobHash, targetLanguageCode),
    );
    if (hash == null || hash.isEmpty) return null;
    final cues = await _readCuePayload(hash);
    return cues.isEmpty ? null : cues;
  }

  /// Binds a batch-translated secondary subtitle track (`ai_translate`) and caches
  /// it permanently keyed by `(primaryBlobHash, targetLanguageCode)`.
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

  /// Persists a non-destructive single-cue patch without modifying original files.
  Future<Result<void, EchoError>> saveCuePatch({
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

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final existing = await (db.select(db.subtitlePatches)
            ..where(
              (t) =>
                  t.bindingId.equals(bindingId) &
                  t.cueIndex.equals(cueIndex),
            ))
          .getSingleOrNull();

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

  /// Loads merged dual-track cues (with offset & `subtitle_patches` applied) for [mediaId].
  Future<Result<AlignedSubtitleTrack, EchoError>> loadAlignedTrack(
    String mediaId,
  ) async {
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

      final primaryCues = primary != null
          ? await _readCuePayload(primary.fileBlobHash)
          : const <ParsedSubtitleCue>[];
      final secondaryCues = secondary != null
          ? await _readCuePayload(secondary.fileBlobHash)
          : const <ParsedSubtitleCue>[];

      final aligned = DualTrackAligner.align(
        primary: primaryCues,
        secondary: secondaryCues,
        secondaryOffsetMs: secondary?.offsetMs ?? 0,
      );

      final merged = primary == null
          ? aligned
          : await _applyPatches(primary.id, aligned);

      return Ok<AlignedSubtitleTrack, EchoError>(
        AlignedSubtitleTrack(
          mediaId: mediaId,
          cues: merged,
          primaryBindingId: primary?.id,
          primaryLanguageCode: primary?.languageCode,
          primaryOriginType: primary?.originType,
          secondaryBindingId: secondary?.id,
          secondaryLanguageCode: secondary?.languageCode,
          secondaryOriginType: secondary?.originType,
          secondaryOffsetMs: secondary?.offsetMs ?? 0,
        ),
      );
    } catch (e) {
      return Err<AlignedSubtitleTrack, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to load aligned subtitle track',
          cause: e,
        ),
      );
    }
  }

  Future<void> _rebuildTrackAndFts(String mediaId) async {
    final trackRes = await loadAlignedTrack(mediaId);
    if (trackRes.isErr) return;
    final track = trackRes.valueOrNull!;
    final lang = track.primaryLanguageCode ?? 'en';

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

  Future<List<ParsedSubtitleCue>> _applyPatches(
    String bindingId,
    List<ParsedSubtitleCue> baseCues,
  ) async {
    final patches = await (db.select(db.subtitlePatches)
          ..where((t) => t.bindingId.equals(bindingId)))
        .get();
    if (patches.isEmpty) return baseCues;

    final byIdx = <int, SubtitlePatche>{for (final p in patches) p.cueIndex: p};
    return baseCues.map((c) {
      final p = byIdx[c.index];
      if (p == null) return c;
      return c.copyWith(
        startMs: p.startMs,
        endMs: p.endMs,
        text: p.editedText,
        translation: p.editedTrans,
      );
    }).toList(growable: false);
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
      // Clear stale patches tied to replaced track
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

  static String _payloadHash(List<ParsedSubtitleCue> cues) {
    final raw = jsonEncode(cues.map((c) => c.toJson()).toList(growable: false));
    return sha256.convert(utf8.encode(raw)).toString();
  }
}
