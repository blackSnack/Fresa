import 'package:core_foundation/core_foundation.dart';

/// Metadata extracted when probing an online direct media / HLS URL.
final class StreamProbeResult {
  const StreamProbeResult({
    required this.canonicalUri,
    required this.title,
    required this.mediaType,
    required this.isHls,
    required this.supportsRange,
    this.contentType,
    this.contentLength,
  });

  final Uri canonicalUri;
  final String title;
  final String mediaType;
  final bool isHls;
  final bool supportsRange;
  final String? contentType;
  final int? contentLength;
}

/// Pure port for probing `.m3u8` / `.mp4` / audio direct URLs.
abstract interface class StreamUrlValidator {
  Future<Result<StreamProbeResult, EchoError>> validate(
    String rawUrl, {
    CancelToken? cancelToken,
  });
}
