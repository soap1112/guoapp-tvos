package app.duanju.tv.ui.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.duanju.tv.core.AppStore
import app.duanju.tv.core.UserSettings
import app.duanju.tv.core.logic.PlaybackRules
import app.duanju.tv.ui.theme.TvColors
import app.duanju.tv.ui.theme.TvTextSize
import kotlinx.coroutines.launch

@Composable
fun SettingsScreen(
    store: AppStore,
    settings: UserSettings,
    onOpenLogin: () -> Unit,
) {
    val account by store.account.collectAsState()
    val speed by settings.playbackSpeed.collectAsState()
    val danmaku by settings.danmakuEnabled.collectAsState()
    val lines by settings.danmakuLines.collectAsState()
    val speech by settings.speechEnabled.collectAsState()
    val voice by settings.speechVoice.collectAsState()
    val scope = rememberCoroutineScope()
    var syncing by remember { mutableStateOf(false) }
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 48.dp, vertical = 28.dp),
        verticalArrangement = Arrangement.spacedBy(28.dp),
    ) {
        Text("设置", style = MaterialTheme.typography.headlineLarge, fontWeight = FontWeight.Bold)
        AccountSettings(account?.nickname, syncing, onOpenLogin, {
            if (!syncing) {
                scope.launch {
                    syncing = true
                    store.syncCloudHistory()
                    syncing = false
                }
            }
        }, store::logout)
        PlaybackSettings(speed, settings::setPlaybackSpeed)
        DanmakuSettings(danmaku, settings::setDanmakuEnabled, lines, settings::setDanmakuLines)
        SpeechSettings(speech, settings::setSpeechEnabled, voice, settings::setSpeechVoice)
    }
}

@Composable
private fun AccountSettings(
    nickname: String?,
    syncing: Boolean,
    onOpenLogin: () -> Unit,
    onSync: () -> Unit,
    onLogout: () -> Unit,
) {
    SettingsSection("红果账号") {
        if (nickname == null) {
            Button(onClick = onOpenLogin) { Text("扫码登录") }
        } else {
            Text(nickname.ifBlank { "红果用户" }, color = TvColors.textPrimary, fontSize = TvTextSize.body)
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Button(onClick = onSync) { Text(if (syncing) "正在同步…" else "立即同步") }
                Button(onClick = onOpenLogin) { Text("切换账号") }
                Button(onClick = onLogout) { Text("退出登录") }
            }
        }
    }
}

@Composable
private fun PlaybackSettings(
    speed: Float,
    onSpeedChange: (Float) -> Unit,
) {
    SettingsSection("播放倍速") {
        SettingChoices(PlaybackRules.speedOptions.map { "${formatSpeed(it)}x" }, PlaybackRules.speedOptions.indexOf(speed)) { index ->
            onSpeedChange(PlaybackRules.speedOptions[index])
        }
    }
}

@Composable
private fun DanmakuSettings(
    enabled: Boolean,
    onEnabledChange: (Boolean) -> Unit,
    lines: Int,
    onLinesChange: (Int) -> Unit,
) {
    SettingsSection("弹幕") {
        SettingToggle("弹幕开关", enabled, onEnabledChange)
        SettingChoices(PlaybackRules.danmakuLaneOptions.map { "${it}行" }, PlaybackRules.danmakuLaneOptions.indexOf(lines)) { index ->
            onLinesChange(PlaybackRules.danmakuLaneOptions[index])
        }
    }
}

@Composable
private fun SpeechSettings(
    enabled: Boolean,
    onEnabledChange: (Boolean) -> Unit,
    voice: String,
    onVoiceChange: (String) -> Unit,
) {
    val voices = UserSettings.VOICES
    SettingsSection("语音朗读") {
        SettingToggle("朗读短剧标题", enabled, onEnabledChange)
        SettingChoices(voices.map(::voiceLabel), voices.indexOf(voice)) { index -> onVoiceChange(voices[index]) }
    }
}

@Composable
private fun SettingsSection(
    title: String,
    content: @Composable () -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Text(title, color = TvColors.textPrimary, fontSize = TvTextSize.headline, fontWeight = FontWeight.SemiBold)
        content()
    }
}

@Composable
private fun SettingChoices(
    labels: List<String>,
    selected: Int,
    onSelect: (Int) -> Unit,
) {
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        labels.forEachIndexed { index, label ->
            Button(onClick = { onSelect(index) }) {
                Text(if (index == selected) "✓ $label" else label)
            }
        }
    }
}

@Composable
private fun SettingToggle(
    label: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(label, color = TvColors.textSecondary, fontSize = TvTextSize.body)
        Spacer(Modifier.weight(1f))
        Switch(checked = checked, onCheckedChange = onCheckedChange)
    }
}

private fun formatSpeed(value: Float): String = if (value == 1.1f) "1.10" else "%.2f".format(value).trimEnd('0').trimEnd('.')

private fun voiceLabel(voice: String): String =
    when (voice) {
        "xiaoxiao" -> "晓晓"
        "yunxi" -> "云希"
        "hiugaai" -> "晓曼"
        "hsiaochen" -> "晓臻"
        else -> "Jenny"
    }
