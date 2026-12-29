package com.coinsnug.wallet

import android.content.Context
import android.os.Process
import android.system.Os
import android.system.OsConstants
import java.io.File
import java.security.KeyStore
import java.security.MessageDigest

// Keep the original Bitcoin vault for all derived accounts. The fixed
// 48-byte header is followed by the
// Android RSA-OAEP ciphertext. The entire header is repeated inside OAEP.
internal object PaperWallet : SampleStorage("bitcoin1165.v1", 304) {
    const val DELETE = "deleteBTC"
    const val STATUS = "statusBTC"
    const val CREATE = "saveBTC"
    const val SEND = "sendBTC"
    const val SIGN = "signPaper1160"
    const val OPEN = "openBTC"
    const val REVEAL = "revealBackup"
    const val READY = "paper-ready"
    private val payments = setOf(SEND, "sendETH", "sendSOL", "sendBNB", "sendXRP", "sendUSDT",
        "transferCustom", "setTrustLimit", "cancelETH", "cancelBNB", "returnBTC")
    fun payment(action: String) = action in payments
    fun operation(action: String) = action == DELETE || action == CREATE || action == OPEN || action == REVEAL || action == SIGN || payment(action)
    fun owns(action: String) = operation(action) || action == STATUS
    private val domain = "CS-BITCOIN-LIVE1".toByteArray(Charsets.US_ASCII)

    // A new or restored wallet is created only once. Reviewing the backup reads the existing record.
    fun exists(context: Context) = stat(location(directory(context))) != null
    // The digest itself is not an identifier sent over a channel. Bind
    // optional files to one encrypted vault instance, even on re-import.
    fun binding(context: Context): ByteArray {
        val root = location(directory(context))
        val frame = read(member(root), size)
        checkData(frame.copyOf(16).contentEquals(domain))
        return MessageDigest.getInstance("SHA-256").digest(frame)
    }

    private fun snapshot(context: Context, pin: ByteArray): ByteArray? {
        val root = location(directory(context))
        val before = stat(root) ?: return null
        val data = read(member(root), size)
        checkData(sameFile(before, stat(root) ?: throw Damage()))
        checkData(data.copyOf(48).contentEquals(domain + pin))
        return data
    }

    fun prepare(context: Context, action: String, pin: ByteArray, entropy: ByteArray?, valid: () -> Boolean,
                wrap: (ByteArray) -> ByteArray, prepared: (VaultRecord.Envelope) -> String): String {
        proceed(valid)
        checkData(pin.size == 32)
        val stored = snapshot(context, pin)
        val frame = when (action) {
            STATUS -> return if (stored == null) "absent" else "stored"
            OPEN, REVEAL, SIGN, DELETE, in payments -> stored ?: return "missing"
            CREATE -> {
                if (stored != null) return "exists"
                val header = domain + pin
                val clear = ByteArray(80)
                try {
                    checkData(entropy != null && entropy.size == 32)
                    entropy!!.copyInto(clear, 48)
                    header.copyInto(clear)
                    checkData((49..79).any { clear[it] != clear[48] })
                    header + wrap(clear)
                } finally { clear.fill(0) }
            }
            else -> return "failed"
        }
        checkData(frame.size == size)
        proceed(valid)
        return prepared(VaultRecord.Envelope(action, frame))
    }

    fun complete(context: Context, envelope: VaultRecord.Envelope, pin: ByteArray,
                 clear: ByteArray, valid: () -> Boolean, bound: () -> Unit,
                 deliver: (ByteArray) -> Unit): String {
        val frame = envelope.frame
        checkData(clear.size == 80 && clear.copyOf(48).contentEquals(domain + pin))
        checkData((49..79).any { clear[it] != clear[48] })
        checkData(frame.size == size && frame.copyOf(48).contentEquals(domain + pin) &&
            MessageDigest.isEqual(frame.copyOfRange(48, size), envelope.encrypted))
        proceed(valid)
        val dir = directory(context)
        when (envelope.action) {
            CREATE -> {
                checkData(WatchNotifications.erase(context))
                proceed(valid)
                publish(dir, location(dir), frame, valid, bound)
            }
            OPEN, REVEAL, SIGN, DELETE, in payments -> Unit
            else -> return "failed"
        }
        bound()
        checkData(MessageDigest.isEqual(snapshot(context, pin) ?: throw Damage(), frame))
        proceed(valid)
        if (envelope.action == DELETE) {
            // A fresh Android approval has opened this exact record. Do not
            // deliver the secret to Flutter when the user is removing it.
            val log = context.getSharedPreferences("outbox", Context.MODE_PRIVATE)
            synchronized(log) {
                if (PendingSends.read(context, null).isNotEmpty()) return "pending"
                val root=location(dir)
                checkData(stat(root+".deleting")==null)
                checkData(MessageDigest.isEqual(snapshot(context,pin) ?: throw Damage(),frame))
                proceed(valid)
                checkData(WatchNotifications.erase(context))
                proceed(valid)
                // Commit is one atomic directory rename. Recovery only ever
                // touches this tombstone and never a subsequently created wallet.
                Os.rename(root,root+".deleting")
                flush(dir)
                finishDeletion(context)
            }
            return "deleted"
        }
        deliver(clear.copyOfRange(48, 80))
        return READY
    }

    fun finishDeletion(context: Context) {
        val dir=directory(context)
        val root=location(dir)
        val gone=root+".deleting"
        val info=stat(gone) ?: return
        checkData(stat(root)==null && OsConstants.S_ISDIR(info.st_mode) && info.st_uid==Process.myUid())
        val path=File(gone,"sample.bin").absolutePath
        val contents=File(gone).list() ?: throw Damage()
        checkData(contents.all { it=="sample.bin" })
        if(stat(path)!=null) {
            val frame=read(path,size)
            checkData(frame.copyOf(16).contentEquals(domain))
        }
        val store=KeyStore.getInstance("AndroidKeyStore").apply{load(null)}
        val alias="com.coinsnug.wallet.bitcoin.bitcoin1165.v1"
        checkData(WatchNotifications.erase(context))
        WalletStorage.clearDeleted(context)
        PendingSends.clearDeleted(context)
        BalanceCache.clear(context)
        FolioRecord.clearDeleted(context)
        if(store.containsAlias(alias))store.deleteEntry(alias)
        checkData(!store.containsAlias(alias))
        val pin=File(dir,"bitcoin1165.pin").absolutePath
        stat(pin)?.let { validate(it,32); Os.remove(pin) }
        flush(dir)
        if(stat(path)!=null)Os.remove(path)
        flush(File(gone))
        Os.remove(gone)
        flush(dir)
    }
}
