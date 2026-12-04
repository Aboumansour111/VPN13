import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn13_client/services/engine_router.dart';
import 'package:xray_profile_parser/url/shadowsocks.dart';
import 'package:xray_profile_parser/xray_profile_parser.dart';

/// Regression test for a user-reported Shadowsocks 2022 link that "did not
/// connect". The link has the exact shape the user pasted (plain SIP002
/// userinfo, `/` percent-encoded as %2F and the server:client key separator
/// percent-encoded as %3A). The real PSKs are replaced with dummy 16-byte
/// keys of the same form because this repository is public.
void main() {
  const serverKey = 'q83vEjRWeJAB/c3vEjRWeA==';
  const userKey = 'ZmFrZS9rZXkvMTIzNDU2Nw==';
  const link = 'ss://2022-blake3-aes-128-gcm:'
      'q83vEjRWeJAB%2Fc3vEjRWeA==%3AZmFrZS9rZXkvMTIzNDU2Nw=='
      '@185.206.168.30:24863#SS2022';

  Map<String, dynamic> proxyOutbound(Map<String, dynamic> config) =>
      (config['outbounds'] as List).cast<Map<String, dynamic>>().first;

  group('Shadowsocks 2022 share link', () {
    test('parses method, multi-user password, host, port and remark', () {
      final profile = XrayProfileParser.parse(link);
      expect(profile, isA<ShadowSocksURL>());
      final ss = profile as ShadowSocksURL;
      expect(ss.method, '2022-blake3-aes-128-gcm');
      expect(ss.password, '$serverKey:$userKey');
      expect(ss.address, '185.206.168.30');
      expect(ss.port, 24863);
      expect(ss.remark, 'SS2022');
    });

    test('generates a plain-TCP shadowsocks outbound as the default route', () {
      final config = jsonDecode(EngineRouter.toXrayConfiguration(link))
          as Map<String, dynamic>;
      final proxy = proxyOutbound(config);
      expect(proxy['tag'], 'proxy');
      expect(proxy['protocol'], 'shadowsocks');
      final server =
          ((proxy['settings'] as Map)['servers'] as List).single as Map;
      expect(server['address'], '185.206.168.30');
      expect(server['port'], 24863);
      expect(server['method'], '2022-blake3-aes-128-gcm');
      expect(server['password'], '$serverKey:$userKey');
      final stream = proxy['streamSettings'] as Map;
      expect(stream['network'], 'tcp');
      expect(stream['security'], anyOf(isNull, isEmpty, 'none'));
      expect((proxy['mux'] as Map)['enabled'], isFalse);

      // TUN inbound first; only the DNS hijack rule exists, so every other
      // TCP/UDP (IPv4 and IPv6) packet falls through to the first outbound.
      final inbounds = (config['inbounds'] as List).cast<Map>();
      expect(inbounds.first['protocol'], 'tun');
      final rules = ((config['routing'] as Map)['rules'] as List).cast<Map>();
      expect(rules, hasLength(1));
      expect(rules.single['port'], '53');
      expect(rules.single['outboundTag'], 'vpn13-dns-out');

      // DNS goes over TCP through the SS outbound.
      final dnsOut = (config['outbounds'] as List)
          .cast<Map>()
          .firstWhere((o) => o['tag'] == 'vpn13-dns-out');
      expect(
        ((dnsOut['streamSettings'] as Map)['sockopt'] as Map)['dialerProxy'],
        'proxy',
      );
      expect((config['dns'] as Map)['servers'], ['tcp://1.1.1.1']);
    });

    test('also accepts the base64 SIP002 userinfo and IPv6 hosts', () {
      final userInfo = base64Url
          .encode(utf8.encode('2022-blake3-aes-128-gcm:$serverKey:$userKey'))
          .replaceAll('=', '');
      final ss = XrayProfileParser.parse(
              'ss://$userInfo@[2001:db8::30]:24863#v6') as ShadowSocksURL;
      expect(ss.method, '2022-blake3-aes-128-gcm');
      expect(ss.password, '$serverKey:$userKey');
      expect(ss.address, '2001:db8::30');
      expect(ss.port, 24863);
    });
  });
}
