import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn13_client/services/aether_profile.dart';
import 'package:vpn13_client/services/engine_router.dart';

void main() {
  test('parses MASQUE HTTP/2 with Psiphon chain', () {
    final profile = AetherProfile.parse(
      'aether://162.159.198.169:443?protocol=masque&scan=balanced&ip=both&transport=h2&psiphon=chain&psiphon_mode=auto&region=NL#test3',
    );

    expect(profile.server, '162.159.198.169');
    expect(profile.port, 443);
    expect(profile.name, 'test3');
    expect(profile.protocol, 'masque');
    expect(profile.scan, 'balanced');
    expect(profile.ipVersion, 'both');
    expect(profile.transport, 'h2');
    expect(profile.psiphon, 'chain');
    expect(profile.psiphonMode, 'auto');
    expect(profile.region, 'NL');
    expect(profile.toNativeMap()['port'], 443);
  });

  test('builds Xray bridge configuration for Aether', () {
    final config = jsonDecode(EngineRouter.toXrayConfiguration(
      'aether://162.159.198.169:443?protocol=masque&scan=balanced&ip=both&transport=h2&psiphon=chain&psiphon_mode=auto&region=NL#test3',
    )) as Map<String, dynamic>;

    final inbounds = (config['inbounds'] as List).cast<Map<String, dynamic>>();
    final outbounds = (config['outbounds'] as List).cast<Map<String, dynamic>>();
    final upstream =
        inbounds.firstWhere((item) => item['tag'] == 'aether-upstream');
    expect(upstream['settings']['udp'], isTrue);
    expect(
      outbounds.any((item) =>
          item['tag'] == 'aether-out' && item['protocol'] == 'socks'),
      isTrue,
    );
    expect(config['routing'], isA<Map<String, dynamic>>());
  });


  test('parses nested MASQUE MIM with explicit outer and inner peers', () {
    final profile = AetherProfile.parse(
      'aether://?protocol=mim&scan=balanced&ip=v4&transport=h2&outer=162.159.198.105%3A443&inner=162.159.198.184%3A443&psiphon=chain&psiphon_mode=auto#sjjssh',
    );
    expect(profile.protocol, 'mim');
    expect(profile.server, '162.159.198.105');
    expect(profile.port, 443);
    expect(profile.outer, '162.159.198.105:443');
    expect(profile.inner, '162.159.198.184:443');
    expect(profile.ipVersion, 'v4');
    expect(profile.transport, 'h2');
    expect(profile.psiphon, 'chain');
    expect(profile.toNativeMap()['outer'], '162.159.198.105:443');
    expect(profile.toNativeMap()['inner'], '162.159.198.184:443');
  });

  test('parses wg-over-masque with outer endpoint and Psiphon chain', () {
    final profile = AetherProfile.parse(
      'aether://?protocol=wg-over-masque&scan=turbo&ip=v4&transport=h2&outer=162.159.198.86%3A443&psiphon=chain&psiphon_mode=auto&region=DK#wireguard',
    );

    expect(profile.protocol, 'wg-over-masque');
    expect(profile.server, '162.159.198.86');
    expect(profile.port, 443);
    expect(profile.outer, '162.159.198.86:443');
    expect(profile.scan, 'turbo');
    expect(profile.ipVersion, 'v4');
    expect(profile.transport, 'h2');
    expect(profile.psiphon, 'chain');
    expect(profile.psiphonMode, 'auto');
    expect(profile.region, 'DK');
    expect(profile.name, 'wireguard');
    expect(profile.toNativeMap()['outer'], '162.159.198.86:443');
  });

  test('rejects MIM links missing one peer', () {
    expect(
      () => AetherProfile.parse(
        'aether://?protocol=mim&outer=162.159.198.105%3A443',
      ),
      throwsFormatException,
    );
  });

  test('rejects non-Aether links', () {
    expect(
      () => AetherProfile.parse('vless://uuid@example.com:443'),
      throwsFormatException,
    );
  });

  test('accepts native Aether scan modes and rejects unsupported modes', () {
    expect(
      AetherProfile.parse('aether://example.com:443?scan=verified').scan,
      'verified',
    );
    expect(
      () => AetherProfile.parse('aether://example.com:443?scan=stealth'),
      throwsFormatException,
    );
  });

  test('rejects unsupported transport values', () {
    expect(
      () => AetherProfile.parse(
        'aether://example.com:443?protocol=masque&transport=quicx',
      ),
      throwsFormatException,
    );
  });
}
