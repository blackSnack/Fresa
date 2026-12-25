import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Flutter UI-typed theme mode state, locale, debug device preview override,
/// and sync callbacks kept in `lib/src/ui/` so `lib/src/application/` stays
/// pure Dart without `core_style` or Flutter imports (ADR-0007 Rule #2).
final settingsThemeModeProvider = StateProvider<ThemeMode>(
  (ref) => ThemeMode.system,
);

final settingsLocaleProvider = StateProvider<Locale>(
  (ref) => const Locale('zh'),
);

final settingsOnThemeModeChangedProvider =
    Provider<ValueChanged<ThemeMode>?>((ref) => null);

final settingsOnLocaleChangedProvider =
    Provider<ValueChanged<Locale>?>((ref) => null);

/// Shared `kDebugMode` override source backing both `设置 → 诊断` and
/// `--dart-define=ECHO_DEBUG_FORM_FACTOR` (ADR-0005). Ignored in Release.
final settingsDebugDevicePreviewProvider =
    StateProvider<DevicePreviewOverride?>((_) => null);
