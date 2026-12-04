import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;

import 'config.dart';
import 'flag_asset.dart';
import 'screens/home.dart';
import 'theme.dart';
import 'widgets/girih.dart';
import 'widgets/premium.dart';

// Cache the login header flag to prevent visual flicker during widget rebuilds.
final ImageProvider _loginFlagImage = MemoryImage(base64Decode(vpn13FlagBase64));

class Vpn13ClientApp extends StatelessWidget {
  const Vpn13ClientApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: vpn13DarkMode,
      builder: (context, isDark, _) => MaterialApp(
        title: AppConfig.appName,
        debugShowCheckedModeBanner: false,
        themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
        theme: buildVpn13Theme(Brightness.light),
        darkTheme: buildVpn13Theme(Brightness.dark),
        themeAnimationDuration: const Duration(milliseconds: 380),
        themeAnimationCurve: Curves.easeOutCubic,
        // Keep every route (dialogs and bottom sheets included) right-to-left.
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        ),
        home: const Directionality(
          textDirection: TextDirection.rtl,
          child: _AccessGate(),
        ),
      ),
    );
  }
}

class _AccessGate extends StatefulWidget {
  const _AccessGate();

  @override
  State<_AccessGate> createState() => _AccessGateState();
}

class _AccessGateState extends State<_AccessGate> {
  static const _storage = FlutterSecureStorage();
  static const _accessCodeKey = 'vpn13_access_code';
  static const _accessCheckedAtKey = 'vpn13_access_checked_at';
  static const _accessCheckInterval = Duration(days: 7);

  bool _checking = true;
  bool _authorized = false;
  String? _gateMessage;

  @override
  void initState() {
    super.initState();
    _restoreAccess();
    _restoreTheme();
  }

  Future<void> _restoreTheme() async {
    final prefs = await SharedPreferences.getInstance();
    vpn13DarkMode.value = prefs.getBool('vpn13_dark_mode') ?? true;
  }

  Future<bool> _validateCode(String code) async {
    final uri = Uri.parse(AppConfig.serversJsonUrl);
    final client = http.Client();

    try {
      final request = http.Request('POST', uri)
        ..followRedirects = false
        ..headers.addAll(const {
          'Content-Type': 'application/json; charset=UTF-8',
          'Accept': 'application/json',
        })
        ..body = jsonEncode({
          'action': 'validate',
          'code': code,
        });

      var streamed = await client
          .send(request)
          .timeout(const Duration(seconds: 20));

      // Google Apps Script redirects ContentService responses to
      // script.googleusercontent.com. Fetch that one-time response URL
      // with GET instead of letting the HTTP client rewrite the POST.
      if ([301, 302, 303, 307, 308].contains(streamed.statusCode)) {
        final location = streamed.headers['location'];
        if (location == null || location.isEmpty) {
          throw const FormatException(
            'Validation redirect did not include a Location header',
          );
        }

        final redirectUri = uri.resolve(location);
        streamed = await client
            .send(http.Request('GET', redirectUri))
            .timeout(const Duration(seconds: 20));
      }

      final response = await http.Response.fromStream(streamed)
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw Exception(
          'Validation server returned HTTP ${response.statusCode}',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic> ||
          decoded['success'] != true ||
          decoded['valid'] is! bool) {
        throw const FormatException('Invalid validation response');
      }

      return decoded['valid'] as bool;
    } finally {
      client.close();
    }
  }

  Future<void> _restoreAccess() async {
    try {
      final savedCode = await _storage.read(key: _accessCodeKey);
      if (savedCode == null || savedCode.isEmpty) return;

      final prefs = await SharedPreferences.getInstance();
      final checkedAtMs = prefs.getInt(_accessCheckedAtKey);
      final checkedAt = checkedAtMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(checkedAtMs);
      final now = DateTime.now();

      // Reuse the locally stored authorization for seven days.
      if (checkedAt != null && now.difference(checkedAt) < _accessCheckInterval) {
        _authorized = true;
        return;
      }

      try {
        final valid = await _validateCode(savedCode);
        if (valid) {
          await prefs.setInt(_accessCheckedAtKey, now.millisecondsSinceEpoch);
          _authorized = true;
        } else {
          await _storage.delete(key: _accessCodeKey);
          await prefs.remove(_accessCheckedAtKey);
          _gateMessage = 'کد ذخیره‌شده دیگر معتبر نیست؛ کد جدید را وارد کنید.';
        }
      } catch (_) {
        // Network failure must not lock out a previously authenticated user.
        _authorized = true;
        _gateMessage = 'بررسی دوره‌ای کد به اینترنت دسترسی نداشت؛ از کد ذخیره‌شده استفاده شد.';
      }
    } catch (_) {
      _gateMessage = 'بازیابی اطلاعات ورود انجام نشد؛ دوباره برنامه را باز کنید.';
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<bool> _authenticate(String code) async {
    final valid = await _validateCode(code);
    if (!valid) return false;

    await _storage.write(key: _accessCodeKey, value: code);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_accessCheckedAtKey, DateTime.now().millisecondsSinceEpoch);
    if (mounted) {
      setState(() => _authorized = true);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 420),
        reverseDuration: const Duration(milliseconds: 260),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          final slide = Tween<Offset>(
            begin: const Offset(0, 0.025),
            end: Offset.zero,
          ).animate(CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          ));
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(position: slide, child: child),
          );
        },
        child: _checking
            ? const _SplashScreen(key: ValueKey('access-checking'))
            : _authorized
                ? const HomeScreen(key: ValueKey('home-screen'))
                : _LoginScreen(
                    key: const ValueKey('login-screen'),
                    onSubmit: _authenticate,
                    initialMessage: _gateMessage,
                  ),
      );
}

class _LoginScreen extends StatefulWidget {
  const _LoginScreen({super.key, required this.onSubmit, this.initialMessage});

  final Future<bool> Function(String code) onSubmit;
  final String? initialMessage;

  @override
  State<_LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<_LoginScreen> {
  final _controller = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _error = widget.initialMessage;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final code = _controller.text.trim();
    if (code.isEmpty) {
      setState(() => _error = 'کد ورود را وارد کنید.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final accepted = await widget.onSubmit(code);
      if (!accepted && mounted) {
        setState(() => _error = 'کد ورود صحیح نیست یا اعتبار آن پایان یافته است.');
      }
    } on TimeoutException {
      if (mounted) {
        setState(() => _error = 'پاسخ سرور دریافت نشد؛ اتصال اینترنت را بررسی کنید.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'ارتباط با سرور برقرار نشد؛ اینترنت را بررسی و دوباره تلاش کنید.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Vpn13Palette.of(context);
    final panelColor = p.isDark ? const Color(0xFF0B2624) : const Color(0xFFFFFCF6);
    return Scaffold(
      backgroundColor: p.background,
      body: AmbientBackground(
        glowCenter: const Alignment(0, -.45),
        child: SafeArea(
          child: Stack(
            children: [
              Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 70, 22, 24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const _BrandMark(size: 150),
                        const SizedBox(height: 8),
                        Text('VPN13', style: TextStyle(color: p.ink, fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: 1)),
                        Text('اتصال امن و پایدار', style: TextStyle(color: p.inkMuted, fontSize: 13, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 22),
                        DecoratedBox(
                          decoration: ShapeDecoration(
                            color: panelColor,
                            shape: MihrabBorder(
                              archHeight: 40,
                              bottomRadius: Vpn13Tokens.radiusLg,
                              side: BorderSide(color: p.accent.withValues(alpha: .6), width: 1.2),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 46, 20, 22),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text('ورود به برنامه', textAlign: TextAlign.center, style: TextStyle(color: p.ink, fontSize: 20, fontWeight: FontWeight.w900)),
                                const SizedBox(height: 4),
                                Text('برای ادامه، کد دسترسی خود را وارد کنید', textAlign: TextAlign.center, style: TextStyle(color: p.inkMuted, fontSize: 12, height: 1.8)),
                                const SizedBox(height: 18),
                                TextField(
                                  controller: _controller,
                                  obscureText: _obscure,
                                  autocorrect: false,
                                  enableSuggestions: false,
                                  textDirection: TextDirection.ltr,
                                  textAlign: TextAlign.center,
                                  onSubmitted: (_) => _submit(),
                                  style: TextStyle(color: p.ink, fontSize: 17, letterSpacing: 3, fontWeight: FontWeight.w700),
                                  decoration: InputDecoration(
                                    labelText: 'کد ورود',
                                    hintText: 'کد دسترسی را وارد کنید',
                                    hintStyle: TextStyle(color: p.inkFaint, fontSize: 13, letterSpacing: 0, fontWeight: FontWeight.w500),
                                    prefixIcon: Icon(Icons.key_rounded, color: p.accent, size: 20),
                                    suffixIcon: IconButton(
                                      tooltip: _obscure ? 'نمایش کد' : 'پنهان کردن کد',
                                      onPressed: () => setState(() => _obscure = !_obscure),
                                      icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 20),
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
                                  ),
                                ),
                                AnimatedSize(
                                  duration: const Duration(milliseconds: 240),
                                  curve: Curves.easeOutCubic,
                                  child: _error == null
                                      ? const SizedBox(width: double.infinity)
                                      : Container(
                                          width: double.infinity,
                                          margin: const EdgeInsets.only(top: 12),
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                          decoration: BoxDecoration(
                                            color: p.dangerSoft,
                                            borderRadius: BorderRadius.circular(Vpn13Tokens.radiusSm),
                                            border: Border.all(color: p.danger.withValues(alpha: .35)),
                                          ),
                                          child: Row(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Icon(Icons.info_outline_rounded, color: p.danger, size: 18),
                                              const SizedBox(width: 8),
                                              Expanded(child: Text(_error!, style: TextStyle(color: p.danger, fontSize: 12, fontWeight: FontWeight.w700, height: 1.6))),
                                            ],
                                          ),
                                        ),
                                ),
                                const SizedBox(height: 18),
                                GradientButton(
                                  onPressed: _busy ? null : _submit,
                                  child: _busy
                                      ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Vpn13Tokens.onGold))
                                      : const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text('ورود به برنامه', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
                                            SizedBox(width: 8),
                                            Icon(Icons.arrow_forward_rounded),
                                          ],
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        InscriptionBand(
                          child: Text(
                            'اللهم صل علی محمد و آل محمد الائمه و المهدیین و سلم تسلیما',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: p.accent, fontSize: 13, fontWeight: FontWeight.w800, height: 1.9),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.lock_rounded, size: 13, color: p.inkFaint),
                            const SizedBox(width: 6),
                            Text('دسترسی خصوصی  •  نسخه ${AppConfig.version}', style: TextStyle(color: p.inkFaint, fontSize: 11, fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // «البیعة لله» flag in its corner piece (top-left).
              Positioned(
                top: 0,
                left: 0,
                child: SizedBox.square(
                  dimension: 80,
                  child: CustomPaint(
                    painter: LachakPainter(
                      corner: Alignment.topLeft,
                      fill: panelColor,
                      line: p.accent.withValues(alpha: .6),
                    ),
                    child: Stack(children: [
                      Positioned(
                        top: 12,
                        left: 10,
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
                              child: Image(image: _loginFlagImage, width: 44, height: 28, fit: BoxFit.cover, gaplessPlayback: true),
                            ),
                          ),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 10,
                child: ValueListenableBuilder<bool>(
                  valueListenable: vpn13DarkMode,
                  builder: (context, dark, _) => IconButton(
                    tooltip: dark ? 'حالت روشن' : 'حالت تاریک',
                    onPressed: () async {
                      final next = !vpn13DarkMode.value;
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setBool('vpn13_dark_mode', next);
                      vpn13DarkMode.value = next;
                    },
                    icon: Icon(
                      dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                      color: p.accent,
                      size: 21,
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

/// App icon set in the well of a locked «شمسه» medallion.
class _BrandMark extends StatelessWidget {
  const _BrandMark({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final p = Vpn13Palette.of(context);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              size: Size.square(size),
              painter: ShamsehPainter(
                assembly: 1,
                fill: .55,
                spin: 0,
                trace: 0,
                lineColor: p.accent,
                ringColor: p.accent.withValues(alpha: .5),
                haloColor: p.accent,
                fillColors: const [Color(0x00E2B45A), Color(0x332BB3A8), Color(0x99B98A35)],
              ),
            ),
          ),
          Container(
            width: size * .36,
            height: size * .36,
            decoration: ShapeDecoration(
              shape: OctagonBorder(side: BorderSide(color: p.accent, width: 1.6)),
              image: const DecorationImage(image: AssetImage('assets/icon/vpn13_icon.jpg'), fit: BoxFit.cover),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown briefly while the saved access code is being restored.
class _SplashScreen extends StatelessWidget {
  const _SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p = Vpn13Palette.of(context);
    return Scaffold(
      backgroundColor: p.background,
      body: AmbientBackground(
        mood: AmbientMood.working,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _BrandMark(size: 130),
              const SizedBox(height: 10),
              Text('VPN13', style: TextStyle(color: p.ink, fontSize: 26, fontWeight: FontWeight.w900)),
              const SizedBox(height: 22),
              SizedBox(
                width: 120,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(minHeight: 3, color: p.accent, backgroundColor: p.surfaceStrong),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
