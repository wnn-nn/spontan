package com.spontan.spontan

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.core.app.NotificationManagerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "com.spontan.spontan/secure_auth_storage"
        private const val NOTIF_SETTINGS_CHANNEL = "com.spontan.spontan/notification_settings"
        private const val PREFS_NAME = "spontan_secure_auth_prefs"
        private const val KEY_CIPHERTEXT = "jwt_ciphertext_v1"
        private const val KEY_IV = "jwt_iv_v1"
        private const val KEYSTORE_PROVIDER = "AndroidKeyStore"
        private const val KEY_ALIAS = "spontan_jwt_master_key_v1"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val GCM_TAG_BITS = 128
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "applicationId" -> result.success(applicationContext.packageName)
                        "writeToken" -> {
                            val token = call.argument<String>("token")
                            if (token.isNullOrEmpty()) {
                                clearEncryptedToken()
                            } else {
                                writeEncryptedToken(token)
                            }
                            result.success(true)
                        }
                        "readToken" -> {
                            result.success(readEncryptedToken())
                        }
                        "deleteToken" -> {
                            clearEncryptedToken()
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    // Jangan pernah menyertakan token pada pesan error channel
                    clearEncryptedToken()
                    result.error("SECURE_STORAGE_ERROR", "Gagal mengakses penyimpanan sesi aman perangkat.", null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NOTIF_SETTINGS_CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "getNotificationStatus" -> {
                            val channelId = call.argument<String>("channelId") ?: "spontan_high_importance"
                            result.success(readNotificationStatus(channelId))
                        }
                        "openNotificationSettings" -> {
                            openAppNotificationSettings()
                            result.success(true)
                        }
                        "openChannelSettings" -> {
                            val channelId = call.argument<String>("channelId") ?: "spontan_high_importance"
                            openNotificationChannelSettings(channelId)
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    result.error("NOTIFICATION_SETTINGS_ERROR", "Gagal memeriksa atau membuka setelan notifikasi.", null)
                }
            }
    }

    private fun readNotificationStatus(channelId: String): Map<String, Any> {
        val appEnabled = NotificationManagerCompat.from(applicationContext).areNotificationsEnabled()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return mapOf(
                "appEnabled" to appEnabled,
                "channelExists" to true,
                "channelBlocked" to !appEnabled,
                "channelImportance" to if (appEnabled) 4 else 0,
                "canHeadsUp" to appEnabled,
            )
        }
        val manager = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channel = manager.getNotificationChannel(channelId)
        val channelExists = channel != null
        val importance = channel?.importance ?: NotificationManager.IMPORTANCE_HIGH
        val channelBlocked = channelExists && importance == NotificationManager.IMPORTANCE_NONE
        val canHeadsUp = appEnabled && (!channelExists || importance >= NotificationManager.IMPORTANCE_HIGH)
        return mapOf(
            "appEnabled" to appEnabled,
            "channelExists" to channelExists,
            "channelBlocked" to channelBlocked,
            "channelImportance" to importance,
            "canHeadsUp" to canHeadsUp,
        )
    }

    private fun openAppNotificationSettings() {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, applicationContext.packageName)
            }
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.fromParts("package", applicationContext.packageName, null)
            }
        }
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(intent)
    }

    private fun openNotificationChannelSettings(channelId: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val intent = Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, applicationContext.packageName)
                putExtra(Settings.EXTRA_CHANNEL_ID, channelId)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            try {
                startActivity(intent)
                return
            } catch (_: Exception) {
                // Fallback ke setelan notifikasi aplikasi jika OEM menolak channel intent
            }
        }
        openAppNotificationSettings()
    }

    private fun getOrCreateSecretKey(): SecretKey {
        val keyStore = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
        val existing = keyStore.getEntry(KEY_ALIAS, null) as? KeyStore.SecretKeyEntry
        if (existing != null) {
            return existing.secretKey
        }

        val keyGenerator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE_PROVIDER)
        val spec = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        keyGenerator.init(spec)
        return keyGenerator.generateKey()
    }

    private fun writeEncryptedToken(token: String) {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateSecretKey())
        val iv = cipher.iv
        val encrypted = cipher.doFinal(token.toByteArray(Charsets.UTF_8))

        val prefs = applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putString(KEY_CIPHERTEXT, Base64.encodeToString(encrypted, Base64.NO_WRAP))
            .putString(KEY_IV, Base64.encodeToString(iv, Base64.NO_WRAP))
            .apply()
    }

    private fun readEncryptedToken(): String? {
        val prefs = applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val encodedCipher = prefs.getString(KEY_CIPHERTEXT, null) ?: return null
        val encodedIv = prefs.getString(KEY_IV, null) ?: return null

        val cipherBytes = Base64.decode(encodedCipher, Base64.NO_WRAP)
        val ivBytes = Base64.decode(encodedIv, Base64.NO_WRAP)

        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, getOrCreateSecretKey(), GCMParameterSpec(GCM_TAG_BITS, ivBytes))
        val plainBytes = cipher.doFinal(cipherBytes)
        return String(plainBytes, Charsets.UTF_8)
    }

    private fun clearEncryptedToken() {
        val prefs = applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().remove(KEY_CIPHERTEXT).remove(KEY_IV).apply()
    }
}
