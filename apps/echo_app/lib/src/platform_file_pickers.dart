import 'package:feature_import/feature_import.dart';
import 'package:feature_player/feature_player.dart';
import 'package:file_selector/file_selector.dart';

/// Platform native subtitle picker using `file_selector` (no external binary).
Future<LocalSubtitlePick?> platformSubtitlePicker() async {
  const group = XTypeGroup(
    label: 'Subtitles',
    extensions: <String>['srt', 'vtt', 'ass', 'ssa', 'lrc', 'smi'],
  );
  final file = await openFile(acceptedTypeGroups: const <XTypeGroup>[group]);
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  return LocalSubtitlePick(fileName: file.name, bytes: bytes);
}

/// Platform native local media picker supporting paired video + subtitle selection.
Future<PickedLocalFiles?> platformMediaPicker({
  required String mediaType,
  required bool allowMultiple,
}) async {
  final extensions = mediaType == 'audio'
      ? const <String>[
          'mp3',
          'm4a',
          'wav',
          'flac',
          'aac',
          'ogg',
          'srt',
          'lrc',
          'vtt',
        ]
      : const <String>[
          'mp4',
          'mkv',
          'mov',
          'avi',
          'webm',
          'srt',
          'vtt',
          'ass',
          'ssa',
          'lrc',
        ];
  final group = XTypeGroup(
    label: mediaType == 'audio' ? 'Audio & Subtitles' : 'Video & Subtitles',
    extensions: extensions,
  );
  if (allowMultiple) {
    final files = await openFiles(acceptedTypeGroups: <XTypeGroup>[group]);
    if (files.isEmpty) return null;
    return PickedLocalFiles(
      filePaths: files.map((f) => f.path).toList(growable: false),
    );
  }
  final file = await openFile(acceptedTypeGroups: <XTypeGroup>[group]);
  if (file == null) return null;
  return PickedLocalFiles(filePaths: <String>[file.path]);
}

/// Platform native directory picker for non-recursive series folder scan.
Future<String?> platformFolderPicker() => getDirectoryPath();
