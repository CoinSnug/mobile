package com.coinsnug.wallet

import android.Manifest
import android.app.ActivityManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobScheduler
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * This component accepts public observations only. No wallet record, private
 * key, transaction payload, payment request or authentication token enters it.
 * The native bridge supplies the bound address and verifies the current visit.
 */
internal object WatchNotifications {
    private const val CHANNEL = "coinsnug-confirmations-v1"
    private const val TAG = "coinsnug-confirmed-"
    private const val JOB = 0x43534e1
    private val scans = Executors.newFixedThreadPool(4)
    private val foregroundReads = mutableMapOf<String, Long>()
    private val build = BuildConfig.VERSION_NAME + "+" + BuildConfig.VERSION_CODE + when {
        BuildConfig.COINSNUG_DIRECT_APK -> "-direct"
        BuildConfig.COINSNUG_LOCAL_REVIEW -> "-review"
        else -> "-play"
    }
    @Volatile private var generation = 0L
    @Volatile private var blocked = false
    @Volatile private var visible = false
    @Volatile private var activation = 0L

    // MainActivity calls this on the UI thread. Invalidate the previous
    // background run even if the app is immediately put away again.
    fun foreground(visible: Boolean) {
        this.visible = visible
        if (visible) activation++
    }

    private fun manager(app: Context) = checkNotNull(app.getSystemService(NotificationManager::class.java))
    private fun scheduler(app: Context) = checkNotNull(app.getSystemService(JobScheduler::class.java))

    fun permission(context: Context, asked: Boolean): String {
        if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
            != PackageManager.PERMISSION_GRANTED) return if (asked) "denied" else "unknown"
        val service = manager(context)
        return if (service.areNotificationsEnabled() &&
            service.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE)
            "allowed" else "denied"
    }

    private fun permitted(context: Context) = permission(context, true) == "allowed"
    private fun current(state: WatchSubscription) =
        !blocked && state.authorizedBuild == build && !PlayUpdates.updateRequired

    private fun prepareChannel(context: Context) {
        val channel = NotificationChannel(CHANNEL, "Payment confirmations", NotificationManager.IMPORTANCE_DEFAULT)
        channel.description = "Confirmed payments sent and received"
        channel.lockscreenVisibility = Notification.VISIBILITY_PRIVATE
        manager(context).createNotificationChannel(channel)
    }

    private fun schedule(context: Context) {
        try {
            val service = scheduler(context)
            if (service.getPendingJob(JOB) != null) return
            val job = JobInfo.Builder(JOB, ComponentName(context, WatchJobService::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPeriodic(15L * 60L * 1000L)
                .setPersisted(true)
                .build()
            service.schedule(job)
        } catch (_: RuntimeException) {
            // A foreground observation remains available if the OS declines.
        }
    }

    private fun stop(context: Context) {
        blocked = true
        generation++
        try { scheduler(context).cancel(JOB) } catch (_: RuntimeException) {}
    }

    private fun clearNotices(context: Context) {
        val service = manager(context)
        for (item in service.activeNotifications) {
            if (item.tag?.startsWith(TAG) == true) service.cancel(item.tag, item.id)
        }
    }

    @Synchronized fun erase(context: Context): Boolean {
        stop(context)
        val cleared = try { WatchStorage(context).erase(); true } catch (_: Exception) { false }
        return try { clearNotices(context); cleared } catch (_: Exception) { false }
    }

    // Start every authenticated visit paused. An offline visit stays paused
    // across process death, including after the user locks the app again.
    @Synchronized fun pause(context: Context) {
        stop(context)
        try {
            val store = WatchStorage(context)
            val state = store.load() ?: return
            if (state.authorizedBuild.isNotEmpty()) store.save(state.copy(authorizedBuild = ""))
        } catch (_: Exception) {
            erase(context)
        }
    }

    @Synchronized fun online(context: Context, address: String, active: () -> Boolean = { true }) {
        try {
            if (!active()) return
            val store = WatchStorage(context)
            val state = store.load() ?: return
            if (state.address != address) { erase(context); return }
            if (PlayUpdates.updateRequired || !permitted(context)) { pause(context); return }
            prepareChannel(context)
            generation++
            store.save(state.copy(authorizedBuild = build))
            if (!active()) { pause(context); return }
            blocked = false
            schedule(context)
        } catch (_: Exception) { pause(context) }
    }

    @Synchronized fun enrolled(context: Context, address: String): Boolean {
        return try {
            val state = WatchStorage(context).load() ?: return false
            if (state.address != address || !current(state)) return false
            if (!permitted(context)) { pause(context); return false }
            true
        } catch (_: Exception) { false }
    }

    @Synchronized fun read(context: Context, address: String, permission: String): Map<String, Any> {
        require(WatchReader.validAddress(address))
        val state = WatchStorage(context).load()
        require(state == null || state.address == address)
        val options = state?.options ?: WatchOptions()
        val status = permission(context, permission != "unknown")
        if (state != null && status != "allowed") pause(context)
        val refresh = try {
            context.getSystemService(ActivityManager::class.java)?.isBackgroundRestricted == false &&
                (!options.enabled || scheduler(context).getPendingJob(JOB) != null)
        } catch (_: Exception) { false }
        return mapOf(
            "enabled" to options.enabled, "sent" to options.sent, "received" to options.received,
            "amounts" to options.amounts, "confirmations" to options.confirmations, "permission" to status,
            "bitcoinOnly" to (state != null && state.accounts == null),
            "ready" to (state != null && state.progress.ready(options) &&
                state.accounts?.progress?.values?.all { it.ready(options) } != false),
            "refresh" to refresh,
            "paused" to (state != null && !current(state))
        )
    }

    @Synchronized fun write(context: Context, address: String, change: WatchOptions, tip: Int?,
                            permission: String, accounts: Map<String, String>?, expand: Boolean,
                            active: () -> Boolean): Map<String, Any> {
        require(change.valid && WatchReader.validAddress(address) && active())
        if (!change.enabled) {
            check(erase(context))
        } else if (permission == "allowed" && permitted(context)) {
            val store = WatchStorage(context)
            val old = store.load()
            require(old == null || old.address == address)
            val next = watchSettings(address, old, change, tip, accounts, expand, build)
            prepareChannel(context)
            check(active() && !PlayUpdates.updateRequired && permitted(context))
            generation++
            if (old != null && old.options != change) clearNotices(context)
            store.save(next)
            if (!active() || !permitted(context) || PlayUpdates.updateRequired) {
                if (old == null) erase(context)
                else {
                    stop(context)
                    try { store.save(old.copy(authorizedBuild = "")) }
                    catch (_: Exception) { erase(context) }
                }
                error("Visit closed")
            }
            blocked = false
            schedule(context)
        }
        return read(context, address, permission)
    }

    // Raw data crosses the foreground bridge only after an opt-in and a
    // valid tip on this visit. The reader and Dart share the same checkpoint.
    fun observe(context: Context, address: String, raw: Any?, tip: Int,
                active: () -> Boolean = { true }): Boolean {
        val epoch = generation
        val snapshot = watchForeground(raw, tip) ?: return false
        return try {
            synchronized(this) {
                if (epoch != generation || !active()) return false
                val state = WatchStorage(context).load() ?: return false
                if (state.address != address) return false
                publish(context, state, snapshot) { epoch == generation && active() }
            }
        } catch (_: Exception) { false }
    }

    // A public account binding alone does not authorize background watches.
    // Use only the exact address set and options already approved in Settings.
    @Synchronized fun poll(context: Context, address: String, accounts: Map<String, String>,
                           valid: () -> Boolean): Boolean {
        return try {
            if (!valid()) return false
            val state = WatchStorage(context).load() ?: return false
            if (!current(state) || state.address != address || state.accounts?.addresses != accounts) return false
            if (!permitted(context)) { pause(context); return false }
            val epoch = generation
            val isActive = { generation == epoch && valid() && current(state) && permitted(context) }
            for (network in WatchAccounts.networks) {
                if (foregroundReads[network] == epoch) continue
                foregroundReads[network] = epoch
                scans.execute {
                    try { scan(context, state, network, isActive) }
                    catch (_: Exception) { /* Retain this chain's previous checkpoint. */ }
                    finally {
                        synchronized(this) {
                            if (foregroundReads[network] == epoch) foregroundReads.remove(network)
                        }
                    }
                }
            }
            true
        } catch (_: Exception) { false }
    }

    private fun scan(context: Context, expected: WatchSubscription, network: String, active: () -> Boolean) {
        if (!active()) return
        val enrolled = expected.accounts ?: return
        val address = enrolled.addresses.getValue(network)
        val progress = enrolled.progress.getValue(network)
        val page = progress.scan(network, address, expected.options) { cursor ->
            publicHistory(network, address, cursor, active)
        }
        synchronized(this) {
            if (!active()) return
            val current = latest(context, expected) ?: return
            val accounts = current.accounts ?: return
            if (accounts.progress[network] != progress) return
            val (position, notices) = progress.observe(page, network, current.options, canResume = true)
            val updated = accounts.copy(progress = accounts.progress + (network to position))
            commit(context, current, current.copy(accounts = updated), notices, active)
        }
    }

    // Read-only background store decisions do not create visit grants.
    // The monitor is never held while waiting for a network response.
    fun background(context: Context, running: () -> Boolean) {
        val epoch = generation
        val visit = activation
        val active = { running() && !visible && activation == visit && generation == epoch &&
            !blocked && !PlayUpdates.updateRequired }
        val state = synchronized(this) {
            if (!active()) return
            val value = WatchStorage(context).load() ?: return
            if (!current(value) || !permitted(context)) { pause(context); return }
            value
        }
        if (!PlayUpdates.watchAllowed(context) || !active()) return
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(108)
        val authorized = { active() && System.nanoTime() < deadline && permitted(context) }
        if (!authorized()) return
        // Independent providers must not stall Bitcoin or another account.
        val pending = state.accounts?.addresses?.keys.orEmpty().map { network ->
            scans.submit { scan(context, state, network, authorized) }
        }
        try {
            val snapshot = WatchReader().read(state.address, authorized)
            if (snapshot != null) synchronized(this) {
                if (authorized()) publish(context, state, snapshot, authorized)
            }
            for (task in pending) {
                if (!authorized()) break
                try { task.get(deadline - System.nanoTime(), TimeUnit.NANOSECONDS) }
                catch (_: java.util.concurrent.ExecutionException) { /* independent chain */ }
            }
        } finally { pending.forEach { it.cancel(true) } }
    }

    private fun latest(context: Context, expected: WatchSubscription): WatchSubscription? {
        val saved = WatchStorage(context).load() ?: return null
        if (!current(saved) || !current(expected) || expected.address != saved.address ||
            expected.options != saved.options || expected.accounts?.addresses != saved.accounts?.addresses) return null
        return saved
    }

    private fun publish(context: Context, expected: WatchSubscription, snapshot: WatchSnapshot,
                        active: () -> Boolean): Boolean {
        if (!active()) return false
        val saved = latest(context, expected) ?: return false
        if (saved.progress != expected.progress) return false
        val (progress, notices) = saved.progress.observe(snapshot, saved.options) ?: return false
        return commit(context, saved, saved.copy(progress = progress), notices, active)
    }

    // Reserve first, then deliver. Merge each accepted chain with the latest
    // file under this monitor so sibling chain writes cannot roll one another back.
    private fun commit(context: Context, expected: WatchSubscription, next: WatchSubscription,
                       notices: List<WatchNotice>, active: () -> Boolean): Boolean {
        if (!active() || !current(expected) || !permitted(context)) return false
        val store = WatchStorage(context)
        if (store.load() != expected) return false
        if (next != expected) store.save(next)
        if (notices.isEmpty()) return true
        var delivered = 0
        for (notice in notices) {
            if (!active() || !current(next) || !permitted(context)) break
            try {
                val service = manager(context)
                val tag = TAG + UUID.randomUUID()
                val entry = Intent(Intent.ACTION_MAIN).setClassName(context, "com.coinsnug.wallet.MainActivity")
                    .addCategory(Intent.CATEGORY_LAUNCHER)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
                val open = PendingIntent.getActivity(context, JOB, entry, PendingIntent.FLAG_IMMUTABLE)
                val message = Notification.Builder(context, CHANNEL)
                    .setSmallIcon(R.drawable.ic_stat_coinsnug)
                    .setContentTitle(notice.title).setContentText(notice.body)
                    .setStyle(Notification.BigTextStyle().bigText(notice.body))
                    .setContentIntent(open).setAutoCancel(true).setLocalOnly(true)
                    .setVisibility(Notification.VISIBILITY_PRIVATE).build()
                if (!active() || !permitted(context)) break
                service.notify(tag, 1, message)
                if (!active()) { service.cancel(tag, 1); break }
                delivered++
            } catch (_: RuntimeException) { /* best-effort notification */ }
        }
        if (delivered == 0 && store.load() == next) store.save(expected)
        return delivered == notices.size
    }
}
