package app.duanju.tv.core.logic

import app.duanju.tv.core.RecommendationPage
import app.duanju.tv.core.SeriesItem

object FeedPaging {
    val pools = listOf("home_feed", "find_drama", "short_play", "comic_series", "ai_series")
    const val prefetchTailThreshold = 5
    const val maxEmptyBatches = 3

    data class Progress(
        val hasMore: Boolean,
        val emptyBatches: Int,
    )

    data class State(
        val poolIndex: Int = 0,
        val items: List<SeriesItem> = emptyList(),
        val hasMoreInPool: Boolean = true,
        val emptyBatches: Int = 0,
    ) {
        val pool: String? get() = pools.getOrNull(poolIndex)
        val hasMore: Boolean get() = hasMoreInPool || poolIndex + 1 < pools.size

        fun accept(page: RecommendationPage): State {
            val merged = merge(items, page.items, SeriesItem::id)
            val progress = afterBatch(page.hasMore, merged.size > items.size, emptyBatches)
            return copy(items = merged, hasMoreInPool = progress.hasMore, emptyBatches = progress.emptyBatches)
        }

        fun advancePool(): State =
            if (hasMoreInPool || poolIndex + 1 >= pools.size) {
                this
            } else {
                copy(poolIndex = poolIndex + 1, hasMoreInPool = true, emptyBatches = 0)
            }
    }

    fun shouldLoadMore(
        currentIndex: Int,
        count: Int,
        hasMore: Boolean,
        loading: Boolean,
    ): Boolean = hasMore && !loading && count - currentIndex - 1 < 10

    fun shouldLoadMoreFocused(
        focusedIndex: Int,
        count: Int,
        hasMore: Boolean,
        loading: Boolean,
    ): Boolean = hasMore && !loading && focusedIndex in 0 until count && count - 1 - focusedIndex < prefetchTailThreshold

    fun afterBatch(
        hasMore: Boolean,
        grew: Boolean,
        emptyBatches: Int,
    ): Progress {
        if (!hasMore) return Progress(false, if (grew) 0 else emptyBatches)
        if (grew) return Progress(true, 0)
        val empties = emptyBatches + 1
        return Progress(empties < maxEmptyBatches, empties)
    }

    fun <T> merge(
        existing: List<T>,
        incoming: List<T>,
        id: (T) -> String,
    ): List<T> {
        val seen = existing.map(id).toMutableSet()
        return existing + incoming.filter { item -> id(item).let { it.isNotEmpty() && seen.add(it) } }
    }
}
