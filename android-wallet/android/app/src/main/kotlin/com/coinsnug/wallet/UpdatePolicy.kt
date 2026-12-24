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

    // Null installer metadata is consistent with adb but is not proof of it.
    // Only a separately opted-in local review APK can ever take this path.
    fun localReview(enabled: Boolean, minimum: Int, installer: String?, initiator: String?,
                    unspecifiedSource: Boolean, updateOwner: String?, systemApp: Boolean): Boolean {
        fun shellOrAbsent(name: String?) = name == null || name == "com.android.shell"
        return enabled && minimum == 0 && shellOrAbsent(installer) && shellOrAbsent(initiator) &&
            unspecifiedSource && updateOwner == null && !systemApp
    }

    // A null offered version denotes Play's explicit UPDATE_NOT_AVAILABLE.
    // Unknown, failed or timed-out checks must never call this method.
    fun playMinimum(installed: Int, previous: Int, packageName: String?, offered: Int?): Int {
        require(installed > 0 && previous >= 0 && packageName == PACKAGE)
        require(offered == null || offered > installed)
        return maxOf(previous, offered ?: installed)
    }
}
