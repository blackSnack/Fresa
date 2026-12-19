import 'dart:math';

/// Monotonic RFC 9562 UUIDv7 generator for collision-free offline primary keys.
final class UuidV7 {
  UuidV7._();

  static final Random _random = Random.secure();
  static int _lastMs = 0;
  static int _seq = 0;

  /// Generates a time-ordered UUIDv7 string in canonical lowercase hyphenated format.
  static String generate() {
    var nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    if (nowMs <= _lastMs) {
      _seq++;
      if (_seq > 0x0FFF) {
        _lastMs++;
        _seq = 0;
      }
      nowMs = _lastMs;
    } else {
      _lastMs = nowMs;
      _seq = _random.nextInt(0x0FFF);
    }

    final bytes = List<int>.filled(16, 0);
    // 48-bit big-endian Unix timestamp in milliseconds
    bytes[0] = (nowMs >> 40) & 0xFF;
    bytes[1] = (nowMs >> 32) & 0xFF;
    bytes[2] = (nowMs >> 24) & 0xFF;
    bytes[3] = (nowMs >> 16) & 0xFF;
    bytes[4] = (nowMs >> 8) & 0xFF;
    bytes[5] = nowMs & 0xFF;

    // 4-bit version (7) + 12-bit monotonic sequence
    bytes[6] = 0x70 | ((_seq >> 8) & 0x0F);
    bytes[7] = _seq & 0xFF;

    // 2-bit variant (10xx) + 62-bit random
    bytes[8] = 0x80 | (_random.nextInt(256) & 0x3F);
    for (var i = 9; i < 16; i++) {
      bytes[i] = _random.nextInt(256);
    }

    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-'
        '${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }
}
