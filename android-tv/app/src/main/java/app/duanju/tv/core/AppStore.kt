package app.duanju.tv.core

import android.content.Context
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/** App-scoped account and watch history state. */
class AppStore(
    context: Context,
) {
    private val appContext = context.applicationContext
    private val storage = AccountStorage(appContext)
    private val accountClient = HongguoAccountClient()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val stateLock = Any()
    private var accountGeneration = 0L
    private var loginSkippedThisSession = false

    private val _account = MutableStateFlow(storage.loadAccount())
    val account: StateFlow<HongguoAccount?> = _account.asStateFlow()

    private val _showLoginDialog = MutableStateFlow(false)
    val showLoginDialog: StateFlow<Boolean> = _showLoginDialog.asStateFlow()

    private val _watchHistory = MutableStateFlow<List<WatchRecord>>(emptyList())
    val watchHistory: StateFlow<List<WatchRecord>> = _watchHistory.asStateFlow()

    fun bootstrap() {
        val saved = storage.loadAccount()
        _account.value = saved
        _showLoginDialog.value = saved == null && !loginSkippedThisSession
        if (saved != null) {
            scope.launch {
                accountClient.setAccount(saved)
                syncCloudHistory()
            }
        }
    }

    fun onLoginSuccess(account: HongguoAccount) {
        storage.saveAccount(account)
        synchronized(stateLock) {
            accountGeneration += 1
            _account.value = account
            _showLoginDialog.value = false
        }
        loginSkippedThisSession = false
        scope.launch {
            accountClient.setAccount(account)
            syncCloudHistory()
        }
    }

    fun dismissLoginForSession() {
        loginSkippedThisSession = true
        _showLoginDialog.value = false
    }

    fun openLoginDialog() {
        _showLoginDialog.value = true
    }

    fun loginClient(): HongguoAccountClient = accountClient

    fun recordLocalProgress(record: WatchRecord) {
        synchronized(stateLock) {
            _watchHistory.value =
                listOf(record) + _watchHistory.value.filterNot { it.series.bookId == record.series.bookId }
        }
    }

    fun logout() {
        storage.clearAccount()
        synchronized(stateLock) {
            accountGeneration += 1
            _account.value = null
            _showLoginDialog.value = false
        }
        scope.launch { accountClient.setAccount(null) }
    }

    suspend fun syncCloudHistory() {
        val captured: HongguoAccount
        val generation: Long
        synchronized(stateLock) {
            captured = _account.value ?: return
            generation = accountGeneration
        }
        val items = accountClient.hongguoCloudHistory(captured)
        synchronized(stateLock) {
            if (generation != accountGeneration || _account.value != captured) return
            val cloudRecords =
                items.map { item ->
                    WatchRecord(
                        series =
                            SeriesItem(
                                id = "hongguo:${item.bookId}",
                                bookId = item.bookId,
                                title = item.title,
                                cover = item.cover,
                                source = "hongguo",
                                heat = "",
                                playCount = "",
                                score = "",
                                episodeCount = item.episodeCount,
                                intro = "",
                            ),
                        episode = item.episodeIndex,
                        episodeTitle = "第${item.episodeIndex}集",
                        position = item.positionMs / 1000.0,
                        duration = item.durationMs / 1000.0,
                        updatedAt = item.updatedAtMs,
                    )
                }
            val merged =
                (_watchHistory.value + cloudRecords)
                    .groupBy { it.episodeKey }
                    .values
                    .map { records -> records.maxBy { it.updatedAt } }
                    .sortedByDescending { it.updatedAt }
            _watchHistory.value = merged
        }
    }
}
