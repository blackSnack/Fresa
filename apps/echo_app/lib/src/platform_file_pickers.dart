import 'dart:io';

import 'package:feature_import/feature_import.dart';
import 'package:feature_player/feature_player.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

String _basename(String path) {
  final normalized = path.replaceAll('\\', '/');
  final idx = normalized.lastIndexOf('/');
  return idx >= 0 ? normalized.substring(idx + 1) : normalized;
}

/// Dedicated STA-thread Windows Explorer dialog channel avoiding main-thread
/// Win32/ANGLE deadlocks seen with `file_selector_windows`.
const MethodChannel nativeFileDialogChannel =
    MethodChannel('app.echospeak/native_file_dialog');

/// Picks file paths via [nativeFileDialogChannel] on Windows (returning `null`
/// on `MissingPluginException` so callers can fall back to `file_selector`).
@visibleForTesting
Future<List<String>?> invokeWindowsPickFiles({
  required String label,
  required List<String> extensions,
  required bool allowMultiple,
  MethodChannel? channel,
}) async {
  try {
    final raw = await (channel ?? nativeFileDialogChannel)
        .invokeListMethod<String>(
      'pickFiles',
      <String, Object?>{
        'label': label,
        'extensions': extensions,
        'allowMultiple': allowMultiple,
      },
    );
    return raw ?? const <String>[];
  } on MissingPluginException {
    return null;
  }
}

/// Picks a directory path via [nativeFileDialogChannel] on Windows.
@visibleForTesting
Future<({bool handled, String? path})> invokeWindowsPickDirectory({
  MethodChannel? channel,
}) async {
  try {
    final raw = await (channel ?? nativeFileDialogChannel)
        .invokeMethod<String>('pickDirectory');
    return (handled: true, path: (raw == null || raw.isEmpty) ? null : raw);
  } on MissingPluginException {
    return (handled: false, path: null);
  }
}

/// Platform native subtitle picker using STA native dialog on Windows and
/// `file_selector` on other platforms.
Future<LocalSubtitlePick?> platformSubtitlePicker() async {
  const label = 'Subtitles';
  const extensions = <String>['srt', 'vtt', 'ass', 'ssa', 'lrc', 'smi'];
  if (Platform.isWindows) {
    final paths = await invokeWindowsPickFiles(
      label: label,
      extensions: extensions,
      allowMultiple: false,
    );
    if (paths != null) {
      if (paths.isEmpty) return null;
      final path = paths.first;
      final bytes = await File(path).readAsBytes();
      return LocalSubtitlePick(fileName: _basename(path), bytes: bytes);
    }
  }
  const group = XTypeGroup(
    label: label,
    extensions: extensions,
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
  final label =
      mediaType == 'audio' ? 'Audio & Subtitles' : 'Video & Subtitles';

  if (Platform.isWindows) {
    final paths = await invokeWindowsPickFiles(
      label: label,
      extensions: extensions,
      allowMultiple: allowMultiple,
    );
    if (paths != null) {
      if (paths.isEmpty) return null;
      return PickedLocalFiles(filePaths: paths);
    }
  }

  final group = XTypeGroup(
    label: label,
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
Future<String?> platformFolderPicker() async {
  if (Platform.isWindows) {
    final res = await invokeWindowsPickDirectory();
    if (res.handled) return res.path;
  }
  return getDirectoryPath();
}
