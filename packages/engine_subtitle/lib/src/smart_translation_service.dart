import 'dart:async';

import 'package:core_foundation/core_foundation.dart';

import 'subtitle_gateway_client.dart';
import 'subtitle_models.dart';
import 'subtitle_provider_contracts.dart';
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

/// Chunks primary subtitle cues into batches, streams [TaskProgress],
/// honors [CancelToken], and serves permanent local cache hits with 0 network calls.
final class SmartTranslationService {
  SmartTranslationService({
    required this.repository,
    this.gateway,
    this.translationProvider,
    this.batchSize = 30,
  }) : assert(
          gateway != null || translationProvider != null,
          'Either gateway or translationProvider must be provided',
        );

  final SubtitleRepository repository;
  final SubtitleGatewayClient? gateway;
  final SubtitleTranslationProvider? translationProvider;
  final int batchSize;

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
    final cachedCues = await repository.loadCachedSmartTranslation(
      primaryBlobHash: primaryHash,
      targetLanguageCode: targetLang,
    );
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

    // 3. Batch translate missing cues via gateway.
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
        networkBatches++;
        final batchRes = translationProvider != null
            ? await translationProvider!.translateBatch(
                sourceLang: sourceLang,
                targetLang: targetLang,
                items: nonEmptyItems,
                cancelToken: cancelToken,
              )
            : await gateway!.translateBatch(
                sourceLang: sourceLang,
                targetLang: targetLang,
                items: nonEmptyItems,
                cancelToken: cancelToken,
              );
        if (batchRes.isErr) {
          return Err<SmartTranslationOutcome, EchoError>(batchRes.errorOrNull!);
        }
        for (final item in batchRes.valueOrNull!.translations) {
          translatedByIndex[item.index] = item.text;
        }
      }

      onProgress?.call(
        TaskProgress(
          completed: end,
          total: total,
          message: '正在分段智能翻译 ($end/$total)...',
        ),
      );
    }

    final translatedCues = primaryCues
        .map(
          (c) => ParsedSubtitleCue(
            index: c.index,
            startMs: c.startMs,
            endMs: c.endMs,
            text: translatedByIndex[c.index] ?? c.text,
          ),
        )
        .toList(growable: false);

    final bindRes = await repository.bindSmartTranslationTrack(
      mediaId: mediaId,
      primaryBlobHash: primaryHash,
      targetLanguageCode: targetLang,
      translatedCues: translatedCues,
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
