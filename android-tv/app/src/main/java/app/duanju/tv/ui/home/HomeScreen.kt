package app.duanju.tv.ui.home

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import app.duanju.tv.core.SeriesItem
import app.duanju.tv.ui.components.PosterCard
import app.duanju.tv.ui.theme.TvColors
import app.duanju.tv.ui.theme.TvRadius
import app.duanju.tv.ui.theme.TvSpacing
import app.duanju.tv.ui.theme.TvTextSize

@Composable
fun HomeScreen(
    onSeriesClick: (SeriesItem) -> Unit,
    onSeriesFocused: ((SeriesItem) -> Unit)? = null,
) {
    val homeViewModel: HomeViewModel = viewModel()
    val state by homeViewModel.uiState.collectAsState()
    Column(Modifier.fillMaxSize().padding(horizontal = TvSpacing.posterPage)) {
        CategoryBar(state, homeViewModel)
        if (state.warning.isNotBlank()) Text(state.warning, color = TvColors.textSecondary, fontSize = TvTextSize.caption2)
        when {
            state.loading && state.items.isEmpty() -> LoadingContent()
            state.items.isEmpty() -> EmptyContent(state.error, homeViewModel::refresh)
            else -> CatalogGrid(state, homeViewModel, onSeriesClick, onSeriesFocused)
        }
    }
}

@Composable
private fun CategoryBar(
    state: HomeUiState,
    viewModel: HomeViewModel,
) {
    Row(Modifier.fillMaxWidth().padding(top = 14.dp, bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        LazyRow(horizontalArrangement = Arrangement.spacedBy(12.dp), modifier = Modifier.weight(1f)) {
            items(state.categories.size) { index ->
                val category = state.categories[index]
                CategoryChip(category.name, category.id == state.selectedCategory) { viewModel.selectCategory(category.id) }
            }
        }
        Spacer(Modifier.width(12.dp))
        TextButton(onClick = viewModel::refresh) { Text("刷新", fontSize = TvTextSize.caption) }
    }
}

@Composable
private fun CategoryChip(
    title: String,
    selected: Boolean,
    onClick: () -> Unit,
) {
    Surface(
        onClick = onClick,
        shape = RoundedCornerShape(TvRadius.pill),
        color = if (selected) TvColors.accent else TvColors.surface,
        border = if (selected) null else BorderStroke(1.dp, TvColors.surfaceBright),
    ) {
        Text(
            title,
            color = TvColors.textPrimary,
            fontSize = TvTextSize.caption2,
            modifier = Modifier.padding(horizontal = 22.dp, vertical = 12.dp),
        )
    }
}

@Composable
private fun CatalogGrid(
    state: HomeUiState,
    viewModel: HomeViewModel,
    onSeriesClick: (SeriesItem) -> Unit,
    onSeriesFocused: ((SeriesItem) -> Unit)?,
) {
    LazyVerticalGrid(
        columns = GridCells.Fixed(5),
        modifier = Modifier.fillMaxSize(),
        horizontalArrangement = Arrangement.spacedBy(22.dp),
        verticalArrangement = Arrangement.spacedBy(28.dp),
    ) {
        itemsIndexed(state.items, key = { _, item -> item.id }) { index, item ->
            PosterCard(item, Modifier.onFocusChanged { if (it.hasFocus) onSeriesFocused?.invoke(item) }) { onSeriesClick(item) }
            androidx.compose.runtime.LaunchedEffect(index, state.items.size) { viewModel.loadMoreIfNeeded(index) }
        }
        if (state.loadingMore) item { CircularProgressIndicator(Modifier.padding(36.dp)) }
        if (state.error != null) item { Text(state.error, color = TvColors.textSecondary, modifier = Modifier.padding(24.dp)) }
    }
}

@Composable
private fun LoadingContent() {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
}

@Composable
private fun EmptyContent(
    error: String?,
    onRetry: () -> Unit,
) {
    Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Text(error ?: "暂无内容，换个分类看看。", color = TvColors.textSecondary, style = MaterialTheme.typography.bodyLarge)
        TextButton(onClick = onRetry) { Text("重试") }
    }
}
