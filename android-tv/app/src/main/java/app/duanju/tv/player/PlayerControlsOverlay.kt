package app.duanju.tv.player

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.duanju.tv.core.Episode
import app.duanju.tv.core.SeriesItem
import app.duanju.tv.ui.theme.TvColors
import java.util.Locale

data class PlayerControlState(
    val series: SeriesItem,
    val episode: Episode?,
    val player: PlayerState,
    val speed: Float,
    val danmakuEnabled: Boolean,
    val danmakuMaxLines: Int,
    val seekHint: String?,
    val episodeCount: Int,
)

data class PlayerControlActions(
    val onTogglePause: () -> Unit,
    val onSpeed: () -> Unit,
    val onToggleDanmaku: () -> Unit,
    val onDanmakuLines: () -> Unit,
    val onEpisodes: () -> Unit,
    val onRetry: () -> Unit,
)

@Composable
fun PlayerControlsOverlay(
    state: PlayerControlState,
    actions: PlayerControlActions,
    modifier: Modifier = Modifier,
) {
    Column(modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.18f))) {
        PlayerHeader(state)
        androidx.compose.foundation.layout.Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
            PlayerStatus(state, actions)
        }
        PlayerFooter(state, actions)
    }
}

@Composable
private fun PlayerHeader(state: PlayerControlState) {
    Text(
        text = "${state.series.title}  ·  ${state.episode?.title ?: "正在加载"}",
        color = TvColors.textPrimary,
        fontWeight = FontWeight.Bold,
        modifier = Modifier.fillMaxWidth().background(Color.Black.copy(alpha = 0.55f)).padding(horizontal = 42.dp, vertical = 22.dp),
    )
}

@Composable
private fun PlayerStatus(
    state: PlayerControlState,
    actions: PlayerControlActions,
) {
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
        state.seekHint?.let { Text(it, color = TvColors.textPrimary, fontWeight = FontWeight.Bold) }
        if (state.player.isBuffering && state.player.lastError == null) CircularProgressIndicator(color = TvColors.textPrimary)
        state.player.lastError?.let { message ->
            Text(message, color = TvColors.textPrimary)
            Button(onClick = actions.onRetry) { Text("重试") }
        }
    }
}

@Composable
private fun PlayerFooter(
    state: PlayerControlState,
    actions: PlayerControlActions,
) {
    Column(Modifier.fillMaxWidth().background(Color.Black.copy(alpha = 0.76f)).padding(horizontal = 36.dp, vertical = 18.dp)) {
        PlaybackProgress(state.player)
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            Button(onClick = actions.onTogglePause) { Text(if (state.player.isPaused) "播放" else "暂停") }
            Button(onClick = actions.onSpeed) { Text(String.format(Locale.ROOT, "%.2fx", state.speed)) }
            Button(onClick = actions.onToggleDanmaku) { Text(if (state.danmakuEnabled) "弹幕开" else "弹幕关") }
            Button(onClick = actions.onDanmakuLines) { Text("${state.danmakuMaxLines}行") }
            Button(onClick = actions.onEpisodes) { Text("选集 (${state.episodeCount})") }
        }
    }
}

@Composable
private fun PlaybackProgress(player: PlayerState) {
    val fraction = if (player.durationSec > 0) (player.positionSec / player.durationSec).toFloat().coerceIn(0f, 1f) else 0f
    LinearProgressIndicator(progress = { fraction }, modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp), color = TvColors.accent)
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(formatTime(player.positionSec), color = TvColors.textPrimary)
        Text(if (player.isPaused) "已暂停" else "正在播放", color = TvColors.textSecondary)
        Text(formatTime(player.durationSec), color = TvColors.textPrimary)
    }
}

private fun formatTime(seconds: Double): String {
    val total = seconds.toInt().coerceAtLeast(0)
    return "%02d:%02d".format(Locale.ROOT, total / 60, total % 60)
}
