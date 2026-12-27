package com.coinsnug.wallet

import java.io.File

// Optional argument is the 48-line synthetic output of moonpay/fixtures.mjs.
// These are offline test addresses. Never read a real client configuration.
fun main(args: Array<String>) {
    val destinations = mapOf(
        "eth" to "0x5AEDA56215b167893e80B4fE645BA6d5Bab767DE",
        "btc" to "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx",
        "sol" to "44ZsKstjBY52Zz1iB9Q9HqVPbpK4d6BqAJgqshz1bXPs",
        "xrp" to "rHb9CJAWyB4rj91VRWn96DkukG4bwdtyTh"
    )
    val prefix = "https://buy-sandbox.moonpay.com/"
    val mac = "A".repeat(43) + "%3D"
    fun order(asset: String, currency: String, amount: Int) =
        prefix + "?apiKey=pk_test_fixture&currencyCode=$asset&baseCurrencyCode=$currency" +
        "&baseCurrencyAmount=$amount&walletAddress=" + destinations.getValue(asset) +
        "&lockAmount=true&showWalletAddressForm=true&allowedIpAddress=$mac&signature=$mac"
    val all = destinations.keys.flatMap { asset ->
        listOf("eur","usd","aud").flatMap { fiat ->
            listOf(30,1001,9999,10000).map { order(asset,fiat,it) }
        }
    }
    fun accept(url: String) {
        val target = requireNotNull(MoonPayLink.parse(url))
        check(target == "https://buy.moonpay.com/" + url.removePrefix(prefix))
    }
    all.forEach(::accept)
    if (args.isNotEmpty()) {
        val signed = File(args.single()).readLines()
        check(signed.size == 48 && signed.toSet().size == 48)
        signed.forEach(::accept)
    }
    val good = all.first()
    val invalid = listOf(null, true, "", good + "&currencyCode=eth", good + "#x",
        good.replace("pk_test_", "pk_live_"), good.replace("https:", "http:"),
        good.replace(".com/", ".com.evil.test/"), good.replace(".com/", ".com@evil.test/"),
        good.replace("lockAmount=true","lockAmount=false"), good.replace("%3D","="),
        good.replace("eur","gbp"), good.replace("=eth","=bnb"), good.replace("=eth","=usdt"),
        good.replace("30&","030&"), good.replace("30&","29&"), good.replace("30&","10001&"),
        good.replace("30&","30.0&"), good.replace("30&","30\n&"),
        good.replace(destinations.getValue("eth"),"0x"+"0".repeat(40)),
        order("xrp","usd",100).replace("tyTh","tyTk"),
        order("btc","aud",100).replace("tb1q","bc1q"),
        order("btc","aud",100).replace("pjzsx","pjzsn"),
        order("sol","usd",100).replace("44Zs","44Z0"))
    invalid.forEach { check(MoonPayLink.parse(it) == null) }
    println("MoonPay passed 48 order combinations, ${invalid.size} invalid inputs" +
        if (args.isEmpty()) "." else " and 48 signed Worker URLs.")
}
