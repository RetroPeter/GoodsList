package com.retropeter.goodslist.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import com.retropeter.goodslist.Appearance
import com.retropeter.goodslist.R

/** Colors outside the Material roles: list header and connection cloud. */
@Immutable
data class Palette(
    val header: Color,
    val onHeader: Color,
    val ok: Color,
    val accent: Color,
    val accentText: Color,
)

// Navy and coral, the same palette as Codex Culinarium.
private val LightPalette = Palette(
    header = Color(0xFF16324F),
    onHeader = Color(0xFFF8F4EA),
    ok = Color(0xFF2E7D4F),
    accent = Color(0xFFE07A5F),
    accentText = Color(0xFFB4513A),
)

private val DarkPalette = Palette(
    header = Color(0xFF0F1A28),
    onHeader = Color(0xFFF1EBDD),
    ok = Color(0xFF7CC79A),
    accent = Color(0xFFE07A5F),
    accentText = Color(0xFFF2967D),
)

private fun scheme(dark: Boolean): ColorScheme {
    val bg = if (dark) Color(0xFF0F1A28) else Color(0xFFF8F4EA)
    val card = if (dark) Color(0xFF16263A) else Color(0xFFFFFDF8)
    val soft = if (dark) Color(0xFF1F3149) else Color(0xFFF1EBDD)
    val ink = if (dark) Color(0xFFF1EBDD) else Color(0xFF16324F)
    val muted = if (dark) Color(0xFFA9B6C6) else Color(0xFF4E5D70)
    val line = if (dark) Color(0xFF2A3D56) else Color(0xFFE2D9C6)
    val accentText = if (dark) Color(0xFFF2967D) else Color(0xFFB4513A)
    // Buttons: navy on parchment, parchment on navy.
    val button = if (dark) Color(0xFFF1EBDD) else Color(0xFF16324F)
    val onButton = if (dark) Color(0xFF0F1A28) else Color(0xFFF8F4EA)
    val base = if (dark) darkColorScheme() else lightColorScheme()
    return base.copy(
        primary = button,
        onPrimary = onButton,
        // The floating add button: coral with navy text.
        primaryContainer = Color(0xFFE07A5F),
        onPrimaryContainer = Color(0xFF16324F),
        secondary = muted,
        onSecondary = bg,
        secondaryContainer = soft,
        onSecondaryContainer = ink,
        tertiary = accentText,
        onTertiary = bg,
        error = accentText,
        onError = bg,
        errorContainer = soft,
        onErrorContainer = accentText,
        background = bg,
        onBackground = ink,
        surface = bg,
        onSurface = ink,
        surfaceVariant = soft,
        onSurfaceVariant = muted,
        surfaceContainerLowest = soft,
        surfaceContainerLow = card,
        surfaceContainer = card,
        surfaceContainerHigh = card,
        surfaceContainerHighest = soft,
        inverseSurface = ink,
        inverseOnSurface = bg,
        inversePrimary = accentText,
        outline = muted,
        outlineVariant = line,
        scrim = Color(0xFF000000),
    )
}

private val Serif = FontFamily(Font(R.font.fraunces_semibold, FontWeight.SemiBold))
private val Sans = FontFamily(
    Font(R.font.instrument_sans_regular, FontWeight.Normal),
    Font(R.font.instrument_sans_medium, FontWeight.Medium),
    Font(R.font.instrument_sans_semibold, FontWeight.SemiBold),
)

/** Fraunces for headings, Instrument Sans for everything else. */
private val AppTypography: Typography = Typography().run {
    fun TextStyle.serif() = copy(fontFamily = Serif, fontWeight = FontWeight.SemiBold)
    fun TextStyle.sans() = copy(fontFamily = Sans)
    Typography(
        displayLarge = displayLarge.serif(),
        displayMedium = displayMedium.serif(),
        displaySmall = displaySmall.serif(),
        headlineLarge = headlineLarge.serif(),
        headlineMedium = headlineMedium.serif(),
        headlineSmall = headlineSmall.serif(),
        titleLarge = titleLarge.serif(),
        titleMedium = titleMedium.sans(),
        titleSmall = titleSmall.sans(),
        bodyLarge = bodyLarge.sans(),
        bodyMedium = bodyMedium.sans(),
        bodySmall = bodySmall.sans(),
        labelLarge = labelLarge.sans(),
        labelMedium = labelMedium.sans(),
        labelSmall = labelSmall.sans(),
    )
}

val LocalPalette = staticCompositionLocalOf { LightPalette }

@Composable
fun isDarkLook(appearance: Appearance): Boolean = when (appearance) {
    Appearance.SYSTEM -> isSystemInDarkTheme()
    Appearance.LIGHT -> false
    Appearance.DARK -> true
}

@Composable
fun GoodsListTheme(dark: Boolean, content: @Composable () -> Unit) {
    CompositionLocalProvider(LocalPalette provides if (dark) DarkPalette else LightPalette) {
        MaterialTheme(colorScheme = scheme(dark), typography = AppTypography, content = content)
    }
}
