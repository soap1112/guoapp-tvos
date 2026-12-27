package app.duanju.tv.ui.mylist

import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.duanju.tv.core.AppStore
import app.duanju.tv.core.SeriesItem
import app.duanju.tv.core.WatchRecord
import app.duanju.tv.ui.components.PosterCard
import app.duanju.tv.ui.theme.TvColors
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

private data class EpisodeFilter(
    val minimum: Int,
    val label: String,
)

private data class WatchDay(
    val title: String,
    val records: List<WatchRecord>,
)

private val episodeFilters =
    listOf(
        EpisodeFilter(0, "全部"),
        EpisodeFilter(2, "看过 2 集+"),
        EpisodeFilter(5, "看过 5 集+"),
        EpisodeFilter(10, "看过 10 集+"),
        EpisodeFilter(50, "看过 50 集+"),
        EpisodeFilter(100, "看过 100 集+"),
    )

@Composable
fun MyListScreen(
    store: AppStore,
    onSeriesClick: (SeriesItem) -> Unit,
    onSeriesFocused: ((SeriesItem) -> Unit)? = null,
) {
    val history by store.watchHistory.collectAsState()
    var selectedMinimum by remember { mutableIntStateOf(2) }
    val allRecords = remember(history) { latestRecordPerSeries(history) }
    val visibleRecords =
        remember(allRecords, selectedMinimum) { allRecords.filter { it.episode >= selectedMinimum || selectedMinimum == 0 } }
    val days = remember(visibleRecords) { groupByDay(visibleRecords) }
    Column(
        Modifier
            .fillMaxSize()
            .background(TvColors.background)
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 44.dp),
    ) {
        ScreenHeader(allRecords.size)
        FilterBar(selectedMinimum, { selectedMinimum = it })
        when {
            allRecords.isEmpty() -> EmptyHistory(store::openLoginDialog)
            visibleRecords.isEmpty() -> NoFilterResults(allRecords.size) { selectedMinimum = 0 }
            else -> days.forEach { day -> WatchDaySection(day, onSeriesClick, onSeriesFocused) }
        }
    }
}

private fun latestRecordPerSeries(history: List<WatchRecord>): List<WatchRecord> =
    history
        .groupBy { it.series.id }
        .values
        .map { records -> records.maxBy { it.updatedAt } }
        .sortedByDescending { it.updatedAt }

private fun groupByDay(records: List<WatchRecord>): List<WatchDay> {
    val today = SimpleDateFormat("yyyy-MM-dd", Locale.getDefault()).format(Date())
    val yesterday = SimpleDateFormat("yyyy-MM-dd", Locale.getDefault()).format(Date(System.currentTimeMillis() - 86_400_000L))
    return records
        .groupBy { record -> SimpleDateFormat("yyyy-MM-dd", Locale.getDefault()).format(Date(record.updatedAt)) }
        .toSortedMap(compareByDescending { it })
        .map { (date, items) ->
            WatchDay(
                if (date == today) {
                    "今天"
                } else if (date == yesterday) {
                    "昨天"
                } else {
                    date
                },
                items,
            )
        }
}

@Composable
private fun ScreenHeader(count: Int) {
    Row(Modifier.fillMaxWidth().padding(top = 22.dp, bottom = 16.dp), verticalAlignment = Alignment.CenterVertically) {
        Text("继续观看", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold, color = TvColors.textPrimary)
        Text("  $count 部", color = TvColors.textSecondary, fontSize = 20.sp)
    }
}

@Composable
private fun FilterBar(
    selectedMinimum: Int,
    onSelect: (Int) -> Unit,
) {
    Row(
        Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(bottom = 22.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        episodeFilters.forEach { filter ->
            Surface(
                onClick = { onSelect(filter.minimum) },
                shape = RoundedCornerShape(999.dp),
                color = if (selectedMinimum == filter.minimum) TvColors.accent else TvColors.surfaceBright,
                modifier = Modifier.focusable(),
            ) {
                Text(
                    filter.label,
                    color = TvColors.textPrimary,
                    fontSize = 18.sp,
                    fontWeight = FontWeight.Medium,
                    modifier = Modifier.padding(horizontal = 18.dp, vertical = 10.dp),
                )
            }
        }
    }
}

@Composable
private fun WatchDaySection(
    day: WatchDay,
    onClick: (SeriesItem) -> Unit,
    onFocused: ((SeriesItem) -> Unit)?,
) {
    Column(Modifier.fillMaxWidth().padding(bottom = 30.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(day.title, color = TvColors.textPrimary, fontSize = 25.sp, fontWeight = FontWeight.Bold)
            Spacer(Modifier.weight(1f))
            Text("${day.records.size} 部", color = TvColors.textSecondary, fontSize = 18.sp)
        }
        day.records.chunked(5).forEach { row ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                row.forEach { record ->
                    WatchPoster(record, onClick, onFocused, Modifier.weight(1f))
                }
                repeat(5 - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

@Composable
private fun WatchPoster(
    record: WatchRecord,
    onClick: (SeriesItem) -> Unit,
    onFocused: ((SeriesItem) -> Unit)?,
    modifier: Modifier,
) {
    Column(modifier.onFocusChanged { if (it.hasFocus) onFocused?.invoke(record.series) }) {
        PosterCard(record.series, onClick = { onClick(record.series) })
        Text(
            "看到第 ${record.episode} 集",
            color = TvColors.textSecondary,
            fontSize = 16.sp,
            modifier = Modifier.padding(top = 4.dp, start = 2.dp),
        )
    }
}

@Composable
private fun NoFilterResults(
    count: Int,
    showAll: () -> Unit,
) {
    EmptyMessage("暂无符合筛选的记录", "另有 $count 部记录未满足当前集数条件")
    Button(onClick = showAll, modifier = Modifier.padding(bottom = 24.dp)) { Text("查看全部 $count 部") }
}

@Composable
private fun EmptyHistory(onSync: () -> Unit) {
    EmptyMessage("还没有观看记录", "去推荐页观看剧集，或扫码同步追剧记录")
    Button(onClick = onSync, modifier = Modifier.padding(bottom = 24.dp)) { Text("扫码同步") }
}

@Composable
private fun EmptyMessage(
    title: String,
    detail: String,
) {
    Box(Modifier.fillMaxWidth().padding(vertical = 42.dp), contentAlignment = Alignment.Center) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(title, color = TvColors.textPrimary, fontSize = 26.sp, fontWeight = FontWeight.Bold)
            Text(detail, color = TvColors.textSecondary, fontSize = 18.sp)
        }
    }
}
