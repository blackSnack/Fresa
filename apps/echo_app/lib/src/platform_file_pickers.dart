import 'dart:io';

import 'package:engine_library/engine_library.dart';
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

/// iOS security-scoped bookmark and document picker channel handled by
/// `SecurityBookmarkPlugin.swift`.
const MethodChannel iosSecurityBookmarkChannel =
    MethodChannel('app.echospeak/security_bookmark');

/// iOS Photos library video picker channel handled by
/// `PhotoPickerPlugin.swift` (`PHPickerViewController`).
const MethodChannel iosPhotoPickerChannel =
    MethodChannel('app.echospeak/photo_picker');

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
    final raw =
        await (channel ?? nativeFileDialogChannel).invokeListMethod<String>(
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

/// Picks zero-copy security-scoped file paths on iOS through the native
/// `UIDocumentPickerViewController` (`asCopy: false`).
@visibleForTesting
Future<List<String>?> invokeIosPickFiles({
  required bool allowMultiple,
  MethodChannel? channel,
}) async {
  try {
    final raw =
        await (channel ?? iosSecurityBookmarkChannel).invokeListMethod<String>(
      'pickFiles',
      <String, Object?>{
        'utis': const <String>['public.data'],
        'allowMultiple': allowMultiple,
      },
    );
    if (raw == null || raw.isEmpty) return null;
    return raw;
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

bool _hasAllowedExtension(String path, List<String> extensions) {
  final lower = path.toLowerCase();
  return extensions.any((ext) => lower.endsWith('.$ext'));
}

/// Platform native subtitle picker using STA native dialog on Windows, a
/// zero-copy document picker on iOS, and `file_selector` on other platforms.
Future<LocalSubtitlePick?> platformSubtitlePicker({
  MethodChannel? iosChannel,
  bool? isIOSOverride,
}) async {
  const label = 'Subtitles';
  const extensions = <String>['srt', 'vtt', 'ass', 'ssa', 'lrc', 'smi'];
  if (isIOSOverride ?? Platform.isIOS) {
    final paths = await invokeIosPickFiles(
      allowMultiple: false,
      channel: iosChannel,
    );
    final path = (paths != null && paths.isNotEmpty) ? paths.first : null;
    if (path == null || !_hasAllowedExtension(path, extensions)) return null;
    final bytes = await File(path).readAsBytes();
    return LocalSubtitlePick(fileName: _basename(path), bytes: bytes);
  }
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
  const group = XTypeGroup(label: label, extensions: extensions);
  final file = await openFile(acceptedTypeGroups: const <XTypeGroup>[group]);
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  return LocalSubtitlePick(fileName: file.name, bytes: bytes);
}

/// Platform native local media picker supporting paired video + subtitle
/// selection without copying large iOS files into the app sandbox.
Future<PickedLocalFiles?> platformMediaPicker({
  required String mediaType,
  required bool allowMultiple,
  MethodChannel? iosChannel,
  bool? isIOSOverride,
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

  if (isIOSOverride ?? Platform.isIOS) {
    final paths = await invokeIosPickFiles(
      allowMultiple: allowMultiple,
      channel: iosChannel,
    );
    if (paths == null || paths.isEmpty) return null;
    final filtered = paths
        .where((path) => _hasAllowedExtension(path, extensions))
        .toList(growable: false);
    if (filtered.isEmpty) return null;
    return PickedLocalFiles(
      filePaths: allowMultiple ? filtered : <String>[filtered.first],
    );
  }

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

/// Picks videos from the iOS Photos library via `PHPickerViewController`.
///
/// Expects `{paths: List<String>, failedCount: int, error: String?}` from
/// `PhotoPickerPlugin.swift`. Returns `null` when the user cancels; preserves
/// successful paths alongside partial failure metadata; rethrows
/// [PlatformException] and [MissingPluginException] so real errors are surfaced
/// instead of masquerading as cancellation or silently falling back to Files.
@visibleForTesting
Future<PickedLocalFiles?> invokeIosPickGalleryVideos({
  required bool allowMultiple,
  MethodChannel? channel,
}) async {
  final raw = await (channel ?? iosPhotoPickerChannel).invokeMethod<Object?>(
    'pickVideos',
    <String, Object?>{
      'allowMultiple': allowMultiple,
    },
  );
  if (raw == null) return null;
  if (raw is Map<Object?, Object?>) {
    final rawPaths = raw['paths'];
    final paths = rawPaths is List<Object?>
        ? rawPaths.whereType<String>().toList(growable: false)
        : const <String>[];
    final failedCount = (raw['failedCount'] as num?)?.toInt() ?? 0;
    final error = raw['error'] as String?;
    if (paths.isEmpty && failedCount == 0) return null;
    return PickedLocalFiles(
      filePaths: allowMultiple
          ? paths
          : (paths.isEmpty ? const <String>[] : <String>[paths.first]),
      failedCount: failedCount,
      failureMessage: error,
    );
  }
  throw PlatformException(
    code: 'INVALID_PAYLOAD',
    message: 'Unexpected Photos picker response payload',
  );
}

/// Platform native Photos library video picker.
///
/// Uses `PHPickerViewController` on iOS/iPadOS (never falls back to the Files
/// picker) and delegates to [platformMediaPicker] on non-iOS platforms.
Future<PickedLocalFiles?> platformGalleryPicker({
  bool allowMultiple = true,
  MethodChannel? iosChannel,
  bool? isIOSOverride,
}) async {
  if (isIOSOverride ?? Platform.isIOS) {
    return invokeIosPickGalleryVideos(
      allowMultiple: allowMultiple,
      channel: iosChannel,
    );
  }
  return platformMediaPicker(
    mediaType: 'video',
    allowMultiple: allowMultiple,
  );
}

/// Platform native directory picker for non-recursive series folder scan.
///
/// iOS uses `UIDocumentPickerViewController` via `SecurityBookmarkPlugin`
/// because `file_selector_ios` does not implement `getDirectoryPath`.
Future<String?> platformFolderPicker({
  MethodChannel? iosChannel,
  bool? isIOSOverride,
}) async {
  final isIOS = isIOSOverride ?? Platform.isIOS;
  if (isIOS) {
    try {
      return await (iosChannel ?? iosSecurityBookmarkChannel)
          .invokeMethod<String>('pickDirectory');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
  if (Platform.isWindows) {
    final res = await invokeWindowsPickDirectory();
    if (res.handled) return res.path;
  }
  return getDirectoryPath();
}
