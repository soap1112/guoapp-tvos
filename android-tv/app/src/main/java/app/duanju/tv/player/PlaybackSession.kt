package app.duanju.tv.player

import app.duanju.tv.core.AppStore
import app.duanju.tv.core.CorePlaybackClient
import app.duanju.tv.core.DanmakuItem
import app.duanju.tv.core.Episode
import app.duanju.tv.core.PlaybackPlan
import app.duanju.tv.core.ProgressReportRequest
import app.duanju.tv.core.SeriesItem
import app.duanju.tv.core.UserSettings
import app.duanju.tv.core.WatchRecord
import app.duanju.tv.core.logic.DanmakuLayout
import app.duanju.tv.core.logic.DanmakuScheduler
import app.duanju.tv.core.logic.PlaybackRules
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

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

class PlaybackSession(
    private val store: AppStore,
    private val settings: UserSettings,
    val controller: MpvPlayerController,
    private val scope: CoroutineScope,
) {
    private val client = CorePlaybackClient()
    private val scheduler = DanmakuScheduler(true)
    private val layout = DanmakuLayout(lanes = 3)
    private val mutableState = MutableStateFlow(PlaybackUiState())
    val uiState: StateFlow<PlaybackUiState> = mutableState.asStateFlow()
    private var plan: PlaybackPlan? = null
    private var playJob: Job? = null
    private var monitorJob: Job? = null
    private var danmakuJob: Job? = null
    private var series: SeriesItem? = null
    private var speed = 1.0f
    private var resumePosition = 0.0
    private var activeItems = emptyList<DanmakuLaneItem>()

    fun start(
        series: SeriesItem,
        initialEpisodeIndex: Int? = null,
    ) {
        this.series = series
        val history =
            store.watchHistory.value
                .filter { it.series.id == series.id }
                .maxByOrNull(WatchRecord::updatedAt)
        val index = initialEpisodeIndex ?: history?.episode?.minus(1) ?: 0
        resumePosition = if (initialEpisodeIndex == null) history?.position ?: 0.0 else 0.0
        speed = settings.playbackSpeed.value
        val danmakuEnabled = settings.danmakuEnabled.value
        val danmakuLines = settings.danmakuLines.value
        scheduler.setEnabled(danmakuEnabled)
        layout.setLanes(danmakuLines)
        mutableState.value =
            PlaybackUiState(
                series = series,
                isLoading = true,
                speed = speed,
                danmakuEnabled = danmakuEnabled,
                danmakuMaxLines = danmakuLines,
            )
        playJob?.cancel()
        playJob = scope.launch { loadEpisodes(series, index) }
    }

    fun playEpisode(index: Int) {
        val state = mutableState.value
        val selected = state.episodes.getOrNull(index) ?: return
        if (state.series == null) return
        saveAndReport(state)
        resumePosition = 0.0
        playJob?.cancel()
        playJob = scope.launch { resolveAndPlay(state.series, state.episodes, index, selected, 0.0) }
    }

    fun togglePause() {
        controller.togglePause()
        mutableState.value = mutableState.value.copy(isPaused = !mutableState.value.isPaused)
    }

    fun seekBy(deltaSeconds: Double) {
        val current = mutableState.value
        val target = (current.positionSec + deltaSeconds).coerceAtLeast(0.0)
        controller.seekBy(deltaSeconds)
        mutableState.value =
            current.copy(
                positionSec = target,
                seekHint =
                    if (deltaSeconds >=
                        0
                    ) {
                        "+${deltaSeconds.toInt()}s"
                    } else {
                        "${deltaSeconds.toInt()}s"
                    },
            )
        scope.launch {
            delay(1_200)
            mutableState.value = mutableState.value.copy(seekHint = null)
        }
    }

    fun setSpeed(speed: Float) {
        this.speed = speed
        controller.setSpeed(speed)
        mutableState.value = mutableState.value.copy(speed = speed)
    }

    fun setDanmakuMaxLines(lines: Int) {
        val count = lines.coerceAtLeast(1)
        layout.setLanes(count)
        mutableState.value = mutableState.value.copy(danmakuMaxLines = count)
    }

    fun toggleDanmaku() {
        val enabled = !mutableState.value.danmakuEnabled
        scheduler.setEnabled(enabled)
        if (!enabled) activeItems = emptyList()
        mutableState.value = mutableState.value.copy(danmakuEnabled = enabled, activeDanmakus = activeItems)
    }

    fun retry() {
        val state = mutableState.value
        val episode = state.episodes.getOrNull(state.currentEpisodeIndex) ?: return
        val currentSeries = state.series ?: return
        playJob?.cancel()
        playJob = scope.launch { resolveAndPlay(currentSeries, state.episodes, state.currentEpisodeIndex, episode, state.positionSec) }
    }

    fun stop() {
        saveAndReport(mutableState.value)
        playJob?.cancel()
        monitorJob?.cancel()
        danmakuJob?.cancel()
        val session = plan?.session.orEmpty()
        plan = null
        scope.launch { runCatching { client.release(session) } }
        controller.stop()
        mutableState.value = PlaybackUiState()
    }

    private suspend fun loadEpisodes(
        currentSeries: SeriesItem,
        index: Int,
    ) {
        try {
            val detail = client.detail(currentSeries)
            if (detail.episodes.isEmpty()) error(detail.warning.ifEmpty { "没有可播放的剧集" })
            val selected = index.coerceIn(0, detail.episodes.lastIndex)
            mutableState.value = mutableState.value.copy(series = detail.drama, episodes = detail.episodes)
            resolveAndPlay(detail.drama, detail.episodes, selected, detail.episodes[selected], resumePosition)
        } catch (error: Throwable) {
            if (error is CancellationException) throw error
            mutableState.value = mutableState.value.copy(isLoading = false, errorMessage = error.message ?: "加载剧集失败")
        }
    }

    private suspend fun resolveAndPlay(
        currentSeries: SeriesItem,
        episodes: List<Episode>,
        index: Int,
        episode: Episode,
        startSeconds: Double,
    ) {
        mutableState.value = mutableState.value.copy(isLoading = true, errorMessage = null, currentEpisodeIndex = index)
        try {
            val resolved = client.resolve(currentSeries, episode)
            startPlan(resolved, startSeconds)
            mutableState.value = mutableState.value.copy(episodes = episodes, currentEpisodeIndex = index, isLoading = false)
        } catch (error: Throwable) {
            if (error is CancellationException) throw error
            mutableState.value = mutableState.value.copy(isLoading = false, errorMessage = error.message ?: "解析播放地址失败")
        }
    }

    private suspend fun startPlan(
        initial: PlaybackPlan,
        startSeconds: Double,
    ) {
        var next = initial
        scheduler.reset()
        layout.clear()
        activeItems = emptyList()
        while (true) {
            try {
                plan = next
                controller.play(PlaybackSource(next.url, next.headers, next.decryptionKey, startSeconds, speed))
                beginWorkers()
                return
            } catch (error: Throwable) {
                if (error is CancellationException) throw error
                if (next.local) runCatching { client.reviveGateway() }
                if (!next.hasAlternative) throw error
                next = client.fallback(next)
            }
        }
    }

    private fun beginWorkers() {
        monitorJob?.cancel()
        danmakuJob?.cancel()
        monitorJob = scope.launch { monitorPlayer() }
        danmakuJob = scope.launch { runDanmaku() }
    }

    private suspend fun monitorPlayer() {
        var endedId = controller.state.value.endedEventId
        while (currentCoroutineContext().isActive) {
            val player = controller.state.value
            mutableState.value =
                mutableState.value.copy(
                    positionSec = player.positionSec,
                    durationSec = player.durationSec,
                    isPaused = player.isPaused,
                    isBuffering = player.isBuffering,
                    errorMessage = player.lastError,
                )
            if (player.lastError != null) {
                retryAlternative()
                return
            }
            if (player.endedEventId != endedId) {
                endedId = player.endedEventId
                advanceEpisode()
                return
            }
            delay(250)
        }
    }

    private suspend fun retryAlternative() {
        val current = plan ?: return
        try {
            if (current.local) client.reviveGateway()
            if (current.hasAlternative) startPlan(client.fallback(current), mutableState.value.positionSec)
        } catch (error: Throwable) {
            if (error is CancellationException) throw error
            mutableState.value = mutableState.value.copy(errorMessage = error.message ?: "线路切换失败")
        }
    }

    private suspend fun advanceEpisode() {
        val current = mutableState.value
        if (current.currentEpisodeIndex + 1 < current.episodes.size) {
            playEpisode(current.currentEpisodeIndex + 1)
        } else {
            saveAndReport(current)
        }
    }

    private suspend fun runDanmaku() {
        var pageStart: Int? = null
        var pageNext: Int? = null
        var items = emptyList<DanmakuItem>()
        while (currentCoroutineContext().isActive) {
            val positionMs = (controller.state.value.positionSec * 1000).toInt()
            if (scheduler.needsPage(positionMs, pageStart, pageNext)) {
                val currentPlan = plan
                if (currentPlan != null) {
                    runCatching {
                        val page = client.danmaku(currentPlan, positionMs, 15_000)
                        pageStart = page.startMs
                        pageNext = page.nextMs
                        items = page.items
                    }
                }
            }
            emitDue(items, positionMs)
            delay(250)
        }
    }

    private fun emitDue(
        items: List<DanmakuItem>,
        positionMs: Int,
    ) {
        val now = System.currentTimeMillis()
        val placed =
            layout.submit(scheduler.due(items, positionMs, DanmakuItem::id, DanmakuItem::timeMs), now / 1000.0, DanmakuItem::text) {
                it.text.length *
                    14.0
            }
        activeItems =
            (
                activeItems +
                    placed.map { placement ->
                        DanmakuLaneItem("${placement.text.hashCode()}-$now", placement.text, placement.lane, now)
                    }
            ).takeLast(80)
        mutableState.value = mutableState.value.copy(activeDanmakus = activeItems)
    }

    private fun saveAndReport(state: PlaybackUiState) {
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
        scope.launch {
            if (!PlaybackRules.shouldReportProgress(currentSeries.id, System.currentTimeMillis())) return@launch
            val account = store.account.value ?: return@launch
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
                withContext(Dispatchers.IO) { store.loginClient().hongguoReportProgress(account, request) }
            } catch (error: Throwable) {
                if (error is CancellationException) throw error
                if (error.message?.contains(PlaybackRules.reportCircuitCode) == true) {
                    PlaybackRules.tripReportCircuit(PlaybackRules.reportCircuitCode, System.currentTimeMillis())
                }
            }
        }
    }
}
