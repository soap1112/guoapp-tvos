package app.duanju.tv.core.logic

class DanmakuLayout(
    lanes: Int = 6,
    val speed: Double = 240.0,
    val gap: Double = 48.0,
    val maxWait: Double = 2.0,
    val maxWaiting: Int = 24,
    var screenWidth: Double = 1920.0,
) {
    data class Placement(
        val text: String,
        val width: Double,
        val lane: Int,
    )

    private data class Waiting(
        val text: String,
        val width: Double,
        val since: Double,
    )

    var lanes: Int = lanes.coerceAtLeast(1)
        private set
    private var freeAt = MutableList(this.lanes) { 0.0 }
    private val waiting = mutableListOf<Waiting>()
    private val onScreenUntil = mutableMapOf<String, Double>()
    val nextWake: Double? get() = if (waiting.isEmpty()) null else freeAt.minOrNull()

    fun setLanes(value: Int) {
        val count = value.coerceAtLeast(1)
        if (count == lanes) return
        lanes = count
        freeAt = MutableList(count) { idx -> freeAt.getOrElse(idx) { 0.0 } }
    }

    fun duration(width: Double): Double = (screenWidth + width) / speed

    fun submit(
        comments: List<Pair<String, Double>>,
        now: Double,
    ): List<Placement> = submit(comments, now, { it.first }, { it.second })

    fun <T> submit(
        comments: List<T>,
        now: Double,
        text: (T) -> String,
        width: (T) -> Double,
    ): List<Placement> {
        dropExpired(now)
        for (comment in comments) {
            if (waiting.size >= maxWaiting) break
            val message = text(comment)
            if ((onScreenUntil[message] ?: 0.0) > now || waiting.any { it.text == message }) continue
            waiting.add(Waiting(message, width(comment), now))
        }
        return placeWaiting(now)
    }

    fun drain(now: Double): List<Placement> {
        dropExpired(now)
        return placeWaiting(now)
    }

    fun clear() {
        freeAt = MutableList(lanes) { 0.0 }
        waiting.clear()
        onScreenUntil.clear()
    }

    private fun placeWaiting(now: Double): List<Placement> {
        val placed = mutableListOf<Placement>()
        while (waiting.isNotEmpty()) {
            val lane = freeAt.indexOfFirst { it <= now }
            if (lane < 0) break
            val next = waiting.removeAt(0)
            freeAt[lane] = now + (next.width + gap) / speed
            onScreenUntil[next.text] = now + duration(next.width)
            placed.add(Placement(next.text, next.width, lane))
        }
        return placed
    }

    private fun dropExpired(now: Double) {
        waiting.removeAll { now - it.since > maxWait }
        if (onScreenUntil.size > 200) onScreenUntil.entries.removeAll { it.value <= now }
    }
}
