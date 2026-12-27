package app.duanju.tv.core.logic

class DanmakuScheduler(
    isEnabled: Boolean,
) {
    companion object {
        const val windowMs = 1_000
        const val fetchLeadMs = 2_000
        const val sentLimit = 2_000
    }

    var isEnabled: Boolean = isEnabled
        private set
    private val sent = mutableSetOf<String>()

    fun setEnabled(enabled: Boolean) {
        isEnabled = enabled
    }

    fun reset() {
        sent.clear()
    }

    fun needsPage(
        positionMs: Int,
        startMs: Int?,
        nextMs: Int?,
    ): Boolean {
        if (!isEnabled) return false
        if (startMs == null || nextMs == null) return true
        return positionMs >= nextMs - fetchLeadMs || positionMs < startMs
    }

    fun <T> due(
        items: List<T>,
        positionMs: Int,
        id: (T) -> String,
        timeMs: (T) -> Int,
    ): List<T> {
        if (!isEnabled) return emptyList()
        if (sent.size > sentLimit) sent.clear()
        return items.filter { item ->
            val time = timeMs(item)
            time >= positionMs && time < positionMs + windowMs && sent.add(id(item))
        }
    }
}
