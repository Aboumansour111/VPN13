/// Parsed representation of an Aether share URI.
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
    required this.outer,
    required this.inner,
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
  final String? outer;
  final String? inner;
  final Map<String, String> options;

  int get socksPort => 1819;

  static const _protocols = <String>{'masque', 'wireguard', 'wg', 'wg-over-masque', 'mim'};
  static const _scans = <String>{'turbo', 'balanced', 'thorough', 'verified', 'ironclad'};
  static const _ipVersions = <String>{'both', 'v4', 'v6'};
  static const _transports = <String>{'auto', 'h2', 'h3'};
  static const _psiphonModes = <String>{'auto', 'cdn', 'direct'};

  factory AetherProfile.parse(String input) {
    final source = input.trim();
    final uri = Uri.tryParse(source);
    if (uri == null || uri.scheme.toLowerCase() != 'aether') {
      throw const FormatException('لینک Aether معتبر نیست.');
    }

    final query = Map<String, String>.from(uri.queryParameters);
    String option(String key, String fallback) {
      final value = query[key]?.trim();
      return value == null || value.isEmpty ? fallback : value.toLowerCase();
    }

    String? normalizeEndpoint(String? value, String label) {
      if (value == null || value.trim().isEmpty) return null;
      final endpoint = Uri.tryParse('tcp://${value.trim()}');
      if (endpoint == null || endpoint.host.isEmpty ||
          endpoint.port < 1 || endpoint.port > 65535) {
        throw FormatException('آدرس $label در لینک Aether معتبر نیست.');
      }
      return '${endpoint.host}:${endpoint.port}';
    }

    final protocol = option('protocol', 'masque');
    final scan = option('scan', 'balanced');
    final ipVersion = option('ip', 'both');
    final transport = option('transport', 'auto');
    final psiphon = option('psiphon', 'off');
    final psiphonMode = option('psiphon_mode', 'auto');
    final outer = normalizeEndpoint(query['outer'], 'outer');
    final inner = normalizeEndpoint(query['inner'], 'inner');

    final isMim = protocol == 'mim';
    final isWgOverMasque = protocol == 'wg-over-masque';
    final usesOuterEndpoint = isMim || isWgOverMasque;
    final server = usesOuterEndpoint ? (outer?.substring(0, outer.lastIndexOf(':')) ?? '') : uri.host;
    final port = usesOuterEndpoint
        ? (outer == null ? 0 : int.parse(outer.substring(outer.lastIndexOf(':') + 1)))
        : uri.port;

    if (server.isEmpty || port < 1 || port > 65535) {
      throw const FormatException('آدرس یا پورت سرور Aether معتبر نیست.');
    }
    if (isMim && (outer == null || inner == null)) {
      throw const FormatException('برای پروتکل MIM باید هر دو آدرس outer و inner مشخص باشند.');
    }
    if (isMim && outer == inner) {
      throw const FormatException('آدرس outer و inner در MIM باید متفاوت باشند.');
    }
    if (!_protocols.contains(protocol)) {
      throw FormatException('پروتکل Aether پشتیبانی نمی‌شود: $protocol');
    }
    if (!_scans.contains(scan)) throw FormatException('حالت اسکن Aether معتبر نیست: $scan');
    if (!_ipVersions.contains(ipVersion)) throw FormatException('نسخه IP در لینک Aether معتبر نیست.');
    if (!_transports.contains(transport)) throw FormatException('انتقال Aether معتبر نیست: $transport');
    if (!{'off', 'chain'}.contains(psiphon)) throw FormatException('حالت Psiphon معتبر نیست: $psiphon');
    if (!_psiphonModes.contains(psiphonMode)) throw FormatException('روش Psiphon معتبر نیست: $psiphonMode');
    if (psiphon != 'off' && !{'masque', 'mim', 'wg-over-masque'}.contains(protocol)) {
      throw const FormatException('برای این حالت Psiphon، پروتکل MASQUE یا MIM لازم است.');
    }

    final name = Uri.decodeComponent(uri.fragment).trim();
    return AetherProfile(
      source: source,
      server: server,
      port: port,
      name: name.isEmpty ? 'Aether' : name,
      protocol: protocol,
      scan: scan,
      ipVersion: ipVersion,
      transport: transport,
      psiphon: psiphon,
      psiphonMode: psiphonMode,
      region: query['region']?.trim().isNotEmpty == true ? query['region']!.trim() : null,
      outer: outer,
      inner: inner,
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
        if (outer != null) 'outer': outer,
        if (inner != null) 'inner': inner,
        'options': options,
      };
}
