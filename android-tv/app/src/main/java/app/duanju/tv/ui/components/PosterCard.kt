package app.duanju.tv.ui.components

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.duanju.tv.core.SeriesItem
import app.duanju.tv.ui.theme.TvColors
import app.duanju.tv.ui.theme.TvFocus
import app.duanju.tv.ui.theme.TvRadius
import coil.compose.AsyncImage
import java.text.DecimalFormat

@Composable
fun PosterCard(
    item: SeriesItem,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    var focused = androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf(false) }
    val scale by animateFloatAsState(
        targetValue = if (focused.value) 1.05f else 1f,
        label = "poster-focus-scale",
    )
    Column(modifier = modifier.scale(scale)) {
        PosterArtwork(item, focused.value, onClick) { focused.value = it }
        PosterTitle(item.title)
    }
}

@Composable
private fun PosterArtwork(
    item: SeriesItem,
    focused: Boolean,
    onClick: () -> Unit,
    onFocusChanged: (Boolean) -> Unit,
) {
    Surface(
        onClick = onClick,
        shape = RoundedCornerShape(TvRadius.card),
        color = TvColors.surface,
        border = if (focused) BorderStroke(TvFocus.ringWidth, TvColors.focusRing) else null,
        modifier =
            Modifier
                .fillMaxWidth()
                .aspectRatio(2f / 3f)
                .onFocusChanged { onFocusChanged(it.isFocused) }
                .focusable(),
    ) {
        Box {
            AsyncImage(
                model = item.cover,
                contentDescription = item.title,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxWidth().aspectRatio(2f / 3f).clip(RoundedCornerShape(TvRadius.card)),
            )
            PosterMetrics(item, Modifier.align(Alignment.BottomCenter))
        }
    }
}

@Composable
private fun PosterMetrics(
    item: SeriesItem,
    modifier: Modifier,
) {
    Column(
        modifier =
            modifier
                .fillMaxWidth()
                .background(
                    Brush.verticalGradient(
                        listOf(
                            androidx.compose.ui.graphics.Color.Transparent,
                            androidx.compose.ui.graphics.Color.Black
                                .copy(alpha = 0.92f),
                        ),
                    ),
                ).padding(start = 12.dp, end = 12.dp, top = 44.dp, bottom = 12.dp),
    ) {
        Metric("🔥", formatCount(item.heat))
        Metric("▶", formatCount(item.playCount))
        if (item.score.isNotBlank()) Metric("★", item.score)
    }
}

@Composable
private fun PosterTitle(title: String) {
    Text(
        text = title,
        color = TvColors.textPrimary,
        fontSize = 20.sp,
        fontWeight = FontWeight.SemiBold,
        maxLines = 2,
        overflow = TextOverflow.Ellipsis,
        modifier = Modifier.padding(top = 10.dp, start = 2.dp, end = 2.dp),
    )
}

@Composable
private fun Metric(
    icon: String,
    value: String,
) {
    Text(
        text = "$icon  $value",
        color = TvColors.textPrimary,
        fontSize = 14.sp,
        fontWeight = FontWeight.Medium,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
    )
}

private fun formatCount(raw: String): String {
    val normalized = raw.trim().replace(",", "")
    val multiplier =
        when {
            normalized.endsWith("亿") -> 100_000_000.0
            normalized.endsWith("万") -> 10_000.0
            else -> 1.0
        }
    val value =
        normalized
            .removeSuffix("亿")
            .removeSuffix("万")
            .toDoubleOrNull()
            ?.times(multiplier) ?: return raw.ifBlank { "—" }
    return when {
        value >= 100_000_000 -> "${DecimalFormat("0.#").format(value / 100_000_000)}亿"
        value >= 10_000 -> "${DecimalFormat("0.#").format(value / 10_000)}万"
        else -> DecimalFormat("0.#").format(value)
    }
}
