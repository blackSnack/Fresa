import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_sync/engine_sync.dart';
import 'package:test/test.dart';

final class _StubMediaChannel implements PeerMediaChannel {
  @override
  String get channelId => 'stub-lan-media';

  @override
  Stream<Result<PeerMediaStreamChunk, EchoError>> streamMediaBytes(
    PeerMediaStreamRequest request, {
    required CancelToken cancelToken,
  }) async* {
    if (cancelToken.isCancelled) {
      yield const Err<PeerMediaStreamChunk, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: 'cancelled'),
      );
      return;
    }
    yield Ok<PeerMediaStreamChunk, EchoError>(
      PeerMediaStreamChunk(
        requestId: request.requestId,
        offsetBytes: request.startByte,
        bytes: Uint8List.fromList(<int>[1, 2, 3]),
        isLast: true,
        totalBytes: 3,
      ),
    );
  }

  @override
  TaskHandle<PeerMediaTransferReceipt> pullMediaFile(
    PeerMediaStreamRequest request,
  ) {
    final token = CancelToken();
    return TaskHandle<PeerMediaTransferReceipt>(
      cancelToken: token,
      progress: Stream<TaskProgress>.value(
        const TaskProgress(completed: 100, total: 100, isDone: true),
      ),
      result: Future<Result<PeerMediaTransferReceipt, EchoError>>.value(
        Ok<PeerMediaTransferReceipt, EchoError>(
          PeerMediaTransferReceipt(
            requestId: request.requestId,
            mediaId: request.mediaId,
            originLibraryId: request.originLibraryId,
            bytesTransferred: 3,
            sha256Hex: 'abc',
          ),
        ),
      ),
    );
  }
}

final class _StubEvidencePort implements LearningEvidenceReadPort {
  @override
  Future<Result<LearningEvidenceSnapshot, EchoError>> readEvidenceSnapshot(
    LearningEvidenceQuery query, {
    required CancelToken cancelToken,
  }) async {
    return Ok<LearningEvidenceSnapshot, EchoError>(
      LearningEvidenceSnapshot(
        libraryId: query.libraryId,
        generatedAtMs: 1234,
        entries: <LearningEvidenceEntry>[
          LearningEvidenceEntry(
            evidenceId: 'ev-1',
            libraryId: query.libraryId,
            kind: 'flashcard_review',
            occurredAtMs: 1000,
            summaryAttributes: const <String, Object?>{'rating': 'easy'},
          ),
        ],
      ),
    );
  }
}

void main() {
  group('engine_sync frozen Stage 3 seams (#123 §4, #157)', () {
    test('PeerMediaChannel carries originLibraryId, Cancellation, and stays separate from RPC/sync planes', () async {
      final channel = _StubMediaChannel();
      const request = PeerMediaStreamRequest(
        requestId: 'mreq-1',
        hostDeviceId: 'pc-1',
        mediaId: 'media-1',
        originLibraryId: StudyLibraryId.en,
      );

      final chunks = await channel
          .streamMediaBytes(request, cancelToken: CancelToken())
          .toList();
      expect(chunks, hasLength(1));
      expect(chunks.single.valueOrNull?.isLast, isTrue);

      final handle = channel.pullMediaFile(request);
      final receipt = await handle.result;
      expect(receipt.valueOrNull?.originLibraryId, StudyLibraryId.en);
      expect(channel is! PeerRpcChannel, isTrue);
      expect(channel is! SyncRelayTransport, isTrue);
    });

    test('LearningEvidenceReadPort returns explicit library-scoped read-only snapshot', () async {
      final port = _StubEvidencePort();
      final res = await port.readEvidenceSnapshot(
        const LearningEvidenceQuery(libraryId: StudyLibraryId.ja),
        cancelToken: CancelToken(),
      );
      expect(res.isOk, isTrue);
      expect(res.valueOrNull?.libraryId, StudyLibraryId.ja);
      expect(res.valueOrNull?.entries.single.kind, 'flashcard_review');
    });
  });
}
