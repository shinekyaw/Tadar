package org.outline.craft.tadar.data

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey

/**
 * Encrypted storage for raw Outline access keys (ss://, ssconf://, YAML/JSON).
 * Keys are encrypted at rest via Android Keystore (AES-256-GCM / SIV).
 */
class KeystoreStorage(context: Context) {
    private val prefs: SharedPreferences = run {
        val masterKey = MasterKey.Builder(context.applicationContext)
            .setKeyScheme(MasterKey.KeyScheme.AES256_GCM)
            .build()
        EncryptedSharedPreferences.create(
            context.applicationContext,
            PREFS_NAME,
            masterKey,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM
        )
    }

    fun saveAccessKey(serverId: String, rawKey: String) {
        prefs.edit().putString(keyFor(serverId), rawKey).apply()
    }

    fun loadAccessKey(serverId: String): String? =
        prefs.getString(keyFor(serverId), null)

    fun deleteAccessKey(serverId: String) {
        prefs.edit().remove(keyFor(serverId)).apply()
    }

    private fun keyFor(serverId: String) = "access_key_$serverId"

    companion object {
        private const val PREFS_NAME = "tadar_secure_keys"
    }
}
