package app.duanju.tv.core

import com.sun.jna.Library
import com.sun.jna.Native
import com.sun.jna.Pointer

interface NativeLib : Library {
    fun DuanjuRequest(input: String): Pointer?

    fun DuanjuFree(ptr: Pointer?)

    fun DuanjuReviveStream(): Pointer?
}

object DuanjuBridge {
    private val native = Native.load("duanju_core", NativeLib::class.java)

    fun request(json: String): String = readAndFree(native.DuanjuRequest(json), nullIsEmpty = false)

    fun reviveStream(): String = readAndFree(native.DuanjuReviveStream(), nullIsEmpty = true)

    private fun readAndFree(
        ptr: Pointer?,
        nullIsEmpty: Boolean,
    ): String {
        if (ptr == null) {
            if (nullIsEmpty) return ""
            throw CoreError.Transport("本地核心没有返回结果")
        }
        return try {
            ptr.getString(0, "UTF-8")
        } finally {
            native.DuanjuFree(ptr)
        }
    }
}
