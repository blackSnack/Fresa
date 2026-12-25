import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'subtitle_provider_contracts.dart';
import 'subtitle_provider_models.dart';
import 'subtitle_repository.dart';

/// Output returned after running secondary-track `智能翻译`.
final class SmartTranslationOutcome {
  const SmartTranslationOutcome({
    required this.track,
    required this.fromLocalCache,
    required this.networkBatchCount,
  });

  final AlignedSubtitleTrack track;
  final bool fromLocalCache;
  final int networkBatchCount;
}

/// Chunks primary subtitle cues into batches, strictly calls the explicitly
/// selected [translationProvider], retries a single batch **at most once** on
/// the **same provider** when cues are missing or JSON is malformed, streams
/// [TaskProgress], honors [CancelToken], and serves permanent local cache hits
/// with zero network calls.
///
/// Never backfills missing cues with source text and never persists partial
/// secondary tracks or cache entries on failure.
final class SmartTranslationService {
  SmartTranslationService({
    required this.repository,
    required this.translationProvider,
    this.batchSize = 30,
    int maxBatchRetries = 1,
  }) : maxBatchRetries = maxBatchRetries.clamp(0, 1);

  final SubtitleRepository repository;
  final SubtitleTranslationProvider translationProvider;
  final int batchSize;

  /// Hard-capped at 1 automatic retry on the same provider per batch (Q12-2).
  final int maxBatchRetries;

  /// Generates or restores a cached `ai_translate` secondary track for [mediaId].
  Future<Result<SmartTranslationOutcome, EchoError>> translateMediaSecondaryTrack({
    required String mediaId,
    String targetLanguageCode = 'zh',
    CancelToken? cancelToken,
    void Function(TaskProgress progress)? onProgress,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<SmartTranslationOutcome, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '智能翻译已取消'),
      );
    }

    final targetLang = targetLanguageCode.trim().toLowerCase();
    final primaryInfoRes = await repository.loadPrimaryBindingInfo(mediaId);
    if (primaryInfoRes.isErr) {
      return Err<SmartTranslationOutcome, EchoError>(primaryInfoRes.errorOrNull!);
    }

    final primary = primaryInfoRes.valueOrNull!;
    final primaryHash = primary.fileBlobHash;
    final primaryCues = primary.cues;
    if (primary.bindingId == null ||
        primaryHash == null ||
        primaryHash.isEmpty ||
        primaryCues.isEmpty) {
      return const Err<SmartTranslationOutcome, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '请先绑定学习语主字幕后再执行智能翻译',
        ),
      );
    }

    // 1. Check active bound secondary track if already matching this translation target.
    final currentTrackRes = await repository.loadAlignedTrack(mediaId);
    if (currentTrackRes.isOk) {
      final existing = currentTrackRes.valueOrNull!;
      if (existing.secondaryOriginType == SubtitleOriginType.aiTranslate.dbValue &&
          (existing.secondaryLanguageCode?.toLowerCase() ?? '') == targetLang &&
          existing.cues.any((c) => c.translation.trim().isNotEmpty)) {
        onProgress?.call(
          TaskProgress(
            completed: primaryCues.length,
            total: primaryCues.length,
            message: '已命中本地智能翻译缓存',
            isDone: true,
          ),
        );
        return Ok<SmartTranslationOutcome, EchoError>(
          SmartTranslationOutcome(
            track: existing,
            fromLocalCache: true,
            networkBatchCount: 0,
          ),
        );
      }
    }

    // 2. Check permanent local cache keyed by `(primaryBlobHash, targetLang)`.
    final cachedRes = await repository.loadCachedSmartTranslation(
      primaryBlobHash: primaryHash,
      targetLanguageCode: targetLang,
    );
    if (cachedRes.isErr) {
      return Err<SmartTranslationOutcome, EchoError>(cachedRes.errorOrNull!);
    }
    final cachedCues = cachedRes.valueOrNull;
    if (cachedCues != null && cachedCues.isNotEmpty) {
      final rebindRes = await repository.bindSmartTranslationTrack(
        mediaId: mediaId,
        primaryBlobHash: primaryHash,
        targetLanguageCode: targetLang,
        translatedCues: cachedCues,
      );
      if (rebindRes.isErr) {
        return Err<SmartTranslationOutcome, EchoError>(rebindRes.errorOrNull!);
      }
      onProgress?.call(
        TaskProgress(
          completed: primaryCues.length,
          total: primaryCues.length,
          message: '已命中本地智能翻译缓存',
          isDone: true,
        ),
      );
      return Ok<SmartTranslationOutcome, EchoError>(
        SmartTranslationOutcome(
          track: rebindRes.valueOrNull!,
          fromLocalCache: true,
          networkBatchCount: 0,
        ),
      );
    }

    // 3. Batch translate strictly via the explicitly selected provider.
    final safeBatchSize = batchSize <= 0 ? 30 : batchSize;
    final total = primaryCues.length;
    final sourceLang = (primary.languageCode ?? 'en').trim().toLowerCase();
    final translatedByIndex = <int, String>{};
    var networkBatches = 0;

    onProgress?.call(
      TaskProgress(
        completed: 0,
        total: total,
        message: '正在分段智能翻译 (0/$total)...',
      ),
    );

    for (var start = 0; start < total; start += safeBatchSize) {
      if (cancelToken?.isCancelled ?? false) {
        return const Err<SmartTranslationOutcome, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '智能翻译已取消'),
        );
      }

      final end = (start + safeBatchSize) > total ? total : (start + safeBatchSize);
      final slice = primaryCues.sublist(start, end);
      final nonEmptyItems = slice
          .where((c) => c.text.trim().isNotEmpty)
          .map(
            (c) => GatewayTranslationCue(
              index: c.index,
              text: c.text.trim(),
            ),
          )
          .toList(growable: false);

      if (nonEmptyItems.isNotEmpty) {
        Result<Map<int, String>, EchoError>? batchResult;
        for (var attempt = 0; attempt <= maxBatchRetries; attempt++) {
          if (cancelToken?.isCancelled ?? false) {
            return const Err<SmartTranslationOutcome, EchoError>(
              EchoError(code: EchoErrorCode.cancelled, message: '智能翻译已取消'),
            );
          }
          networkBatches++;
          final rawRes = await translationProvider.translateBatch(
            sourceLang: sourceLang,
            targetLang: targetLang,
            items: nonEmptyItems,
            cancelToken: cancelToken,
          );
          final validated = _validateBatchResponse(nonEmptyItems, rawRes);
          if (validated.isOk) {
            batchResult = validated;
            break;
          }
          batchResult = validated;
          final err = validated.errorOrNull!;
          // Only retry missing-cue or malformed-JSON failures, never cancel/auth/SSRF/network.
          final canRetry =
              attempt < maxBatchRetries && err.code == EchoErrorCode.invalidInput;
          if (!canRetry) {
            break;
          }
        }

        if (batchResult == null || batchResult.isErr) {
          return Err<SmartTranslationOutcome, EchoError>(
            batchResult?.errorOrNull ??
                const EchoError(
                  code: EchoErrorCode.unknown,
                  message: '智能翻译失败，已中止且未写入副轨或缓存',
                ),
          );
        }
        translatedByIndex.addAll(batchResult.valueOrNull!);
      }

      onProgress?.call(
        TaskProgress(
          completed: end,
          total: total,
          message: '正在分段智能翻译 ($end/$total)...',
        ),
      );
    }

    // Strict zero-backfill verification before persisting secondary track or cache.
    final translatedCues = <ParsedSubtitleCue>[];
    for (final c in primaryCues) {
      if (c.text.trim().isEmpty) {
        translatedCues.add(
          ParsedSubtitleCue(
            index: c.index,
            startMs: c.startMs,
            endMs: c.endMs,
            text: '',
          ),
        );
        continue;
      }
      final translated = translatedByIndex[c.index]?.trim() ?? '';
      if (translated.isEmpty) {
        return Err<SmartTranslationOutcome, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '翻译结果缺少第 ${c.index + 1} 句译文，已中止且未写入副轨或缓存',
          ),
        );
      }
      translatedCues.add(
        ParsedSubtitleCue(
          index: c.index,
          startMs: c.startMs,
          endMs: c.endMs,
          text: translated,
        ),
      );
    }

    final bindRes = await repository.bindSmartTranslationTrack(
      mediaId: mediaId,
      primaryBlobHash: primaryHash,
      targetLanguageCode: targetLang,
      translatedCues: List<ParsedSubtitleCue>.unmodifiable(translatedCues),
    );
    if (bindRes.isErr) {
      return Err<SmartTranslationOutcome, EchoError>(bindRes.errorOrNull!);
    }

    onProgress?.call(
      TaskProgress(
        completed: total,
        total: total,
        message: '智能翻译已完成并缓存本地',
        isDone: true,
      ),
    );

    return Ok<SmartTranslationOutcome, EchoError>(
      SmartTranslationOutcome(
        track: bindRes.valueOrNull!,
        fromLocalCache: false,
        networkBatchCount: networkBatches,
      ),
    );
  }

  static Result<Map<int, String>, EchoError> _validateBatchResponse(
    List<GatewayTranslationCue> expectedItems,
    Result<GatewayTranslationResponse, EchoError> rawRes,
  ) {
    if (rawRes.isErr) {
      return Err<Map<int, String>, EchoError>(rawRes.errorOrNull!);
    }
    final byIndex = <int, String>{};
    for (final row in rawRes.valueOrNull!.translations) {
      final text = row.text.trim();
      if (text.isNotEmpty) {
        byIndex[row.index] = text;
      }
    }
    final missing = <int>[];
    for (final cue in expectedItems) {
      final translated = byIndex[cue.index];
      if (translated == null || translated.trim().isEmpty) {
        missing.add(cue.index);
      }
    }
    if (missing.isNotEmpty) {
      return Err<Map<int, String>, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              '翻译供应商漏句（缺少 ${missing.length} 句：${missing.take(5).map((i) => i + 1).join('、')}），已中止且未回填原文',
        ),
      );
    }
    return Ok<Map<int, String>, EchoError>(byIndex);
  }

  /// Exposes a [Stream<TaskProgress>] while executing [translateMediaSecondaryTrack].
  Stream<TaskProgress> watchTranslationProgress({
    required String mediaId,
    String targetLanguageCode = 'zh',
    CancelToken? cancelToken,
  }) {
    final controller = StreamController<TaskProgress>();
    unawaited(() async {
      await translateMediaSecondaryTrack(
        mediaId: mediaId,
        targetLanguageCode: targetLanguageCode,
        cancelToken: cancelToken,
        onProgress: (p) {
          if (!controller.isClosed) controller.add(p);
        },
      );
      await controller.close();
    }());
    return controller.stream;
  }
}
