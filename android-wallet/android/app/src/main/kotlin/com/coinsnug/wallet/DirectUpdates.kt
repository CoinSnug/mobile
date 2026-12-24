package com.coinsnug.wallet

import android.content.Context
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.os.SystemClock
import java.io.ByteArrayOutputStream
import java.net.URL
import java.security.MessageDigest
import javax.net.ssl.HttpsURLConnection

/** Authenticated direct APK visits only. No Play dependency, remote installation,
 * user-supplied URL, wallet identifier, installed version or address in the request. */
internal object DirectUpdates {
    const val DOWNLOAD = "https://coinsnug.com/download/android/"
    private const val ENDPOINT = "https://coinsnug.com/api/android/version"

    @Suppress("DEPRECATION")
    fun check(app: Context, installed: Int): Int {
        check(BuildConfig.COINSNUG_DIRECT_APK && !BuildConfig.COINSNUG_LOCAL_REVIEW)
        check(app.packageName == UpdatePolicy.PACKAGE && installed > 0)
        val flags = ApplicationInfo.FLAG_DEBUGGABLE or ApplicationInfo.FLAG_SYSTEM or
            ApplicationInfo.FLAG_UPDATED_SYSTEM_APP
        check(app.applicationInfo.flags and flags == 0)
        val info = app.packageManager.getPackageInfo(UpdatePolicy.PACKAGE, PackageManager.GET_SIGNING_CERTIFICATES)
        check(info.packageName == UpdatePolicy.PACKAGE && info.longVersionCode == installed.toLong())
        val signer = checkNotNull(info.signingInfo).apkContentsSigners.single()
        val digest = MessageDigest.getInstance("SHA-256").digest(signer.toByteArray())
        check(digest.joinToString("") { "%02x".format(it.toInt() and 255) } == BuildConfig.CS_DIRECT_CERT_SHA256)
        val deadline = SystemClock.elapsedRealtime() + 9_000L
        val conn = URL(ENDPOINT).openConnection() as HttpsURLConnection
        try {
            conn.requestMethod = "GET"
            conn.instanceFollowRedirects = false
            conn.useCaches = false
            conn.connectTimeout = 4_000
            conn.readTimeout = 4_000
            conn.setRequestProperty("Accept", "text/plain")
            conn.setRequestProperty("Accept-Encoding", "identity")
            conn.setRequestProperty("Cache-Control", "no-cache")
            conn.setRequestProperty("User-Agent", "CoinSnug-Android-Update")
            check(conn.responseCode == 200)
            check(conn.contentType?.substringBefore(';')?.trim().equals("text/plain", true))
            check(conn.contentLengthLong in -1L..96L)
            val bytes = ByteArrayOutputStream(96)
            conn.inputStream.use { input ->
                val buffer = ByteArray(97)
                while (true) {
                    val count = input.read(buffer)
                    check(SystemClock.elapsedRealtime() < deadline)
                    if (count < 0) break
                    check(count > 0 && bytes.size() + count <= 96)
                    bytes.write(buffer, 0, count)
                }
            }
            check(conn.contentLengthLong == -1L || conn.contentLengthLong == bytes.size().toLong())
            return UpdatePolicy.directMinimum(bytes.toByteArray())
        } finally {
            conn.disconnect()
        }
    }
}
