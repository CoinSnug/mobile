package com.coinsnug.wallet

import android.content.Context
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.system.Os
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * One encrypted snapshot of all pending sends. Android checks framing,
 * input reservations and bounds. Dart verifies canonical payment details.
 * Compare and replace the exact snapshot under the wallet deletion lock.
 * The file, never a SharedPreferences in-memory edit, authorises a broadcast.
 */
internal object PendingSends : SampleStorage("bitcoin1165.outbox.v2", 512 * 1024) {
    private const val ALIAS = "com.coinsnug.wallet.bitcoin.pending.v2"
    private const val MARKER = "hasOutboxV2"
    private const val OVERHEAD = 12 + 16
    private const val EMPTY = "-"
    private const val ACTIVE = "pending"
    private val txid = Regex("[0-9a-f]{64}")

    private fun preferences(context: Context) =
        context.getSharedPreferences("outbox", Context.MODE_PRIVATE)

    private fun store() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun key(create: Boolean): SecretKey {
        val vault = store()
        if (vault.containsAlias(ALIAS)) return vault.getKey(ALIAS, null) as SecretKey
        check(create)
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setKeySize(256)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true).build())
            generateKey()
        }
    }

    private fun metadata(owner: String?) =
        ("coinsnug/btc/pending/v2/" + (owner ?: "empty")).toByteArray(Charsets.US_ASCII)

    private fun valid(raw: String) = raw.isNotEmpty() && WalletRecords.journal(raw)

    private fun seal(owner: String, raw: String): ByteArray {
        check(raw.isEmpty() || valid(raw))
        // The authenticated empty marker is readable without unlocking, so
        // deletion can be blocked without disclosing a payment or an address.
        val payload = raw.ifEmpty { EMPTY }.toByteArray(Charsets.US_ASCII)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key(true))
        check(cipher.iv.size == 12)
        cipher.updateAAD(metadata(if (raw.isEmpty()) null else owner))
        return (cipher.iv + cipher.doFinal(payload)).also {
            check(it.size == OVERHEAD + payload.size)
        }
    }

    // A null owner is a presence check, not permission to read the journal.
    private fun snapshot(context: Context, log: SharedPreferences, owner: String?): String {
        if (owner != null) require(WalletRecords.owner(owner))
        val path = location(directory(context))
        val info = stat(path)
        if (info == null) {
            // Legacy 11.75 data stays intact until a durable snapshot exists.
            check(!log.contains(MARKER))
            val old = log.getString("txid", null)
            if (old == null) {
                check(!log.contains("feeRate"))
                return ""
            }
            check(txid.matches(old) && old.any { it != '0' })
            return if (owner == null) ACTIVE else old
        }
        check(info.st_size in (OVERHEAD + 1L)..(OVERHEAD + size.toLong()))
        val empty = info.st_size == OVERHEAD + 1L
        if (owner == null && !empty) return ACTIVE
        val bytes = read(path, info.st_size.toInt())
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(false), GCMParameterSpec(128, bytes, 0, 12))
        cipher.updateAAD(metadata(if (empty) null else owner))
        val raw = String(cipher.doFinal(bytes, 12, bytes.size - 12), Charsets.US_ASCII)
        if (empty) {
            check(raw == EMPTY)
            return ""
        }
        check(valid(raw))
        return raw
    }

    fun read(context: Context, owner: String?): String {
        val log = preferences(context)
        return synchronized(log) {
            check(PaperWallet.exists(context))
            snapshot(context, log, owner)
        }
    }

    fun legacyRate(context: Context, id: String): Int? {
        val log = preferences(context)
        return synchronized(log) {
            if (stat(location(directory(context))) == null && !log.contains(MARKER) &&
                txid.matches(id) && id == log.getString("txid", null))
                log.getInt("feeRate", 0).takeIf { it in 1..1000 }
            else null
        }
    }

    fun replace(context: Context, args: List<*>): Boolean {
        require(args.size == 3)
        val owner = args[0] as String
        val expected = args[1] as String
        val updated = args[2] as String
        val log = preferences(context)
        return synchronized(log) {
            check(PaperWallet.exists(context))
            if (snapshot(context, log, owner) != expected) return@synchronized false
            val dir = directory(context)
            val path = location(dir)
            val encrypted = seal(owner, updated)
            val tmp = File(dir, ".outbox-new-" + randomName()).absolutePath
            staged(tmp, encrypted) { Os.rename(tmp, path) }
            flush(dir)
            check(snapshot(context, log, owner) == updated)
            // This marker detects a missing file. Once renamed, the file is
            // authoritative even if this one-time migration commit fails.
            if (!log.contains(MARKER) || log.contains("txid") || log.contains("feeRate")) {
                check(log.edit().putBoolean(MARKER, true).remove("txid").remove("feeRate").commit())
            }
            true
        }
    }

    // Only called after PaperWallet has committed its authenticated deletion.
    // The tombstone remains until cleanup finishes, including across restarts.
    fun clearDeleted(context: Context) {
        val log = preferences(context)
        synchronized(log) {
            check(!PaperWallet.exists(context))
            check(log.edit().clear().commit())
            val dir = directory(context)
            val path = location(dir)
            if (stat(path) != null) Os.remove(path)
            flush(dir)
            val vault = store()
            if (vault.containsAlias(ALIAS)) vault.deleteEntry(ALIAS)
        }
    }
}
