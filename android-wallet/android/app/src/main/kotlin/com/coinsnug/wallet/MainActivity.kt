package com.coinsnug.wallet

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {
    private var camera: WalletCamera? = null
    private var explorer: MethodChannel? = null
    private var checkout: MoonPayBrowser? = null
    private var scanner: MethodChannel? = null
    private var permission: MethodChannel.Result? = null
    private var sessionChannel: MethodChannel? = null
    private var watch: WatchBridge? = null
    private var motion: MethodChannel? = null
    private val session = AndroidSession()
    @Volatile private var foreground = false

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode,permissions,grantResults)
        watch?.answered(requestCode, permissions, grantResults)
        if(requestCode==1168) {
            val request=permission
            permission=null
            request?.success(session.unlocked && hasCameraPermission())
        }
    }

    private fun hasCameraPermission() =
        checkSelfPermission(android.Manifest.permission.CAMERA)==android.content.pm.PackageManager.PERMISSION_GRANTED

    private var channel: MethodChannel? = null
    private var confirmation: DeviceConfirmation? = null
    private var keyProbe: DeviceKey? = null
    private var updates: PlayUpdates? = null

    // Accept launcher events only. Ignore external routes, data
    // and engine arguments on both cold start and a second launch.
    private fun launch() = Intent(this, MainActivity::class.java).setAction(Intent.ACTION_MAIN)

    override fun onCreate(savedInstanceState: Bundle?) {
        setIntent(launch())
        window.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        keyProbe?.interrupt()
        confirmation?.interrupt()
        super.onNewIntent(launch())
    }

    override fun onResume() {
        super.onResume()
        foreground=true
        WatchNotifications.foreground(true)
        confirmation?.resume()
        keyProbe?.resume()
        watch?.resume()
        checkout?.returned()
    }

    override fun onUserLeaveHint() {
        keyProbe?.interrupt()
        confirmation?.interrupt()
        camera?.stop()
        super.onUserLeaveHint()
    }

    override fun onPause() {
        checkout?.departed()
        foreground=false
        updates?.cancel()
        camera?.stop()
        keyProbe?.pause()
        confirmation?.pause()
        super.onPause()
    }

    private fun closeSession() {
        session.close()
        watch?.cancel()
        updates?.cancel()
        keyProbe?.interrupt()
        confirmation?.interrupt()
        camera?.stop()
    }

    // A permission dialog may only pause the Activity. A true background
    // transition also revokes the visit independently of the Flutter frame.
    override fun onStop() {
        WatchNotifications.foreground(false)
        closeSession()
        super.onStop()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        keyProbe?.focusChanged(hasFocus)
        if (hasFocus) {
            confirmation?.focusReturned()
            watch?.resume()
        }
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val app = applicationContext
        val messenger = engine.dartExecutor.binaryMessenger
        val storageReady = AtomicBoolean(false)
        sessionChannel = MethodChannel(messenger, "com.coinsnug.bitcoin/lifecycle").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "close" && call.arguments == null) {
                    closeSession()
                    result.success(null)
                } else result.notImplemented()
            }
        }
        // Before authentication expose only the effective motion preference.
        motion = MethodChannel(
            messenger, "com.coinsnug.bitcoin/motion", StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()
        ).apply {
            setMethodCallHandler { call, result ->
                if (call.method == "reduceMotion" && call.arguments == null) {
                    val quiet = !android.animation.ValueAnimator.areAnimatorsEnabled() ||
                        (displayOptions(app) and 4) != 0
                    result.success(quiet)
                } else result.notImplemented()
            }
        }
        explorer = MethodChannel(messenger, "com.coinsnug.bitcoin/explorer").apply {
            setMethodCallHandler { call, result ->
                val link = AndroidSession.link(call.method, call.arguments)
                if (link == null || !session.unlocked || confirmation?.keyBusy != false ||
                    !storageReady.get() || !foreground || !hasWindowFocus() || isFinishing || isDestroyed) {
                    result.success(false)
                } else {
                    val opened = try {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(link)).addCategory(Intent.CATEGORY_BROWSABLE))
                        true
                    } catch (_: android.content.ActivityNotFoundException) {
                        false
                    } catch (_: SecurityException) {
                        false
                    }
                    result.success(opened)
                }
            }
        }
        camera?.close()
        camera=WalletCamera(this)
        scanner=MethodChannel(messenger,"com.coinsnug.bitcoin/scan").apply {
            setMethodCallHandler { call, result ->
                val cam=camera
                if (call.method=="stop") {
                    cam?.stop()
                    result.success(null)
                } else if (cam == null || !session.unlocked || confirmation?.keyBusy != false ||
                    !storageReady.get() || !foreground || isFinishing || isDestroyed) {
                    result.error("closed",null,null)
                } else try {
                    when(call.method) {
                        "permit" -> if(hasCameraPermission()) result.success(true)
                            else if(permission!=null) result.success(false)
                            else {
                                permission=result
                                requestPermissions(arrayOf(android.Manifest.permission.CAMERA),1168)
                            }
                        "start" -> result.success(cam.start())
                        "frame" -> cam.poll(result)
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    if(permission===result)permission=null
                    cam.stop()
                    result.error("camera",null,null)
                }
            }
        }
        keyProbe?.close()
        keyProbe = null
        confirmation?.close()
        val prompt = DeviceConfirmation(this, messenger, storageReady)
        confirmation = prompt
        keyProbe = DeviceKey(this, messenger, storageReady, prompt, session)
        updates?.cancel()
        watch?.close()
        val alerts = WatchBridge(this, messenger, session) {
            foreground && storageReady.get() && confirmation === prompt &&
                !prompt.keyBusy && !isFinishing && !isDestroyed
        }
        watch = alerts
        val store = PlayUpdates(this, alerts) { visit ->
            foreground && storageReady.get() && session.visit === visit && visit.bound &&
                confirmation === prompt && !prompt.keyBusy && !isFinishing && !isDestroyed
        }
        updates = store
        checkout?.close()
        checkout = if (BuildConfig.COINSNUG_BUY_SANDBOX) {
            MoonPayBrowser(this, messenger) {
                foreground && storageReady.get() && confirmation === prompt &&
                    !prompt.keyBusy && !prompt.busy && !PlayUpdates.updateRequired &&
                    session.permitsPayment(session.visit, android.os.SystemClock.elapsedRealtime()) &&
                    hasWindowFocus() && !isFinishing && !isDestroyed
            }
        } else null
        channel = MethodChannel(
            messenger,
            "com.coinsnug.bitcoin/local",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()
        ).apply {
            setMethodCallHandler { call, result ->
                val method = call.method
                val args = call.arguments
                if (method == "checkStorage") {
                    storageReady.set(false)
                    session.close()
                    val ok = args == null &&
                        (app.applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) == 0 &&
                        PreviewIdentity.verify(app)
                    storageReady.set(ok)
                    result.success(if (ok) "btc-mainnet-v1" else "blocked")
                    return@setMethodCallHandler
                }
                // A locked deletion flow can only ask if any send is pending.
                // Never return transaction data on this presence-only path.
                val probe = method == "pending" && args == null
                val visit = session.visit
                val binding = method == "pending" && !probe && visit?.bound == false
                if (!foreground || !storageReady.get() || (!probe && visit?.allows(method, args) != true)) {
                    result.error("closed", null, null)
                    return@setMethodCallHandler
                }
                if (visit != null && (binding || method == "checkForUpdate")) {
                    try { alerts.pause(visit) } catch (_: Exception) {
                        if (binding && session.visit === visit) session.close()
                        result.error("unavailable", null, null)
                        return@setMethodCallHandler
                    }
                }
                if (visit != null && method in setOf("notificationSettings", "setNotificationSettings", "openNotificationSettings")) {
                    alerts.handle(method, args, visit, result)
                    return@setMethodCallHandler
                }
                if (visit != null && (method == "checkForUpdate" || method == "allowUnlisted" || method == "openUpdate")) {
                    runOnUiThread { store.handle(method, visit, result) }
                    return@setMethodCallHandler
                }
                val reply: Any? = try {
                    when (method) {
                        "readBalance" -> BalanceCache.load(app, args as String)
                        "writeBalance" -> {
                            val data = args as List<*>
                            require(data.size == 4)
                            BalanceCache.save(app, data[0] as String,
                                requireNotNull(AndroidSession.integer(data[1])),
                                requireNotNull(AndroidSession.integer(data[2])),
                                data[3] as String)
                        }
                        "readFolio" -> FolioRecord.load(app, args as String)
                        "writeFolio" -> FolioRecord.save(app, args as List<*>)
                        "pendingRate" -> PendingSends.legacyRate(app, requireNotNull(visit?.address), args as String)
                        "pending", "replacePending", "readNativeHolds", "replaceNativeHold",
                        "readBitcoinReturns", "markBitcoinReturn", "readTokens", "writeTokens",
                        "readActivity", "writeActivity" -> WalletStorage.invoke(app, method, args) {
                            foreground && storageReady.get() && (probe || session.visit === visit)
                        }
                        "preferences" -> displayOptions(app)
                        "setPreferences" -> {
                            val bits = requireNotNull(AndroidSession.options(args))
                            app.getSharedPreferences("display", Context.MODE_PRIVATE)
                                .edit().putInt("options", bits and 63).putInt("currency", bits ushr 6).commit()
                        }
                        else -> throw IllegalArgumentException()
                    }
                } catch (_: Exception) {
                    if (binding && session.visit === visit) session.close()
                    when (method) {
                        "readBalance", "readFolio" -> null
                        "writeBalance", "writeFolio", "setPreferences" -> false
                        else -> {
                            result.error("outbox", null, null)
                            return@setMethodCallHandler
                        }
                    }
                }
                if (!foreground || !storageReady.get() || (!probe && session.visit !== visit)) {
                    result.error("closed", null, null)
                } else result.success(reply)
            }
        }
    }

    // Preserve all six legacy bits. Invalid settings default to hidden amounts.
    private fun displayOptions(app: Context): Int = try {
        val prefs = app.getSharedPreferences("display", Context.MODE_PRIVATE)
        AndroidSession.display(prefs.getInt("options", 0), prefs.getInt("currency", 0))
    } catch (_: Exception) { 1 }

    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        foreground = false
        closeSession()
        checkout?.close()
        checkout = null
        updates = null
        watch?.close()
        watch = null
        sessionChannel?.setMethodCallHandler(null)
        sessionChannel = null
        motion?.setMethodCallHandler(null)
        motion = null
        keyProbe?.close()
        keyProbe = null
        confirmation?.close()
        confirmation = null
        explorer?.setMethodCallHandler(null)
        explorer = null
        scanner?.setMethodCallHandler(null)
        scanner=null
        camera?.close()
        camera=null
        permission?.success(false)
        permission=null
        channel?.setMethodCallHandler(null)
        channel = null
        super.cleanUpFlutterEngine(engine)
    }
}

