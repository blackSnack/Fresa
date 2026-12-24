import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import 'echo_database.dart';

/// Content-Addressed Storage pool persisting deduplicated binary assets
/// (stripped M4A clip audio & JPEG thumbnails) indexed by SHA-256 `ref_count`.
final class CasAssetStore {
  CasAssetStore({
    required this.db,
    this.rootDir,
    bool? persistFiles,
  }) : persistFiles = persistFiles ?? (rootDir != null);

  final EchoDatabase db;
  final Directory? rootDir;
  final bool persistFiles;
  final Map<String, Uint8List> _memoryBlobs = <String, Uint8List>{};

  /// Stores [bytes] addressed by SHA-256, deduplicating identical payloads and
  /// incrementing `asset_blobs.ref_count` atomically.
  Future<Result<AssetBlob, EchoError>> putBytes({
    required Uint8List bytes,
    required String mimeType,
    required String extension,
  }) async {
    try {
      final hash = sha256.convert(bytes).toString();
      final cleanExt = extension.startsWith('.')
          ? extension.substring(1).toLowerCase()
          : extension.toLowerCase();
      final relPath = 'PersistentAssets/${hash.substring(0, 2)}/$hash.$cleanExt';

      final existing = await (db.select(db.assetBlobs)
            ..where((t) => t.sha256.equals(hash)))
          .getSingleOrNull();

      if (existing != null) {
        if (persistFiles && rootDir != null) {
          final file = File('${rootDir!.path}/${existing.localRelPath}');
          if (!file.existsSync()) {
            file.parent.createSync(recursive: true);
            file.writeAsBytesSync(bytes, flush: true);
          }
        } else {
          _memoryBlobs[hash] = bytes;
        }
        final nextRef = existing.refCount + 1;
        await (db.update(db.assetBlobs)..where((t) => t.sha256.equals(hash)))
            .write(AssetBlobsCompanion(refCount: Value(nextRef)));
        final updated = await (db.select(db.assetBlobs)
              ..where((t) => t.sha256.equals(hash)))
            .getSingle();
        return Ok<AssetBlob, EchoError>(updated);
      }

      if (persistFiles && rootDir != null) {
        final file = File('${rootDir!.path}/$relPath');
        file.parent.createSync(recursive: true);
        file.writeAsBytesSync(bytes, flush: true);
      } else {
        _memoryBlobs[hash] = bytes;
      }

      await db.into(db.assetBlobs).insert(
            AssetBlobsCompanion.insert(
              sha256: hash,
              mimeType: mimeType,
              byteSize: bytes.length,
              localRelPath: relPath,
              refCount: const Value(1),
            ),
          );

      final created = await (db.select(db.assetBlobs)
            ..where((t) => t.sha256.equals(hash)))
          .getSingle();
      return Ok<AssetBlob, EchoError>(created);
    } catch (e) {
      return Err<AssetBlob, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to store CAS asset blob',
          cause: e,
        ),
      );
    }
  }

  /// Decrements reference count for [sha256Hash] and garbage-collects physical
  /// storage once `ref_count` drops to 0.
  Future<Result<int, EchoError>> releaseRef(String sha256Hash) async {
    try {
      final existing = await (db.select(db.assetBlobs)
            ..where((t) => t.sha256.equals(sha256Hash)))
          .getSingleOrNull();
      if (existing == null) return const Ok<int, EchoError>(0);

      final next = existing.refCount - 1;
      if (next <= 0) {
        await (db.delete(db.assetBlobs)
              ..where((t) => t.sha256.equals(sha256Hash)))
            .go();
        if (persistFiles && rootDir != null) {
          final file = File('${rootDir!.path}/${existing.localRelPath}');
          if (await file.exists()) await file.delete();
        }
        _memoryBlobs.remove(sha256Hash);
        return const Ok<int, EchoError>(0);
      }

      await (db.update(db.assetBlobs)
            ..where((t) => t.sha256.equals(sha256Hash)))
          .write(AssetBlobsCompanion(refCount: Value(next)));
      return Ok<int, EchoError>(next);
    } catch (e) {
      return Err<int, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to release CAS asset ref',
          cause: e,
        ),
      );
    }
  }

  Future<Uint8List?> readBytes(String sha256Hash) async {
    final existing = await (db.select(db.assetBlobs)
          ..where((t) => t.sha256.equals(sha256Hash)))
        .getSingleOrNull();
    if (existing == null) return null;
    if (persistFiles && rootDir != null) {
      final file = File('${rootDir!.path}/${existing.localRelPath}');
      if (file.existsSync()) return file.readAsBytesSync();
    }
    return _memoryBlobs[sha256Hash];
  }
}
