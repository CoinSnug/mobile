package com.coinsnug.wallet

import java.io.IOException
import java.util.concurrent.CancellationException
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import org.json.JSONArray
import org.json.JSONObject

/*
 * Offline Android read-only history and confirmation tests. Use the JDK,
 * Kotlin and pinned JSON jar described in WatchTest.kt. From apps/bitcoin:
 *
 *   src=android/app/src/main/kotlin/com/coinsnug/wallet
 *   kotlinc -cp "$out/json.jar" "$src"/Watch{Reader,Progress,Subscription,Chains,Http,Evm,Ledger}.kt \
 *       tools/native/WatchChainsTest.kt -d "$out/chains.jar"
 *   kotlin -cp "$out/chains.jar:$out/json.jar" com.coinsnug.wallet.WatchChainsTestKt
 *
 * No real wallet, signature, live RPC or submission endpoint is used.
 */
private const val bitcoin = "bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu"
private val evmAddress = "0x" + "1".repeat(40)
private val evmPeer = "0x" + "2".repeat(40)
private val solAddress = "A".repeat(44)
private val solPeer = "B".repeat(44)
private val xrpAddress = "r" + "C".repeat(33)
private val xrpPeer = "r" + "D".repeat(33)
private val accounts = mapOf("ETH" to evmAddress, "BNB" to evmAddress, "SOL" to solAddress, "XRP" to xrpAddress)
private val opts = WatchOptions(enabled = true)
private fun reject(action: () -> Any?) { check(runCatching(action).isFailure) }
private fun hashId(index: Int) = "0x" + index.toString(16).padStart(64, '0')
private fun hashSol(index: Int) = "s".repeat(87) + index
private fun row(symbol: String, value: String, id: String = "id", height: Long = 101, fee: String = "0") =
    ChainRow(symbol, id, 1700000000, height, value, fee, "private-peer", false)
private fun page(tip: Long, vararg rows: ChainRow, next: String? = null, complete: Boolean = true) =
    ChainPage(tip, rows.toList(), next, complete)

private fun accountTests() {
    check(WatchAccounts.parse(accounts) == accounts)
    for (bad in listOf(accounts - "SOL", accounts + ("USDT" to evmAddress), accounts + ("XRP" to "x"),
        accounts + ("BNB" to evmPeer), accounts + ("SOL" to "0".repeat(44)))) check(WatchAccounts.parse(bad) == null)
    for ((network, address) in accounts) {
        check(WatchAccounts.request(listOf(network, address, null), accounts).third == null)
        check(WatchAccounts.request(listOf(network, address, "cursor"), accounts).third == "cursor")
        for (cursor in listOf("", "é".repeat(4097), false, 1))
            reject { WatchAccounts.request(listOf(network, address, cursor), accounts) }
        reject { WatchAccounts.request(listOf(network, "different", null), accounts) }
        reject { WatchAccounts.request(listOf("USDT", address, null), accounts) }
    }
    val options = mapOf("enabled" to true, "sent" to true, "received" to true, "amounts" to false,
        "confirmations" to 1, "expand" to true)
    check(WatchOptions.change(options) == (opts to true))
    for (bad in listOf("enabled" to false, "expand" to false, "expand" to 1, "address" to bitcoin))
        check(WatchOptions.change(options + bad) == null)
    val btc = WatchProgress().configure(WatchOptions(), opts, 900000)
    val prior = WatchSubscription(bitcoin, opts, btc, "1.0.59+62-direct")
    check(prior.encode()[3] == 1.toByte())
    val edited = watchSettings(bitcoin, WatchSubscription.decode(prior.encode()), opts.copy(amounts = true),
        null, accounts, false, "new")
    check(edited.accounts == null && edited.progress == btc)
    val expanded = watchSettings(bitcoin, edited, opts, null, accounts, true, "new")
    check(expanded.accounts?.addresses == accounts && expanded.progress == btc)
    check(expanded.encode()[3] == 2.toByte())
    check(WatchSubscription.decode(expanded.encode()) == expanded)
    reject { watchSettings(bitcoin, expanded, opts, null, accounts, true, "new") }
    reject { watchSettings(bitcoin, expanded, opts, null, accounts + ("SOL" to solPeer), false, "new") }
    reject { watchSettings(bitcoin, null, opts, null, null, false, "new") }
    val worst = expanded.copy(
        progress = btc.copy(recent = (1..128).map { hashId(it).drop(2) }),
        accounts = WatchAccounts(accounts, accounts.keys.associateWith { network ->
            ChainProgress(105, 105, 100, 100, (1..8).map { "$network:${hashSol(it)}" },
                if (network == "BNB") "BNB.1700000000" else hashSol(8), 110)
        }))
    check(WatchSubscription.decode(worst.encode()) == worst)
    reject { WatchSubscription.decode(worst.encode().also { it[it.lastIndex - 2] = (it[it.lastIndex - 2].toInt() xor 1).toByte() }) }
}

private fun depthTests() {
    for (symbol in listOf("ETH", "BNB", "USDT", "SOL", "XRP")) {
        val network = if (symbol == "USDT") "ETH" else symbol
        for (depth in listOf(1, 3, 6)) {
            val options = opts.copy(confirmations = depth)
            val older = row(symbol, "-500", "older", 100)
            var progress = ChainProgress().observe(page(100, older), network, options).also { check(it.second.isEmpty()) }.first
            for (offset in 1L..8L) {
                val fresh = page(100 + offset, row(symbol, "-25", "sent"), row(symbol, "150"), older)
                val (next, notices) = progress.observe(fresh, network, options)
                check(notices.size == if (offset == depth.toLong()) 2 else 0)
                check(notices.none { it.body.any(Char::isDigit) || it.body.contains("private-peer") })
                progress = next
            }
        }
    }
    val receive = opts.copy(sent = false)
    val enabled = ChainProgress().observe(page(100), "XRP", receive).first.configure(receive, opts)
    val (progress, notices) = enabled.observe(page(101, row("XRP", "4"), row("XRP", "-1", "send")), "XRP", opts)
    check(notices.single().title == "XRP received")
    check(progress.observe(page(102, row("XRP", "-7", "send", 102)), "XRP", opts).second.size == 1)
    val state = ChainProgress().observe(page(100), "ETH", opts).first
    val delayed = state.observe(page(110), "ETH", opts).first
    val data = page(110, row("USDT", "27", "delayed", 103), row("ETH", "31", "older", 100))
    val (new, latest) = delayed.observe(data, "ETH", opts)
    check(latest.single().title == "USDT received")
    check(new.observe(data, "ETH", opts).second.isEmpty())
    val batch = ChainPage(111, (1..11).map { row("ETH", "31337", "id$it", 111) }, null, true)
    val (done, messages) = new.observe(batch, "ETH", opts.copy(amounts = true))
    check(messages.single().body.startsWith("11 transactions") && done.observe(batch, "ETH", opts).second.isEmpty())
}

private fun precisionTests() {
    val values = listOf(Triple("ETH", "1000000000000000000000001", "1000000.000000000000000001"),
        Triple("BNB", "1000000000000000000", "1"), Triple("SOL", "1", "0.000000001"),
        Triple("XRP", "1200000", "1.2"), Triple("USDT", "1", "0.000001"))
    for ((asset, raw, text) in values) {
        val payment = row(asset, raw)
        check(payment.notice(true).body == "$text $asset received.")
        check(!payment.notice(false).body.contains(raw))
    }
    val amounts = opts.copy(amounts = true)
    val state = ChainProgress().observe(page(100), "ETH", amounts).first
    val token = row("USDT", "-1000001")
    val data = page(101, row("ETH", "-500", fee = "500"), token, token,
        row("ETH", "1", "pending", 102), row("USDT", "-5", "bad").copy(failed = true), row("ETH", "0"))
    check(state.observe(data, "ETH", amounts).second.single().body == "1.000001 USDT sent.")
    check(row("SOL", "-4999", fee = "5000").notice(true).body == "0.000000001 SOL received.")
    check(row("SOL", "-5000", fee = "5000").alertAmount() == "0")
    check(row("SOL", "-5001", fee = "5000").notice(true).body == "0.000005001 SOL sent, including fees.")
    check(row("SOL", "0", fee = "5000").notice(true).body == "0.000005 SOL received.")
}

private fun checkpointTests() {
    val state = ChainProgress().observe(page(100), "SOL", opts).first
    val first = page(103, row("SOL", "9", height = 103), next = "older")
    for (bad in listOf(first, page(99), page(103, complete = false), page(101, row("XRP", "2")),
        page(101, row("SOL", "2e4")), page(101, row("SOL", "-01"))))
        reject { state.observe(bad, "SOL", opts) }
    reject { state.scan("SOL", solAddress, opts) { first } }
    var count = 0
    val result = state.scan("SOL", solAddress, opts) {
        count++
        if (it == null) first else page(104, row("SOL", "1", "old", 100), next = "more")
    }
    check(result.tip == 103L && count == 2 && result.rows.size == 2)
    count = 0
    val segment = state.scan("SOL", solAddress, opts) { first.copy(next = (++count).toString()) }
    val (next, shown) = state.observe(segment, "SOL", opts, true)
    check(shown.size == 1 && next.received == 100L && next.cursor == "3" && next.target == 103L)
    val final = next.scan("SOL", solAddress, opts) {
        check(it == "3")
        page(110, row("SOL", "6", "tail", 101))
    }
    val (complete, last) = next.observe(final, "SOL", opts, true)
    check(last.size == 1 && complete.cursor == null && complete.received == 103L)
    var stamp = 1800000000
    val bnb = state.scan("BNB", evmAddress, opts) {
        page(110, row("BNB", "9", height = 105), next = "BNB.${--stamp}.$evmAddress.1234567890123456789.458.1")
    }
    val saved = state.observe(bnb, "BNB", opts, true).first
    check(saved.cursor == "BNB.1799999997")
    saved.scan("BNB", evmAddress, opts) {
        check(it == "BNB.1799999997.$evmAddress.0.0.0")
        page(115, complete = false)
    }
}

private fun quotaTests() {
    val window = WatchQuota()
    check(window.reserve(null, 1, 0) == 0L)
    check(window.reserve(null, 1, 100) == 450L)
    window.pause(false, 3, 550)
    check(window.reserve(null, 1, 551) == 2999L)
    check(window.reserve("getTransaction", 4, 1) == 0L)
    check(window.reserve("getTransaction", 4, 1) == 650L)
    check(window.reserve("getTransaction", 4, 651) == 0L)
    check(window.reserve("getTransaction", 1, 651) == 9450L)
    check(window.reserve("getSignaturesForAddress", 1, 651) == 0L)
    window.pause(true, 30, 652)
    check(window.reserve("getSlot", 1, 10000) == 20652L)
    check(window.reserve("getTransaction", 4, 30652) == 0L)
    check(ethereumIndexDelay(listOf(evmAddress, 0), evmAddress) == 0)
    check(ethereumIndexDelay(listOf(evmAddress, 3600L), evmAddress) == 3600)
    for (bad in listOf(true, -1, 1.0, "1", 3601, 4294967296L))
        reject { ethereumIndexDelay(listOf(evmAddress, bad), evmAddress) }
    reject { ethereumIndexDelay(listOf(evmPeer, 0), evmAddress) }
    reject { ethereumIndexDelay(listOf(evmAddress, 0, null), evmAddress) }
    reject { ethereumIndexSlot(0) { false } }
    ethereumIndexSlot(6) { true }
    reject { ethereumIndexSlot(0) { true } }
}

private open class Fixture : ChainClient {
    override fun get(url: String): Any = error("Unexpected GET")
    override fun rpc(method: String, args: List<Any>, alternate: Boolean): Any = error("Unexpected RPC")
    override fun transactions(ids: List<String>, alternate: Boolean): JSONArray = error("Unexpected batch")
}

private const val genesisSol = "5eykt4UsFv8P8NJdTREpY1vzqKqZKvdpKuc147dw2N9d"

private class SolFixture(
    val mode: String = "normal", val count: Int = 3
) : Fixture() {
    var recovery = false
    var disclosed = false
    var expanded = 0
    private fun transfer(id: String): JSONObject {
        val n = id.last().digitToInt()
        val sent = n == 2
        val failed = n == 3
        val keys = if (sent || failed) listOf(solAddress, solPeer) else listOf(solPeer, solAddress)
        val message = JSONObject().put("accountKeys", JSONArray(keys.take(1)))
        val tx = JSONObject().put("signatures", JSONArray(listOf(id))).put("message", message)
        val after = if (failed) listOf(990, 20) else listOf(980, 30)
        val meta = JSONObject().put("preBalances", JSONArray(listOf(1000, 20))).put("postBalances", JSONArray(after))
            .put("fee", 10).put("err", if (failed) JSONObject() else JSONObject.NULL)
            .put("loadedAddresses", JSONObject().put("writable", JSONArray(keys.drop(1))).put("readonly", JSONArray()))
        return JSONObject().put("slot", if (mode == "gap" && n == 2) 9 else 200 - n)
            .put("version", 0).put("transaction", tx).put("meta", meta)
    }

    override fun rpc(method: String, args: List<Any>, alternate: Boolean): Any {
        if (alternate) recovery = true
        return when (method) {
            "getGenesisHash" -> if (mode == "wrong") "test" else genesisSol
            "getSlot" -> 198
            "getSignaturesForAddress" -> {
                disclosed = true
                check(args[0] == solAddress && (args[1] as JSONObject).get("minContextSlot").toString() == "198")
                if (mode == "cancel") throw CancellationException()
                if (!alternate && mode == "retry") throw IOException()
                if (!alternate && mode == "empty") return JSONArray()
                val items = JSONArray()
                for (i in 1..count) items.put(JSONObject().put("signature", hashSol(i)).put("slot", 200 - i)
                    .put("err", if (i == 3) JSONObject() else JSONObject.NULL).put("blockTime", 1700000000))
                items
            }
            "getTransaction" -> {
                check((args[1] as JSONObject).get("encoding") == "jsonParsed")
                expanded++
                transfer(args[0] as String)
            }
            else -> error("Unknown RPC")
        }
    }

    override fun transactions(ids: List<String>, alternate: Boolean): JSONArray {
        require(ids.size in 1..4)
        if (mode == "abortBatch") throw CancellationException()
        if (mode == "noBatch") throw IOException()
        val replies = JSONArray()
        for (n in ids.indices.reversed()) {
            val value = if (n == 0 && mode == "recover") JSONObject.NULL else transfer(ids[n])
            replies.put(JSONObject().put("jsonrpc", "2.0").put("id", n + 1).put("result", value))
        }
        return replies
    }
}

private fun solTests() {
    fun load(client: SolFixture) = WatchLedger(client, "SOL", solAddress).read(null)
    val page = load(SolFixture())
    check(page.complete && page.tip == 198L && page.rows.size == 3)
    val (incoming, sent, failed) = page.rows
    check(incoming.height == 199L && incoming.fee == "0" && incoming.delta == "10" && incoming.peer == solPeer)
    check(sent.fee == "10" && sent.delta == "-20" && sent.id == hashSol(2))
    check(failed.failed && failed.delta == "-10" && failed.peer == null)
    val gap = load(SolFixture("gap", 8))
    check(!gap.complete && gap.rows.size == 7 && gap.next == hashSol(1) && gap.older == hashSol(8))
    check(gap.wire()["older"] == hashSol(8))
    for (mode in listOf("recover", "empty", "retry", "noBatch")) {
        val fixture = SolFixture(mode, 8)
        val full = load(fixture)
        check(full.complete && full.rows.size == 8 && fixture.recovery && full.next == hashSol(8))
        if (mode == "noBatch") check(fixture.expanded == 8)
    }
    val wrong = SolFixture("wrong")
    reject { load(wrong) }
    check(!wrong.disclosed)
    val cancelled = SolFixture("cancel")
    reject { load(cancelled) }
    check(!cancelled.recovery)
    val abort = SolFixture("abortBatch")
    check(runCatching { load(abort) }.exceptionOrNull() is CancellationException)
    check(!abort.recovery && abort.expanded == 0)
}

private fun xrpTests() {
    fun movement(id: Int, from: String, to: String, prior: Int, final: Int): JSONObject {
        val tx = JSONObject().put("Account", from).put("Destination", to).put("Fee", "12")
            .put("Sequence", 7).put("DestinationTag", 0).put("Amount", "9000")
        val node = JSONObject().put("LedgerEntryType", "AccountRoot")
            .put("PreviousFields", JSONObject().put("Balance", prior.toString()))
            .put("FinalFields", JSONObject().put("Balance", final.toString()).put("Account", xrpAddress))
        val meta = JSONObject().put("AffectedNodes", JSONArray().put(JSONObject().put("ModifiedNode", node)))
            .put("TransactionResult", "tesSUCCESS")
        return JSONObject().put("tx_json", tx).put("meta", meta).put("validated", true)
            .put("hash", hashId(id).drop(2)).put("ledger_index", 300).put("close_time_iso", "2026-01-03T00:00:00Z")
    }
    val receive = movement(10, xrpPeer, xrpAddress, 50000, 50200)
    val send = movement(11, xrpAddress, xrpPeer, 50200, 50000)
    var network: Any = "0"
    val fixture = object : Fixture() {
        override fun rpc(method: String, args: List<Any>, alternate: Boolean): Any {
            if (method == "server_info") return JSONObject().put("status", "success")
                .put("info", JSONObject().put("network_id", network)
                    .put("validated_ledger", JSONObject().put("seq", 301).put("age", 2)))
            check(method == "account_tx")
            return JSONObject().put("account", xrpAddress).put("status", "success").put("validated", true)
                .put("ledger_index_max", 302).put("marker", JSONObject().put("ledger", 295).put("seq", 0))
                .put("transactions", JSONArray().put(receive).put(JSONObject()).put(send).put(receive))
        }
    }
    val reader = WatchLedger(fixture, "XRP", xrpAddress)
    val page = reader.read(null)
    check(!page.complete && page.rows.size == 2 && page.next == "295:0")
    val (credit, debit) = page.rows
    check(credit.delta == "200" && credit.tag == 0L && credit.time > 0 && credit.peer == xrpPeer)
    check(debit.delta == "-200" && debit.nonce == 7L && debit.fee == "12" && debit.tag == 0L)
    reject { reader.read("295:0") }
    reject { reader.read("295:00") }
    network = false
    reject { reader.read(null) }
}

private const val token = "0xdac17f958d2ee523a2206206994597c13d831ec7"
private const val event = "0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef"
private const val stamp = 1700000000L
private val contract = "0x" + "3".repeat(40)

private class EvmFixture(val kind: String = "mixed", val size: Int = 3, val bnb: Boolean = false) : Fixture() {
    var alternateCalls = 0
    var archiveReads = 0
    var proxy = 0
    var recovered = false
    var disclosed = false
    private val mixed = kind in listOf("mixed", "badLog")
    private fun block(i: Int) = if (kind == "dense") 100 else i
    private fun epoch(i: Int) = stamp + block(i)
    private fun hex(value: Long) = "0x" + value.toString(16)

    private fun tx(i: Int): JSONObject {
        val from = if (mixed && i == 2) evmAddress else evmPeer
        val to = if (mixed && i in 1..2) contract else evmAddress
        return JSONObject().put("hash", hashId(i)).put("blockHash", hashId(block(i) + 200))
            .put("blockNumber", hex(block(i).toLong())).put("chainId", if (bnb) "0x38" else "0x1")
            .put("from", from).put("to", to).put("nonce", "0x4")
            .put("value", if (mixed && i == 2) "0x0" else "0x1")
            .put("blockTimestamp", JSONObject.NULL)
    }

    private fun receipt(i: Int): JSONObject {
        val original = tx(i)
        val logs = JSONArray()
        if (mixed && i == 2) {
            val topics = JSONArray(listOf(event, "0x" + "0".repeat(24) + evmAddress.drop(2),
                "0x" + "0".repeat(24) + evmPeer.drop(2)))
            logs.put(JSONObject().put("address", token).put("topics", topics)
                .put("removed", kind == "badLog").put("logIndex", "0x0").put("transactionHash", hashId(i))
                .put("blockHash", original.get("blockHash")).put("blockNumber", original.get("blockNumber"))
                .put("data", hashId(5000003)))
        }
        return JSONObject().put("status", "0x1").put("transactionHash", hashId(i))
            .put("blockHash", if (kind == "conflict" && i == 1) hashId(99) else original.get("blockHash"))
            .put("blockNumber", original.get("blockNumber")).put("from", original.get("from"))
            .put("to", original.get("to")).put("logs", logs)
            .put("gasUsed", "0x5208").put("effectiveGasPrice", "0x2")
    }

    override fun get(url: String): Any {
        disclosed = true
        if (url.contains("module=proxy")) {
            proxy++
            return JSONObject().put("jsonrpc", "2.0").put("result", receipt(1))
        }
        if (url.contains("/internal-operations?") || (url.contains("categories=evm_tx") && kind != "data"))
            return JSONObject().put("items", JSONArray())
        if (url.contains("categories=evm_tx")) {
            recovered = true
            val raw = JSONObject().put("type", "evm_tx").put("chainId", "1").put("id", hashId(1))
                .put("from", evmPeer).put("to", evmAddress).put("blockHash", hashId(201))
                .put("blockNumber", 1).put("timestamp", "2023-11-14T22:13:21.000Z")
            return JSONObject().put("items", JSONArray().put(raw))
        }
        if (kind == "data" && "&action=txlist&" in url) throw IOException()
        val upper = if (bnb) url.substringAfter("&timestamp=", "4294967295").toLong()
            else url.substringAfter("endblock=").toLong()
        val limit = url.substringAfter(if (bnb) "&limit=" else "&offset=").substringBefore("&").toInt()
        val list = JSONArray()
        for (i in size downTo 1) {
            if ((if (bnb) epoch(i) else block(i).toLong()) > upper || list.length() >= limit) continue
            val record = JSONObject().put("hash", hashId(i)).put("timeStamp", epoch(i).toString())
                .put("blockNumber", block(i).toString()).put("timestamp", epoch(i)).put("blockHash", JSONObject.NULL)
            if (bnb || ("&action=txlist&" in url && (!mixed || i > 1))) list.put(record)
            if ("&action=txlistinternal&" in url && mixed && i == 1) {
                record.put("traceId", "0_1").put("type", "call").put("isError", "0")
                    .put("from", contract).put("to", evmAddress).put("value", "123456789012345678901234")
                list.put(record).put(record)
            }
            if ("&action=tokentx&" in url && mixed && i == 2) list.put(
                record.put("contractAddress", token).put("tokenDecimal", 6))
        }
        if (bnb) return list
        return if (list.length() == 0) JSONObject().put("status", "0").put("message", "No transactions found")
            .put("result", list) else JSONObject().put("status", "1").put("result", list)
    }

    override fun rpc(method: String, args: List<Any>, alternate: Boolean): Any {
        if (method == "eth_chainId") {
            if (alternate) alternateCalls++
            if (!alternate && kind == "unavailable") throw IOException()
            if (kind == "wrong") return "0x2"
            return if (bnb) "0x38" else "0x1"
        }
        if (method == "eth_getBlockByNumber") return JSONObject().put("hash", hashId(65535))
            .put("number", "0x100").put("timestamp", hex(stamp + 256))
        if (method == "eth_getBalance") return hex(size.toLong() + if (kind == "unmatched") 1 else 0)
        if (method == "eth_getTransactionCount") return "0x0"
        val i = (args.single() as String).drop(2).toInt(16)
        if (kind == "both") return JSONObject.NULL
        if (method == "eth_getTransactionByHash") return tx(i)
        check(method == "eth_getTransactionReceipt")
        if (kind == "proxy") return JSONObject.NULL
        if (kind == "archive") {
            if (!alternate) return JSONObject.NULL
            archiveReads++
        }
        return receipt(i)
    }
}

// A second index can fill a gap, but cannot provide payment or fee status.
private fun dataItem(i: Int) = JSONObject().put("chainId", "1").put("type", "evm_tx")
    .put("blockNumber", i).put("blockHash", hashId(200 + i)).put("id", hashId(i))
    .put("from", evmPeer).put("to", evmAddress).put("status", false).put("value", "9999999")
    .put("timestamp", java.time.Instant.ofEpochSecond(stamp + i).toString())

private fun operation(i: Int, index: Int = 0, amount: String = "70") = dataItem(i)
    .put("type", "CALL").put("txHash", hashId(i)).put("from", contract).put("opIndex", index)
    .put("value", amount).put("status", true)

private class SupplementFixture(
    private val direct: List<JSONObject> = emptyList(),
    private val operations: List<JSONObject> = emptyList(),
    private val primary: EvmFixture = EvmFixture("ordinary", 0),
    private val internalOnly: Boolean = false,
    private val failed: Int? = null
) : Fixture() {
    var directPage: String? = null
    var operationsPage: String? = null
    val budgets = ConcurrentLinkedQueue<Long>()
    override fun bounded(millis: Long): ChainClient {
        budgets.add(millis)
        return this
    }

    override fun get(url: String): Any {
        val items = when {
            "/transactions?" in url -> { directPage = url; direct }
            "/internal-operations?" in url -> { operationsPage = url; operations }
            else -> return primary.get(url)
        }
        return JSONObject().put("items", JSONArray(items))
            .put("link", JSONObject().put("next", "https://example.invalid/do-not-follow"))
    }

    override fun rpc(method: String, args: List<Any>, alternate: Boolean): Any {
        if (method == "eth_getBlockByNumber" && args.first() != "finalized") {
            val number = args.first() as String
            val i = number.drop(2).toInt(16)
            return JSONObject().put("hash", hashId(200 + i)).put("number", number)
                .put("timestamp", "0x" + (stamp + i).toString(16))
        }
        val response = primary.rpc(method, args, alternate)
        if (internalOnly && response is JSONObject && method in listOf("eth_getTransactionByHash", "eth_getTransactionReceipt")) {
            response.put("to", contract)
            if (failed != null && args.single() == hashId(failed)) response.put("status", "0x0")
        }
        return response
    }
}

private fun supplementalTests() {
    fun read(f: SupplementFixture, cursor: String? = null) = WatchEvm(f, "ETH", evmAddress).read(cursor)
    val direct = SupplementFixture(listOf(dataItem(3), dataItem(2), dataItem(2)))
    val page = read(direct)
    check(page.complete && page.rows.map { it.height } == listOf(3L, 2L))
    check(page.rows.all { it.delta == "1" && !it.failed })
    check(direct.budgets.containsAll(listOf(5000L, 11000L, 7000L, 4000L)))
    val short = read(SupplementFixture(listOf(dataItem(2), dataItem(1)), primary = EvmFixture("ordinary", 1)))
    check(short.complete && short.rows.map { it.id } == listOf(hashId(2), hashId(1)))
    val boundary = read(SupplementFixture(listOf(dataItem(3)) + List(24) { dataItem(2) }))
    check(boundary.rows.single().id == hashId(3) && boundary.next == "ETH.2")
    val older = SupplementFixture(listOf(dataItem(2)))
    check(read(older, boundary.next).rows.single().id == hashId(2))
    check(older.directPage?.endsWith("&blockNumberTo=3") == true)
    check(older.operationsPage?.endsWith("&timestampTo=2023-11-14T22:13:23Z") == true)
    val full = SupplementFixture(primary = EvmFixture("ordinary", 12))
    check(read(full).rows.size == 6 && full.directPage == null)
    val background = SupplementFixture(listOf(dataItem(1)))
    check(WatchEvm(background, "ETH", evmAddress, foreground = false).read(null).rows.isEmpty())
    check(background.operationsPage == null && background.directPage == null)

    val traces = SupplementFixture(operations = listOf(operation(3), operation(3),
        operation(3, 1, "3"), operation(2), operation(1).put("status", false)), internalOnly = true, failed = 2)
    val traced = read(traces)
    check(traced.rows.single().delta == "73" && traced.rows.single().peer == contract)
    val repeated = read(SupplementFixture(operations = listOf(operation(1)), primary = EvmFixture("mixed")))
    check(repeated.rows.single { it.id == hashId(1) }.delta == "123456789012345678901234")
    val conflict = read(SupplementFixture(operations = listOf(operation(3), operation(3, amount = "71")), internalOnly = true))
    check(!conflict.complete && conflict.rows.isEmpty())
    for ((key, value) in listOf("type" to "delegatecall", "chainId" to "56", "opIndex" to true,
        "status" to 1, "to" to evmPeer, "timestamp" to "bad")) {
        val bad = read(SupplementFixture(operations = listOf(operation(1).put(key, value)), internalOnly = true))
        check(!bad.complete && bad.rows.isEmpty())
    }
    val split = read(SupplementFixture(operations = listOf(operation(3)) + List(24) { operation(2, it) },
        internalOnly = true))
    check(split.next == "ETH.2" && split.rows.single().id == hashId(3))
    val dense = WatchEvm(EvmFixture("dense", 129), "ETH", evmAddress).read(null)
    check(dense.complete && dense.rows.map { it.id } == (1..6).map(::hashId))
    check(dense.next == "ETH.100." + hashId(6))
}

private fun ethereumRepairTests() {
    fun read(client: ChainClient) = WatchEvm(client, "ETH", evmAddress).read(null)
    fun tokenData(i: Int) = dataItem(i).put("txHash", hashId(i)).put("tokenAddress", token)
        .put("tokenDecimals", 6).put("amount", "99999999999999")
        .put("from", evmAddress).put("to", evmPeer)
    fun recovered(base: EvmFixture, entries: List<JSONObject>, more: Boolean = false) =
        read(object : ChainClient by base {
            override fun bounded(millis: Long) = this
            override fun get(url: String): Any {
                if ("&action=tokentx&" in url) throw IOException()
                if ("/erc20-transfers?" !in url) return base.get(url)
                check(url == "https://api.routescan.io/v2/network/mainnet/evm/1/address/$evmAddress/erc20-transfers?limit=25")
                val link = JSONObject()
                if (more) link.put("nextToken", "untrusted")
                return JSONObject().put("items", JSONArray(entries)).put("link", link)
            }
        })
    for (more in listOf(false, true)) {
        val rows = listOf(tokenData(3).put("tokenAddress", contract), tokenData(2), tokenData(2))
        val page = recovered(EvmFixture(), rows, more)
        check(page.complete == !more && page.next == null && page.rows.size == 4)
        check(page.rows.single { it.asset == "USDT" }.delta == "-5000003")
    }
    for ((key, value) in listOf("chainId" to "56", "tokenDecimals" to 18, "from" to contract,
        "txHash" to hashId(87), "amount" to "5")) {
        val page = recovered(EvmFixture("ordinary", 1), listOf(tokenData(1).put(key, value)))
        check(!page.complete && page.rows.single().delta == "1")
    }
    val ordinary = EvmFixture("ordinary", 1)
    val mismatch = read(object : ChainClient by ordinary {
        override fun bounded(millis: Long) = this
        override fun rpc(method: String, args: List<Any>, alternate: Boolean): Any {
            val response = ordinary.rpc(method, args, alternate)
            if (response is JSONObject && method.startsWith("eth_getTransaction"))
                response.put("transactionIndex", if (method == "eth_getTransactionReceipt") "0x4" else "0x5")
            return response
        }
    })
    check(!mismatch.complete && mismatch.rows.isEmpty())
    // A valid transfer log alone cannot verify a claimed direct payment.
    val mixed = EvmFixture()
    val tokenOnly = read(object : ChainClient by mixed {
        override fun bounded(millis: Long) = this
        override fun rpc(method: String, args: List<Any>, alternate: Boolean): Any {
            val response = mixed.rpc(method, args, alternate)
            if (response is JSONObject && method.startsWith("eth_getTransaction") && args.single() == hashId(2))
                response.put("from", evmPeer)
            return response
        }
    })
    check(!tokenOnly.complete && tokenOnly.rows.single { it.id == hashId(2) }.asset == "USDT")

    // A slow token index cannot block repairs to the native transfer index.
    val ready = CountDownLatch(1)
    val delayed = EvmFixture("data", 1)
    val fixed = read(object : ChainClient by delayed {
        override fun bounded(millis: Long) = this
        override fun get(url: String): Any {
            if ("/transactions?" in url) {
                ready.countDown()
                return JSONObject().put("items", JSONArray().put(dataItem(1))).put("link", JSONObject())
            }
            if ("&action=tokentx&" in url) check(ready.await(4, TimeUnit.SECONDS))
            return delayed.get(url)
        }
    })
    check(fixed.complete && fixed.rows.single().delta == "1")

    val batch = EvmFixture("ordinary", 6)
    val current = AtomicInteger()
    val peak = AtomicInteger()
    val pairs = (1..6).associate { hashId(it) to CountDownLatch(2) }
    val checked = read(object : ChainClient by batch {
        override fun bounded(millis: Long) = this
        override fun rpc(method: String, args: List<Any>, alternate: Boolean): Any {
            if (!method.startsWith("eth_getTransaction")) return batch.rpc(method, args, alternate)
            peak.accumulateAndGet(current.incrementAndGet(), ::maxOf)
            try {
                val pair = pairs.getValue(args.single() as String)
                pair.countDown()
                check(pair.await(4, TimeUnit.SECONDS))
                return batch.rpc(method, args, alternate)
            } finally { current.decrementAndGet() }
        }
    })
    check(checked.complete && peak.get() in 2..6 && checked.rows.map { it.height } == (6L downTo 1L).toList())
}

private fun evmTests() {
    supplementalTests()
    ethereumRepairTests()
    val mixed = WatchEvm(EvmFixture(), "ETH", evmAddress).read(null)
    check(mixed.complete && mixed.rows.size == 4)
    val internal = mixed.rows.single { it.id == hashId(1) }
    check(internal.delta == "123456789012345678901234" && internal.peer == contract)
    val usdt = mixed.rows.single { it.asset == "USDT" }
    check(usdt.delta == "-5000003" && usdt.fee == "0" && usdt.nonce == 4L && usdt.peer == evmPeer)
    val gas = mixed.rows.single { it.asset == "ETH" && it.id == usdt.id }
    check(gas.delta == "-42000" && gas.fee == "42000" && gas.wire()["nonce"] == 4L)
    val bad = WatchEvm(EvmFixture("badLog"), "ETH", evmAddress).read(null)
    check(!bad.complete && bad.rows.size == 3 && bad.rows.none { it.asset == "USDT" })
    val conflictFixture = EvmFixture("conflict")
    val conflict = WatchEvm(conflictFixture, "ETH", evmAddress).read(null)
    check(!conflict.complete && conflict.rows.size == 2 && conflictFixture.proxy == 0 && conflictFixture.alternateCalls == 0)
    for (route in listOf("archive", "proxy", "data", "both", "unavailable")) {
        val client = EvmFixture(route, 1)
        val page = WatchEvm(client, "ETH", evmAddress).read(null)
        if (route == "both") {
            check(page.rows.isEmpty() && !page.complete && client.proxy == 0)
            continue
        }
        check(page.rows.single().delta == "1" && page.complete == (route != "data"))
        when (route) {
            "archive" -> check(client.archiveReads == 1 && client.alternateCalls == 1)
            "proxy" -> check(client.proxy == 1)
            "data" -> check(client.recovered)
            "unavailable" -> check(client.alternateCalls == 1)
        }
    }
    val wrong = EvmFixture("wrong")
    reject { WatchEvm(wrong, "ETH", evmAddress).read(null) }
    check(!wrong.disclosed && wrong.alternateCalls == 0)
}

private fun continuationTests() {
    for (network in listOf("ETH", "BNB")) for (kind in listOf("ordinary", "dense")) {
        val fixture = EvmFixture(kind, 15, network == "BNB")
        val reader = WatchEvm(fixture, network, evmAddress)
        var cursor: String? = null
        val entries = mutableListOf<ChainRow>()
        repeat(3) { page ->
            val part = reader.read(cursor)
            check(part.complete && part.rows.size == if (page == 2) 3 else 6)
            entries.addAll(part.rows)
            cursor = part.next
            if (page < 2) check(cursor?.startsWith("$network.") == true)
        }
        check(entries.map { it.id }.toSet().size == 15 && cursor == null)
        reject { reader.read("ETH.100.extra") }
        reject { reader.read("BNB.1700000000.$evmPeer.0.0.1") }
    }
    val gap = WatchEvm(EvmFixture("unmatched", 3, true), "BNB", evmAddress).read(null)
    check(!gap.complete && gap.rows.size == 3)
}

fun main() {
    accountTests()
    depthTests()
    precisionTests()
    checkpointTests()
    quotaTests()
    solTests()
    xrpTests()
    evmTests()
    continuationTests()
    println("Passed 9 Android multi-chain history and notification test groups.")
}
