package app.duanju.tv.core.logic

enum class CoreLane { PLAYBACK, READ }

object CoreRoute {
    val playbackActions = setOf("initialize", "resolve", "fallback", "release", "cancelPlayback")

    fun lane(action: String): CoreLane = if (action in playbackActions) CoreLane.PLAYBACK else CoreLane.READ

    fun isCancellation(message: String): Boolean = message.contains("context canceled", ignoreCase = true)
}
