package app.duanju.tv.core.logic

object PlaybackRules {
    val speedOptions = listOf(0.5f, 0.75f, 1.0f, 1.10f, 1.25f, 1.5f, 2.0f, 3.0f)
    val danmakuLaneOptions = listOf(1, 2, 3, 4, 6)
    const val progressReportIntervalMs = 60_000L
    const val reportCircuitCode = "101144"
    const val reportCircuitDurationMs = 24 * 60 * 60 * 1_000L
    private val lastReportAt = mutableMapOf<String, Long>()
    private var reportCircuitUntilMs = 0L

    @Synchronized
    fun shouldReportProgress(
        seriesId: String,
        nowMs: Long,
    ): Boolean {
        if (isReportCircuitOpen(nowMs)) return false
        val last = lastReportAt[seriesId]
        if (last != null && nowMs - last < progressReportIntervalMs) return false
        lastReportAt[seriesId] = nowMs
        return true
    }

    @Synchronized
    fun tripReportCircuit(
        code: String,
        nowMs: Long,
    ) {
        if (isReportCircuitError(code)) reportCircuitUntilMs = nowMs + reportCircuitDurationMs
    }

    @Synchronized
    fun isReportCircuitOpen(nowMs: Long): Boolean = nowMs < reportCircuitUntilMs

    fun isReportCircuitError(code: String?): Boolean = code == reportCircuitCode
}
