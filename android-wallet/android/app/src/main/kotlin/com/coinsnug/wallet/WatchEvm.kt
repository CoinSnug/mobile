package com.coinsnug.wallet

import java.math.BigInteger
import java.time.Instant
import org.json.JSONArray
import org.json.JSONObject

/**
 * The index discovers hashes and successful internal call traces. A matching
 * canonical transaction and receipt are required before making a payment row.
 * A malformed event or temporarily pruned item cannot discard its siblings.
 */
internal class WatchEvm(private val client: ChainClient, private val network: String, address: String) {
    companion object {
        private const val TETHER = "0xdac17f958d2ee523a2206206994597c13d831ec7"
        private const val TRANSFER = "0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef"
        private const val MAINNET = "https://api.routescan.io/v2/network/mainnet/evm/1/"
        private const val API = MAINNET + "etherscan/api?"
        private const val MAX_BLOCK = 99999999L
        private const val MAX_TIME = 4102444800L
        private const val MIN_TIME = 1438269973L
        private const val WINDOW = 12
        private const val PAGE = 6
        private val hashPattern = Regex("0x[0-9a-fA-F]{1,64}")
        private val pathPattern = Regex("[0-9_]{1,128}")
        private val decimalPattern = Regex("[0-9]{1,31}")
        private val traceTypes = setOf("call", "create", "create2", "suicide", "selfdestruct")
    }

    private val eth = network == "ETH"
    private val who = hex(address, 40)
    private val identity = if (eth) 1L else 56L
    private var alternate = false
    private val verifiedArchive by lazy {
        optionalRead { quantity(client.rpc("eth_chainId", alternate = true)) == 1L } == true
    }

    private fun positive(value: Any?, upper: Long): Long {
        require(value is String || value is Int || value is Long)
        val text = value.toString()
        require(text.length in 1..12)
        return text.toLong().also { require(it in 1..upper && it.toString() == text) }
    }

    private fun hex(value: Any?, digits: Int? = null): String {
        val text = value as String
        require(hashPattern.matches(text))
        if (digits == null) require(text.length == 3 || text[2] != '0')
        else require(text.length == digits + 2)
        return text.lowercase()
    }

    private fun quantity(value: Any?) = hex(value).drop(2).toLong(16)
    private fun units(value: Any?, abi: Boolean = false): BigInteger =
        hex(value, if (abi) 64 else null).drop(2).toBigInteger(16).also { require(it.bitLength() <= 100) }
    private fun recipient(value: Any): String? = if (value === JSONObject.NULL) null else hex(value, 40)

    private data class Trace(val key: String, val from: String, val to: String, val amount: BigInteger)
    private data class Candidate(
        val id: String, val stamp: Long, val height: Long?, val block: String?,
        val traces: List<Trace> = emptyList()
    ) {
        val key get() = height ?: stamp
    }

    private data class Feed(val items: List<Candidate>, val complete: Boolean, val boundary: Long?)

    private fun discover(action: String, before: Long?, size: Int = WINDOW): Feed {
        val entries = if (eth) {
            val token = if (action == "tokentx") "&contractaddress=$TETHER" else ""
            val url = API + "module=account&action=$action$token&address=$who" +
                "&page=1&offset=$size&sort=desc&startblock=0&endblock=${before ?: MAX_BLOCK}"
            val response = client.get(url) as JSONObject
            val items = response.getJSONArray("result").values(size)
            require(!response.has("error"))
            val status = response.get("status")
            require(status == "1" || (status == "0" && items.isEmpty() && response.opt("message") == "No transactions found"))
            items
        } else {
            val url = "https://api.binplorer.com/getAddressTransactions/$who?apiKey=freekey&limit=$size" +
                "&showZeroValues=true" + (before?.let { "&timestamp=$it" } ?: "")
            (client.get(url) as JSONArray).values(size)
        }
        if (entries.size == WINDOW && size == WINDOW) {
            val dense = optionalRead {
                val field = if (eth) "blockNumber" else "timestamp"
                entries.map { positive((it as JSONObject).get(field), if (eth) MAX_BLOCK else MAX_TIME) }
                    .distinct().size == 1
            }
            if (dense == true) return discover(action, before, if (eth) 128 else 50)
        }
        val items = mutableListOf<Candidate>()
        var complete = true
        var previous = before ?: Long.MAX_VALUE
        for (raw in entries) {
            val accepted = optionalRead {
                val entry = raw as JSONObject
                val stamp = positive(entry.get(if (eth) "timeStamp" else "timestamp"), MAX_TIME)
                val height = if (eth) positive(entry.get("blockNumber"), MAX_BLOCK) else null
                val key = height ?: stamp
                require(stamp >= MIN_TIME && key <= previous)
                val id = hex(entry.get("hash"), 64)
                val block = entry.optional("blockHash")?.let { hex(it, 64) }
                if (action == "tokentx") {
                    require(hex(entry.get("contractAddress"), 40) == TETHER && positive(entry.get("tokenDecimal"), 6) == 6L)
                }
                var traces = emptyList<Trace>()
                if (action == "txlistinternal") {
                    val error = entry.get("isError")
                    require(error == "0" || error == "1")
                    if (error == "1") { previous = key; return@optionalRead true }
                    val amount = entry.get("value") as String
                    require(decimalPattern.matches(amount))
                    val value = amount.toBigInteger()
                    if (value.signum() == 0) { previous = key; return@optionalRead true }
                    val type = entry.get("type") as String
                    val path = entry.get("traceId") as String
                    require(type in traceTypes && pathPattern.matches(path))
                    val from = hex(entry.get("from"), 40)
                    val to = hex(entry.get(if (type == "create" || type == "create2") "contractAddress" else "to"), 40)
                    require(who == from || who == to)
                    traces = listOf(Trace(path, from, to, value))
                }
                previous = key
                items.add(Candidate(id, stamp, height, block, traces))
            }
            if (accepted != true) complete = false
        }
        // The boundary is inclusive. Defer an entire trailing block or second
        // to avoid losing hashes sharing that boundary on the next page.
        return Feed(items, complete, previous.takeIf { entries.size == size && it != Long.MAX_VALUE })
    }

    // A single additional discovery route for direct transfers if the normal
    // index fails. Never follow an index's links or use it as a status check.
    private fun recoverDirect(before: Long?): List<Candidate> {
        val url = MAINNET + "address/$who/transactions?categories=evm_tx&sort=desc&limit=25" +
            (before?.let { "&blockNumberTo=${it + 1}" } ?: "")
        val response = client.get(url) as JSONObject
        require(!response.has("error"))
        val items = mutableMapOf<String, Candidate>()
        val conflicts = mutableSetOf<String>()
        for (raw in response.getJSONArray("items").values(25)) {
            optionalRead {
                val tx = raw as JSONObject
                require(tx.get("type") == "evm_tx" && tx.get("chainId") == "1" && tx.get("blockNumber") is Number)
                val height = positive(tx.get("blockNumber"), MAX_BLOCK)
                val id = hex(tx.get("id"), 64)
                val block = hex(tx.get("blockHash"), 64)
                val from = hex(tx.get("from"), 40)
                val to = recipient(tx.get("to"))
                require(height <= (before ?: Long.MAX_VALUE) && (from == who || to == who) && id !in conflicts)
                val text = tx.get("timestamp") as String
                require(text.length <= 32)
                val utc = if (text.endsWith(".000Z")) text.dropLast(5) + "Z" else text
                val stamp = Instant.parse(utc)
                require(stamp.toString() == utc && stamp.epochSecond in MIN_TIME..MAX_TIME)
                val candidate = Candidate(id, stamp.epochSecond, height, block)
                if (items[id] != null && items[id] != candidate) {
                    items.remove(id)
                    conflicts.add(id)
                } else items[id] = candidate
            }
        }
        return items.values.toList()
    }

    private data class Head(val tip: Long, val time: Long)

    private fun head(backup: Boolean): Head {
        // An unreachable endpoint may fall back. A positive wrong-chain or
        // malformed response never grants access to another endpoint.
        val chain = client.rpc("eth_chainId", alternate = backup)
        if (chain === JSONObject.NULL) throw java.io.IOException()
        require(quantity(chain) == identity)
        val result = client.rpc("eth_getBlockByNumber", listOf("finalized", false), backup)
        if (result === JSONObject.NULL) throw java.io.IOException()
        val block = result as JSONObject
        val tip = quantity(block.get("number"))
        val stamp = quantity(block.get("timestamp"))
        hex(block.get("hash"), 64)
        require(tip in 1..4294967295L && stamp in MIN_TIME..MAX_TIME)
        return Head(tip, stamp)
    }

    private fun lookup(method: String, id: String): Any? {
        val result = optionalRead { client.rpc(method, listOf(id), alternate) }?.takeUnless { it === JSONObject.NULL }
        if (result != null || alternate || !eth) return result
        client.checkActive()
        if (!verifiedArchive) return null
        return optionalRead { client.rpc(method, listOf(id), true) }?.takeUnless { it === JSONObject.NULL }
    }

    private fun evidence(id: String): Pair<JSONObject, JSONObject> {
        val transaction = lookup("eth_getTransactionByHash", id)
        val receipt = lookup("eth_getTransactionReceipt", id)
        if (transaction != null && receipt != null) return transaction as JSONObject to receipt as JSONObject
        require(eth && (transaction != null || receipt != null))
        val method = if (transaction == null) "eth_getTransactionByHash" else "eth_getTransactionReceipt"
        val response = client.get(API + "module=proxy&action=$method&txhash=$id") as JSONObject
        require(!response.has("error") && response.get("jsonrpc") == "2.0")
        val recovered = response.getJSONObject("result")
        return (transaction ?: recovered) as JSONObject to (receipt ?: recovered) as JSONObject
    }

    private inner class Net {
        var value = BigInteger.ZERO
        private val peers = mutableSetOf<String>()
        val peer get() = peers.singleOrNull()
        fun add(from: String, to: String?, amount: BigInteger) {
            if (amount.signum() <= 0 || from == to) return
            if (from == who) { value -= amount; to?.let { peers.add(it) } }
            else if (to == who) { value += amount; peers.add(from) }
        }
    }

    private fun tether(receipt: JSONObject, id: String, block: String, height: Long): Net {
        val result = Net()
        val seen = mutableSetOf<Long>()
        for (raw in receipt.getJSONArray("logs").values(4096)) {
            val log = raw as JSONObject
            if (hex(log.get("address"), 40) != TETHER) continue
            val topics = log.getJSONArray("topics")
            if ((topics.get(0) as String).lowercase() != TRANSFER) continue
            require(topics.length() == 3 && log.get("removed") == false &&
                hex(log.get("transactionHash"), 64) == id && hex(log.get("blockHash"), 64) == block &&
                quantity(log.get("blockNumber")) == height && seen.add(quantity(log.get("logIndex"))))
            fun account(index: Int): String {
                val value = hex(topics.get(index), 64)
                require(value.startsWith("0x" + "0".repeat(24)))
                return "0x" + value.takeLast(40)
            }
            val amount = units(log.get("data"), true)
            if (amount.signum() > 0) result.add(account(1), account(2), amount)
        }
        return result
    }

    private data class Verified(val rows: List<ChainRow>, val sent: Boolean, val complete: Boolean)

    private fun verify(item: Candidate, head: Head): Verified {
        client.checkActive()
        val (tx, receipt) = evidence(item.id)
        val height = quantity(tx.get("blockNumber"))
        val block = hex(tx.get("blockHash"), 64)
        val sender = hex(tx.get("from"), 40)
        val target = recipient(tx.get("to"))
        val status = quantity(receipt.get("status"))
        val stamp = tx.optional("blockTimestamp")?.let { quantity(it) } ?: item.stamp
        require(height in 1..head.tip + 32768 && (item.height == null || item.height == height) &&
            (item.block == null || item.block == block) && stamp == item.stamp && status <= 1 &&
            hex(tx.get("hash"), 64) == item.id && hex(receipt.get("transactionHash"), 64) == item.id &&
            quantity(receipt.get("blockNumber")) == height && hex(receipt.get("blockHash"), 64) == block &&
            hex(receipt.get("from"), 40) == sender && recipient(receipt.get("to")) == target)
        require(if (height <= head.tip) stamp <= head.time else stamp >= head.time)
        tx.optional("chainId")?.let { require(quantity(it) == identity) }
        val own = sender == who
        val nonce = if (own) optionalRead { quantity(tx.get("nonce")) } else null
        val native = Net()
        var token = Net()
        var complete = true
        if (status == 1L) {
            val amount = units(tx.get("value"))
            native.add(sender, target, amount)
            val paths = mutableMapOf<String, Trace>()
            for (trace in item.traces) {
                val prior = paths[trace.key]
                if (prior != null) { require(prior == trace); continue }
                paths[trace.key] = trace
                if (trace.from == sender && trace.to == target && trace.amount == amount) continue
                native.add(trace.from, trace.to, trace.amount)
            }
            if (eth) {
                val events = optionalRead { tether(receipt, item.id, block, height) }
                if (events != null) token = events else complete = false
            }
        }
        var fee = BigInteger.ZERO
        if (own) {
            val gas = quantity(receipt.get("gasUsed"))
            val price = units(receipt.optional("effectiveGasPrice") ?: tx.get("gasPrice"))
            require(gas in 1..10000000000L && price.bitLength() <= 64)
            fee = gas.toBigInteger() * price
            if (receipt.optional("blobGasUsed") != null || receipt.optional("blobGasPrice") != null) {
                val blobs = quantity(receipt.get("blobGasUsed"))
                val rate = units(receipt.get("blobGasPrice"))
                require(blobs <= 10000000000L && rate.bitLength() <= 64)
                fee += blobs.toBigInteger() * rate
            }
            native.value -= fee
        }
        val rows = mutableListOf<ChainRow>()
        if (own || native.value.signum() != 0) rows.add(
            ChainRow(network, item.id, stamp, height, native.value.toString(), fee.toString(),
                if (own && native.value == -fee) target else native.peer, status == 0L, nonce = nonce))
        if (token.value.signum() != 0) rows.add(
            ChainRow("USDT", item.id, stamp, height, token.value.toString(), "0", token.peer, false, nonce = nonce))
        return Verified(rows, own, complete)
    }

    fun read(cursor: String?): ChainPage {
        require(network == "ETH" || network == "BNB")
        var sum = BigInteger.ZERO
        var sent = 0L
        var covered = true
        var anchor: String? = null
        var bound: Long? = null
        if (cursor != null) {
            require(cursor.length <= 192)
            val fields = cursor.split('.')
            require(fields[0] == network && fields.size in (if (eth) 2..3 else 6..7))
            bound = positive(fields[1], if (eth) MAX_BLOCK else MAX_TIME)
            if (eth && fields.size == 3) anchor = hex(fields[2], 64)
            if (!eth) {
                if (fields.size == 7) anchor = hex(fields[6], 64)
                require(fields[2] == who && fields[3].length <= 36)
                sum = fields[3].toBigInteger()
                sent = fields[4].toLong()
                require(sum.toString() == fields[3] && sum.abs().toString().length <= 35 &&
                    sent.toString() == fields[4] && sent in 0..4294967295L && fields[5] in listOf("0", "1"))
                covered = fields[5] == "1"
            }
        }
        val head = try { head(false) } catch (ex: java.io.IOException) {
            if (!eth) throw ex
            client.checkActive()
            alternate = true
            head(true)
        }
        val actions = if (eth) listOf("txlist", "txlistinternal", "tokentx") else listOf("direct")
        val feeds = actions.parallelRead(client) { discover(it, bound) }
        val items = mutableMapOf<String, Candidate>()
        val conflicts = mutableSetOf<String>()
        var complete = true
        var responding = 0
        var cutoff = 0L
        for (feed in feeds) {
            if (feed == null) { complete = false; continue }
            responding++
            complete = complete && feed.complete
            cutoff = maxOf(cutoff, feed.boundary ?: 0)
            for (item in feed.items) {
                if (item.id in conflicts) continue
                val old = items[item.id]
                if (old == null) { items[item.id] = item; continue }
                if (old.height != item.height || old.stamp != item.stamp ||
                    (old.block != null && item.block != null && old.block != item.block)) {
                    complete = false
                    conflicts.add(item.id)
                    items.remove(item.id)
                } else items[item.id] = old.copy(block = old.block ?: item.block, traces = old.traces + item.traces)
            }
        }
        client.checkActive()
        if (eth && feeds.first()?.complete != true) {
            val recovery = optionalRead { recoverDirect(bound) }.orEmpty()
            if (recovery.isNotEmpty()) responding++
            for (item in recovery) if (item.id !in conflicts && item.id !in items) items[item.id] = item
        }
        require(responding > 0)
        var ordered = items.values.sortedWith(compareByDescending<Candidate> { it.key }.thenBy { it.id })
        if (anchor != null) {
            val index = ordered.indexOfFirst { it.key == bound && it.id == anchor }
            require(index >= 0)
            ordered = ordered.drop(index + 1)
        }
        var selected = ordered.takeWhile { it.key > cutoff }.take(PAGE)
        var nextKey = cutoff
        var nextAnchor: String? = null
        if (selected.size == PAGE && ordered.size > PAGE && ordered[PAGE].key > cutoff) {
            nextKey = ordered[PAGE].key
            if (selected.last().key == nextKey) nextAnchor = selected.last().id
        }
        if (selected.isEmpty() && nextKey > 0 && ordered.firstOrNull()?.key == nextKey) {
            val dense = ordered.takeWhile { it.key == nextKey }
            selected = dense.take(PAGE)
            if (dense.size > PAGE) nextAnchor = selected.last().id else nextKey--
            complete = false
        }
        if (bound != null && nextKey >= bound && nextAnchor == null) {
            complete = false
            nextKey = bound - 1
        }
        val rows = mutableListOf<ChainRow>()
        for (batch in selected.parallelRead(client) { verify(it, head) }) {
            if (batch == null) { complete = false; continue }
            rows.addAll(batch.rows)
            if (!eth && batch.sent) sent++
            complete = complete && batch.complete
        }
        client.checkActive()
        var next = if (nextKey > 0) "$network.$nextKey" else null
        if (!eth) {
            // Direct BNB transaction indexes can miss internal credits. Never
            // call a complete sweep reconciled unless both balance and nonce agree.
            for (row in rows) sum += row.delta.toBigInteger()
            require(sum.abs().toString().length <= 35 && sent in 0..4294967295L)
            covered = covered && complete
            if (next != null) {
                next = "$next.$who.$sum.$sent." + if (covered) "1" else "0"
                complete = covered
            } else {
                complete = covered && optionalRead {
                    val funds = units(client.rpc("eth_getBalance", listOf(who, "latest")))
                    val count = quantity(client.rpc("eth_getTransactionCount", listOf(who, "latest")))
                    sum == funds && sent == count
                } == true
            }
        }
        if (next != null && nextAnchor != null) next = "$next.$nextAnchor"
        rows.sortWith(compareByDescending<ChainRow> { it.height }.thenBy { it.id }.thenBy { it.asset })
        return ChainPage(head.tip, rows, next, complete)
    }
}
