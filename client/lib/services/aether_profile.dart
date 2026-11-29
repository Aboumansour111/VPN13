/// Parsed representation of an Aether share URI.
///
/// Aether links are not Xray JSON or V2Ray share links. Keep their options
/// separate so the Android Aether process can receive them without passing
/// them through the Xray profile parser.
class AetherProfile {
  const AetherProfile({
    required this.source,
    required this.server,
    required this.port,
    required this.name,
    required this.protocol,
    required this.scan,
    required this.ipVersion,
    required this.transport,
    required this.psiphon,
    required this.psiphonMode,
    required this.region,
    required this.options,
  });

  final String source;
  final String server;
  final int port;
  final String name;
  final String protocol;
  final String scan;
  final String ipVersion;
  final String transport;
  final String psiphon;
  final String psiphonMode;
  final String? region;
  final Map<String, String> options;

  /// Local SOCKS listener used by the VPN13 Xray-to-Aether bridge.
  int get socksPort => 1819;

  static const _protocols = <String>{
    'masque',
    'wireguard',
    'gool',
    'wg-over-masque',
    'mim',
  };
  static const _scans = <String>{'balanced', 'fast', 'precise', 'ultra'};
  static const _ipVersions = <String>{'both', 'ipv4', 'ipv6'};
  static const _transports = <String>{'auto', 'h2', 'h3'};
  static const _psiphonModes = <String>{'auto', 'direct', 'fronted'};

  factory AetherProfile.parse(String input) {
    final source = input.trim();
    final uri = Uri.tryParse(source);
    if (uri == null || uri.scheme.toLowerCase() != 'aether') {
      throw const FormatException('لینک Aether معتبر نیست.');
    }
    if (uri.host.isEmpty || uri.port < 1 || uri.port > 65535) {
      throw const FormatException('آدرس یا پورت سرور Aether معتبر نیست.');
    }

    final query = Map<String, String>.from(uri.queryParameters);
    String option(String key, String fallback) => query[key]?.trim().toLowerCase().isNotEmpty == true
        ? query[key]!.trim().toLowerCase()
        : fallback;

    final protocol = option('protocol', 'masque');
    final scan = option('scan', 'balanced');
    final ipVersion = option('ip', 'both');
    final transport = option('transport', 'auto');
    final psiphon = option('psiphon', 'off');
    final psiphonMode = option('psiphon_mode', 'auto');

    if (!_protocols.contains(protocol)) {
      throw FormatException('پروتکل Aether پشتیبانی نمی‌شود: $protocol');
    }
    if (!_scans.contains(scan)) {
      throw FormatException('حالت اسکن Aether معتبر نیست: $scan');
    }
    if (!_ipVersions.contains(ipVersion)) {
      throw FormatException('نسخه IP در لینک Aether معتبر نیست: $ipVersion');
    }
    if (!_transports.contains(transport)) {
      throw FormatException('انتقال Aether معتبر نیست: $transport');
    }
    if (!{'off', 'chain', 'reverse', 'only'}.contains(psiphon)) {
      throw FormatException('حالت Psiphon معتبر نیست: $psiphon');
    }
    if (!_psiphonModes.contains(psiphonMode)) {
      throw FormatException('روش Psiphon معتبر نیست: $psiphonMode');
    }
    if (psiphon != 'off' && !protocol.contains('masque')) {
      throw const FormatException('برای این حالت Psiphon، پروتکل MASQUE لازم است.');
    }

    final name = Uri.decodeComponent(uri.fragment).trim();
    return AetherProfile(
      source: source,
      server: uri.host,
      port: uri.port,
      name: name.isEmpty ? 'Aether' : name,
      protocol: protocol,
      scan: scan,
      ipVersion: ipVersion,
      transport: transport,
      psiphon: psiphon,
      psiphonMode: psiphonMode,
      region: query['region']?.trim().isNotEmpty == true ? query['region']!.trim() : null,
      options: Map.unmodifiable(query),
    );
  }

  Map<String, Object?> toNativeMap() => {
        'source': source,
        'server': server,
        'port': port,
        'name': name,
        'protocol': protocol,
        'scan': scan,
        'ip': ipVersion,
        'transport': transport,
        'psiphon': psiphon,
        'psiphon_mode': psiphonMode,
        if (region != null) 'region': region,
        'options': options,
      };
}
