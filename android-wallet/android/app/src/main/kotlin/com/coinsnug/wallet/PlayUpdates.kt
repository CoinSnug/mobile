package com.coinsnug.wallet

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.system.Os
import com.google.android.gms.tasks.Tasks
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.install.model.UpdateAvailability
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/** Only the foreground, authenticated visit can obtain a wallet grant.
 * Store operations carry no wallet, address or transaction data. */
internal class PlayUpdates(
    private val activity: Activity,
    private val watch: WatchBridge,
    private val live: (AndroidSession.Visit) -> Boolean
) {
    private val main = Handler(Looper.getMainLooper())
    private val app = activity.applicationContext
    private class Lookup(val visit: AndroidSession.Visit, val reply: MethodChannel.Result) {
        val deadline = SystemClock.elapsedRealtime() + 11_000L
    }
    @Volatile private var pending: Lookup? = null
    private val timeout = Runnable { cancel() }

    // All transitions and replies are owned by the platform thread.
    fun cancel() {
        val lookup = pending ?: return
        pending = null
        main.removeCallbacks(timeout)
        lookup.reply.success(StoreStatus.UNAVAILABLE.wire)
    }

    fun handle(method: String, visit: AndroidSession.Visit, reply: MethodChannel.Result) {
        if (!live(visit) || pending != null) {
            reply.success(if (method == "checkForUpdate") StoreStatus.UNAVAILABLE.wire else false)
            return
        }
        when (method) {
            "checkForUpdate" -> {
                visit.store.record(StoreStatus.UNAVAILABLE, SystemClock.elapsedRealtime())
                val lookup = Lookup(visit, reply)
                pending = lookup
                if (!main.postDelayed(timeout, 11_000L)) return cancel()
                worker.execute {
                    if (pending !== lookup) return@execute
                    val status = try {
                        Floor.checkStore(app, lookup.deadline)
                    } catch (_: Exception) {
                        StoreStatus.UNAVAILABLE
                    } catch (_: LinkageError) {
                        StoreStatus.UNAVAILABLE
                    }
                    main.post { complete(lookup, status) }
                }
            }
            "allowUnlisted" -> {
                val allowed = !BuildConfig.COINSNUG_DIRECT_APK && BuildConfig.COINSNUG_LOCAL_REVIEW &&
                    Floor.minimum == 0 && visit.store.allowUnlisted(SystemClock.elapsedRealtime())
                if (allowed) watch.online(visit)
                reply.success(allowed)
            }
            "openUpdate" -> {
                val opened = visit.store.needsUpdate() && updateRequired &&
                    activity.hasWindowFocus() && try {
                        val intent = if (BuildConfig.COINSNUG_DIRECT_APK)
                            Intent(Intent.ACTION_VIEW, Uri.parse(DirectUpdates.DOWNLOAD))
                                .addCategory(Intent.CATEGORY_BROWSABLE)
                        else Intent(Intent.ACTION_VIEW, Uri.parse(UpdatePolicy.URL))
                            .setPackage(UpdatePolicy.STORE)
                        activity.startActivity(intent)
                        true
                    } catch (_: RuntimeException) { false }
                reply.success(opened)
            }
            else -> reply.notImplemented()
        }
    }

    private fun complete(lookup: Lookup, status: StoreStatus) {
        if (pending !== lookup) return
        val now = SystemClock.elapsedRealtime()
        if (!live(lookup.visit) || now >= lookup.deadline) return cancel()
        pending = null
        main.removeCallbacks(timeout)
        val decision = if (updateRequired) StoreStatus.REQUIRED else status
        lookup.visit.store.record(decision, now)
        if (decision == StoreStatus.OK) watch.online(lookup.visit)
        lookup.reply.success(decision.wire)
    }

    companion object {
        // Serialize version-floor updates across Activity recreation. A late
        // response may raise the floor, but cannot grant a new visit access.
        private val worker = Executors.newSingleThreadExecutor()
        val updateRequired get() = Floor.minimum > BuildConfig.VERSION_CODE

        // A read-only job must pass the same channel check. This method has
        // no session and cannot create a StoreGrant for an interactive visit.
        fun watchAllowed(app: Context): Boolean {
            val deadline = SystemClock.elapsedRealtime() + 11_000L
            val result = worker.submit<StoreStatus> { Floor.checkStore(app, deadline) }
                .get(11, TimeUnit.SECONDS)
            return SystemClock.elapsedRealtime() < deadline && !updateRequired &&
                (result == StoreStatus.OK || (result == StoreStatus.UNLISTED &&
                    BuildConfig.COINSNUG_LOCAL_REVIEW && !BuildConfig.COINSNUG_DIRECT_APK && Floor.minimum == 0))
        }
    }

    /** Both distribution channels honour the existing monotonic version floor.
     * Keep the filename for upgrades. No network grant is cached. A successful
     * distribution check ends eligibility for private USB review on this install. */
    private object Floor : SampleStorage("play-minimum.v1", 4) {
        @Volatile var minimum = 0
            private set

        private fun save(app: Context, code: Int) {
            val dir = directory(app)
            val path = location(dir)
            val stage = File(dir, ".play-minimum-" + randomName()).absolutePath
            val bytes = ByteBuffer.allocate(size).putInt(code).array()
            staged(stage, bytes) {
                Os.rename(stage, path)
                flush(dir)
                check(read(path, size).contentEquals(bytes))
            }
        }

        private fun review(app: Context): Boolean {
            if (!BuildConfig.COINSNUG_LOCAL_REVIEW || minimum != 0) return false
            val source = app.packageManager.getInstallSourceInfo(UpdatePolicy.PACKAGE)
            val flags = ApplicationInfo.FLAG_SYSTEM or ApplicationInfo.FLAG_UPDATED_SYSTEM_APP
            return UpdatePolicy.localReview(BuildConfig.COINSNUG_LOCAL_REVIEW, minimum,
                source.installingPackageName, source.initiatingPackageName,
                if (Build.VERSION.SDK_INT < 33) UpdatePolicy.Source.UNSPECIFIED
                else when (source.packageSource) {
                    PackageInstaller.PACKAGE_SOURCE_UNSPECIFIED -> UpdatePolicy.Source.UNSPECIFIED
                    PackageInstaller.PACKAGE_SOURCE_OTHER -> UpdatePolicy.Source.OTHER
                    else -> UpdatePolicy.Source.EXTERNAL
                },
                if (Build.VERSION.SDK_INT >= 34) source.updateOwnerPackageName else null,
                app.applicationInfo.flags and flags != 0)
        }

        fun checkStore(app: Context, deadline: Long): StoreStatus {
            check(app.packageName == UpdatePolicy.PACKAGE && BuildConfig.VERSION_CODE > 0)
            val path = location(directory(app))
            val saved = if (stat(path) == null) 0 else
                ByteBuffer.wrap(read(path, size)).int.also { check(it > 0) }
            minimum = maxOf(saved, minimum)
            if (minimum > saved) save(app, minimum)
            if (updateRequired) return StoreStatus.REQUIRED
            if (BuildConfig.COINSNUG_DIRECT_APK) {
                // Never treat a failed Play check or a sideload as direct distribution.
                // Only the dedicated, signed APK is built with this channel enabled.
                check(!BuildConfig.COINSNUG_LOCAL_REVIEW)
                val installed = BuildConfig.VERSION_CODE
                val required = DirectUpdates.check(app, installed)
                check(required in 1..2_100_000_000)
                minimum = maxOf(minimum, installed, required)
                if (minimum > saved) save(app, minimum)
                return if (updateRequired) StoreStatus.REQUIRED else StoreStatus.OK
            }
            if (review(app)) return StoreStatus.UNLISTED
            val remaining = deadline - SystemClock.elapsedRealtime()
            check(remaining > 0)
            val task = AppUpdateManagerFactory.create(app).appUpdateInfo
            val info = Tasks.await(task, minOf(10_000L, remaining), TimeUnit.MILLISECONDS)
            val offered = when (info.updateAvailability()) {
                UpdateAvailability.UPDATE_NOT_AVAILABLE -> null
                UpdateAvailability.UPDATE_AVAILABLE,
                UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS -> info.availableVersionCode()
                else -> return StoreStatus.UNAVAILABLE
            }
            minimum = UpdatePolicy.playMinimum(BuildConfig.VERSION_CODE, minimum, info.packageName(), offered)
            if (minimum > saved) save(app, minimum)
            return if (updateRequired) StoreStatus.REQUIRED else StoreStatus.OK
        }
    }
}
