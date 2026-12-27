package app.duanju.tv.core

import android.content.Context
import app.duanju.tv.core.logic.PlaybackRules
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

class UserSettings(
    context: Context,
) {
    private val preferences = context.applicationContext.getSharedPreferences("user_settings", Context.MODE_PRIVATE)

    private val _playbackSpeed = MutableStateFlow(preferences.getFloat(KEY_SPEED, 1.0f))
    val playbackSpeed: StateFlow<Float> = _playbackSpeed.asStateFlow()

    private val _danmakuEnabled = MutableStateFlow(preferences.getBoolean(KEY_DANMAKU, true))
    val danmakuEnabled: StateFlow<Boolean> = _danmakuEnabled.asStateFlow()

    private val _danmakuLines = MutableStateFlow(preferences.getInt(KEY_LINES, 6))
    val danmakuLines: StateFlow<Int> = _danmakuLines.asStateFlow()

    private val _speechEnabled = MutableStateFlow(preferences.getBoolean(KEY_SPEECH, true))
    val speechEnabled: StateFlow<Boolean> = _speechEnabled.asStateFlow()

    private val _speechVoice = MutableStateFlow(preferences.getString(KEY_VOICE, VOICES.first()) ?: VOICES.first())
    val speechVoice: StateFlow<String> = _speechVoice.asStateFlow()

    fun setPlaybackSpeed(value: Float) {
        require(value in PlaybackRules.speedOptions)
        preferences.edit().putFloat(KEY_SPEED, value).apply()
        _playbackSpeed.value = value
    }

    fun setDanmakuEnabled(value: Boolean) {
        preferences.edit().putBoolean(KEY_DANMAKU, value).apply()
        _danmakuEnabled.value = value
    }

    fun setDanmakuLines(value: Int) {
        require(value in PlaybackRules.danmakuLaneOptions)
        preferences.edit().putInt(KEY_LINES, value).apply()
        _danmakuLines.value = value
    }

    fun setSpeechEnabled(value: Boolean) {
        preferences.edit().putBoolean(KEY_SPEECH, value).apply()
        _speechEnabled.value = value
    }

    fun setSpeechVoice(value: String) {
        require(value in VOICES)
        preferences.edit().putString(KEY_VOICE, value).apply()
        _speechVoice.value = value
    }

    companion object {
        val VOICES = listOf("xiaoxiao", "yunxi", "hiugaai", "hsiaochen", "jenny")
        private const val KEY_SPEED = "playback_speed"
        private const val KEY_DANMAKU = "danmaku_enabled"
        private const val KEY_LINES = "danmaku_lines"
        private const val KEY_SPEECH = "speech_enabled"
        private const val KEY_VOICE = "speech_voice"
    }
}
