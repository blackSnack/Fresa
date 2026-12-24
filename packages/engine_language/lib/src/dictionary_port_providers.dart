import 'package:core_foundation/core_foundation.dart';
import 'package:riverpod/riverpod.dart';

import 'dictionary_port.dart';

/// Fail-fast composition-root placeholder for the manual lookup channel
/// ([DictionaryPort], ADR-0007, ADR-0009).
final dictionaryPortProvider = Provider<DictionaryPort>(
  (ref) => requirePortOverride('dictionaryPort', moduleName: 'engine_language'),
);
