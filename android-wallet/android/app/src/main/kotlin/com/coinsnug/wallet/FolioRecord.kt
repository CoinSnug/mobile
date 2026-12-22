package com.coinsnug.wallet

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.system.Os
import java.io.File
import java.nio.ByteBuffer
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

// Optional, private backup reminder. Only three calendar values are persisted.
// This record never participates in payment authorisation or wallet recovery.
internal object FolioRecord : SampleStorage("bitcoin1165.folio.v1", 12 + 12 + 16) {
    private const val ALIAS = "com.coinsnug.wallet.bitcoin.folio.v1"
    private const val STORE = "AndroidKeyStore"
    private const val CIPHER = "AES/GCM/NoPadding"

    private fun store() = KeyStore.getInstance(STORE).apply { load(null) }
    private fun key(create: Boolean): SecretKey {
        val vault = store()
        if (vault.containsAlias(ALIAS)) return vault.getKey(ALIAS, null) as SecretKey
        check(create)
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE).run {
            init(KeyGenParameterSpec.Builder(ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setKeySize(256)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true).build())
            generateKey()
        }
    }

    private fun metadata(owner: String): ByteArray {
        require(WalletRecords.owner(owner))
        return "coinsnug/btc/folio/v1/$owner".toByteArray(Charsets.US_ASCII)
    }

    private fun decode(path: String, aad: ByteArray): List<Int> {
        val data = read(path, size)
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.DECRYPT_MODE, key(false), GCMParameterSpec(128, data, 0, 12))
        cipher.updateAAD(aad)
        val clear = cipher.doFinal(data, 12, data.size - 12)
        try {
            val values = ByteBuffer.wrap(clear)
            val checked = values.int
            val months = values.int
            val anchor = values.int
            check(WalletRecords.schedule(checked, months, anchor))
            return listOf(checked, months, anchor)
        } finally { clear.fill(0) }
    }

    @Synchronized fun load(context: Context, owner: String): List<Int> {
        check(PaperWallet.exists(context))
        val aad = metadata(owner)
        val path = location(directory(context))
        // Existing Android wallets have no schedule. Do not write on read.
        if (stat(path) == null) return listOf(0, 0, 0)
        return decode(path, aad)
    }

    private fun integer(value: Any?): Int = when (value) {
        is Int -> value
        is Long -> Math.toIntExact(value)
        else -> throw IllegalArgumentException()
    }

    @Synchronized fun save(context: Context, args: List<*>): Boolean {
        check(PaperWallet.exists(context))
        require(args.size == 4)
        val aad = metadata(args[0] as String)
        val checked = integer(args[1])
        val months = integer(args[2])
        val anchor = integer(args[3])
        require(WalletRecords.schedule(checked, months, anchor))
        val dir = directory(context)
        val path = location(dir)
        val first = stat(path) == null
        // Never overwrite an unreadable schedule or one for a different owner.
        if (!first) decode(path, aad)
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.ENCRYPT_MODE, key(first))
        check(cipher.iv.size == 12)
        cipher.updateAAD(aad)
        val clear = ByteBuffer.allocate(12).putInt(checked).putInt(months).putInt(anchor).array()
        val data = try { cipher.iv + cipher.doFinal(clear) } finally { clear.fill(0) }
        check(data.size == size)
        val tmp = File(dir, ".folio-new-" + randomName()).absolutePath
        staged(tmp, data) { Os.rename(tmp, path) }
        flush(dir)
        check(decode(path, aad) == listOf(checked, months, anchor))
        return true
    }

    @Synchronized fun clearDeleted(context: Context) {
        check(!PaperWallet.exists(context))
        val dir = directory(context)
        val path = location(dir)
        if (stat(path) != null) Os.remove(path)
        flush(dir)
        val vault = store()
        if (vault.containsAlias(ALIAS)) vault.deleteEntry(ALIAS)
        check(!vault.containsAlias(ALIAS))
    }
}
