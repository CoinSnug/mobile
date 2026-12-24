package com.coinsnug.wallet

// A new identity for each Android approval that opens the wallet. Closing a
// visit invalidates queued replies, even on an immediate reopen of the same
// address. Never retain the recovery material or any payment here.
internal class AndroidSession {
    internal class Visit {
        val store = StoreGrant()
        @Volatile private var owner: String? = null
        val bound get() = owner != null

        // Calls are ordered by the local channel's serial background queue.
        // The first addressed pending read binds this visit, as on iPhone.
        fun allows(method: String, argument: Any?): Boolean {
            if (method == "pending") {
                val address = argument as? String ?: return false
                if (!WalletRecords.owner(address)) return false
                if (owner == null) owner = address
                return owner == address
            }
            val current = owner ?: return false
            return when (method) {
                "readBalance", "readFolio" -> argument == current
                "writeBalance", "writeFolio", "replacePending" ->
                    (argument as? List<*>)?.firstOrNull() == current
                "preferences", "checkForUpdate", "allowUnlisted", "openUpdate" -> argument == null
                "setPreferences" -> options(argument) != null
                "pendingRate" -> validID(argument)
                else -> false
            }
        }
    }

    @Volatile var visit: Visit? = null
        private set
    val unlocked get() = visit?.bound == true

    fun permitsPayment(expected: Visit?, now: Long) =
        expected != null && visit === expected && expected.bound && expected.store.permitsPayment(now)

    fun opened() { visit = Visit() }
    fun close() { visit = null }

    companion object {
        private val hex = Regex("[0-9a-f]{64}")

        fun validID(raw: Any?) = raw is String && raw.length == 64 &&
            hex.matches(raw) && raw.any { it != '0' }

        fun integer(raw: Any?) = when (raw) {
            is Long -> raw
            is Int -> raw.toLong()
            else -> null
        }

        fun options(raw: Any?) = integer(raw)?.takeIf { it in 0L..63L }?.toInt()

        // A transaction ID or no argument. No caller-controlled URL or query.
        fun link(method: String, value: Any?): String? = when {
            method == "openWebsite" && value == null -> "https://coinsnug.com"
            method == "openTransaction" && validID(value) -> "https://mempool.space/tx/$value"
            else -> null
        }
    }
}
