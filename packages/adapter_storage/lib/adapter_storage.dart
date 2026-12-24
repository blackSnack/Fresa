/// Concrete per-library SQLite/WAL storage adapter owning table writes,
/// transactions, explicit `asset_blob_refs` ledger, and single-transaction
/// Smart Delete (ADR-0005, ADR-0007, ADR-0008).
library;

export 'src/database_connection_pool.dart';
export 'src/sqlite_asset_ledger_adapter.dart';
export 'src/sqlite_container_group_adapter.dart';
export 'src/sqlite_global_storage_adapter.dart';
export 'src/sqlite_learning_record_adapter.dart';
export 'src/sqlite_media_library_adapter.dart';
export 'src/sqlite_smart_delete_adapter.dart';
export 'src/storage_mappers.dart';
export 'src/storage_paths.dart';
