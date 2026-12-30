package com.coinsnug.wallet

// Standalone JVM checks for persisted formats, transaction rules and the
// authenticated channel. Compile with AndroidSession, UpdatePolicy,
// WalletRecords, NativeHolds, MultiOutbox and TokenFields.
private const val walletOwner = "bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu"
private const val differentOwner = "bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4"
private const val issuer = "rHb9CJAWyB4rj91VRWn96DkukG4bwdtyTh"
private const val mint = "So11111111111111111111111111111111111111112"
private const val recipient = "Vote111111111111111111111111111111111111111"
private val original = "a".repeat(64)
private val input = "b".repeat(64)
private val second = "c".repeat(64)
private val returned = "d".repeat(64)

private fun wrong(action: () -> Any?) { check(runCatching(action).isFailure) }
private fun again(outbox: MultiOutbox): MultiOutbox =
    MultiOutbox.decode(outbox.encode()).also { check(it == outbox) }

private fun walletEntropy() {
    val header = "CS-BITCOIN-LIVE1".toByteArray(Charsets.US_ASCII) + ByteArray(32) { it.toByte() }
    check(header.size == 48)
    check(!WalletEntropy.valid(null))
    check(!WalletEntropy.valid(header, header.size + 1))
    for (size in 0..64) {
        val supported = size in listOf(16, 20, 24, 28, 32)
        val input = ByteArray(size) { if (it == size - 1) 1 else 0 }
        check(WalletEntropy.valid(input) == supported)
        check(WalletEntropy.valid(header + input, 48) == supported)
        val repeated = ByteArray(size) { 7 }
        check(!WalletEntropy.valid(repeated))
        check(!WalletEntropy.valid(header + repeated, 48))
    }
}

private fun storedPayments() {
    fun row(id: String, n: Int) = "[\"$id\",2,{\"$input:$n\":1500},1000,100,500,false,\"$differentOwner\",1800000000000]"
    fun change(box: MultiOutbox, next: String) =
        box.changed("replacePending", listOf(walletOwner, box.bitcoin, next))
    fun mark(box: MultiOutbox, id: String, marker: String) =
        box.changed("markBitcoinReturn", listOf(walletOwner, box.bitcoin, id, marker))
    val single = "[" + row(original, 0) + "]"
    val both = "[" + row(original, 0) + "," + row(second, 1) + "]"
    val two = "[" + row(second, 1) + "]"
    val prepared = "[\"prepare-v1\",\"" + "1".repeat(32) + "\",\"$original\",$single]"
    val dispatched = prepared.replace("prepare-v1", "dispatch-v1")
    check(!MultiOutbox.decode("-".toByteArray()).pending)
    check(MultiOutbox.decode(single.toByteArray()).encode().contentEquals(single.toByteArray()))
    val old = again(MultiOutbox(original, 4, mapOf("XRP" to original.uppercase())))
    check(old.legacyRate == 4 && old.bitcoin == original)
    val first = again(checkNotNull(change(old, prepared)))
    check(first.holds == old.holds && first.legacyRate == null)
    check(mark(first, original, "$returned:1000") == null)
    val sent = checkNotNull(change(first, dispatched))
    check(sent.changed("replacePending", listOf(walletOwner, prepared, "")) == null)
    for (bad in listOf("$original:1", "$input:2", "$returned:0", "$returned:01", "$returned:1001", "$returned:3:4"))
        check(mark(sent, original, bad) == null)
    val marked = again(checkNotNull(mark(sent, original, "$returned:3")))
    check(mark(marked, original, "$returned:3") == marked)
    check(mark(marked, original, "$returned:4") == null)
    check(change(marked, prepared) == null)
    check(change(marked, both.replace(second, returned)) == null)
    check(change(marked, both.replace(input, returned)) == null)
    val pair = checkNotNull(change(marked, both))
    check(mark(pair, second, "$returned:3") == null)
    val finalMarker = "e".repeat(64) + ":9"
    val settled = again(checkNotNull(change(checkNotNull(mark(pair, second, finalMarker)), two)))
    check(settled.returns == mapOf(second to finalMarker))
    val xrp = again(checkNotNull(change(settled, "")))
    check(xrp.bitcoin == "" && xrp.holds == old.holds && xrp.pending && xrp.returns.isEmpty())
    val cleared = checkNotNull(xrp.changed("replaceNativeHold", listOf(walletOwner, "XRP", original.uppercase(), "")))
    check(!again(cleared).pending)
    for (bad in listOf("", "[]", "[", "CS3", "-", "CS3\u0000\u0000\u0000SOL", "CS3\u0000\u0000\u0000ETH\u0000garbage")) {
        if (bad != "-") wrong { MultiOutbox.decode(bad.toByteArray()) }
    }
    wrong { MultiOutbox.decode(marked.encode() + 0.toByte()) }
    wrong { MultiOutbox.decode(ByteArray(MultiOutbox.LIMIT + 1)) }
}

private fun networkQueues() {
    fun evm(n: Int, nonce: Int, gas: String = "-") =
        "0x" + n.toString(16).padStart(64, '0') + ":500:$gas:$nonce:200:10:1800000000"
    fun row(id: String, gas: Int) = "$id:$gas:-:-:15:5:123"
    fun token(id: String, cap: Int, gas: Int) = "$id:$cap:$gas:-:42:5:123:T:$mint::WSOL:9:$recipient:-:20"
    fun replace(box: MultiOutbox, asset: String, next: String, undo: Boolean = false) =
        box.changed("replaceNativeHold", listOf(walletOwner, asset, box.holds[asset].orEmpty(), next) +
            if (undo) listOf("undo-preflight") else emptyList())
    val a = evm(1, 1)
    val b = evm(2, 2)
    val box = checkNotNull(replace(MultiOutbox(), "ETH", a))
    check(replace(box, "USDT", evm(5, 1, "100")) == null)
    check(replace(box, "USDT", evm(1, 5, "100")) == null)
    check(replace(box, "USDT", "0x$second") == null)
    val usd = checkNotNull(replace(box, "USDT", evm(3, 3, "100")))
    val bnb = checkNotNull(replace(usd, "BNB", a))
    val xrpToken = original.uppercase() + ":-:190:31:1000000000000000:15:1800000000:L:$issuer:VVNE:USD:96:$issuer:-:5~X:1200"
    val xrp = checkNotNull(replace(bnb, "XRP", xrpToken))
    val first = "E".repeat(86)
    val combined = row(first, 200) + "|" + token(original, 80, 175) + "|" + token(input, 38, 150)
    val full = again(xrp.copy(holds = xrp.holds + ("SOL" to combined)))
    check(full.holds.size == 5)
    val adjusted = row(first, 175) + "|" + token(original, 38, 150)
    check(again(checkNotNull(replace(full, "SOL", adjusted))).holds["SOL"] == adjusted)
    wrong { replace(full, "SOL", row(first, 175) + "|" + token(original, 80, 150)) }
    val feeOnly = row(first, 195) + "|" + token(original, 80, 170)
    check(replace(full, "SOL", feeOnly) != null)
    val newer = "$a~R:0x$original:50"
    val newest = "$a~R:0x$second:51"
    val amended = again(checkNotNull(replace(full, "ETH", newer)))
    val bumped = again(checkNotNull(replace(amended, "ETH", newest)))
    check(replace(bumped, "ETH", newer, undo = true) == amended)
    check(replace(amended, "ETH", a, undo = true) == full)
    wrong { replace(bumped, "ETH", newer) }
    wrong { replace(full, "ETH", "$a|$newer") }
    wrong { replace(full, "ETH", "$b|$a") }
    wrong { replace(full, "ETH", "$a|$b|$newer") }
    val queued = checkNotNull(replace(full, "ETH", "$a|$b"))
    check(replace(queued, "ETH", b) != null)
    wrong { replace(queued, "ETH", "") }
    val tail = "2".repeat(88) + ":30:-:-:1:2:3~S:4:$mint"
    val many = (1..64).joinToString("|") { evm(it, it) }
    again(MultiOutbox(holds = mapOf("ETH" to many, "SOL" to tail)))
    wrong { MultiOutbox(holds = mapOf("ETH" to "$many|" + evm(65, 65))) }
    for (bad in listOf("", "$a|", "$a|$a", "$a~R:0x$second:300000000001",
        "0x$original:00:-:0:1:1:1", "0x$original:0:-:9223372036854775808:1:1:1",
        "0x$original:0:-:1:1:1:4294967296", "0x$original:0:-:1:1:1:0")) {
        wrong { MultiOutbox(holds = mapOf("ETH" to bad)) }
    }
    wrong { MultiOutbox(holds = mapOf("SOL" to "$original:9223372036854775807:-:-:1:1:1")) }
    wrong { MultiOutbox(holds = mapOf("XRP" to xrpToken.replace("~X:1200", "~X:4294967296"))) }
}

private fun watchedTokens() {
    fun token(net: String, addr: String, currency: String = "", symbol: String = "A") =
        mapOf("network" to net, "address" to addr, "symbol" to symbol, "currency" to currency)
    val contract = "0x" + "a".repeat(40)
    val list = listOf(token("eth", contract), token("bnb", contract), token("sol", mint),
        token("xrp", issuer, "USD"), token("xrp", issuer, "usd"))
    val saved = TokenFields.encode(list)
    check(TokenFields.decode(saved) == list)
    check(TokenFields.xrp(issuer) && TokenFields.sol(mint))
    check(!TokenFields.xrp(issuer.dropLast(1) + "z") && !TokenFields.sol("1$mint"))
    wrong { TokenFields.decode(saved.copyOf(saved.size - 1)) }
    wrong { TokenFields.decode(saved + 0.toByte()) }
    for (bad in listOf(token("btc", walletOwner), token("eth", "0x" + "A".repeat(40)),
        token("eth", "0xdac17f958d2ee523a2206206994597c13d831ec7"), token("sol", "1".repeat(32)),
        token("xrp", issuer, "0000000000000000000000005553440000000000"), token("xrp", issuer, "XRP"),
        token("sol", recipient, "", "⚠"), token("bnb", "0x" + "0".repeat(39) + "1")))
        wrong { TokenFields.checked(list + bad) }
    val max = (1..32).map { token("bnb", "0x" + "a".repeat(38) + it.toString(16).padStart(2, '0')) }
    check(TokenFields.decode(TokenFields.encode(max)) == max)
    wrong { TokenFields.checked(max + token("eth", contract)) }
}

private fun channelChecks() {
    val visit = AndroidSession.Visit()
    check(!visit.allows("readNativeHolds", walletOwner))
    check(visit.allows("pending", walletOwner))
    for (m in listOf("readTokens", "readActivity", "readBitcoinReturns", "readNativeHolds")) {
        check(visit.allows(m, walletOwner) && !visit.allows(m, differentOwner))
    }
    for (m in listOf("replaceNativeHold", "markBitcoinReturn")) {
        check(visit.allows(m, listOf(walletOwner)) && !visit.allows(m, listOf(differentOwner)))
    }
    for (m in listOf("writeActivity", "writeTokens")) {
        check(visit.allows(m, mapOf("owner" to walletOwner)) && !visit.allows(m, mapOf("owner" to differentOwner)))
    }
    val explorers = mapOf("BTC" to ("mempool.space" to original), "ETH" to ("etherscan.io" to "0x$original"),
        "USDT" to ("etherscan.io" to "0x$original"), "BNB" to ("bscscan.com" to "0x$original"),
        "SOL" to ("explorer.solana.com" to original), "XRP" to ("xrpscan.com" to original.uppercase()))
    for ((asset, pair) in explorers) {
        fun link(id: String) = AndroidSession.link("openReceipt", listOf(asset, id))
        check(link(pair.second) == "https://" + pair.first + "/tx/" + pair.second)
        check(link(pair.second + "?test") == null && link(pair.second + "/") == null)
    }
    check(AndroidSession.link("openReceipt", listOf("OTHER", original)) == null)
}

fun main() {
    walletEntropy()
    storedPayments()
    networkQueues()
    watchedTokens()
    channelChecks()
    println("Android wallet migration, cross-chain queues, returns, token metadata, owner checks and receipt links passed.")
}
