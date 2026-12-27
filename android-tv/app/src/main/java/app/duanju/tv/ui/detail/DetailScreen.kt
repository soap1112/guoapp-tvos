package app.duanju.tv.ui.detail

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.duanju.tv.core.SeriesItem
import app.duanju.tv.ui.theme.TvColors
import app.duanju.tv.ui.theme.TvTextSize
import coil.compose.AsyncImage

@Composable
fun DetailScreen(
    series: SeriesItem,
    onPlayEpisode: (SeriesItem, Int) -> Unit,
    onBack: () -> Unit,
) {
    var page by remember { mutableIntStateOf(0) }
    Column(Modifier.fillMaxSize().padding(horizontal = 48.dp, vertical = 24.dp)) {
        Button(onClick = onBack) { Text("返回") }
        Row(Modifier.fillMaxWidth().padding(top = 20.dp), horizontalArrangement = Arrangement.spacedBy(32.dp)) {
            SeriesPoster(series, Modifier.weight(0.32f))
            SeriesSummary(series, Modifier.weight(0.68f))
        }
        Spacer(Modifier.height(28.dp))
        EpisodeSelector(series, page, { page = it }, onPlayEpisode)
    }
}

@Composable
private fun SeriesPoster(
    series: SeriesItem,
    modifier: Modifier,
) {
    Surface(modifier = modifier.aspectRatio(2f / 3f), color = TvColors.surface) {
        AsyncImage(
            model = series.cover,
            contentDescription = series.title,
            contentScale = ContentScale.Crop,
            modifier = Modifier.fillMaxSize(),
        )
    }
}

@Composable
private fun SeriesSummary(
    series: SeriesItem,
    modifier: Modifier,
) {
    Column(modifier.padding(top = 12.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Text(series.title, style = MaterialTheme.typography.headlineLarge, fontWeight = FontWeight.Bold, color = TvColors.textPrimary)
        Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
            if (series.heat.isNotBlank()) Text("热度 ${series.heat}", color = TvColors.textSecondary, fontSize = TvTextSize.caption)
            if (series.score.isNotBlank()) Text("评分 ${series.score}", color = TvColors.textSecondary, fontSize = TvTextSize.caption)
            if (series.episodeCount > 0) Text("共 ${series.episodeCount} 集", color = TvColors.textSecondary, fontSize = TvTextSize.caption)
        }
        Text(
            series.intro.ifBlank { "暂无简介" },
            color = TvColors.textSecondary,
            fontSize = TvTextSize.body,
            maxLines = 5,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun EpisodeSelector(
    series: SeriesItem,
    page: Int,
    onPageChange: (Int) -> Unit,
    onPlayEpisode: (SeriesItem, Int) -> Unit,
) {
    val pageCount = ((series.episodeCount.coerceAtLeast(1) - 1) / 20 + 1).coerceAtMost(10)
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            repeat(pageCount) { index ->
                Button(onClick = { onPageChange(index) }) {
                    Text("${index * 20 + 1}~${minOf((index + 1) * 20, series.episodeCount)} 集")
                }
            }
        }
        EpisodeGrid(series, page, onPlayEpisode)
    }
}

@Composable
private fun EpisodeGrid(
    series: SeriesItem,
    page: Int,
    onPlayEpisode: (SeriesItem, Int) -> Unit,
) {
    val start = page * 20 + 1
    val end = minOf(start + 19, series.episodeCount)
    LazyVerticalGrid(
        columns = GridCells.Fixed(10),
        modifier = Modifier.fillMaxWidth().height(180.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        items((start..end).toList()) { number ->
            Button(onClick = { onPlayEpisode(series, number - 1) }) { Text(number.toString()) }
        }
    }
}
