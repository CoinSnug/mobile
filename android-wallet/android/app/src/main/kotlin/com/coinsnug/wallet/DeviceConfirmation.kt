package com.coinsnug.wallet

import android.annotation.TargetApi
import android.app.Activity
import android.app.KeyguardManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean

// This channel runs on the activity thread. The random challenge correlates
// one system prompt with one Dart attempt. It is never stored or logged.
internal class DeviceConfirmation(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val storageReady: AtomicBoolean
) {
    private val channel = MethodChannel(messenger, "com.coinsnug.wallet/approval1119")
    private val handler = Handler(Looper.getMainLooper())
    private var resumed = false
    private var closed = false
    private var pending: Attempt? = null

    // Both prompt channels share the same activity thread.
    val busy get() = pending != null
    @Volatile var keyBusy = false

    private class Attempt(val challenge: String, val result: MethodChannel.Result) {
        val signal = CancellationSignal()
        // Dart maintains the original, shorter lifetime including review time.
        val deadline = SystemClock.elapsedRealtime() + 60_000L
        var successAt: Long? = null
    }

    init {
        channel.setMethodCallHandler { call, result ->
            val argument = call.arguments as? String
            when (call.method) {
                "confirm1119" -> when {
                    argument == null || argument.length != 64 ||
                        argument.any { it !in '0'..'9' && it !in 'a'..'f' } ->
                        result.success("unavailable")
                    busy || keyBusy -> result.success("busy")
                    Build.VERSION.SDK_INT < 30 -> result.success("unsupported")
                    !active() || !activity.hasWindowFocus() -> result.success("interrupted")
                    else -> start(Attempt(argument, result))
                }
                "cancel1119" -> {
                    pending?.takeIf { it.challenge == argument }?.let { finish(it, "cancelled") }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun active() = !closed && resumed && storageReady.get() &&
        !activity.isFinishing && !activity.isDestroyed

    fun resume() { resumed = true }

    fun pause() {
        resumed = false
        interrupt()
    }

    fun interrupt() { pending?.let { finish(it, "interrupted") } }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        pause()
    }

    // The system dialog can take focus while this activity remains resumed.
    // An activity pause or an explicit interruption always wins.
    fun focusReturned() { pending?.let { settle(it) } }

    private val timeout = Runnable { interrupt() }

    private fun finish(attempt: Attempt, outcome: String) {
        if (pending !== attempt) return
        pending = null
        handler.removeCallbacks(timeout)
        if (attempt.successAt == null) {
            try {
                attempt.signal.cancel()
            } catch (_: RuntimeException) {
                // Even a failed dismissal cannot revive this attempt.
            }
        }
        attempt.result.success(outcome)
    }

    private fun settle(attempt: Attempt) {
        if (pending !== attempt) return
        val successAt = attempt.successAt ?: return
        val now = SystemClock.elapsedRealtime()
        if (!active() || now >= attempt.deadline || now - successAt >= 3_000L) {
            return finish(attempt, "interrupted")
        }
        if (!activity.hasWindowFocus()) return
        val unlocked = try {
            val lock = activity.getSystemService(KeyguardManager::class.java)
            lock != null && lock.isDeviceSecure && !lock.isDeviceLocked
        } catch (_: RuntimeException) {
            false
        }
        finish(attempt, if (unlocked) "verified:" + attempt.challenge else "interrupted")
    }

    @TargetApi(30)
    private fun start(attempt: Attempt) {
        pending = attempt
        try {
            val lock = activity.getSystemService(KeyguardManager::class.java)
                ?: return finish(attempt, "unavailable")
            if (!lock.isDeviceSecure) return finish(attempt, "setup")
            if (lock.isDeviceLocked) return finish(attempt, "interrupted")
            val modes = BiometricManager.Authenticators.BIOMETRIC_STRONG or
                BiometricManager.Authenticators.DEVICE_CREDENTIAL
            val manager = activity.getSystemService(BiometricManager::class.java)
            when (manager?.canAuthenticate(modes)) {
                BiometricManager.BIOMETRIC_SUCCESS -> Unit
                BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> return finish(attempt, "setup")
                else -> return finish(attempt, "unavailable")
            }
            val prompt = BiometricPrompt.Builder(activity)
                .setTitle("Confirm CoinSnug preview")
                .setSubtitle("Check this example once. No funds will move.")
                .setAllowedAuthenticators(modes)
                .setConfirmationRequired(true)
                .build()
            if (!handler.postDelayed(timeout, 60_000L)) return finish(attempt, "interrupted")
            prompt.authenticate(attempt.signal, activity.mainExecutor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                        if (pending !== attempt || attempt.successAt != null) return
                        when (result.authenticationType) {
                            BiometricPrompt.AUTHENTICATION_RESULT_TYPE_DEVICE_CREDENTIAL,
                            BiometricPrompt.AUTHENTICATION_RESULT_TYPE_BIOMETRIC -> Unit
                            else -> return finish(attempt, "unavailable")
                        }
                        attempt.successAt = SystemClock.elapsedRealtime()
                        if (!handler.postDelayed(timeout, 3_000L)) return finish(attempt, "interrupted")
                        settle(attempt)
                    }

                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                        val outcome = when (errorCode) {
                            BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED,
                            BiometricPrompt.BIOMETRIC_ERROR_CANCELED -> "cancelled"
                            BiometricPrompt.BIOMETRIC_ERROR_NO_DEVICE_CREDENTIAL,
                            BiometricPrompt.BIOMETRIC_ERROR_NO_BIOMETRICS -> "setup"
                            else -> "unavailable"
                        }
                        finish(attempt, outcome)
                    }
                })
        } catch (_: RuntimeException) {
            finish(attempt, "unavailable")
        }
    }
}
