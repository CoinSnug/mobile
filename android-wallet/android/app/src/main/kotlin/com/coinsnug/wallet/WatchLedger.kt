package com.coinsnug.wallet

import java.math.BigInteger
import java.time.Instant
import org.json.JSONArray
import org.json.JSONObject

/** Solana and XRP history use actual settled balance changes. The transaction's
 * requested amount can differ from delivery due to sponsorship, swaps or fees. */
internal class WatchLedger(private val client: ChainClient, private val network: String,
                           private val address: String) {
    companion object {
        private const val MAINNET = "5eykt4UsFv8P8NJdTREpY1vzqKqZKvdpKuc147dw2N9d"
        private const val MAX = 4294967295L
        private val signature = Regex("[1-9A-HJ-NP-Za-km-z]{64,88}")
        private val hash = Regex("[a-fA-F0-9]{64}")
        fun solConfig(expanded: Boolean) = JSONObject().put("commitment", "confirmed")
            .put("encoding", if (expanded) "jsonParsed" else "json").put("maxSupportedTransactionVersion", 1)
    }

    private fun number(value: Any?, min: Long = 0, max: Long = MAX): Long {
        require(value is Int || value is Long)
        return (value as Number).toLong().also { require(it in min..max) }
    }

    private fun slot(value: Any?) = number(value, 1, 0x1fffffffffffffL)

    private fun lamports(value: Any): BigInteger {
        require(value is Long || value is Int || value is BigInteger)
        return value.toString().toBigInteger().also { require(it.signum() >= 0 && it.bitLength() <= 64) }
    }

    fun read(cursor: String?): ChainPage {
        require(WatchAccounts.valid(network, address))
        client.checkActive()
        val page = when (network) {
            "SOL" -> solana(cursor)
            "XRP" -> ripple(cursor)
            else -> error("Network")
        }
        client.checkActive()
        return page
    }

    private fun mainnet(alternate: Boolean) {
        require(client.rpc("getGenesisHash", alternate = alternate) == MAINNET)
    }

    private data class Index(val tip: Long, val items: List<Any>, val alternate: Boolean)

    private fun signatures(cursor: String?, alternate: Boolean): Index {
        mainnet(alternate)
        val tip = slot(client.rpc("getSlot", listOf(JSONObject().put("commitment", "finalized")), alternate))
        val params = JSONObject().put("commitment", "confirmed").put("limit", 8).put("minContextSlot", tip)
        cursor?.let { params.put("before", it) }
        val results = client.rpc("getSignaturesForAddress", listOf(address, params), alternate) as JSONArray
        return Index(tip, results.values(8), alternate)
    }

    // An ambiguous batch ID must be retried separately, never matched by position.
    private fun batch(ids: List<String>, alternate: Boolean): Map<String, Any> {
        val replies = client.transactions(ids, alternate).values(ids.size)
        val used = mutableSetOf<Int>()
        val result = mutableMapOf<String, Any>()
        for (raw in replies) {
            val reply = raw as? JSONObject ?: continue
            val index = optionalRead { number(reply.get("id"), 1, ids.size.toLong()).toInt() - 1 } ?: continue
            val id = ids[index]
            if (!used.add(index) || reply.has("error") || reply.opt("jsonrpc") != "2.0") {
                result.remove(id)
            } else reply.optional("result")?.let { result[id] = it }
        }
        return result
    }

    private fun solana(cursor: String?): ChainPage {
        require(cursor == null || signature.matches(cursor))
        var index = optionalRead { signatures(cursor, false) } ?: signatures(cursor, true)
        if (cursor == null && index.items.isEmpty() && !index.alternate) {
            optionalRead { signatures(null, true) }?.takeIf { it.items.isNotEmpty() }?.let { index = it }
        }
        val seen = mutableSetOf<String>()
        var previous = Long.MAX_VALUE
        val entries = index.items.map { raw ->
            optionalRead {
                val row = raw as JSONObject
                val id = row.get("signature") as String
                val height = slot(row.get("slot"))
                require(signature.matches(id) && id != cursor && seen.add(id) && height <= previous &&
                    row.opt("confirmationStatus") != "processed")
                previous = height
                id to row
            }
        }
        val results = mutableMapOf<String, Any>()
        entries.mapNotNull { it?.first }.chunked(4).parallelRead(client) { batch(it, index.alternate) }
            .filterNotNull().forEach { results.putAll(it) }
        client.checkActive()
        var complete = true
        var boundary = cursor
        var expanded = index.alternate
        var tried = expanded
        var stopped = false
        val rows = mutableListOf<ChainRow>()
        for (entry in entries) {
            client.checkActive()
            if (entry == null) { complete = false; continue }
            val (id, item) = entry
            fun accept(value: Any): Boolean {
                val row = solRow(value as JSONObject, item, id)
                if (row != null) rows.add(row)
                if (complete) boundary = id
                return true
            }
            if (results[id]?.let { optionalRead { accept(it) } } == true) continue
            // Expand lookup-table keys for unsupported, missing or malformed
            // batch results. Validate the fallback before disclosing a signature.
            if (stopped) { complete = false; continue }
            if (!tried) {
                tried = true
                expanded = optionalRead { mainnet(true); true } == true
            }
            val value = optionalRead { client.rpc("getTransaction", listOf(id, solConfig(true)), expanded) }
            if (value == null) stopped = true
            if (value == null || optionalRead { accept(value) } != true) complete = false
        }
        // Keep the retry boundary before any gap, but offer a distinct,
        // explicit older-page cursor for the interactive Activity list.
        val tail = if (entries.size == 8) entries.last()?.first else null
        return ChainPage(index.tip, rows, if (complete) tail else boundary, complete,
            if (!complete && tail != boundary) tail else null)
    }

    private fun keys(message: JSONObject, meta: JSONObject): List<String> {
        val items = message.getJSONArray("accountKeys").values(256)
        val keys = if (items.all { it is String }) {
            val static = items.map { it as String }
            val extra = meta.optional("loadedAddresses") as JSONObject?
            if (extra == null) static else static + listOf("writable", "readonly").flatMap { scope ->
                extra.getJSONArray(scope).values(256).map { it as String }
            }
        } else items.map { (it as JSONObject).get("pubkey") as String }
        require(keys.size in 1..256 && keys.all { WatchAccounts.valid("SOL", it) } && keys.distinct().size == keys.size)
        return keys
    }

    private fun solRow(result: JSONObject, listed: JSONObject, id: String): ChainRow? {
        val height = slot(listed.get("slot"))
        val tx = result.getJSONObject("transaction")
        val meta = result.getJSONObject("meta")
        require(slot(result.get("slot")) == height && tx.getJSONArray("signatures").get(0) == id)
        val failed = meta.get("err") !== JSONObject.NULL
        require(failed == (listed.get("err") !== JSONObject.NULL))
        if (result.has("version") && result.get("version") != "legacy") number(result.get("version"), 0, 1)
        val accounts = keys(tx.getJSONObject("message"), meta)
        val wallet = accounts.indexOf(address)
        val before = meta.getJSONArray("preBalances").values(256).map(::lamports)
        val after = meta.getJSONArray("postBalances").values(256).map(::lamports).toMutableList()
        require(wallet >= 0 && before.size == accounts.size && after.size == before.size)
        val fee = lamports(meta.get("fee"))
        val paid = if (wallet == 0) fee else BigInteger.ZERO
        val delta = after[wallet] - before[wallet]
        after[0] = after[0] + fee
        require(after[0].bitLength() <= 64)
        val changed = accounts.indices.filter { before[it] != after[it] }
        val changes = changed.map { after[it] - before[it] }
        val increase = changes.filter { it.signum() > 0 }.fold(BigInteger.ZERO, BigInteger::add)
        val decrease = changes.filter { it.signum() < 0 }.fold(BigInteger.ZERO, BigInteger::add)
        require(increase == -decrease && increase.bitLength() <= 64 && (!failed || changed.isEmpty()))
        if (delta.signum() == 0 && paid.signum() == 0) return null
        val stamp = optionalRead { number(result.get("blockTime"), 1) }
            ?: optionalRead { number(listed.get("blockTime"), 1) } ?: 0L
        val peer = if (!failed && changed.size == 2 && wallet in changed)
            accounts[changed.first { it != wallet }] else null
        return ChainRow("SOL", id, stamp, height, delta.toString(), paid.toString(), peer, failed)
    }

    private fun ripple(cursor: String?): ChainPage {
        val params = JSONObject().put("account", address).put("api_version", 2)
            .put("ledger_index_min", -1).put("ledger_index_max", -1)
            .put("forward", false).put("binary", false).put("limit", 30)
        if (cursor != null) {
            val parts = cursor.split(':')
            require(parts.size == 2)
            val ledger = number(parts[0].toLong(), 1)
            val seq = number(parts[1].toLong())
            require(cursor == "$ledger:$seq")
            params.put("marker", JSONObject().put("ledger", ledger).put("seq", seq))
        }
        val server = client.rpc("server_info", listOf(JSONObject())) as JSONObject
        require(server.get("status") == "success")
        val info = server.getJSONObject("info")
        val identity = info.get("network_id")
        require(identity == "0" || number(identity) == 0L)
        val head = info.getJSONObject("validated_ledger")
        require(number(head.get("age")) <= 30)
        val verified = number(head.get("seq"), 1)
        val page = client.rpc("account_tx", listOf(params)) as JSONObject
        require(page.get("status") == "success" && page.get("account") == address && page.get("validated") == true)
        val tip = number(page.get("ledger_index_max"), 1)
        require(kotlin.math.abs(tip - verified) <= 30)
        val next = if (!page.has("marker")) null else {
            val marker = page.getJSONObject("marker")
            val ledger = number(marker.get("ledger"), 1)
            val seq = number(marker.get("seq"))
            "$ledger:$seq".also { require(it != cursor) }
        }
        var complete = true
        val seen = mutableSetOf<String>()
        val rows = mutableListOf<ChainRow>()
        for (raw in page.getJSONArray("transactions").values(400)) {
            if (optionalRead {
                val row = rippleRow(raw as JSONObject, tip)
                if (row != null) { require(seen.add(row.id)); rows.add(row) }
                true
            } != true) complete = false
        }
        return ChainPage(tip, rows, next, complete)
    }

    private fun drops(value: Any): Long {
        val text = value as String
        val amount = text.toLong()
        require(amount in 0..100_000_000_000_000_000L && amount.toString() == text)
        return amount
    }

    private fun rippleRow(record: JSONObject, tip: Long): ChainRow? {
        require(record.get("validated") == true)
        val tx = record.getJSONObject("tx_json")
        val id = record.get("hash") as String
        val meta = record.getJSONObject("meta")
        val status = meta.get("TransactionResult") as String
        val sender = tx.get("Account") as String
        val height = number(record.get("ledger_index"), 1, tip)
        require(hash.matches(id) && id.any { it != '0' } && (status == "tesSUCCESS" || status.startsWith("tec")))
        var change: Long? = null
        for (raw in meta.getJSONArray("AffectedNodes").values(65536)) {
            val wrapper = raw as JSONObject
            require(wrapper.length() == 1)
            val kind = wrapper.keys().next()
            val node = wrapper.getJSONObject(kind)
            if ((node.get("LedgerEntryType") as String) != "AccountRoot") continue
            if (kind == "ModifiedNode" && !node.has("PreviousFields") && !node.has("FinalFields")) continue
            val fields = node.getJSONObject(if (kind == "CreatedNode") "NewFields" else "FinalFields")
            if ((fields.get("Account") as String) != address) continue
            require(change == null)
            val previous = node.optJSONObject("PreviousFields")?.opt("Balance")
            change = when (kind) {
                "CreatedNode" -> drops(fields.get("Balance"))
                "ModifiedNode" -> if (previous == null) 0L else drops(fields.get("Balance")) - drops(previous)
                "DeletedNode" -> -drops(previous ?: fields.get("Balance"))
                else -> error("Node type")
            }
        }
        if (change == null || change == 0L) return null
        val destination = tx.opt("Destination") as? String
        val peer = (if (sender == address) destination else if (destination == address) sender else null)
            ?.takeIf { it != address && WatchAccounts.valid("XRP", it) }
        var payer = tx.opt("Delegate") as? String ?: sender
        if (tx.has("SponsorFlags") && number(tx.get("SponsorFlags")) and 1L != 0L) payer = tx.get("Sponsor") as String
        var fee = if (payer == address) drops(tx.get("Fee")) else 0L
        if (status == "tecINSUFF_FEE" && change < 0) fee = minOf(fee, -change)
        val tag = if (peer == null) null else optionalRead { number(tx.get("DestinationTag")) }
        val nonce = if (sender == address) optionalRead { number(tx.get("Sequence"), 1) } else null
        val epoch = 946684800L
        val time = tx.optional("date")?.let { number(it, 0, MAX - epoch) + epoch } ?: run {
            val iso = record.get("close_time_iso") as String
            require(iso.length <= 32)
            val instant = Instant.parse(iso)
            require(instant.nano == 0 && instant.epochSecond in epoch..MAX)
            instant.epochSecond
        }
        return ChainRow("XRP", id.uppercase(), time, height, change.toString(), fee.toString(),
            peer, status != "tesSUCCESS", tag, nonce)
    }
}
