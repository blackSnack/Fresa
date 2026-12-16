import 'package:material_ui/material_ui.dart';

import 'echo_v6_icons.dart';

/// Import-center tile families from the V6 prototype.
enum EchoImportTileKind {
  video,
  audio,
  series,
  smb,
  webdav,
  rss,
  url,
}

/// Reusable V6 palette and gradient definitions.
abstract final class EchoV6Palettes {
  const EchoV6Palettes._();

  /// Returns an import tile background, emblem color and matching icon.
  static ({LinearGradient bg, Color emblem, EchoV6IconKind icon}) importTile(
    EchoImportTileKind kind,
    Brightness brightness,
  ) {
    final isDark = brightness == Brightness.dark;
    final tile = switch (kind) {
      EchoImportTileKind.video => (
          light: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0xFFEEF4FF), Color(0xFFF8FAFF)],
          ),
          dark: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0x242B4EFF), Color(0xEB141923)],
          ),
          emblem: const Color(0xFF2B4EFF),
          icon: EchoV6IconKind.film,
        ),
      EchoImportTileKind.audio => (
          light: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0xFFE8FBF5), Color(0xFFF4FDFB)],
          ),
          dark: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0x240EA58A), Color(0xEB141923)],
          ),
          emblem: const Color(0xFF0EA58A),
          icon: EchoV6IconKind.wave,
        ),
      EchoImportTileKind.series => (
          light: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0xFFF1EEFF), Color(0xFFF8F7FF)],
          ),
          dark: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0x267C3AED), Color(0xEB141923)],
          ),
          emblem: const Color(0xFF6D28D9),
          icon: EchoV6IconKind.folderStack,
        ),
      EchoImportTileKind.smb => (
          light: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0xFFEAF6FF), Color(0xFFF4FAFF)],
          ),
          dark: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0x260284C7), Color(0xEB141923)],
          ),
          emblem: const Color(0xFF0284C7),
          icon: EchoV6IconKind.server,
        ),
      EchoImportTileKind.webdav => (
          light: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0xFFEEF0FF), Color(0xFFF7F8FF)],
          ),
          dark: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0x294F46E5), Color(0xEB141923)],
          ),
          emblem: const Color(0xFF4F46E5),
          icon: EchoV6IconKind.cloud,
        ),
      EchoImportTileKind.rss => (
          light: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0xFFFDF0F6), Color(0xFFFFF7FA)],
          ),
          dark: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0x24DB2777), Color(0xEB141923)],
          ),
          emblem: const Color(0xFFDB2777),
          icon: EchoV6IconKind.rss,
        ),
      EchoImportTileKind.url => (
          light: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0xFFFFF0F0), Color(0xFFFFF8F8)],
          ),
          dark: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0x26E11D48), Color(0xEB141923)],
          ),
          emblem: const Color(0xFFE11D48),
          icon: EchoV6IconKind.playStream,
        ),
    };
    return (
      bg: isDark ? tile.dark : tile.light,
      emblem: tile.emblem,
      icon: tile.icon,
    );
  }

  /// The six CEFR solid/soft color pairs used by level chips and badges.
  static ({Color solid, Color softBg}) cefrLevel(String code) {
    return switch (code.trim().toUpperCase()) {
      'A1' => (
          solid: const Color(0xFFA66E6E),
          softBg: const Color(0x24A66E6E),
        ),
      'A2' => (
          solid: const Color(0xFFC49B33),
          softBg: const Color(0x24C49B33),
        ),
      'B1' => (
          solid: const Color(0xFF549E3F),
          softBg: const Color(0x24549E3F),
        ),
      'B2' => (
          solid: const Color(0xFFC4453B),
          softBg: const Color(0x24C4453B),
        ),
      'C1' => (
          solid: const Color(0xFF3264C8),
          softBg: const Color(0x243264C8),
        ),
      'C2' => (
          solid: const Color(0xFF8824A8),
          softBg: const Color(0x248824A8),
        ),
      _ => throw ArgumentError.value(
          code,
          'code',
          'Expected one of A1, A2, B1, B2, C1 or C2',
        ),
    };
  }

  /// Four dark cover gradients used by the demo media cards.
  static LinearGradient coverGradient(int index) {
    const gradients = <LinearGradient>[
      LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          Color(0xFF1E293B),
          Color(0xFF312E81),
          Color(0xFF0F172A),
        ],
        stops: <double>[0, 0.55, 1],
      ),
      LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          Color(0xFF0F2027),
          Color(0xFF203A43),
          Color(0xFF2C5364),
        ],
        stops: <double>[0, 0.55, 1],
      ),
      LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          Color(0xFF134E4A),
          Color(0xFF0F766E),
          Color(0xFF111827),
        ],
        stops: <double>[0, 0.55, 1],
      ),
      LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          Color(0xFF334155),
          Color(0xFF1E293B),
          Color(0xFF0F172A),
        ],
        stops: <double>[0, 0.60, 1],
      ),
    ];
    return gradients[index.abs() % gradients.length];
  }

  /// Source-card gradient used by the flashcard media thumbnail.
  static const LinearGradient flashcardSourceGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[Color(0xFF1E293B), Color(0xFF2B4EFF)],
  );
}
