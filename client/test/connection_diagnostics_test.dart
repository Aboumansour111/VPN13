import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn13_client/services/connection_diagnostics.dart';
import 'package:vpn13_client/services/engine_router.dart';
import 'package:xray_profile_parser/xray_profile_parser.dart';

/// Diagnostics must describe a failing profile without leaking it: the export
/// promises that addresses, credentials and links are not included.
void main() {
  // Dummy keys; the repository is public.
  const serverKey = 'q83vEjRWeJAB/c3vEjRWeA==';
  const userKey = 'ZmFrZS9rZXkvMTIzNDU2Nw==';
  const link = 'ss://2022-blake3-aes-128-gcm:$serverKey:$userKey'
      '@[2001:db8::30]:24863#SS2022';

  test('describes a generated SS-2022 IPv6 config without secrets', () {
    final config = EngineRouter.toXrayConfiguration(link);
    final line = ConnectionDiagnostics.describeXrayConfig(config);
    expect(line, contains('protocol=shadowsocks'));
    expect(line, contains('method=2022-blake3-aes-128-gcm'));
    expect(line, contains('host=ipv6'));
    expect(line, contains('port_valid=true'));
    expect(line, contains('network=tcp'));
    expect(line, isNot(contains('2001:db8')));
    expect(line, isNot(contains(serverKey)));
  });

  test('profile description keeps only the scheme', () {
    final line = ConnectionDiagnostics.describeProfile(link);
    expect(line, startsWith('scheme=ss '));
    expect(line, isNot(contains(serverKey)));
    expect(line, isNot(contains('2001')));
  });

  test('flags bracketed IPv6 addresses that Xray cannot dial', () {
    expect(ConnectionDiagnostics.addressKind('[2001:db8::1]'), 'ipv6-bracketed');
    expect(ConnectionDiagnostics.addressKind('2001:db8::1'), 'ipv6');
    expect(ConnectionDiagnostics.addressKind('185.206.168.30'), 'ipv4');
    expect(ConnectionDiagnostics.addressKind('example.com'), 'domain');
  });

  test('sanitize scrubs links, addresses and keys from error text', () {
    final error = 'FormatException: bad $link; dial tcp [2001:db8::30]:24863 '
        'and 185.206.168.30:24863 failed; '
        '${jsonEncode({'password': '$serverKey:$userKey'})} key $userKey';
    final clean = ConnectionDiagnostics.sanitize(error);
    expect(clean, isNot(contains(serverKey)));
    expect(clean, isNot(contains(userKey)));
    expect(clean, isNot(contains('2001:db8')));
    expect(clean, isNot(contains('185.206')));
    expect(clean, isNot(contains('ss://')));
    expect(clean, contains('FormatException'));
    expect(clean, contains('failed'));
  });

  test('parse failures are reported as exceptions (logged by connect)', () {
    expect(() => XrayProfileParser.parse('ss://'), throwsA(anything));
  });
}
