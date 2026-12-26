/// Concrete per-library SQLite/WAL storage adapter owning table writes,
/// transactions, explicit `asset_blob_refs` ledger, and single-transaction
/// Smart Delete (ADR-0005, ADR-0007, ADR-0008).
///
/// Drift database objects and generated row classes remain strictly confined
/// inside `adapter_storage` and `core_database`.
library;

export 'src/cas_asset_store.dart';
export 'src/drift_app_settings_store.dart';
export 'src/drift_clip_repository.dart';
export 'src/drift_demo_seeder.dart';
export 'src/drift_flashcard_repository.dart';
export 'src/drift_import_repository.dart';
export 'src/drift_language_profile_service.dart';
export 'src/drift_library_repository.dart';
export 'src/drift_media_metadata_write_adapter.dart';
export 'src/drift_remote_connection_repository.dart';
export 'src/drift_remote_job_store.dart';
export 'src/drift_secret_store.dart';
export 'src/drift_settings_provider_catalog.dart';
export 'src/drift_settings_repository.dart';
export 'src/drift_smart_delete_service.dart';
export 'src/drift_storage_maintenance_service.dart';
export 'src/drift_subtitle_repository.dart';
export 'src/drift_sync_operation_queue.dart';
export 'src/echo_database_write_ops.dart';
export 'src/local_media_scanner.dart';
export 'src/natural_sort.dart';
export 'src/provider_quota_store.dart';
export 'src/semantic_pack_adapters.dart';
export 'src/semantic_pack_gloss_database.dart';
export 'src/semantic_resource_pack_manager.dart';
export 'src/service_provider_store.dart';
export 'src/sqlite_core_en_dictionary.dart';
export 'src/sqlite_global_port_adapters.dart';
export 'src/sqlite_library_and_import_adapters.dart';
export 'src/sqlite_storage_bundle.dart';
export 'src/sqlite_study_and_settings_adapters.dart';
export 'src/sqlite_subtitle_repository_adapter.dart';
export 'src/sqlite_subtitle_snapshot_adapter.dart';
export 'src/storage_paths.dart';
