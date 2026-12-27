package app.duanju.tv.core

import android.content.Context
import kotlinx.coroutines.CancellationException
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
    private var localHistory = emptyList<WatchRecord>()
    private var cloudHistory = emptyList<WatchRecord>()

    private val _account = MutableStateFlow(storage.loadAccount())
    val account: StateFlow<HongguoAccount?> = _account.asStateFlow()

    private val _showLoginDialog = MutableStateFlow(false)
    val showLoginDialog: StateFlow<Boolean> = _showLoginDialog.asStateFlow()

    private val _watchHistory = MutableStateFlow<List<WatchRecord>>(emptyList())
    val watchHistory: StateFlow<List<WatchRecord>> = _watchHistory.asStateFlow()

    private val _errorMessage = MutableStateFlow<String?>(null)
    val errorMessage: StateFlow<String?> = _errorMessage.asStateFlow()

    fun bootstrap() {
        val saved = storage.loadAccount()
        _account.value = saved
        _showLoginDialog.value = saved == null && !loginSkippedThisSession
        if (saved != null) {
            launchSafely("账号同步失败") {
                accountClient.setAccount(saved)
                syncCloudHistory()
            }
        }
    }

    fun onLoginSuccess(account: HongguoAccount) {
        storage.saveAccount(account)
        synchronized(stateLock) {
            accountGeneration += 1
            cloudHistory = emptyList()
            publishHistory()
            _account.value = account
            _showLoginDialog.value = false
        }
        loginSkippedThisSession = false
        launchSafely("登录后同步失败") {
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
            localHistory = listOf(record) + localHistory.filterNot { it.series.bookId == record.series.bookId }
            publishHistory()
        }
    }

    fun logout() {
        storage.clearAccount()
        synchronized(stateLock) {
            accountGeneration += 1
            cloudHistory = emptyList()
            publishHistory()
            _account.value = null
            _showLoginDialog.value = false
        }
        launchSafely("退出登录失败") { accountClient.setAccount(null) }
    }

    suspend fun syncCloudHistory() {
        try {
            _errorMessage.value = null
            val captured: HongguoAccount
            val generation: Long
            synchronized(stateLock) {
                captured = _account.value ?: return
                generation = accountGeneration
            }
            val items = accountClient.hongguoCloudHistory(captured)
            synchronized(stateLock) {
                if (generation != accountGeneration || _account.value != captured) return
                cloudHistory = items.map { item -> item.toWatchRecord() }
                publishHistory()
            }
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            _errorMessage.value = error.message ?: "云端历史同步失败"
        }
    }

    private fun HongguoCloudHistoryItem.toWatchRecord() =
        WatchRecord(
            series =
                SeriesItem(
                    id = "hongguo:$bookId",
                    bookId = bookId,
                    title = title,
                    cover = cover,
                    source = "hongguo",
                    heat = "",
                    playCount = "",
                    score = "",
                    episodeCount = episodeCount,
                    intro = "",
                ),
            episode = episodeIndex,
            episodeTitle = "第${episodeIndex}集",
            position = positionMs / 1000.0,
            duration = durationMs / 1000.0,
            updatedAt = updatedAtMs,
        )

    private fun publishHistory() {
        _watchHistory.value =
            (localHistory + cloudHistory)
                .groupBy { it.episodeKey }
                .values
                .map { records -> records.maxBy { it.updatedAt } }
                .sortedByDescending { it.updatedAt }
    }

    private fun launchSafely(
        fallbackMessage: String,
        block: suspend () -> Unit,
    ) {
        scope.launch {
            try {
                _errorMessage.value = null
                block()
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                _errorMessage.value = error.message ?: fallbackMessage
            }
        }
    }
}
