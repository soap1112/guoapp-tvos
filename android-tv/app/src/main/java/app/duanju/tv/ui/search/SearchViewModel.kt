package app.duanju.tv.ui.search

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import app.duanju.tv.core.CoreClient
import app.duanju.tv.core.SeriesItem
import app.duanju.tv.core.objects
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive

data class SearchUiState(
    val query: String = "",
    val suggestions: List<String> = emptyList(),
    val results: List<SeriesItem> = emptyList(),
    val loading: Boolean = false,
    val error: String? = null,
)

class SearchViewModel : ViewModel() {
    private val _uiState = MutableStateFlow(SearchUiState())
    val uiState: StateFlow<SearchUiState> = _uiState.asStateFlow()
    private var searchJob: Job? = null
    private var suggestionJob: Job? = null

    fun updateQuery(value: String) {
        if (value == _uiState.value.query) return
        _uiState.value = _uiState.value.copy(query = value, error = null)
        schedule(value)
    }

    fun searchNow() {
        val query = _uiState.value.query.trim()
        if (query.isEmpty()) return
        searchJob?.cancel()
        searchJob = viewModelScope.launch { search(query) }
    }

    fun clear() {
        searchJob?.cancel()
        suggestionJob?.cancel()
        _uiState.value = SearchUiState()
    }

    private fun schedule(value: String) {
        searchJob?.cancel()
        suggestionJob?.cancel()
        val query = value.trim()
        if (query.isEmpty()) {
            _uiState.value = _uiState.value.copy(suggestions = emptyList(), results = emptyList(), loading = false)
            return
        }
        searchJob =
            viewModelScope.launch {
                delay(600)
                search(query)
            }
        suggestionJob =
            viewModelScope.launch {
                delay(300)
                loadSuggestions(query)
            }
    }

    private suspend fun search(query: String) {
        _uiState.value = _uiState.value.copy(loading = true, error = null)
        try {
            val data =
                CoreClient.call(
                    mapOf(
                        "action" to "catalog",
                        "source" to "hongguo",
                        "page" to 1,
                        "query" to query,
                        "category" to "",
                        "force" to false,
                    ),
                    session = "search",
                )
            _uiState.value = _uiState.value.copy(results = data.objects("items").map(SeriesItem::fromJson), loading = false)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            _uiState.value = _uiState.value.copy(loading = false, error = error.message ?: "搜索失败")
        }
    }

    private suspend fun loadSuggestions(query: String) {
        try {
            val data = CoreClient.call(mapOf("action" to "suggestions", "query" to query), session = "suggestions")
            val words =
                data["items"]
                    ?.jsonArray
                    ?.map { it.jsonPrimitive.content }
                    .orEmpty()
                    .filter { it != query }
            _uiState.value = _uiState.value.copy(suggestions = words)
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            _uiState.value = _uiState.value.copy(suggestions = emptyList())
        }
    }
}
