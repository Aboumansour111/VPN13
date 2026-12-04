import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../flag_asset.dart';
import '../services/engine_router.dart';
import '../services/native_xray.dart';
import '../theme.dart';
import '../widgets/premium.dart';

/// App-wide theme switch; persisted under the `vpn13_dark_mode` preference.
/// The premium dark look is the default.
final ValueNotifier<bool> vpn13DarkMode = ValueNotifier<bool>(true);

enum _VpnStatus { disconnected, connecting, connected, disconnecting }

// Reuse one decoded image provider; HomeScreen rebuilds frequently for live stats.
final ImageProvider _vpn13FlagImage = MemoryImage(base64Decode(vpn13FlagBase64));

enum _OrbMode { idle, working, connected }

/// The large central power button.
///
/// * idle: calm glass orb with a blue rim.
/// * working: rotating gradient arc plus expanding pulse rings.
/// * connected: teal/green core with a slow breathing glow.
class _PowerOrb extends StatefulWidget {
  const _PowerOrb({
    required this.mode,
    required this.waiting,
    required this.cancellable,
    required this.onTap,
    required this.semanticsLabel,
  });

  final _OrbMode mode;
  final bool waiting;
  final bool cancellable;
  final VoidCallback? onTap;
  final String semanticsLabel;

  @override
  State<_PowerOrb> createState() => _PowerOrbState();
}

class _PowerOrbState extends State<_PowerOrb> with TickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _PowerOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode) _sync();
  }

  void _sync() {
    if (widget.mode == _OrbMode.working) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      _spin.stop();
    }
    if (widget.mode == _OrbMode.connected) {
      if (!_breath.isAnimating) _breath.repeat(reverse: true);
    } else {
      _breath.stop();
      _breath.value = 0;
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    _breath.dispose();
    super.dispose();
  }

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final p = Vpn13Palette.of(context);
    final mode = widget.mode;
    const core = 152.0;
    const track = 184.0;

    final Gradient coreGradient = switch (mode) {
      _OrbMode.connected => Vpn13Tokens.connectedGradient,
      _OrbMode.working => Vpn13Tokens.accentGradient,
      _OrbMode.idle => LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: p.isDark
              ? const [Color(0xFF1B2547), Color(0xFF0C1226)]
              : const [Colors.white, Color(0xFFE6EDFF)],
        ),
    };
    final glow = switch (mode) {
      _OrbMode.connected => p.success,
      _OrbMode.working => Vpn13Tokens.accentCyan,
      _OrbMode.idle => p.accent,
    };

    return Semantics(
      button: true,
      enabled: widget.onTap != null,
      label: widget.semanticsLabel,
      child: GestureDetector(
        onTapDown: widget.onTap == null ? null : (_) => _setPressed(true),
        onTapUp: widget.onTap == null ? null : (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: widget.onTap == null
            ? null
            : () {
                HapticFeedback.mediumImpact();
                widget.onTap!();
              },
        child: SizedBox(
          width: 270,
          height: 270,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Pulse rings while connecting.
              if (mode == _OrbMode.working)
                AnimatedBuilder(
                  animation: _spin,
                  builder: (context, _) => Stack(
                    alignment: Alignment.center,
                    children: [
                      for (var i = 0; i < 3; i++)
                        Builder(builder: (context) {
                          final t = (_spin.value + i / 3) % 1;
                          final size = track + t * 86;
                          return Container(
                            width: size,
                            height: size,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Vpn13Tokens.accentCyan.withValues(alpha: (1 - t) * .55),
                                width: 1.6,
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
                ),
              // Breathing halo when connected.
              if (mode == _OrbMode.connected)
                AnimatedBuilder(
                  animation: _breath,
                  builder: (context, _) {
                    final b = Curves.easeInOut.transform(_breath.value);
                    final size = 236 + b * 26;
                    return Container(
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            p.success.withValues(alpha: .30 + b * .12),
                            p.success.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              // Idle outer hairline.
              if (mode == _OrbMode.idle)
                Container(
                  width: 238,
                  height: 238,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: p.border),
                    gradient: RadialGradient(
                      colors: [p.accent.withValues(alpha: .10), p.accent.withValues(alpha: 0)],
                    ),
                  ),
                ),
              // Track ring.
              AnimatedContainer(
                duration: const Duration(milliseconds: 500),
                width: track,
                height: track,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: p.isDark ? Colors.white.withValues(alpha: .03) : Colors.white.withValues(alpha: .5),
                  border: Border.all(
                    color: mode == _OrbMode.connected
                        ? p.success.withValues(alpha: .55)
                        : p.borderStrong,
                    width: 1.4,
                  ),
                ),
              ),
              // Rotating gradient arc while working.
              if (mode == _OrbMode.working)
                AnimatedBuilder(
                  animation: _spin,
                  builder: (context, child) => Transform.rotate(
                    angle: _spin.value * 2 * math.pi,
                    child: child,
                  ),
                  child: Container(
                    width: track,
                    height: track,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: SweepGradient(
                        colors: [
                          Color(0x003D7BFF),
                          Color(0x003D7BFF),
                          Vpn13Tokens.accent,
                          Vpn13Tokens.accentCyan,
                          Color(0x0022D3EE),
                        ],
                        stops: [0, .45, .75, .97, 1],
                      ),
                    ),
                  ),
                ),
              // Core.
              AnimatedScale(
                scale: _pressed ? .94 : 1,
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOut,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 520),
                  curve: Curves.easeOutCubic,
                  width: core,
                  height: core,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: coreGradient,
                    border: Border.all(
                      color: mode == _OrbMode.idle
                          ? p.accent.withValues(alpha: .55)
                          : Colors.white.withValues(alpha: .28),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: glow.withValues(alpha: mode == _OrbMode.idle ? .28 : .55),
                        blurRadius: mode == _OrbMode.idle ? 30 : 46,
                        spreadRadius: mode == _OrbMode.idle ? -4 : 0,
                      ),
                      BoxShadow(color: p.shadow, blurRadius: 30, offset: const Offset(0, 10), spreadRadius: -16),
                    ],
                  ),
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 260),
                      transitionBuilder: (child, animation) => ScaleTransition(
                        scale: animation,
                        child: FadeTransition(opacity: animation, child: child),
                      ),
                      child: widget.waiting
                          ? const SizedBox(
                              key: ValueKey('orb-wait'),
                              width: 46,
                              height: 46,
                              child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white),
                            )
                          : Icon(
                              widget.cancellable ? Icons.close_rounded : Icons.power_settings_new_rounded,
                              key: ValueKey('orb-${mode.name}-${widget.cancellable}'),
                              size: 62,
                              color: mode == _OrbMode.idle ? p.accent : Colors.white,
                              shadows: [
                                Shadow(color: glow.withValues(alpha: .6), blurRadius: 18),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Entrance motion is deliberately visible but runs only when a section is
// inserted, not on every parent rebuild (such as live traffic updates).
class _EntranceMotion extends StatefulWidget {
  const _EntranceMotion({
    super.key,
    required this.child,
    this.delay = Duration.zero,
  });

  final Widget child;
  final Duration delay;

  @override
  State<_EntranceMotion> createState() => _EntranceMotionState();
}

class _EntranceMotionState extends State<_EntranceMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 560),
  );
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, 0.08),
    end: Offset.zero,
  ).animate(CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  ));
  late final Animation<double> _scale = Tween<double>(
    begin: 0.97,
    end: 1,
  ).animate(CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  ));

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _controller.forward();
    } else {
      Future<void>.delayed(widget.delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _opacity,
        child: SlideTransition(
          position: _slide,
          child: ScaleTransition(scale: _scale, child: widget.child),
        ),
      );
}

/// Friendly Persian wording for raw technical errors.
({String title, String hint}) _friendlyError(String raw) {
  final lower = raw.toLowerCase();
  if (raw.contains('مجوز VPN')) {
    return (
      title: 'اجازهٔ ساخت VPN داده نشد',
      hint: 'برای اتصال، پیام درخواست مجوز VPN اندروید را تأیید کنید.',
    );
  }
  if (raw.contains('فهرست ذخیره‌شده')) {
    return (
      title: 'به‌روزرسانی فهرست سرورها انجام نشد',
      hint: 'فعلاً فهرست ذخیره‌شده نمایش داده می‌شود؛ بعداً دوباره تلاش کنید.',
    );
  }
  if (raw.contains('فهرست سرورها')) {
    return (
      title: 'فهرست سرورها دریافت نشد',
      hint: 'اتصال اینترنت را بررسی کنید و فهرست را دوباره به‌روز کنید.',
    );
  }
  if (raw.contains('مهلت') || lower.contains('timeout') || lower.contains('timed out')) {
    return (
      title: 'سرور به‌موقع پاسخ نداد',
      hint: 'ممکن است سرور شلوغ یا مسدود باشد؛ سرور دیگری را امتحان کنید.',
    );
  }
  if (raw.contains('درخواست آزمایشی')) {
    return (
      title: 'این سرور فعلاً در دسترس نیست',
      hint: 'تست اتصال ناموفق بود؛ سرور دیگری انتخاب کنید یا کمی بعد دوباره تلاش کنید.',
    );
  }
  if (lower.contains('socketexception') ||
      lower.contains('failed host lookup') ||
      lower.contains('network is unreachable') ||
      lower.contains('connection refused')) {
    return (
      title: 'ارتباط شبکه برقرار نشد',
      hint: 'اینترنت دستگاه را بررسی کنید و دوباره تلاش کنید.',
    );
  }
  if (lower.contains('aether')) {
    return (
      title: 'هسته Aether با خطا متوقف شد',
      hint: 'سرور دیگری را امتحان کنید یا از تنظیمات، گزارش عیب‌یابی بفرستید.',
    );
  }
  if (lower.contains('xray')) {
    return (
      title: 'هسته اتصال با خطا متوقف شد',
      hint: 'دوباره وصل شوید یا سرور دیگری را امتحان کنید.',
    );
  }
  return (
    title: 'اتصال برقرار نشد',
    hint: 'سرور دیگری را امتحان کنید؛ اگر مشکل ادامه داشت جزئیات فنی را برای پشتیبانی بفرستید.',
  );
}

/// Error card: a friendly message first, technical details on demand.
class _ErrorCard extends StatefulWidget {
  const _ErrorCard({super.key, required this.details});

  final String details;

  @override
  State<_ErrorCard> createState() => _ErrorCardState();
}

class _ErrorCardState extends State<_ErrorCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final p = Vpn13Palette.of(context);
    final friendly = _friendlyError(widget.details);
    return GlassCard(
      color: p.dangerSoft,
      borderColor: p.danger.withValues(alpha: .32),
      radius: Vpn13Tokens.radiusMd,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBadge(icon: Icons.wifi_tethering_error_rounded, color: p.danger, size: 38),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(friendly.title, style: TextStyle(color: p.ink, fontSize: 14, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 3),
                    Text(friendly.hint, style: TextStyle(color: p.inkMuted, fontSize: 12, height: 1.65)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: () => setState(() => _expanded = !_expanded),
              icon: AnimatedRotation(
                turns: _expanded ? .5 : 0,
                duration: const Duration(milliseconds: 220),
                child: const Icon(Icons.expand_more_rounded, size: 18),
              ),
              label: Text(_expanded ? 'بستن جزئیات فنی' : 'جزئیات فنی', style: const TextStyle(fontSize: 12)),
              style: TextButton.styleFrom(foregroundColor: p.danger, visualDensity: VisualDensity.compact),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !_expanded
                ? const SizedBox(width: double.infinity)
                : Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 4),
                    padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                    decoration: BoxDecoration(
                      color: p.isDark ? Colors.black.withValues(alpha: .28) : Colors.white.withValues(alpha: .7),
                      borderRadius: BorderRadius.circular(Vpn13Tokens.radiusSm),
                      border: Border.all(color: p.border),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: SelectableText(
                            widget.details,
                            style: TextStyle(color: p.inkMuted, fontSize: 11, height: 1.6),
                          ),
                        ),
                        IconButton(
                          tooltip: 'کپی',
                          visualDensity: VisualDensity.compact,
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: widget.details));
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('جزئیات خطا کپی شد')),
                            );
                          },
                          icon: Icon(Icons.copy_rounded, size: 17, color: p.inkMuted),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Country flag emoji for a server, when its name or description reveals one.
String? _serverFlag(ServerItem server) {
  final text = '${server.name} ${server.description ?? ''}';
  final runes = text.runes.toList();
  for (var i = 0; i + 1 < runes.length; i++) {
    final a = runes[i];
    final b = runes[i + 1];
    if (a >= 0x1F1E6 && a <= 0x1F1FF && b >= 0x1F1E6 && b <= 0x1F1FF) {
      return String.fromCharCodes([a, b]);
    }
  }
  final lower = text.toLowerCase();
  for (final entry in _countryKeywords.entries) {
    for (final keyword in entry.value) {
      final latin = RegExp(r'^[a-z ]+$').hasMatch(keyword);
      final hit = latin
          ? RegExp('(^|[^a-z])$keyword(\$|[^a-z])').hasMatch(lower)
          : lower.contains(keyword);
      if (hit) {
        return String.fromCharCodes(
          entry.key.codeUnits.map((c) => 0x1F1E6 + c - 0x41),
        );
      }
    }
  }
  return null;
}

const Map<String, List<String>> _countryKeywords = {
  'DE': ['germany', 'german', 'frankfurt', 'آلمان'],
  'NL': ['netherlands', 'holland', 'amsterdam', 'هلند'],
  'FI': ['finland', 'helsinki', 'فنلاند'],
  'FR': ['france', 'paris', 'فرانسه'],
  'GB': ['united kingdom', 'uk', 'england', 'london', 'انگلیس', 'بریتانیا'],
  'US': ['united states', 'usa', 'america', 'آمریکا', 'امریکا'],
  'CA': ['canada', 'کانادا'],
  'TR': ['turkey', 'turkiye', 'istanbul', 'ترکیه'],
  'AE': ['emirates', 'uae', 'dubai', 'امارات', 'دبی'],
  'SE': ['sweden', 'stockholm', 'سوئد'],
  'NO': ['norway', 'نروژ'],
  'DK': ['denmark', 'دانمارک'],
  'CH': ['switzerland', 'zurich', 'سوئیس'],
  'AT': ['austria', 'vienna', 'اتریش'],
  'PL': ['poland', 'warsaw', 'لهستان'],
  'IT': ['italy', 'milan', 'ایتالیا'],
  'ES': ['spain', 'madrid', 'اسپانیا'],
  'RU': ['russia', 'moscow', 'روسیه'],
  'AM': ['armenia', 'yerevan', 'ارمنستان'],
  'GE': ['georgia', 'tbilisi', 'گرجستان'],
  'LT': ['lithuania', 'لیتوانی'],
  'LV': ['latvia', 'لتونی'],
  'EE': ['estonia', 'استونی'],
  'RO': ['romania', 'رومانی'],
  'BG': ['bulgaria', 'بلغارستان'],
  'CZ': ['czech', 'prague', 'چک'],
  'HU': ['hungary', 'مجارستان'],
  'IE': ['ireland', 'ایرلند'],
  'BE': ['belgium', 'بلژیک'],
  'QA': ['qatar', 'قطر'],
  'IN': ['india', 'هند'],
  'SG': ['singapore', 'سنگاپور'],
  'HK': ['hong kong', 'هنگ کنگ'],
  'JP': ['japan', 'tokyo', 'ژاپن'],
  'KR': ['korea', 'seoul', 'کره'],
  'AU': ['australia', 'استرالیا'],
  'BR': ['brazil', 'برزیل'],
};

/// Short protocol tag for servers without a recognisable country.
String _protocolTag(ServerItem server) {
  final config = server.config.trimLeft().toLowerCase();
  final hint = '${server.description ?? ''} ${server.name}'.toLowerCase();
  bool has(String key) =>
      config.startsWith('$key://') ||
      config.contains('"type":"$key"') ||
      config.contains('"type": "$key"') ||
      config.contains('"protocol":"$key"') ||
      config.contains('"protocol": "$key"') ||
      hint.contains(key);
  if (config.startsWith('aether://') || hint.contains('aether')) return 'AE';
  if (has('vless')) return 'VL';
  if (has('vmess')) return 'VM';
  if (has('trojan')) return 'TJ';
  if (has('hysteria2') || has('hy2')) return 'HY';
  if (has('shadowsocks') || has('ss')) return 'SS';
  if (has('wireguard')) return 'WG';
  return 'V13';
}

class ServerItem {
  const ServerItem({
    required this.id,
    required this.name,
    required this.config,
    this.description,
  });

  final int id;
  final String name;
  final String config;
  final String? description;

  factory ServerItem.fromJson(Map<String, dynamic> json) => ServerItem(
        id: json['id'] as int,
        name: json['name'] as String,
        config: json['config'] as String,
        description: json['description'] as String?,
      );
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {

  List<ServerItem> servers = [];
  int? selectedId;
  bool loading = true;
  bool _darkMode = true;
  bool busy = false;
  String? error;
  String? connectionError;

  StreamSubscription<Map<String, dynamic>>? statusSub;
  num uploadSpeed = 0;
  num downloadSpeed = 0;
  num uploadTotal = 0;
  num downloadTotal = 0;
  Timer? timer;
  Timer? _serversRefreshTimer;
  Timer? _pingRefreshTimer;
  bool _connectionPingInFlight = false;
  DateTime? connectedAt;
  Duration elapsed = Duration.zero;
  _VpnStatus status = _VpnStatus.disconnected;
  int _activeTab = 0;
  String _serverQuery = '';

  String dnsAddress = '1.1.1.1';
  String _dnsDraft = '1.1.1.1';
  final TextEditingController _dnsController = TextEditingController(text: '1.1.1.1');
  // Bumped on every setState so the servers bottom sheet mirrors live state.
  final ValueNotifier<int> _uiRevision = ValueNotifier<int>(0);
  final TextEditingController _searchController = TextEditingController();
  final Set<String> excludedApps = {};
  List<Map<String, String>> installedApps = [];
  bool appsLoading = false;
  final Map<int, int> _pingResults = {};
  final Set<int> _pingTesting = {};
  bool _testingAll = false;
  bool _checkingHandshake = false;
  bool _cancelConnectRequested = false;
  int? _connectionPingMs;

  bool get connected => status == _VpnStatus.connected;

  ServerItem? get selected {
    for (final server in servers) {
      if (server.id == selectedId) return server;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    statusSub = NativeXray.events.listen(
      _handleNativeEvent,
      onError: (Object e) {
        if (mounted) setState(() => connectionError = e.toString());
      },
    );
    NativeXray.status().then(_handleNativeEvent).catchError((Object e) {
      if (mounted) setState(() => connectionError = e.toString());
    });
    loadServers();
    _serversRefreshTimer = Timer.periodic(_serversRefreshInterval, (_) {
      if (mounted && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        loadServers();
      }
    });
    _loadConnectionSettings();
  }

  Future<void> _loadConnectionSettings() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      dnsAddress = prefs.getString('dnsAddress') ?? '1.1.1.1';
      _dnsDraft = dnsAddress;
      _darkMode = prefs.getBool('vpn13_dark_mode') ?? true;
      vpn13DarkMode.value = _darkMode;
      _dnsController.text = dnsAddress;
      excludedApps.addAll(prefs.getStringList('excludedApps') ?? const []);
    });
  }

  num _number(Object? value) =>
      value is num ? value : num.tryParse(value?.toString() ?? '') ?? 0;

  void _handleNativeEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    final stateName = event['state']?.toString() ?? 'disconnected';
    final message = event['message']?.toString();
    if (stateName == 'error') {
      setState(() {
        _connectionPingMs = null;
        connectionError = message?.isNotEmpty == true
          ? message
          : 'خطا در هسته Xray';
      });
      _handleStatus(_VpnStatus.disconnected);
      return;
    }
    final nextStatus = switch (stateName) {
      'connected' => _VpnStatus.connected,
      'connecting' => _VpnStatus.connecting,
      'disconnecting' => _VpnStatus.disconnecting,
      'disconnected' => _VpnStatus.disconnected,
      _ => status,
    };
    _handleStatus(nextStatus);
    if (mounted) {
      setState(() {
        uploadSpeed = _number(event['uploadSpeed']);
        downloadSpeed = _number(event['downloadSpeed']);
        uploadTotal = _number(event['uploadTotal']);
        downloadTotal = _number(event['downloadTotal']);
        if (stateName == 'connected') connectionError = null;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && connected && connectedAt != null) {
      timer?.cancel();
      timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && connectedAt != null) setState(() => elapsed = DateTime.now().difference(connectedAt!));
      });
      setState(() => elapsed = DateTime.now().difference(connectedAt!));
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive || state == AppLifecycleState.hidden) {
      timer?.cancel();
      timer = null;
    }
  }

  void _handleStatus(_VpnStatus value) {
    final becameConnected = value == _VpnStatus.connected && status != _VpnStatus.connected;
    if (becameConnected) {
      connectedAt = DateTime.now();
      elapsed = Duration.zero;
      connectionError = null;
      timer?.cancel();
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        timer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted && connectedAt != null) setState(() => elapsed = DateTime.now().difference(connectedAt!));
        });
      }
    } else if (value != _VpnStatus.connected) {
      timer?.cancel();
      _pingRefreshTimer?.cancel();
      _pingRefreshTimer = null;
      connectedAt = null;
      elapsed = Duration.zero;
    }
    if (mounted) setState(() => status = value);
    if (becameConnected) _startConnectionPingMonitor();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    statusSub?.cancel();
    timer?.cancel();
    _serversRefreshTimer?.cancel();
    _pingRefreshTimer?.cancel();
    _dnsController.dispose();
    _searchController.dispose();
    _uiRevision.dispose();
    super.dispose();
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _uiRevision.value++;
  }

  static const _serversCacheKey = 'vpn13_servers_cache_json';
  static const _serversFetchedAtKey = 'vpn13_servers_fetched_at';
  static const _serversRefreshInterval = Duration(hours: 1);

  List<ServerItem> _parseServers(String raw) {
    final document = jsonDecode(raw) as Map<String, dynamic>;
    return (document['servers'] as List)
        .map((item) => ServerItem.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<void> _showServers(List<ServerItem> list, SharedPreferences prefs) async {
    var id = prefs.getInt('selectedServer');
    if (id == null || !list.any((server) => server.id == id)) {
      id = list.isEmpty ? null : list.first.id;
      if (id == null) {
        await prefs.remove('selectedServer');
      } else {
        await prefs.setInt('selectedServer', id);
      }
    }
    if (!mounted) return;
    setState(() {
      servers = list;
      selectedId = id;
      loading = false;
    });
  }

  Future<void> loadServers({bool force = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final cachedRaw = prefs.getString(_serversCacheKey);
    final cachedAtMs = prefs.getInt(_serversFetchedAtKey);
    List<ServerItem>? cached;
    if (cachedRaw != null) {
      try {
        cached = _parseServers(cachedRaw);
      } catch (_) {
        cached = null;
      }
    }

    if (!force && cached != null) {
      await _showServers(cached, prefs);
      final fresh = cachedAtMs != null &&
          DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(cachedAtMs)) <
              _serversRefreshInterval;
      if (fresh) {
        if (mounted) setState(() => error = null);
        return;
      }
    } else if (mounted) {
      setState(() {
        loading = cached == null;
        error = null;
      });
    }

    try {
      final baseUri = Uri.parse(AppConfig.serversJsonUrl);
      final requestUri = force
          ? baseUri.replace(queryParameters: {
              ...baseUri.queryParameters,
              '_refresh': DateTime.now().microsecondsSinceEpoch.toString(),
            })
          : baseUri;
      final response = await http
          .get(
            requestUri,
            headers: const {
              'Cache-Control': 'no-cache, no-store, max-age=0',
              'Pragma': 'no-cache',
            },
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw Exception('HTTP ' + response.statusCode.toString());
      }
      final document = jsonDecode(response.body) as Map<String, dynamic>;
      final list = (document['servers'] as List)
          .map((item) => ServerItem.fromJson(item as Map<String, dynamic>))
          .toList();

      await prefs.setString(_serversCacheKey, response.body);
      await prefs.setInt(_serversFetchedAtKey, DateTime.now().millisecondsSinceEpoch);
      await _showServers(list, prefs);
      if (mounted) {
        setState(() => error = null);
        if (force) message('سرورها به‌روز شدند');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = cached != null
              ? 'به‌روزرسانی سرورها انجام نشد؛ فهرست ذخیره‌شده نمایش داده می‌شود.\n$e'
              : 'دریافت فهرست سرورها ناموفق بود. اتصال اینترنت را بررسی کنید.\n$e';
        });
      }
    }
  }

  Future<void> connect() async {
    final server = selected;
    if (server == null || busy) return;
    final isAether = server.config.trimLeft().toLowerCase().startsWith('aether://');
    _cancelConnectRequested = false;
    setState(() {
      busy = true;
      _checkingHandshake = true;
      _connectionPingMs = null;
      connectionError = null;
    });
    try {
      final xrayConfig = EngineRouter.toXrayConfiguration(server.config, remoteDns: dnsAddress);
      await NativeXray.requestNotificationPermission();
      if (_cancelConnectRequested || !mounted) return;
      final permissionGranted = await NativeXray.requestPermission();
      if (_cancelConnectRequested || !mounted) return;
      if (!permissionGranted) {
        throw Exception('مجوز VPN صادر نشد.');
      }

      // Aether exposes its SOCKS listener only after the native process starts;
      // probing it before startup would always fail.
      if (!isAether) {
        final delay = await NativeXray.measureOutboundDelay(xrayConfig)
            .timeout(const Duration(seconds: 20));
        if (delay < 0) {
          throw Exception('سرور به درخواست آزمایشی پاسخ نداد.');
        }
        if (!mounted || _cancelConnectRequested) return;
        setState(() => _connectionPingMs = delay);
      }
      if (!mounted || _cancelConnectRequested) return;
      setState(() => _checkingHandshake = false);

      await NativeXray.connect(
        config: xrayConfig,
        profileName: server.name,
        dnsAddress: dnsAddress,
        excludedApps: excludedApps.toList(),
        aetherLink: isAether ? server.config : null,
      );
    } catch (e) {
      if (mounted) {
        final detail = e is TimeoutException
            ? 'مهلت بررسی سرور تمام شد؛ پاسخ پینگ دریافت نشد.'
            : 'اتصال برقرار نشد.\n$e';
        setState(() {
          _checkingHandshake = false;
          _connectionPingMs = null;
          connectionError = detail;
        });
        message('اتصال برقرار نشد.');
      }
    } finally {
      if (mounted) setState(() {
        busy = false;
        _checkingHandshake = false;
      });
    }
  }

  Future<void> disconnect() async {
    final cancellingConnection = _checkingHandshake || status == _VpnStatus.connecting || (busy && status == _VpnStatus.disconnected);
    if (busy && !cancellingConnection) return;
    if (cancellingConnection) _cancelConnectRequested = true;
    setState(() {
      busy = true;
      _connectionPingMs = null;
      _checkingHandshake = false;
    });
    try {
      await NativeXray.disconnect();
    } catch (e) {
      if (mounted) setState(() => connectionError = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> selectServer(ServerItem server) async {
    final wasConnected = connected;
    if (busy || status == _VpnStatus.connecting || status == _VpnStatus.disconnecting || server.id == selectedId) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('selectedServer', server.id);
    if (mounted) {
      setState(() {
        selectedId = server.id;
        connectionError = null;
        _connectionPingMs = null;
      });
      if (wasConnected) await connect();
    }
  }

  void message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(value),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(14),
      ),
    );
  }

  String durationText(Duration d) =>
      '${d.inHours.toString().padLeft(2, '0')}:'
      '${(d.inMinutes % 60).toString().padLeft(2, '0')}:'
      '${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  String bytesText(num n) {
    if (n < 1024) return '${n.toStringAsFixed(0)} B';
    if (n < 1048576) return '${(n / 1024).toStringAsFixed(1)} KB';
    if (n < 1073741824) return '${(n / 1048576).toStringAsFixed(1)} MB';
    return '${(n / 1073741824).toStringAsFixed(2)} GB';
  }

  String speedText(num n) => '${bytesText(n)}/s';

  // ───────────────────────────── UI ─────────────────────────────

  Vpn13Palette get _p => Vpn13Palette.of(context);

  bool get _canCancel =>
      _checkingHandshake || status == _VpnStatus.connecting || (busy && status == _VpnStatus.disconnected);

  bool get _waiting => status == _VpnStatus.disconnecting || (busy && !_canCancel);

  bool get _canSelectServer =>
      !busy && status != _VpnStatus.connecting && status != _VpnStatus.disconnecting;

  AmbientMood get _mood => connected
      ? AmbientMood.connected
      : (_canCancel || _waiting)
          ? AmbientMood.working
          : AmbientMood.idle;

  List<ServerItem> get _filteredServers => servers
      .where((s) =>
          s.name.toLowerCase().contains(_serverQuery) ||
          (s.description ?? '').toLowerCase().contains(_serverQuery))
      .toList();

  static const _bottomInset = 124.0;

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _activeTab == 0,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && _activeTab != 0 && mounted) {
            setState(() => _activeTab = 0);
          }
        },
        child: Scaffold(
          extendBody: true,
          backgroundColor: _p.background,
          body: AmbientBackground(
            mood: _mood,
            child: SafeArea(
              bottom: false,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 380),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(begin: const Offset(0, .025), end: Offset.zero).animate(animation),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey<int>(_activeTab),
                  child: switch (_activeTab) {
                    0 => _homePage(),
                    1 => _serversPage(),
                    2 => _statsPage(),
                    _ => _settingsPage(),
                  },
                ),
              ),
            ),
          ),
          bottomNavigationBar: _bottomNav(),
        ),
      );

  // ── Bottom navigation: floating glass pill ──

  Widget _bottomNav() {
    final p = _p;
    const items = [
      (Icons.power_settings_new_rounded, Icons.power_settings_new_rounded, 'خانه'),
      (Icons.public_outlined, Icons.public_rounded, 'سرورها'),
      (Icons.insights_outlined, Icons.insights_rounded, 'آمار'),
      (Icons.tune_outlined, Icons.tune_rounded, 'تنظیمات'),
    ];
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
        child: GlassCard(
          blur: true,
          radius: 28,
          color: p.isDark ? const Color(0xCC0B1224) : const Color(0xD9FFFFFF),
          borderColor: p.borderStrong,
          padding: const EdgeInsets.all(6),
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: _navItem(
                    index: i,
                    icon: items[i].$1,
                    selectedIcon: items[i].$2,
                    label: items[i].$3,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navItem({
    required int index,
    required IconData icon,
    required IconData selectedIcon,
    required String label,
  }) {
    final p = _p;
    final selectedTab = _activeTab == index;
    return Semantics(
      selected: selectedTab,
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (_activeTab == index) return;
          HapticFeedback.selectionClick();
          setState(() => _activeTab = index);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          height: 56,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            gradient: selectedTab ? Vpn13Tokens.accentGradient : null,
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              if (selectedTab)
                BoxShadow(
                  color: Vpn13Tokens.accent.withValues(alpha: .4),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                  spreadRadius: -6,
                ),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(selectedTab ? selectedIcon : icon, size: 22, color: selectedTab ? Colors.white : p.inkMuted),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selectedTab ? FontWeight.w800 : FontWeight.w600,
                  color: selectedTab ? Colors.white : p.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Shared header pieces ──

  Widget _topBar() {
    final p = _p;
    final dotColor = connected
        ? p.success
        : status == _VpnStatus.connecting || status == _VpnStatus.disconnecting || _canCancel
            ? p.warning
            : p.inkFaint;
    final label = connected
        ? 'آنلاین'
        : status == _VpnStatus.connecting
            ? 'در حال اتصال'
            : status == _VpnStatus.disconnecting
                ? 'در حال قطع'
                : 'آفلاین';
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 10),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            gradient: Vpn13Tokens.accentGradient,
            borderRadius: BorderRadius.circular(15),
            boxShadow: [
              BoxShadow(color: Vpn13Tokens.accent.withValues(alpha: .35), blurRadius: 16, spreadRadius: -4),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: Image.asset('assets/icon/vpn13_icon.jpg', width: 42, height: 42, fit: BoxFit.cover),
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('VPN13', style: TextStyle(color: p.ink, fontSize: 20, fontWeight: FontWeight.w900, height: 1.2)),
              const SizedBox(height: 2),
              Row(children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 400),
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: dotColor.withValues(alpha: .7), blurRadius: 8)],
                  ),
                ),
                const SizedBox(width: 6),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Text(
                    label,
                    key: ValueKey(label),
                    style: TextStyle(color: p.inkMuted, fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              ]),
            ],
          ),
        ),
        IconButton(
          tooltip: _darkMode ? 'فعال‌کردن تم روشن' : 'فعال‌کردن تم تیره',
          onPressed: _toggleDarkMode,
          style: IconButton.styleFrom(
            backgroundColor: p.surface,
            side: BorderSide(color: p.border),
          ),
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            transitionBuilder: (child, animation) => RotationTransition(
              turns: Tween<double>(begin: .75, end: 1).animate(animation),
              child: FadeTransition(opacity: animation, child: child),
            ),
            child: Icon(
              _darkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
              key: ValueKey(_darkMode),
              size: 20,
              color: _darkMode ? p.warning : p.inkMuted,
            ),
          ),
        ),
        const SizedBox(width: 8),
        RepaintBoundary(
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: p.border),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image(image: _vpn13FlagImage, width: 36, height: 22, fit: BoxFit.cover, gaplessPlayback: true),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _pageHeader(String eyebrow, String title, String subtitle) {
    final p = _p;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ShaderMask(
          shaderCallback: (rect) => Vpn13Tokens.accentGradient.createShader(rect),
          child: Text(eyebrow, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(height: 6),
        Text(title, style: TextStyle(color: p.ink, fontSize: 26, fontWeight: FontWeight.w900, height: 1.3)),
        const SizedBox(height: 6),
        Text(subtitle, style: TextStyle(color: p.inkMuted, fontSize: 12.5, height: 1.7)),
      ]),
    );
  }

  Widget _errorPanel(String details) => _ErrorCard(key: ValueKey(details), details: details);

  // ── Home ──

  Widget _homePage() {
    final p = _p;
    final active = connected;
    final canCancel = _canCancel;
    final waiting = _waiting;
    final statusLabel = active
        ? 'اتصال برقرار است'
        : _checkingHandshake
            ? 'در حال بررسی سرور…'
            : status == _VpnStatus.connecting
                ? 'در حال اتصال…'
                : status == _VpnStatus.disconnecting
                    ? 'در حال قطع اتصال…'
                    : 'آماده اتصال';
    final hint = selected == null
        ? 'ابتدا سرور را انتخاب کنید'
        : canCancel
            ? 'برای لغو فرایند اتصال، دکمه مرکزی را لمس کنید'
            : active
                ? 'برای قطع اتصال لمس کنید؛ برای تغییر مسیر، سرور دیگری انتخاب کنید'
                : 'برای اتصال، دکمه مرکزی را لمس کنید';
    final statusColor = active ? p.success : (canCancel || waiting) ? Vpn13Tokens.accentCyan : p.inkMuted;

    return RefreshIndicator(
      onRefresh: () => loadServers(force: true),
      child: ListView(
        primary: false,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 10, 18, _bottomInset),
        children: [
          _EntranceMotion(child: _topBar()),
          _EntranceMotion(
            delay: const Duration(milliseconds: 40),
            child: GlassCard(
              radius: 999,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              child: Row(children: [
                Icon(Icons.auto_awesome_rounded, color: p.accent, size: 16),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'اللهم صل علی محمد و آل محمد الائمه و المهدیین و سلم تسلیما',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: p.ink.withValues(alpha: .86), fontSize: 11.5, height: 1.8, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 9),
                Icon(Icons.auto_awesome_rounded, color: p.accent, size: 16),
              ]),
            ),
          ),
          const SizedBox(height: 22),
          _EntranceMotion(
            delay: const Duration(milliseconds: 90),
            child: Column(children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 400),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: statusColor.withValues(alpha: .3)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(active ? Icons.verified_user_rounded : Icons.shield_outlined, size: 14, color: statusColor),
                  const SizedBox(width: 6),
                  Text(
                    active ? 'ترافیک شما رمزنگاری شده است' : 'وضعیت امنیت اتصال',
                    style: TextStyle(color: statusColor, fontSize: 11, fontWeight: FontWeight.w800),
                  ),
                ]),
              ),
              const SizedBox(height: 10),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(begin: const Offset(0, .3), end: Offset.zero).animate(animation),
                    child: child,
                  ),
                ),
                child: Text(
                  statusLabel,
                  key: ValueKey(statusLabel),
                  style: TextStyle(color: p.ink, fontSize: 24, fontWeight: FontWeight.w900),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 4),
          _EntranceMotion(
            delay: const Duration(milliseconds: 130),
            child: Center(
              child: _PowerOrb(
                mode: active
                    ? _OrbMode.connected
                    : (canCancel || waiting)
                        ? _OrbMode.working
                        : _OrbMode.idle,
                waiting: waiting,
                cancellable: canCancel && !active,
                semanticsLabel: active ? 'قطع اتصال' : canCancel ? 'لغو اتصال' : 'اتصال',
                onTap: waiting || selected == null ? null : (active || canCancel ? disconnect : connect),
              ),
            ),
          ),
          _EntranceMotion(
            delay: const Duration(milliseconds: 170),
            child: Column(children: [
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 400),
                style: TextStyle(
                  fontFamily: Vpn13Tokens.fontFamily,
                  color: active ? p.ink : p.inkFaint,
                  fontSize: 36,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                  fontFeatures: Vpn13Tokens.tabular,
                ),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(durationText(elapsed)),
                ),
              ),
              Text('مدت اتصال', style: TextStyle(color: p.inkMuted, fontSize: 11, fontWeight: FontWeight.w600)),
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                child: _connectionPingMs == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Center(child: _pingBadge(_connectionPingMs, prefix: 'پینگ اتصال')),
                      ),
              ),
              const SizedBox(height: 10),
              Text(hint, textAlign: TextAlign.center, style: TextStyle(color: p.inkMuted, fontSize: 12, height: 1.6)),
            ]),
          ),
          const SizedBox(height: 20),
          _EntranceMotion(
            delay: const Duration(milliseconds: 210),
            child: Row(children: [
              Expanded(child: _liveSpeed('دانلود', downloadSpeed, Icons.south_rounded, Vpn13Tokens.accentCyan)),
              const SizedBox(width: 12),
              Expanded(child: _liveSpeed('آپلود', uploadSpeed, Icons.north_rounded, Vpn13Tokens.accentViolet)),
            ]),
          ),
          const SizedBox(height: 12),
          _EntranceMotion(
            delay: const Duration(milliseconds: 250),
            child: _selectedServerCard(),
          ),
          if (connectionError != null) ...[
            const SizedBox(height: 12),
            _errorPanel(connectionError!),
          ],
          if (error != null) ...[
            const SizedBox(height: 12),
            _errorPanel(error!),
          ],
          const SizedBox(height: 14),
          Center(
            child: TextButton.icon(
              onPressed: () => loadServers(force: true),
              icon: const Icon(Icons.sync_rounded, size: 18),
              label: const Text('به‌روزرسانی فهرست سرورها'),
            ),
          ),
          Center(
            child: Text('VPN13  •  Xray Core', style: TextStyle(color: p.inkFaint, fontSize: 11, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Widget _liveSpeed(String label, num speed, IconData icon, Color color) {
    final p = _p;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      radius: Vpn13Tokens.radiusMd,
      child: Row(children: [
        IconBadge(icon: icon, color: color, size: 36),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(color: p.inkMuted, fontSize: 11, fontWeight: FontWeight.w600)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  speedText(speed),
                  style: TextStyle(color: p.ink, fontSize: 16, fontWeight: FontWeight.w800, fontFeatures: Vpn13Tokens.tabular),
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _selectedServerCard() {
    final p = _p;
    final server = selected;
    return GlassCard(
      onTap: _openServerSheet,
      radius: Vpn13Tokens.radiusLg,
      padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
      child: Row(children: [
        if (server == null)
          IconBadge(icon: Icons.public_rounded, color: p.accent, size: 46)
        else
          _serverAvatar(server, size: 46, highlighted: true),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('مسیر اتصال شما', style: TextStyle(color: p.inkMuted, fontSize: 11, fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            Text(
              server?.name ?? 'هنوز سروری انتخاب نشده',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.ink, fontSize: 15, fontWeight: FontWeight.w800),
            ),
            if (server?.description?.isNotEmpty == true)
              Text(
                server!.description!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.inkFaint, fontSize: 11),
              ),
          ]),
        ),
        if (server != null && (_connectionPingMs != null || _pingResults[server.id] != null)) ...[
          _pingBadge(_connectionPingMs ?? _pingResults[server.id]),
          const SizedBox(width: 6),
        ],
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(color: p.accentSoft, shape: BoxShape.circle),
          child: Icon(Icons.unfold_more_rounded, color: p.accent, size: 20),
        ),
      ]),
    );
  }

  // ── Servers ──

  Future<void> _openServerSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .75,
        minChildSize: .45,
        maxChildSize: .95,
        builder: (context, scrollController) => ValueListenableBuilder<int>(
          valueListenable: _uiRevision,
          builder: (context, _, _) => ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 28),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('انتخاب سرور', style: TextStyle(color: _p.ink, fontSize: 20, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 2),
                      Text('${servers.length} سرور در دسترس', style: TextStyle(color: _p.inkMuted, fontSize: 12)),
                    ]),
                  ),
                  IconButton(
                    tooltip: 'بستن',
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    style: IconButton.styleFrom(backgroundColor: _p.surface),
                    icon: Icon(Icons.close_rounded, color: _p.inkMuted),
                  ),
                ]),
              ),
              ..._serverListChildren(sheetContext: sheetContext),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _serverListChildren({BuildContext? sheetContext}) {
    final p = _p;
    final filtered = _filteredServers;
    return [
      TextField(
        controller: _searchController,
        onChanged: (value) => setState(() => _serverQuery = value.trim().toLowerCase()),
        style: TextStyle(color: p.ink, fontSize: 14),
        decoration: InputDecoration(
          hintText: 'جستجوی کشور یا نام سرور…',
          prefixIcon: Icon(Icons.search_rounded, color: p.accent),
          suffixIcon: _serverQuery.isEmpty
              ? null
              : IconButton(
                  tooltip: 'پاک کردن',
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _serverQuery = '');
                  },
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
        ),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: _pillAction(
            icon: Icons.bolt_rounded,
            label: 'تست همه',
            busy: _testingAll,
            onTap: _testingAll || servers.isEmpty ? null : _testAllServers,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _pillAction(
            icon: Icons.refresh_rounded,
            label: 'به‌روزرسانی فهرست',
            busy: loading && servers.isNotEmpty,
            onTap: loading ? null : () => loadServers(force: true),
          ),
        ),
      ]),
      const SizedBox(height: 14),
      SectionLabel('${servers.length} سرور در فهرست'),
      if (loading && servers.isEmpty)
        const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
      else if (filtered.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Column(children: [
            Icon(Icons.travel_explore_rounded, size: 40, color: p.inkFaint),
            const SizedBox(height: 8),
            Text('سروری با این عبارت پیدا نشد.', style: TextStyle(color: p.inkMuted)),
          ]),
        )
      else
        for (var i = 0; i < filtered.length; i++)
          _EntranceMotion(
            key: ValueKey('server-${filtered[i].id}'),
            delay: Duration(milliseconds: math.min(i, 8) * 35),
            child: _serverTile(filtered[i], sheetContext: sheetContext),
          ),
      if (error != null) ...[const SizedBox(height: 10), _errorPanel(error!)],
    ];
  }

  Widget _pillAction({required IconData icon, required String label, required bool busy, VoidCallback? onTap}) {
    final p = _p;
    return GlassCard(
      onTap: onTap,
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        busy
            ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: p.accent))
            : Icon(icon, size: 18, color: onTap == null ? p.inkFaint : p.accent),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: onTap == null ? p.inkFaint : p.ink, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
        ),
      ]),
    );
  }

  Widget _serverAvatar(ServerItem server, {double size = 44, bool highlighted = false}) {
    final p = _p;
    final flag = _serverFlag(server);
    if (flag != null) {
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: p.surfaceStrong,
          shape: BoxShape.circle,
          border: Border.all(color: highlighted ? p.accent.withValues(alpha: .5) : p.border, width: 1.4),
        ),
        child: Text(flag, style: TextStyle(fontSize: size * .5, height: 1.1)),
      );
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: highlighted ? Vpn13Tokens.accentGradient : null,
        color: highlighted ? null : p.accentSoft,
        borderRadius: BorderRadius.circular(size * .32),
        border: Border.all(color: p.accent.withValues(alpha: .25)),
      ),
      child: Text(
        _protocolTag(server),
        style: TextStyle(
          color: highlighted ? Colors.white : p.accent,
          fontSize: size * .28,
          fontWeight: FontWeight.w900,
          letterSpacing: .5,
        ),
      ),
    );
  }

  Widget _pingBadge(int? ping, {bool testing = false, String? prefix}) {
    final p = _p;
    final Color color;
    final String text;
    if (testing) {
      color = p.accent;
      text = 'در حال تست';
    } else if (ping == null) {
      color = p.inkFaint;
      text = 'تست نشده';
    } else if (ping < 0) {
      color = p.danger;
      text = 'بدون پاسخ';
    } else {
      color = ping <= 250 ? p.success : ping <= 600 ? p.warning : p.danger;
      text = '$ping ms';
    }
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: .28)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (testing)
          SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 1.6, color: color))
        else
          Icon(Icons.signal_cellular_alt_rounded, size: 12, color: color),
        const SizedBox(width: 5),
        if (prefix != null) Text('$prefix: ', style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600)),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Text(text, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800, fontFeatures: Vpn13Tokens.tabular)),
        ),
      ]),
    );
  }

  Widget _serverTile(ServerItem server, {BuildContext? sheetContext}) {
    final p = _p;
    final chosen = server.id == selectedId;
    final testing = _pingTesting.contains(server.id);
    final ping = _pingResults[server.id];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        radius: 20,
        color: chosen ? p.accentSoft : p.surface,
        borderColor: chosen ? p.accent.withValues(alpha: .55) : p.border,
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
        onTap: _canSelectServer
            ? () {
                HapticFeedback.selectionClick();
                if (sheetContext != null) Navigator.of(sheetContext).pop();
                selectServer(server);
              }
            : null,
        child: Row(children: [
          _serverAvatar(server, highlighted: chosen),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(server.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.ink, fontSize: 14, fontWeight: FontWeight.w800)),
              if (server.description?.isNotEmpty == true)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(server.description!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.inkMuted, fontSize: 11)),
                ),
              const SizedBox(height: 7),
              _pingBadge(ping, testing: testing),
            ]),
          ),
          IconButton(
            tooltip: 'تست پینگ',
            onPressed: testing || _testingAll ? null : () => _testServer(server),
            icon: Icon(Icons.speed_rounded, color: testing || _testingAll ? p.inkFaint : p.accent),
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: chosen ? Vpn13Tokens.accentGradient : null,
              border: chosen ? null : Border.all(color: p.borderStrong, width: 1.6),
            ),
            child: chosen ? const Icon(Icons.check_rounded, size: 16, color: Colors.white) : null,
          ),
          const SizedBox(width: 6),
        ]),
      ),
    );
  }

  Widget _serversPage() => ListView(
        primary: false,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 10, 18, _bottomInset),
        children: [
          _topBar(),
          _pageHeader('نقاط دسترسی', 'سرور موردنظرت را انتخاب کن', 'فهرست زنده از مخزن VPN13؛ پینگ با درخواست واقعی از هسته اتصال اندازه‌گیری می‌شود.'),
          ..._serverListChildren(),
        ],
      );

  // ── Stats ──

  Widget _statsPage() {
    final p = _p;
    return ListView(
      primary: false,
      padding: const EdgeInsets.fromLTRB(18, 10, 18, _bottomInset),
      children: [
        _topBar(),
        _pageHeader('مرکز داده‌ها', 'مصرف و عملکرد', 'آمار از رویدادهای واقعی سرویس دریافت می‌شود؛ هنگام قطع اتصال سرعت زنده صفر است.'),
        _EntranceMotion(
          child: GlassCard(
            radius: Vpn13Tokens.radiusXl,
            padding: const EdgeInsets.all(20),
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [
                Vpn13Tokens.accent.withValues(alpha: p.isDark ? .32 : .16),
                Vpn13Tokens.accentViolet.withValues(alpha: p.isDark ? .18 : .10),
                Vpn13Tokens.accentCyan.withValues(alpha: p.isDark ? .10 : .08),
              ],
            ),
            borderColor: Vpn13Tokens.accent.withValues(alpha: .35),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('مجموع ترافیک این نشست', style: TextStyle(color: p.inkMuted, fontSize: 12, fontWeight: FontWeight.w600))),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: (connected ? p.success : p.inkFaint).withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.circle, size: 7, color: connected ? p.success : p.inkFaint),
                    const SizedBox(width: 5),
                    Text(connected ? 'زنده' : 'آفلاین', style: TextStyle(color: connected ? p.success : p.inkFaint, fontSize: 11, fontWeight: FontWeight.w800)),
                  ]),
                ),
              ]),
              const SizedBox(height: 10),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(bytesText(uploadTotal + downloadTotal), style: TextStyle(color: p.ink, fontSize: 34, fontWeight: FontWeight.w900, fontFeatures: Vpn13Tokens.tabular)),
              ),
              const SizedBox(height: 4),
              Text(connected ? 'در حال دریافت آمار زنده' : 'برای مشاهده آمار زنده متصل شوید', style: TextStyle(color: p.inkMuted, fontSize: 12)),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        _EntranceMotion(
          delay: const Duration(milliseconds: 70),
          child: Row(children: [
            Expanded(child: _statTile('دانلود', speedText(downloadSpeed), bytesText(downloadTotal), Icons.south_rounded, Vpn13Tokens.accentCyan)),
            const SizedBox(width: 12),
            Expanded(child: _statTile('آپلود', speedText(uploadSpeed), bytesText(uploadTotal), Icons.north_rounded, Vpn13Tokens.accentViolet)),
          ]),
        ),
        const SizedBox(height: 12),
        _EntranceMotion(
          delay: const Duration(milliseconds: 140),
          child: GlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(children: [
              _statLine(Icons.shield_outlined, 'وضعیت تونل', connected ? 'متصل' : status == _VpnStatus.connecting ? 'در حال اتصال' : 'قطع', connected ? p.success : p.inkMuted),
              Divider(color: p.border, height: 1),
              _statLine(Icons.schedule_rounded, 'مدت اتصال', durationText(elapsed), p.ink, ltr: true),
              Divider(color: p.border, height: 1),
              _statLine(Icons.dns_rounded, 'سرور انتخاب‌شده', selected?.name ?? 'انتخاب نشده', p.ink),
              Divider(color: p.border, height: 1),
              _statLine(Icons.network_ping_rounded, 'پینگ آخرین اتصال', _connectionPingMs == null ? '—' : '$_connectionPingMs ms', p.accent, ltr: true),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        if (connected)
          OutlinedButton.icon(
            onPressed: () => NativeXray.status().then(_handleNativeEvent),
            icon: const Icon(Icons.sync_rounded),
            label: const Text('به‌روزرسانی وضعیت'),
          ),
        if (connectionError != null) ...[const SizedBox(height: 10), _errorPanel(connectionError!)],
      ],
    );
  }

  Widget _statTile(String title, String speed, String total, IconData icon, Color color) {
    final p = _p;
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          IconBadge(icon: icon, color: color, size: 36),
          const Spacer(),
          Text(title, style: TextStyle(color: p.inkMuted, fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 14),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Text(speed, style: TextStyle(color: p.ink, fontSize: 20, fontWeight: FontWeight.w900, fontFeatures: Vpn13Tokens.tabular)),
          ),
        ),
        const SizedBox(height: 4),
        Text('کل: $total', style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
      ]),
    );
  }

  Widget _statLine(IconData icon, String label, String value, Color valueColor, {bool ltr = false}) {
    final p = _p;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Row(children: [
        Icon(icon, size: 18, color: p.inkFaint),
        const SizedBox(width: 10),
        Expanded(child: Text(label, style: TextStyle(color: p.inkMuted, fontSize: 12.5))),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            textDirection: ltr ? TextDirection.ltr : null,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: valueColor, fontSize: 13, fontWeight: FontWeight.w800, fontFeatures: Vpn13Tokens.tabular),
          ),
        ),
      ]),
    );
  }

  // ── Settings ──

  Widget _settingsCard({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required List<Widget> children,
  }) {
    final p = _p;
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconBadge(icon: icon, color: color, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.ink)),
              const SizedBox(height: 3),
              Text(subtitle, style: TextStyle(fontSize: 12, height: 1.65, color: p.inkMuted)),
            ]),
          ),
        ]),
        if (children.isNotEmpty) const SizedBox(height: 14),
        ...children,
      ]),
    );
  }

  Widget _settingsPage() {
    final p = _p;
    const presets = [('Cloudflare', '1.1.1.1'), ('Google', '8.8.8.8'), ('Quad9', '9.9.9.9')];
    final excludedLabels = excludedApps
        .map((pkg) => installedApps.firstWhere((a) => a['package'] == pkg, orElse: () => {'label': pkg})['label'] ?? pkg)
        .toList();
    return ListView(
      primary: false,
      padding: const EdgeInsets.fromLTRB(18, 10, 18, _bottomInset),
      children: [
        _EntranceMotion(child: _topBar()),
        _pageHeader('شخصی‌سازی', 'تنظیمات', 'ظاهر برنامه، DNS، برنامه‌های خارج از تونل و عیب‌یابی را از اینجا مدیریت کنید.'),
        const SectionLabel('ظاهر'),
        _EntranceMotion(
          delay: const Duration(milliseconds: 40),
          child: GlassCard(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            onTap: _toggleDarkMode,
            child: Row(children: [
              IconBadge(icon: _darkMode ? Icons.dark_mode_rounded : Icons.light_mode_rounded, color: _darkMode ? Vpn13Tokens.accentViolet : p.warning, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('تم تیره', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.ink)),
                  Text(_darkMode ? 'ظاهر تیره و کم‌نور فعال است' : 'ظاهر روشن فعال است', style: TextStyle(fontSize: 12, color: p.inkMuted)),
                ]),
              ),
              Switch(value: _darkMode, onChanged: (_) => _toggleDarkMode()),
            ]),
          ),
        ),
        const SizedBox(height: 18),
        const SectionLabel('شبکه'),
        _EntranceMotion(
          delay: const Duration(milliseconds: 90),
          child: _settingsCard(
            icon: Icons.dns_rounded,
            color: p.accent,
            title: 'Remote DNS (Xray)',
            subtitle: 'درخواست‌های DNS پورت 53 از داخل تونل Xray و با TCP به این سرور ارسال می‌شوند. برای اعمال، اتصال را دوباره برقرار کنید.',
            children: [
              TextField(
                controller: _dnsController,
                textDirection: TextDirection.ltr,
                keyboardType: TextInputType.url,
                autocorrect: false,
                enableSuggestions: false,
                style: TextStyle(color: p.ink, fontSize: 15, fontWeight: FontWeight.w700),
                decoration: const InputDecoration(
                  labelText: 'آدرس DNS دلخواه',
                  hintText: 'مثلاً 1.1.1.1 یا dns.google',
                  prefixIcon: Icon(Icons.language_rounded),
                ),
                onChanged: (value) => setState(() => _dnsDraft = value.trim()),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in presets)
                    ChoiceChip(
                      label: Text('${preset.$1}  ${preset.$2}'),
                      selected: _dnsDraft == preset.$2,
                      showCheckmark: false,
                      avatar: _dnsDraft == preset.$2 ? Icon(Icons.check_circle_rounded, size: 16, color: p.accent) : null,
                      onSelected: (_) => setState(() {
                        _dnsDraft = preset.$2;
                        _dnsController.text = preset.$2;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              GradientButton(
                onPressed: _saveDnsAddress,
                height: 50,
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.save_rounded),
                  SizedBox(width: 8),
                  Text('ذخیره DNS'),
                ]),
              ),
              const SizedBox(height: 10),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('DNS فعال: ', style: TextStyle(color: p.inkMuted, fontSize: 12)),
                Text(dnsAddress, textDirection: TextDirection.ltr, style: TextStyle(color: p.accent, fontSize: 12, fontWeight: FontWeight.w800)),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const SectionLabel('تونل'),
        _EntranceMotion(
          delay: const Duration(milliseconds: 140),
          child: _settingsCard(
            icon: Icons.call_split_rounded,
            color: Vpn13Tokens.accentCyan,
            title: 'برنامه‌های خارج از VPN',
            subtitle: 'ترافیک این برنامه‌ها از تونل VPN عبور نمی‌کند.',
            children: [
              OutlinedButton.icon(
                onPressed: _chooseExcludedApps,
                icon: appsLoading
                    ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: p.accent))
                    : const Icon(Icons.apps_rounded),
                label: Text('انتخاب برنامه‌ها (${excludedApps.length})'),
              ),
              if (excludedLabels.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final label in excludedLabels)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: p.surfaceStrong,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: p.border),
                        ),
                        child: Text(label, style: TextStyle(fontSize: 11.5, color: p.inkMuted, fontWeight: FontWeight.w600)),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        const SectionLabel('پشتیبانی'),
        _EntranceMotion(
          delay: const Duration(milliseconds: 190),
          child: _settingsCard(
            icon: Icons.bug_report_outlined,
            color: p.warning,
            title: 'عیب‌یابی اتصال',
            subtitle: 'زمان‌بندی مراحل Xray، Aether و Psiphon برای بررسی کندی اتصال ثبت می‌شود. گزارش شامل کانفیگ، آدرس سرور یا رمز ورود نیست.',
            children: [
              OutlinedButton.icon(
                onPressed: _shareDiagnostics,
                icon: const Icon(Icons.ios_share_rounded),
                label: const Text('ارسال گزارش عیب‌یابی'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.info_outline_rounded, size: 14, color: p.inkFaint),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              'برای اعمال DNS و فهرست استثناها، اتصال فعلی را قطع و دوباره وصل کنید.',
              textAlign: TextAlign.center,
              style: TextStyle(color: p.inkFaint, fontSize: 11.5),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Center(child: Text('VPN13', style: TextStyle(color: p.inkFaint, fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: 2))),
      ],
    );
  }

  bool _isAetherServer(ServerItem? server) =>
      server?.config.trimLeft().toLowerCase().startsWith('aether://') ?? false;

  void _startConnectionPingMonitor() {
    _pingRefreshTimer?.cancel();
    if (!_isAetherServer(selected)) return;
    _refreshConnectionPing();
    _pingRefreshTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _refreshConnectionPing(),
    );
  }

  Future<void> _refreshConnectionPing() async {
    final server = selected;
    if (!connected || !_isAetherServer(server) || _connectionPingInFlight) return;
    _connectionPingInFlight = true;
    try {
      final delay = await NativeXray.measureAetherPing(server!.config);
      if (mounted && connected && selectedId == server.id) {
        setState(() => _connectionPingMs = delay);
      }
    } catch (_) {
      // Keep the last successful value visible; the next scheduled probe retries.
    } finally {
      _connectionPingInFlight = false;
    }
  }

  Future<void> _runPingTest(ServerItem server) async {
    if (!mounted) return;
    setState(() => _pingTesting.add(server.id));
    try {
      final isAether = _isAetherServer(server);
      final delay = isAether
          ? await NativeXray.measureAetherPing(server.config)
          : await NativeXray.measureOutboundDelay(
              EngineRouter.toXrayConfiguration(
                server.config,
                remoteDns: dnsAddress,
              ),
            );
      if (mounted) {
        setState(() {
          _pingResults[server.id] = delay;
          if (selectedId == server.id && connected) _connectionPingMs = delay;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _pingResults[server.id] = -1);
    } finally {
      if (mounted) setState(() => _pingTesting.remove(server.id));
    }
  }

  Future<void> _testServer(ServerItem server) async {
    if (_testingAll || _pingTesting.contains(server.id)) return;
    await _runPingTest(server);
  }

  Future<void> _testAllServers() async {
    if (_testingAll || servers.isEmpty) return;
    setState(() => _testingAll = true);
    try {
      for (final server in servers) {
        if (!mounted) return;
        await _runPingTest(server);
      }
    } finally {
      if (mounted) setState(() => _testingAll = false);
    }
  }


  Future<void> loadInstalledApps() async {
    setState(() => appsLoading = true);
    try {
      final apps = await NativeXray.installedApps();
      if (mounted) setState(() => installedApps = apps);
    } catch (e) {
      if (mounted) message('دریافت برنامه‌ها ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => appsLoading = false);
    }
  }

  Future<void> _chooseExcludedApps() async {
    if (installedApps.isEmpty && !appsLoading) await loadInstalledApps();
    if (!mounted) return;
    final draft = Set<String>.from(excludedApps);
    await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: Text('برنامه‌های خارج از تونل'),
        content: SizedBox(width: double.maxFinite, height: 440, child: appsLoading
          ? Center(child: CircularProgressIndicator())
          : ListView(children: installedApps.map((app) {
              final pkg = app['package']!;
              return CheckboxListTile(
                dense: true, value: draft.contains(pkg),
                title: Text(app['label'] ?? pkg, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(pkg, maxLines: 1, overflow: TextOverflow.ellipsis),
                onChanged: (v) => setDialogState(() { if (v == true) draft.add(pkg); else draft.remove(pkg); }),
              );
            }).toList())),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text('لغو')),
          FilledButton(onPressed: () async {
            setState(() { excludedApps..clear()..addAll(draft); });
            final p = await SharedPreferences.getInstance();
            await p.setStringList('excludedApps', excludedApps.toList());
            if (dialogContext.mounted) Navigator.pop(dialogContext);
          }, child: Text('ذخیره')),
        ],
      ),
    ));
  }

  Future<void> _shareDiagnostics() async {
    try {
      await NativeXray.shareDiagnostics();
    } catch (e) {
      if (mounted) message('ساخت گزارش عیب‌یابی ناموفق بود: $e');
    }
  }

  Future<void> _saveDnsAddress() async {
    final value = _dnsDraft.trim();
    final parsedIp = InternetAddress.tryParse(value);
    final hostname = value.endsWith('.') ? value.substring(0, value.length - 1) : value;
    final labels = hostname.split('.');
    final validHost = hostname.length <= 253 &&
        labels.isNotEmpty &&
        labels.every((label) =>
            label.isNotEmpty &&
            label.length <= 63 &&
            RegExp(r'^[a-zA-Z0-9](?:[a-zA-Z0-9-]*[a-zA-Z0-9])?$')
                .hasMatch(label));
    if (value.isEmpty || (parsedIp == null && !validHost)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('آدرس DNS معتبر نیست؛ IP یا نام میزبان وارد کنید.')),
      );
      return;
    }
    final normalized = parsedIp?.type == InternetAddressType.IPv6
        ? value.replaceAll('[', '').replaceAll(']', '')
        : value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('dnsAddress', normalized);
    if (!mounted) return;
    setState(() {
      dnsAddress = normalized;
      _dnsDraft = normalized;
      _dnsController.text = normalized;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('DNS ذخیره شد؛ برای اعمال، اتصال را قطع و دوباره وصل کنید.')),
    );
  }

  Future<void> _toggleDarkMode() async {
    final next = !_darkMode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('vpn13_dark_mode', next);
    vpn13DarkMode.value = next;
    if (!mounted) return;
    setState(() => _darkMode = next);
  }
}
