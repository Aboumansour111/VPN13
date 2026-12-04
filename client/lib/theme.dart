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

  // «شمسه» palette: tile gold on deep teal, with turquoise and lapis accents.
  static const gold = Color(0xFFE2B45A);
  static const goldBright = Color(0xFFF6D58E);
  static const goldDeep = Color(0xFFB07C24);
  static const turquoise = Color(0xFF2BB3A8);
  static const lapis = Color(0xFF4A6BC4);
  static const onGold = Color(0xFF14201F);

  // Legacy names kept so shared widgets keep compiling.
  static const accent = gold;
  static const accentCyan = turquoise;
  static const accentViolet = lapis;

  // Connected state: turquoise tile glaze.
  static const success = Color(0xFF48D6B0);
  static const successTeal = Color(0xFF1E9E8E);

  static const warning = Color(0xFFF0A84A);
  static const danger = Color(0xFFFF7A6B);

  static const radiusSm = 12.0;
  static const radiusMd = 16.0;
  static const radiusLg = 22.0;
  static const radiusXl = 28.0;

  static const accentGradient = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [goldBright, gold, goldDeep],
  );

  static const connectedGradient = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [success, successTeal],
  );

  static const dangerGradient = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [Color(0xFFFF9A6B), danger],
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
    background: Color(0xFF08201F),
    backgroundDeep: Color(0xFF041312),
    surface: Color(0x12F4E7CF),
    surfaceStrong: Color(0x1FF4E7CF),
    border: Color(0x26E2B45A),
    borderStrong: Color(0x47E2B45A),
    ink: Color(0xFFF6EEDD),
    inkMuted: Color(0xFFB3C2BC),
    inkFaint: Color(0xFF7A8E88),
    accent: Color(0xFFE8BC63),
    accentSoft: Color(0x24E2B45A),
    success: Color(0xFF52DDB8),
    successSoft: Color(0x2248D6B0),
    warning: Color(0xFFF0A84A),
    danger: Color(0xFFFF8A7A),
    dangerSoft: Color(0x24FF7A6B),
    glowPrimary: Color(0xFF1B6E6A),
    glowSecondary: Color(0xFFB98A35),
    shadow: Color(0x99000000),
  );

  static const light = Vpn13Palette(
    isDark: false,
    background: Color(0xFFF7F1E5),
    backgroundDeep: Color(0xFFEDE2CC),
    surface: Color(0xFFFFFCF6),
    surfaceStrong: Color(0xFFF1E8D6),
    border: Color(0x33A8741A),
    borderStrong: Color(0x59A8741A),
    ink: Color(0xFF0E2B2D),
    inkMuted: Color(0xFF4A605D),
    inkFaint: Color(0xFF7F8F8A),
    accent: Color(0xFF9A6A14),
    accentSoft: Color(0x1FA8741A),
    success: Color(0xFF0C8A70),
    successSoft: Color(0x1A0C8A70),
    warning: Color(0xFFB86E0B),
    danger: Color(0xFFC2412F),
    dangerSoft: Color(0x17C2412F),
    glowPrimary: Color(0xFF7FC8BE),
    glowSecondary: Color(0xFFE9C47E),
    shadow: Color(0x2414201F),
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
    onPrimary: p.isDark ? Vpn13Tokens.onGold : Colors.white,
    secondary: Vpn13Tokens.accentCyan,
    tertiary: p.success,
    error: p.danger,
    surface: p.isDark ? const Color(0xFF0C2725) : const Color(0xFFFFFCF6),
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
    splashFactory: InkRipple.splashFactory,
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
        foregroundColor: p.isDark ? Vpn13Tokens.onGold : Colors.white,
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
        (states) => states.contains(WidgetState.selected) ? (p.isDark ? Vpn13Tokens.onGold : Colors.white) : p.inkMuted,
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
      backgroundColor: p.isDark ? const Color(0xFF15302D) : const Color(0xFF0E2B2D),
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
      backgroundColor: p.isDark ? const Color(0xFF0C2523) : const Color(0xFFFFFCF6),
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
      backgroundColor: p.isDark ? const Color(0xFF0A2220) : const Color(0xFFFBF6EC),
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
