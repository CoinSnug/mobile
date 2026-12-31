package com.coinsnug.wallet

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.URL
import java.util.concurrent.Callable
import java.util.concurrent.CancellationException
import java.util.concurrent.ExecutionException
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import javax.net.ssl.HttpsURLConnection
import org.json.JSONArray
import org.json.JSONObject

internal fun JSONObject.optional(key: String): Any? = opt(key)?.takeUnless { it === JSONObject.NULL }
internal fun JSONArray.values(limit: Int): List<Any> {
    require(length() <= limit)
    return List(length()) { get(it) }
}

/** A read cannot outlive its grant, binding or page deadline. Never treat a
 * revoked visit as a transient provider failure and route it elsewhere. */
internal inline fun <T> optionalRead(block: () -> T): T? = try {
    block()
} catch (x: CancellationException) { throw x }
catch (x: InterruptedException) { Thread.currentThread().interrupt(); throw CancellationException() }
catch (_: Exception) { null }

internal interface ChainClient {
    fun get(url: String): Any
    fun rpc(method: String, args: List<Any> = emptyList(), alternate: Boolean = false): Any
    fun transactions(ids: List<String>, alternate: Boolean): JSONArray
    fun checkActive() {}
    fun remainingMillis(): Long = 34000
    fun bounded(millis: Long): ChainClient = this
}

/** Separate from page tasks. Only independent lookups run here, never
 * nested waits on the same executor. A failed row is isolated from its peers. */
private val chainLookups = Executors.newFixedThreadPool(8) { task ->
    Thread(task, "CoinSnug-public-read").apply { isDaemon = true }
}

internal fun <T, R> List<T>.parallelRead(
    client: ChainClient, pool: ExecutorService = chainLookups, read: (T) -> R
): List<R?> {
    val work = map { item -> pool.submit(Callable { optionalRead {
        client.checkActive()
        read(item)
    } }) }
    try {
        return work.map { task ->
            client.checkActive()
            try {
                task.get(client.remainingMillis(), TimeUnit.MILLISECONDS)
            } catch (x: ExecutionException) {
                // Future.get wraps CancellationException from the worker.
                // Never treat a cancelled batch as a gap that needs a retry.
                val cause = x.cause
                if (cause is CancellationException) throw cause
                if (cause is Error) throw cause
                null
            } catch (_: java.util.concurrent.TimeoutException) { null }
        }
    } finally {
        work.forEach { it.cancel(true) }
    }
}

internal fun publicHistory(network: String, address: String, cursor: String?, active: () -> Boolean,
                           foreground: Boolean = false): ChainPage {
    require(WatchAccounts.valid(network, address))
    require(cursor == null || cursor.toByteArray().size in 1..8192)
    val client = WatchHttp(network, active)
    client.checkActive()
    val page = when (network) {
        "ETH", "BNB" -> WatchEvm(client, network, address, foreground).read(cursor)
        "SOL", "XRP" -> WatchLedger(client, network, address).read(cursor)
        else -> error("Unknown network")
    }
    client.checkActive()
    return page
}

private fun clock() = TimeUnit.NANOSECONDS.toMillis(System.nanoTime())

// Dart requests one start (zero) or reports a provider cooldown (seconds).
// Do not accept endpoints, arbitrary network names or unbound addresses.
internal fun ethereumIndexDelay(raw: Any?, owner: String): Int {
    require(raw is List<*> && raw.size == 2 && raw[0] == owner)
    val seconds = raw[1]
    require(seconds is Int || seconds is Long)
    return (seconds as Number).toLong().also { require(it in 0L..3600L) }.toInt()
}

internal fun ethereumIndexSlot(seconds: Int, active: () -> Boolean) {
    WatchHttp("ETH", active).indexSlot(seconds)
}

// Activity and both foreground and scheduled notifications share these
// budgets. Count every RPC in a batch and honour provider Retry-After.
internal class WatchQuota {
    private var indexNext = 0L
    private var batchNext = 0L
    private var blocked = 0L
    private val total = mutableListOf<Long>()
    private val tx = mutableListOf<Long>()
    private val sig = mutableListOf<Long>()

    @Synchronized fun pause(sol: Boolean, seconds: Int, now: Long) {
        val until = now + seconds.coerceIn(1, 3600) * 1000L
        if (sol) blocked = maxOf(blocked, until) else indexNext = maxOf(indexNext, until)
    }

    @Synchronized fun reserve(method: String?, count: Int, now: Long): Long {
        require(count in 1..4)
        if (method == null) {
            if (indexNext > now) return indexNext - now
            indexNext = now + 550
            return 0
        }
        for (q in listOf(total, tx, sig)) q.removeAll { it <= now }
        val scope = when (method) {
            "getTransaction" -> tx
            "getSignaturesForAddress" -> sig
            else -> null
        }
        var wake = if (count == 1) blocked else maxOf(blocked, batchNext)
        if (total.size + count > 32) wake = maxOf(wake, total[total.size + count - 33])
        if (scope != null && scope.size + count > 8) wake = maxOf(wake, scope[scope.size + count - 9])
        if (wake > now) return wake - now
        repeat(count) { total.add(now + 10100); scope?.add(now + 10100) }
        if (count > 1) batchNext = now + 650
        return 0
    }
}

private class Limited(val delay: Int) : IOException()

/** No caller-selected endpoint, redirect, cookie jar, wallet state or signing
 * action is accepted. Each read is bound to an authenticated wallet or to a
 * separate, explicitly enabled job containing public identifiers only. */
private class WatchHttp(
    private val network: String,
    private val active: () -> Boolean,
    private val deadline: Long = clock() + 34000
) : ChainClient {
    companion object {
        private const val LIMIT = 4 * 1024 * 1024
        private val quota = WatchQuota()
    }
    // Supplemental history reads share the active visit and provider quota.
    // Give them a smaller deadline to leave time for canonical receipt checks.
    override fun bounded(millis: Long): ChainClient =
        WatchHttp(network, active, minOf(deadline, clock() + millis))

    override fun checkActive() {
        if (Thread.currentThread().isInterrupted || !active()) throw CancellationException()
    }

    // Once the budget is exhausted stop starting requests, but retain the
    // verified parts of the current page when the visit is still valid.
    override fun remainingMillis() = (deadline - clock()).coerceAtLeast(0L)

    fun indexSlot(seconds: Int) {
        require(seconds in 0..3600)
        checkActive()
        if (seconds == 0) reserve() else quota.pause(false, seconds, clock())
        checkActive()
    }

    private fun reserve(method: String? = null, count: Int = 1) {
        val stop = if (method == null) minOf(deadline, clock() + 5000L) else deadline
        while (true) {
            checkActive()
            val now = clock()
            if (now + 250 >= stop) throw IOException()
            val wait = quota.reserve(method, count, now)
            if (wait == 0L) return
            if (now + wait + 250 >= stop || (method == null && wait >= 3000)) throw IOException()
            Thread.sleep(minOf(wait, 500))
        }
    }

    private fun fetch(url: String, body: String? = null): Any {
        checkActive()
        val sol = network == "SOL"
        val end = minOf(deadline, clock() + if (sol) 15000 else 10000)
        fun timeout(): Int {
            checkActive()
            val left = end - clock()
            if (left <= 0) throw IOException()
            return minOf(left.toInt(), if (sol) 13000 else 7000)
        }
        val request = URL(url).openConnection() as HttpsURLConnection
        try {
            request.instanceFollowRedirects = false
            request.useCaches = false
            request.connectTimeout = timeout()
            request.readTimeout = timeout()
            request.setRequestProperty("Accept", "application/json")
            request.setRequestProperty("Cache-Control", "no-store")
            request.setRequestProperty("Accept-Encoding", "identity")
            if (body != null) {
                val bytes = body.toByteArray()
                require(bytes.size <= 32768)
                request.requestMethod = "POST"
                request.doOutput = true
                request.setFixedLengthStreamingMode(bytes.size)
                request.setRequestProperty("Content-Type", "application/json")
                checkActive()
                request.outputStream.use { it.write(bytes) }
            }
            checkActive()
            val status = request.responseCode
            val retry = request.getHeaderField("Retry-After")
            if (status == 429 || (status == 503 && network == "ETH" && body == null && retry != null))
                throw Limited((retry?.toIntOrNull() ?: 10).coerceIn(1, 3600))
            if (status != 200) throw IOException()
            require(request.url.toString() == url)
            require((request.contentEncoding ?: "identity").equals("identity", true))
            val length = request.contentLengthLong
            require(length in -1L..LIMIT.toLong())
            val data = ByteArrayOutputStream(8192)
            request.inputStream.use { stream ->
                val buffer = ByteArray(8192)
                while (true) {
                    timeout()
                    val read = stream.read(buffer)
                    if (read < 0) break
                    require(read in 1..LIMIT - data.size())
                    data.write(buffer, 0, read)
                }
            }
            checkActive()
            require(length == -1L || length == data.size().toLong())
            return watchJson(data.toByteArray())
        } finally { request.disconnect() }
    }

    override fun get(url: String): Any {
        if (network == "BNB") {
            require(url.startsWith("https://api.binplorer.com/getAddressTransactions/"))
            return fetch(url)
        }
        require(network == "ETH" && url.startsWith("https://api.routescan.io/v2/network/mainnet/evm/1/"))
        repeat(2) { attempt ->
            reserve()
            try {
                val result = fetch(url) as JSONObject
                if (result.opt("status") == "0" && listOf("result", "message").any {
                        (result.opt(it) as? String)?.contains("rate limit", true) == true
                    }) throw Limited(2)
                return result
            } catch (x: Limited) {
                quota.pause(false, x.delay, clock())
                if (x.delay > 2 || attempt == 1) throw x
            } catch (x: CancellationException) { throw x }
            catch (x: Exception) { if (attempt == 1) throw x }
        }
        throw IOException()
    }

    private fun solana(method: String, count: Int, body: String, alternate: Boolean): Any {
        reserve(method, count)
        val host = if (alternate) "api.mainnet-beta.solana.com" else "api.mainnet.solana.com"
        try {
            val response = fetch("https://$host/", body)
            val items = if (response is JSONArray) response.values(4) else listOf(response)
            if (items.any { (it as? JSONObject)?.optJSONObject("error")?.opt("code") in listOf(429, -32005) }) {
                quota.pause(true, 10, clock())
            }
            return response
        } catch (x: Limited) {
            quota.pause(true, x.delay, clock())
            throw x
        }
    }

    private fun query(method: String, args: List<Any>, id: Int): JSONObject {
        val query = JSONObject().put("method", method).put("params", JSONArray(args))
        if (network != "XRP") query.put("id", id).put("jsonrpc", "2.0")
        return query
    }

    override fun rpc(method: String, args: List<Any>, alternate: Boolean): Any {
        val body = query(method, args, 1).toString()
        val result = when (network) {
            "ETH", "BNB" -> {
                require(method in setOf("eth_chainId", "eth_getBlockByNumber", "eth_getTransactionByHash",
                    "eth_getTransactionReceipt") || (!alternate && method in setOf("eth_getBalance", "eth_getTransactionCount")))
                val host = when {
                    network == "BNB" -> "bsc-dataseed.bnbchain.org"
                    alternate -> "eth.drpc.org"
                    else -> "ethereum-rpc.publicnode.com"
                }
                fetch("https://$host/", body)
            }
            "SOL" -> {
                require(method in setOf("getGenesisHash", "getSlot", "getSignaturesForAddress", "getTransaction"))
                solana(method, 1, body, alternate)
            }
            "XRP" -> {
                require(method == "server_info" || method == "account_tx")
                fetch("https://s2.ripple.com:51234/", body)
            }
            else -> error("Network")
        } as JSONObject
        require(network == "XRP" || (result.opt("id") == 1 && result.opt("jsonrpc") == "2.0"))
        if (result.has("error") || !result.has("result")) throw IOException()
        return result.get("result")
    }

    override fun transactions(ids: List<String>, alternate: Boolean): JSONArray {
        require(network == "SOL" && ids.size in 1..4)
        val queries = ids.mapIndexed { index, id ->
            query("getTransaction", listOf(id, WatchLedger.solConfig(false)), index + 1)
        }
        val single = ids.size == 1
        val result = solana("getTransaction", ids.size,
            if (single) queries.first().toString() else JSONArray(queries).toString(), alternate)
        return if (single) JSONArray().put(result) else result as JSONArray
    }
}
