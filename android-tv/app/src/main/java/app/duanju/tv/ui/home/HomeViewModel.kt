package app.duanju.tv.ui.home

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import app.duanju.tv.core.BrowseCategory
import app.duanju.tv.core.CoreBrowseClient
import app.duanju.tv.core.SeriesItem
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

data class HomeUiState(
    val categories: List<BrowseCategory> = listOf(BrowseCategory("", "全部")),
    val selectedCategory: String = "",
    val items: List<SeriesItem> = emptyList(),
    val page: Int = 1,
    val hasMore: Boolean = true,
    val loading: Boolean = true,
    val loadingMore: Boolean = false,
    val error: String? = null,
    val warning: String = "",
)

class HomeViewModel : ViewModel() {
    private val _uiState = MutableStateFlow(HomeUiState())
    val uiState: StateFlow<HomeUiState> = _uiState.asStateFlow()
    private var requestJob: Job? = null

    init {
        loadCategoriesAndCatalog()
    }

    fun selectCategory(category: String) {
        if (category == _uiState.value.selectedCategory) return
        requestJob?.cancel()
        _uiState.value = _uiState.value.copy(selectedCategory = category, items = emptyList(), page = 1, hasMore = true)
        loadPage(force = false)
    }

    fun refresh() {
        requestJob?.cancel()
        _uiState.value = _uiState.value.copy(items = emptyList(), page = 1, hasMore = true)
        loadPage(force = true)
    }

    fun loadMoreIfNeeded(index: Int) {
        val state = _uiState.value
        if (index < state.items.size - 8 || state.loadingMore || state.loading || !state.hasMore) return
        requestJob?.cancel()
        requestJob = viewModelScope.launch { appendNextPage() }
    }

    private fun loadCategoriesAndCatalog() {
        requestJob =
            viewModelScope.launch {
                try {
                    val categories = CoreBrowseClient.fetchCategories()
                    _uiState.value =
                        _uiState.value.copy(categories = listOf(BrowseCategory("", "全部")) + categories.filter { it.id.isNotEmpty() })
                } catch (error: CancellationException) {
                    throw error
                } catch (error: Exception) {
                    _uiState.value = _uiState.value.copy(error = error.message ?: "分类加载失败")
                }
                loadFirstPage(false)
            }
    }

    private fun loadPage(force: Boolean) {
        requestJob = viewModelScope.launch { loadFirstPage(force) }
    }

    private suspend fun loadFirstPage(force: Boolean) {
        _uiState.value = _uiState.value.copy(loading = true, loadingMore = false, error = null)
        try {
            val page = CoreBrowseClient.fetchCatalog(category = _uiState.value.selectedCategory, force = force)
            _uiState.value =
                _uiState.value.copy(items = page.items, page = page.page, hasMore = page.hasMore, warning = page.warning, loading = false)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            _uiState.value = _uiState.value.copy(loading = false, error = error.message ?: "剧场加载失败")
        }
    }

    private suspend fun appendNextPage() {
        val state = _uiState.value
        _uiState.value = state.copy(loadingMore = true, error = null)
        try {
            val next = CoreBrowseClient.fetchCatalog(page = state.page + 1, category = state.selectedCategory)
            val current = _uiState.value
            val unique = (current.items + next.items).distinctBy(SeriesItem::id)
            _uiState.value =
                current.copy(items = unique, page = next.page, hasMore = next.hasMore, warning = next.warning, loadingMore = false)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            _uiState.value = _uiState.value.copy(loadingMore = false, error = error.message ?: "加载更多失败")
        }
    }
}
