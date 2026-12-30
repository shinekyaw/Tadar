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

/** Tadar design tokens (from the "Tadar app redesign" canvas). */
object OutlinePalette {
    val Primary = Color(0xFF1A62DB)
    val Cable = Color(0xFF3D8BFF)
    val HeaderBackground = Color(0xFF1B2433)
    val OnHeader = Color(0xFFC5CFE0)
    val OnHeaderMuted = Color(0xFFB8C4D8)
    val OrangeWarning = Color(0xFFFF9800)
}

@Immutable
data class TadarColors(
    val isDark: Boolean,
    val background: Color,
    val header: Color,
    val cardBackground: Color,
    val textPrimary: Color,
    val textSecondary: Color,
    val hairline: Color,
    val error: Color,
    val inputBorder: Color,
    /** Blue used for text and icons; filled buttons use [OutlinePalette.Primary]. */
    val accent: Color,
    val accentSoft: Color,
    val disabled: Color
)

private val DarkTadarColors = TadarColors(
    isDark = true,
    background = Color(0xFF0E1521),
    header = Color(0xFF26344C),
    cardBackground = Color(0xFF1F2A3D),
    textPrimary = Color(0xFFEEF2F8),
    textSecondary = Color(0xFFA9B4C6),
    hairline = Color(0xFF2E3B52),
    error = Color(0xFFFF8A80),
    inputBorder = Color(0xFF52617E),
    accent = Color(0xFF8DB9FF),
    accentSoft = Color(0xFF26395C),
    disabled = Color(0xFF2E3B52)
)

private val LightTadarColors = TadarColors(
    isDark = false,
    background = Color(0xFFF3F5F9),
    header = OutlinePalette.HeaderBackground,
    cardBackground = Color.White,
    textPrimary = Color(0xFF141C2B),
    textSecondary = Color(0xFF56617A),
    hairline = Color(0xFFDDE3EC),
    error = Color(0xFFB92B2B),
    inputBorder = Color(0xFFB9C3D3),
    accent = OutlinePalette.Primary,
    accentSoft = Color(0xFFE6EFFD),
    disabled = Color(0xFFE3E7EE)
)

val LocalTadarColors = staticCompositionLocalOf { LightTadarColors }

private fun materialColors(c: TadarColors) =
    (if (c.isDark) darkColorScheme() else lightColorScheme()).copy(
        primary = c.accent,
        onPrimary = if (c.isDark) c.background else Color.White,
        secondaryContainer = c.accentSoft,
        onSecondaryContainer = c.accent,
        background = c.background,
        onBackground = c.textPrimary,
        surface = c.cardBackground,
        onSurface = c.textPrimary,
        surfaceVariant = c.cardBackground,
        onSurfaceVariant = c.textSecondary,
        surfaceContainer = c.cardBackground,
        surfaceContainerLow = c.cardBackground,
        surfaceContainerHigh = c.cardBackground,
        error = c.error,
        outline = c.inputBorder,
        outlineVariant = c.hairline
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

    CompositionLocalProvider(LocalTadarColors provides tadarColors) {
        MaterialTheme(
            colorScheme = materialColors(tadarColors),
            content = content
        )
    }
}
