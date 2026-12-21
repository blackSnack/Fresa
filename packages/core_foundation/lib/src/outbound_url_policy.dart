import 'dart:io';

import 'result.dart';

/// Unified outbound HTTP/HTTPS URL validator enforcing SSRF boundaries.
///
/// By default, only public `http`/`https` hosts are permitted; loopback,
/// RFC 1918 private networks, link-local / cloud metadata IPs, and IPv6 ULA/
/// loopback addresses are denied unless [allowPrivateNetwork] is explicitly
/// enabled for user-confirmed LAN endpoints (e.g., SMB/WebDAV/self-hosted LAN).
final class OutboundUrlPolicy {
  const OutboundUrlPolicy._();

  static const Set<String> _blockedHostnames = <String>{
    'localhost',
    'localhost.localdomain',
    'ip6-localhost',
    'ip6-loopback',
    'metadata.google.internal',
    'metadata.goog',
  };

  /// Validates [uri] synchronously without DNS resolution.
  static Result<Uri, EchoError> validate(
    Uri uri, {
    bool allowPrivateNetwork = false,
  }) {
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      return const Err<Uri, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '仅支持 http:// 或 https:// 地址',
        ),
      );
    }
    final host = uri.host.trim().toLowerCase();
    if (host.isEmpty) {
      return const Err<Uri, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '服务地址缺少有效主机名',
        ),
      );
    }
    if (!allowPrivateNetwork) {
      if (_blockedHostnames.contains(host) ||
          host.endsWith('.localhost') ||
          host.endsWith('.local') ||
          host.endsWith('.internal')) {
        return Err<Uri, EchoError>(
          EchoError(
            code: EchoErrorCode.permissionDenied,
            message: '已拦截内网或本机地址（$host）；如需访问局域网服务请明确开启允许内网访问',
          ),
        );
      }
      final parsedIp = InternetAddress.tryParse(_stripIpv6Brackets(host));
      if (parsedIp != null && isPrivateOrRestrictedAddress(parsedIp)) {
        return Err<Uri, EchoError>(
          EchoError(
            code: EchoErrorCode.permissionDenied,
            message: '已拦截私有或受限网段地址（$host）',
          ),
        );
      }
    }
    return Ok<Uri, EchoError>(uri);
  }

  /// Validates [uri] including DNS resolution to guard against DNS rebinding
  /// onto loopback/private/cloud-metadata IPs.
  static Future<Result<Uri, EchoError>> resolveAndValidate(
    Uri uri, {
    bool allowPrivateNetwork = false,
    Future<List<InternetAddress>> Function(String host)? lookup,
  }) async {
    final syncCheck = validate(uri, allowPrivateNetwork: allowPrivateNetwork);
    if (syncCheck.isErr || allowPrivateNetwork) return syncCheck;

    final host = _stripIpv6Brackets(uri.host.trim().toLowerCase());
    if (InternetAddress.tryParse(host) != null) {
      return syncCheck;
    }

    try {
      final addresses = await (lookup ?? InternetAddress.lookup)(host);
      for (final addr in addresses) {
        if (isPrivateOrRestrictedAddress(addr)) {
          return Err<Uri, EchoError>(
            EchoError(
              code: EchoErrorCode.permissionDenied,
              message: '域名解析指向受限内网地址（${addr.address}），已拒绝连接',
            ),
          );
        }
      }
      return Ok<Uri, EchoError>(uri);
    } catch (_) {
      // Let the HTTP layer report standard DNS/network failures cleanly.
      return Ok<Uri, EchoError>(uri);
    }
  }

  /// Returns `true` if [address] is loopback, link-local, metadata, RFC 1918
  /// private, CGNAT, multicast, unspecified, or IPv6 ULA/mapped-private.
  static bool isPrivateOrRestrictedAddress(InternetAddress address) {
    final raw = address.rawAddress;
    if (address.type == InternetAddressType.IPv4 && raw.length == 4) {
      return _isPrivateIpv4(raw[0], raw[1], raw[2], raw[3]);
    }
    if (address.type == InternetAddressType.IPv6 && raw.length == 16) {
      // Unspecified (::) or Loopback (::1)
      var allZeroPrefix = true;
      for (var i = 0; i < 15; i++) {
        if (raw[i] != 0) {
          allZeroPrefix = false;
          break;
        }
      }
      if (allZeroPrefix && (raw[15] == 0 || raw[15] == 1)) return true;

      // IPv4-mapped IPv6 (::ffff:a.b.c.d)
      var isMappedV4 = true;
      for (var i = 0; i < 10; i++) {
        if (raw[i] != 0) {
          isMappedV4 = false;
          break;
        }
      }
      if (isMappedV4 && raw[10] == 0xff && raw[11] == 0xff) {
        return _isPrivateIpv4(raw[12], raw[13], raw[14], raw[15]);
      }

      // Unique Local Addresses (fc00::/7)
      if ((raw[0] & 0xfe) == 0xfc) return true;
      // Link-local (fe80::/10)
      if (raw[0] == 0xfe && (raw[1] & 0xc0) == 0x80) return true;
      // Multicast (ff00::/8)
      if (raw[0] == 0xff) return true;
    }
    return false;
  }

  static bool _isPrivateIpv4(int a, int b, int c, int d) {
    if (a == 0) return true; // 0.0.0.0/8
    if (a == 10) return true; // 10.0.0.0/8
    if (a == 127) return true; // 127.0.0.0/8 loopback
    if (a == 169 && b == 254) return true; // 169.254.0.0/16 link-local & cloud metadata
    if (a == 172 && b >= 16 && b <= 31) return true; // 172.16.0.0/12
    if (a == 192 && b == 168) return true; // 192.168.0.0/16
    if (a == 100 && b >= 64 && b <= 127) return true; // 100.64.0.0/10 CGNAT
    if (a >= 224) return true; // Multicast & reserved
    return false;
  }

  static String _stripIpv6Brackets(String host) {
    if (host.startsWith('[') && host.endsWith(']') && host.length > 2) {
      return host.substring(1, host.length - 1);
    }
    return host;
  }
}
