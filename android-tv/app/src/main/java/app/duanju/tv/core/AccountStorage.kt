package app.duanju.tv.core

import android.content.Context
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import org.json.JSONObject

/** Encrypted persistence for the current Hongguo credentials. */
class AccountStorage(
    context: Context,
) {
    private val preferences =
        EncryptedSharedPreferences.create(
            context,
            "hongguo_account",
            MasterKey.Builder(context).setKeyScheme(MasterKey.KeyScheme.AES256_GCM).build(),
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM,
        )

    @Synchronized
    fun loadAccount(): HongguoAccount? {
        val json = preferences.getString(ACCOUNT_KEY, null) ?: return null
        return try {
            val value = JSONObject(json)
            HongguoAccount(
                userId = value.optString("userId"),
                nickname = value.optString("nickname"),
                avatarUrl = value.optString("avatarUrl"),
                cookie = value.optString("cookie"),
                ttToken = value.optString("ttToken"),
                deviceId = value.optString("deviceId"),
                installId = value.optString("installId"),
                deviceCookie = value.optString("deviceCookie"),
            )
        } catch (error: Exception) {
            throw IllegalStateException("读取红果账号凭证失败", error)
        }
    }

    @Synchronized
    fun saveAccount(account: HongguoAccount) {
        val json =
            JSONObject()
                .put("userId", account.userId)
                .put("nickname", account.nickname)
                .put("avatarUrl", account.avatarUrl)
                .put("cookie", account.cookie)
                .put("ttToken", account.ttToken)
                .put("deviceId", account.deviceId)
                .put("installId", account.installId)
                .put("deviceCookie", account.deviceCookie)
                .toString()
        check(preferences.edit().putString(ACCOUNT_KEY, json).commit()) { "保存红果账号凭证失败" }
    }

    @Synchronized
    fun clearAccount() {
        check(preferences.edit().remove(ACCOUNT_KEY).commit()) { "清除红果账号凭证失败" }
    }

    private companion object {
        const val ACCOUNT_KEY = "current"
    }
}
