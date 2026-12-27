package com.coinsnug.wallet

private fun integer(raw: Any?): Long? = when (raw) {
    is Int -> raw.toLong()
    is Long -> raw
    else -> null
}

private const val MAX_SATS = 2_100_000_000_000_000L
private const val RECENT = 128
private val tips = 840_000..9_999_999

private fun identifier(value: String) = value.length == 64 && value.any { it != '0' } &&
    value.all { it in '0'..'9' || it in 'a'..'f' }
private fun block(value: String) = value.startsWith("00000000") && identifier(value)

internal data class WatchOptions(
    val enabled: Boolean = false,
    val sent: Boolean = true,
    val received: Boolean = true,
    val amounts: Boolean = false,
    val confirmations: Int = 1
) {
    val valid get() = (sent || received) && confirmations in listOf(1, 3, 6)

    companion object {
        // The only upgrade from an existing BTC-only watch is a deliberate
        // "Enable all six assets" action. A normal settings edit never expands it.
        fun change(raw: Any?): Pair<WatchOptions, Boolean>? {
            if (raw !is Map<*, *>) return null
            val expand = raw.containsKey("expand")
            val settings = parse(if (expand) raw.filterKeys { it != "expand" } else raw) ?: return null
            if (expand && (!settings.enabled || raw["expand"] != true)) return null
            return settings to expand
        }

        fun parse(raw: Any?): WatchOptions? {
            val map = raw as? Map<*, *> ?: return null
            if (map.size != 5) return null
            val depth = integer(map["confirmations"]) ?: return null
            if (depth !in 1L..6L) return null
            return WatchOptions(
                map["enabled"] as? Boolean ?: return null,
                map["sent"] as? Boolean ?: return null,
                map["received"] as? Boolean ?: return null,
                map["amounts"] as? Boolean ?: return null,
                depth.toInt()
            ).takeIf { it.valid }
        }
    }
}

// Only confirmed rows from a freshly reconciled foreground observation.
// Reject duplicate IDs, conflicting block identities, and lossy numeric casts.
internal fun watchForeground(raw: Any?, tip: Int): WatchSnapshot? {
    val parts = raw as? List<*> ?: return null
    if (parts.size != 4 || tip !in tips || integer(parts[0]) != tip.toLong()) return null
    val hash = parts[1] as? String ?: return null
    val total = integer(parts[2]) ?: return null
    val items = parts[3] as? List<*> ?: return null
    if (!block(hash) || total !in 0L..4_294_967_295L || items.size.toLong() != minOf(2048L, total)) return null
    val seen = HashSet<String>()
    val hashes = hashMapOf(tip to hash)
    val heights = hashMapOf(hash to tip)
    val rows = ArrayList<WatchTransaction>(items.size)
    for (item in items) {
        val row = item as? List<*> ?: return null
        if (row.size != 4) return null
        val id = row[0] as? String ?: return null
        val h = integer(row[1]) ?: return null
        val b = row[2] as? String ?: return null
        val n = integer(row[3]) ?: return null
        if (!identifier(id) || !seen.add(id) || h !in 1L..tip.toLong() ||
            !block(b) || n !in -MAX_SATS..MAX_SATS) return null
        val height = h.toInt()
        if (hashes.getOrPut(height) { b } != b || heights.getOrPut(b) { height } != height) return null
        rows.add(WatchTransaction(id, height, b, n))
    }
    return WatchSnapshot(tip, hash, rows.sortedByDescending { it.height }, total)
}

internal data class WatchNotice(val title: String, val body: String) {
    companion object {
        fun make(rows: List<WatchTransaction>, amounts: Boolean): List<WatchNotice> {
            if (rows.size > 3) return listOf(WatchNotice("Bitcoin activity confirmed",
                "${rows.size} transactions confirmed. Unlock CoinSnug to view them."))
            return rows.map {
                val received = it.net > 0
                val title = if (received) "Bitcoin received" else "Payment confirmed"
                val body = if (amounts) {
                    val sats = kotlin.math.abs(it.net)
                    val fraction = (sats % 100_000_000L).toString().padStart(8, '0').trimEnd('0')
                    val value = (sats / 100_000_000L).toString() + if (fraction.isEmpty()) "" else ".$fraction"
                    if (received) "$value BTC received." else "$value BTC sent, including fees."
                } else if (received) "Your incoming transaction has been confirmed."
                else "Your Bitcoin payment has been confirmed."
                WatchNotice(title, body)
            }
        }
    }
}

// One inclusion-height checkpoint per direction. Missing history cannot
// silently advance it. No amounts or transaction bodies survive observation.
internal data class WatchProgress(
    val sentStart: Int = 0, val sentThrough: Int = 0,
    val receivedStart: Int = 0, val receivedThrough: Int = 0,
    val recent: List<String> = emptyList()
) {
    private fun validRange(start: Int, end: Int) =
        (start == 0 && end == 0) || (start in tips && end in tips && start <= end)
    val valid get() = validRange(sentStart, sentThrough) && validRange(receivedStart, receivedThrough) &&
        recent.size <= RECENT && recent.distinct().size == recent.size && recent.all(::identifier)

    fun ready(options: WatchOptions) = (!options.sent || sentThrough > 0) &&
        (!options.received || receivedThrough > 0)

    fun configure(old: WatchOptions, next: WatchOptions, tip: Int?): WatchProgress {
        require(next.valid && (tip == null || tip in tips))
        val keepSent = old.enabled && old.sent && next.sent
        val keepReceived = old.enabled && old.received && next.received
        val s = if (next.sent) tip ?: 0 else 0
        val r = if (next.received) tip ?: 0 else 0
        return copy(
            sentStart = if (keepSent) sentStart else s,
            sentThrough = if (keepSent) sentThrough else s,
            receivedStart = if (keepReceived) receivedStart else r,
            receivedThrough = if (keepReceived) receivedThrough else r
        )
    }

    fun observe(snapshot: WatchSnapshot, options: WatchOptions): Pair<WatchProgress, List<WatchNotice>>? {
        val height = snapshot.height
        if (!valid || !options.enabled || !options.valid || height !in tips) return null
        val threshold = height - options.confirmations + 1
        val sent = if (!options.sent || sentThrough == 0) height else sentThrough
        val received = if (!options.received || receivedThrough == 0) height else receivedThrough
        val start = minOf(sent, received)
        val rows = snapshot.transactions
        if (threshold > start && snapshot.total > rows.size.toLong() &&
            (rows.lastOrNull()?.height ?: Int.MAX_VALUE) > start) return null
        val fromSent = if (sentStart == 0) sent else sentStart
        val fromReceived = if (receivedStart == 0) received else receivedStart
        // Recheck replacement blocks within six heights while the deduplication
        // history is complete. Never look back across opt-in or re-enablement.
        val overlap = if (recent.size < RECENT) 6 else 0
        val seen = recent.toHashSet()
        val matches = rows.asReversed().filter { tx ->
            tx.height <= threshold && tx.txid !in seen && when {
                tx.net > 0 -> options.received && tx.height > maxOf(fromReceived, received - overlap)
                tx.net < 0 -> options.sent && tx.height > maxOf(fromSent, sent - overlap)
                else -> false
            }
        }
        val next = WatchProgress(
            if (options.sent) fromSent else 0, if (options.sent) maxOf(sent, threshold) else 0,
            if (options.received) fromReceived else 0, if (options.received) maxOf(received, threshold) else 0,
            (recent + matches.map { it.txid }).takeLast(RECENT)
        )
        return next to WatchNotice.make(matches, options.amounts)
    }
}
