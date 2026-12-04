import 'dart:convert';

import 'package:xray_profile_parser/url/url.dart';

/// Shadowsocks links with plain or base64-encoded method/password values.
class ShadowSocksURL extends FlutterVlessURL {
  /// Parses a lowercase `ss://` link, including legacy full-base64 authorities.
  ///
  /// Optional query parameters populate transport/TLS settings. Invalid URI or
  /// scheme throws [ArgumentError]. Final cipher and transport support are
  /// validated by the selected native Core.
  ShadowSocksURL({required super.url}) {
    if (!url.startsWith('ss://')) {
      throw ArgumentError('url is invalid');
    }
    final temp = Uri.tryParse(normalizeShareLink(url));
    if (temp == null) {
      throw ArgumentError('url is invalid');
    }
    uri = temp;
    _address = uri.host;
    _port = uri.hasPort ? uri.port : null;

    if (uri.userInfo.isNotEmpty) {
      _parseMethodPassword(_decodeUserInfo(uri.userInfo));
    } else {
      _parseLegacyFullBase64();
    }

    // Fail loudly instead of emitting an outbound with an empty server or a
    // silently defaulted "none" cipher, which only fails later in the Core.
    if (address.isEmpty) {
      throw ArgumentError('Shadowsocks link has no server address');
    }
    if (!_credentialsParsed) {
      throw ArgumentError('Shadowsocks method/password could not be decoded');
    }

    if (uri.queryParameters.isNotEmpty) {
      var sni = super.populateTransportSettings(
        transport: uri.queryParameters['type'] ?? "tcp",
        headerType: uri.queryParameters['headerType'],
        host: uri.queryParameters["host"],
        path: uri.queryParameters["path"],
        seed: uri.queryParameters["seed"],
        quicSecurity: uri.queryParameters["quicSecurity"],
        key: uri.queryParameters["key"],
        mode: uri.queryParameters["mode"],
        serviceName: uri.queryParameters["serviceName"],
        extra: uri.queryParameters["extra"],
      );
      super.populateTlsSettings(
        streamSecurity: uri.queryParameters['security'] ?? '',
        allowInsecure: allowInsecure,
        sni: uri.queryParameters["sni"] ?? sni,
        fingerprint: streamSettingsBuilder.tlsFingerprint,
        alpns: uri.queryParameters['alpn'],
        publicKey: null,
        shortId: null,
        spiderX: null,
        pinnedPeerCertSha256: uri.queryParameters["pcs"] ??
            uri.queryParameters["pinnedPeerCertSha256"],
        verifyPeerCertByName: uri.queryParameters["vcn"] ??
            uri.queryParameters["verifyPeerCertByName"],
      );
    }
  }

  @override
  String get address => stripIpv6Brackets(_address ?? uri.host);

  @override
  int get port => _port ?? (uri.hasPort ? uri.port : super.port);

  @override
  String get remark => Uri.decodeFull(uri.fragment.replaceAll('+', '%20'));

  /// Parsed source URI, including its credential-bearing authority and query.
  ///
  /// Do not log this value without redacting private fields.
  late final Uri uri;

  String? _address;

  int? _port;

  bool _credentialsParsed = false;

  /// Parsed Shadowsocks encryption method; defaults to `none` if not provided.
  String method = "none";

  /// Parsed Shadowsocks password, retained for outbound generation.
  ///
  /// This is a credential; do not include it in diagnostics or logs.
  String password = "";

  String _decodeUserInfo(String value) {
    final decoded = _tryDecodeBase64(value);
    if (decoded != null) {
      return decoded;
    }
    return Uri.decodeComponent(value);
  }

  String? _tryDecodeBase64(String value) {
    var raw = Uri.decodeComponent(value);
    if (raw.length % 4 > 0) {
      raw += "=" * (4 - raw.length % 4);
    }
    try {
      return utf8.decode(base64Decode(raw));
    } catch (_) {
      return null;
    }
  }

  void _parseMethodPassword(String value) {
    final separator = value.indexOf(':');
    if (separator <= 0) {
      return;
    }
    method = value.substring(0, separator);
    password = value.substring(separator + 1);
    _credentialsParsed = true;
  }

  void _parseLegacyFullBase64() {
    final fragmentStart = url.indexOf('#');
    final queryStart = url.indexOf('?');
    final end = [
      if (fragmentStart > -1) fragmentStart,
      if (queryStart > -1) queryStart,
    ].fold<int>(
        url.length, (current, index) => index < current ? index : current);
    final encoded = url.substring('ss://'.length, end);
    final decoded = _tryDecodeBase64(encoded);
    if (decoded == null) {
      return;
    }

    final authoritySeparator = decoded.lastIndexOf('@');
    if (authoritySeparator <= 0 || authoritySeparator == decoded.length - 1) {
      return;
    }
    _parseMethodPassword(decoded.substring(0, authoritySeparator));
    _parseHostPort(decoded.substring(authoritySeparator + 1));
  }

  void _parseHostPort(String value) {
    final bracketEnd = value.indexOf(']');
    if (value.startsWith('[') && bracketEnd > 0) {
      // `[IPv6]:port`; Xray expects the literal without brackets.
      _address = value.substring(1, bracketEnd);
      final rest = value.substring(bracketEnd + 1);
      if (rest.startsWith(':')) {
        _port = int.tryParse(rest.substring(1)) ?? _port;
      }
      return;
    }
    final portSeparator = value.lastIndexOf(':');
    if (portSeparator <= 0 || portSeparator == value.length - 1) {
      _address = value;
      return;
    }
    _address = value.substring(0, portSeparator);
    _port = int.tryParse(value.substring(portSeparator + 1)) ?? _port;
  }

  /// Rewrites a SIP002 link so that [Uri] can parse it like other clients do.
  ///
  /// Accepts raw (not percent-encoded) userinfo such as
  /// `2022-blake3-aes-128-gcm:AAAA/BBB==:CCCC==` whose `/`, `:` and `=`
  /// characters would otherwise end the URI authority, and unbracketed IPv6
  /// hosts (`ss://info@2001:db8::1:443`). Percent-encoded and base64 userinfo
  /// is decoded once and re-encoded, so already valid links parse unchanged.
  /// Legacy full-base64 links (no `@`) are returned as-is.
  static String normalizeShareLink(String url) {
    const scheme = 'ss://';
    if (!url.startsWith(scheme)) return url;
    final body = url.substring(scheme.length);
    final hash = body.indexOf('#');
    final main = hash >= 0 ? body.substring(0, hash) : body;
    final fragment = hash >= 0 ? body.substring(hash) : '';
    final query = main.indexOf('?');
    var at = (query >= 0 ? main.substring(0, query) : main).lastIndexOf('@');
    if (at < 0) at = main.lastIndexOf('@');
    if (at <= 0) return url;

    final rawUserInfo = main.substring(0, at);
    final rest = main.substring(at + 1);
    var hostEnd = rest.length;
    for (final separator in const ['/', '?']) {
      final index = rest.indexOf(separator);
      if (index >= 0 && index < hostEnd) hostEnd = index;
    }
    var hostPort = rest.substring(0, hostEnd);
    final tail = rest.substring(hostEnd);
    if (!hostPort.startsWith('[') && ':'.allMatches(hostPort).length > 1) {
      // Unbracketed IPv6. The last segment is the port only if a valid
      // IPv6 literal remains in front of it.
      final lastColon = hostPort.lastIndexOf(':');
      final candidateHost = hostPort.substring(0, lastColon);
      final candidatePort = hostPort.substring(lastColon + 1);
      if (int.tryParse(candidatePort) != null &&
          _isIpv6Literal(candidateHost)) {
        hostPort = '[$candidateHost]:$candidatePort';
      } else if (_isIpv6Literal(hostPort)) {
        hostPort = '[$hostPort]';
      }
    }

    String decoded;
    try {
      decoded = Uri.decodeComponent(rawUserInfo);
    } catch (_) {
      decoded = rawUserInfo;
    }
    return '$scheme${Uri.encodeComponent(decoded)}@$hostPort$tail$fragment';
  }

  static bool _isIpv6Literal(String value) {
    try {
      Uri.parseIPv6Address(value);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Removes the `[` `]` URI delimiters from an IPv6 literal. Xray-core's
  /// `address` field takes the bare literal; a bracketed value is treated as
  /// a domain name and fails to resolve.
  static String stripIpv6Brackets(String host) {
    final value = host.trim();
    if (value.length > 2 && value.startsWith('[') && value.endsWith(']')) {
      return value.substring(1, value.length - 1);
    }
    return value;
  }

  @override
  Map<String, dynamic> get outbound1 => buildProxyOutbound(
        protocol: "shadowsocks",
        settings: {
          "vnext": null,
          "servers": [
            {
              "address": address,
              "method": method,
              "ota": false,
              "password": password,
              "port": port,
              "level": level,
              "email": null,
              "flow": null,
              "ivCheck": null,
              "users": null
            }
          ],
          "response": null,
          "network": null,
          "address": null,
          "port": null,
          "domainStrategy": null,
          "redirect": null,
          "userLevel": null,
          "inboundTag": null,
          "secretKey": null,
          "peers": null
        },
      );
}
