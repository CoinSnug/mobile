package com.coinsnug.wallet

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.nio.ByteBuffer
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

// The encrypted history also carries optional Flow labels and bookmarks.
// Display only. The wallet address is authenticated associated data, never stored.
internal object BalanceCache {
    private const val alias = "com.coinsnug.wallet.bitcoin.lastBalance.v1"
    private fun prefs(context: Context) = context.getSharedPreferences("lastBalance", Context.MODE_PRIVATE)
    private fun store() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    private fun aad(address: String): ByteArray {
        require(WalletRecords.owner(address))
        return ("coinsnug/btc/balance/v1/" + address).toByteArray(Charsets.US_ASCII)
    }

    @Synchronized fun load(context: Context, address: String): List<Any>? {
        check(PaperWallet.exists(context))
        val encoded = prefs(context).getString("record",null) ?: return null
        require(encoded.length in 60..2700000)
        val data = Base64.decode(encoded,Base64.NO_WRAP)
        require(data.size in 44..2000044)
        val key = store().getKey(alias,null) as? SecretKey ?: return null
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE,key,GCMParameterSpec(128,data,0,12))
        cipher.updateAAD(aad(address))
        val values = ByteBuffer.wrap(cipher.doFinal(data,12,data.size-12))
        val amount=values.long
        val time=values.long
        require(amount in 0L..2100000000000000L && time>0L)
        // 11.71 stored only two longs. Import it without losing the last balance.
        if(!values.hasRemaining())return listOf(amount,time)
        val log=ByteArray(values.remaining())
        values.get(log)
        return listOf(amount,time,String(log,Charsets.UTF_8))
    }

    @Synchronized fun save(context: Context, address: String, amount: Long, time: Long, history: String): Boolean {
        require(amount in 0L..2100000000000000L && time>0L)
        if(!PaperWallet.exists(context))return false
        val metadata=aad(address)
        val key=store().getKey(alias,null) as? SecretKey ?: KeyGenerator.getInstance("AES","AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setKeySize(256).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
            generateKey()
        }
        val cipher=Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE,key)
        cipher.updateAAD(metadata)
        val log=history.toByteArray(Charsets.UTF_8)
        require(log.size in 1..2000000)
        val data=cipher.iv + cipher.doFinal(ByteBuffer.allocate(16+log.size).putLong(amount).putLong(time).put(log).array())
        require(data.size==44+log.size)
        return prefs(context).edit().putString("record",Base64.encodeToString(data,Base64.NO_WRAP)).commit()
    }

    @Synchronized fun clear(context: Context) {
        val keys=store()
        if(keys.containsAlias(alias))keys.deleteEntry(alias)
        check(!keys.containsAlias(alias))
        check(prefs(context).edit().clear().commit())
    }
}
