package app.duanju.tv

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.duanju.tv.core.AppStore
import app.duanju.tv.core.CoreClient
import app.duanju.tv.core.SeriesItem
import app.duanju.tv.player.PlayerScreen
import app.duanju.tv.ui.feed.FeedScreen
import app.duanju.tv.ui.login.HongguoLoginDialog
import app.duanju.tv.ui.theme.GuoAppTvTheme
import app.duanju.tv.ui.theme.TvColors

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        val app = application as GuoAppTvApplication
        setContent { MainTvApp(app.store, filesDir.absolutePath) }
    }
}

@Composable
private fun MainTvApp(
    store: AppStore,
    dataDir: String,
) {
    GuoAppTvTheme { MainTvContent(store, dataDir) }
}

@Composable
private fun MainTvContent(
    store: AppStore,
    dataDir: String,
) {
    var selectedTab by remember { mutableIntStateOf(0) }
    var initialized by remember { mutableStateOf(false) }
    var startupError by remember { mutableStateOf<String?>(null) }
    var startupAttempt by remember { mutableIntStateOf(0) }
    var playingSeries by remember { mutableStateOf<SeriesItem?>(null) }
    val showLogin by store.showLoginDialog.collectAsState()
    val activeSeries = playingSeries
    LaunchedEffect(startupAttempt) { initializeApp(store, dataDir, { initialized = true }, { startupError = it }) }
    if (activeSeries != null) {
        PlayerScreen(store, activeSeries) { playingSeries = null }
    } else {
        Column(Modifier.fillMaxSize()) {
            MainNavigationBar(selectedTab) { selectedTab = it }
            MainBody(
                store,
                selectedTab,
                initialized,
                startupError,
                Modifier.weight(1f),
                MainBodyCallbacks(
                    onRetry = {
                        startupError = null
                        initialized = false
                        startupAttempt += 1
                    },
                    onSeriesClick = { playingSeries = it },
                ),
            )
        }
    }
    if (showLogin) HongguoLoginDialog(store, store::dismissLoginForSession)
}

private data class MainBodyCallbacks(
    val onRetry: () -> Unit,
    val onSeriesClick: (SeriesItem) -> Unit,
)

private suspend fun initializeApp(
    store: AppStore,
    dataDir: String,
    onReady: () -> Unit,
    onError: (String) -> Unit,
) {
    try {
        CoreClient.ensureInitialized(dataDir)
        store.bootstrap()
        onReady()
    } catch (error: Exception) {
        onError(error.message ?: "应用启动失败")
    }
}

@Composable
private fun MainNavigationBar(
    selectedTab: Int,
    onSelect: (Int) -> Unit,
) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 42.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        listOf("推荐", "剧场", "追剧", "搜索", "设置").forEachIndexed { index, label ->
            Button(
                onClick = { onSelect(index) },
                colors =
                    ButtonDefaults.buttonColors(
                        containerColor = if (selectedTab == index) TvColors.accent else TvColors.surfaceBright,
                        contentColor = TvColors.textPrimary,
                    ),
            ) {
                Text(label, fontWeight = if (selectedTab == index) FontWeight.Bold else FontWeight.Normal)
            }
        }
    }
}

@Composable
private fun MainBody(
    store: AppStore,
    selectedTab: Int,
    initialized: Boolean,
    startupError: String?,
    modifier: Modifier,
    callbacks: MainBodyCallbacks,
) {
    when {
        !initialized && startupError == null -> StartupProgress(modifier)
        startupError != null -> StartupFailure(startupError, modifier, callbacks.onRetry)
        selectedTab == 0 -> FeedScreen(store = store, onSeriesClick = callbacks.onSeriesClick, modifier = modifier)
        else -> PlaceholderTab(selectedTab, modifier)
    }
}

@Composable
private fun StartupProgress(modifier: Modifier) {
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        CircularProgressIndicator()
    }
}

@Composable
private fun StartupFailure(
    message: String,
    modifier: Modifier,
    onRetry: () -> Unit,
) {
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Text(message, color = TvColors.textSecondary)
        Button(onClick = onRetry) { Text("重试启动") }
    }
}

@Composable
private fun PlaceholderTab(
    selectedTab: Int,
    modifier: Modifier,
) {
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Text(listOf("", "剧场", "追剧", "搜索", "设置")[selectedTab], style = MaterialTheme.typography.headlineLarge)
        Text("即将开放", color = TvColors.textSecondary, modifier = Modifier.padding(top = 12.dp))
    }
}
