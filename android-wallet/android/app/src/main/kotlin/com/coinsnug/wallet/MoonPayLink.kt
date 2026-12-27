package com.coinsnug.wallet

import java.util.Base64

/** The Worker signs the query. Dart checks the exact reviewed order, then the
 * native side enforces the browser destination without reserializing any field.
 * The app has no provider signing key and cannot verify the MAC itself. */
internal object MoonPayLink {
    private const val signed = "https://buy-sandbox.moonpay.com/"
    private const val entry = "https://buy.moonpay.com/"
    private val keys = listOf("apiKey", "currencyCode", "baseCurrencyCode", "baseCurrencyAmount",
        "walletAddress", "lockAmount", "showWalletAddressForm", "allowedIpAddress", "signature")
    private val testKey = Regex("pk_test_[A-Za-z0-9_-]{1,128}")
    private val ethereum = Regex("0x[0-9a-fA-F]{40}")

    private fun mac(value: String): Boolean = try {
        val base64 = value.replace("%2B", "+").replace("%2F", "/").replace("%3D", "=")
        val bytes = Base64.getDecoder().decode(base64)
        bytes.size == 32 && Base64.getEncoder().encodeToString(bytes)
            .replace("+", "%2B").replace("/", "%2F").replace("=", "%3D") == value
    } catch (_: IllegalArgumentException) { false }

    private fun bitcoin(text: String): Boolean {
        if (text.length != 42 || !text.startsWith("tb1q")) return false
        val alphabet = "qpzry9x8gf2tvdw0s3jn54khce6mua7l"
        val generators = intArrayOf(0x3b6a57b2,0x26508e6d,0x1ea119fa,0x3d4233dd,0x2a1462b3)
        var checksum = 1
        for (symbol in listOf(3,3,0,20,2) + text.drop(3).map { alphabet.indexOf(it) }) {
            if (symbol < 0) return false
            val high = checksum ushr 25
            checksum = ((checksum and 0x1ffffff) shl 5) xor symbol
            for (i in generators.indices) if (high and (1 shl i) != 0) checksum = checksum xor generators[i]
        }
        return checksum == 1
    }

    private fun valid(asset: String, address: String) = when (asset) {
        "eth" -> ethereum.matches(address) && address.substring(2,38).any { it != '0' }
        "btc" -> bitcoin(address)
        "sol" -> TokenFields.sol(address)
        "xrp" -> TokenFields.xrp(address)
        else -> false
    }

    fun parse(raw: Any?): String? {
        if (raw !is String || raw.length > 1024 || raw.any { it.code !in 33..126 } ||
            !raw.startsWith(signed + "?apiKey=pk_test_")) return null
        val fields = raw.substring(signed.length + 1).split('&')
        if (fields.size != keys.size) return null
        val values = fields.mapIndexed { i, field ->
            val pair = field.split('=')
            if (pair.size != 2 || pair[0] != keys[i] || pair[1].isEmpty()) return null
            pair[1]
        }
        val amount = values[3].toIntOrNull() ?: return null
        if (!testKey.matches(values[0]) || values[2] !in setOf("usd","aud","eur") ||
            amount !in 30..10_000 || amount.toString() != values[3] || !valid(values[1], values[4]) ||
            values[5] != "true" || values[6] != "true" || !mac(values[7]) || !mac(values[8])) return null
        return entry + raw.substring(signed.length)
    }
}
