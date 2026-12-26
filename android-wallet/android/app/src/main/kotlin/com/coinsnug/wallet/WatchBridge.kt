package com.coinsnug.wallet

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

/**
 * Settings can only address the wallet already bound to this authenticated visit.
 * The system dialog may briefly take focus. A real stop, a different visit or a
 * late reply cancels the request and cannot opt a subsequent wallet into alerts.
 */
internal class WatchBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val session: AndroidSession,
    private val live: () -> Boolean
) {
    private val app = activity.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val prefs by lazy { app.getSharedPreferences("confirmationPermission", Context.MODE_PRIVATE) }
    private val observations = MethodChannel(messenger, "com.coinsnug.bitcoin/observations",
        StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
    @Volatile private var closed = false

    private class Prompt(val visit: AndroidSession.Visit, val options: WatchOptions,
                         val reply: MethodChannel.Result, val deadline: Long, val code: Int) {
        var answered = false
    }
    private var pending: Prompt? = null
    private val timeout = Runnable { cancel() }

    companion object {
        private val worker = Executors.newSingleThreadExecutor()
        private val codes = AtomicInteger(1200)
    }

    private fun now() = SystemClock.elapsedRealtime()
    private fun active(visit: AndroidSession.Visit, online: Boolean = false) =
        !closed && live() && session.visit === visit && visit.bound &&
            (!online || (!PlayUpdates.updateRequired && session.permitsPayment(visit, now())))

    private fun permission() = WatchNotifications.permission(app, prefs.getBoolean("asked", false))
    private fun fail(reply: MethodChannel.Result) = reply.error("unavailable", null, null)

    init {
        observations.setMethodCallHandler { call, reply ->
            val visit = session.visit
            val address = visit?.address
            if (visit == null || address == null || !active(visit, true)) {
                fail(reply)
                return@setMethodCallHandler
            }
            try {
                when (call.method) {
                    "tip" -> {
                        val height = requireNotNull(AndroidSession.integer(call.arguments))
                        require(height in 840_000L..9_999_999L)
                        visit.setTip(height.toInt(), now())
                        reply.success(WatchNotifications.enrolled(app, address) && active(visit, true))
                    }
                    "observe" -> {
                        val tip = requireNotNull(visit.recentTip(now()))
                        WatchNotifications.observe(app, address, call.arguments, tip) {
                            active(visit, true) && visit.recentTip(now()) == tip
                        }
                        reply.success(null)
                    }
                    else -> reply.notImplemented()
                }
            } catch (_: Exception) { fail(reply) }
        }
    }

    // Run synchronously on the local background queue before returning the
    // first addressed pending read, even when this visit is offline.
    fun pause(visit: AndroidSession.Visit) {
        visit.clearTip()
        synchronized(WatchNotifications) {
            if (!closed && session.visit === visit) WatchNotifications.pause(app)
        }
    }

    fun online(visit: AndroidSession.Visit) {
        val address = visit.address ?: return
        worker.execute {
            if (active(visit, true)) WatchNotifications.online(app, address) { active(visit, true) }
        }
    }

    fun handle(method: String, raw: Any?, visit: AndroidSession.Visit, reply: MethodChannel.Result) {
        val change = if (method == "setNotificationSettings") WatchOptions.parse(raw) ?: return fail(reply) else null
        if (!active(visit, change?.enabled == true)) return fail(reply)
        val start = now()
        worker.execute {
            try {
                val status = permission()
                when {
                    method == "openNotificationSettings" -> main.post {
                        val opened = try {
                            if (!active(visit) || !activity.hasWindowFocus() || now() - start >= 4500L) false
                            else {
                                val intent = if (status == "denied")
                                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                        .putExtra(Settings.EXTRA_APP_PACKAGE, app.packageName)
                                else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                    android.net.Uri.fromParts("package", app.packageName, null))
                                activity.startActivity(intent)
                                true
                            }
                        } catch (_: RuntimeException) { false }
                        reply.success(opened)
                    }
                    change?.enabled == true && status == "unknown" && Build.VERSION.SDK_INT >= 33 ->
                        main.post { request(visit, change, reply, start + 58_000L) }
                    else -> finish(visit, change, reply, start + 14_000L)
                }
            } catch (_: Exception) { fail(reply) }
        }
    }

    private fun request(visit: AndroidSession.Visit, change: WatchOptions,
                        reply: MethodChannel.Result, deadline: Long) {
        if (pending != null || now() >= deadline || !active(visit, true) ||
            !activity.hasWindowFocus() || Build.VERSION.SDK_INT < 33) return fail(reply)
        val code = codes.getAndUpdate { if (it == 65534) 1200 else it + 1 }
        pending = Prompt(visit, change, reply, deadline, code)
        if (!main.postDelayed(timeout, deadline - now())) return cancel()
        try {
            activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), code)
        } catch (_: RuntimeException) { cancel() }
    }

    // These callbacks can arrive in either order. Only an answer to this
    // exact request plus a resumed, focused activity may complete enrollment.
    fun answered(code: Int, permissions: Array<out String>, results: IntArray) {
        val request = pending ?: return
        if (request.code != code || request.answered) return
        if (results.size != 1 || permissions.singleOrNull() != Manifest.permission.POST_NOTIFICATIONS) {
            return cancel()
        }
        request.answered = true
        prefs.edit().putBoolean("asked", true).apply()
        resume()
    }

    fun resume() {
        val request = pending ?: return
        if (session.visit !== request.visit || now() >= request.deadline || closed) return cancel()
        if (!request.answered || !live() || !activity.hasWindowFocus()) return
        pending = null
        main.removeCallbacks(timeout)
        worker.execute { finish(request.visit, request.options, request.reply, request.deadline) }
    }

    private fun finish(visit: AndroidSession.Visit, change: WatchOptions?,
                       reply: MethodChannel.Result, deadline: Long) {
        val valid = { now() < deadline && active(visit, change?.enabled == true) }
        try {
            check(valid())
            val address = checkNotNull(visit.address)
            val status = permission()
            val state = if (change == null) WatchNotifications.read(app, address, status)
                else WatchNotifications.write(app, address, change, visit.recentTip(now()), status, valid)
            check(valid())
            reply.success(state)
        } catch (_: Exception) { fail(reply) }
    }

    fun cancel() {
        val request = pending ?: return
        pending = null
        main.removeCallbacks(timeout)
        fail(request.reply)
    }

    fun close() {
        closed = true
        cancel()
        observations.setMethodCallHandler(null)
    }
}
