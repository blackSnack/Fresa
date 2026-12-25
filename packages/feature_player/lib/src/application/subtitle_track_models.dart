import 'dart:typed_data';

/// Selected local subtitle bytes returned by a platform picker or test double.
final class LocalSubtitlePick {
  const LocalSubtitlePick({
    required this.fileName,
    required this.bytes,
  });

  final String fileName;
  final Uint8List bytes;
}

typedef LocalSubtitlePicker = Future<LocalSubtitlePick?> Function();

/// Embedded container subtitle track descriptor displayed in Track Manager.
final class EmbeddedSubtitleTrackInfo {
  const EmbeddedSubtitleTrackInfo({
    required this.id,
    required this.label,
    required this.codec,
    this.isImageTrack = false,
  });

  final String id;
  final String label;
  final String codec;
  final bool isImageTrack;
}
