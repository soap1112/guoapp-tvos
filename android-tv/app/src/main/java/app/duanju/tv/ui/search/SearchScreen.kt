package app.duanju.tv.ui.search

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import app.duanju.tv.core.SeriesItem
import app.duanju.tv.ui.components.PosterCard
import app.duanju.tv.ui.theme.TvColors
import app.duanju.tv.ui.theme.TvRadius
import app.duanju.tv.ui.theme.TvSpacing
import app.duanju.tv.ui.theme.TvTextSize

@Composable
fun SearchScreen(
    onSeriesClick: (SeriesItem) -> Unit,
    onSeriesFocused: ((SeriesItem) -> Unit)? = null,
) {
    val searchViewModel: SearchViewModel = viewModel()
    val state by searchViewModel.uiState.collectAsState()
    Column(Modifier.fillMaxSize().padding(horizontal = 44.dp), verticalArrangement = Arrangement.spacedBy(TvSpacing.grid)) {
        SearchControls(state, searchViewModel)
        if (state.suggestions.isNotEmpty()) SuggestionRow(state.suggestions, searchViewModel::updateQuery)
        SearchResults(state, onSeriesClick, onSeriesFocused)
    }
}

@Composable
private fun SearchControls(
    state: SearchUiState,
    model: SearchViewModel,
) {
    Row(
        Modifier.fillMaxWidth().padding(top = 22.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        SearchInput(state.query, model::updateQuery, model::searchNow, Modifier.weight(1f))
        Button(onClick = model::searchNow) { Text("搜索") }
        TextButton(onClick = model::clear, enabled = state.query.isNotEmpty()) { Text("清空") }
    }
}

@Composable
private fun SearchInput(
    query: String,
    onChange: (String) -> Unit,
    onSearch: () -> Unit,
    modifier: Modifier,
) {
    Surface(
        shape = RoundedCornerShape(TvRadius.large),
        color = TvColors.surface,
        border = BorderStroke(1.dp, TvColors.surfaceBright),
        modifier = modifier,
    ) {
        BasicTextField(
            value = query,
            onValueChange = onChange,
            singleLine = true,
            textStyle = MaterialTheme.typography.bodyLarge.copy(color = TvColors.textPrimary),
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
            keyboardActions = KeyboardActions(onSearch = { onSearch() }),
            decorationBox = { field ->
                Row(Modifier.fillMaxWidth().padding(horizontal = 22.dp, vertical = 17.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (query.isEmpty()) Text("输入剧名、演员或关键词", color = TvColors.textSecondary, fontSize = TvTextSize.body)
                    field()
                }
            },
        )
    }
}

@Composable
private fun SuggestionRow(
    suggestions: List<String>,
    onSelect: (String) -> Unit,
) {
    LazyRow(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        items(suggestions.size, key = { suggestions[it] }) { index ->
            val word = suggestions[index]
            Surface(onClick = { onSelect(word) }, shape = RoundedCornerShape(TvRadius.pill), color = TvColors.surfaceBright) {
                Text(
                    word,
                    Modifier.padding(horizontal = 20.dp, vertical = 10.dp),
                    color = TvColors.textPrimary,
                    fontSize = TvTextSize.caption,
                )
            }
        }
    }
}

@Composable
private fun SearchResults(
    state: SearchUiState,
    onClick: (SeriesItem) -> Unit,
    onFocused: ((SeriesItem) -> Unit)?,
) {
    when {
        state.error != null -> Text(state.error, color = TvColors.textSecondary, modifier = Modifier.padding(top = 20.dp))
        state.results.isEmpty() && state.loading -> Text("正在搜索…", color = TvColors.textSecondary)
        state.results.isEmpty() && state.query.isNotBlank() -> Text("没有找到相关短剧", color = TvColors.textSecondary)
        else -> ResultGrid(state.results, onClick, onFocused)
    }
}

@Composable
private fun ResultGrid(
    items: List<SeriesItem>,
    onClick: (SeriesItem) -> Unit,
    onFocused: ((SeriesItem) -> Unit)?,
) {
    LazyVerticalGrid(
        columns = GridCells.Fixed(5),
        modifier = Modifier.fillMaxSize(),
        horizontalArrangement = Arrangement.spacedBy(22.dp),
        verticalArrangement = Arrangement.spacedBy(28.dp),
    ) {
        items(items.size, key = { items[it].id }) { index ->
            val item = items[index]
            PosterCard(item, Modifier.onFocusChanged { if (it.isFocused) onFocused?.invoke(item) }) { onClick(item) }
        }
    }
}
