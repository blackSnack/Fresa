import 'dart:math';

/// RFC 4122 / RFC 9562 random UUIDv4 generator for non-reusable entity IDs.
///
/// Used for `media_items.id` on every import (including same-path re-imports
/// after Smart Delete) to prevent stale background writes from colliding with
/// newly imported items (ADR-0008, D24).
final class UuidV4 {
  UuidV4._();

  static final Random _random = Random.secure();
  static final RegExp _canonicalPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  /// Generates a random UUIDv4 in canonical lowercase hyphenated format.
  static String generate({Random? random}) {
    final rng = random ?? _random;
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));

    // Set version 4 (0100xxxx).
    bytes[6] = (bytes[6] & 0x0F) | 0x40;
    // Set RFC 4122 variant (10xxxxxx).
    bytes[8] = (bytes[8] & 0x3F) | 0x80;

    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-'
        '${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }

  /// Returns true if [raw] is a canonical lowercase UUIDv4 string.
  static bool isValid(String raw) => _canonicalPattern.hasMatch(raw);
}
