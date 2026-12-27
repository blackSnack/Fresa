import 'package:core_foundation/core_foundation.dart';
import 'package:riverpod/riverpod.dart';

import 'blind_gloss_pre_analyzer.dart';
import 'context_gloss_ports.dart';

/// Fail-fast composition-root placeholder for [LemmaDifficultyPort].
final lemmaDifficultyPortProvider = Provider<LemmaDifficultyPort>(
  (ref) =>
      requirePortOverride('lemmaDifficultyPort', moduleName: 'engine_language'),
);

/// Fail-fast composition-root placeholder for [LanguageResourcePackPort].
final languageResourcePackPortProvider = Provider<LanguageResourcePackPort>(
  (ref) => requirePortOverride(
    'languageResourcePackPort',
    moduleName: 'engine_language',
  ),
);

/// Fail-fast composition-root placeholder for [ContextSenseResolverPort].
final contextSenseResolverPortProvider = Provider<ContextSenseResolverPort>(
  (ref) => requirePortOverride(
    'contextSenseResolverPort',
    moduleName: 'engine_language',
  ),
);

/// Fail-fast composition-root placeholder for [BasicLexiconGlossPort] (ADR-0010).
final basicLexiconGlossPortProvider = Provider<BasicLexiconGlossPort>(
  (ref) => requirePortOverride(
    'basicLexiconGlossPort',
    moduleName: 'engine_language',
  ),
);

/// Fail-fast composition-root placeholder for [ContextGlossPort].
final contextGlossPortProvider = Provider<ContextGlossPort>(
  (ref) =>
      requirePortOverride('contextGlossPort', moduleName: 'engine_language'),
);

/// Fail-fast composition-root placeholder for [CueGlossBatchExecutor].
final cueGlossBatchExecutorProvider = Provider<CueGlossBatchExecutor>(
  (ref) => requirePortOverride(
    'cueGlossBatchExecutor',
    moduleName: 'engine_language',
  ),
);
