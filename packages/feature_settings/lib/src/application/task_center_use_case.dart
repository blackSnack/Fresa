import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:riverpod/riverpod.dart';

/// Pure-Dart application use case fronting [BackgroundTaskCenterPort] and
/// [LanguagePackRegistry] so UI widgets in `feature_settings/lib/src/ui/` never
/// import `engine_*` directly (ADR-0007 Decision 1).
final class TaskCenterUseCase {
  const TaskCenterUseCase(
    this._port,
    this._languagePackRegistry,
  );

  final BackgroundTaskCenterPort _port;
  final LanguagePackRegistry _languagePackRegistry;

  List<BackgroundTaskSnapshot> get tasks => _port.tasks;

  Stream<List<BackgroundTaskSnapshot>> watchTasks() => _port.watchTasks();

  String languageLabel(StudyLibraryId libraryId) =>
      _languagePackRegistry.displayNameOrNull(libraryId.value) ??
      libraryId.value;

  Map<StudyLibraryId, List<BackgroundTaskSnapshot>> groupByLibrary(
    List<BackgroundTaskSnapshot> items, {
    required bool activeOnly,
  }) {
    final grouped = <StudyLibraryId, List<BackgroundTaskSnapshot>>{};
    for (final task in items) {
      if (activeOnly ? !task.isActive : !task.isFinished) continue;
      grouped
          .putIfAbsent(task.binding.libraryId, () => <BackgroundTaskSnapshot>[])
          .add(task);
    }
    final sortedKeys = grouped.keys.toList(growable: false)
      ..sort((a, b) => a.value.compareTo(b.value));
    return <StudyLibraryId, List<BackgroundTaskSnapshot>>{
      for (final key in sortedKeys) key: grouped[key]!,
    };
  }

  Result<void, EchoError> start(String taskId) => _port.start(taskId);

  Result<void, EchoError> pause(String taskId) => _port.pause(taskId);

  Result<void, EchoError> resume(String taskId) => _port.resume(taskId);

  Result<void, EchoError> cancel(String taskId, [String? reason]) =>
      _port.cancel(taskId, reason);

  Result<void, EchoError> retry(String taskId) =>
      _port.retry(taskId).map<void>((_) {});
}

/// Application-layer provider mediating UI access to [backgroundTaskCenterProvider]
/// and [languagePackRegistryProvider].
final taskCenterUseCaseProvider = Provider<TaskCenterUseCase>(
  (ref) => TaskCenterUseCase(
    ref.watch(backgroundTaskCenterProvider),
    ref.watch(languagePackRegistryProvider),
  ),
);
