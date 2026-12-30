package com.coinsnug.wallet

import java.time.DateTimeException
import java.time.LocalDate

// Raw BIP39 entropy for 12, 15, 18, 21 or 24 words. Ignore the vault header
// when checking the decrypted payload, including the repeated-byte guard.
internal object WalletEntropy {
    private val sizes = setOf(16, 20, 24, 28, 32)

    fun valid(bytes: ByteArray?, offset: Int = 0): Boolean {
        if (bytes == null || offset < 0 || bytes.size - offset !in sizes) return false
        return (offset + 1 until bytes.size).any { bytes[it] != bytes[offset] }
    }
}

/** Validation at the Android storage boundary. Dart also checks address
 * checksums, wallet ownership, transaction construction and payment policy. */
internal object WalletRecords {
    private const val MAX_SATS = 2_100_000_000_000_000L
    private const val BECH = "[qpzry9x8gf2tvdw0s3jn54khce6mua7l]"
    private val wallet = Regex("bc1q${BECH}{38}")
    private val otherWitness = Regex("bc1[qp]${BECH}{58}")
    private val base58 = Regex("[13][1-9A-HJ-NP-Za-km-z]{25,34}")
    private val id = Regex("[0-9a-f]{64}")
    private val token = Regex("[0-9a-f]{32}")
    private val point = Regex("[0-9a-f]{64}:(0|[1-9][0-9]{0,5})")

    fun owner(address: String) = wallet.matches(address)

    private fun day(value: Int): Boolean {
        if (value !in 20000101..99991231) return false
        return try {
            LocalDate.of(value / 10000, value / 100 % 100, value % 100)
            true
        } catch (_: DateTimeException) { false }
    }

    fun schedule(checked: Int, months: Int, anchor: Int): Boolean =
        (checked == 0 || day(checked)) && when (months) {
            0 -> anchor == 0
            3, 6, 12 -> day(anchor)
            else -> false
        }

    // The exact bytes are used for compare-and-replace. Read only the compact
    // Outbox wire format, without coercion, reordering or duplicate-key loss.
    fun journal(raw: String): Boolean {
        if (raw.isEmpty()) return true
        if (raw.length !in 3..524288) return false
        return try {
            Snapshot(raw).validate()
            true
        } catch (_: IllegalArgumentException) { false }
    }

    // A return marker must refer to a full, dispatched payment. Avoid a
    // second parser that could disagree on transaction IDs or input order.
    class JournalIndex {
        val ids = HashSet<String>()
        val sources = HashSet<String>()
        val eligible = HashSet<String>()

        fun allows(returns: Map<String, String>): Boolean {
            val replacements = HashSet<String>()
            return returns.size <= eligible.size && returns.all { (original, marker) ->
                val sent = marker.substringBefore(':')
                original in eligible && marker.length in 66..69 &&
                    id.matches(sent) && sent.any { it != '0' } &&
                    marker.substringAfter(':').matches(Regex("[1-9][0-9]{0,2}|1000")) &&
                    sent !in sources && sent !in ids && replacements.add(sent)
            }
        }
    }

    fun index(raw: String): JournalIndex {
        if (raw.isEmpty()) return JournalIndex()
        require(raw.length in 3..524288)
        return Snapshot(raw).apply { validate() }.index
    }

    private class Snapshot(private val raw: String) {
        private var pos = 0
        val index = JournalIndex()
        private val ids = index.ids
        private val reserved = HashSet<String>()

        private fun take(text: String): Boolean {
            if (!raw.startsWith(text, pos)) return false
            pos += text.length
            return true
        }

        private fun text(): String {
            require(take("\""))
            val end = raw.indexOf('"', pos)
            require(end in pos..pos + 71)
            val value = raw.substring(pos, end)
            pos = end + 1
            return value
        }

        private fun number(): Long {
            val start = pos
            while (pos < raw.length && raw[pos] in '0'..'9') pos++
            require(pos - start in 1..16 && (pos == start + 1 || raw[start] != '0'))
            return raw.substring(start, pos).toLong()
        }

        fun validate() {
            require(take("["))
            val preparing = take("\"prepare-v1\",")
            val attempt = if (preparing || take("\"dispatch-v1\",")) {
                require(token.matches(text()) && take(","))
                val target = text()
                require(id.matches(target) && take(",["))
                target
            } else null
            do {
                require(ids.size < 50 && take("["))
                val tx = text()
                require(id.matches(tx) && tx.any { it != '0' } && ids.add(tx))
                require(take(","))
                // A transaction-ID-only Android journal can be reconciled
                // into a seven-field row without a known historical fee rate.
                val knownRate = !take("null")
                if (knownRate) require(number() in 1L..1000L)
                require(take(",{"))
                var sum = 0L
                var inputs = 0
                if (!take("}")) {
                    do {
                        require(++inputs <= 64)
                        val key = text()
                        require(point.matches(key) && reserved.add(key))
                        val origin = key.substring(0, 64)
                        index.sources.add(origin)
                        require(origin != tx && origin != attempt && origin.any { it != '0' })
                        require(key.substring(65).toInt() < 112000 && take(":"))
                        val amount = number()
                        require(amount in 1L..(MAX_SATS - sum))
                        sum += amount
                    } while (take(","))
                    require(take("}"))
                }
                require(take(","))
                val total = number()
                require(take(","))
                val fee = number()
                require(take(","))
                val change = number()
                require(take(","))
                val accepted = take("true")
                require(accepted || take("false"))
                if (take(",")) {
                    require(knownRate && inputs > 0)
                    val recipient = text()
                    if (!preparing || tx != attempt) index.eligible.add(tx)
                    require(owner(recipient) || otherWitness.matches(recipient) || base58.matches(recipient))
                    // Optional first-attempt UTC milliseconds, for display only.
                    // Never age out a reservation based on the device clock.
                    if (take(",")) require(number() in 1_231_006_505_000L..253_402_300_799_999L)
                }
                require(take("]"))
                if (inputs == 0) {
                    require(attempt == null && ids.size == 1 && raw.startsWith("]", pos))
                    require(total == 0L && change == 0L && fee == 0L && !accepted)
                } else {
                    require(fee in 1L..total && total + change == sum)
                }
                if (tx == attempt) require(!accepted && raw.startsWith("]", pos))
            } while (take(","))
            require(take("]"))
            if (attempt != null) require(attempt in ids && take("]"))
            require(pos == raw.length)
        }
    }
}
