package app.duanju.tv.media

import android.content.Context
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import java.io.File

object DiskCacheCleaner {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private const val TEMP_TTL_MS = 24L * 60 * 60 * 1000
    private const val COVER_TTL_MS = 7L * 24 * 60 * 60 * 1000
    private const val COVER_MAX_BYTES = 150L * 1024 * 1024

    fun cleanInBackground(context: Context) {
        val appContext = context.applicationContext
        scope.launch {
            val now = System.currentTimeMillis()
            cleanExpired(File(appContext.cacheDir, "tmp"), now)
            cleanCovers(File(appContext.cacheDir, "image_cache"), now)
        }
    }

    private fun cleanExpired(
        directory: File?,
        now: Long,
    ) {
        directory?.listFiles()?.forEach { file ->
            if (now - file.lastModified() > TEMP_TTL_MS) file.deleteRecursively()
        }
    }

    private fun cleanCovers(
        directory: File,
        now: Long,
    ) {
        val files = directory.listFiles()?.filter { it.isFile && !it.name.startsWith(".cache-write-") } ?: return
        val fresh = files.filter { now - it.lastModified() <= COVER_TTL_MS }
        files.filterNot(fresh::contains).forEach(File::delete)
        var total = fresh.sumOf { it.length() }
        if (total <= COVER_MAX_BYTES) return
        fresh.sortedBy { it.lastModified() }.forEach { file ->
            if (total <= COVER_MAX_BYTES) return
            val size = file.length()
            if (file.delete()) total -= size
        }
    }
}
