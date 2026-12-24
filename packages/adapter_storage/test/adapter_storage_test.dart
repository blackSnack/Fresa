import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:test/test.dart';

void main() {
  test('adapter_storage exports all concrete storage port implementations', () {
    expect(SqliteGlobalStorageAdapter, isNotNull);
    expect(SqliteStudyLibraryLifecycleAdapter, isNotNull);
    expect(SqliteMediaLibraryAdapter, isNotNull);
    expect(SqliteContainerGroupAdapter, isNotNull);
    expect(SqliteLearningRecordAdapter, isNotNull);
    expect(SqliteAssetLedgerAdapter, isNotNull);
    expect(SqliteSmartDeleteAdapter, isNotNull);
    expect(GlobalStoragePort, isNotNull);
    expect(StudyLibraryId.en.value, 'en');
  });
}
