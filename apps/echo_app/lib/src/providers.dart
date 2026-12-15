import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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
