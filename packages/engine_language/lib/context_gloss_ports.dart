/// Isolated public port entrypoint for F2 blind-gloss contracts (ADR-0009).
///
/// Exposes only the automatic blind-gloss channel ports and pre-analysis
/// orchestrator without re-exporting `DictionaryPort` or legacy dictionaries.
library;

export 'src/blind_gloss_pre_analyzer.dart';
export 'src/context_gloss_ports.dart';
export 'src/language_blind_adapter.dart';
