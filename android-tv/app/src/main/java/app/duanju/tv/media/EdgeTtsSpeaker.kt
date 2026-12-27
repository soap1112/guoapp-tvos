package app.duanju.tv.media

import android.content.Context
import android.media.MediaPlayer
import android.speech.tts.TextToSpeech
import android.util.Base64
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.DataInputStream
import java.net.InetSocketAddress
import java.security.MessageDigest
import java.util.Locale
import java.util.UUID
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory

class EdgeTtsSpeaker(
    context: Context,
) {
    private val appContext = context.applicationContext
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val lock = Any()
    private var request: Job? = null
    private var player: MediaPlayer? = null
    private var synthesizer: TextToSpeech? = null

    @Volatile private var activeSocket: SSLSocket? = null

    @Volatile private var generation = 0L

    fun speak(
        title: String,
        voiceKey: String,
        enabled: Boolean,
    ) {
        stop()
        if (!enabled || title.isBlank()) return
        request =
            scope.launch {
                delay(DEBOUNCE_MS)
                val voice = voices[voiceKey] ?: voices.getValue("xiaoxiao")
                val audio = withContext(Dispatchers.IO) { synthesize(title, voice) }
                if (audio != null) play(audio) else speakFallback(title, voice)
            }
    }

    fun stop() {
        generation++
        request?.cancel()
        request = null
        activeSocket?.close()
        synchronized(lock) {
            player?.stop()
            player?.release()
            player = null
            synthesizer?.stop()
        }
    }

    private suspend fun synthesize(
        text: String,
        voice: Voice,
    ): ByteArray? =
        withContext(Dispatchers.IO) {
            val file = FileCache.file(appContext, text, voice.edgeName)
            try {
                if (file.isFile) {
                    file.setLastModified(System.currentTimeMillis())
                    return@withContext file.readBytes()
                }
                val audio = requestEdge(text, voice)
                file.parentFile?.mkdirs()
                file.writeBytes(audio)
                FileCache.prune(file.parentFile!!)
                audio
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                null
            }
        }

    private fun play(audio: ByteArray) {
        synchronized(lock) {
            val file = java.io.File(appContext.cacheDir, "edge-tts-playing.mp3")
            file.writeBytes(audio)
            player =
                MediaPlayer().apply {
                    setDataSource(file.absolutePath)
                    setOnCompletionListener {
                        synchronized(lock) {
                            it.release()
                            if (player === it) player = null
                        }
                    }
                    setOnErrorListener { media, _, _ ->
                        synchronized(lock) {
                            media.release()
                            if (player === media) player = null
                        }
                        true
                    }
                    prepare()
                    start()
                }
        }
    }

    private fun speakFallback(
        text: String,
        voice: Voice,
    ) {
        val token = generation
        synchronized(lock) {
            if (synthesizer == null) {
                synthesizer =
                    TextToSpeech(appContext) { status ->
                        if (status == TextToSpeech.SUCCESS) {
                            val tts = synchronized(lock) { if (generation == token) synthesizer else null } ?: return@TextToSpeech
                            tts.language = Locale.forLanguageTag(voice.locale)
                            tts.speak(text, TextToSpeech.QUEUE_FLUSH, null, "title-${UUID.randomUUID()}")
                        }
                    }
            } else {
                synthesizer?.language = Locale.forLanguageTag(voice.locale)
                synthesizer?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "title-${UUID.randomUUID()}")
            }
        }
    }

    private fun requestEdge(
        text: String,
        voice: Voice,
    ): ByteArray {
        val socket =
            (SSLSocketFactory.getDefault().createSocket() as SSLSocket).apply {
                soTimeout = 12_000
                connect(InetSocketAddress("speech.platform.bing.com", 443), 8_000)
            }
        activeSocket = socket
        try {
            socket.use {
                val input = BufferedInputStream(it.inputStream)
                val output = BufferedOutputStream(it.outputStream)
                val id = UUID.randomUUID().toString().replace("-", "")
                val token = "6A5AA1D4EAFF4E9FB37E23D68491D6F4" // gitleaks:allow (public Microsoft Edge ReadAloud client token)
                val gec = makeGec(token)
                val key = Base64.encodeToString(ByteArray(16).also { java.security.SecureRandom().nextBytes(it) }, Base64.NO_WRAP)
                val path = "/consumer/speech/synthesize/readaloud/edge/v1?TrustedClientToken=$token&Sec-MS-GEC=$gec&Sec-MS-GEC-Version=1-130.0.2849.68&ConnectionId=$id"
                val handshake = "GET $path HTTP/1.1\r\nHost: speech.platform.bing.com\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: $key\r\nSec-WebSocket-Version: 13\r\nOrigin: chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold\r\nUser-Agent: Mozilla/5.0 Chrome/130.0.0.0 Edg/130.0.0.0\r\n\r\n"
                output.write(handshake.toByteArray())
                output.flush()
                val response = readHttpHeaders(input)
                check(response.startsWith("HTTP/1.1 101")) { "Edge TTS websocket rejected" }
                sendText(
                    output,
                    "Content-Type:application/json; charset=utf-8\r\nPath:speech.config\r\n\r\n{\"context\":{\"synthesis\":{\"audio\":{\"metadataoptions\":{\"sentenceBoundaryEnabled\":\"false\",\"wordBoundaryEnabled\":\"false\"},\"outputFormat\":\"audio-24khz-96kbitrate-mono-mp3\"}}}}",
                )
                val escaped = text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
                val ssml = "X-RequestId:${UUID.randomUUID().toString().replace(
                    "-",
                    "",
                )}\r\nContent-Type:application/ssml+xml\r\nPath:ssml\r\n\r\n<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='${voice.locale}'><voice name='${voice.edgeName}'><prosody rate='+0%' volume='+0%'>$escaped</prosody></voice></speak>"
                sendText(output, ssml)
                return receiveAudio(input)
            }
        } finally {
            if (activeSocket === socket) activeSocket = null
        }
    }

    private fun receiveAudio(input: BufferedInputStream): ByteArray {
        val audio = java.io.ByteArrayOutputStream()
        val data = DataInputStream(input)
        while (true) {
            val first = data.readUnsignedByte()
            val opcode = first and 0x0f
            val second = data.readUnsignedByte()
            var length = (second and 0x7f).toLong()
            if (length == 126L) length = data.readUnsignedShort().toLong()
            if (length == 127L) length = data.readLong()
            val mask = if (second and 0x80 != 0) ByteArray(4).also(data::readFully) else null
            check(length in 0..(MAX_AUDIO_BYTES + 16 * 1024).toLong()) { "Invalid Edge TTS frame" }
            val frame = ByteArray(length.toInt())
            data.readFully(frame)
            if (mask != null) frame.indices.forEach { index -> frame[index] = (frame[index].toInt() xor mask[index % 4].toInt()).toByte() }
            if (opcode == 8) error("Edge TTS websocket closed")
            if (opcode == 2 && frame.size > 2) {
                val headerLength = ((frame[0].toInt() and 255) shl 8) or (frame[1].toInt() and 255)
                val offset = headerLength + 2
                if (offset < frame.size && String(frame, 2, headerLength).contains("Path:audio")) {
                    check(audio.size() + frame.size - offset <= MAX_AUDIO_BYTES) { "Edge TTS response too large" }
                    audio.write(frame, offset, frame.size - offset)
                }
            }
            if (opcode == 1 && String(frame).contains("Path:turn.end")) return audio.toByteArray().also { check(it.isNotEmpty()) }
        }
    }

    private fun sendText(
        output: BufferedOutputStream,
        text: String,
    ) {
        val payload = text.toByteArray()
        output.write(0x81)
        if (payload.size < 126) {
            output.write(0x80 or payload.size)
        } else {
            output.write(0x80 or 126)
            output.write(payload.size shr 8)
            output.write(payload.size)
        }
        val mask = ByteArray(4).also { java.security.SecureRandom().nextBytes(it) }
        output.write(mask)
        payload.forEachIndexed { index, byte -> output.write(byte.toInt() xor mask[index % 4].toInt()) }
        output.flush()
    }

    private fun readHttpHeaders(input: BufferedInputStream): String {
        val bytes = java.io.ByteArrayOutputStream()
        var marker = 0
        while (marker != 4) {
            val byte = input.read()
            check(byte >= 0 && bytes.size() < 16 * 1024) { "Invalid Edge TTS handshake" }
            bytes.write(byte)
            marker =
                when {
                    marker == 0 && byte == 13 -> 1

                    marker == 1 && byte == 10 -> 2

                    marker == 2 && byte == 13 -> 3

                    marker == 3 &&
                        byte == 10 -> 4

                    byte == 13 -> 1

                    else -> 0
                }
        }
        return bytes.toString("UTF-8")
    }

    private fun makeGec(token: String): String {
        val ticks = ((System.currentTimeMillis() / 1000 + 11_644_473_600L) / 300 * 300) * 10_000_000L
        return MessageDigest.getInstance("SHA-256").digest("$ticks$token".toByteArray()).joinToString("") { "%02X".format(it) }
    }

    private data class Voice(
        val edgeName: String,
        val locale: String,
    )

    private object FileCache {
        fun file(
            context: Context,
            text: String,
            voice: String,
        ): java.io.File {
            val key = MessageDigest.getInstance("SHA-256").digest("v2|$voice|$text".toByteArray()).joinToString("") { "%02x".format(it) }
            return java.io.File(java.io.File(context.cacheDir, "TitleTTS"), "$key.mp3")
        }

        fun prune(dir: java.io.File) {
            val files = dir.listFiles()?.filter { it.isFile } ?: return
            var bytes = files.sumOf { it.length() }
            var count = files.size
            if (bytes <= MAX_CACHE_BYTES && count <= MAX_CACHE_FILES) return
            files.sortedBy { it.lastModified() }.forEach { file ->
                if (bytes <= MAX_CACHE_BYTES * 4 / 5 && count <= MAX_CACHE_FILES * 4 / 5) return
                val size = file.length()
                if (file.delete()) {
                    bytes -= size
                    count--
                }
            }
        }
    }

    private companion object {
        const val DEBOUNCE_MS = 350L
        const val MAX_CACHE_BYTES = 10L * 1024 * 1024
        const val MAX_AUDIO_BYTES = 10 * 1024 * 1024
        const val MAX_CACHE_FILES = 300
        val voices =
            mapOf(
                "xiaoxiao" to Voice("zh-CN-XiaoxiaoNeural", "zh-CN"),
                "yunxi" to Voice("zh-CN-YunxiNeural", "zh-CN"),
                "hiugaai" to Voice("zh-HK-HiuMaanNeural", "zh-HK"),
                "hiumaan" to Voice("zh-HK-HiuMaanNeural", "zh-HK"),
                "hsiaochen" to Voice("zh-TW-HsiaoChenNeural", "zh-TW"),
                "jenny" to Voice("en-US-JennyNeural", "en-US"),
            )
    }
}
