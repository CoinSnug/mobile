package com.coinsnug.wallet

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.security.MessageDigest

internal typealias TokenList = List<Map<String, String>>

// Display-only token metadata. Validate both restored records and proposed
// replacements at the same boundary. A label is never a token identity.
internal object TokenFields {
    private const val SOL = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz"
    private const val XRP = "rpshnaf39wBUDNEGHJKLM4PQRST7VWXYZ2bcdeCg65jkm8oFqi1tuvAxyz"
    private val hex40 = Regex("[0-9a-fA-F]{40}")
    private val label = Regex("[A-Za-z0-9._-]{1,12}")
    private val columns = listOf("network", "address", "currency", "symbol")

    private fun decode(value: String, alphabet: String, length: Int): ByteArray {
        val bytes = ByteArray(length)
        for (char in value) {
            var carry = alphabet.indexOf(char)
            require(carry >= 0)
            for (i in bytes.lastIndex downTo 0) {
                carry += 58 * (bytes[i].toInt() and 255)
                bytes[i] = carry.toByte()
                carry = carry ushr 8
            }
            require(carry == 0)
        }
        require(value.takeWhile { it == alphabet.first() }.length ==
                bytes.takeWhile { it.toInt() == 0 }.size)
        return bytes
    }

    private fun currencyID(value: String): String {
        if (value.length == 3 && value != "XRP" &&
            value.all { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' || it in "?!@#$%^&*<>(){}[]|" }) {
            return "0".repeat(24) + value.map { it.code.toString(16).uppercase() }.joinToString("") + "0".repeat(10)
        }
        require(hex40.matches(value) && value.any { it != '0' } &&
                value != "0000000000000000000000005852500000000000")
        return value.uppercase()
    }

    fun sol(address: String): Boolean = try {
        address.length in 32..44 && decode(address, SOL, 32).any { it.toInt() != 0 }
    } catch (_: IllegalArgumentException) { false }

    fun xrp(address: String): Boolean = try {
        require(address.startsWith('r') && address.length in 25..35 &&
            address != "rrrrrrrrrrrrrrrrrNAMEtxvNvQ" && address != "rrrrrrrrrrrrrrrrrrrn5RM1rHd")
        val bytes = decode(address, XRP, 25)
        val sha = MessageDigest.getInstance("SHA-256")
        val check = sha.digest(sha.digest(bytes.copyOf(21)))
        bytes[0].toInt() == 0 && ((1..19).any { bytes[it].toInt() != 0 } ||
            (bytes[20].toInt() and 255) > 1) && (0..3).all { check[it] == bytes[it + 21] }
    } catch (_: IllegalArgumentException) { false }

    fun identity(network: String, address: String, currency: String, symbol: String): String {
        require(address.length <= 44 && currency.length <= 40 && label.matches(symbol) &&
            symbol.any { it.isLetterOrDigit() })
        val identity = when (network) {
            "eth", "bnb" -> {
                require(currency.isEmpty() && address.startsWith("0x") && hex40.matches(address.drop(2)) &&
                    address.substring(2, 38).any { it != '0' } &&
                    (network != "eth" || address.lowercase() != "0xdac17f958d2ee523a2206206994597c13d831ec7"))
                address.lowercase()
            }
            "sol" -> {
                require(currency.isEmpty() && sol(address))
                address
            }
            "xrp" -> {
                require(xrp(address))
                address + ":" + currencyID(currency)
            }
            else -> throw IllegalArgumentException()
        }
        return "$network:$identity"
    }

    fun checked(input: Any?): TokenList {
        require(input is List<*> && input.size <= 32)
        val seen = HashSet<String>()
        return input.map { row ->
            require(row is Map<*, *> && row.size == columns.size)
            val fields = columns.associateWith { row[it] as String }
            require(seen.add(identity(fields.getValue("network"), fields.getValue("address"),
                fields.getValue("currency"), fields.getValue("symbol"))))
            fields
        }
    }

    fun encode(tokens: TokenList): ByteArray {
        val buffer = ByteArrayOutputStream()
        DataOutputStream(buffer).use { output ->
            output.writeByte(1)
            output.writeByte(tokens.size)
            for (token in checked(tokens)) for (name in columns) output.writeUTF(token.getValue(name))
        }
        return buffer.toByteArray()
    }

    fun decode(data: ByteArray): TokenList = DataInputStream(ByteArrayInputStream(data)).use { input ->
        require(input.readUnsignedByte() == 1)
        val count = input.readUnsignedByte()
        require(count <= 32)
        val tokens = List(count) { columns.associateWith { input.readUTF() } }
        require(input.read() == -1)
        checked(tokens)
    }
}
