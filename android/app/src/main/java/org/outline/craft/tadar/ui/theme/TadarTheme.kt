package org.outline.craft.tadar.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import org.outline.craft.tadar.model.AppearancePreference

/**
 * Tadar visual design tokens mirroring macOS `OutlineTheme.swift`
 * (Electric Blue + Deep Navy-Slate palette).
 */
object OutlinePalette {
    val Primary = Color(0xFF2B7FFF)
    val PrimaryDark = Color(0xFF1558C0)
    val PrimaryMedium = Color(0xFF80B5FF)
    val PrimaryLight = Color(0xFFDCEBFF)

    val HeaderBackground = Color(0xFF1B2433)

    val ErrorLight = Color(0xFFF44336)
    val ErrorDark = Color(0xFFF6554A)
    val Warning = Color(0xFFFFDB00)
    val OrangeWarning = Color(0xFFFF9800)

    val DarkBg = Color(0xFF141B26)
    val DarkCard = Color(0xFF232D3F)
    val DarkFooter = Color(0xFF1B2433)
    val DarkBorder = Color(0xFF2E3B52)
    val DarkLabel = Color(0xFFB3B3B3)

    val LightBg = Color(0xFFFFFFFF)
    val LightCard = Color(0xFFFFFFFF)
    val LightFooter = Color(0xFFF2F2F2)
    val LightBorder = Color(0xFFD9D9D9)
    val LightLabel = Color(0xFF737373)
}

@Immutable
data class TadarColors(
    val isDark: Boolean,
    val background: Color,
    val cardBackground: Color,
    val cardFooter: Color,
    val textPrimary: Color,
    val textSecondary: Color,
    val hairline: Color,
    val error: Color,
    val inputBackground: Color,
    val inputBorder: Color,
    val badgeText: Color,
    val badgeBg: Color
)

private val DarkTadarColors = TadarColors(
    isDark = true,
    background = OutlinePalette.DarkBg,
    cardBackground = OutlinePalette.DarkCard,
    cardFooter = OutlinePalette.DarkFooter,
    textPrimary = Color.White,
    textSecondary = OutlinePalette.DarkLabel,
    hairline = OutlinePalette.DarkBorder,
    error = OutlinePalette.ErrorDark,
    inputBackground = OutlinePalette.DarkBg,
    inputBorder = OutlinePalette.DarkBorder,
    badgeText = OutlinePalette.PrimaryMedium,
    badgeBg = OutlinePalette.Primary.copy(alpha = 0.28f)
)

private val LightTadarColors = TadarColors(
    isDark = false,
    background = OutlinePalette.LightBg,
    cardBackground = OutlinePalette.LightCard,
    cardFooter = OutlinePalette.LightFooter,
    textPrimary = Color.Black,
    textSecondary = OutlinePalette.LightLabel,
    hairline = OutlinePalette.LightBorder,
    error = OutlinePalette.ErrorLight,
    inputBackground = Color.White,
    inputBorder = OutlinePalette.LightLabel.copy(alpha = 0.6f),
    badgeText = OutlinePalette.PrimaryDark,
    badgeBg = OutlinePalette.Primary.copy(alpha = 0.16f)
)

val LocalTadarColors = staticCompositionLocalOf { LightTadarColors }

private val MaterialDarkColors = darkColorScheme(
    primary = OutlinePalette.Primary,
    onPrimary = Color.White,
    background = OutlinePalette.DarkBg,
    onBackground = Color.White,
    surface = OutlinePalette.DarkCard,
    onSurface = Color.White,
    surfaceVariant = OutlinePalette.DarkFooter,
    onSurfaceVariant = OutlinePalette.DarkLabel,
    error = OutlinePalette.ErrorDark,
    outline = OutlinePalette.DarkBorder
)

private val MaterialLightColors = lightColorScheme(
    primary = OutlinePalette.Primary,
    onPrimary = Color.White,
    background = OutlinePalette.LightBg,
    onBackground = Color.Black,
    surface = OutlinePalette.LightCard,
    onSurface = Color.Black,
    surfaceVariant = OutlinePalette.LightFooter,
    onSurfaceVariant = OutlinePalette.LightLabel,
    error = OutlinePalette.ErrorLight,
    outline = OutlinePalette.LightBorder
)

@Composable
fun TadarTheme(
    appearance: AppearancePreference = AppearancePreference.SYSTEM,
    content: @Composable () -> Unit
) {
    val isDark = when (appearance) {
        AppearancePreference.SYSTEM -> isSystemInDarkTheme()
        AppearancePreference.LIGHT -> false
        AppearancePreference.DARK -> true
    }
    val tadarColors = if (isDark) DarkTadarColors else LightTadarColors
    val materialColors = if (isDark) MaterialDarkColors else MaterialLightColors

    CompositionLocalProvider(LocalTadarColors provides tadarColors) {
        MaterialTheme(
            colorScheme = materialColors,
            content = content
        )
    }
}
