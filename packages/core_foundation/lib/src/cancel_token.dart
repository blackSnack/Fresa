import 'result.dart';

/// Cooperative cancellation token required for tasks exceeding 300ms.
final class CancelToken {
  bool _isCancelled = false;
  String? _reason;
  final List<void Function()> _listeners = <void Function()>[];

  bool get isCancelled => _isCancelled;
  String? get reason => _reason;

  /// Registers [listener] to be invoked when cancelled, or immediately if already cancelled.
  void addListener(void Function() listener) {
    if (_isCancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  /// Removes a previously registered [listener].
  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  /// Marks this token cancelled once and triggers registered listeners.
  void cancel([String? reason]) {
    if (_isCancelled) return;
    _isCancelled = true;
    _reason = reason;
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      listener();
    }
  }
}

/// Progress snapshot emitted by long-running asynchronous operations.
final class TaskProgress {
  const TaskProgress({
    required this.completed,
    required this.total,
    this.message = '',
    this.isDone = false,
  });

  final int completed;
  final int total;
  final String message;
  final bool isDone;

  double get fraction {
    if (total <= 0) return isDone ? 1.0 : 0.0;
    final ratio = completed / total;
    if (ratio < 0) return 0.0;
    if (ratio > 1) return 1.0;
    return ratio;
  }
}

/// Unambiguous handle for long-running operations returning both live
/// [TaskProgress] updates and a typed [Result] completion value.
final class TaskHandle<T> {
  const TaskHandle({
    required this.progress,
    required this.result,
    required this.cancelToken,
  });

  final Stream<TaskProgress> progress;
  final Future<Result<T, EchoError>> result;
  final CancelToken cancelToken;

  void cancel([String? reason]) => cancelToken.cancel(reason);
}
