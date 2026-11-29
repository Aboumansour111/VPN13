import 'package:flutter_test/flutter_test.dart';
import 'package:vpn13_client/services/aether_profile.dart';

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

  test('rejects non-Aether links', () {
    expect(
      () => AetherProfile.parse('vless://uuid@example.com:443'),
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
