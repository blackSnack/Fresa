/// Concrete per-library SQLite/WAL storage adapter owning table writes,
/// transactions, explicit `asset_blob_refs` ledger, and single-transaction
/// Smart Delete (ADR-0005, ADR-0007, ADR-0008).
///
/// Drift database objects and generated row classes remain strictly confined
/// inside `adapter_storage` and `core_database`.
library;

export 'src/semantic_resource_pack_manager.dart';
export 'src/sqlite_storage_bundle.dart';
export 'src/sqlite_subtitle_snapshot_adapter.dart';
export 'src/storage_paths.dart';
