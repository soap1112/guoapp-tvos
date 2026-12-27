package app.duanju.tv.ui.feed

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import app.duanju.tv.core.CoreClient
import app.duanju.tv.core.SeriesItem
import app.duanju.tv.core.logic.FeedPaging
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

data class FeedUiState(
    val items: List<SeriesItem> = emptyList(),
    val loading: Boolean = false,
    val refreshing: Boolean = false,
    val loadingMore: Boolean = false,
    val error: String? = null,
    val hasMore: Boolean = true,
)

class FeedViewModel : ViewModel() {
    private val _uiState = MutableStateFlow(FeedUiState(loading = true))
    val uiState: StateFlow<FeedUiState> = _uiState.asStateFlow()
    private var paging = FeedPaging.State()
    private var cursor: String? = null
    private var requestJob: kotlinx.coroutines.Job? = null

    init {
        refresh()
    }

    fun refresh() {
        requestJob?.cancel()
        requestJob =
            viewModelScope.launch {
                paging = FeedPaging.State()
                cursor = null
                _uiState.value = FeedUiState(loading = true, refreshing = true)
                try {
                    val page = CoreClient.fetchRecommendations("home_feed", refresh = true)
                    paging = paging.accept(page)
                    cursor = page.nextCursor
                    _uiState.value =
                        FeedUiState(
                            items = paging.items,
                            hasMore = paging.hasMore,
                        )
                } catch (error: CancellationException) {
                    throw error
                } catch (error: Exception) {
                    _uiState.value = FeedUiState(error = error.message ?: "推荐加载失败")
                }
            }
    }

    fun loadMoreIfNeeded(index: Int) {
        val current = _uiState.value
        if (!FeedPaging.shouldLoadMoreFocused(index, current.items.size, current.hasMore, current.loadingMore)) return
        requestJob?.cancel()
        requestJob =
            viewModelScope.launch {
                _uiState.value = _uiState.value.copy(loadingMore = true, error = null)
                try {
                    var nextPool = paging.pool
                    while (nextPool != null && !paging.hasMoreInPool) {
                        val next = paging.advancePool()
                        if (next === paging) break
                        paging = next
                        cursor = null
                        nextPool = paging.pool
                    }
                    if (nextPool != null) {
                        val page = CoreClient.fetchRecommendations(nextPool, cursor = cursor)
                        paging = paging.accept(page)
                        cursor = page.nextCursor
                    }
                    _uiState.value =
                        FeedUiState(
                            items = paging.items,
                            hasMore = paging.hasMore,
                        )
                } catch (error: CancellationException) {
                    throw error
                } catch (error: Exception) {
                    _uiState.value = _uiState.value.copy(loadingMore = false, error = error.message ?: "加载失败")
                }
            }
    }
}
