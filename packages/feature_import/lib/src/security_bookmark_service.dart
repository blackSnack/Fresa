import 'dart:io';

/// Zero-copy platform file reference seam (Windows direct paths & iOS
/// Security-Scoped Bookmarks without copying large videos into app sandbox).
abstract interface class SecurityBookmarkService {
  Future<String> createBookmark(String rawPath);
  Future<String> resolvePath(String storedReference);
  Future<bool> exists(String storedReference);
}

/// Default local path zero-copy service storing canonical file paths directly.
final class LocalPathBookmarkService implements SecurityBookmarkService {
  const LocalPathBookmarkService();

  @override
  Future<String> createBookmark(String rawPath) async => rawPath;

  @override
  Future<String> resolvePath(String storedReference) async => storedReference;

  @override
  Future<bool> exists(String storedReference) => File(storedReference).exists();
}
