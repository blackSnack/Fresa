import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_import/feature_import.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'platform_file_pickers.dart';

/// Primary 5-Tab navigation destinations (frozen product invariant).
enum EchoNavTab {
  library,
  dictation,
  flashcards,
  importCenter,
  profile,
}

/// Root database seam; tests override this with [EchoDatabase.inMemory].
final echoDatabaseProvider = Provider<EchoDatabase>((ref) {
  final db = EchoDatabase.inMemory();
  ref.onDispose(() {
    db.close();
  });
  return db;
});

/// Shared cross-feature domain event bus.
final domainEventBusProvider = Provider<DomainEventBus>((ref) {
  final bus = DomainEventBus();
  ref.onDispose(() {
    bus.dispose();
  });
  return bus;
});

/// Silent commercial/stage feature flag seam.
final featureFlagsProvider = Provider<FeatureFlags>((ref) {
  return const FeatureFlags.stage1Defaults();
});

/// Active theme mode (defaults to Light Cobalt Paper).
final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.light);

/// Active style preset identifier (Stage 1 locks to Cobalt Paper).
final styleIdProvider =
    StateProvider<String>((ref) => EchoStyleRegistry.defaultStyleId);

/// Active UI locale (defaults to Simplified Chinese per V6 baseline).
final localeProvider = StateProvider<Locale>((ref) => const Locale('zh'));

/// Active navigation tab index preserved across layout/breakpoint changes.
final activeTabProvider =
    StateProvider<EchoNavTab>((ref) => EchoNavTab.library);

/// Wires root database and event bus into all feature packages in a single
/// top-level [ProviderScope] (avoiding nested scope dependency assertions).
List<Override> buildRootProviderOverrides({
  EchoDatabase? database,
  DomainEventBus? eventBus,
  AssetStringLoader? assetStringLoader,
  IMediaEngine? mediaEngine,
  LocalSubtitlePicker? localSubtitlePicker,
  LocalMediaPicker? localMediaPicker,
  LocalFolderPicker? localFolderPicker,
  LocalGalleryPicker? localGalleryPicker,
  PronunciationSpeaker? pronunciationSpeaker,
}) {
  return <Override>[
    if (database != null) echoDatabaseProvider.overrideWithValue(database),
    if (eventBus != null) domainEventBusProvider.overrideWithValue(eventBus),
    if (assetStringLoader != null)
      assetStringLoaderProvider.overrideWithValue(assetStringLoader),
    if (mediaEngine != null)
      playerMediaEngineProvider.overrideWithValue(mediaEngine),
    localSubtitlePickerProvider.overrideWithValue(
      localSubtitlePicker ?? platformSubtitlePicker,
    ),
    localMediaPickerProvider.overrideWithValue(
      localMediaPicker ?? platformMediaPicker,
    ),
    localFolderPickerProvider.overrideWithValue(
      localFolderPicker ?? platformFolderPicker,
    ),
    if (localGalleryPicker != null)
      localGalleryPickerProvider.overrideWithValue(localGalleryPicker),
    if (pronunciationSpeaker != null)
      pronunciationSpeakerProvider.overrideWithValue(pronunciationSpeaker),
    libraryDatabaseProvider
        .overrideWith((ref) => ref.watch(echoDatabaseProvider)),
    libraryEventBusProvider
        .overrideWith((ref) => ref.watch(domainEventBusProvider)),
    importDatabaseProvider
        .overrideWith((ref) => ref.watch(echoDatabaseProvider)),
    importEventBusProvider
        .overrideWith((ref) => ref.watch(domainEventBusProvider)),
    playerDatabaseProvider
        .overrideWith((ref) => ref.watch(echoDatabaseProvider)),
    playerEventBusProvider
        .overrideWith((ref) => ref.watch(domainEventBusProvider)),
  ];
}
