package com.coinsnug.wallet

import java.io.ByteArrayOutputStream
import java.net.URL
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import javax.net.ssl.HttpsURLConnection
import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener

// Public, confirmed observations for alerts only. The net delta includes fees and change.
internal data class WatchTransaction(val txid: String, val height: Int, val hash: String, val net: Long)
internal data class WatchSnapshot(
    val height: Int, val hash: String, val transactions: List<WatchTransaction>, val total: Long
)

private const val MONEY_LIMIT = 2_100_000_000_000_000L
private const val UINT_MAX = 4_294_967_295L
private const val GENESIS = "000000000019d6689c085ae165831e934ff763ae46a2a6c172b3f1b60a8ce26f"
private val zero = "0".repeat(64)
private fun hex(text: String) = text.all { it in '0'..'9' || it in 'a'..'f' }
private fun validId(text: String) = text.length == 64 && text != zero && hex(text)
private fun validBlock(text: String) = validId(text) && text.startsWith("00000000") && text != GENESIS

// Only CoinSnug's lowercase mainnet P2WPKH addresses. Check BIP 173 before
// sending an address and derive the exact script to match against each output.
private fun watchScript(address: String): String? {
    if (address.length != 42 || !address.startsWith("bc1q")) return null
    val alphabet = "qpzry9x8gf2tvdw0s3jn54khce6mua7l"
    val symbols = address.drop(3).map { alphabet.indexOf(it) }
    if (-1 in symbols) return null
    val generators = intArrayOf(0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3)
    var check = 1
    for (symbol in listOf(3, 3, 0, 2, 3) + symbols) {
        val top = check ushr 25
        check = ((check and 0x1ffffff) shl 5) xor symbol
        for (i in generators.indices) if (top and (1 shl i) != 0) check = check xor generators[i]
    }
    if (check != 1) return null
    return buildString {
        append("0014")
        var rest = 0
        var bits = 0
        for (symbol in symbols.drop(1).dropLast(6)) {
            rest = (rest shl 5) or symbol
            bits += 5
            if (bits >= 8) {
                bits -= 8
                append((rest ushr bits).toString(16).padStart(2, '0'))
                rest = rest and ((1 shl bits) - 1)
            }
        }
    }
}

private data class Stats(val total: Long, val funded: Long, val spent: Long, val paidIn: Long, val paidOut: Long)
private data class Status(val height: Int, val hash: String, val time: Long)
private data class Output(val value: Long, val script: String)
private data class Outpoint(val txid: String, val index: Long)
private data class Input(val point: Outpoint, val coinbase: Boolean, val prevout: Output?)
private data class Record(
    val txid: String, val fee: Long, val status: Status, val inputs: List<Input>, val outputs: List<Output>
)

// Refuse deeply nested or excessively fragmented data before JSONTokener
// allocates objects. Only accept actual integers, never coerced strings or floats.
internal fun watchJson(bytes: ByteArray): Any {
    val text = Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString()
    var depth = 0
    var budget = 500_000
    var quoted = false
    var escaped = false
    for (c in text) {
        if (quoted) {
            require(c >= ' ')
            if (escaped) escaped = false
            else if (c == '\\') escaped = true
            else if (c == '"') quoted = false
        } else when (c) {
            '"' -> quoted = true
            '{', '[' -> require(++depth <= 16 && --budget >= 0)
            '}', ']' -> require(--depth >= 0)
            ',', ':' -> require(--budget >= 0)
            in '0'..'9', '-', '+', '.', 'e', 'E', 't', 'r', 'u', 'f', 'a', 'l', 's', 'n',
            ' ', '\n', '\r', '\t' -> Unit
            else -> error("Invalid JSON")
        }
    }
    require(depth == 0 && !quoted)
    val parser = JSONTokener(text)
    val value = parser.nextValue()
    require(parser.nextClean() == '\u0000')
    return value
}

private fun JSONObject.amount(name: String, max: Long = MONEY_LIMIT): Long {
    val number = get(name)
    require(number is Int || number is Long)
    return (number as Number).toLong().also { require(it in 0..max) }
}

// Both public sources must agree at every step. A single bad response
// invalidates the observation. The network-free scan also accepts test fixtures.
internal class WatchScan(
    private val address: String,
    private val fetch: (path: String, limit: Int) -> Pair<ByteArray, ByteArray>
) {
    private val script = requireNotNull(watchScript(address))
    private var height = 0
    private var hash = ""
    private val rows = mutableListOf<WatchTransaction>()
    private val blocks = mutableMapOf<Int, Status>()
    private val seen = mutableSetOf<String>()
    private val received = mutableMapOf<Outpoint, Long>()
    private val consumed = mutableMapOf<Outpoint, Long>()
    private val spentAt = mutableMapOf<Outpoint, Int>()

    private fun <T> pair(path: String, limit: Int, parse: (ByteArray) -> T): Pair<T, T> {
        val (first, second) = fetch(path, limit)
        require(first.size <= limit && second.size <= limit)
        return parse(first) to parse(second)
    }

    private fun plain(path: String): String {
        val (left, right) = pair(path, 66) {
            val raw = it.toString(Charsets.US_ASCII)
            if (raw.endsWith("\r\n")) raw.dropLast(2) else raw.removeSuffix("\n")
        }
        require(left == right)
        return left
    }

    private fun summary(): Stats {
        val (left, right) = pair("address/$address", 8192) {
            val obj = watchJson(it) as JSONObject
            require(obj.get("address") == address)
            val stats = obj.getJSONObject("chain_stats")
            Stats(stats.amount("tx_count", UINT_MAX), stats.amount("funded_txo_count", UINT_MAX),
                stats.amount("spent_txo_count", UINT_MAX), stats.amount("funded_txo_sum", Long.MAX_VALUE),
                stats.amount("spent_txo_sum", Long.MAX_VALUE))
        }
        require(left == right && left.funded >= left.spent && left.paidIn - left.paidOut in 0..MONEY_LIMIT)
        require(left.total <= left.funded + left.spent)
        require(left.total != 0L || (left.funded == 0L && left.paidIn == 0L))
        return left
    }

    fun scan(): WatchSnapshot {
        require(plain("block-height/0") == GENESIS)
        val value = plain("blocks/tip/height")
        height = value.toInt()
        require(height in 840_000..9_999_999 && height.toString() == value)
        hash = plain("block-height/$height")
        require(validBlock(hash))
        val stats = summary()
        var cursor = ""
        while (rows.size < stats.total && rows.size < 50) {
            val remaining = stats.total - rows.size
            val (left, right) = pair("address/$address/txs/chain$cursor", 4 * 1024 * 1024) { page(it, remaining) }
            // Same-block order may differ. Require a common cursor if we advance.
            require(left.sortedBy { it.txid } == right.sortedBy { it.txid })
            left.forEach(::record)
            if (rows.size < stats.total && rows.size < 50) {
                require(left.last().txid == right.last().txid)
                cursor = "/" + left.last().txid
            }
        }
        verifyTotals(stats)
        if (rows.size > 25) require(summary() == stats)
        require(plain("blocks/tip/hash") == hash)
        val ordered = rows.sortedWith(compareByDescending<WatchTransaction> { it.height }.thenBy { it.txid })
        return WatchSnapshot(height, hash, ordered, stats.total)
    }

    private fun output(obj: JSONObject): Output {
        val key = obj.get("scriptpubkey") as String
        require(key.length <= 2_000_000 && key.length % 2 == 0 && hex(key))
        // Validate optional labels independently. Only scripts and values
        // participate in provider equality and identify the wallet's outputs.
        if (!obj.isNull("scriptpubkey_address")) {
            val label = obj.get("scriptpubkey_address") as String
            require(label.toByteArray().size <= 128 && (label == address) == (key == script))
        }
        return Output(obj.amount("value"), key)
    }

    private fun page(data: ByteArray, remaining: Long): List<Record> {
        val items = watchJson(data) as JSONArray
        require(items.length().toLong() in listOf(minOf(25L, remaining), minOf(50L, remaining)))
        var ceiling = rows.lastOrNull()?.height ?: height
        val unique = mutableSetOf<String>()
        val page = ArrayList<Record>(25)
        for (i in 0 until items.length()) {
            val tx = items.getJSONObject(i)
            val id = tx.get("txid") as String
            require(validId(id) && id !in seen && unique.add(id))
            val state = tx.getJSONObject("status")
            val h = state.amount("block_height", ceiling.toLong()).toInt()
            val block = state.get("block_hash") as String
            val time = state.amount("block_time", UINT_MAX)
            require(state.get("confirmed") == true && h > 0 && time >= 1_231_006_505L)
            require(validBlock(block) && (h == height) == (block == hash))
            ceiling = h
            val vin = tx.getJSONArray("vin")
            val vout = tx.getJSONArray("vout")
            require(vin.length() in 1..25_000 && vout.length() in 1..112_000)
            val inputs = List(vin.length()) { index ->
                val input = vin.getJSONObject(index)
                val point = Outpoint(input.get("txid") as String, input.amount("vout", UINT_MAX))
                val prevout = if (input.isNull("prevout")) null else output(input.getJSONObject("prevout"))
                Input(point, input.get("is_coinbase") as Boolean, prevout)
            }
            val outputs = List(vout.length()) { output(vout.getJSONObject(it)) }
            val fee = tx.amount("fee")
            // Advance by 25 even when a provider returned 50.
            if (i < 25) page.add(Record(id, fee, Status(h, block, time), inputs, outputs))
        }
        return page
    }

    private fun record(item: Record) {
        val state = item.status
        val h = state.height
        require(seen.add(item.txid) && blocks.getOrPut(h) { state } == state)
        require(blocks.none { (other, value) -> other != h && value.hash == state.hash })
        var inputValue = 0L
        var outputValue = 0L
        var delta = 0L
        var involved = false
        val prevouts = mutableSetOf<Outpoint>()
        for (input in item.inputs) {
            val key = input.point
            if (input.coinbase) {
                require(item.inputs.size == 1 && item.fee == 0L && input.prevout == null)
                require(key.txid == zero && key.index == UINT_MAX)
                continue
            }
            require(validId(key.txid) && key.txid != item.txid && key.index < 112_000 && prevouts.add(key))
            val output = requireNotNull(input.prevout)
            inputValue += output.value
            require(inputValue <= MONEY_LIMIT)
            if (output.script == script) {
                require(consumed.put(key, output.value) == null)
                spentAt[key] = h
                delta -= output.value
                involved = true
            }
        }
        for ((index, output) in item.outputs.withIndex()) {
            outputValue += output.value
            require(outputValue <= MONEY_LIMIT)
            if (output.script == script) {
                received[Outpoint(item.txid, index.toLong())] = output.value
                delta += output.value
                involved = true
            }
        }
        require(involved && (item.inputs.first().coinbase || inputValue - outputValue == item.fee))
        rows.add(WatchTransaction(item.txid, h, state.hash, delta))
    }

    private fun verifyTotals(stats: Stats) {
        val full = rows.size.toLong() == stats.total
        val heights = rows.associate { it.txid to it.height }
        for ((key, value) in consumed) {
            val funding = heights[key.txid]
            if (funding != null) require(funding <= spentAt.getValue(key) && received[key] == value)
            else require(!full)
        }
        fun verify(values: Collection<Long>, count: Long, sum: Long) {
            require(values.size <= count)
            var remaining = sum
            for (value in values) {
                require(value <= remaining)
                remaining -= value
            }
            if (full) require(values.size.toLong() == count && remaining == 0L)
        }
        verify(received.values, stats.funded, stats.paidIn)
        verify(consumed.values, stats.spent, stats.paidOut)
    }
}

/** Blocking background read. No credentials, persisted state, or wallet key access. */
internal class WatchReader {
    companion object {
        fun validAddress(address: String): Boolean = watchScript(address) != null
    }

    fun read(address: String, active: () -> Boolean): WatchSnapshot? {
        if (!validAddress(address)) return null
        val pool = Executors.newFixedThreadPool(2) { work -> Thread(work, "CoinSnug-Watch").apply { isDaemon = true } }
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(18)
        fun live() = !Thread.currentThread().isInterrupted && System.nanoTime() < deadline && active()
        return try {
            val snapshot = WatchScan(address) { path, limit ->
                check(live())
                val until = minOf(deadline, System.nanoTime() + TimeUnit.SECONDS.toNanos(9))
                val requests = listOf("blockstream.info", "mempool.space").map { host ->
                    pool.submit<ByteArray> {
                        download("https://$host/api/$path", limit) { live() && System.nanoTime() < until }
                    }
                }
                val responses = requests.map { it.get(until - System.nanoTime(), TimeUnit.NANOSECONDS) }
                check(live())
                responses[0] to responses[1]
            }.scan()
            snapshot.takeIf { live() }
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
            null
        } catch (_: Exception) {
            null
        } finally {
            pool.shutdownNow()
        }
    }

    private fun download(url: String, limit: Int, live: () -> Boolean): ByteArray {
        check(live())
        val connection = URL(url).openConnection() as HttpsURLConnection
        try {
            connection.instanceFollowRedirects = false
            connection.useCaches = false
            connection.connectTimeout = 6_000
            connection.readTimeout = 6_000
            connection.setRequestProperty("Accept-Encoding", "identity")
            connection.setRequestProperty("Cache-Control", "no-cache, no-store")
            check(live())
            check(connection.responseCode == 200 && connection.url.toString() == url)
            check((connection.contentEncoding ?: "identity").equals("identity", true))
            val expected = connection.contentLengthLong
            check(expected in -1L..limit.toLong())
            val bytes = ByteArrayOutputStream(minOf(limit, 8192))
            connection.inputStream.use { stream ->
                val buffer = ByteArray(8192)
                while (true) {
                    check(live())
                    val count = stream.read(buffer)
                    if (count < 0) break
                    check(count in 1..(limit - bytes.size()))
                    bytes.write(buffer, 0, count)
                }
            }
            check(live() && (expected < 0 || expected == bytes.size().toLong()))
            return bytes.toByteArray()
        } finally {
            connection.disconnect()
        }
    }
}
