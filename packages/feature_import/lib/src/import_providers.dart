import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'import_repository.dart';

typedef LocalMediaPicker = Future<PickedLocalFiles?> Function({
  required String mediaType,
  required bool allowMultiple,
});

typedef LocalFolderPicker = Future<String?> Function();
typedef LocalGalleryPicker = Future<PickedLocalFiles?> Function();

/// Shared database provider overridden at app root or in feature tests.
final importDatabaseProvider = Provider<EchoDatabase>((ref) {
  throw UnimplementedError('importDatabaseProvider must be overridden');
});

/// Shared domain event bus provider overridden at app root or in feature tests.
final importEventBusProvider = Provider<DomainEventBus>((ref) {
  throw UnimplementedError('importEventBusProvider must be overridden');
});

final importRepositoryProvider = Provider<ImportRepository>((ref) {
  return ImportRepository(
    db: ref.watch(importDatabaseProvider),
    eventBus: ref.watch(importEventBusProvider),
  );
});

/// Platform file picker seam for videos, audios, and paired subtitles.
final localMediaPickerProvider = Provider<LocalMediaPicker>((ref) {
  return ({required mediaType, required allowMultiple}) async => null;
});

/// Platform directory picker seam for non-recursive virtual series folders.
final localFolderPickerProvider = Provider<LocalFolderPicker>((ref) {
  return () async => null;
});

/// Mobile gallery video picker seam (defaults to delegating to [localMediaPickerProvider]).
final localGalleryPickerProvider = Provider<LocalGalleryPicker>((ref) {
  final filePicker = ref.watch(localMediaPickerProvider);
  return () => filePicker(mediaType: 'video', allowMultiple: true);
});
