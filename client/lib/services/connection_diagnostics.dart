import 'dart:convert';
import 'dart:io';

/// Builds privacy-safe diagnostic lines for the connection event log.
///
/// The exported diagnostics report promises that profiles, server addresses,
/// credentials and access codes are not included, so everything that leaves
/// this class is reduced to protocol facts (scheme, cipher, transport, address
/// family) and scrubbed error text.
class ConnectionDiagnostics {
  const ConnectionDiagnostics._();

  static final RegExp _link =
      RegExp(r'\b[a-zA-Z][a-zA-Z0-9+.\-]*://\S+');
  static final RegExp _jsonSecret = RegExp(
    r'''"(password|pass|id|uuid|psk|key|publicKey|privateKey|secretKey|auth|shortId)"\s*:\s*"[^"]*"''',
    caseSensitive: false,
  );
  static final RegExp _bracketedIp = RegExp(r'\[[0-9a-fA-F:.%a-zA-Z]+\]');
  static final RegExp _ipv6 =
      RegExp(r'\b(?:[0-9a-fA-F]{1,4}:){2,7}(?::?[0-9a-fA-F]{1,4})?');
  static final RegExp _ipv4 = RegExp(r'\b\d{1,3}(?:\.\d{1,3}){3}\b');
  static final RegExp _token = RegExp(
    r'(?=[A-Za-z0-9+/_\-]*\d)(?=[A-Za-z0-9+/_\-]*[A-Za-z])[A-Za-z0-9+/_\-]{16,}={0,2}',
  );

  /// Removes links, addresses, JSON credentials and key-like tokens from
  /// [text] and collapses it to a single bounded line.
  static String sanitize(Object? text, {int maxLength = 400}) {
    var value = (text ?? '').toString();
    value = value
        .replaceAll(_link, '<link>')
        .replaceAllMapped(_jsonSecret, (m) => '"${m.group(1)}":"<redacted>"')
        .replaceAll(_bracketedIp, '<ip>')
        .replaceAll(_ipv6, '<ip>')
        .replaceAll(_ipv4, '<ip>')
        .replaceAll(_token, '<redacted>')
        .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
        .trim();
    return value.length > maxLength ? value.substring(0, maxLength) : value;
  }

  /// One-line description of an imported profile without credentials or
  /// endpoint values, e.g.
  /// `scheme=ss protocol=shadowsocks method=2022-blake3-aes-128-gcm host=ipv6 network=tcp`.
  static String describeProfile(String source) {
    final value = source.trim();
    final separator = value.indexOf('://');
    final scheme = separator > 0
        ? value.substring(0, separator).toLowerCase()
        : (value.startsWith('{') ? 'json' : 'unknown');
    return 'scheme=$scheme length=${value.length}';
  }

  /// Describes the proxy outbound of a generated Xray [config] in the same
  /// privacy-safe way. Returns `config=invalid` when it cannot be decoded.
  static String describeXrayConfig(String config) {
    try {
      final decoded = jsonDecode(config);
      if (decoded is! Map) return 'config=invalid';
      final outbounds = decoded['outbounds'];
      if (outbounds is! List || outbounds.isEmpty || outbounds.first is! Map) {
        return 'outbounds=none';
      }
      final proxy = outbounds.first as Map;
      final parts = <String>['protocol=${proxy['protocol']}'];
      final settings = proxy['settings'];
      Map? server;
      if (settings is Map) {
        for (final key in const ['servers', 'vnext']) {
          final list = settings[key];
          if (list is List && list.isNotEmpty && list.first is Map) {
            server = list.first as Map;
            break;
          }
        }
        if (server == null && settings['address'] != null) server = settings;
      }
      if (server != null) {
        final method = server['method'];
        if (method is String && method.isNotEmpty) parts.add('method=$method');
        parts.add('host=${addressKind(server['address']?.toString() ?? '')}');
        final port = server['port'];
        parts.add('port_valid=${port is int && port > 0 && port < 65536}');
      }
      final stream = proxy['streamSettings'];
      if (stream is Map) {
        parts.add('network=${stream['network'] ?? 'tcp'}');
        final security = stream['security'];
        parts.add('security=${security is String && security.isNotEmpty ? security : 'none'}');
      }
      return parts.join(' ');
    } catch (_) {
      return 'config=invalid';
    }
  }

  /// Classifies an outbound address: `ipv4`, `ipv6`, `ipv6-bracketed`
  /// (invalid for Xray), `domain` or `empty`.
  static String addressKind(String address) {
    final value = address.trim();
    if (value.isEmpty) return 'empty';
    if (value.startsWith('[') && value.endsWith(']')) return 'ipv6-bracketed';
    final ip = InternetAddress.tryParse(value);
    if (ip == null) return 'domain';
    return ip.type == InternetAddressType.IPv6 ? 'ipv6' : 'ipv4';
  }
}
