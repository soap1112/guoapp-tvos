package app.duanju.tv.player

import android.view.SurfaceHolder
import android.view.SurfaceView
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.input.key.KeyEvent
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import app.duanju.tv.core.AppStore
import app.duanju.tv.core.SeriesItem
import app.duanju.tv.core.UserSettings
import app.duanju.tv.core.logic.PlaybackRules
import android.view.KeyEvent as AndroidKeyEvent

@Composable
fun PlayerScreen(
    store: AppStore,
    settings: UserSettings,
    series: SeriesItem,
    initialEpisodeIndex: Int? = null,
    onExit: () -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val controller = remember(context) { MpvPlayerController(context) }
    val session = remember(store, settings, controller, scope) { PlaybackSession(store, settings, controller, scope) }
    val state by session.uiState.collectAsState()
    var episodePicker by remember { mutableStateOf(false) }
    LaunchedEffect(session, series, initialEpisodeIndex) { session.start(series, initialEpisodeIndex) }
    DisposableEffect(session) {
        onDispose { controller.release() }
    }
    BackHandler {
        session.stop()
        onExit()
    }
    PlayerLayers(
        PlayerLayersState(context, controller, series, state, episodePicker),
        PlayerLayerActions(session, { episodePicker = it }),
    )
}

private data class PlayerLayersState(
    val context: android.content.Context,
    val controller: MpvPlayerController,
    val series: SeriesItem,
    val playback: PlaybackUiState,
    val episodePicker: Boolean,
)

private data class PlayerLayerActions(
    val session: PlaybackSession,
    val setEpisodePicker: (Boolean) -> Unit,
)

@Composable
private fun PlayerLayers(
    input: PlayerLayersState,
    actions: PlayerLayerActions,
) {
    val state = input.playback
    val focusRequester = remember { FocusRequester() }
    var rootFocused by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { focusRequester.requestFocus() }
    val player =
        input.controller.state.value.copy(
            positionSec = state.positionSec,
            durationSec = state.durationSec,
            isPaused = state.isPaused,
            isBuffering = state.isBuffering || state.isLoading,
            lastError = state.errorMessage,
        )
    Box(
        Modifier
            .fillMaxSize()
            .focusRequester(focusRequester)
            .focusable()
            .onFocusChanged { rootFocused = it.isFocused }
            .onPreviewKeyEvent { handleRemoteKey(it, rootFocused, actions.session, actions.setEpisodePicker) },
    ) {
        VideoSurface(input.context, input.controller, Modifier.fillMaxSize())
        DanmakuOverlay(state.activeDanmakus, state.danmakuMaxLines, state.danmakuEnabled)
        PlayerControlsOverlay(
            PlayerControlState(
                input.series,
                state.episodes.getOrNull(state.currentEpisodeIndex),
                player,
                state.speed,
                state.danmakuEnabled,
                state.danmakuMaxLines,
                state.seekHint,
                state.episodes.size,
            ),
            controlActions(state, actions.session, actions.setEpisodePicker),
            Modifier.fillMaxSize().focusGroup(),
        )
        if (input.episodePicker) EpisodePicker(state, actions.session, actions.setEpisodePicker)
    }
}

private fun controlActions(
    state: PlaybackUiState,
    session: PlaybackSession,
    setEpisodePicker: (Boolean) -> Unit,
) = PlayerControlActions(
    onTogglePause = session::togglePause,
    onSpeed = { session.setSpeed(nextSpeed(state.speed)) },
    onToggleDanmaku = session::toggleDanmaku,
    onDanmakuLines = { session.setDanmakuMaxLines(nextLines(state.danmakuMaxLines)) },
    onEpisodes = { setEpisodePicker(true) },
    onRetry = session::retry,
)

private fun nextSpeed(current: Float): Float {
    val speeds = PlaybackRules.speedOptions
    return speeds[(speeds.indexOf(current).coerceAtLeast(0) + 1) % speeds.size]
}

private fun nextLines(current: Int): Int {
    val lines = PlaybackRules.danmakuLaneOptions
    return lines[(lines.indexOf(current).coerceAtLeast(0) + 1) % lines.size]
}

private fun handleRemoteKey(
    event: KeyEvent,
    rootFocused: Boolean,
    session: PlaybackSession,
    setEpisodePicker: (Boolean) -> Unit,
): Boolean {
    if (event.type != KeyEventType.KeyDown) return false
    val keyCode = event.key.keyCode.toInt()
    return when (keyCode) {
        AndroidKeyEvent.KEYCODE_DPAD_LEFT -> {
            session.seekBy(-10.0)
            true
        }

        AndroidKeyEvent.KEYCODE_DPAD_RIGHT -> {
            session.seekBy(10.0)
            true
        }

        AndroidKeyEvent.KEYCODE_DPAD_UP, AndroidKeyEvent.KEYCODE_DPAD_DOWN -> {
            setEpisodePicker(false)
            false
        }

        AndroidKeyEvent.KEYCODE_DPAD_CENTER, AndroidKeyEvent.KEYCODE_ENTER,
        AndroidKeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, AndroidKeyEvent.KEYCODE_MEDIA_PLAY,
        AndroidKeyEvent.KEYCODE_MEDIA_PAUSE,
        -> {
            if (rootFocused || keyCode >= AndroidKeyEvent.KEYCODE_MEDIA_PLAY) {
                session.togglePause()
                true
            } else {
                false
            }
        }

        else -> {
            false
        }
    }
}

@Composable
private fun VideoSurface(
    context: android.content.Context,
    controller: MpvPlayerController,
    modifier: Modifier,
) {
    val callback =
        remember(controller) {
            object : SurfaceHolder.Callback {
                override fun surfaceCreated(holder: SurfaceHolder) {
                    controller.attachSurface(holder.surface)
                }

                override fun surfaceChanged(
                    holder: SurfaceHolder,
                    format: Int,
                    width: Int,
                    height: Int,
                ) = Unit

                override fun surfaceDestroyed(holder: SurfaceHolder) {
                    controller.detachSurface()
                }
            }
        }
    AndroidView(
        factory = {
            SurfaceView(context).apply {
                keepScreenOn = true
                holder.addCallback(callback)
            }
        },
        modifier = modifier,
        onRelease = {
            it.holder.removeCallback(callback)
            controller.detachSurface()
        },
    )
}

@Composable
private fun EpisodePicker(
    state: PlaybackUiState,
    session: PlaybackSession,
    close: (Boolean) -> Unit,
) {
    AlertDialog(
        onDismissRequest = { close(false) },
        title = { Text("选集") },
        text = {
            LazyVerticalGrid(
                columns = GridCells.Fixed(5),
                verticalArrangement = Arrangement.spacedBy(8.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                itemsIndexed(state.episodes) { index, episode ->
                    Button(onClick = {
                        session.playEpisode(index)
                        close(false)
                    }, modifier = Modifier.padding(2.dp)) {
                        Text(episode.title)
                    }
                }
            }
        },
        confirmButton = { Button(onClick = { close(false) }) { Text("关闭") } },
    )
}
