package app.duanju.tv.core

import java.util.concurrent.atomic.AtomicInteger

class CorePlaybackClient(
    private val core: CoreClient = CoreClient,
) {
    private val playbackSequence = AtomicInteger()

    suspend fun detail(series: SeriesItem): DramaDetail =
        DramaDetail.fromJson(core.call(mapOf("action" to "detail", "drama" to series.toRequestJson())))

    suspend fun resolve(
        series: SeriesItem,
        episode: Episode,
        quality: Int = 0,
    ): PlaybackPlan =
        PlaybackPlan.fromJson(
            core.call(
                mapOf(
                    "action" to "resolve",
                    "drama" to series.toRequestJson(),
                    "chapter" to episode.requestJson(),
                    "index" to episode.number,
                    "quality" to quality,
                    "sequence" to playbackSequence.incrementAndGet(),
                ),
            ),
        )

    suspend fun fallback(plan: PlaybackPlan): PlaybackPlan =
        PlaybackPlan.fromJson(
            core.call(mapOf("action" to "fallback", "session" to plan.session, "sequence" to playbackSequence.incrementAndGet())),
        )

    suspend fun danmaku(
        plan: PlaybackPlan,
        startMs: Int,
        durationMs: Int,
    ): DanmakuPage =
        DanmakuPage.fromJson(
            core.call(
                mapOf("action" to "danmaku", "playbackSession" to plan.session, "startMs" to startMs, "durationMs" to durationMs),
                session = "danmaku",
            ),
        )

    suspend fun release(session: String) {
        if (session.isNotEmpty()) core.call(mapOf("action" to "release", "session" to session))
    }

    suspend fun cancelPlayback() {
        core.call(mapOf("action" to "cancelPlayback", "sequence" to playbackSequence.incrementAndGet()))
    }

    fun reviveGateway(): String = DuanjuBridge.reviveStream()
}

private fun SeriesItem.toRequestJson(): Map<String, Any?> =
    mapOf(
        "metadataSchema" to 1,
        "id" to id,
        "source" to source,
        "sourceId" to bookId,
        "title" to title,
        "description" to intro,
        "cover" to cover,
        "episodes" to episodeCount,
        "category" to category,
        "heat" to heat,
        "views" to playCount,
        "onlineDate" to onlineDate,
        "producer" to producer,
        "tags" to tags,
        "releaseStatus" to releaseStatus,
        "score" to score,
    )
