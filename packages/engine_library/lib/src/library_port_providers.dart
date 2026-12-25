import 'package:core_foundation/core_foundation.dart';
import 'package:riverpod/riverpod.dart';

import 'background_task_manager.dart';
import 'library_ports.dart';

/// Fail-fast composition-root placeholder for [GlobalStoragePort].
final globalStoragePortProvider = Provider<GlobalStoragePort>(
  (ref) => requirePortOverride('globalStoragePort', moduleName: 'engine_library'),
);

/// Fail-fast composition-root placeholder for [StudyLibraryLifecyclePort].
final studyLibraryLifecyclePortProvider = Provider<StudyLibraryLifecyclePort>(
  (ref) => requirePortOverride(
    'studyLibraryLifecyclePort',
    moduleName: 'engine_library',
  ),
);

/// Fail-fast composition-root placeholder for [MediaLibraryPort].
final mediaLibraryPortProvider = Provider<MediaLibraryPort>(
  (ref) => requirePortOverride('mediaLibraryPort', moduleName: 'engine_library'),
);

/// Fail-fast composition-root placeholder for [ContainerAndGroupPort].
final containerAndGroupPortProvider = Provider<ContainerAndGroupPort>(
  (ref) => requirePortOverride(
    'containerAndGroupPort',
    moduleName: 'engine_library',
  ),
);

/// Fail-fast composition-root placeholder for [LearningRecordPort].
final learningRecordPortProvider = Provider<LearningRecordPort>(
  (ref) => requirePortOverride(
    'learningRecordPort',
    moduleName: 'engine_library',
  ),
);

/// Fail-fast composition-root placeholder for [AssetLedgerPort].
final assetLedgerPortProvider = Provider<AssetLedgerPort>(
  (ref) => requirePortOverride('assetLedgerPort', moduleName: 'engine_library'),
);

/// Fail-fast composition-root placeholder for [SmartDeletePort].
final smartDeletePortProvider = Provider<SmartDeletePort>(
  (ref) => requirePortOverride('smartDeletePort', moduleName: 'engine_library'),
);

/// Fail-fast composition-root placeholder for [PersonalFamiliarityStorePort].
final personalFamiliarityStorePortProvider =
    Provider<PersonalFamiliarityStorePort>(
  (ref) => requirePortOverride(
    'personalFamiliarityStorePort',
    moduleName: 'engine_library',
  ),
);

/// Fail-fast composition-root placeholder for [CueGlossCachePort].
final cueGlossCachePortProvider = Provider<CueGlossCachePort>(
  (ref) => requirePortOverride(
    'cueGlossCachePort',
    moduleName: 'engine_library',
  ),
);

/// Fail-fast composition-root placeholder for [BackgroundTaskCenterPort].
final backgroundTaskCenterProvider = Provider<BackgroundTaskCenterPort>(
  (ref) => requirePortOverride(
    'backgroundTaskCenter',
    moduleName: 'engine_library',
  ),
);
