package app.duanju.tv.ui.feed

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import app.duanju.tv.core.AppStore
import app.duanju.tv.core.SeriesItem
import app.duanju.tv.ui.components.PosterCard
import app.duanju.tv.ui.theme.TvColors
import app.duanju.tv.ui.theme.TvTextSize

@Composable
fun FeedScreen(
    store: AppStore,
    onSeriesClick: (SeriesItem) -> Unit,
    modifier: Modifier = Modifier,
    feedViewModel: FeedViewModel = viewModel(),
    onSeriesFocused: ((SeriesItem) -> Unit)? = null,
) {
    val state by feedViewModel.uiState.collectAsState()
    val account by store.account.collectAsState()
    Column(modifier.fillMaxSize().padding(horizontal = 44.dp)) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(top = 22.dp, bottom = 18.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(18.dp),
        ) {
            Text("推荐", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold, color = TvColors.textPrimary)
            androidx.compose.foundation.layout
                .Spacer(Modifier.weight(1f))
            Button(onClick = feedViewModel::refresh) { Text("换一批") }
            TextButton(onClick = { if (account == null) store.openLoginDialog() }) {
                Text(account?.nickname?.ifBlank { "已登录" } ?: "扫码登录")
            }
        }
        when {
            state.loading && state.items.isEmpty() -> {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator()
                }
            }

            state.items.isEmpty() -> {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(18.dp)) {
                        Text(state.error ?: "暂时没有推荐内容", color = TvColors.textSecondary, fontSize = TvTextSize.body)
                        Button(onClick = feedViewModel::refresh) { Text("重试") }
                    }
                }
            }

            else -> {
                LazyVerticalGrid(
                    columns = GridCells.Fixed(5),
                    modifier = Modifier.fillMaxSize(),
                    horizontalArrangement = Arrangement.spacedBy(22.dp),
                    verticalArrangement = Arrangement.spacedBy(28.dp),
                ) {
                    itemsIndexed(state.items, key = { _, item -> item.id }) { index, item ->
                        PosterCard(item, Modifier.onFocusChanged { if (it.hasFocus) onSeriesFocused?.invoke(item) }) {
                            onSeriesClick(item)
                        }
                        androidx.compose.runtime.LaunchedEffect(index, state.items.size) {
                            feedViewModel.loadMoreIfNeeded(index)
                        }
                    }
                    if (state.loadingMore) {
                        item { CircularProgressIndicator(Modifier.padding(36.dp)) }
                    }
                    if (state.error != null) {
                        item {
                            Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                                Text(state.error.orEmpty(), maxLines = 2, overflow = TextOverflow.Ellipsis, color = TvColors.textSecondary)
                                Button(onClick = { feedViewModel.loadMoreIfNeeded(state.items.lastIndex) }) { Text("重试") }
                            }
                        }
                    }
                }
            }
        }
    }
}
