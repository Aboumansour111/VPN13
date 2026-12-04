package com.vpn13.vpn13_client.ui

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.sp
import com.vpn13.vpn13_client.R

val Vazirmatn = FontFamily(
    Font(R.font.vazirmatn_regular, FontWeight.Normal),
    Font(R.font.vazirmatn_medium, FontWeight.Medium),
    Font(R.font.vazirmatn_semibold, FontWeight.SemiBold),
    Font(R.font.vazirmatn_bold, FontWeight.Bold),
    Font(R.font.vazirmatn_extrabold, FontWeight.ExtraBold),
    Font(R.font.vazirmatn_black, FontWeight.Black),
)

/** «Nocturne» palette: deep ink, cool glass surfaces, indigo→aqua accent, mint when protected. */
@Immutable
data class Palette(
    val isDark: Boolean,
    val bg: Color, val bgGlowA: Color, val bgGlowB: Color,
    val surface: Color, val surfaceStrong: Color, val border: Color,
    val ink: Color, val inkMuted: Color, val inkFaint: Color,
    val accent: Color, val accent2: Color, val success: Color, val warning: Color, val danger: Color,
    /** Gold of the original salawat inscription band, kept for that band. */
    val inscription: Color, val inscriptionFill: Color,
    val download: Color, val upload: Color,
) {
    val accentBrush get() = Brush.linearGradient(listOf(accent, accent2))
}

val DarkPalette = Palette(
    isDark = true,
    bg = Color(0xFF0A0D14), bgGlowA = Color(0xFF1C2350), bgGlowB = Color(0xFF0E3A3F),
    surface = Color(0x14FFFFFF), surfaceStrong = Color(0x22FFFFFF), border = Color(0x1FFFFFFF),
    ink = Color(0xFFF2F4FA), inkMuted = Color(0xFFA3AABD), inkFaint = Color(0xFF6B7287),
    accent = Color(0xFF7C8CFF), accent2 = Color(0xFF3DDCCB), success = Color(0xFF34E5A5),
    warning = Color(0xFFF5B454), danger = Color(0xFFFF7A7A),
    inscription = Color(0xFFE8BC63), inscriptionFill = Color(0x12F4E7CF),
    download = Color(0xFF3DDCCB), upload = Color(0xFF8E9BFF),
)

val LightPalette = Palette(
    isDark = false,
    bg = Color(0xFFF4F6FB), bgGlowA = Color(0xFFDDE2FF), bgGlowB = Color(0xFFD3F5EF),
    surface = Color(0xCCFFFFFF), surfaceStrong = Color(0xFFEDEFF6), border = Color(0x1A0F172A),
    ink = Color(0xFF0F172A), inkMuted = Color(0xFF4B5468), inkFaint = Color(0xFF8A92A6),
    accent = Color(0xFF4F5BD5), accent2 = Color(0xFF0FB5A4), success = Color(0xFF0E9F6E),
    warning = Color(0xFFB7700C), danger = Color(0xFFD03B3B),
    inscription = Color(0xFF9A6A14), inscriptionFill = Color(0xFFFFFCF6),
    download = Color(0xFF0FB5A4), upload = Color(0xFF4F5BD5),
)

val LocalPalette = staticCompositionLocalOf { DarkPalette }

@Composable
fun Vpn13Theme(dark: Boolean, content: @Composable () -> Unit) {
    val target = if (dark) DarkPalette else LightPalette
    val anim = tween<Color>(380)
    val bg = animateColorAsState(target.bg, anim, label = "bg").value
    val p = target.copy(bg = bg)
    val scheme = if (dark) darkColorScheme(
        primary = p.accent, secondary = p.accent2, background = p.bg, surface = Color(0xFF121726),
        surfaceContainerLow = Color(0xFF121726), surfaceContainerHigh = Color(0xFF1A2033), surfaceContainer = Color(0xFF151A2A),
        onSurface = p.ink, onBackground = p.ink, onSurfaceVariant = p.inkMuted, outline = p.border, error = p.danger,
    ) else lightColorScheme(
        primary = p.accent, secondary = p.accent2, background = p.bg, surface = Color.White,
        onSurface = p.ink, onBackground = p.ink, onSurfaceVariant = p.inkMuted, outline = Color(0x330F172A), error = p.danger,
    )
    val base = TextStyle(fontFamily = Vazirmatn)
    val typography = Typography().run {
        Typography(
            displayLarge = displayLarge.merge(base), displayMedium = displayMedium.merge(base), displaySmall = displaySmall.merge(base),
            headlineLarge = headlineLarge.merge(base), headlineMedium = headlineMedium.merge(base), headlineSmall = headlineSmall.merge(base),
            titleLarge = titleLarge.merge(base).copy(fontWeight = FontWeight.Black), titleMedium = titleMedium.merge(base).copy(fontWeight = FontWeight.ExtraBold),
            titleSmall = titleSmall.merge(base).copy(fontWeight = FontWeight.Bold),
            bodyLarge = bodyLarge.merge(base), bodyMedium = bodyMedium.merge(base), bodySmall = bodySmall.merge(base),
            labelLarge = labelLarge.merge(base).copy(fontWeight = FontWeight.Bold), labelMedium = labelMedium.merge(base), labelSmall = labelSmall.merge(base),
        )
    }
    CompositionLocalProvider(LocalPalette provides p, LocalLayoutDirection provides LayoutDirection.Rtl) {
        MaterialTheme(colorScheme = scheme, typography = typography, content = content)
    }
}

val Number.tsp get() = this.toFloat().sp
