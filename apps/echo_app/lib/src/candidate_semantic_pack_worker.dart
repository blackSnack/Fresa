import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';

import 'adapters/base_en_lexicon_port_adapter.dart';
import 'adapters/dictionary_basic_gloss_adapter.dart';
import 'adapters/unavailable_blind_gloss_adapters.dart';

/// Sendable configuration for spawning the opt-in internal candidate Layer 0 +
/// Tier-1 semantic pack worker inside a background Dart [Isolate] (#172).
final class CandidateSemanticPackWorkerConfig {
  const CandidateSemanticPackWorkerConfig({
    required this.packsRootPath,
    this.maxExpandedBytes = kSemanticPackTier1MaxExpandedBytes,
  });

  final String packsRootPath;
  final int maxExpandedBytes;
}

/// Sendable configuration for spawning the universal read-only background
/// Isolate worker supporting both Basic lexicon first-sense and optional
/// Enhanced semantic resource packs (ADR-0010).
final class UniversalGlossWorkerConfig {
  const UniversalGlossWorkerConfig({
    this.packsRootPath,
    this.maxExpandedBytes = kSemanticPackDefaultMaxExpandedBytes,
    this.enBaseDictPath,
    this.enBaseLexiconOverlayPath,
    this.enBaseLexiconId = 'echo-en-base-lexicon-v1',
    this.enBaseLexiconVersion = '1.0.0',
  });

  final String? packsRootPath;
  final int maxExpandedBytes;
  final String? enBaseDictPath;
  final String? enBaseLexiconOverlayPath;
  final String enBaseLexiconId;
  final String enBaseLexiconVersion;
}

final EnglishLemmatizer _isolatePureEnglishLemmatizer = EnglishLemmatizer();

String _isolatePureLemmatizer(String surface, {String? pos}) =>
    _isolatePureEnglishLemmatizer.lemmatize(surface);

Future<Result<int, EchoError>> _readOnlyWorkerClearCacheNoop(
  StudyLibraryId _,
) async =>
    const Ok<int, EchoError>(0);

final class _UnavailableWorkerPackPort implements LanguageResourcePackPort {
  const _UnavailableWorkerPackPort();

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

/// Top-level Isolate factory constructing a read-only universal
/// [BlindGlossPipeline] supporting automatic Enhanced/Basic mode selection and
/// single-token basic first-sense fallback inside a dedicated background
/// Isolate (ADR-0010).
ContextGlossPort buildUniversalGlossWorker(
  UniversalGlossWorkerConfig config,
) {
  final registry = LanguagePackRegistry.defaults();
  final adapterRegistry = LanguageBlindAdapterRegistry.defaults();

  BasicLexiconGlossPort? basicPort;
  final enDictPath = config.enBaseDictPath;
  if (enDictPath != null &&
      enDictPath.trim().isNotEmpty &&
      File(enDictPath).existsSync()) {
    final readOnlyLexicon = openBaseEnLexiconHeadwordSnapshotReadOnly(
      enDictPath,
      isolatedOctanoveCsvPath: config.enBaseLexiconOverlayPath,
    );
    final dictRouter = LanguageRoutingDictionaryPort(
      registry: registry,
      adaptersByLanguage: <StudyLibraryId, DictionaryPort>{
        StudyLibraryId.en: BaseEnLexiconPortAdapter(readOnlyLexicon),
      },
    );
    final resolvedLexiconId = readOnlyLexicon.packId.isNotEmpty
        ? readOnlyLexicon.packId
        : config.enBaseLexiconId;
    final resolvedLexiconVersion = readOnlyLexicon.packVersion.isNotEmpty
        ? readOnlyLexicon.packVersion
        : config.enBaseLexiconVersion;
    basicPort = DictionaryBasicGlossAdapter(
      dictionaryPort: dictRouter,
      registry: registry,
      lexiconMetadataByLanguage: <StudyLibraryId, BasicLexiconMetadata>{
        StudyLibraryId.en: BasicLexiconMetadata(
          lexiconId: resolvedLexiconId,
          version: resolvedLexiconVersion,
        ),
      },
    );
  }

  final packsRootPath = config.packsRootPath;
  final SemanticResourcePackManager? packManager =
      (packsRootPath != null && packsRootPath.trim().isNotEmpty)
          ? SemanticResourcePackManager(
              packsRootDir: Directory(packsRootPath),
              maxExpandedBytes: config.maxExpandedBytes,
              onClearCueGlossCache: _readOnlyWorkerClearCacheNoop,
            )
          : null;

  final pipeline = BlindGlossPipeline(
    packPort: packManager ?? const _UnavailableWorkerPackPort(),
    difficultyPort: packManager != null
        ? SemanticPackLayer0DifficultyAdapter(packManager: packManager)
        : const UnavailableLemmaDifficultyPort(),
    senseResolver: packManager != null
        ? SemanticPackTier1SenseResolverAdapter(packManager: packManager)
        : const UnavailableContextSenseResolverPort(),
    lemmatizer: _isolatePureLemmatizer,
    basicLexiconPort: basicPort,
    adapterRegistry: adapterRegistry,
  );

  if (packManager != null) {
    return ScopedSemanticPackContextGlossPort(
      packManager: packManager,
      delegate: pipeline,
    );
  }
  return pipeline;
}
