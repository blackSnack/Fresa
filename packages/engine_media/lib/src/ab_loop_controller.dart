import 'package:core_foundation/core_foundation.dart';

import 'media_models.dart';

/// Pure-Dart precision A-B loop evaluator enforcing <=50ms boundary accuracy.
final class AbLoopController {
  AbLoopController({
    this.tolerance = const Duration(milliseconds: 25),
  });

  final Duration tolerance;
  AbLoopRange? _range;

  AbLoopRange? get activeRange => _range;

  /// Sets [start] and [end] loop boundaries; rejects invalid intervals.
  Result<AbLoopRange, EchoError> setLoop(Duration start, Duration end) {
    if (start < Duration.zero || end <= start) {
      return const Err<AbLoopRange, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'A-B loop end must be greater than start',
        ),
      );
    }
    _range = AbLoopRange(start: start, end: end);
    return Ok<AbLoopRange, EchoError>(_range!);
  }

  /// Clears any active loop range.
  void clearLoop() {
    _range = null;
  }

  /// Returns the rewind target ([AbLoopRange.start]) when [position] reaches
  /// or crosses `[end - tolerance]`, otherwise `null`.
  Duration? evaluatePosition(Duration position) {
    final range = _range;
    if (range == null) return null;
    final threshold = range.end - tolerance;
    if (position >= threshold) {
      return range.start;
    }
    return null;
  }
}
