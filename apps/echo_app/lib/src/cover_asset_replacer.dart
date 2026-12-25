import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';

/// Persists new cover bytes for [containerId] and atomically swaps its
/// `asset_blob_refs` ownership inside the Study Library's asset ledger so the
/// previous unshared cover reference is released and reclaimed asynchronously.
///
/// Returns `Ok(null)` when [containerId] is not yet present in the split
/// study library (e.g. transitional in-memory DB fixtures).
Future<Result<String?, EchoError>> replaceContainerCoverWithLedger({
  required StudyLibraryId libraryId,
  required String containerId,
  required Uint8List bytes,
  required String mimeType,
  required String extension,
  required AssetLedgerPort assetLedger,
  required ContainerAndGroupPort containers,
}) async {
  final existingRes = await containers.getContainer(libraryId, containerId);
  if (existingRes.isErr) {
    return Err<String?, EchoError>(existingRes.errorOrNull!);
  }
  final existing = existingRes.valueOrNull;
  if (existing == null) {
    return const Ok<String?, EchoError>(null);
  }
  final previousSha = existing.coverBlobHash?.trim().toLowerCase();

  final putRes = await assetLedger.putAssetBytes(
    libraryId,
    bytes: bytes,
    mimeType: mimeType,
    extension: extension,
    ownerKind: AssetOwnerKind.container,
    ownerId: containerId,
  );
  if (putRes.isErr) {
    return Err<String?, EchoError>(putRes.errorOrNull!);
  }
  final nextSha = putRes.valueOrNull!.sha256;

  final updateRes = await containers.updateContainerCover(
    libraryId,
    containerId,
    nextSha,
  );
  if (updateRes.isErr) {
    if (nextSha != previousSha) {
      final refRes = AssetBlobRef.create(
        libraryId: libraryId,
        blobSha256: nextSha,
        ownerKind: AssetOwnerKind.container,
        ownerId: containerId,
      );
      if (refRes.isOk) {
        await assetLedger.releaseAssetRef(libraryId, refRes.valueOrNull!);
      }
    }
    return Err<String?, EchoError>(updateRes.errorOrNull!);
  }
  return Ok<String?, EchoError>(nextSha);
}
