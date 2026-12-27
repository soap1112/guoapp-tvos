package app.duanju.tv.ui.login

import android.graphics.BitmapFactory
import android.util.Base64
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import app.duanju.tv.core.AppStore
import app.duanju.tv.core.HongguoQrPollResult
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay

private data class LoginDialogState(
    val status: String = "正在获取二维码…",
    val bitmap: ImageBitmap? = null,
    val expired: Boolean = false,
)

@Composable
fun HongguoLoginDialog(
    store: AppStore,
    onDismiss: () -> Unit,
) {
    var refresh by remember { mutableIntStateOf(0) }
    var state by remember { mutableStateOf(LoginDialogState()) }
    val dismiss = {
        store.dismissLoginForSession()
        onDismiss()
    }
    BackHandler(onBack = dismiss)
    LoginSessionEffect(store, refresh, { state = it }, onDismiss)
    LoginDialogSurface(state, dismiss) { refresh += 1 }
}

@Composable
private fun LoginSessionEffect(
    store: AppStore,
    refresh: Int,
    onState: (LoginDialogState) -> Unit,
    onConfirmed: () -> Unit,
) {
    LaunchedEffect(refresh) {
        onState(LoginDialogState())
        try {
            val session = store.loginClient().hongguoQrStart()
            val raw = session.qrcodeBase64.substringAfter(',', session.qrcodeBase64)
            val bytes = Base64.decode(raw, Base64.DEFAULT)
            val image =
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.asImageBitmap()
                    ?: error("二维码数据无效，请刷新重试")
            onState(LoginDialogState("请用红果短剧/抖音扫码", image))
            pollLoginSession(store, session.token, session.expireSeconds, image, onState, onConfirmed)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            onState(LoginDialogState(error.message ?: "登录失败，请重试", expired = true))
        }
    }
}

private suspend fun pollLoginSession(
    store: AppStore,
    token: String,
    expireSeconds: Int,
    bitmap: ImageBitmap,
    onState: (LoginDialogState) -> Unit,
    onConfirmed: () -> Unit,
) {
    val deadline = System.currentTimeMillis() + expireSeconds.coerceAtLeast(1) * 1_000L
    while (System.currentTimeMillis() < deadline) {
        delay(2_000)
        val result = store.loginClient().hongguoQrPoll(token)
        when (result.status) {
            HongguoQrPollResult.Status.PENDING -> {
                onState(LoginDialogState("请用红果短剧/抖音扫码", bitmap))
            }

            HongguoQrPollResult.Status.SCANNED -> {
                onState(LoginDialogState("已扫码，请在手机确认", bitmap))
            }

            HongguoQrPollResult.Status.EXPIRED, HongguoQrPollResult.Status.CANCELLED -> {
                onState(LoginDialogState("已过期，按确认刷新二维码", expired = true))
                return
            }

            HongguoQrPollResult.Status.CONFIRMED -> {
                val account = result.account ?: error("未获取到账号信息，请刷新重试")
                store.onLoginSuccess(account)
                onConfirmed()
                return
            }
        }
    }
    onState(LoginDialogState("已过期，按确认刷新二维码", expired = true))
}

@Composable
private fun LoginDialogSurface(
    state: LoginDialogState,
    onDismiss: () -> Unit,
    onRefresh: () -> Unit,
) {
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Box(Modifier.fillMaxSize().background(Color(0xB3000000)), contentAlignment = Alignment.Center) {
            Surface(
                modifier = Modifier.fillMaxWidth(0.72f),
                shape = RoundedCornerShape(28.dp),
                color = Color(0xF5141418),
            ) {
                Column(
                    modifier = Modifier.padding(horizontal = 48.dp, vertical = 38.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text("扫码登录红果", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)
                    Spacer(Modifier.height(16.dp))
                    Text(
                        "登录后自动同步手机端观看记录与进度",
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        style = MaterialTheme.typography.bodyLarge,
                    )
                    Spacer(Modifier.height(28.dp))
                    LoginQrContent(state.bitmap, state.expired)
                    Spacer(Modifier.height(22.dp))
                    LoginStatusBar(state.status, state.expired, onRefresh, onDismiss)
                }
            }
        }
    }
}

@Composable
private fun LoginQrContent(
    bitmap: ImageBitmap?,
    expired: Boolean,
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        when {
            bitmap != null && !expired -> {
                Image(
                    bitmap = bitmap,
                    contentDescription = "红果登录二维码",
                    modifier = Modifier.size(340.dp).background(Color.White, RoundedCornerShape(18.dp)).padding(18.dp),
                )
            }

            expired -> {
                Text("二维码已失效", modifier = Modifier.padding(48.dp), style = MaterialTheme.typography.titleLarge)
            }

            else -> {
                CircularProgressIndicator(Modifier.size(72.dp))
            }
        }
    }
}

@Composable
private fun LoginStatusBar(
    status: String,
    expired: Boolean,
    onRefresh: () -> Unit,
    onDismiss: () -> Unit,
) {
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(status, style = MaterialTheme.typography.titleMedium)
        if (expired) {
            Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                Button(onClick = onRefresh) { Text("刷新二维码") }
                TextButton(onClick = onDismiss) { Text("稍后登录") }
            }
        } else {
            TextButton(onClick = onDismiss) { Text("稍后登录") }
        }
    }
}
