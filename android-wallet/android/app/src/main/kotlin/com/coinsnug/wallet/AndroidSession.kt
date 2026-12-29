package com.coinsnug.wallet

// A new identity for each Android approval that opens the wallet. Closing a
// visit invalidates queued replies, even on an immediate reopen of the same
// address. Never retain the recovery material or any payment here.
internal class AndroidSession {
    internal class Visit {
        val store = StoreGrant()
        @Volatile private var owner: String? = null
        val bound get() = owner != null
        val address get() = owner
        @Volatile private var tip: Pair<Int, Long>? = null
        fun clearTip() { tip = null }
        fun setTip(height: Int, now: Long) {
            require(bound && height in 840_000..9_999_999)
            tip = height to now
        }
        fun recentTip(now: Long): Int? = tip?.takeIf { now - it.second in 0L until 90_000L }?.first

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
                "readBalance", "readFolio", "readBitcoinReturns", "readNativeHolds",
                "readTokens", "readActivity" -> argument == current
                "writeActivity", "writeTokens" -> (argument as? Map<*, *>)?.get("owner") == current
                "writeBalance", "writeFolio", "replacePending", "replaceNativeHold", "markBitcoinReturn" ->
                    (argument as? List<*>)?.firstOrNull() == current
                "preferences", "checkForUpdate", "allowUnlisted", "openUpdate" -> argument == null
                "notificationSettings", "openNotificationSettings" -> argument == null
                "setNotificationSettings" -> argument is Map<*, *>
                "setPreferences" -> options(argument) != null
                "pendingRate" -> validID(argument)
                else -> false
            }
        }
    }

    @Volatile var visit: Visit? = null
        private set
    val unlocked get() = visit?.bound == true

    // Review is local. Allow only the same unlocked owner, including when offline.
    fun permitsBackupReview(expected: Visit?) =
        expected != null && visit === expected && expected.bound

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

        fun options(raw: Any?) = integer(raw)?.takeIf { it in 0L..191L }?.toInt()

        // Keep the six legacy flags intact when reading pre-currency installs.
        fun display(flags: Int, currency: Int): Int {
            val low = flags.takeIf { it in 0..63 } ?: 1
            return low or ((currency.takeIf { it in 0..2 } ?: 0) shl 6)
        }

        // A transaction ID or no argument. No caller-controlled URL or query.
        fun link(method: String, value: Any?): String? = when {
            method == "openWebsite" && value == null -> "https://coinsnug.com"
            method == "openTransaction" && validID(value) -> "https://mempool.space/tx/$value"
            method == "openReceipt" && value is List<*> && value.size == 2 ->
                receipt(value[0], value[1] as? String)
            else -> null
        }

        private val solId = Regex("[1-9A-HJ-NP-Za-km-z]{64,88}")
        private val xrpId = Regex("[0-9A-F]{64}")

        private fun receipt(asset: Any?, id: String?): String? {
            if (id == null) return null
            val host = when (asset) {
                "BTC" -> if (validID(id)) "mempool.space" else return null
                "ETH", "BNB", "USDT" -> {
                    if (id.length != 66 || !id.startsWith("0x") || !validID(id.drop(2))) return null
                    if (asset == "BNB") "bscscan.com" else "etherscan.io"
                }
                "SOL" -> if (solId.matches(id) && id.any { it != '1' }) "explorer.solana.com" else return null
                "XRP" -> if (xrpId.matches(id) && id.any { it != '0' }) "xrpscan.com" else return null
                else -> return null
            }
            return "https://$host/tx/$id"
        }
    }
}
