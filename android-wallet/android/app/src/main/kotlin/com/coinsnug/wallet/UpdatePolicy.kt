package com.coinsnug.wallet

internal enum class StoreStatus(val wire: String) {
    OK("ok"), REQUIRED("required"), UNAVAILABLE("unavailable"), UNLISTED("unlisted")
}

/** Store freshness never substitutes for per-payment device authentication.
 * The visit owns this state. Never persist a grant across locks or reboots. */
internal class StoreGrant {
    private var state = StoreStatus.UNAVAILABLE
    private var issued = 0L

    @Synchronized fun record(status: StoreStatus, now: Long) {
        state = status
        issued = now
    }

    @Synchronized fun allowUnlisted(now: Long): Boolean {
        if (state != StoreStatus.UNLISTED) return false
        val timely = now >= issued && now - issued < 60_000L
        record(if (timely) StoreStatus.OK else StoreStatus.UNAVAILABLE, now)
        return timely
    }

    @Synchronized fun permitsPayment(now: Long) =
        state == StoreStatus.OK && now >= issued && now - issued < 900_000L

    @Synchronized fun needsUpdate() = state == StoreStatus.REQUIRED
}

internal object UpdatePolicy {
    const val PACKAGE = "com.coinsnug.wallet.bitcoin"
    const val STORE = "com.android.vending"
    const val URL = "https://play.google.com/store/apps/details?id=$PACKAGE"

    // Android 13+ can describe an adb install as OTHER. That value alone
    // says nothing about who installed the app. Require the OS-reported
    // initiating package to be the shell in that case.
    enum class Source { UNSPECIFIED, OTHER, EXTERNAL }
    private const val SHELL = "com.android.shell"

    fun localReview(enabled: Boolean, minimum: Int, installer: String?, initiator: String?,
                    source: Source, updateOwner: String?, systemApp: Boolean): Boolean {
        if (!enabled || minimum != 0 || updateOwner != null || systemApp) return false
        if (installer != null && installer != SHELL) return false
        return when (source) {
            // Preserve pre-API 33 behaviour when the OS supplies no source.
            Source.UNSPECIFIED -> initiator == null || initiator == SHELL
            Source.OTHER -> initiator == SHELL
            Source.EXTERNAL -> false
        }
    }

    // Single canonical ASCII record. Never accept a redirect, URL, script
    // or version for another product as a distribution decision.
    fun directMinimum(bytes: ByteArray): Int {
        require(bytes.size in 1..96)
        val line = bytes.toString(Charsets.US_ASCII)
        val prefix = "coinsnug-android-direct-v1 $PACKAGE "
        require(line.startsWith(prefix) && line.endsWith("\n"))
        val code = line.substring(prefix.length, line.length - 1)
        require(code.matches(Regex("[1-9][0-9]{0,9}")))
        return code.toInt().also { require(it in 1..2_100_000_000) }
    }

    // A null offered version denotes Play's explicit UPDATE_NOT_AVAILABLE.
    // Unknown, failed or timed-out checks must never call this method.
    fun playMinimum(installed: Int, previous: Int, packageName: String?, offered: Int?): Int {
        require(installed > 0 && previous >= 0 && packageName == PACKAGE)
        require(offered == null || offered > installed)
        return maxOf(previous, offered ?: installed)
    }
}
