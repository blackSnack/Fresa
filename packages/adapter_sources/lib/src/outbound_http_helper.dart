import 'dart:async';
import 'dart:io' show InternetAddress;

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:http/http.dart' as http;

/// Shared HTTP sender enforcing [OutboundUrlPolicy] on the initial request and
/// every redirect hop (`followRedirects = false`).
///
/// When [sameOriginOnly] is true (e.g., WebDAV carrying Basic Auth), any
/// redirect changing scheme, host, or port fails closed with
/// [EchoErrorCode.authFailed] so credentials never leak cross-origin.
Future<Result<({http.StreamedResponse response, Uri finalUri}), EchoError>>
    sendWithOutboundPolicy({
  required http.Client client,
  required String method,
  required Uri startUri,
  required bool allowPrivateNetwork,
  required Duration requestTimeout,
  Map<String, String> headers = const <String, String>{},
  String? textBody,
  bool sameOriginOnly = false,
  int maxRedirects = 5,
  Future<List<InternetAddress>> Function(String host)? dnsLookup,
  CancelToken? cancelToken,
  String cancelMessage = '请求已取消',
  String tooManyRedirectsMessage = '重定向次数过多',
}) async {
  if (cancelToken?.isCancelled ?? false) {
    return Err(EchoError(code: EchoErrorCode.cancelled, message: cancelMessage));
  }

  var currentUri = startUri;
  for (var hop = 0; hop <= maxRedirects; hop++) {
    final policyRes = await OutboundUrlPolicy.resolveAndValidate(
      currentUri,
      allowPrivateNetwork: allowPrivateNetwork,
      lookup: dnsLookup,
    );
    if (policyRes.isErr) {
      return Err(policyRes.errorOrNull!);
    }
    currentUri = policyRes.valueOrNull!;

    final req = http.Request(method, currentUri)
      ..followRedirects = false
      ..headers.addAll(headers);
    if (textBody != null) {
      req.body = textBody;
    }

    final streamed = await client.send(req).timeout(requestTimeout);
    if (cancelToken?.isCancelled ?? false) {
      await streamed.stream.drain<void>().catchError((_) {});
      return Err(
        EchoError(code: EchoErrorCode.cancelled, message: cancelMessage),
      );
    }

    if (streamed.statusCode >= 300 && streamed.statusCode < 400) {
      await streamed.stream.drain<void>().catchError((_) {});
      final loc = streamed.headers['location']?.trim();
      if (loc == null || loc.isEmpty) {
        return Err(
          EchoError(
            code: EchoErrorCode.networkError,
            message: '重定向缺少目标地址 (HTTP ${streamed.statusCode})',
          ),
        );
      }
      if (hop == maxRedirects) {
        return Err(
          EchoError(
            code: EchoErrorCode.networkError,
            message: tooManyRedirectsMessage,
          ),
        );
      }
      final resolved = currentUri.resolve(loc);
      if (sameOriginOnly &&
          (resolved.scheme != currentUri.scheme ||
              resolved.host != currentUri.host ||
              resolved.port != currentUri.port)) {
        return const Err(
          EchoError(
            code: EchoErrorCode.authFailed,
            message: '已阻止跨源重定向携带凭据',
          ),
        );
      }
      final nextRes = validateHttpUrl(resolved.toString());
      if (nextRes.isErr) {
        return Err(nextRes.errorOrNull!);
      }
      currentUri = nextRes.valueOrNull!;
      continue;
    }

    return Ok((response: streamed, finalUri: currentUri));
  }

  return Err(
    EchoError(
      code: EchoErrorCode.networkError,
      message: tooManyRedirectsMessage,
    ),
  );
}
