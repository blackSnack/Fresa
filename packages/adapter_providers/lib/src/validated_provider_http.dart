import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:http/http.dart' as http;

/// DNS lookup seam matching [OutboundUrlPolicy.resolveAndValidate].
typedef ProviderDnsLookup = Future<List<InternetAddress>> Function(String host);

/// Shared HTTP helper for content provider adapters enforcing
/// [OutboundUrlPolicy], per-hop redirect validation, response byte caps, and
/// [CancelToken].
final class ValidatedProviderHttp {
  const ValidatedProviderHttp._();

  static const int defaultMaxBytes = 5 * 1024 * 1024;
  static const int maxRedirects = 5;

  static const Set<String> _sensitiveRedirectHeaders = <String>{
    'authorization',
    'api-key',
    'x-api-key',
    'cookie',
    'proxy-authorization',
  };

  static bool _sameOrigin(Uri a, Uri b) {
    int effectivePort(Uri u) {
      if (u.hasPort) return u.port;
      return u.scheme.toLowerCase() == 'https' ? 443 : 80;
    }

    return a.scheme.toLowerCase() == b.scheme.toLowerCase() &&
        a.host.toLowerCase() == b.host.toLowerCase() &&
        effectivePort(a) == effectivePort(b);
  }

  static void _discardStream(Stream<List<int>> stream) {
    unawaited(stream.listen((_) {}, onError: (_) {}).cancel());
  }

  static Future<
      Result<({int statusCode, Uint8List body, Map<String, String> headers}),
          EchoError>> send({
    required http.Client client,
    required String method,
    required Uri uri,
    Map<String, String> headers = const <String, String>{},
    String? body,
    bool allowPrivateNetwork = false,
    int maxBytes = defaultMaxBytes,
    Duration timeout = const Duration(seconds: 10),
    CancelToken? cancelToken,
    ProviderDnsLookup? dnsLookup,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err(
        EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
      );
    }

    var currentUri = uri;
    var currentMethod = method;
    var currentBody = body;
    var currentHeaders = Map<String, String>.of(headers);

    for (var hop = 0; hop <= maxRedirects; hop++) {
      if (cancelToken?.isCancelled ?? false) {
        return const Err(
          EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
        );
      }

      final check = await OutboundUrlPolicy.resolveAndValidate(
        currentUri,
        allowPrivateNetwork: allowPrivateNetwork,
        lookup: dnsLookup,
      );
      if (check.isErr) {
        return Err(check.errorOrNull!);
      }
      if (cancelToken?.isCancelled ?? false) {
        return const Err(
          EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
        );
      }

      try {
        final req = http.Request(currentMethod, currentUri)
          ..followRedirects = false
          ..headers.addAll(currentHeaders);
        if (currentBody != null) {
          req.body = currentBody;
        }
        final sendRes = await _awaitSendWithCancel(
          client.send(req),
          timeout: timeout,
          host: currentUri.host,
          cancelToken: cancelToken,
        );
        if (sendRes.isErr) {
          return Err(sendRes.errorOrNull!);
        }
        final streamed = sendRes.valueOrNull!;

        if (cancelToken?.isCancelled ?? false) {
          _discardStream(streamed.stream);
          return const Err(
            EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
          );
        }

        if (streamed.statusCode >= 300 &&
            streamed.statusCode < 400 &&
            streamed.headers['location'] != null) {
          _discardStream(streamed.stream);
          final nextUri = currentUri.resolve(streamed.headers['location']!);
          if (!_sameOrigin(currentUri, nextUri)) {
            currentHeaders = Map<String, String>.fromEntries(
              currentHeaders.entries.where(
                (e) => !_sensitiveRedirectHeaders.contains(e.key.toLowerCase()),
              ),
            );
          }
          if (streamed.statusCode == 303 ||
              streamed.statusCode == 301 ||
              streamed.statusCode == 302) {
            currentMethod = 'GET';
            currentBody = null;
          }
          currentUri = nextUri;
          continue;
        }

        final declaredLen =
            int.tryParse(streamed.headers['content-length'] ?? '');
        if (declaredLen != null && declaredLen > maxBytes) {
          _discardStream(streamed.stream);
          return Err(
            EchoError(
              code: EchoErrorCode.invalidInput,
              message: '响应体积超过 ${(maxBytes / (1024 * 1024)).round()}MB 上限',
            ),
          );
        }

        final buffer = BytesBuilder(copy: false);
        var received = 0;
        final bodyCompleter = Completer<Result<Uint8List, EchoError>>();
        StreamSubscription<List<int>>? sub;
        Timer? bodyTimer;
        void Function()? cancelListener;
        void finish(Result<Uint8List, EchoError> result) {
          if (bodyCompleter.isCompleted) return;
          bodyTimer?.cancel();
          if (cancelListener != null) {
            cancelToken?.removeListener(cancelListener);
          }
          if (sub != null) {
            unawaited(sub.cancel());
          }
          bodyCompleter.complete(result);
        }

        sub = streamed.stream.listen(
          (chunk) {
            if (bodyCompleter.isCompleted) return;
            if (cancelToken?.isCancelled ?? false) {
              finish(
                const Err(
                  EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
                ),
              );
              return;
            }
            received += chunk.length;
            if (received > maxBytes) {
              finish(
                Err(
                  EchoError(
                    code: EchoErrorCode.invalidInput,
                    message:
                        '响应体积超过 ${(maxBytes / (1024 * 1024)).round()}MB 上限',
                  ),
                ),
              );
              return;
            }
            buffer.add(chunk);
          },
          onError: (Object err) {
            if (cancelToken?.isCancelled ?? false) {
              finish(
                const Err(
                  EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
                ),
              );
              return;
            }
            finish(
              Err(
                EchoError(
                  code: EchoErrorCode.networkError,
                  message: '请求服务失败（${currentUri.host}）',
                  cause: err.runtimeType.toString(),
                ),
              ),
            );
          },
          onDone: () {
            if (cancelToken?.isCancelled ?? false) {
              finish(
                const Err(
                  EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
                ),
              );
              return;
            }
            finish(Ok(buffer.takeBytes()));
          },
          cancelOnError: true,
        );
        if (cancelToken != null && !bodyCompleter.isCompleted) {
          cancelListener = () {
            finish(
              const Err(
                EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
              ),
            );
          };
          cancelToken.addListener(cancelListener);
        }
        if (!bodyCompleter.isCompleted) {
          bodyTimer = Timer(timeout, () {
            finish(
              Err(
                EchoError(
                  code: EchoErrorCode.networkError,
                  message: '请求服务超时（${currentUri.host}）',
                ),
              ),
            );
          });
        }
        final bodyRes = await bodyCompleter.future;
        if (bodyRes.isErr) {
          return Err(bodyRes.errorOrNull!);
        }

        return Ok(
          (
            statusCode: streamed.statusCode,
            body: bodyRes.valueOrNull!,
            headers: streamed.headers,
          ),
        );
      } catch (e) {
        if (cancelToken?.isCancelled ?? false) {
          return const Err(
            EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
          );
        }
        return Err(
          EchoError(
            code: EchoErrorCode.networkError,
            message: '请求服务失败（${currentUri.host}）',
            cause: e.runtimeType.toString(),
          ),
        );
      }
    }

    return const Err(
      EchoError(
        code: EchoErrorCode.networkError,
        message: '重定向次数过多，已中止请求',
      ),
    );
  }

  static Future<Result<http.StreamedResponse, EchoError>> _awaitSendWithCancel(
    Future<http.StreamedResponse> future, {
    required Duration timeout,
    required String host,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      unawaited(
        future.then(
          (resp) => _discardStream(resp.stream),
          onError: (_) {},
        ),
      );
      return const Err(
        EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
      );
    }

    final completer = Completer<Result<http.StreamedResponse, EchoError>>();
    Timer? timer;
    void Function()? cancelListener;

    void finish(Result<http.StreamedResponse, EchoError> result) {
      if (completer.isCompleted) return;
      timer?.cancel();
      if (cancelListener != null) {
        cancelToken?.removeListener(cancelListener);
      }
      completer.complete(result);
    }

    if (cancelToken != null) {
      cancelListener = () {
        finish(
          const Err(
            EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
          ),
        );
      };
      cancelToken.addListener(cancelListener);
    }

    if (!completer.isCompleted) {
      timer = Timer(timeout, () {
        finish(
          Err(
            EchoError(
              code: EchoErrorCode.networkError,
              message: '请求服务超时（$host）',
            ),
          ),
        );
      });
    }

    unawaited(
      future.then(
        (resp) {
          if (completer.isCompleted) {
            _discardStream(resp.stream);
            return;
          }
          finish(Ok(resp));
        },
        onError: (Object err) {
          if (cancelToken?.isCancelled ?? false) {
            finish(
              const Err(
                EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
              ),
            );
            return;
          }
          finish(
            Err(
              EchoError(
                code: EchoErrorCode.networkError,
                message: '请求服务失败（$host）',
                cause: err.runtimeType.toString(),
              ),
            ),
          );
        },
      ),
    );

    return completer.future;
  }
}
