package com.coinsnug.wallet

// One atomic, encrypted snapshot: exact BTC wire journal, optional return
// markers, and per-asset reservation queues. No changed transaction can
// commit against a predecessor from another visit or a stale queue.
internal data class MultiOutbox(
    val bitcoin: String = "",
    val legacyRate: Int? = null,
    val holds: Map<String, String> = emptyMap(),
    val returns: Map<String, String> = emptyMap()
) {
    val pending get() = bitcoin.isNotEmpty() || holds.isNotEmpty()

    init {
        if (AndroidSession.validID(bitcoin)) {
            require((legacyRate == null || legacyRate in 1..1000) && returns.isEmpty())
        } else {
            require(legacyRate == null && WalletRecords.index(bitcoin).allows(returns))
        }
        NativeHolds.validate(holds)
    }

    // Null means stale or conflicting state. Persist the result only if
    // every original input, attached return and network nonce still agrees.
    fun changed(method: String, args: List<*>): MultiOutbox? {
        require(args.firstOrNull() is String && WalletRecords.owner(args[0] as String))
        return when (method) {
            "replacePending" -> {
                require(args.size == 3)
                if (args[1] != bitcoin) return null
                val next = args[2] as String
                val index = WalletRecords.index(next)
                val keep = returns.filterKeys { it in index.ids }
                if (!index.allows(keep)) return null
                copy(bitcoin = next, legacyRate = null, returns = keep)
            }
            "markBitcoinReturn" -> {
                require(args.size == 4)
                if (args[1] != bitcoin) return null
                val original = args[2] as String
                val marker = args[3] as String
                if (original in returns) return if (returns[original] == marker) this else null
                if (!AndroidSession.validID(original) || marker.length !in 66..69) return null
                val added = returns + (original to marker)
                if (AndroidSession.validID(bitcoin) || !WalletRecords.index(bitcoin).allows(added)) return null
                copy(returns = added)
            }
            "replaceNativeHold" -> {
                require(args.size == 4 || (args.size == 5 && args[4] == "undo-preflight"))
                val symbol = args[1] as String
                val before = args[2] as String
                val next = args[3] as String
                if (symbol.length !in 3..4 || holds[symbol].orEmpty() != before) return null
                NativeHolds.change(symbol, before, next, args.size == 5)
                val changed = if (next.isEmpty()) holds - symbol else holds + (symbol to next)
                try { copy(holds = changed) } catch (_: IllegalArgumentException) { null }
            }
            else -> throw IllegalArgumentException()
        }
    }

    // The old authenticated empty marker and plain Bitcoin journal stay
    // byte-compatible. An expanded snapshot starts with CS3 and uses NUL
    // separators, forbidden by every individual field's ASCII grammar.
    fun encode(): ByteArray {
        if (!pending) return byteArrayOf(45)
        if (holds.isEmpty() && returns.isEmpty() && !AndroidSession.validID(bitcoin)) {
            return bitcoin.toByteArray(Charsets.US_ASCII)
        }
        val serial = buildString {
            append("CS3\u0000").append(bitcoin).append('\u0000').append(legacyRate?.toString() ?: "")
            for ((name, data) in holds.toSortedMap() + returns.toSortedMap()) {
                append('\u0000').append(name).append('\u0000').append(data)
            }
        }
        require(serial.length <= LIMIT)
        return serial.toByteArray(Charsets.US_ASCII)
    }

    companion object {
        // 512 KiB BTC + 5 x 64 x 901 native bytes + 50 return markers.
        const val LIMIT = 832 * 1024

        fun decode(bytes: ByteArray): MultiOutbox {
            require(bytes.size in 1..LIMIT && bytes.all { it.toInt() in 0..127 })
            val text = String(bytes, Charsets.US_ASCII)
            if (text == "-") return MultiOutbox()
            if (text.startsWith("[")) return MultiOutbox(text)
            val fields = text.split('\u0000', limit = 114)
            require(fields.size in 3..113 && fields.size % 2 == 1 && fields.first() == "CS3")
            val holds = mutableMapOf<String, String>()
            val returns = mutableMapOf<String, String>()
            for (i in 3 until fields.size step 2) {
                val name = fields[i]
                val map = if (name.length == 64) returns else holds
                require(map.put(name, fields[i + 1]) == null)
            }
            val rate = fields[2].takeIf { it.isNotEmpty() }?.toInt()
            val result = MultiOutbox(fields[1], rate, holds, returns)
            require(result.pending && result.encode().contentEquals(bytes))
            return result
        }
    }
}
