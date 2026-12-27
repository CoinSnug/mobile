package com.coinsnug.wallet

import java.io.EOFException

/*
 * Offline JVM regression tests using the production watcher and public fixture data.
 * From apps/bitcoin, with JDK 17 and Kotlin CLI on PATH (POSIX shell):
 *
 *   out=$(mktemp -d)
 *   curl -fsSL https://repo.maven.apache.org/maven2/org/json/json/20250517/json-20250517.jar -o "$out/json.jar"
 *   echo "3ea61b2a06e31edf1c91134fe9106b0ebb16628be169f3db75bc7a2b06b45796  $out/json.jar" | shasum -a 256 -c -
 *   src=android/app/src/main/kotlin/com/coinsnug/wallet
 *   kotlinc -cp "$out/json.jar" "$src/WatchReader.kt" "$src/WatchProgress.kt" "$src/WatchSubscription.kt" "$src/WatchChains.kt" \
 *     tools/native/WatchTest.kt -d "$out/tests.jar"
 *   kotlin -cp "$out/tests.jar:$out/json.jar" com.coinsnug.wallet.WatchTestKt
 *
 * With a cached org.json:json:20250517, copy it to "$out/json.jar" in place of the curl step.
 * On Windows, use ';' between the two classpath entries.
 */
private const val address = "bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu"
private const val tip = 900_000
private fun id(i: Int) = i.toString(16).padStart(64, '0')
private fun tx(i: Int, h: Int, n: Long) = WatchTransaction(id(i), tip + h, id(tip + h), n)
private fun snap(h: Int, rows: List<WatchTransaction>, count: Int = rows.size) =
    WatchSnapshot(tip + h, id(tip + h), rows, count.toLong())

private fun testChannel() {
    val start = mapOf("enabled" to false, "sent" to true, "received" to true,
        "amounts" to false, "confirmations" to 1)
    check(WatchOptions.parse(start) == WatchOptions())
    check(WatchOptions.parse(start + ("confirmations" to 6L)) == WatchOptions(confirmations = 6))
    for (invalid in listOf("sent" to 0, "received" to 1, "enabled" to "yes", "amounts" to "no",
        "confirmations" to true, "confirmations" to 1.0, "confirmations" to 2,
        "confirmations" to 4294967297L, "address" to address)) {
        check(WatchOptions.parse(start + invalid) == null) { "Accepted $invalid" }
    }
    check(WatchOptions.parse(start + ("sent" to false) + ("received" to false)) == null)

    val row = listOf(id(1), tip, id(tip), -12345)
    fun parsed(item: List<Any?>) = watchForeground(listOf(tip, id(tip), 1, listOf(item)), tip)
    check(parsed(row) == snap(0, listOf(tx(1, 0, -12345))))
    for (bad in listOf(listOf(id(1), null, null, 2), listOf(id(1), tip + 1, id(tip), 1),
        listOf(id(1), tip, id(99), 1), listOf(id(1), tip - 1, id(tip), 1),
        listOf(id(1), tip, id(tip), true), listOf(id(1), tip, id(tip), Long.MAX_VALUE),
        listOf(id(0), tip, id(tip), 2))) {
        check(parsed(bad) == null) { "Accepted $bad" }
    }
    check(watchForeground(listOf(tip, id(tip), 2, listOf(row, row)), tip) == null)
    check(watchForeground(listOf(tip, id(tip), 2, listOf(row)), tip) == null)
    check(watchForeground(listOf(tip, id(tip), 1, listOf(row)), tip - 1) == null)
}

private val enabled = WatchOptions(enabled = true)
private fun saveAndReload(progress: WatchProgress): WatchProgress {
    val state = WatchSubscription(address, enabled, progress, "1.0.59+62-direct")
    val bytes = state.encode()
    check(bytes.size <= WatchSubscription.LIMIT)
    val restored = WatchSubscription.decode(bytes)
    check(restored == state)
    val corrupt = bytes.clone().apply { this[lastIndex] = (last().toInt() xor 1).toByte() }
    for (damaged in listOf(bytes.copyOf(6), bytes + 0, corrupt, ByteArray(WatchSubscription.LIMIT + 1))) {
        val problem = runCatching { WatchSubscription.decode(damaged) }.exceptionOrNull()
        check(problem is IllegalArgumentException || problem is EOFException)
    }
    return restored.progress
}

private class Observer(var options: WatchOptions = enabled, knownTip: Int? = tip) {
    var progress = WatchProgress().configure(WatchOptions(), options, knownTip)
    fun observe(snapshot: WatchSnapshot): List<WatchNotice> {
        val (next, result) = checkNotNull(progress.observe(snapshot, options))
        check(next.valid)
        progress = next
        return result
    }
}

private fun testRestartAndReorg() {
    val old = tx(1, -3, 200)
    val observer = Observer(knownTip = null)
    check(observer.observe(snap(0, listOf(old))).isEmpty())
    val first = snap(1, listOf(tx(2, 1, 987654), tx(3, 1, -500), tx(4, 1, 0), old))
    val alerts = observer.observe(first)
    check(alerts.map { it.title }.sorted() == listOf("Bitcoin received", "Payment confirmed"))
    check(alerts.none { it.body.contains("BTC") || it.body.contains("987654") })
    check(observer.observe(first).isEmpty())
    observer.progress = saveAndReload(observer.progress)
    // The same txid in a new block stays silent even after restart and a tip rollback.
    check(observer.observe(snap(2, listOf(tx(2, 2, 987654), old))).isEmpty())
    check(observer.observe(snap(-1, listOf(old))).isEmpty())
    check(observer.observe(first).isEmpty())
    val replacement = snap(2, listOf(tx(7, 1, -2).copy(hash = id(123)), old))
    check(observer.observe(replacement).single().title == "Payment confirmed")
    check(observer.observe(replacement).isEmpty())
}

private fun testDepthAndDirection() {
    for (depth in listOf(1, 3, 6)) {
        val observer = Observer(enabled.copy(confirmations = depth))
        val rows = listOf(tx(1, 1, 22), tx(2, 0, 55))
        for (n in 1..7) check(observer.observe(snap(n, rows)).size == if (n == depth) 1 else 0)
    }

    val incoming = enabled.copy(sent = false)
    val observer = Observer(incoming)
    val rows = listOf(tx(3, 1, -100), tx(2, 1, 42))
    check(observer.observe(snap(1, rows)).single().title == "Bitcoin received")
    // A newly enabled direction with no known tip needs a silent initial baseline.
    observer.progress = observer.progress.configure(incoming, enabled, null)
    observer.options = enabled
    check(!observer.progress.ready(enabled))
    val updated = listOf(tx(4, 2, 500)) + rows
    check(observer.observe(snap(2, updated)).single().title == "Bitcoin received")
    check(observer.progress.ready(enabled))
    check(observer.observe(snap(3, listOf(tx(5, 3, -100)) + updated)).single().title == "Payment confirmed")
}

private fun testCoverageAndPresentation() {
    val observer = Observer()
    val batch = (1..150).map { tx(it, 1, 122) }
    check(observer.progress.observe(snap(2, batch.take(50), 150), enabled) == null)
    check(observer.observe(snap(2, batch)).single().body.contains("150 transactions"))
    check(observer.progress.recent.size == 128)
    observer.progress = saveAndReload(observer.progress)
    check(observer.observe(snap(2, batch)).isEmpty())
    val money = listOf(tx(1, 1, 1), tx(2, 1, -100000000), tx(3, 1, 100100000))
    check(WatchNotice.make(money, true).map { it.body } == listOf("0.00000001 BTC received.",
        "1 BTC sent, including fees.", "1.001 BTC received."))
    check(WatchNotice.make(money, false).none { it.body.contains("BTC") })
}

// Synthetic results from two public Esplora endpoints. No live requests.
private const val own = "0014c0cebcd6c3d3ca8c75dc5ec62ebe55330ef910e2"
private val other = "0014" + "1".repeat(40)
private const val genesis = "000000000019d6689c085ae165831e934ff763ae46a2a6c172b3f1b60a8ce26f"
private val headHash = "00000000" + "a".repeat(56)
private val prior = "00000000" + "b".repeat(56)

private fun record(n: Int, sent: Boolean = false): String {
    val txid = id(n)
    val parent = if (sent) id(1) else id(1000 + n)
    val prev = if (sent) own else other
    val input = if (sent) 1000 else 1010
    val outputs = if (sent) """{"value":690,"scriptpubkey":"$other"},{"value":300,"scriptpubkey":"$own","scriptpubkey_address":"$address"}"""
        else """{"value":1000,"scriptpubkey":"$own"}"""
    val h = if (sent) 900000 else 899999
    val hash = if (sent) headHash else prior
    return """{"txid":"$txid","fee":10,"status":{"confirmed":true,"block_height":$h,"block_hash":"$hash","block_time":1749000000},
        "vin":[{"txid":"$parent","vout":0,"is_coinbase":false,"prevout":{"value":$input,"scriptpubkey":"$prev"}}],"vout":[$outputs]}"""
}

private fun summary(count: Int, spent: Boolean = false): String {
    val funded = if (spent) 1300 else count * 1000
    val debited = if (spent) 1000 else 0
    val sends = if (spent) 1 else 0
    return """{"address":"$address","chain_stats":{"tx_count":$count,"funded_txo_count":$count,"funded_txo_sum":$funded,"spent_txo_count":$sends,"spent_txo_sum":$debited}}"""
}

private val pagePath = "address/$address/txs/chain"
private fun scan(
    summary: String, page: String, second: String = page,
    next: String = "", anchor: String = headHash, recheck: String = summary
): WatchSnapshot {
    var summaryCalls = 0
    val paths = mutableListOf<String>()
    val result = WatchScan(address) { path, _ ->
        paths.add(path)
        val left = when (path) {
            "block-height/0" -> genesis
            "blocks/tip/height" -> "900000"
            "block-height/900000" -> headHash
            "blocks/tip/hash" -> anchor
            "address/$address" -> if (++summaryCalls == 1) summary else recheck
            pagePath -> page
            pagePath + "/" + id(25) -> next
            else -> error("bad path")
        }
        val right = if (path == pagePath) second else left + "\r\n"
        left.toByteArray() to right.toByteArray()
    }.scan()
    check(paths.take(3) == listOf("block-height/0", "blocks/tip/height", "block-height/900000"))
    check(paths.last() == "blocks/tip/hash")
    check(summaryCalls == if (result.total > 25) 2 else 1)
    return result
}

private inline fun reject(call: () -> Unit) {
    val problem = runCatching(call).exceptionOrNull()
    check(problem is IllegalArgumentException || problem is org.json.JSONException ||
        (problem is IllegalStateException && problem.message == "Invalid JSON")) {
        "Expected rejection, got $problem"
    }
}

private fun testNetworkAndAddress() {
    check(WatchReader.validAddress(address))
    for (bad in listOf(address.uppercase(), address + "/txs", address.dropLast(1) + "q", "tb" + address.drop(2), "", " " + address))
        check(!WatchReader.validAddress(bad))
    check(WatchReader().read(address) { false } == null)
    var activeCalls = 0
    check(WatchReader().read("bad") { activeCalls++; false } == null)
    check(activeCalls == 0)
    for (alternative in listOf(headHash, genesis + "\n\n", "0".repeat(67))) {
        var calls = 0
        reject { WatchScan(address) { _, _ -> calls++; genesis.toByteArray() to alternative.toByteArray() }.scan() }
        check(calls == 1)
    }
    check(scan(summary(0), "") == WatchSnapshot(900000, headHash, listOf(), 0))
}

private fun testAccounting() {
    val sending = "[" + record(2, true) + "," + record(1) + "]"
    val two = summary(2, true)
    // A 1,000 sat input and 300 sat change means 700 sat sent, including the fee.
    check(scan(two, sending, sending.replace(""","scriptpubkey_address":"$address"""", "")).transactions == listOf(
        WatchTransaction(id(2), 900000, headHash, -700L), WatchTransaction(id(1), 899999, prior, 1000L)))
    reject { scan(two, sending, anchor = prior) }
    reject { scan(two, sending.replace("690", "689")) }
    reject { scan(two, sending.replace(address, "bogus")) }
    reject { scan(two, sending.replace(id(1), id(2))) }
    reject { scan(two, sending.replace("1000", "999")) }
    reject { scan(two, sending.replace("900000", "899998")) }
    val one = "[" + record(1) + "]"
    for (bad in listOf("[]", one + "garbage", "[".repeat(1000), one.replace("true", "false"), one.replace(own, other),
            one.replace("1000", "999"), one.replace("1010", "1010.0"), one.replace("1010", "\"1010\""), one.replace("1010","-1010"),
            one.replace("1010", "9223372036854775808"), one.replace(prior, headHash), one.replace("false", "true")))
        reject { scan(summary(1), bad) }
    reject { scan(summary(1), one, one.replace(id(1), id(3))) }
    val coinbase = one.replace(id(1001), id(0)).replace("\"fee\":10", "\"fee\":0").replace(
        """"vout":0,"is_coinbase":false,"prevout":{"value":1010,"scriptpubkey":"$other"}""",
        """"vout":4294967295,"is_coinbase":true,"prevout":null""")
    check(scan(summary(1), coinbase).transactions.single().net == 1000L)
    reject { scan(summary(1), coinbase.replace("4294967295","0")) }
}

private fun testPagination() {
    fun many(indices: List<Int>) = indices.joinToString(",", "[", "]") { record(it) }
    reject { scan(summary(2), many(listOf(1, 1))) }
    check(scan(summary(2), many(listOf(2, 1)), many(listOf(1, 2))).transactions.first().txid == id(1))
    // Different source page sizes are compatible only with a common cursor.
    val first = many((1..25).toList())
    val longer = many((1..50).toList())
    val last = many((26..50).toList())
    val bounded = scan(summary(51), first, longer, last)
    check(bounded.transactions.size == 50 && bounded.total == 51L && bounded.transactions.last().txid == id(50))
    reject { scan(summary(51), first, longer, last, recheck = summary(52)) }
    reject { scan(summary(51), first, many((25 downTo 1).toList()), last) }
    reject { scan(summary(51), first, longer, first) }
}

fun main() {
    testChannel()
    testRestartAndReorg()
    testDepthAndDirection()
    testCoverageAndPresentation()
    testNetworkAndAddress()
    testAccounting()
    testPagination()
    println("Passed 7 offline CoinSnug watcher test groups.")
}
