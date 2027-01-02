import 'dart:convert';
import 'dart:isolate';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';

import 'database_connection_pool.dart';
import 'secondary_timeline_alignment.dart';
import 'sqlite_asset_ledger_helpers.dart';
import 'sqlite_error_mapper.dart';
import 'sqlite_subtitle_snapshot_adapter.dart';

/// Split-DB [SubtitlePayloadStore] reading/writing `study_subtitle_payloads`
/// inside a single `study_<lang>.sqlite` (ADR-0007, ADR-0008).
final class SqliteSubtitlePayloadStoreAdapter implements SubtitlePayloadStore {
  const SqliteSubtitlePayloadStoreAdapter({
    required this.pool,
    required this.libraryId,
  });

  final StorageDatabasePool pool;
  final StudyLibraryId libraryId;

  @override
  Future<Result<void, EchoError>> writePayload(String hash, String json) async {
    final normalized = AssetLedgerTx.normalizeSha(hash);
    if (normalized == null) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '字幕哈希不能为空'),
      );
    }
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final byteSize = utf8.encode(json).length;
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          await db.into(db.studySubtitlePayloads).insertOnConflictUpdate(
                StudySubtitlePayloadsCompanion.insert(
                  sha256: normalized,
                  format: const Value('json'),
                  payloadJson: json,
                  byteSize: byteSize,
                  createdAt: now,
                  updatedAt: now,
                ),
              );
          await db.into(db.studyAssetBlobs).insert(
                StudyAssetBlobsCompanion.insert(
                  sha256: normalized,
                  mimeType: 'application/json',
                  byteSize: byteSize,
                  localRelPath: '',
                  createdAt: now,
                ),
                mode: InsertMode.insertOrIgnore,
              );
        }),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '写入库内字幕载荷失败'),
      );
    }
  }

  @override
  Future<Result<String?, EchoError>> readPayload(String hash) async {
    final normalized = AssetLedgerTx.normalizeSha(hash);
    if (normalized == null) {
      return const Ok<String?, EchoError>(null);
    }
    try {
      final row = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studySubtitlePayloads)
              ..where((t) => t.sha256.equals(normalized)))
            .getSingleOrNull(),
      );
      return Ok<String?, EchoError>(row?.payloadJson);
    } catch (e) {
      return Err<String?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取库内字幕载荷失败'),
      );
    }
  }
}

/// Function signature for executing CPU-intensive timeline alignment in
/// [SqliteSubtitleRepositoryAdapter.autoAlignTrackWithAudio]. Defaults to a
/// background [Isolate.run] and may be overridden in tests for deterministic
/// concurrency barriers.
typedef AutoAlignTimelineRunner = Future<AudioTimelineAlignResult> Function({
  required AudioSpeechEnvelope envelope,
  required List<ParsedSubtitleCue> cues,
  required int maxShiftMs,
});

/// Split-DB [SubtitleRepository] storing bindings, normalized payloads,
/// timeline maps, non-destructive cue patches, FTS5 entries, candidate lists,
/// and smart-translation caches strictly inside `study_<lang>.sqlite` with
/// explicit `asset_blob_refs` so orphan sweeps never discard live subtitles or
/// inactive candidates (ADR-0007, ADR-0008).
final class SqliteSubtitleRepositoryAdapter implements SubtitleRepository {
  SqliteSubtitleRepositoryAdapter({
    required this.pool,
    required this.libraryId,
    this.persistFiles = true,
    AutoAlignTimelineRunner? alignTimelineRunner,
    int Function()? nowMs,
  })  : _snapshotAdapter = SqliteSubtitleSnapshotAdapter(pool: pool),
        _alignTimelineRunner = alignTimelineRunner ?? _alignTimelineInBackground,
        _nowMs = nowMs ?? _defaultNowMs;

  final StorageDatabasePool pool;
  final StudyLibraryId libraryId;
  final bool persistFiles;
  final SqliteSubtitleSnapshotAdapter _snapshotAdapter;
  final AutoAlignTimelineRunner _alignTimelineRunner;
  final int Function() _nowMs;

  static int _defaultNowMs() => DateTime.now().toUtc().millisecondsSinceEpoch;

  static String slotCandidatesKey(String mediaId, SubtitleSlot slot) =>
      'subtitle.candidates.$mediaId.${slot.dbValue}';

  static String candidateOwnerId(String mediaId, String candidateId) =>
      '$mediaId|$candidateId';

  static String smartTransPointerKey(
    String primaryBlobHash,
    String targetLanguageCode,
  ) =>
      'subtitle.smart_trans.${primaryBlobHash.trim().toLowerCase()}.${targetLanguageCode.trim().toLowerCase()}';

  static String smartTransOwnerId(
    String mediaId,
    String primaryBlobHash,
    String targetLanguageCode,
  ) =>
      '$mediaId|smart_trans:${targetLanguageCode.trim().toLowerCase()}:${primaryBlobHash.trim().toLowerCase()}';

  @override
  Future<Result<EffectiveSubtitleSnapshot, EchoError>> loadEffectiveSnapshot(
    StudyLibraryId libraryId,
    String mediaId, {
    String cefrLevel = 'B1',
  }) =>
      _snapshotAdapter.loadEffectiveSnapshot(
        libraryId,
        mediaId,
        cefrLevel: cefrLevel,
      );

  @override
  Future<Result<void, EchoError>> saveCuePatch(
    StudyLibraryId libraryId, {
    required String bindingId,
    required int cueIndex,
    int? startMs,
    int? endMs,
    String? editedText,
    String? editedTrans,
  }) =>
      _snapshotAdapter.saveCuePatch(
        libraryId,
        bindingId: bindingId,
        cueIndex: cueIndex,
        startMs: startMs,
        endMs: endMs,
        editedText: editedText,
        editedTrans: editedTrans,
      );

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> loadAlignedTrack(
    String mediaId, {
    StudyLibraryId? libraryId,
  }) async {
    final effectiveLib = libraryId ?? this.libraryId;
    final snapRes = await loadEffectiveSnapshot(effectiveLib, mediaId);
    if (snapRes.isErr) {
      return Err<AlignedSubtitleTrack, EchoError>(snapRes.errorOrNull!);
    }
    return Ok<AlignedSubtitleTrack, EchoError>(
      snapRes.valueOrNull!.toAlignedTrack(),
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
      final now = _nowMs();
      final relPaths = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final touched = <String>{};
          if (slot == SubtitleSlot.primaryTarget && splitBilingual) {
            final split = SubtitleNormalizer.detectAndSplitBilingual(normalized);
            if (split.isBilingualDetected) {
              final pHash = _payloadHash(split.primaryCues);
              final sHash = _payloadHash(split.secondaryCues);
              await _writeCuePayloadTx(db, pHash, split.primaryCues, now);
              await _writeCuePayloadTx(db, sHash, split.secondaryCues, now);
              touched.addAll(
                await _replaceBindingTx(
                  db,
                  mediaId: mediaId,
                  slot: SubtitleSlot.primaryTarget,
                  originType: originType,
                  languageCode: languageCode,
                  fileBlobHash: pHash,
                  now: now,
                ),
              );
              await _recordSlotCandidateTx(
                db,
                mediaId: mediaId,
                slot: SubtitleSlot.primaryTarget,
                originType: originType,
                label: _cleanCandidateLabel(fileName, originType, languageCode),
                languageCode: languageCode,
                fileBlobHash: pHash,
                now: now,
              );
              touched.addAll(
                await _replaceBindingTx(
                  db,
                  mediaId: mediaId,
                  slot: SubtitleSlot.secondaryNative,
                  originType: originType,
                  languageCode: secondaryLanguageCode,
                  fileBlobHash: sHash,
                  now: now,
                ),
              );
              await _recordSlotCandidateTx(
                db,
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
              final fp = SubtitleNormalizer.computeContentFingerprint(
                split.primaryCues,
              );
              await (db.update(db.studyMediaItems)
                    ..where((t) => t.id.equals(mediaId)))
                  .write(
                StudyMediaItemsCompanion(
                  contentFingerprint: Value(fp),
                  updatedAt: Value(now),
                ),
              );
              await _rebuildFtsTx(db, mediaId);
              final reclaimed =
                  await AssetLedgerTx.reclaimZeroRefBlobs(db, touched);
              return reclaimed.relPathsToDelete;
            }
          }

          final blobHash = _payloadHash(normalized);
          await _writeCuePayloadTx(db, blobHash, normalized, now);
          touched.addAll(
            await _replaceBindingTx(
              db,
              mediaId: mediaId,
              slot: slot,
              originType: originType,
              languageCode: languageCode,
              fileBlobHash: blobHash,
              now: now,
            ),
          );
          await _recordSlotCandidateTx(
            db,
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
            await (db.update(db.studyMediaItems)
                  ..where((t) => t.id.equals(mediaId)))
                .write(
              StudyMediaItemsCompanion(
                contentFingerprint: Value(fp),
                updatedAt: Value(now),
              ),
            );
          }
          await _rebuildFtsTx(db, mediaId);
          final reclaimed = await AssetLedgerTx.reclaimZeroRefBlobs(db, touched);
          return reclaimed.relPathsToDelete;
        }),
      );

      await AssetLedgerTx.deleteUnreferencedFilesAsync(
        pool,
        libraryId,
        relPaths,
        persistFiles: persistFiles,
      );
      return await loadAlignedTrack(mediaId);
    } catch (e) {
      return Err<AlignedSubtitleTrack, EchoError>(
        mapStorageError(e, fallbackMessage: '绑定本地字幕失败'),
      );
    }
  }

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> updateTrackOffset({
    required String mediaId,
    required SubtitleSlot slot,
    required int offsetMs,
  }) async {
    try {
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final binding = await (db.select(db.studySubtitleBindings)
                ..where(
                  (t) =>
                      t.mediaId.equals(mediaId) & t.slot.equals(slot.dbValue),
                ))
              .getSingleOrNull();
          if (binding == null) {
            throw EchoError(
              code: EchoErrorCode.invalidInput,
              message: slot == SubtitleSlot.primaryTarget
                  ? '当前尚未绑定主字幕轨道'
                  : '当前尚未绑定副字幕轨道',
            );
          }
          final now = _nowMs();
          await (db.update(db.studySubtitleBindings)
                ..where((t) => t.id.equals(binding.id)))
              .write(
            StudySubtitleBindingsCompanion(
              offsetMs: Value(offsetMs),
              updatedAt: Value(now),
            ),
          );
          await _rebuildFtsTx(db, mediaId);
        }),
      );
      return await loadAlignedTrack(mediaId);
    } catch (e) {
      return Err<AlignedSubtitleTrack, EchoError>(
        mapStorageError(e, fallbackMessage: '更新字幕延迟失败'),
      );
    }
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
    const cancelledErr = EchoError(
      code: EchoErrorCode.cancelled,
      message: '自动对齐已取消',
    );
    if (cancelToken?.isCancelled ?? false) {
      return const Err(cancelledErr);
    }
    try {
      // Phase 1: Read current binding & cues without holding a write lock
      // during CPU-intensive FFT + ALASS DP alignment.
      final snapshot = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final binding = await (db.select(db.studySubtitleBindings)
                ..where(
                  (t) =>
                      t.mediaId.equals(mediaId) & t.slot.equals(slot.dbValue),
                ))
              .getSingleOrNull();
          if (binding == null) {
            throw EchoError(
              code: EchoErrorCode.invalidInput,
              message: slot == SubtitleSlot.primaryTarget
                  ? '当前尚未开启主轨字幕'
                  : '当前尚未开启副轨字幕',
            );
          }
          final cues = await _readCuePayloadTx(db, binding.fileBlobHash);
          return (
            bindingId: binding.id,
            fileBlobHash: binding.fileBlobHash,
            offsetMs: binding.offsetMs,
            timelineMapJson: binding.timelineMapJson,
            updatedAt: binding.updatedAt,
            cues: cues,
          );
        },
      );

      if (cancelToken?.isCancelled ?? false) {
        return const Err(cancelledErr);
      }

      // Phase 2: Offload FFT + ALASS DP alignment off the UI isolate so
      // playback controls and sheet animations stay responsive.
      final res = await _alignTimelineRunner(
        envelope: envelope,
        cues: snapshot.cues,
        maxShiftMs: maxShiftMs,
      );

      if (cancelToken?.isCancelled ?? false) {
        return const Err(cancelledErr);
      }
      if (!res.isReliable) {
        return const Err(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '音频特征不足以自动对齐，请手动微调',
          ),
        );
      }

      // Phase 3: Guarded writeback — re-verify cancellation and that neither
      // the binding nor its manual offset/timeline changed during Phase 2.
      final result = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          if (cancelToken?.isCancelled ?? false) {
            throw cancelledErr;
          }
          final currentBinding = await (db.select(db.studySubtitleBindings)
                ..where(
                  (t) =>
                      t.mediaId.equals(mediaId) & t.slot.equals(slot.dbValue),
                ))
              .getSingleOrNull();
          if (currentBinding == null ||
              currentBinding.id != snapshot.bindingId ||
              currentBinding.fileBlobHash != snapshot.fileBlobHash ||
              currentBinding.offsetMs != snapshot.offsetMs ||
              currentBinding.timelineMapJson != snapshot.timelineMapJson ||
              currentBinding.updatedAt != snapshot.updatedAt) {
            throw const EchoError(
              code: EchoErrorCode.cancelled,
              message: '字幕轨道或延迟已变更，已取消过期对齐结果写回',
            );
          }

          final now = _nowMs();
          final isSimpleShift = res.timelineMap.isSingleConstantShift;
          final persistedOffsetMs =
              isSimpleShift ? res.timelineMap.primaryOffsetMs : 0;
          final timelineJson =
              isSimpleShift ? null : jsonEncode(res.timelineMap.toJson());
          await (db.update(db.studySubtitleBindings)
                ..where((t) => t.id.equals(currentBinding.id)))
              .write(
            StudySubtitleBindingsCompanion(
              offsetMs: Value(persistedOffsetMs),
              timelineMapJson: Value(timelineJson),
              updatedAt: Value(now),
            ),
          );

          // FTS5 indexes (cue_index, language_code, cue_text, cue_trans) without
          // timestamps. Rebuilding FTS is only needed when a complementary track
          // is bound so dual-track cue->translation alignment can change.
          final otherSlot = slot == SubtitleSlot.primaryTarget
              ? SubtitleSlot.secondaryNative
              : SubtitleSlot.primaryTarget;
          final otherBinding = await (db.select(db.studySubtitleBindings)
                ..where(
                  (t) =>
                      t.mediaId.equals(mediaId) &
                      t.slot.equals(otherSlot.dbValue),
                ))
              .getSingleOrNull();
          if (otherBinding != null) {
            await _rebuildFtsTx(db, mediaId);
          }
          return (
            appliedOffsetMs: isSimpleShift
                ? res.timelineMap.primaryOffsetMs
                : res.globalOffsetMs,
            segmentCount: res.segmentCount,
            scale: res.scale,
            confidence: res.confidence,
          );
        }),
      );
      final updatedTrack = await loadAlignedTrack(mediaId);
      if (updatedTrack.isErr) {
        return Err(updatedTrack.errorOrNull!);
      }
      return Ok((
        track: updatedTrack.valueOrNull!,
        appliedOffsetMs: result.appliedOffsetMs,
        segmentCount: result.segmentCount,
        scale: result.scale,
        confidence: result.confidence,
        isReliable: true,
      ));
    } catch (e) {
      return Err(
        mapStorageError(e, fallbackMessage: '音频自动对齐失败'),
      );
    }
  }

  @override
  Future<Result<({AlignedSubtitleTrack track, int appliedOffsetMs}), EchoError>>
      autoAlignSecondaryTrack(String mediaId) async {
    try {
      final appliedOffset = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final bindings = await (db.select(db.studySubtitleBindings)
                ..where((t) => t.mediaId.equals(mediaId)))
              .get();
          StudySubtitleBindingRow? primary;
          StudySubtitleBindingRow? secondary;
          for (final b in bindings) {
            if (b.slot == SubtitleSlot.primaryTarget.dbValue) primary = b;
            if (b.slot == SubtitleSlot.secondaryNative.dbValue) secondary = b;
          }
          if (primary == null || secondary == null) {
            throw const EchoError(
              code: EchoErrorCode.invalidInput,
              message: '需要同时开启主轨和副轨后才能按文本对齐',
            );
          }

          final rawPrimaryCues =
              await _readCuePayloadTx(db, primary.fileBlobHash);
          final primaryMap = _parseTimelineMap(primary.timelineMapJson);
          final primaryCues = primaryMap != null
              ? primaryMap.apply(rawPrimaryCues)
              : rawPrimaryCues;
          final secondaryCues =
              await _readCuePayloadTx(db, secondary.fileBlobHash);
          final resolved = resolveSecondaryTrackAlignment(
            rawPrimaryCues: rawPrimaryCues,
            mappedPrimaryCues: primaryCues,
            primaryOffsetMs: primary.offsetMs,
            primaryMap: primaryMap,
            secondaryCues: secondaryCues,
          );
          final now = DateTime.now().toUtc().millisecondsSinceEpoch;
          await (db.update(db.studySubtitleBindings)
                ..where((t) => t.id.equals(secondary!.id)))
              .write(
            StudySubtitleBindingsCompanion(
              offsetMs: Value(resolved.offsetMs),
              timelineMapJson: Value(
                resolved.timelineMap == null
                    ? null
                    : jsonEncode(resolved.timelineMap!.toJson()),
              ),
              updatedAt: Value(now),
            ),
          );
          await _rebuildFtsTx(db, mediaId);
          return resolved.appliedOffsetMs;
        }),
      );
      final trackRes = await loadAlignedTrack(mediaId);
      if (trackRes.isErr) {
        return Err<({AlignedSubtitleTrack track, int appliedOffsetMs}),
            EchoError>(trackRes.errorOrNull!);
      }
      return Ok<({AlignedSubtitleTrack track, int appliedOffsetMs}), EchoError>(
        (
          track: trackRes.valueOrNull!,
          appliedOffsetMs: appliedOffset,
        ),
      );
    } catch (e) {
      return Err<({AlignedSubtitleTrack track, int appliedOffsetMs}),
          EchoError>(
        mapStorageError(e, fallbackMessage: '自动对齐副轨失败'),
      );
    }
  }

  @override
  Future<Result<List<SubtitleTrackCandidate>, EchoError>> listSlotCandidates({
    required String mediaId,
    required SubtitleSlot slot,
  }) async {
    try {
      final result = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final activeBinding = await (db.select(db.studySubtitleBindings)
                ..where(
                  (t) =>
                      t.mediaId.equals(mediaId) & t.slot.equals(slot.dbValue),
                ))
              .getSingleOrNull();
          final stored = await _readSlotCandidatesTx(db, mediaId, slot);
          final candidates = List<SubtitleTrackCandidate>.of(stored);
          final activeHash = AssetLedgerTx.normalizeSha(
            activeBinding?.fileBlobHash,
          );
          if (activeBinding != null &&
              activeHash != null &&
              !candidates.any((c) => c.fileBlobHash == activeHash)) {
            final origin = SubtitleOriginType.values.firstWhere(
              (o) => o.dbValue == activeBinding.originType,
              orElse: () => SubtitleOriginType.localFile,
            );
            final synthetic = SubtitleTrackCandidate(
              id: activeBinding.id,
              slot: slot,
              originType: origin,
              label: _cleanCandidateLabel(
                null,
                origin,
                activeBinding.languageCode,
              ),
              languageCode: activeBinding.languageCode,
              fileBlobHash: activeHash,
              addedAtMs: activeBinding.updatedAt,
            );
            candidates.insert(0, synthetic);
            await db.transaction(() async {
              await _writeSlotCandidatesTx(
                db,
                mediaId,
                slot,
                candidates,
                activeBinding.updatedAt,
              );
              await AssetLedgerTx.attachRef(
                db,
                blobSha256: activeHash,
                ownerKind: AssetOwnerKind.subtitleCandidate,
                ownerId: candidateOwnerId(mediaId, synthetic.id),
              );
            });
          }

          return candidates
              .map(
                (c) => c.copyWith(
                  isActive: activeHash != null && c.fileBlobHash == activeHash,
                ),
              )
              .toList(growable: false);
        },
      );
      return Ok<List<SubtitleTrackCandidate>, EchoError>(result);
    } catch (e) {
      return Err<List<SubtitleTrackCandidate>, EchoError>(
        mapStorageError(e, fallbackMessage: '读取字幕候选列表失败'),
      );
    }
  }

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> activateSlotCandidate({
    required String mediaId,
    required SubtitleSlot slot,
    required String candidateId,
  }) async {
    try {
      final relPaths = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final stored = await _readSlotCandidatesTx(db, mediaId, slot);
          SubtitleTrackCandidate? target;
          for (final c in stored) {
            if (c.id == candidateId) {
              target = c;
              break;
            }
          }
          if (target == null) {
            throw const EchoError(
              code: EchoErrorCode.notFound,
              message: '找不到对应的字幕候选',
            );
          }
          final cues = await _readCuePayloadTx(db, target.fileBlobHash);
          if (cues.isEmpty) {
            throw const EchoError(
              code: EchoErrorCode.storageError,
              message: '该字幕内容已失效',
            );
          }
          final now = DateTime.now().toUtc().millisecondsSinceEpoch;
          final touched = await _replaceBindingTx(
            db,
            mediaId: mediaId,
            slot: slot,
            originType: target.originType,
            languageCode: target.languageCode,
            fileBlobHash: target.fileBlobHash,
            now: now,
          );
          if (slot == SubtitleSlot.primaryTarget) {
            final fp = SubtitleNormalizer.computeContentFingerprint(cues);
            await (db.update(db.studyMediaItems)
                  ..where((t) => t.id.equals(mediaId)))
                .write(
              StudyMediaItemsCompanion(
                contentFingerprint: Value(fp),
                updatedAt: Value(now),
              ),
            );
          }
          await _rebuildFtsTx(db, mediaId);
          final reclaimed = await AssetLedgerTx.reclaimZeroRefBlobs(db, touched);
          return reclaimed.relPathsToDelete;
        }),
      );
      await AssetLedgerTx.deleteUnreferencedFilesAsync(
        pool,
        libraryId,
        relPaths,
        persistFiles: persistFiles,
      );
      return await loadAlignedTrack(mediaId);
    } catch (e) {
      return Err<AlignedSubtitleTrack, EchoError>(
        mapStorageError(e, fallbackMessage: '切换字幕轨道失败'),
      );
    }
  }

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> deactivateSlot({
    required String mediaId,
    required SubtitleSlot slot,
  }) async {
    try {
      final relPaths = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final existing = await (db.select(db.studySubtitleBindings)
                ..where(
                  (t) =>
                      t.mediaId.equals(mediaId) & t.slot.equals(slot.dbValue),
                ))
              .getSingleOrNull();
          final touched = <String>{};
          if (existing != null) {
            final released = await AssetLedgerTx.releaseOwnerRefs(
              db,
              ownerKind: AssetOwnerKind.subtitleBinding,
              ownerId: existing.id,
            );
            touched.addAll(released.touchedHashes);
            await (db.delete(db.studySubtitleBindings)
                  ..where((t) => t.id.equals(existing.id)))
                .go();
          }
          await _rebuildFtsTx(db, mediaId);
          final reclaimed = await AssetLedgerTx.reclaimZeroRefBlobs(db, touched);
          return reclaimed.relPathsToDelete;
        }),
      );
      await AssetLedgerTx.deleteUnreferencedFilesAsync(
        pool,
        libraryId,
        relPaths,
        persistFiles: persistFiles,
      );
      return await loadAlignedTrack(mediaId);
    } catch (e) {
      return Err<AlignedSubtitleTrack, EchoError>(
        mapStorageError(e, fallbackMessage: '关闭字幕轨道失败'),
      );
    }
  }

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> removeSlotCandidate({
    required String mediaId,
    required SubtitleSlot slot,
    required String candidateId,
  }) async {
    try {
      final relPaths = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final stored = await _readSlotCandidatesTx(db, mediaId, slot);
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
          await _writeSlotCandidatesTx(db, mediaId, slot, remaining, now);
          final touched = <String>{};
          if (removed != null) {
            final releasedCand = await AssetLedgerTx.releaseOwnerRefs(
              db,
              ownerKind: AssetOwnerKind.subtitleCandidate,
              ownerId: candidateOwnerId(mediaId, removed.id),
            );
            touched.addAll(releasedCand.touchedHashes);
            final removedHash = AssetLedgerTx.normalizeSha(removed.fileBlobHash);
            if (slot == SubtitleSlot.primaryTarget && removedHash != null) {
              final escapedMediaId = mediaId
                  .replaceAll(r'\', r'\\')
                  .replaceAll('%', r'\%')
                  .replaceAll('_', r'\_');
              final smartTransRefs = await db.customSelect(
                "SELECT blob_sha256, owner_id FROM asset_blob_refs "
                "WHERE owner_kind = ? AND owner_id LIKE ? ESCAPE '\\';",
                variables: <Variable<Object>>[
                  Variable.withString(AssetOwnerKind.subtitleCandidate.dbValue),
                  Variable.withString(
                    '$escapedMediaId|smart_trans:%:$removedHash',
                  ),
                ],
              ).get();
              for (final row in smartTransRefs) {
                final sha = row.read<String>('blob_sha256');
                final ownerId = row.read<String>('owner_id');
                await AssetLedgerTx.releaseSpecificRef(
                  db,
                  blobSha256: sha,
                  ownerKind: AssetOwnerKind.subtitleCandidate,
                  ownerId: ownerId,
                );
                touched.add(sha);
              }
            }
            final active = await (db.select(db.studySubtitleBindings)
                  ..where(
                    (t) =>
                        t.mediaId.equals(mediaId) & t.slot.equals(slot.dbValue),
                  ))
                .getSingleOrNull();
            if (active != null &&
                AssetLedgerTx.normalizeSha(active.fileBlobHash) ==
                    removedHash) {
              final releasedBind = await AssetLedgerTx.releaseOwnerRefs(
                db,
                ownerKind: AssetOwnerKind.subtitleBinding,
                ownerId: active.id,
              );
              touched.addAll(releasedBind.touchedHashes);
              await (db.delete(db.studySubtitleBindings)
                    ..where((t) => t.id.equals(active.id)))
                  .go();
              await _rebuildFtsTx(db, mediaId);
            }
          }
          final reclaimed = await AssetLedgerTx.reclaimZeroRefBlobs(db, touched);
          return reclaimed.relPathsToDelete;
        }),
      );
      await AssetLedgerTx.deleteUnreferencedFilesAsync(
        pool,
        libraryId,
        relPaths,
        persistFiles: persistFiles,
      );
      return await loadAlignedTrack(mediaId);
    } catch (e) {
      return Err<AlignedSubtitleTrack, EchoError>(
        mapStorageError(e, fallbackMessage: '移除字幕候选失败'),
      );
    }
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
    try {
      final info = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final primary = await (db.select(db.studySubtitleBindings)
                ..where(
                  (t) =>
                      t.mediaId.equals(mediaId) &
                      t.slot.equals(SubtitleSlot.primaryTarget.dbValue),
                ))
              .getSingleOrNull();
          if (primary == null) {
            return (
              bindingId: null,
              languageCode: null,
              fileBlobHash: null,
              cues: const <ParsedSubtitleCue>[],
            );
          }
          final cues = await _readCuePayloadTx(db, primary.fileBlobHash);
          return (
            bindingId: primary.id,
            languageCode: primary.languageCode,
            fileBlobHash: primary.fileBlobHash,
            cues: cues,
          );
        },
      );
      return Ok(info);
    } catch (e) {
      return Err(
        mapStorageError(e, fallbackMessage: '读取主字幕绑定信息失败'),
      );
    }
  }

  @override
  Future<Result<List<ParsedSubtitleCue>?, EchoError>>
      loadCachedSmartTranslation({
    required String primaryBlobHash,
    required String targetLanguageCode,
  }) async {
    try {
      final cues = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final row = await (db.select(db.studyLibrarySettings)
                ..where(
                  (t) => t.key.equals(
                    smartTransPointerKey(primaryBlobHash, targetLanguageCode),
                  ),
                ))
              .getSingleOrNull();
          final hash = AssetLedgerTx.normalizeSha(row?.valueJson);
          if (hash == null) return null;
          final loaded = await _readCuePayloadTx(db, hash);
          return loaded.isEmpty ? null : loaded;
        },
      );
      return Ok<List<ParsedSubtitleCue>?, EchoError>(cues);
    } catch (e) {
      return Err<List<ParsedSubtitleCue>?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取智能翻译缓存失败'),
      );
    }
  }

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> bindSmartTranslationTrack({
    required String mediaId,
    required String primaryBlobHash,
    required String targetLanguageCode,
    required List<ParsedSubtitleCue> translatedCues,
  }) async {
    try {
      final normalizedLang = targetLanguageCode.trim().toLowerCase();
      final relPaths = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final now = DateTime.now().toUtc().millisecondsSinceEpoch;
          final normalized = SubtitleNormalizer.normalize(translatedCues);
          final blobHash = _payloadHash(normalized);
          await _writeCuePayloadTx(db, blobHash, normalized, now);
          await db.into(db.studyLibrarySettings).insertOnConflictUpdate(
                StudyLibrarySettingsCompanion.insert(
                  key: smartTransPointerKey(primaryBlobHash, normalizedLang),
                  valueJson: blobHash,
                  updatedAt: now,
                ),
              );
          final cacheOwnerId =
              smartTransOwnerId(mediaId, primaryBlobHash, normalizedLang);
          final touched = await _replaceBindingTx(
            db,
            mediaId: mediaId,
            slot: SubtitleSlot.secondaryNative,
            originType: SubtitleOriginType.aiTranslate,
            languageCode: normalizedLang,
            fileBlobHash: blobHash,
            now: now,
          );
          final prevCacheRefs = await AssetLedgerTx.releaseOwnerRefs(
            db,
            ownerKind: AssetOwnerKind.subtitleCandidate,
            ownerId: cacheOwnerId,
          );
          touched.addAll(prevCacheRefs.touchedHashes);
          await AssetLedgerTx.attachRef(
            db,
            blobSha256: blobHash,
            ownerKind: AssetOwnerKind.subtitleCandidate,
            ownerId: cacheOwnerId,
          );
          await _recordSlotCandidateTx(
            db,
            mediaId: mediaId,
            slot: SubtitleSlot.secondaryNative,
            originType: SubtitleOriginType.aiTranslate,
            label: _cleanCandidateLabel(
              '智能翻译',
              SubtitleOriginType.aiTranslate,
              normalizedLang,
            ),
            languageCode: normalizedLang,
            fileBlobHash: blobHash,
            now: now,
          );
          await _rebuildFtsTx(db, mediaId);
          final reclaimed = await AssetLedgerTx.reclaimZeroRefBlobs(db, touched);
          return reclaimed.relPathsToDelete;
        }),
      );
      await AssetLedgerTx.deleteUnreferencedFilesAsync(
        pool,
        libraryId,
        relPaths,
        persistFiles: persistFiles,
      );
      return await loadAlignedTrack(mediaId);
    } catch (e) {
      return Err<AlignedSubtitleTrack, EchoError>(
        mapStorageError(e, fallbackMessage: '持久化智能翻译字幕失败'),
      );
    }
  }

  Future<Set<String>> _replaceBindingTx(
    StudyLibraryDatabase db, {
    required String mediaId,
    required SubtitleSlot slot,
    required SubtitleOriginType originType,
    required String languageCode,
    required String fileBlobHash,
    required int now,
  }) async {
    final normalizedHash = AssetLedgerTx.normalizeSha(fileBlobHash)!;
    final prev = await (db.select(db.studySubtitleBindings)
          ..where(
            (t) => t.mediaId.equals(mediaId) & t.slot.equals(slot.dbValue),
          ))
        .getSingleOrNull();
    final newBindingId = UuidV7.generate();
    final touched = <String>{};

    // Delete previous binding first so the (media_id, slot) UNIQUE index allows
    // inserting the new binding ID, cascading stale cue patches cleanly.
    if (prev != null) {
      final released = await AssetLedgerTx.releaseOwnerRefs(
        db,
        ownerKind: AssetOwnerKind.subtitleBinding,
        ownerId: prev.id,
      );
      touched.addAll(released.touchedHashes);
      await (db.delete(db.studySubtitleBindings)
            ..where((t) => t.id.equals(prev.id)))
          .go();
    }

    await db.into(db.studySubtitleBindings).insert(
          StudySubtitleBindingsCompanion.insert(
            id: newBindingId,
            mediaId: mediaId,
            slot: slot.dbValue,
            originType: originType.dbValue,
            languageCode: languageCode,
            fileBlobHash: Value(normalizedHash),
            offsetMs: const Value(0),
            timelineMapJson: const Value(null),
            updatedAt: now,
          ),
        );
    await AssetLedgerTx.attachRef(
      db,
      blobSha256: normalizedHash,
      ownerKind: AssetOwnerKind.subtitleBinding,
      ownerId: newBindingId,
    );
    return touched;
  }

  Future<void> _writeCuePayloadTx(
    StudyLibraryDatabase db,
    String hash,
    List<ParsedSubtitleCue> cues,
    int now,
  ) async {
    final normalizedHash = AssetLedgerTx.normalizeSha(hash)!;
    final json = jsonEncode(<String, dynamic>{
      'cues': cues.map((c) => c.toJson()).toList(growable: false),
    });
    final byteSize = utf8.encode(json).length;
    await db.into(db.studySubtitlePayloads).insertOnConflictUpdate(
          StudySubtitlePayloadsCompanion.insert(
            sha256: normalizedHash,
            format: const Value('json'),
            payloadJson: json,
            byteSize: byteSize,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await db.into(db.studyAssetBlobs).insert(
          StudyAssetBlobsCompanion.insert(
            sha256: normalizedHash,
            mimeType: 'application/json',
            byteSize: byteSize,
            localRelPath: '',
            createdAt: now,
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  Future<List<ParsedSubtitleCue>> _readCuePayloadTx(
    StudyLibraryDatabase db,
    String? rawHash,
  ) async {
    final hash = AssetLedgerTx.normalizeSha(rawHash);
    if (hash == null) return const <ParsedSubtitleCue>[];
    final row = await (db.select(db.studySubtitlePayloads)
          ..where((t) => t.sha256.equals(hash)))
        .getSingleOrNull();
    if (row == null || row.payloadJson.trim().isEmpty) {
      return const <ParsedSubtitleCue>[];
    }
    final decoded = jsonDecode(row.payloadJson);
    final List<dynamic> list;
    if (decoded is Map<String, dynamic>) {
      list = decoded['cues'] as List<dynamic>? ?? const <dynamic>[];
    } else if (decoded is List<dynamic>) {
      list = decoded;
    } else {
      return const <ParsedSubtitleCue>[];
    }
    return list
        .whereType<Map<String, dynamic>>()
        .map(ParsedSubtitleCue.fromJson)
        .toList(growable: false);
  }

  SubtitleTimelineMap? _parseTimelineMap(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final map = SubtitleTimelineMap.fromJson(decoded);
      return map.segments.isEmpty ? null : map;
    } catch (_) {
      return null;
    }
  }

  Future<List<SubtitleTrackCandidate>> _readSlotCandidatesTx(
    StudyLibraryDatabase db,
    String mediaId,
    SubtitleSlot slot,
  ) async {
    final row = await (db.select(db.studyLibrarySettings)
          ..where((t) => t.key.equals(slotCandidatesKey(mediaId, slot))))
        .getSingleOrNull();
    final raw = row?.valueJson;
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

  Future<void> _writeSlotCandidatesTx(
    StudyLibraryDatabase db,
    String mediaId,
    SubtitleSlot slot,
    List<SubtitleTrackCandidate> candidates,
    int now,
  ) async {
    await db.into(db.studyLibrarySettings).insertOnConflictUpdate(
          StudyLibrarySettingsCompanion.insert(
            key: slotCandidatesKey(mediaId, slot),
            valueJson: jsonEncode(
              candidates.map((c) => c.toJson()).toList(growable: false),
            ),
            updatedAt: now,
          ),
        );
  }

  Future<void> _recordSlotCandidateTx(
    StudyLibraryDatabase db, {
    required String mediaId,
    required SubtitleSlot slot,
    required SubtitleOriginType originType,
    required String label,
    required String languageCode,
    required String fileBlobHash,
    required int now,
  }) async {
    final normalizedHash = AssetLedgerTx.normalizeSha(fileBlobHash)!;
    final current = List<SubtitleTrackCandidate>.of(
      await _readSlotCandidatesTx(db, mediaId, slot),
    );
    final existingIdx = current.indexWhere(
      (c) => AssetLedgerTx.normalizeSha(c.fileBlobHash) == normalizedHash,
    );
    final String candId;
    if (existingIdx >= 0) {
      final existing = current.removeAt(existingIdx);
      candId = existing.id;
      current.insert(
        0,
        existing.copyWith(label: label, languageCode: languageCode),
      );
    } else {
      candId = UuidV7.generate();
      current.insert(
        0,
        SubtitleTrackCandidate(
          id: candId,
          slot: slot,
          originType: originType,
          label: label,
          languageCode: languageCode,
          fileBlobHash: normalizedHash,
          addedAtMs: now,
        ),
      );
    }
    await _writeSlotCandidatesTx(db, mediaId, slot, current, now);
    await AssetLedgerTx.attachRef(
      db,
      blobSha256: normalizedHash,
      ownerKind: AssetOwnerKind.subtitleCandidate,
      ownerId: candidateOwnerId(mediaId, candId),
    );
  }

  Future<void> _rebuildFtsTx(
    StudyLibraryDatabase db,
    String mediaId,
  ) async {
    final snapshot = await SqliteSubtitleSnapshotAdapter.loadSnapshotInTx(
      db,
      libraryId,
      mediaId,
    );
    final rawLang = snapshot.isSecondaryOnly
        ? snapshot.secondaryLanguageCode?.trim() ?? ''
        : snapshot.primaryLanguageCode?.trim() ?? '';
    final languageCode = rawLang.isEmpty ? 'und' : rawLang;
    await db.batch((batch) {
      batch.customStatement(
        'DELETE FROM subtitle_fts WHERE media_id = ?;',
        <Object?>[mediaId],
      );
      for (final cue in snapshot.alignedCues) {
        batch.customStatement(
          'INSERT INTO subtitle_fts(media_id, cue_index, language_code, cue_text, cue_trans) '
          'VALUES (?, ?, ?, ?, ?);',
          <Object?>[
            mediaId,
            cue.index,
            languageCode,
            cue.text,
            cue.translation,
          ],
        );
      }
    });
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

  static Future<AudioTimelineAlignResult> _alignTimelineInBackground({
    required AudioSpeechEnvelope envelope,
    required List<ParsedSubtitleCue> cues,
    required int maxShiftMs,
  }) {
    return Isolate.run<AudioTimelineAlignResult>(
      () => AudioSubtitleAligner.alignTimeline(
        envelope: envelope,
        cues: cues,
        maxShiftMs: maxShiftMs,
      ),
    );
  }

  static String _payloadHash(List<ParsedSubtitleCue> cues) {
    final raw = jsonEncode(cues.map((c) => c.toJson()).toList(growable: false));
    return sha256.convert(utf8.encode(raw)).toString();
  }
}
