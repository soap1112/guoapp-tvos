package app.duanju.tv.player

import app.duanju.tv.core.AppStore
import app.duanju.tv.core.Episode
import app.duanju.tv.core.ProgressReportRequest
import app.duanju.tv.core.SeriesItem
import app.duanju.tv.core.WatchRecord
import app.duanju.tv.core.logic.PlaybackRules
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

data class DanmakuLaneItem(
    val id: String,
    val text: String,
    val lane: Int,
    val createdAtMs: Long,
)

data class PlaybackUiState(
    val series: SeriesItem? = null,
    val episodes: List<Episode> = emptyList(),
    val currentEpisodeIndex: Int = 0,
    val isLoading: Boolean = false,
    val isBuffering: Boolean = false,
    val isPaused: Boolean = false,
    val positionSec: Double = 0.0,
    val durationSec: Double = 0.0,
    val speed: Float = 1.0f,
    val danmakuEnabled: Boolean = true,
    val danmakuMaxLines: Int = 3,
    val activeDanmakus: List<DanmakuLaneItem> = emptyList(),
    val seekHint: String? = null,
    val errorMessage: String? = null,
)

internal fun saveAndReportPlaybackProgress(
    store: AppStore,
    cleanupScope: CoroutineScope,
    state: PlaybackUiState,
) {
    val currentSeries = state.series ?: return
    val episode = state.episodes.getOrNull(state.currentEpisodeIndex) ?: return
    val position = state.positionSec
    val duration = state.durationSec
    store.recordLocalProgress(
        WatchRecord(
            series = currentSeries,
            episode = episode.number,
            episodeTitle = episode.title,
            position = position,
            duration = duration,
            updatedAt = System.currentTimeMillis(),
        ),
    )
    val account = store.account.value?.takeIf { it.userId.isNotEmpty() || it.cookie.isNotEmpty() } ?: return
    val throttleKey = "${account.userId.ifEmpty { account.cookie.hashCode().toString() }}:${currentSeries.id}"
    cleanupScope.launch {
        if (!PlaybackRules.shouldReportProgress(throttleKey, System.currentTimeMillis())) return@launch
        val request =
            ProgressReportRequest(
                currentSeries.bookId,
                episode.id,
                episode.number,
                (position * 1000).toInt(),
                (duration * 1000).toInt(),
                currentSeries.episodeCount,
            )
        try {
            store.loginClient().hongguoReportProgress(account, request)
        } catch (error: Throwable) {
            if (error is CancellationException) throw error
            if (error.message?.contains(PlaybackRules.reportCircuitCode) == true) {
                PlaybackRules.tripReportCircuit(PlaybackRules.reportCircuitCode, System.currentTimeMillis())
            }
        }
    }
}
