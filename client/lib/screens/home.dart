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
import '../services/connection_diagnostics.dart';
import '../services/engine_router.dart';
import '../services/native_xray.dart';
import '../theme.dart';
import '../widgets/brand.dart';
import '../widgets/girih.dart';
import '../widgets/premium.dart';

/// App-wide theme switch; persisted under the `vpn13_dark_mode` preference.
/// The premium dark look is the default.
final ValueNotifier<bool> vpn13DarkMode = ValueNotifier<bool>(true);

enum _VpnStatus { disconnected, connecting, connected, disconnecting }

// Reuse one decoded image provider; HomeScreen rebuilds frequently for live stats.
final ImageProvider _vpn13FlagImage = MemoryImage(base64Decode(vpn13FlagBase64));

enum _OrbMode { idle, working, connected }

/// «شمسه» — the connect control.
///
/// * idle: eight glazed tiles hover slightly apart, outlined in gold.
/// * working: the tiles drift in and lock, a bright arc traces the rim while
///   the tunnel forms (tap again to cancel).
/// * connected: the star is locked and glazed turquoise-gold; a thin
///   16-point halo turns very slowly behind it.
class _Shamseh extends StatefulWidget {
  const _Shamseh({
    required this.mode,
    required this.waiting,
    required this.cancellable,
    required this.onTap,
    required this.semanticsLabel,
    required this.size,
  });

  final _OrbMode mode;
  final bool waiting;
  final bool cancellable;
  final VoidCallback? onTap;
  final String semanticsLabel;
  final double size;

  @override
  State<_Shamseh> createState() => _ShamsehState();
}

class _ShamsehState extends State<_Shamseh> with TickerProviderStateMixin {
  late final AnimationController _settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final AnimationController _glaze = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late final AnimationController _trace = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  late final AnimationController _halo = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 60),
  );
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _Shamseh oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode) _sync();
  }

  void _sync() {
    switch (widget.mode) {
      case _OrbMode.idle:
        _settle.animateTo(.5, curve: Curves.easeOutCubic);
        _glaze.animateTo(0, curve: Curves.easeOut);
        _trace.stop();
        _halo.stop();
      case _OrbMode.working:
        _settle.animateTo(.62, curve: Curves.easeOutCubic);
        _glaze.animateTo(0, curve: Curves.easeOut);
        if (!_trace.isAnimating) _trace.repeat();
        _halo.stop();
      case _OrbMode.connected:
        _settle.animateTo(1, curve: Curves.easeOutBack);
        _glaze.animateTo(1, curve: Curves.easeOutCubic);
        _trace.stop();
        if (!_halo.isAnimating) _halo.repeat();
    }
  }

  @override
  void dispose() {
    _settle.dispose();
    _glaze.dispose();
    _trace.dispose();
    _halo.dispose();
    super.dispose();
  }

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final p = Vpn13Palette.of(context);
    final mode = widget.mode;
    final enabled = widget.onTap != null;
    final connected = mode == _OrbMode.connected;
    final working = mode == _OrbMode.working;
    final line = connected ? p.success : p.accent;
    final IconData icon;
    final String label;
    if (widget.waiting) {
      icon = Icons.hourglass_top_rounded;
      label = 'صبر کنید';
    } else if (widget.cancellable) {
      icon = Icons.close_rounded;
      label = 'لغو';
    } else if (connected) {
      icon = Icons.verified_user_rounded;
      label = 'قطع';
    } else {
      icon = Icons.power_settings_new_rounded;
      label = 'اتصال';
    }
    final wellSize = widget.size * .40;

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticsLabel,
      child: GestureDetector(
        onTapDown: enabled ? (_) => _setPressed(true) : null,
        onTapUp: enabled ? (_) => _setPressed(false) : null,
        onTapCancel: enabled ? () => _setPressed(false) : null,
        onTap: enabled
            ? () {
                HapticFeedback.mediumImpact();
                widget.onTap!();
              }
            : null,
        child: AnimatedScale(
          scale: _pressed ? .95 : 1,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          child: SizedBox.square(
            dimension: widget.size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_settle, _glaze, _trace, _halo]),
                    builder: (context, _) {
                      final breathe = working ? (.5 - .5 * math.cos(_trace.value * 2 * math.pi)) : 0.0;
                      return CustomPaint(
                        size: Size.square(widget.size),
                        painter: ShamsehPainter(
                          assembly: (_settle.value + breathe * .38).clamp(0, 1).toDouble(),
                          fill: _glaze.value,
                          spin: connected ? _halo.value : _trace.value * .15,
                          trace: _trace.value,
                          showTrace: working,
                          lineColor: line,
                          ringColor: p.accent.withValues(alpha: p.isDark ? .45 : .55),
                          haloColor: connected ? p.success : p.accent,
                          fillColors: p.isDark
                              ? const [Color(0xFF7FF0CF), Color(0xFF2BB3A8), Color(0xFFB98A35)]
                              : const [Color(0xFF9BE7D2), Color(0xFF2BB3A8), Color(0xFFD8A443)],
                        ),
                      );
                    },
                  ),
                ),
                // The octagonal well with the action label.
                AnimatedContainer(
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeOutCubic,
                  width: wellSize,
                  height: wellSize,
                  decoration: ShapeDecoration(
                    color: connected
                        ? (p.isDark ? const Color(0xFF0B2B27) : const Color(0xFFFFFCF6))
                        : (p.isDark ? const Color(0xFF0C2624) : const Color(0xFFFFFCF6)),
                    shape: OctagonBorder(side: BorderSide(color: line.withValues(alpha: .7), width: 1.4)),
                    shadows: [
                      BoxShadow(color: line.withValues(alpha: connected ? .35 : .18), blurRadius: 24, spreadRadius: -4),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 280),
                        transitionBuilder: (child, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: child)),
                        child: Icon(icon, key: ValueKey(icon), size: wellSize * .34, color: enabled || widget.waiting ? line : p.inkFaint),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        label,
                        style: TextStyle(
                          color: enabled || widget.waiting ? p.ink : p.inkFaint,
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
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
  // Recent download speeds for the observatory trace (presentation only).
  final List<double> _speedHistory = [];
  // Context of an open chamber, so snack bars show above the sheet.
  BuildContext? _chamberContext;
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
        if (stateName == 'connected') {
          connectionError = null;
          _speedHistory.add(downloadSpeed.toDouble());
          if (_speedHistory.length > 48) _speedHistory.removeAt(0);
        }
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
    // Every attempt is logged, including failures before the VPN service
    // starts (parse errors, permissions, the pre-connect test); otherwise the
    // diagnostics export shows "No connection events recorded yet.".
    var stage = 'parse';
    unawaited(NativeXray.recordDiagnostic(
      'connect_attempt',
      ConnectionDiagnostics.describeProfile(server.config),
    ));
    try {
      final xrayConfig = EngineRouter.toXrayConfiguration(server.config, remoteDns: dnsAddress);
      unawaited(NativeXray.recordDiagnostic(
        'profile_parsed',
        ConnectionDiagnostics.describeXrayConfig(xrayConfig),
      ));
      stage = 'notification_permission';
      try {
        final notifications = await NativeXray.requestNotificationPermission();
        unawaited(NativeXray.recordDiagnostic('notification_permission', 'granted=$notifications'));
      } catch (e) {
        // A notification prompt problem must not block the VPN itself.
        unawaited(NativeXray.recordDiagnostic(
          'notification_permission_error',
          ConnectionDiagnostics.sanitize(e),
        ));
      }
      if (_cancelConnectRequested || !mounted) {
        unawaited(NativeXray.recordDiagnostic('connect_cancelled', 'stage=$stage'));
        return;
      }
      stage = 'vpn_permission';
      final permissionGranted = await NativeXray.requestPermission();
      unawaited(NativeXray.recordDiagnostic('vpn_permission', 'granted=$permissionGranted'));
      if (_cancelConnectRequested || !mounted) {
        unawaited(NativeXray.recordDiagnostic('connect_cancelled', 'stage=$stage'));
        return;
      }
      if (!permissionGranted) {
        throw Exception('مجوز VPN صادر نشد.');
      }

      // Aether exposes its SOCKS listener only after the native process starts;
      // probing it before startup would always fail.
      if (!isAether) {
        stage = 'preconnect_test';
        // The pre-connect probe is advisory. It runs a separate Core instance
        // with a fixed probe URL (two attempts of up to 12 s each natively), so
        // a slow or filtered probe must not block a server that works for
        // real traffic — other clients connect without such a gate.
        try {
          final delay = await NativeXray.measureOutboundDelay(xrayConfig)
              .timeout(const Duration(seconds: 30));
          unawaited(NativeXray.recordDiagnostic('preconnect_test_ok', 'delay_ms=$delay'));
          if (!mounted || _cancelConnectRequested) {
            unawaited(NativeXray.recordDiagnostic('connect_cancelled', 'stage=$stage'));
            return;
          }
          setState(() => _connectionPingMs = delay);
        } catch (e) {
          final detail = e is TimeoutException
              ? 'timeout_s=30'
              : ConnectionDiagnostics.sanitize(e);
          unawaited(NativeXray.recordDiagnostic(
            'preconnect_test_failed',
            '$detail continuing=true',
          ));
          if (mounted && !_cancelConnectRequested) {
            message('آزمایش اولیه سرور پاسخ نداد؛ اتصال ادامه می‌یابد.');
          }
        }
      }
      if (!mounted || _cancelConnectRequested) {
        unawaited(NativeXray.recordDiagnostic('connect_cancelled', 'stage=$stage'));
        return;
      }
      setState(() => _checkingHandshake = false);

      stage = 'start_service';
      unawaited(NativeXray.recordDiagnostic('service_start_requested', 'aether=$isAether'));
      await NativeXray.connect(
        config: xrayConfig,
        profileName: server.name,
        dnsAddress: dnsAddress,
        excludedApps: excludedApps.toList(),
        aetherLink: isAether ? server.config : null,
      );
    } catch (e) {
      unawaited(NativeXray.recordDiagnostic(
        'connect_failed',
        'stage=$stage error_type=${e.runtimeType} error=${ConnectionDiagnostics.sanitize(e)}',
      ));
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

  ScaffoldMessengerState get _messenger {
    final chamber = _chamberContext;
    if (chamber != null && chamber.mounted) return ScaffoldMessenger.of(chamber);
    return ScaffoldMessenger.of(context);
  }

  void message(String value) {
    _messenger.showSnackBar(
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

  static const _salavat = 'اللهم صل علی محمد و آل محمد الائمه و المهدیین و سلم تسلیما';
  static const _cornerSize = 76.0;
  static const _dockSize = 116.0;

  // ───────────────────────── Layout: «ترنج و لچک» ─────────────────────────
  //
  // The screen is composed like a carpet / tiled book cover:
  //   top corners  (لچک)  → brand + status, and the «البیعة لله» flag
  //   inscription  (کتیبه) → the salavat
  //   medallion    (ترنج)  → connect / cancel / disconnect
  //   bottom corners (لچک) → server chamber (thumb side) and settings
  //   bottom cartouche     → live traffic, opens the observatory (آمار)
  // Secondary screens open as mihrab-arched chambers rising from below.

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return Scaffold(
      backgroundColor: p.background,
      body: AmbientBackground(
        mood: _mood,
        child: SafeArea(
          child: Column(
            children: [
              _crown(),
              Expanded(child: _field()),
              _dock(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _corner({
    required Alignment corner,
    required double size,
    required Widget child,
    VoidCallback? onTap,
    String? semantics,
    double highlight = 0,
  }) {
    final p = _p;
    Widget body = SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: LachakPainter(
          corner: corner,
          fill: p.isDark ? const Color(0xFF0D2C2A) : const Color(0xFFFFFAF0),
          line: p.accent.withValues(alpha: p.isDark ? .55 : .65),
          highlight: highlight,
        ),
        child: child,
      ),
    );
    if (onTap != null) {
      body = ClipPath(
        clipper: QuarterDiscClipper(corner),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(onTap: onTap, child: body),
        ),
      );
    }
    return Semantics(button: onTap != null, label: semantics, child: body);
  }

  Widget _crown() {
    final p = _p;
    final dotColor = connected
        ? p.success
        : status == _VpnStatus.connecting || status == _VpnStatus.disconnecting || _canCancel
            ? p.warning
            : p.inkFaint;
    final label = connected
        ? 'آنلاین'
        : status == _VpnStatus.connecting || _canCancel
            ? 'در حال اتصال'
            : status == _VpnStatus.disconnecting
                ? 'در حال قطع'
                : 'آفلاین';
    return SizedBox(
      height: _cornerSize,
      child: Stack(
        children: [
          // Brand corner (top-right, reading start).
          Positioned(
            top: 0,
            right: 0,
            child: _corner(
              corner: Alignment.topRight,
              size: _cornerSize,
              child: Stack(children: [
                const Positioned(
                  top: 5,
                  right: 5,
                  child: Vpn13Mark(size: 50),
                ),
              ]),
            ),
          ),
          Positioned(
            top: 12,
            right: _cornerSize + 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Vpn13Wordmark(fontSize: 20, letterSpacing: .5),
                const SizedBox(height: 4),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 400),
                    width: 8,
                    height: 8,
                    decoration: ShapeDecoration(color: dotColor, shape: const OctagonBorder()),
                  ),
                  const SizedBox(width: 6),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: Text(label, key: ValueKey(label), style: TextStyle(color: p.inkMuted, fontSize: 11.5, fontWeight: FontWeight.w700)),
                  ),
                ]),
              ],
            ),
          ),
          // Flag corner (top-left): «البیعة لله».
          Positioned(
            top: 0,
            left: 0,
            child: _corner(
              corner: Alignment.topLeft,
              size: _cornerSize,
              semantics: 'پرچم البیعة لله',
              child: Stack(children: [
                Positioned(
                  top: 12,
                  left: 9,
                  child: RepaintBoundary(
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: p.isDark ? const Color(0xFF0A2220) : Colors.white,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: p.accent.withValues(alpha: .6)),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: Image(image: _vpn13FlagImage, width: 44, height: 28, fit: BoxFit.cover, gaplessPlayback: true),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ),
          Positioned(
            top: 10,
            left: _cornerSize + 2,
            child: IconButton(
              tooltip: _darkMode ? 'فعال‌کردن تم روشن' : 'فعال‌کردن تم تیره',
              onPressed: _toggleDarkMode,
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                transitionBuilder: (child, animation) => RotationTransition(
                  turns: Tween<double>(begin: .75, end: 1).animate(animation),
                  child: FadeTransition(opacity: animation, child: child),
                ),
                child: Icon(
                  _darkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                  key: ValueKey(_darkMode),
                  size: 21,
                  color: p.accent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _field() {
    final p = _p;
    final active = connected;
    final canCancel = _canCancel;
    final waiting = _waiting;
    final statusLabel = active
        ? 'تونل برقرار است'
        : _checkingHandshake
            ? 'در حال سنجش سرور…'
            : status == _VpnStatus.connecting || canCancel
                ? 'تونل در حال شکل‌گیری…'
                : status == _VpnStatus.disconnecting
                    ? 'در حال بستن تونل…'
                    : 'آماده اتصال';
    final hint = selected == null
        ? 'ابتدا از گوشهٔ پایین، سرور را انتخاب کنید'
        : canCancel
            ? 'برای لغو، دوباره شمسه را لمس کنید'
            : active
                ? 'برای قطع، شمسه را لمس کنید'
                : 'برای اتصال، شمسه را لمس کنید';

    return LayoutBuilder(
      builder: (context, constraints) {
        final medallion = math.min(constraints.maxWidth - 64, 272.0).clamp(200.0, 272.0);
        return RefreshIndicator(
          onRefresh: () => loadServers(force: true),
          child: ListView(
            primary: false,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
            children: [
              _EntranceMotion(
                child: InscriptionBand(
                  child: Text(
                    _salavat,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: p.accent, fontSize: 12.5, height: 1.8, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _EntranceMotion(
                delay: const Duration(milliseconds: 60),
                child: Column(children: [
                  Text(
                    active ? 'ترافیک شما رمزنگاری شده است' : 'وضعیت تونل',
                    style: TextStyle(color: active ? p.success : p.inkMuted, fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 2),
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
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.ink, fontSize: 23, fontWeight: FontWeight.w900),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 6),
              _EntranceMotion(
                delay: const Duration(milliseconds: 110),
                child: Center(
                  child: _Shamseh(
                    size: medallion,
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
              const SizedBox(height: 4),
              _EntranceMotion(
                delay: const Duration(milliseconds: 160),
                child: _triptych(),
              ),
              const SizedBox(height: 8),
              Text(hint, textAlign: TextAlign.center, style: TextStyle(color: p.inkMuted, fontSize: 12, height: 1.6)),
              const SizedBox(height: 14),
              _EntranceMotion(
                delay: const Duration(milliseconds: 210),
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
            ],
          ),
        );
      },
    );
  }

  /// Download · timer · upload, read as one line under the medallion.
  Widget _triptych() {
    final p = _p;
    final active = connected;
    Widget side(String label, num speed, IconData icon, Color color) => Column(
          children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 3),
              Text(label, style: TextStyle(color: p.inkMuted, fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                speedText(speed),
                textDirection: TextDirection.ltr,
                style: TextStyle(color: p.ink, fontSize: 14, fontWeight: FontWeight.w800, fontFeatures: Vpn13Tokens.tabular),
              ),
            ),
          ],
        );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: side('دانلود', downloadSpeed, Icons.south_rounded, Vpn13Tokens.turquoise)),
        Container(width: 1, height: 34, color: p.border),
        Expanded(
          flex: 2,
          child: Column(children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 400),
                style: TextStyle(
                  fontFamily: Vpn13Tokens.fontFamily,
                  color: active ? p.ink : p.inkFaint,
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                  height: 1.2,
                  fontFeatures: Vpn13Tokens.tabular,
                ),
                child: Text(durationText(elapsed), textDirection: TextDirection.ltr),
              ),
            ),
            Text(
              _connectionPingMs == null ? 'مدت اتصال' : 'مدت اتصال • پینگ \u2066$_connectionPingMs ms\u2069',
              style: TextStyle(color: p.inkMuted, fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ]),
        ),
        Container(width: 1, height: 34, color: p.border),
        Expanded(child: side('آپلود', uploadSpeed, Icons.north_rounded, Vpn13Tokens.lapis)),
      ],
    );
  }

  Widget _dock() {
    final p = _p;
    return SizedBox(
      height: _dockSize,
      child: Stack(
        children: [
          // Thumb side (bottom-right): the server chamber.
          Positioned(
            right: 0,
            bottom: 0,
            child: _corner(
              corner: Alignment.bottomRight,
              size: _dockSize,
              semantics: 'سرورها',
              onTap: _openServerSheet,
              child: Stack(children: [
                Positioned(
                  right: 12,
                  bottom: 8,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.public_rounded, color: p.accent, size: 26),
                    const SizedBox(height: 2),
                    Text('سرورها', style: TextStyle(color: p.ink, fontSize: 12.5, fontWeight: FontWeight.w900)),
                    Text('${servers.length} مسیر', style: TextStyle(color: p.inkMuted, fontSize: 10.5, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ]),
            ),
          ),
          Positioned(
            left: 0,
            bottom: 0,
            child: _corner(
              corner: Alignment.bottomLeft,
              size: _dockSize,
              semantics: 'تنظیمات',
              onTap: _openSettingsSheet,
              child: Stack(children: [
                Positioned(
                  left: 12,
                  bottom: 8,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.tune_rounded, color: p.accent, size: 26),
                    const SizedBox(height: 2),
                    Text('تنظیمات', style: TextStyle(color: p.ink, fontSize: 12.5, fontWeight: FontWeight.w900)),
                    Text('DNS • تونل', style: TextStyle(color: p.inkMuted, fontSize: 10.5, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ]),
            ),
          ),
          // Centre: the observatory cartouche.
          Positioned(
            left: _dockSize - 14,
            right: _dockSize - 14,
            bottom: 14,
            child: Semantics(
              button: true,
              label: 'آمار و مصرف',
              child: Material(
                type: MaterialType.transparency,
                shape: CartoucheBorder(color: p.accent.withValues(alpha: .7)),
                clipBehavior: Clip.antiAlias,
                color: p.isDark ? const Color(0xFF0D2C2A) : const Color(0xFFFFFAF0),
                child: InkWell(
                  onTap: _openStatsSheet,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(Icons.explore_outlined, size: 16, color: p.accent),
                        const SizedBox(width: 5),
                        Flexible(child: Text('رصدخانه', overflow: TextOverflow.ellipsis, style: TextStyle(color: p.ink, fontSize: 12.5, fontWeight: FontWeight.w900))),
                      ]),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          bytesText(uploadTotal + downloadTotal),
                          textDirection: TextDirection.ltr,
                          style: TextStyle(color: p.inkMuted, fontSize: 11.5, fontWeight: FontWeight.w700, fontFeatures: Vpn13Tokens.tabular),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorPanel(String details) => _ErrorCard(key: ValueKey(details), details: details);

  Widget _selectedServerCard() {
    final p = _p;
    final server = selected;
    final ping = server == null ? null : (_connectionPingMs ?? _pingResults[server.id]);
    return Semantics(
      button: true,
      label: 'انتخاب سرور',
      child: Material(
        color: p.isDark ? const Color(0xFF0D2C2A) : const Color(0xFFFFFAF0),
        shape: CartoucheBorder(color: p.accent.withValues(alpha: .65), point: 18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _openServerSheet,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
            child: Row(children: [
              if (server == null)
                IconBadge(icon: Icons.public_rounded, color: p.accent, size: 44)
              else
                _serverAvatar(server, size: 44, highlighted: true),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('مسیر اتصال', style: TextStyle(color: p.inkMuted, fontSize: 11, fontWeight: FontWeight.w600)),
                  Text(
                    server?.name ?? (loading ? 'در حال دریافت سرورها…' : 'هنوز سروری انتخاب نشده'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.ink, fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  if (server?.description?.isNotEmpty == true)
                    Text(server!.description!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.inkFaint, fontSize: 11)),
                ]),
              ),
              if (server != null && ping != null) ...[
                Column(mainAxisSize: MainAxisSize.min, children: [
                  BeadMeter(ping: ping),
                  const SizedBox(height: 3),
                  Text(ping < 0 ? 'بدون پاسخ' : '$ping ms', textDirection: TextDirection.ltr, style: TextStyle(color: p.inkMuted, fontSize: 10.5, fontWeight: FontWeight.w800)),
                ]),
                const SizedBox(width: 8),
              ],
              Icon(Icons.unfold_more_rounded, color: p.accent, size: 22),
            ]),
          ),
        ),
      ),
    );
  }

  // ───────────────────────── Chambers (mihrab sheets) ─────────────────────────

  Future<void> _openChamber({
    required String title,
    required String subtitle,
    required IconData icon,
    required List<Widget> Function(BuildContext sheetContext) children,
    double initialSize = .82,
  }) async {
    final p = _p;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: p.isDark ? const Color(0xFF0A2220) : const Color(0xFFFBF6EC),
      shape: MihrabBorder(archHeight: 44, side: BorderSide(color: p.accent.withValues(alpha: .6), width: 1.2)),
      clipBehavior: Clip.antiAlias,
      builder: (sheetContext) => ScaffoldMessenger(
        child: Builder(
          builder: (messengerContext) {
            _chamberContext = messengerContext;
            return Scaffold(
              backgroundColor: Colors.transparent,
              body: DraggableScrollableSheet(
                expand: false,
                initialChildSize: initialSize,
                minChildSize: .45,
                maxChildSize: .96,
                builder: (context, scrollController) => ValueListenableBuilder<int>(
                  valueListenable: _uiRevision,
                  builder: (context, _, _) => ListView(
                    controller: scrollController,
                    padding: EdgeInsets.fromLTRB(18, 8, 18, 28 + MediaQuery.viewInsetsOf(context).bottom),
                    children: [
                      Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CustomPaint(painter: _ChamberKeystonePainter(_p.accent)),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(children: [
                        IconBadge(icon: icon, color: _p.accent, size: 42),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(title, style: TextStyle(color: _p.ink, fontSize: 20, fontWeight: FontWeight.w900)),
                            Text(subtitle, style: TextStyle(color: _p.inkMuted, fontSize: 12, height: 1.6)),
                          ]),
                        ),
                        IconButton(
                          tooltip: 'بستن',
                          onPressed: () => Navigator.of(sheetContext).pop(),
                          icon: Icon(Icons.close_rounded, color: _p.inkMuted),
                        ),
                      ]),
                      const SizedBox(height: 16),
                      ...children(sheetContext),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    _chamberContext = null;
  }

  Future<void> _openServerSheet() => _openChamber(
        title: 'سرورها',
        subtitle: '${servers.length} مسیر در دسترس؛ پینگ با درخواست واقعی سنجیده می‌شود.',
        icon: Icons.public_rounded,
        children: (sheetContext) => _serverListChildren(sheetContext: sheetContext),
      );

  Future<void> _openStatsSheet() => _openChamber(
        title: 'رصدخانه',
        subtitle: 'سرعت و مصرف زنده از رویدادهای سرویس.',
        icon: Icons.explore_outlined,
        initialSize: .86,
        children: (_) => _statsChildren(),
      );

  Future<void> _openSettingsSheet() => _openChamber(
        title: 'تنظیمات',
        subtitle: 'ظاهر، DNS، برنامه‌های خارج از تونل و عیب‌یابی.',
        icon: Icons.tune_rounded,
        initialSize: .9,
        children: (_) => _settingsChildren(),
      );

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
      const SizedBox(height: 16),
      SectionLabel('${filtered.length} از ${servers.length} سرور'),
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
    return Material(
      color: p.surface,
      shape: CartoucheBorder(color: p.accent.withValues(alpha: onTap == null ? .25 : .6), point: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            busy
                ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: p.accent))
                : Icon(icon, size: 18, color: onTap == null ? p.inkFaint : p.accent),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: onTap == null ? p.inkFaint : p.ink, fontSize: 12.5, fontWeight: FontWeight.w800),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _serverAvatar(ServerItem server, {double size = 44, bool highlighted = false}) {
    final p = _p;
    final flag = _serverFlag(server);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        gradient: highlighted && flag == null ? Vpn13Tokens.accentGradient : null,
        color: highlighted && flag == null ? null : p.surfaceStrong,
        shape: OctagonBorder(side: BorderSide(color: highlighted ? p.accent : p.border, width: 1.4)),
      ),
      child: flag != null
          ? Text(flag, style: TextStyle(fontSize: size * .46, height: 1.1))
          : Text(
              _protocolTag(server),
              style: TextStyle(
                color: highlighted ? Vpn13Tokens.onGold : p.accent,
                fontSize: size * .28,
                fontWeight: FontWeight.w900,
                letterSpacing: .5,
              ),
            ),
    );
  }

  Widget _serverTile(ServerItem server, {BuildContext? sheetContext}) {
    final p = _p;
    final chosen = server.id == selectedId;
    final testing = _pingTesting.contains(server.id);
    final ping = _pingResults[server.id];
    final pingText = testing
        ? 'در حال تست'
        : ping == null
            ? 'تست نشده'
            : ping < 0
                ? 'بدون پاسخ'
                : '$ping ms';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        radius: Vpn13Tokens.radiusMd,
        color: chosen ? p.accentSoft : p.surface,
        borderColor: chosen ? p.accent.withValues(alpha: .7) : p.border,
        padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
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
              Row(children: [
                Flexible(
                  child: Text(server.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.ink, fontSize: 14, fontWeight: FontWeight.w800)),
                ),
                if (chosen) ...[
                  const SizedBox(width: 6),
                  Icon(Icons.check_circle_rounded, size: 16, color: p.accent),
                ],
              ]),
              if (server.description?.isNotEmpty == true)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(server.description!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.inkMuted, fontSize: 11)),
                ),
              const SizedBox(height: 7),
              Row(children: [
                if (testing)
                  SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6, color: p.accent))
                else
                  BeadMeter(ping: ping),
                const SizedBox(width: 8),
                Text(pingText, textDirection: TextDirection.ltr, style: TextStyle(color: p.inkMuted, fontSize: 11, fontWeight: FontWeight.w800, fontFeatures: Vpn13Tokens.tabular)),
              ]),
            ]),
          ),
          IconButton(
            tooltip: 'تست پینگ',
            onPressed: testing || _testingAll ? null : () => _testServer(server),
            icon: Icon(Icons.speed_rounded, color: testing || _testingAll ? p.inkFaint : p.accent),
          ),
        ]),
      ),
    );
  }

  // ── Observatory (stats) ──

  List<Widget> _statsChildren() {
    final p = _p;
    return [
      Center(
        child: SizedBox.square(
          dimension: 250,
          child: Stack(alignment: Alignment.center, children: [
            RepaintBoundary(
              child: CustomPaint(
                size: const Size.square(250),
                painter: AstrolabePainter(
                  download: downloadSpeed.toDouble(),
                  upload: uploadSpeed.toDouble(),
                  history: List<double>.unmodifiable(_speedHistory),
                  downColor: Vpn13Tokens.turquoise,
                  upColor: Vpn13Tokens.lapis,
                  line: p.accent,
                  faint: p.accent.withValues(alpha: .3),
                ),
              ),
            ),
            Column(mainAxisSize: MainAxisSize.min, children: [
              Text('مجموع این نشست', style: TextStyle(color: p.inkMuted, fontSize: 11, fontWeight: FontWeight.w700)),
              Text(
                bytesText(uploadTotal + downloadTotal),
                textDirection: TextDirection.ltr,
                style: TextStyle(color: p.ink, fontSize: 26, fontWeight: FontWeight.w900, fontFeatures: Vpn13Tokens.tabular),
              ),
              Container(
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                decoration: ShapeDecoration(
                  color: (connected ? p.success : p.inkFaint).withValues(alpha: .14),
                  shape: const StadiumBorder(),
                ),
                child: Text(connected ? 'زنده' : 'آفلاین', style: TextStyle(color: connected ? p.success : p.inkFaint, fontSize: 11, fontWeight: FontWeight.w800)),
              ),
            ]),
          ]),
        ),
      ),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(child: _statTile('دانلود', speedText(downloadSpeed), bytesText(downloadTotal), Icons.south_rounded, Vpn13Tokens.turquoise)),
        const SizedBox(width: 10),
        Expanded(child: _statTile('آپلود', speedText(uploadSpeed), bytesText(uploadTotal), Icons.north_rounded, Vpn13Tokens.lapis)),
      ]),
      const SizedBox(height: 12),
      GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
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
      const SizedBox(height: 10),
      Text(
        connected ? 'کمان بیرونی: دانلود • کمان درونی: آپلود (مقیاس لگاریتمی)' : 'برای دیدن آمار زنده متصل شوید؛ هنگام قطع، سرعت زنده صفر است.',
        textAlign: TextAlign.center,
        style: TextStyle(color: p.inkFaint, fontSize: 11.5, height: 1.6),
      ),
      if (connected) ...[
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => NativeXray.status().then(_handleNativeEvent),
          icon: const Icon(Icons.sync_rounded),
          label: const Text('به‌روزرسانی وضعیت'),
        ),
      ],
      if (connectionError != null) ...[const SizedBox(height: 10), _errorPanel(connectionError!)],
    ];
  }

  Widget _statTile(String title, String speed, String total, IconData icon, Color color) {
    final p = _p;
    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 6),
          Text(title, style: TextStyle(color: p.inkMuted, fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(speed, textDirection: TextDirection.ltr, style: TextStyle(color: p.ink, fontSize: 19, fontWeight: FontWeight.w900, fontFeatures: Vpn13Tokens.tabular)),
        ),
        const SizedBox(height: 2),
        Text('کل: \u2066$total\u2069', style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800)),
      ]),
    );
  }

  Widget _statLine(IconData icon, String label, String value, Color valueColor, {bool ltr = false}) {
    final p = _p;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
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

  List<Widget> _settingsChildren() {
    final p = _p;
    const presets = [('Cloudflare', '1.1.1.1'), ('Google', '8.8.8.8'), ('Quad9', '9.9.9.9')];
    final excludedLabels = excludedApps
        .map((pkg) => installedApps.firstWhere((a) => a['package'] == pkg, orElse: () => {'label': pkg})['label'] ?? pkg)
        .toList();
    return [
      const SectionLabel('ظاهر'),
      GlassCard(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        onTap: _toggleDarkMode,
        child: Row(children: [
          IconBadge(icon: _darkMode ? Icons.dark_mode_rounded : Icons.light_mode_rounded, color: p.accent, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('تم تیره', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.ink)),
              Text(_darkMode ? 'فیروزه‌ای شب فعال است' : 'کاغذ روشن فعال است', style: TextStyle(fontSize: 12, color: p.inkMuted)),
            ]),
          ),
          Switch(value: _darkMode, onChanged: (_) => _toggleDarkMode()),
        ]),
      ),
      const SizedBox(height: 18),
      const SectionLabel('شبکه'),
      _settingsCard(
        icon: Icons.dns_rounded,
        color: Vpn13Tokens.turquoise,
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
      const SizedBox(height: 18),
      const SectionLabel('تونل'),
      _settingsCard(
        icon: Icons.call_split_rounded,
        color: Vpn13Tokens.lapis,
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
      const SizedBox(height: 18),
      const SectionLabel('پشتیبانی'),
      _settingsCard(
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
      const SizedBox(height: 18),
      const SectionLabel('درباره'),
      GlassCard(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Image(image: _vpn13FlagImage, width: 48, height: 30, fit: BoxFit.cover, gaplessPlayback: true),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Vpn13Wordmark(fontSize: 16),
                Text('نسخه ${AppConfig.version}', textDirection: TextDirection.rtl, style: TextStyle(color: p.inkMuted, fontSize: 12, fontWeight: FontWeight.w700)),
              ]),
            ),
            const Vpn13Mark(size: 40),
          ]),
          const SizedBox(height: 10),
          Text(
            'برای اعمال DNS و فهرست استثناها، اتصال فعلی را قطع و دوباره وصل کنید.',
            textAlign: TextAlign.center,
            style: TextStyle(color: p.inkFaint, fontSize: 11.5, height: 1.6),
          ),
        ]),
      ),
    ];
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
    } catch (e) {
      unawaited(NativeXray.recordDiagnostic(
        'ping_test_failed',
        '${ConnectionDiagnostics.describeProfile(server.config)} error_type=${e.runtimeType} error=${ConnectionDiagnostics.sanitize(e)}',
      ));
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
      _messenger.showSnackBar(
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
    _messenger.showSnackBar(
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

/// Small eight-point star at the peak of each chamber's arch.
class _ChamberKeystonePainter extends CustomPainter {
  _ChamberKeystonePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawPath(starPath(c, r, r * .55), Paint()..color = color);
    canvas.drawCircle(c, r * .22, Paint()..color = Vpn13Tokens.onGold);
  }

  @override
  bool shouldRepaint(_ChamberKeystonePainter old) => old.color != color;
}
