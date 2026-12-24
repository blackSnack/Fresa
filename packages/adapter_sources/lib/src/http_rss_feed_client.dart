import 'dart:async';
import 'dart:convert';
import 'dart:io' show InternetAddress;

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:http/http.dart' as http;

import 'outbound_http_helper.dart';
import 'rss_feed_parser.dart';

/// HTTP/HTTPS implementation of [RssFeedClient] enforcing [OutboundUrlPolicy]
/// on the initial URL and every redirect hop.
final class HttpRssFeedClient implements RssFeedClient {
  HttpRssFeedClient({
    http.Client? httpClient,
    this.allowPrivateNetwork = false,
    this.maxFeedBytes = 10 * 1024 * 1024,
    this.maxRedirects = 5,
    this.requestTimeout = const Duration(seconds: 12),
    this.dnsLookup,
  })  : _client = httpClient ?? http.Client(),
        _ownsClient = httpClient == null;

  final http.Client _client;
  final bool _ownsClient;
  final bool allowPrivateNetwork;
  final int maxFeedBytes;
  final int maxRedirects;
  final Duration requestTimeout;
  final Future<List<InternetAddress>> Function(String host)? dnsLookup;

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }

  @override
  Future<Result<ParsedPodcastFeed, EchoError>> fetchFeed(
    String feedUrl, {
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<ParsedPodcastFeed, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
      );
    }

    final urlRes = validateHttpUrl(feedUrl);
    if (urlRes.isErr) {
      return Err<ParsedPodcastFeed, EchoError>(urlRes.errorOrNull!);
    }

    try {
      final sendRes = await sendWithOutboundPolicy(
        client: _client,
        method: 'GET',
        startUri: urlRes.valueOrNull!,
        allowPrivateNetwork: allowPrivateNetwork,
        requestTimeout: requestTimeout,
        maxRedirects: maxRedirects,
        dnsLookup: dnsLookup,
        cancelToken: cancelToken,
        tooManyRedirectsMessage: '播客订阅源重定向次数过多',
      );
      if (sendRes.isErr) {
        return Err<ParsedPodcastFeed, EchoError>(sendRes.errorOrNull!);
      }

      final streamed = sendRes.valueOrNull!.response;
      final finalUri = sendRes.valueOrNull!.finalUri;

      if (streamed.statusCode == 404) {
        await streamed.stream.drain<void>().catchError((_) {});
        return const Err<ParsedPodcastFeed, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: '播客订阅地址返回 404'),
        );
      }
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        await streamed.stream.drain<void>().catchError((_) {});
        return Err<ParsedPodcastFeed, EchoError>(
          EchoError(
            code: EchoErrorCode.networkError,
            message: '获取播客订阅源失败 (HTTP ${streamed.statusCode})',
          ),
        );
      }

      final bytes = <int>[];
      await for (final chunk in streamed.stream) {
        if (cancelToken?.isCancelled ?? false) {
          return const Err<ParsedPodcastFeed, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
          );
        }
        bytes.addAll(chunk);
        if (bytes.length > maxFeedBytes) {
          return const Err<ParsedPodcastFeed, EchoError>(
            EchoError(
              code: EchoErrorCode.invalidInput,
              message: '订阅源 XML 体积过大',
            ),
          );
        }
      }

      return RssFeedParser.parse(
        utf8.decode(bytes, allowMalformed: true),
        baseUri: finalUri,
      );
    } on TimeoutException {
      return const Err<ParsedPodcastFeed, EchoError>(
        EchoError(code: EchoErrorCode.networkError, message: '请求播客订阅源超时'),
      );
    } catch (e) {
      return Err<ParsedPodcastFeed, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '请求播客订阅源失败',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }
}
