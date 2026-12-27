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
internal object PendingSends : SampleStorage("bitcoin1165.outbox.v2", MultiOutbox.LIMIT) {
    private const val ALIAS = "com.coinsnug.wallet.bitcoin.pending.v2"
    private const val MARKER = "hasOutboxV2"
    private const val OVERHEAD = 12 + 16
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

    private fun seal(owner: String, data: MultiOutbox, createKey: Boolean): ByteArray {
        // Preserve the old owner-bound key, filename and empty marker.
        // The marker alone can be authenticated while the wallet is locked.
        val payload = data.encode()
        try {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, key(createKey))
            check(cipher.iv.size == 12)
            cipher.updateAAD(metadata(if (data.pending) owner else null))
            return (cipher.iv + cipher.doFinal(payload)).also {
                check(it.size == OVERHEAD + payload.size)
            }
        } finally { payload.fill(0) }
    }

    // Null denotes active payments on a locked probe. Never decrypt them on
    // that path. A corrupt, oversized or missing marked file fails closed.
    private fun snapshot(context: Context, log: SharedPreferences, owner: String?): MultiOutbox? {
        if (owner != null) require(WalletRecords.owner(owner))
        val path = location(directory(context))
        val info = stat(path)
        if (info == null) {
            // Legacy 11.75 data stays intact until a durable snapshot exists.
            check(!log.contains(MARKER))
            val old = log.getString("txid", null)
            if (old == null) {
                check(!log.contains("feeRate"))
                return MultiOutbox()
            }
            check(txid.matches(old) && old.any { it != '0' })
            return if (owner == null) null else MultiOutbox(old, log.getInt("feeRate", 0).takeIf { it in 1..1000 })
        }
        check(info.st_size in (OVERHEAD + 1L)..(OVERHEAD + size.toLong()))
        val empty = info.st_size == OVERHEAD + 1L
        if (owner == null && !empty) return null
        val bytes = read(path, info.st_size.toInt())
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(false), GCMParameterSpec(128, bytes, 0, 12))
        cipher.updateAAD(metadata(if (empty) null else owner))
        val raw = cipher.doFinal(bytes, 12, bytes.size - 12)
        return try { MultiOutbox.decode(raw).also { check(it.pending != empty) } }
            finally { raw.fill(0) }
    }

    fun read(context: Context, owner: String?): String {
        val log = preferences(context)
        return synchronized(log) {
            check(PaperWallet.exists(context))
            snapshot(context, log, owner)?.bitcoin ?: ACTIVE
        }
    }

    fun details(context: Context, owner: String): MultiOutbox {
        val log = preferences(context)
        return synchronized(log) {
            check(PaperWallet.exists(context))
            checkNotNull(snapshot(context, log, owner))
        }
    }

    fun legacyRate(context: Context, owner: String, id: String): Int? =
        details(context, owner).takeIf { it.bitcoin == id }?.legacyRate

    fun replace(context: Context, method: String, args: List<*>, valid: () -> Boolean): Boolean {
        val owner = args.first() as String
        val log = preferences(context)
        return synchronized(log) {
            check(PaperWallet.exists(context))
            proceed(valid)
            val current = checkNotNull(snapshot(context, log, owner))
            val updated = current.changed(method, args) ?: return@synchronized false
            val dir = directory(context)
            val path = location(dir)
            val encrypted = seal(owner, updated, stat(path) == null)
            val tmp = File(dir, ".outbox-new-" + randomName()).absolutePath
            staged(tmp, encrypted) {
                proceed(valid)
                Os.rename(tmp, path)
            }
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
