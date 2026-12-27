package app.duanju.tv.ui.theme

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.material3.Typography as MaterialTypography
import androidx.tv.material3.MaterialTheme as TvMaterialTheme
import androidx.tv.material3.Typography as TvTypography
import androidx.tv.material3.darkColorScheme as tvDarkColorScheme

@Immutable
data class TvColorTokens(
    val background: Color,
    val surface: Color,
    val surfaceBright: Color,
    val textPrimary: Color,
    val textSecondary: Color,
    val ink: Color,
    val accent: Color,
    val focusRing: Color,
    val popularityGradient: Brush,
    val ratingGradient: Brush,
)

object TvColors {
    val background = Color(0xFF0E0B0C)
    val surfaceDim = Color(0x0FF5F1EE)
    val surface = Color(0x1AF5F1EE)
    val surfaceBright = Color(0x2EF5F1EE)
    val textPrimary = Color(0xFFF5F1EE)
    val textSecondary = Color(0xB8F5F1EE)
    val textTertiary = Color(0x8CF5F1EE)
    val ink = Color(0xFF120A0C)
    val accent = Color(0xFFE8364A)
    val focusRing = textPrimary
    val accentGradient = Brush.linearGradient(listOf(Color(0xFFF04E60), Color(0xFFD6283C)))
    val popularityGradient = Brush.linearGradient(listOf(Color(0xFFFF8A3D), Color(0xFFE8364A)))
    val ratingGradient = Brush.linearGradient(listOf(Color(0xFFFFD36A), Color(0xFFFF8A3D)))

    internal val tokens =
        TvColorTokens(
            background = background,
            surface = surface,
            surfaceBright = surfaceBright,
            textPrimary = textPrimary,
            textSecondary = textSecondary,
            ink = ink,
            accent = accent,
            focusRing = focusRing,
            popularityGradient = popularityGradient,
            ratingGradient = ratingGradient,
        )
}

object TvTextSize {
    val hero: TextUnit = 84.sp
    val title1: TextUnit = 76.sp
    val title2: TextUnit = 57.sp
    val headline: TextUnit = 38.sp
    val callout: TextUnit = 31.sp
    val body: TextUnit = 29.sp
    val caption: TextUnit = 25.sp
    val caption2: TextUnit = 23.sp
}

object TvFocus {
    const val posterScale: Float = 1.10f
    const val chipScale: Float = 1.10f
    const val buttonScale: Float = 1.06f
    val ringWidth: Dp = 4.dp
}

object TvRadius {
    val small: Dp = 8.dp
    val card: Dp = 14.dp
    val large: Dp = 22.dp
    val pill: Dp = 999.dp
}

object TvSpacing {
    val xSmall: Dp = 8.dp
    val small: Dp = 16.dp
    val grid: Dp = 24.dp
    val posterColumn: Dp = 32.dp
    val section: Dp = 40.dp
    val page: Dp = 64.dp
    val posterPage: Dp = 32.dp
}

private val LocalTvColors = staticCompositionLocalOf { TvColors.tokens }

val MaterialTheme.tvColors: TvColorTokens
    @Composable get() = LocalTvColors.current

private val TvMaterialColorScheme =
    darkColorScheme(
        primary = TvColors.accent,
        onPrimary = TvColors.textPrimary,
        background = TvColors.background,
        onBackground = TvColors.textPrimary,
        surface = TvColors.surface,
        onSurface = TvColors.textPrimary,
        secondary = TvColors.textSecondary,
    )

private val TvLibraryColorScheme =
    tvDarkColorScheme(
        primary = TvColors.accent,
        onPrimary = TvColors.textPrimary,
        background = TvColors.background,
        onBackground = TvColors.textPrimary,
        surface = TvColors.surface,
        onSurface = TvColors.textPrimary,
        surfaceVariant = TvColors.surfaceBright,
        onSurfaceVariant = TvColors.textSecondary,
        border = TvColors.textTertiary,
        borderVariant = TvColors.surfaceBright,
    )

private val TvLibraryTypography =
    TvTypography().copy(
        displayLarge = TextStyle(fontSize = TvTextSize.hero),
        displayMedium = TextStyle(fontSize = TvTextSize.title1),
        displaySmall = TextStyle(fontSize = TvTextSize.title2),
        headlineLarge = TextStyle(fontSize = TvTextSize.headline),
        headlineMedium = TextStyle(fontSize = TvTextSize.callout),
        headlineSmall = TextStyle(fontSize = TvTextSize.body),
        titleLarge = TextStyle(fontSize = TvTextSize.body),
        titleMedium = TextStyle(fontSize = TvTextSize.caption),
        titleSmall = TextStyle(fontSize = TvTextSize.caption2),
        bodyLarge = TextStyle(fontSize = TvTextSize.body),
        bodyMedium = TextStyle(fontSize = TvTextSize.caption),
        bodySmall = TextStyle(fontSize = TvTextSize.caption2),
        labelLarge = TextStyle(fontSize = TvTextSize.body),
        labelMedium = TextStyle(fontSize = TvTextSize.caption),
        labelSmall = TextStyle(fontSize = TvTextSize.caption2),
    )

private val AppTypography =
    MaterialTypography().copy(
        displayLarge = TextStyle(fontSize = TvTextSize.hero),
        displayMedium = TextStyle(fontSize = TvTextSize.title1),
        displaySmall = TextStyle(fontSize = TvTextSize.title2),
        headlineLarge = TextStyle(fontSize = TvTextSize.headline),
        headlineMedium = TextStyle(fontSize = TvTextSize.callout),
        headlineSmall = TextStyle(fontSize = TvTextSize.body),
        titleLarge = TextStyle(fontSize = TvTextSize.body),
        titleMedium = TextStyle(fontSize = TvTextSize.caption),
        titleSmall = TextStyle(fontSize = TvTextSize.caption2),
        bodyLarge = TextStyle(fontSize = TvTextSize.body),
        bodyMedium = TextStyle(fontSize = TvTextSize.caption),
        bodySmall = TextStyle(fontSize = TvTextSize.caption2),
        labelLarge = TextStyle(fontSize = TvTextSize.body),
        labelMedium = TextStyle(fontSize = TvTextSize.caption),
        labelSmall = TextStyle(fontSize = TvTextSize.caption2),
    )

@Composable
fun GuoAppTvTheme(content: @Composable () -> Unit) {
    androidx.compose.runtime.CompositionLocalProvider(LocalTvColors provides TvColors.tokens) {
        MaterialTheme(
            colorScheme = TvMaterialColorScheme,
            typography = AppTypography,
        ) {
            TvMaterialTheme(
                colorScheme = TvLibraryColorScheme,
                typography = TvLibraryTypography,
                content = content,
            )
        }
    }
}
