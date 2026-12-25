import 'package:core_foundation/core_foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Shared single-line blind-mode short contextual gloss renderer used
/// identically by normal playback, fullscreen playback, and single-sentence
/// study (ADR-0009, #171).
///
/// Reads strictly from an immutable [CueGlossTokenSnapshot] and never falls
/// back to manual dictionary definitions, truncation regexes, or heuristics.
class BlindGlossHint extends StatelessWidget {
  const BlindGlossHint({
    super.key,
    required this.entry,
    required this.color,
    this.fontSize = 11,
    this.height = 1.2,
    this.fontWeight = FontWeight.w500,
    this.topGap = 0,
    this.shadows = const <Shadow>[],
  });

  final CueGlossTokenSnapshot? entry;
  final Color color;
  final double fontSize;
  final double height;
  final FontWeight fontWeight;
  final double topGap;
  final List<Shadow> shadows;

  /// Returns the verbatim short gloss from [entry], or `null` when masked,
  /// skipped, or Tier-3 blank.
  static String? readGlossText(CueGlossTokenSnapshot? entry) {
    if (entry == null || !entry.isRevealed) return null;
    final raw = entry.shortGloss?.trim();
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final gloss = readGlossText(entry);
    if (gloss == null) {
      return const SizedBox.shrink();
    }
    final text = Text(
      gloss,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: color,
        fontSize: fontSize,
        fontWeight: fontWeight,
        height: height,
        shadows: shadows,
      ),
    );
    if (topGap <= 0) return text;
    return Padding(
      padding: EdgeInsets.only(top: topGap),
      child: text,
    );
  }
}
