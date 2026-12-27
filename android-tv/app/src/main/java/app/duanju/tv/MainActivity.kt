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
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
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
import app.duanju.tv.core.UserSettings
import app.duanju.tv.media.EdgeTtsSpeaker
import app.duanju.tv.player.PlayerScreen
import app.duanju.tv.ui.detail.DetailScreen
import app.duanju.tv.ui.feed.FeedScreen
import app.duanju.tv.ui.home.HomeScreen
import app.duanju.tv.ui.login.HongguoLoginDialog
import app.duanju.tv.ui.mylist.MyListScreen
import app.duanju.tv.ui.search.SearchScreen
import app.duanju.tv.ui.settings.SettingsScreen
import app.duanju.tv.ui.theme.GuoAppTvTheme
import app.duanju.tv.ui.theme.TvColors

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        val app = application as GuoAppTvApplication
        setContent { MainTvApp(app, filesDir.absolutePath) }
    }
}

private data class BrowserServices(
    val store: AppStore,
    val settings: UserSettings,
    val speaker: EdgeTtsSpeaker,
)

private data class StartupStatus(
    val initialized: Boolean = false,
    val error: String? = null,
    val attempt: Int = 0,
)

private data class MainCallbacks(
    val onRetry: () -> Unit,
    val onSeriesSelected: (SeriesItem) -> Unit,
)

private data class PlayRequest(
    val series: SeriesItem,
    val episodeIndex: Int?,
)

@Composable
private fun MainTvApp(
    app: GuoAppTvApplication,
    dataDir: String,
) {
    GuoAppTvTheme {
        MainTvContent(app, dataDir, BrowserServices(app.store, app.userSettings, app.ttsSpeaker))
    }
}

@Composable
private fun MainTvContent(
    app: GuoAppTvApplication,
    dataDir: String,
    browser: BrowserServices,
) {
    var selectedTab by remember { mutableStateOf(0) }
    var startup by remember { mutableStateOf(StartupStatus()) }
    var detailSeries by remember { mutableStateOf<SeriesItem?>(null) }
    var playRequest by remember { mutableStateOf<PlayRequest?>(null) }
    val showLogin by app.store.showLoginDialog.collectAsState()
    val activeDetail = detailSeries
    val activePlayback = playRequest
    LaunchedEffect(startup.attempt) {
        initializeApp(app.store, dataDir, { startup = startup.copy(initialized = true) }, {
            startup =
                startup.copy(error = it)
        })
    }
    val callbacks =
        MainCallbacks({ startup = StartupStatus(attempt = startup.attempt + 1) }, {
            browser.speaker.stop()
            detailSeries = it
        })
    when {
        activePlayback != null -> {
            PlayerScreen(
                browser.store,
                browser.settings,
                activePlayback.series,
                activePlayback.episodeIndex,
            ) { playRequest = null }
        }

        activeDetail != null -> {
            DetailScreen(
                activeDetail,
                { series, index ->
                    browser.speaker.stop()
                    playRequest = PlayRequest(series, index)
                },
            ) { detailSeries = null }
        }

        else -> {
            MainShell(browser, selectedTab, startup, callbacks) {
                browser.speaker.stop()
                selectedTab = it
            }
        }
    }
    if (showLogin) HongguoLoginDialog(app.store, app.store::dismissLoginForSession)
}

@Composable
private fun MainShell(
    browser: BrowserServices,
    selectedTab: Int,
    startup: StartupStatus,
    callbacks: MainCallbacks,
    onTabSelect: (Int) -> Unit,
) {
    Column(Modifier.fillMaxSize()) {
        MainNavigationBar(selectedTab, onTabSelect)
        MainBody(browser, selectedTab, startup, Modifier.weight(1f), callbacks)
    }
}

@Composable
private fun MainBody(
    browser: BrowserServices,
    selectedTab: Int,
    startup: StartupStatus,
    modifier: Modifier,
    callbacks: MainCallbacks,
) {
    val onFocused: (SeriesItem) -> Unit = { series ->
        browser.speaker.speak(series.title, browser.settings.speechVoice.value, browser.settings.speechEnabled.value)
    }
    when {
        !startup.initialized && startup.error == null -> StartupProgress(modifier)
        startup.error != null -> StartupFailure(startup.error, modifier, callbacks.onRetry)
        selectedTab == 0 -> FeedScreen(browser.store, callbacks.onSeriesSelected, modifier, onSeriesFocused = onFocused)
        selectedTab == 1 -> HomeScreen(callbacks.onSeriesSelected, onFocused)
        selectedTab == 2 -> MyListScreen(browser.store, callbacks.onSeriesSelected, onFocused)
        selectedTab == 3 -> SearchScreen(callbacks.onSeriesSelected, onFocused)
        else -> SettingsScreen(browser.store, browser.settings) { browser.store.openLoginDialog() }
    }
}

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
        Modifier.fillMaxWidth().padding(horizontal = 42.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        listOf("推荐", "剧场", "追剧", "搜索", "设置").forEachIndexed { index, label ->
            Button(
                onClick = { onSelect(index) },
                colors =
                    ButtonDefaults.buttonColors(
                        containerColor =
                            if (selectedTab ==
                                index
                            ) {
                                TvColors.accent
                            } else {
                                TvColors.surfaceBright
                            },
                        contentColor = TvColors.textPrimary,
                    ),
            ) {
                Text(label, fontWeight = if (selectedTab == index) FontWeight.Bold else FontWeight.Normal)
            }
        }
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
