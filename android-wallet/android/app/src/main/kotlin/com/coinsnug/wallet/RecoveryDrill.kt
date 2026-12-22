package com.coinsnug.wallet

import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

// A disposable simulation. Its only external input is a cancellation check.
// No system credential, existing sample or recovery material enters this object.
internal object RecoveryDrill {
    private const val IV = 12
    private const val SIZE = 32
    private const val TAG_BITS = 128
    private const val FRAME = IV + SIZE + TAG_BITS / 8
    private const val DEVICE = 1
    private const val BACKUP = 2
    private val domain = "coinsnug/preview/rehearsal/v1".toByteArray(Charsets.US_ASCII)

    private enum class Publish { failed, partial, complete }

    private fun hash(sample: ByteArray) = MessageDigest.getInstance("SHA-256").digest(sample)

    private fun cipher(mode: Int, key: ByteArray, frame: ByteArray, purpose: Int): Cipher {
        check(key.size == SIZE && key.any { it != 0.toByte() })
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(mode, SecretKeySpec(key, "AES"), GCMParameterSpec(TAG_BITS, frame, 0, IV))
        cipher.updateAAD(domain)
        cipher.updateAAD(byteArrayOf(purpose.toByte()))
        return cipher
    }

    private fun seal(random: SecureRandom, key: ByteArray, sample: ByteArray, purpose: Int): ByteArray {
        val iv = ByteArray(IV).also { random.nextBytes(it) }
        check(iv.any { it != 0.toByte() } && sample.size == SIZE)
        return (iv + cipher(Cipher.ENCRYPT_MODE, key, iv, purpose).doFinal(sample)).also {
            check(it.size == FRAME)
        }
    }

    private fun open(key: ByteArray, frame: ByteArray, purpose: Int): ByteArray {
        check(frame.size == FRAME)
        return cipher(Cipher.DECRYPT_MODE, key, frame, purpose).doFinal(frame, IV, FRAME - IV)
    }

    private fun matches(key: ByteArray, frame: ByteArray, expected: ByteArray): Boolean {
        val clear = open(key, frame, DEVICE)
        return try {
            clear.size == SIZE && MessageDigest.isEqual(hash(clear), expected)
        } finally { clear.fill(0) }
    }

    // A generic provider error must never count as a rejected authentication tag.
    private fun rejected(key: ByteArray, frame: ByteArray, purpose: Int): Boolean = try {
        open(key, frame, purpose).fill(0)
        false
    } catch (_: AEADBadTagException) { true }

    fun run(valid: () -> Boolean): Boolean {
        if (!valid()) return false
        val random = SecureRandom()
        val oldKey = ByteArray(SIZE)
        val backupKey = ByteArray(SIZE)
        val interruptedKey = ByteArray(SIZE)
        val nextKey = ByteArray(SIZE)
        val sample = ByteArray(SIZE)
        try {
            val fresh = listOf(oldKey, backupKey, interruptedKey, nextKey, sample)
            for ((index, bytes) in fresh.withIndex()) {
                random.nextBytes(bytes)
                if (bytes.all { it == 0.toByte() } ||
                    fresh.take(index).any { MessageDigest.isEqual(it, bytes) }) return false
            }
            val expected = hash(sample)
            val original = seal(random, oldKey, sample, DEVICE)
            val backup = seal(random, backupKey, sample, BACKUP)
            sample.fill(0)
            if (!valid() || !matches(oldKey, original, expected)) return false

            // Discard the only locally usable device key. The replacement
            // cannot read the old ciphertext or act as the independent backup.
            oldKey.fill(0)
            if (!valid() || !rejected(nextKey, original, DEVICE) ||
                !rejected(nextKey, backup, BACKUP)) return false
            val changed = backup.clone()
            changed[changed.lastIndex] = (changed.last().toInt() xor 1).toByte()
            if (!valid() || !rejected(backupKey, changed, BACKUP)) return false

            // Test the same publish gate with an interrupted first attempt
            // and a separate retry that reads the untouched backup again.
            var committed: ByteArray? = null
            fun restore(bytesWritten: Int): Publish {
                if (!valid() || committed != null) return Publish.failed
                val restored = open(backupKey, backup, BACKUP)
                try {
                    if (restored.size != SIZE || !MessageDigest.isEqual(hash(restored), expected))
                        return Publish.failed
                    val key = if (bytesWritten == FRAME) nextKey else interruptedKey
                    val candidate = seal(random, key, restored, DEVICE)
                    val staged = candidate.copyOf(bytesWritten)
                    if (staged.size != FRAME) return Publish.partial
                    if (!matches(key, staged, expected) || !valid()) return Publish.failed
                    committed = staged
                    return Publish.complete
                } finally { restored.fill(0) }
            }
            if (restore(FRAME / 2) != Publish.partial || committed != null || !valid()) return false
            interruptedKey.fill(0)
            if (restore(FRAME) != Publish.complete || !valid()) return false
            return matches(nextKey, committed ?: return false, expected) && valid()
        } finally {
            oldKey.fill(0)
            interruptedKey.fill(0)
            nextKey.fill(0)
            backupKey.fill(0)
            sample.fill(0)
        }
    }
}
