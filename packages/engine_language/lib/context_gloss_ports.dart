/// Isolated public port entrypoint for F2 blind-gloss contracts (ADR-0009).
///
/// Exposes only the automatic blind-gloss channel ports without re-exporting
/// `DictionaryPort` or legacy offline dictionaries.
library;

export 'src/context_gloss_ports.dart';
