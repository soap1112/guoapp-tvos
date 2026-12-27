package app.duanju.tv

import android.app.Application
import app.duanju.tv.core.AppStore
import app.duanju.tv.core.UserSettings
import app.duanju.tv.media.DiskCacheCleaner
import app.duanju.tv.media.EdgeTtsSpeaker
import coil.ImageLoader
import coil.ImageLoaderFactory
import coil.memory.MemoryCache

class GuoAppTvApplication :
    Application(),
    ImageLoaderFactory {
    lateinit var store: AppStore
        private set
    lateinit var userSettings: UserSettings
        private set
    lateinit var ttsSpeaker: EdgeTtsSpeaker
        private set

    override fun onCreate() {
        super.onCreate()
        store = AppStore(this)
        userSettings = UserSettings(this)
        ttsSpeaker = EdgeTtsSpeaker(this)
        DiskCacheCleaner.cleanInBackground(this)
    }

    override fun newImageLoader(): ImageLoader =
        ImageLoader
            .Builder(this)
            .memoryCache {
                MemoryCache
                    .Builder(this)
                    .maxSizeBytes(48 * 1024 * 1024)
                    .build()
            }.crossfade(true)
            .build()
}
