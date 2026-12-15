/// Enforces a minimum interval (30ms default) between high-frequency
/// playback position stream updates.
final class PositionThrottler {
  PositionThrottler({
    this.interval = const Duration(milliseconds: 30),
    DateTime Function()? clock,
  }) : _clock = clock ?? _defaultClock;

  final Duration interval;
  final DateTime Function() _clock;
  DateTime? _lastEmittedAt;

  static DateTime _defaultClock() => DateTime.now().toUtc();

  /// Returns `true` if a position update should be forwarded downstream.
  bool shouldEmit({bool force = false}) {
    final now = _clock();
    if (force || _lastEmittedAt == null) {
      _lastEmittedAt = now;
      return true;
    }
    if (now.difference(_lastEmittedAt!) >= interval) {
      _lastEmittedAt = now;
      return true;
    }
    return false;
  }

  void reset() {
    _lastEmittedAt = null;
  }
}
