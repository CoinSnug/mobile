package com.coinsnug.wallet

import android.content.Context
import java.security.MessageDigest
import java.security.SecureRandom

// Independent regtest-only record. A fixed 48-byte header followed by the
// Android RSA-OAEP ciphertext. The entire header is repeated inside OAEP.
internal object SavedWallet : SampleStorage("saved1130.v1", 304) {
    const val STATUS = "savedStatus1130"
    const val CREATE = "createSaved1130"
    const val OPEN = "unlockSaved1130"
    const val SIGN = "signSaved1133"
    const val READY = "saved-ready"
    fun operation(action: String) = action == CREATE || action == OPEN || action == SIGN
    fun owns(action: String) = operation(action) || action == STATUS
    private val domain = "CS-BTC-REGTEST01".toByteArray(Charsets.US_ASCII)

    fun exists(context: Context) = stat(location(directory(context))) != null
    private fun snapshot(context: Context, pin: ByteArray): ByteArray? {
        val root = location(directory(context))
        val before = stat(root) ?: return null
        val data = read(member(root), size)
        checkData(sameFile(before, stat(root) ?: throw Damage()))
        checkData(data.copyOf(48).contentEquals(domain + pin))
        return data
    }

    fun prepare(context: Context, action: String, pin: ByteArray, valid: () -> Boolean,
                wrap: (ByteArray) -> ByteArray, prepared: (VaultRecord.Envelope) -> String): String {
        proceed(valid)
        checkData(pin.size == 32)
        val stored = snapshot(context, pin)
        val frame = when (action) {
            STATUS -> return if (stored == null) "absent" else "stored"
            OPEN, SIGN -> stored ?: return "missing"
            CREATE -> {
                if (stored != null) return "exists"
                val header = domain + pin
                val clear = ByteArray(80)
                try {
                    SecureRandom().nextBytes(clear)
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
            CREATE -> publish(dir, location(dir), frame, valid, bound)
            OPEN, SIGN -> Unit
            else -> return "failed"
        }
        bound()
        checkData(MessageDigest.isEqual(snapshot(context, pin) ?: throw Damage(), frame))
        proceed(valid)
        deliver(clear.copyOfRange(48, 80))
        return READY
    }
}
