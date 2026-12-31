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
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.Future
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

    private class Binding(val visit: AndroidSession.Visit, val accounts: Map<String, String>)
    @Volatile private var binding: Binding? = null
    private val guard = Any()
    private class Lookup(val reply: MethodChannel.Result) {
        var work: Future<*>? = null
    }
    private val reads = mutableMapOf<Any, Lookup>()

    private class Prompt(val visit: AndroidSession.Visit, val options: WatchOptions,
                         val reply: MethodChannel.Result, val deadline: Long, val code: Int, val expand: Boolean) {
        var answered = false
    }
    private var pending: Prompt? = null
    private val timeout = Runnable { cancel() }

    companion object {
        private val worker = Executors.newSingleThreadExecutor()
        private val history = Executors.newFixedThreadPool(4)
        // An index start must not sit behind four slow Activity pages.
        private val tokenSlots = Executors.newFixedThreadPool(2)
        private val codes = AtomicInteger(1200)
    }

    private fun now() = SystemClock.elapsedRealtime()
    private fun active(visit: AndroidSession.Visit, online: Boolean = false) =
        !closed && live() && session.visit === visit && visit.bound &&
            (!online || (!PlayUpdates.updateRequired && session.permitsPayment(visit, now())))

    private fun permission() = WatchNotifications.permission(app, prefs.getBoolean("asked", false))
    private fun fail(reply: MethodChannel.Result) = reply.error("unavailable", null, null)

    private fun bound(visit: AndroidSession.Visit) = binding?.takeIf { it.visit === visit }

    private fun poll(visit: AndroidSession.Visit): Boolean {
        val group = bound(visit) ?: return false
        return WatchNotifications.poll(app, visit.address ?: return false, group.accounts) {
            binding === group && active(visit, true)
        }
    }

    // A later page request for the same chain supersedes its predecessor.
    // Never serialize an entire portfolio behind a slow provider, or allow a
    // previous visit's response back into the wallet that replaced it.
    private fun history(visit: AndroidSession.Visit, args: Any?, reply: MethodChannel.Result) {
        val group = requireNotNull(bound(visit))
        val (network, account, cursor) = WatchAccounts.request(args, group.accounts)
        lookup(group, network, history, reply) { valid ->
            publicHistory(network, account, cursor, valid, foreground = true).wire()
        }
    }

    private fun indexSlot(visit: AndroidSession.Visit, args: Any?, reply: MethodChannel.Result) {
        val group = requireNotNull(bound(visit))
        val seconds = ethereumIndexDelay(args, group.accounts.getValue("ETH"))
        val deadline = now() + 5000L
        // Each token needs its own slot. It cannot cancel a native page.
        lookup(group, Any(), tokenSlots, reply) { valid ->
            ethereumIndexSlot(seconds) { valid() && now() < deadline }
            true
        }
    }

    private fun lookup(group: Binding, key: Any, pool: ExecutorService, reply: MethodChannel.Result,
                       read: (() -> Boolean) -> Any) {
        val visit = group.visit
        val lookup = Lookup(reply)
        synchronized(guard) {
            check(active(visit, true) && binding === group)
            if (pool === tokenSlots) require(reads.size < 16)
            reads.put(key, lookup)?.let { previous ->
                previous.work?.cancel(true)
                fail(previous.reply)
            }
            lookup.work = pool.submit {
                val valid = {
                    binding === group && active(visit, true) &&
                        synchronized(guard) { reads[key] === lookup }
                }
                val value = try { read(valid) } catch (_: Exception) { null }
                synchronized(guard) {
                    if (reads[key] === lookup) {
                        reads.remove(key)
                        if (value != null && binding === group && active(visit, true)) reply.success(value)
                        else fail(reply)
                    }
                }
            }
        }
    }

    private fun unbind() {
        synchronized(guard) {
            binding = null
            for (lookup in reads.values) {
                lookup.work?.cancel(true)
                fail(lookup.reply)
            }
            reads.clear()
        }
    }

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
                    "watchAccounts" -> {
                        val accounts = requireNotNull(WatchAccounts.parse(call.arguments))
                        synchronized(guard) {
                            check(active(visit, true))
                            val existing = bound(visit)
                            if (existing == null) binding = Binding(visit, accounts)
                            else require(existing.accounts == accounts)
                        }
                        // Session binding grants read access for Activity only.
                        // The separate saved opt-in is required for any alerts.
                        poll(visit)
                        reply.success(active(visit, true))
                    }
                    "pollAccounts" -> reply.success(call.arguments == null && poll(visit))
                    "history" -> history(visit, call.arguments, reply)
                    "ethereumIndexSlot" -> indexSlot(visit, call.arguments, reply)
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
        if (session.visit === visit && binding?.visit !== visit) unbind()
        synchronized(WatchNotifications) {
            if (!closed && session.visit === visit) WatchNotifications.pause(app)
        }
    }

    fun online(visit: AndroidSession.Visit) {
        val address = visit.address ?: return
        worker.execute {
            if (active(visit, true)) {
                WatchNotifications.online(app, address) { active(visit, true) }
                poll(visit)
            }
        }
    }

    fun handle(method: String, raw: Any?, visit: AndroidSession.Visit, reply: MethodChannel.Result) {
        val update = if (method == "setNotificationSettings") WatchOptions.change(raw) ?: return fail(reply) else null
        val change = update?.first
        val expand = update?.second == true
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
                        main.post { request(visit, change, reply, start + 58_000L, expand) }
                    else -> finish(visit, change, reply, start + 14_000L, expand)
                }
            } catch (_: Exception) { fail(reply) }
        }
    }

    private fun request(visit: AndroidSession.Visit, change: WatchOptions,
                        reply: MethodChannel.Result, deadline: Long, expand: Boolean) {
        if (pending != null || now() >= deadline || !active(visit, true) ||
            !activity.hasWindowFocus() || Build.VERSION.SDK_INT < 33) return fail(reply)
        val code = codes.getAndUpdate { if (it == 65534) 1200 else it + 1 }
        pending = Prompt(visit, change, reply, deadline, code, expand)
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
        worker.execute { finish(request.visit, request.options, request.reply, request.deadline, request.expand) }
    }

    private fun finish(visit: AndroidSession.Visit, change: WatchOptions?,
                       reply: MethodChannel.Result, deadline: Long, expand: Boolean) {
        val valid = { now() < deadline && active(visit, change?.enabled == true) }
        try {
            check(valid())
            val address = checkNotNull(visit.address)
            val status = permission()
            val state = if (change == null) WatchNotifications.read(app, address, status)
                else WatchNotifications.write(app, address, change, visit.recentTip(now()), status,
                    bound(visit)?.accounts, expand, valid)
            check(valid())
            if (change?.enabled == true) poll(visit)
            reply.success(state)
        } catch (_: Exception) { fail(reply) }
    }

    fun cancel() {
        if (closed || session.visit !== binding?.visit) unbind()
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
