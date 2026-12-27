package app.duanju.tv.player

import android.content.Context
import android.view.Surface
import `is`.xyz.mpv.MPV
import `is`.xyz.mpv.MPVNode
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

data class PlaybackSource(
    val url: String,
    val headers: Map<String, String> = emptyMap(),
    val decryptionKey: String? = null,
    val startSeconds: Double = 0.0,
    val speed: Float = 1.0f,
)

data class PlayerState(
    val positionSec: Double = 0.0,
    val durationSec: Double = 0.0,
    val isPaused: Boolean = false,
    val isBuffering: Boolean = true,
    val lastError: String? = null,
    val endedEventId: Long = 0,
)

class MpvPlayerController(
    context: Context,
) {
    private val appContext = context.applicationContext
    private val lock = Any()
    private val mutableState = MutableStateFlow(PlayerState())
    val state: StateFlow<PlayerState> = mutableState.asStateFlow()
    private var mpv: MPV? = null
    private var surface: Surface? = null
    private var lastLogMessage: String? = null

    private val observer =
        object : MPV.EventObserver {
            override fun event(
                eventId: Int,
                data: MPVNode,
            ) = when (eventId) {
                EVENT_PLAYBACK_RESTART -> {
                    updateState { it.copy(isBuffering = false) }
                }

                EVENT_END_FILE -> {
                    when (data["reason"]?.asInt()?.toInt()) {
                        END_REASON_EOF -> {
                            updateState { it.copy(endedEventId = it.endedEventId + 1, isBuffering = false) }
                        }

                        END_REASON_ERROR -> {
                            updateState {
                                it.copy(
                                    lastError = lastLogMessage ?: "libmpv playback error",
                                    isBuffering = false,
                                )
                            }
                        }

                        else -> {
                            Unit
                        }
                    }
                }

                else -> {
                    Unit
                }
            }

            override fun eventProperty(property: String) = Unit

            override fun eventProperty(
                property: String,
                value: String,
            ) = Unit

            override fun eventProperty(
                property: String,
                value: MPVNode,
            ) = Unit

            override fun eventProperty(
                property: String,
                value: Double,
            ) {
                when (property) {
                    "time-pos" -> updateState { it.copy(positionSec = value) }
                    "duration" -> updateState { it.copy(durationSec = value, isBuffering = value <= 0.0) }
                }
            }

            override fun eventProperty(
                property: String,
                value: Boolean,
            ) {
                if (property == "pause") updateState { it.copy(isPaused = value) }
            }

            override fun eventProperty(
                property: String,
                value: Long,
            ) {
                if (property == "cache-buffering-state") updateState { it.copy(isBuffering = value < 100) }
            }
        }

    private val logObserver =
        object : MPV.LogObserver {
            override fun logMessage(
                prefix: String,
                level: Int,
                text: String,
            ) {
                if (level <= LOG_LEVEL_ERROR) lastLogMessage = text.trim()
            }
        }

    fun attachSurface(surface: Surface) =
        synchronized(lock) {
            this.surface = surface
            player().attachSurface(surface)
        }

    fun detachSurface() =
        synchronized(lock) {
            surface = null
            mpv?.detachSurface()
        }

    fun play(source: PlaybackSource) =
        synchronized(lock) {
            val player = player()
            lastLogMessage = null
            updateState { PlayerState(isBuffering = true) }
            player.setPropertyDouble("speed", source.speed.toDouble())
            player.setOptionString("start", source.startSeconds.toString())
            player.setOptionString("http-header-fields", source.headers.entries.joinToString(",") { "${it.key}: ${it.value}" })
            val lavfOptions = "allowed_extensions=ALL,protocol_whitelist=file,http,https,tcp,tls,crypto,data"
            val decryptionKey = source.decryptionKey?.takeIf(String::isNotBlank)
            player.setOptionString("demuxer-lavf-o", decryptionKey?.let { "$lavfOptions,decryption_key=$it" } ?: lavfOptions)
            player.command("loadfile", source.url, "replace")
        }

    fun togglePause() =
        synchronized(lock) {
            val paused = mutableState.value.isPaused
            setPaused(!paused)
        }

    fun setPaused(paused: Boolean) =
        synchronized(lock) {
            mpv?.setPropertyBoolean("pause", paused)
            updateState { it.copy(isPaused = paused) }
        }

    fun seekBy(deltaSeconds: Double) =
        synchronized(lock) {
            mpv?.command("seek", deltaSeconds.toString(), "relative")
        }

    fun seekTo(positionSeconds: Double) =
        synchronized(lock) {
            mpv?.command("seek", positionSeconds.toString(), "absolute")
        }

    fun setSpeed(speed: Float) =
        synchronized(lock) {
            mpv?.setPropertyDouble("speed", speed.toDouble())
        }

    fun stop() =
        synchronized(lock) {
            mpv?.command("stop")
            updateState { PlayerState(endedEventId = it.endedEventId) }
        }

    fun release() =
        synchronized(lock) {
            mpv?.let {
                it.removeObserver(observer)
                it.removeLogObserver(logObserver)
                it.destroy()
            }
            mpv = null
            surface = null
            updateState { PlayerState(endedEventId = it.endedEventId) }
        }

    private fun player(): MPV {
        mpv?.let { return it }
        val created = MPV()
        created.create(appContext)
        configure(created)
        created.addObserver(observer)
        created.addLogObserver(logObserver)
        created.init()
        listOf("time-pos", "duration").forEach { created.observeProperty(it, FORMAT_DOUBLE) }
        created.observeProperty("pause", FORMAT_FLAG)
        created.observeProperty("cache-buffering-state", FORMAT_INT64)
        surface?.let(created::attachSurface)
        mpv = created
        return created
    }

    private fun configure(player: MPV) {
        player.setOptionString("vo", "gpu")
        player.setOptionString("gpu-context", "android")
        player.setOptionString("hwdec", "mediacodec-copy")
        player.setOptionString("demuxer-max-bytes", "24MiB")
        player.setOptionString("demuxer-max-back-bytes", "8MiB")
        player.setOptionString("network-timeout", "20")
    }

    private inline fun updateState(transform: (PlayerState) -> PlayerState) {
        mutableState.value = transform(mutableState.value)
    }

    private companion object {
        const val FORMAT_FLAG = 3
        const val FORMAT_INT64 = 4
        const val FORMAT_DOUBLE = 5
        const val EVENT_END_FILE = 7
        const val EVENT_PLAYBACK_RESTART = 21
        const val END_REASON_EOF = 0
        const val END_REASON_ERROR = 4
        const val LOG_LEVEL_ERROR = 1
    }
}
