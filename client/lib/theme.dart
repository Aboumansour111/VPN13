import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

/// Central design tokens for VPN13.
///
/// Every colour, radius and type style used by the UI lives here so the look
/// can be tuned from one place. Widgets read the active palette with
/// `Vpn13Palette.of(context)`.
class Vpn13Tokens {
  Vpn13Tokens._();

  static const fontFamily = 'Vazirmatn';

  // Brand accents: electric blue → cyan.
  static const accent = Color(0xFF3D7BFF);
  static const accentCyan = Color(0xFF22D3EE);
  static const accentViolet = Color(0xFF7C5CFF);

  // Connected state: teal → green.
  static const success = Color(0xFF2EE6A8);
  static const successTeal = Color(0xFF14B8A6);

  static const warning = Color(0xFFFFB547);
  static const danger = Color(0xFFFF5C7A);

  static const radiusSm = 12.0;
  static const radiusMd = 18.0;
  static const radiusLg = 24.0;
  static const radiusXl = 30.0;

  static const accentGradient = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [accent, accentCyan],
  );

  static const connectedGradient = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [successTeal, success],
  );

  static const dangerGradient = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [Color(0xFFFF7A59), danger],
  );

  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];
}

/// Brightness-dependent colours, exposed as a [ThemeExtension].
@immutable
class Vpn13Palette extends ThemeExtension<Vpn13Palette> {
  const Vpn13Palette({
    required this.isDark,
    required this.background,
    required this.backgroundDeep,
    required this.surface,
    required this.surfaceStrong,
    required this.border,
    required this.borderStrong,
    required this.ink,
    required this.inkMuted,
    required this.inkFaint,
    required this.accent,
    required this.accentSoft,
    required this.success,
    required this.successSoft,
    required this.warning,
    required this.danger,
    required this.dangerSoft,
    required this.glowPrimary,
    required this.glowSecondary,
    required this.shadow,
  });

  final bool isDark;
  final Color background;
  final Color backgroundDeep;
  final Color surface;
  final Color surfaceStrong;
  final Color border;
  final Color borderStrong;
  final Color ink;
  final Color inkMuted;
  final Color inkFaint;
  final Color accent;
  final Color accentSoft;
  final Color success;
  final Color successSoft;
  final Color warning;
  final Color danger;
  final Color dangerSoft;
  final Color glowPrimary;
  final Color glowSecondary;
  final Color shadow;

  static const dark = Vpn13Palette(
    isDark: true,
    background: Color(0xFF070B16),
    backgroundDeep: Color(0xFF04060D),
    surface: Color(0x0FFFFFFF),
    surfaceStrong: Color(0x1AFFFFFF),
    border: Color(0x17FFFFFF),
    borderStrong: Color(0x2BFFFFFF),
    ink: Color(0xFFEEF3FF),
    inkMuted: Color(0xFF9AA6C0),
    inkFaint: Color(0xFF5D6984),
    accent: Color(0xFF5B8DFF),
    accentSoft: Color(0x263D7BFF),
    success: Color(0xFF2EE6A8),
    successSoft: Color(0x222EE6A8),
    warning: Color(0xFFFFB547),
    danger: Color(0xFFFF6B86),
    dangerSoft: Color(0x1FFF5C7A),
    glowPrimary: Color(0xFF2F5BFF),
    glowSecondary: Color(0xFF0FB5D6),
    shadow: Color(0x99000000),
  );

  static const light = Vpn13Palette(
    isDark: false,
    background: Color(0xFFF2F5FC),
    backgroundDeep: Color(0xFFE7ECF8),
    surface: Color(0xFFFFFFFF),
    surfaceStrong: Color(0xFFF1F4FB),
    border: Color(0x140B1A3A),
    borderStrong: Color(0x240B1A3A),
    ink: Color(0xFF0C1533),
    inkMuted: Color(0xFF59668A),
    inkFaint: Color(0xFF98A2BC),
    accent: Color(0xFF2F6BFF),
    accentSoft: Color(0x1A2F6BFF),
    success: Color(0xFF0FB98A),
    successSoft: Color(0x1A0FB98A),
    warning: Color(0xFFE59A1A),
    danger: Color(0xFFE5435F),
    dangerSoft: Color(0x14E5435F),
    glowPrimary: Color(0xFF8EB1FF),
    glowSecondary: Color(0xFF8BE8F7),
    shadow: Color(0x1F18264D),
  );

  static Vpn13Palette of(BuildContext context) =>
      Theme.of(context).extension<Vpn13Palette>() ?? dark;

  @override
  Vpn13Palette copyWith({bool? isDark}) => (isDark ?? this.isDark) ? dark : light;

  @override
  Vpn13Palette lerp(covariant ThemeExtension<Vpn13Palette>? other, double t) {
    if (other is! Vpn13Palette) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return Vpn13Palette(
      isDark: t < .5 ? isDark : other.isDark,
      background: c(background, other.background),
      backgroundDeep: c(backgroundDeep, other.backgroundDeep),
      surface: c(surface, other.surface),
      surfaceStrong: c(surfaceStrong, other.surfaceStrong),
      border: c(border, other.border),
      borderStrong: c(borderStrong, other.borderStrong),
      ink: c(ink, other.ink),
      inkMuted: c(inkMuted, other.inkMuted),
      inkFaint: c(inkFaint, other.inkFaint),
      accent: c(accent, other.accent),
      accentSoft: c(accentSoft, other.accentSoft),
      success: c(success, other.success),
      successSoft: c(successSoft, other.successSoft),
      warning: c(warning, other.warning),
      danger: c(danger, other.danger),
      dangerSoft: c(dangerSoft, other.dangerSoft),
      glowPrimary: c(glowPrimary, other.glowPrimary),
      glowSecondary: c(glowSecondary, other.glowSecondary),
      shadow: c(shadow, other.shadow),
    );
  }
}

/// Builds the Material theme for one brightness from the tokens above.
ThemeData buildVpn13Theme(Brightness brightness) {
  final p = brightness == Brightness.dark ? Vpn13Palette.dark : Vpn13Palette.light;
  final scheme = ColorScheme.fromSeed(
    seedColor: Vpn13Tokens.accent,
    brightness: brightness,
  ).copyWith(
    primary: p.accent,
    onPrimary: Colors.white,
    secondary: Vpn13Tokens.accentCyan,
    tertiary: p.success,
    error: p.danger,
    surface: p.isDark ? const Color(0xFF0E1424) : Colors.white,
    onSurface: p.ink,
    onSurfaceVariant: p.inkMuted,
    outline: p.borderStrong,
    outlineVariant: p.border,
  );

  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: Vpn13Tokens.fontFamily,
  );

  final text = base.textTheme.apply(
    fontFamily: Vpn13Tokens.fontFamily,
    bodyColor: p.ink,
    displayColor: p.ink,
  );

  final fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(Vpn13Tokens.radiusMd),
    borderSide: BorderSide(color: p.border),
  );

  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: p.background,
    canvasColor: p.background,
    cardColor: scheme.surface,
    dividerColor: p.border,
    textTheme: text,
    extensions: <ThemeExtension<dynamic>>[p],
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: p.ink,
      elevation: 0,
      centerTitle: false,
    ),
    iconTheme: IconThemeData(color: p.ink),
    dividerTheme: DividerThemeData(color: p.border, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surface,
      hintStyle: TextStyle(color: p.inkFaint, fontSize: 13),
      labelStyle: TextStyle(color: p.inkMuted),
      floatingLabelStyle: TextStyle(color: p.accent, fontWeight: FontWeight.w700),
      prefixIconColor: p.inkMuted,
      suffixIconColor: p.inkMuted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(
        borderSide: BorderSide(color: p.accent, width: 1.6),
      ),
      errorBorder: fieldBorder.copyWith(borderSide: BorderSide(color: p.danger)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.accent,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(50),
        textStyle: const TextStyle(
          fontFamily: Vpn13Tokens.fontFamily,
          fontWeight: FontWeight.w800,
          fontSize: 14,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Vpn13Tokens.radiusMd),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.ink,
        backgroundColor: p.surface,
        side: BorderSide(color: p.border),
        minimumSize: const Size.fromHeight(50),
        textStyle: const TextStyle(
          fontFamily: Vpn13Tokens.fontFamily,
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Vpn13Tokens.radiusMd),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.accent,
        textStyle: const TextStyle(
          fontFamily: Vpn13Tokens.fontFamily,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: p.accent),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      side: BorderSide(color: p.inkFaint, width: 1.5),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? Colors.white : p.inkMuted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? p.accent : p.surfaceStrong,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? Colors.transparent : p.borderStrong,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.isDark ? const Color(0xFF18213A) : const Color(0xFF0C1533),
      contentTextStyle: const TextStyle(
        fontFamily: Vpn13Tokens.fontFamily,
        color: Colors.white,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Vpn13Tokens.radiusMd),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.isDark ? const Color(0xFF0F1628) : Colors.white,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        fontFamily: Vpn13Tokens.fontFamily,
        color: p.ink,
        fontSize: 18,
        fontWeight: FontWeight.w800,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Vpn13Tokens.radiusLg),
        side: BorderSide(color: p.border),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.isDark ? const Color(0xFF0B1120) : const Color(0xFFF7F9FE),
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: Colors.black.withValues(alpha: p.isDark ? .6 : .35),
      showDragHandle: true,
      dragHandleColor: p.borderStrong,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Vpn13Tokens.radiusXl)),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: p.surface,
      selectedColor: p.accentSoft,
      side: BorderSide(color: p.border),
      labelStyle: TextStyle(
        fontFamily: Vpn13Tokens.fontFamily,
        color: p.ink,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
      },
    ),
  );
}
