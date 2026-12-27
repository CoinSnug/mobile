package com.coinsnug.wallet

import java.math.BigInteger

/** Only public, read-only observations. Amounts remain exact base-unit strings
 * over the platform channel, including gas and sub-cent token transfers. */
internal data class ChainRow(
    val asset: String, val id: String, val time: Long, val height: Long,
    val delta: String, val fee: String, val peer: String?, val failed: Boolean,
    val tag: Long? = null, val nonce: Long? = null
) {
    fun wire(): Map<String, Any?> = buildMap {
        put("asset", asset); put("id", id); put("time", time); put("height", height)
        put("delta", delta); put("fee", fee); put("peer", peer); put("failed", failed)
        tag?.let { put("tag", it) }
        nonce?.let { put("nonce", it) }
    }

    // A SOL fee payer may receive a transfer smaller than the fee they paid.
    fun alertAmount(): String {
        if (asset != "SOL" || fee == "0") return delta
        val net = delta.toBigInteger()
        val paid = fee.toBigInteger()
        require(paid.signum() > 0 && paid.bitLength() <= 64 && paid.toString() == fee)
        require(net.abs().bitLength() <= 64 && net.toString() == delta)
        if (net < -paid) return delta
        return (net + paid).also { require(it.bitLength() <= 64) }.toString()
    }

    fun notice(show: Boolean): WatchNotice {
        val value = alertAmount()
        val incoming = !value.startsWith('-')
        val title = if (incoming) "$asset received" else "$asset payment confirmed"
        if (!show) return WatchNotice(title, if (incoming) "Your incoming transaction has been confirmed."
            else "Your payment has been confirmed.")
        val scale = when (asset) {
            "ETH", "BNB" -> 18
            "SOL" -> 9
            "USDT", "XRP" -> 6
            else -> error("Unknown asset")
        }
        val formatted = BigInteger(value).abs().toBigDecimal(scale).stripTrailingZeros().toPlainString()
        val action = if (incoming) "received." else if (asset == "USDT") "sent." else "sent, including fees."
        return WatchNotice(title, "$formatted $asset $action")
    }
}

internal data class ChainPage(val tip: Long, val rows: List<ChainRow>, val next: String?,
                              val complete: Boolean, val older: String? = null) {
    fun wire(): Map<String, Any?> = buildMap {
        put("tip", tip); put("rows", rows.map { it.wire() })
        put("next", next); put("complete", complete)
        older?.let { put("older", it) }
    }
}

internal data class WatchAccounts(
    val addresses: Map<String, String>,
    val progress: Map<String, ChainProgress> = networks.associateWith { ChainProgress() }
) {
    companion object {
        val networks = listOf("ETH", "BNB", "SOL", "XRP")
        private val evm = Regex("0x[a-fA-F0-9]{40}")
        private val sol = Regex("[1-9A-HJ-NP-Za-km-z]{32,44}")
        private val xrp = Regex("r[1-9A-HJ-NP-Za-km-z]{24,34}")

        fun valid(network: String, address: String): Boolean = address.length <= 44 && when (network) {
            "ETH", "BNB" -> evm.matches(address)
            "SOL" -> sol.matches(address)
            "XRP" -> xrp.matches(address)
            else -> false
        }

        fun parse(raw: Any?): Map<String, String>? {
            if (raw !is Map<*, *> || raw.size != networks.size || raw["ETH"] != raw["BNB"]) return null
            return networks.associateWith { chain ->
                val value = raw[chain] as? String ?: return null
                if (!valid(chain, value)) return null
                value
            }
        }

        fun request(raw: Any?, accounts: Map<String, String>): Triple<String, String, String?> {
            require(raw is List<*> && raw.size == 3)
            val key = raw[0] as String
            val address = raw[1] as String
            val cursor = raw[2] as String?
            require(key in networks && accounts[key] == address)
            require(cursor == null || cursor.toByteArray().size in 1..8192)
            return Triple(key, address, cursor)
        }
    }

    init {
        require(parse(addresses) != null && progress.size == networks.size &&
            networks.all { progress[it]?.valid(it) == true })
    }

    fun configure(previous: WatchOptions, options: WatchOptions) =
        copy(progress = progress.mapValues { it.value.configure(previous, options) })
}

/** Track a finalized inclusion height per direction. Retain a short overlap for
 * delayed indexes, plus deduplication keys, never balances or counterparties. */
internal data class ChainProgress(
    val sent: Long = 0, val received: Long = 0,
    val sentFloor: Long = 0, val receivedFloor: Long = 0,
    val recent: List<String> = emptyList(),
    val cursor: String? = null, val target: Long = 0
) {
    companion object {
        private val reference = Regex("[A-Za-z0-9.:-]{1,96}")
        private val nonzero = Regex("-?[1-9][0-9]{0,77}")
        private val overlaps = mapOf("ETH" to 16, "BNB" to 256, "SOL" to 384, "XRP" to 48)
        private fun safe(network: String, value: String): Boolean {
            if (!reference.matches(value)) return false
            if (network != "BNB") return true
            val stamp = value.substringAfter("BNB.", "").toLongOrNull() ?: return false
            return stamp in 1..4294967295L && value == "BNB.$stamp"
        }
    }

    fun valid(network: String) = sentFloor in 0..sent && receivedFloor in 0..received &&
        recent.size <= 8 && recent.distinct().size == recent.size && recent.all { reference.matches(it) } &&
        if (cursor == null) target == 0L else target > 0 && safe(network, cursor)

    fun ready(options: WatchOptions) = (!options.sent || sent > 0) && (!options.received || received > 0)

    fun configure(old: WatchOptions, options: WatchOptions): ChainProgress {
        val s = old.enabled && old.sent && options.sent && sent > 0
        val r = old.enabled && old.received && options.received && received > 0
        if (!s && !r) return ChainProgress()
        return copy(sent = if (s) sent else 0, sentFloor = if (s) sentFloor else 0,
            received = if (r) received else 0, receivedFloor = if (r) receivedFloor else 0)
    }

    private fun covered(tip: Long, rows: List<ChainRow>, next: String?, options: WatchOptions): Boolean {
        val start = listOfNotNull(sent.takeIf { options.sent && it > 0 },
            received.takeIf { options.received && it > 0 }).minOrNull() ?: return true
        return next == null || tip - options.confirmations + 1 <= start || rows.any { it.height <= start }
    }

    fun scan(network: String, address: String, options: WatchOptions, read: (String?) -> ChainPage): ChainPage {
        require(valid(network) && options.enabled && options.valid)
        var marker = cursor
        var next = if (cursor != null && network == "BNB") "$cursor.${address.lowercase()}.0.0.0" else cursor
        val visited = mutableSetOf<String>()
        cursor?.let { visited.add(it) }
        val rows = mutableListOf<ChainRow>()
        var tip = 0L
        var complete = true
        repeat(3) {
            val page = read(next)
            require((page.complete || network == "BNB") && page.tip > 0 && page.tip >= tip)
            if (tip == 0L) tip = page.tip
            complete = complete && page.complete
            rows.addAll(page.rows)
            if (covered(tip, rows, page.next, options)) return ChainPage(tip, rows, null, complete)
            val raw = requireNotNull(page.next)
            next = raw
            // Never persist the running BNB change and outgoing count in a continuation.
            val key = if (network == "BNB") {
                val fields = raw.split('.')
                require(fields.size == 6 && fields[0] == network)
                "BNB.${fields[1]}"
            } else raw
            require(safe(network, key) && visited.add(key))
            marker = key
        }
        return ChainPage(tip, rows, marker, complete)
    }

    fun observe(page: ChainPage, network: String, options: WatchOptions,
                canResume: Boolean = false): Pair<ChainProgress, List<WatchNotice>> {
        require(options.enabled && options.valid && valid(network) && network in WatchAccounts.networks)
        require((page.complete || network == "BNB") && page.tip > 0 && page.tip >= maxOf(sent, received))
        val eligible = page.tip - options.confirmations + 1
        val threshold = if (cursor == null) eligible else target
        require(threshold <= eligible)
        val more = !covered(page.tip, page.rows, page.next, options)
        if (more) require(canResume && page.next != null && page.next != cursor && safe(network, page.next))
        var sFloor = if (sent == 0L && options.sent) page.tip else sentFloor
        var rFloor = if (received == 0L && options.received) page.tip else receivedFloor
        var s = maxOf(sent, sFloor)
        var r = maxOf(received, rFloor)
        val seen = recent.toMutableSet()
        val matches = mutableListOf<ChainRow>()
        for (row in page.rows) {
            val key = "${row.asset}:${row.id}"
            require(row.height > 0 && (row.asset == network || (network == "ETH" && row.asset == "USDT")) &&
                row.id.isNotEmpty() && reference.matches(key))
            if (row.failed || row.height > threshold) continue
            val amount = row.alertAmount()
            if (amount == "0") continue
            require(nonzero.matches(amount))
            val outgoing = amount.startsWith('-')
            if (outgoing && row.asset != "USDT" && amount.drop(1) == row.fee) continue
            val due = if (outgoing) options.sent && row.height > sFloor else options.received && row.height > rFloor
            if (due && seen.add(key)) matches.add(row)
        }
        val next = if (more) {
            copy(sent = s, received = r, sentFloor = sFloor, receivedFloor = rFloor, cursor = page.next, target = threshold)
        } else {
            if (options.sent) s = maxOf(s, threshold)
            if (options.received) r = maxOf(r, threshold)
            if (cursor != null || seen.size > 8) ChainProgress(s, r, s, r)
            else {
                val overlap = overlaps.getValue(network)
                sFloor = maxOf(sFloor, s - overlap)
                rFloor = maxOf(rFloor, r - overlap)
                ChainProgress(s, r, sFloor, rFloor, seen.toList())
            }
        }
        val notices = if (matches.size > 3) listOf(WatchNotice("Payments confirmed",
            "${matches.size} transactions confirmed. Unlock CoinSnug to view them."))
        else matches.asReversed().map { it.notice(options.amounts) }
        return next to notices
    }
}
