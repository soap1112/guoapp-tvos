package app.duanju.tv.player

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import kotlinx.coroutines.delay

@Composable
fun DanmakuOverlay(
    items: List<DanmakuLaneItem>,
    danmakuMaxLines: Int,
    enabled: Boolean,
    modifier: Modifier = Modifier,
) {
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(enabled) {
        while (enabled) {
            now = System.currentTimeMillis()
            delay(32)
        }
    }
    if (!enabled) return
    Box(modifier.fillMaxSize()) {
        Canvas(Modifier.fillMaxSize()) {
            val lanes = danmakuMaxLines.coerceIn(1, 6)
            val laneHeight = size.height / (lanes + 1)
            val paint =
                android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                    textSize = 30f * density
                    typeface = android.graphics.Typeface.create("sans-serif-medium", android.graphics.Typeface.BOLD)
                }
            drawIntoCanvas { canvas ->
                val native = canvas.nativeCanvas
                val laneRight = FloatArray(lanes) { Float.NEGATIVE_INFINITY }
                items.sortedBy(DanmakuLaneItem::createdAtMs).forEach { item ->
                    if (item.lane !in 0 until lanes) return@forEach
                    val elapsed = (now - item.createdAtMs) / 1000f
                    val width = paint.measureText(item.text)
                    val x = size.width - elapsed * (size.width + width) / 8.5f
                    if (x + width <= 0f || elapsed < 0f || elapsed >= 8.5f) return@forEach
                    if (x < laneRight[item.lane] + 24f * density) return@forEach
                    laneRight[item.lane] = x + width
                    val y = laneHeight * (item.lane + 1)
                    paint.style = android.graphics.Paint.Style.STROKE
                    paint.strokeWidth = 5f * density
                    paint.color = android.graphics.Color.argb(190, 0, 0, 0)
                    native.drawText(item.text, x, y, paint)
                    paint.style = android.graphics.Paint.Style.FILL
                    paint.color = android.graphics.Color.WHITE
                    native.drawText(item.text, x, y, paint)
                }
            }
        }
    }
}
