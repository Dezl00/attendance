package com.beyondtrack.attendance

import io.flutter.embedding.android.FlutterActivity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.media.SoundPool
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.app.KeyguardManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricPrompt
import android.os.CancellationSignal
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingAuth: MethodChannel.Result? = null
    private var cancellation: CancellationSignal? = null
    private var notificationSoundPool: SoundPool? = null
    private var notificationSoundId = 0
    private var botAudio: BotAudio? = null

    private fun finishAuth(success: Boolean) {
        pendingAuth?.success(success)
        pendingAuth = null
        cancellation = null
    }

    @Suppress("DEPRECATION")
    private fun confirmCredential(title: String) {
        try {
            val intent = getSystemService(KeyguardManager::class.java).createConfirmDeviceCredentialIntent(title, null)
            if (intent == null) finishAuth(false) else startActivityForResult(intent, 7021)
        } catch (e: RuntimeException) { finishAuth(false) }
    }

    @Suppress("DEPRECATION")
    private fun authenticate(title: String, result: MethodChannel.Result) {
        val keyguard = getSystemService(KeyguardManager::class.java)
        if (pendingAuth != null || !keyguard.isDeviceSecure) {
            result.success(false)
            return
        }
        pendingAuth = result
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val prompt = BiometricPrompt.Builder(this).setTitle(title).setDeviceCredentialAllowed(true).build()
                val signal = CancellationSignal()
                cancellation = signal
                prompt.authenticate(signal, mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(auth: BiometricPrompt.AuthenticationResult) = finishAuth(true)
                    override fun onAuthenticationError(code: Int, error: CharSequence) {
                        if (code == BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED ||
                            code == BiometricPrompt.BIOMETRIC_ERROR_CANCELED) finishAuth(false)
                        else confirmCredential(title)
                    }
                })
            } else {
                confirmCredential(title)
            }
        } catch (e: RuntimeException) { confirmCredential(title) }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 7021) finishAuth(resultCode == RESULT_OK)
    }

    override fun onPause() {
        super.onPause()
        // Call / leaving the app / screen off: BotAudio stops the mic,
        // Live session, and playback and tells Dart (interrupted event).
        botAudio?.onPause()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (botAudio?.onRequestPermissionsResult(requestCode, permissions, grantResults) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onDestroy() {
        cancellation?.cancel()
        finishAuth(false)
        botAudio?.dispose()
        botAudio = null
        notificationSoundPool?.release()
        notificationSoundPool = null
        super.onDestroy()
    }
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        botAudio?.dispose()
        botAudio = BotAudio(this).also {
            it.register(flutterEngine.dartExecutor.binaryMessenger)
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "beyond/device_security")
            .setMethodCallHandler { call, result ->
                if (call.method == "available") {
                    result.success(getSystemService(KeyguardManager::class.java).isDeviceSecure)
                } else if (call.method == "authenticate") {
                    authenticate(call.argument<String>("title") ?: "Quick sign-in", result)
                } else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "beyond/open_url")
            .setMethodCallHandler { call, result ->
                if (call.method == "open") {
                    // Only https links to the known store hosts may
                    // leave the app; anything else is refused loudly.
                    val uri = try { Uri.parse(call.argument<String>("url")) } catch (e: RuntimeException) { null }
                    val allowed = setOf("play.google.com", "apps.apple.com", "itunes.apple.com")
                    if (uri == null || uri.scheme != "https" || uri.host?.lowercase() !in allowed) {
                        result.error("url_not_allowed", "URL not allowed", null)
                    } else {
                        try {
                            startActivity(Intent(Intent.ACTION_VIEW, uri))
                            result.success(true)
                        } catch (e: RuntimeException) {
                            result.error("url_open_failed", "Could not open URL", null)
                        }
                    }
                } else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "beyond/app_icon")
            .setMethodCallHandler { call, result ->
                if (call.method == "setRamadanIcon") {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    try {
                        val pm = packageManager
                        val alias = ComponentName(this, "$packageName.RamadanIconAlias")
                        val main = ComponentName(this, "$packageName.MainActivity")
                        val aliasOn = pm.getComponentEnabledSetting(alias) ==
                            PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                        if (aliasOn != enabled) {
                            // Enable the target first so the launcher
                            // never has zero entries, then disable the
                            // other. DONT_KILL_APP keeps us running.
                            pm.setComponentEnabledSetting(
                                if (enabled) alias else main,
                                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                                PackageManager.DONT_KILL_APP
                            )
                            pm.setComponentEnabledSetting(
                                if (enabled) main else alias,
                                PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                                PackageManager.DONT_KILL_APP
                            )
                        }
                        result.success(true)
                    } catch (e: RuntimeException) {
                        result.error("alternate_icon_failed", e.message, null)
                    }
                } else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "beyond/notification_sound")
            .setMethodCallHandler { call, result ->
                if (call.method == "play") {
                    if (notificationSoundId != 0) notificationSoundPool?.play(notificationSoundId, 1f, 1f, 1, 0, 1f)
                    result.success(null)
                } else result.notImplemented()
            }
    }
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val audioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                "attendance_alerts_v2",
                getString(R.string.attendance_alerts_channel_name),
                NotificationManager.IMPORTANCE_HIGH
            )
            channel.setSound(Uri.parse("android.resource://$packageName/${R.raw.notification}"), audioAttributes)
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
        notificationSoundPool = SoundPool.Builder()
            .setMaxStreams(2)
            .setAudioAttributes(audioAttributes)
            .build()
            .also { pool ->
                pool.setOnLoadCompleteListener { _, sampleId, status -> if (status == 0) notificationSoundId = sampleId }
                pool.load(this, R.raw.notification, 1)
            }
    }
}
