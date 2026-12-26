import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';

/// Sendable configuration for spawning the opt-in internal candidate Layer 0 +
/// Tier-1 semantic pack worker inside a background Dart [Isolate] (#172).
///
/// Used ONLY when `enableCandidateSemanticPack: true` is explicitly passed at
/// the composition root (never enabled by default before #232 / #173 sign-off).
final class CandidateSemanticPackWorkerConfig {
  const CandidateSemanticPackWorkerConfig({
    required this.packsRootPath,
    this.maxExpandedBytes = kSemanticPackTier1MaxExpandedBytes,
  });

  final String packsRootPath;
  final int maxExpandedBytes;
}

final EnglishLemmatizer _isolatePureEnglishLemmatizer = EnglishLemmatizer();

String _isolatePureLemmatizer(String surface, {String? pos}) =>
    _isolatePureEnglishLemmatizer.lemmatize(surface);

Future<Result<int, EchoError>> _readOnlyWorkerClearCacheNoop(
  StudyLibraryId _,
) async =>
    const Ok<int, EchoError>(0);

/// Top-level Isolate factory constructing a read-only, fail-closed
/// [BlindGlossPipeline] backed exclusively by the verified on-disk semantic
/// resource pack (zero reference to `DictionaryPort` or `en_core_dict.sqlite`).
ContextGlossPort buildCandidateSemanticPackWorker(
  CandidateSemanticPackWorkerConfig config,
) {
  final packManager = SemanticResourcePackManager(
    packsRootDir: Directory(config.packsRootPath),
    maxExpandedBytes: config.maxExpandedBytes,
    onClearCueGlossCache: _readOnlyWorkerClearCacheNoop,
  );
  return ScopedSemanticPackContextGlossPort(
    packManager: packManager,
    delegate: BlindGlossPipeline(
      packPort: packManager,
      difficultyPort: SemanticPackLayer0DifficultyAdapter(
        packManager: packManager,
      ),
      senseResolver: SemanticPackTier1SenseResolverAdapter(
        packManager: packManager,
      ),
      lemmatizer: _isolatePureLemmatizer,
    ),
  );
}
