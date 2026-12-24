import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

import 'vfs_models.dart';

/// Pluggable low-level SMB transport contract separating protocol I/O from
/// concrete SMB adapters in `adapter_sources`.
abstract interface class SmbTransport {
  Future<Result<void, EchoError>> probe(
    SmbEndpoint endpoint, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  });

  Future<Result<List<VfsEntry>, EchoError>> list(
    SmbEndpoint endpoint,
    String dirPath, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  });

  Future<Result<VfsByteSlice, EchoError>> readRange(
    SmbEndpoint endpoint,
    String remotePath, {
    required int offset,
    required int length,
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  });

  Future<Result<Uint8List, EchoError>> readFile(
    SmbEndpoint endpoint,
    String remotePath, {
    required int maxBytes,
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  });
}
