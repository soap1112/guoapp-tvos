package app.duanju.tv

import android.app.Application
import app.duanju.tv.core.AppStore
import coil.ImageLoader
import coil.ImageLoaderFactory
import coil.memory.MemoryCache

class GuoAppTvApplication :
    Application(),
    ImageLoaderFactory {
    lateinit var store: AppStore
        private set

    override fun onCreate() {
        super.onCreate()
        store = AppStore(this)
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
