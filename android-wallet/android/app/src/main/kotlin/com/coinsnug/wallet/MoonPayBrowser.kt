package com.coinsnug.wallet

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.browser.customtabs.CustomTabsIntent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Android's browser owns the entire checkout, including social login. No
 * WebView, script injection, return URL handler or payment-success inference.
 * Leaving the wallet still triggers its ordinary background lock. */
internal class MoonPayBrowser(
    private val host: Activity, messenger: BinaryMessenger, private val ready: () -> Boolean
) {
    private val channel = MethodChannel(messenger, "com.coinsnug.bitcoin/moonpay-sandbox")
    private val handler = Handler(Looper.getMainLooper())
    private val timeout = Runnable { finish("interrupted") }
    private var pending: MethodChannel.Result? = null
    private var away = false

    // Resolve the default general-purpose web browser without giving an
    // app registered for a payment domain access to a signed destination.
    @Suppress("DEPRECATION")
    private fun browsers(): List<String> {
        val probe = Intent(Intent.ACTION_VIEW, Uri.parse("https://example.invalid/"))
            .addCategory(Intent.CATEGORY_BROWSABLE)
        val pm = host.packageManager
        val candidates = pm.queryIntentActivities(probe,
            PackageManager.MATCH_DEFAULT_ONLY or PackageManager.GET_RESOLVED_FILTER)
            .filter {
                val filter = it.filter ?: return@filter false
                it.activityInfo.exported && filter.hasDataScheme("https") &&
                    filter.countDataAuthorities() == 0 && filter.countDataPaths() == 0
            }
            .map { it.activityInfo.packageName }.distinct()
        val selected = pm.resolveActivity(probe, PackageManager.MATCH_DEFAULT_ONLY)?.activityInfo?.packageName
        return if (selected != null && selected in candidates) listOf(selected) else candidates.take(5)
    }

    init {
        channel.setMethodCallHandler { call, reply ->
            if (call.method != "openSandbox") return@setMethodCallHandler reply.notImplemented()
            if (pending != null) return@setMethodCallHandler reply.success("busy")
            if (!BuildConfig.COINSNUG_BUY_SANDBOX ||
                BuildConfig.COINSNUG_LOCAL_REVIEW == BuildConfig.COINSNUG_DIRECT_APK ||
                !ready()) return@setMethodCallHandler reply.success("locked")
            val url = MoonPayLink.parse(call.arguments) ?: return@setMethodCallHandler reply.success("link")
            pending = reply
            try {
                val targets = browsers()
                if (targets.isEmpty()) return@setMethodCallHandler finish("presentation")
                val tab = CustomTabsIntent.Builder()
                    .setShareState(CustomTabsIntent.SHARE_STATE_OFF)
                    .setCloseButtonPosition(CustomTabsIntent.CLOSE_BUTTON_POSITION_END)
                    .setShowTitle(true).build()
                val choices = targets.map {
                    Intent(tab.intent).setPackage(it).setData(Uri.parse(url))
                }
                val launch = if (choices.size == 1) choices.first() else
                    Intent.createChooser(choices.first(), "Choose a browser").putExtra(
                        Intent.EXTRA_INITIAL_INTENTS, choices.drop(1).toTypedArray())
                if (!ready()) return@setMethodCallHandler finish("locked")
                handler.postDelayed(timeout, 12_000L)
                host.startActivity(launch)
            } catch (_: RuntimeException) { finish("presentation") }
        }
    }

    fun departed() {
        if (pending == null) return
        away = true
        handler.removeCallbacks(timeout)
    }

    fun returned() { if (away) finish("closed") }

    private fun finish(code: String) {
        handler.removeCallbacks(timeout)
        val reply = pending
        pending = null
        away = false
        reply?.success(code)
    }

    fun close() {
        channel.setMethodCallHandler(null)
        finish("interrupted")
    }
}
