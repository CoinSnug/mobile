package com.coinsnug.wallet

import java.math.BigInteger
import java.util.Base64

// Validate the same compact queue that NativeSession compares byte for byte.
// Never store signed transactions. A reservation survives every app restart
// until the exact predecessor is amended or settled.
internal object NativeHolds {
    private const val I64 = "9223372036854775807"
    private const val U64 = "18446744073709551615"
    private const val U32 = "4294967295"
    private const val U256 = "115792089237316195423570985008687907853269984665640564039457584007913129639935"
    private const val STANDARD = 66 + 4 * 78 + 19 + 10 + 6
    const val MAX_QUEUE = 64 * 901 - 1
    private val solId = Regex("[1-9A-HJ-NP-Za-km-z]{64,88}")
    private val solHash = Regex("[1-9A-HJ-NP-Za-km-z]{32,44}")
    private val xrpId = Regex("[0-9A-F]{64}")
    private val evmId = Regex("0x[0-9a-f]{64}")

    private fun number(text: String, max: String, positive: Boolean = false) {
        require(text.length in 1..max.length && text.all { it in '0'..'9' } &&
            (text[0] != '0' || (!positive && text.length == 1)) &&
            (text.length < max.length || text <= max))
    }

    private class Hold(val text: String, val core: String, val fields: List<String>,
                       val replacement: String? = null, val bid: Long = 0) {
        val legacy get() = fields.size != 7 && fields.size != 15
        val custom get() = fields.size == 15
    }

    private fun custom(symbol: String, f: List<String>, max: String) {
        val trust = f[7] == "L"
        require(symbol != "USDT" && (trust || f[7] == "T"))
        val tokenMax = when (symbol) {
            "XRP" -> "9".repeat(192)
            "SOL" -> U64
            else -> max
        }
        if (trust) require(symbol == "XRP" && f[1] == "-" && f[8] == f[12] && f[13] == "-")
        else number(f[1], tokenMax)
        number(f[2], max)
        number(f[4], tokenMax, true)
        number(f[11], "255")
        number(f[14], I64)
        require(symbol == "XRP" || f[13] == "-")
        require(symbol == "SOL" || trust || f[14] == "0")
        val currency = Base64.getDecoder().decode(f[9])
        require(Base64.getEncoder().encodeToString(currency) == f[9] && currency.all { it.toInt() >= 0 })
        val code = String(currency, Charsets.US_ASCII)
        val network = symbol.lowercase()
        TokenFields.identity(network, f[8], code, f[10])
        // Recipient validation uses the same Ethereum address format without
        // treating the built-in USDT contract as a second watched token.
        TokenFields.identity(if (network == "eth") "bnb" else network, f[12], code, f[10])
        if (symbol == "XRP") {
            require(f[11] == "96" && f[4].length >= 16 && f[4].drop(16).all { it == '0' })
            if (f[13] != "-") number(f[13], U32)
        }
    }

    private fun parse(symbol: String, text: String): Hold {
        require(text.length in 1..900 && text.all { it.code in 33..126 })
        val core = text.substringBefore('~')
        val f = core.split(':', limit = 16)
        val id = when (symbol) {
            "ETH", "BNB", "USDT" -> evmId
            "SOL" -> solId
            "XRP" -> xrpId
            else -> throw IllegalArgumentException()
        }
        require(id.matches(f.first()))
        val max = if (id === evmId) U256 else I64
        if (f.size == 15) {
            custom(symbol, f, max)
        } else {
            require(core.length <= STANDARD)
            if (f.size != 1) number(f[1], max)
            if (f.size == 1 || f.size == (if (symbol == "USDT") 3 else 2)) {
                require(core == text)
                if (f.size == 3) number(f[2], max)
                return Hold(text, core, f)
            }
            require(f.size == 7)
            if (symbol == "USDT") number(f[2], max) else require(f[2] == "-")
            number(f[4], max, true)
        }
        number(f[5], max, true)
        number(f[6], U32, true)
        when (symbol) {
            "SOL" -> {
                require(f[3] == "-")
                val cap = (if (f.size == 15) f[2] else f[1]).toLong()
                val cost = (if (f.size == 15) f[14] else f[4]).toLong()
                val fee = f[5].toLong()
                require(cost <= Long.MAX_VALUE - fee && cap <= Long.MAX_VALUE - fee - cost)
            }
            "XRP" -> number(f[3], U32, true)
            else -> number(f[3], I64)
        }
        if (core != text) {
            val suffix = text.substringAfter('~').split(':', limit = 4)
            when (symbol) {
                "SOL" -> {
                    require(suffix.size == 3 && suffix[0] == "S" && solHash.matches(suffix[2]))
                    number(suffix[1], I64, true)
                }
                "XRP" -> {
                    require(suffix.size == 2 && suffix[0] == "X")
                    number(suffix[1], U32, true)
                }
                else -> {
                    require(suffix.size == 3 && suffix[0] == "R" && id.matches(suffix[1]) && suffix[1] != f[0])
                    number(suffix[2], if (symbol == "BNB") "10000000000" else "300000000000", true)
                    return Hold(text, core, f, suffix[1], suffix[2].toLong())
                }
            }
        }
        return Hold(text, core, f)
    }

    private fun queue(symbol: String, value: String): List<Hold> {
        if (value.isEmpty()) return emptyList()
        require(value.length <= MAX_QUEUE)
        val rows = value.split('|', limit = 65)
        require(rows.size <= 64)
        val holds = rows.map { parse(symbol, it) }
        if (symbol == "USDT") require(holds.sumOf { it.core.length + 1 } <= 64 * (STANDARD + 1))
        return holds
    }

    fun validate(saved: Map<String, String>) {
        require(saved.size <= 5)
        val network = HashMap<String, MutableList<Hold>>()
        for ((symbol, raw) in saved) {
            require(raw.isNotEmpty())
            network.getOrPut(if (symbol == "USDT") "ETH" else symbol) { ArrayList() }.addAll(queue(symbol, raw))
        }
        for (rows in network.values) {
            val ids = HashSet<String>()
            val nonces = HashSet<String>()
            for (row in rows) {
                require(ids.add(row.fields[0]) && (row.replacement == null || ids.add(row.replacement)))
                if (row.legacy) require(rows.size == 1)
                else if (row.fields[3] != "-") require(nonces.add(row.fields[3]))
            }
        }
    }

    // A later Solana transfer may settle before an earlier one. Only the
    // earlier caps can change, by the same fee or fee + actual spend.
    private fun adjusted(earlier: Hold, removed: Hold, success: Boolean): String {
        require(!earlier.legacy && !removed.legacy)
        val f = earlier.fields.toMutableList()
        val s = removed.fields
        val charge = s[5].toLong() + (if (success) s[if (removed.custom) 14 else 4].toLong() else 0L)
        val gas = if (earlier.custom) 2 else 1
        f[gas] = (f[gas].toLong() - charge).coerceAtLeast(0L).toString()
        if (success && removed.custom && earlier.custom && f[8] == s[8]) {
            f[1] = (BigInteger(f[1]) - BigInteger(s[4])).max(BigInteger.ZERO).toString()
        }
        return f.joinToString(":") + earlier.text.drop(earlier.core.length)
    }

    // Single-row compare-and-swap. A preflight undo reverses only a valid
    // cancellation marker increase. It cannot add/remove reservations.
    fun change(symbol: String, old: String, next: String, undo: Boolean) {
        val before = queue(symbol, if (undo) next else old)
        val after = queue(symbol, if (undo) old else next)
        require(!undo || before.size == after.size)
        when (after.size - before.size) {
            1 -> require(after.last().replacement == null && before.indices.all { before[it].text == after[it].text })
            0 -> {
                require(symbol == "ETH" || symbol == "BNB" || symbol == "USDT")
                val index = before.indices.singleOrNull { before[it].text != after[it].text }
                require(index != null)
                val a = before[index]
                val b = after[index]
                require(a.core == b.core && b.replacement != null && b.replacement != a.replacement && b.bid > a.bid)
            }
            -1 -> {
                var i = after.size
                while (i > 0 && before[i].text == after[i - 1].text) --i
                if ((0 until i).all { before[it].text == after[it].text }) return
                require(symbol == "SOL" && listOf(true, false).any { success ->
                    (0 until i).all { adjusted(before[it], before[i], success) == after[it].text }
                })
            }
            else -> throw IllegalArgumentException()
        }
    }
}
